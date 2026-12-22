//! Put Tailscale peers into RustDesk's discovered-peer list (R-NET-4, R-DEV-4).

use std::{
    collections::HashMap,
    net::Ipv4Addr,
    sync::Mutex,
    time::{Duration, Instant},
};

use hbb_common::config::{Config, DiscoveryPeer, LanPeers, LocalConfig};

use q2_net::{self, Peer};

const NET_ERROR_KEY: &str = "q2-net-error";
pub const PAIRED_KEY: &str = "q2-paired";

/// q2 peers come from Tailscale. The LAN broadcast listener is not started.
pub fn lan_discovery_allowed() -> bool {
    false
}

const REFRESH_GAP: Duration = Duration::from_secs(10);

static LAST_REFRESH: Mutex<Option<Instant>> = Mutex::new(None);
static TAILSCALE_RUNNING: Mutex<bool> = Mutex::new(false);
static TAILSCALE_ONLINE: Mutex<Option<HashMap<String, bool>>> = Mutex::new(None);
static CONSECUTIVE_TIMEOUTS: Mutex<u8> = Mutex::new(0);

pub fn is_tailscale_running() -> bool {
    // The background refresh owns the Tailscale CLI. Calling it here blocked the
    // UI status poll, so the one-time password stayed on "Generating ...".
    *TAILSCALE_RUNNING.lock().unwrap()
}

pub fn query_onlines(ids: &[String]) -> (Vec<String>, Vec<String>, Vec<String>) {
    let mut onlines = Vec::new();
    let mut offlines = Vec::new();
    let mut remaining = Vec::new();

    let map = TAILSCALE_ONLINE.lock().unwrap();
    let lan_peers = if map.is_none() {
        Some(LanPeers::load().peers)
    } else {
        None
    };

    for id in ids {
        if is_tailscale_peer_id(id) {
            let online = if let Some(ref m) = *map {
                m.get(id).copied().unwrap_or(false)
            } else if let Some(ref peers) = lan_peers {
                peers.iter().any(|p| &p.id == id && p.online)
            } else {
                false
            };
            if online {
                onlines.push(id.clone());
            } else {
                offlines.push(id.clone());
            }
        } else {
            remaining.push(id.clone());
        }
    }
    (onlines, offlines, remaining)
}

pub fn whitelist_for(paired_csv: &str) -> String {
    // An empty pair list must not become "every discovered Tailscale peer".
    // RustDesk treats an empty whitelist as allow-all, so the fallback is loopback.
    q2_net::paired_whitelist(paired_csv)
}

pub fn apply_whitelist() {
    let paired = Config::get_option(PAIRED_KEY);
    Config::set_option("whitelist".to_owned(), whitelist_for(&paired));
}

/// True when `mac` is stored for a paired Tailscale peer, either in
/// `q2-device-macs` (`ip=mac`) or `q2-wol-mac-<ip>`.
pub fn paired_peer_has_mac(mac: q2_wake::MacAddr) -> bool {
    let paired = Config::get_option(PAIRED_KEY);
    let device_macs = Config::get_option("q2-device-macs");
    paired_peer_has_mac_in(&paired, &device_macs, mac, |id| {
        Config::get_option(&format!("q2-wol-mac-{id}"))
    })
}

fn paired_peer_has_mac_in(
    paired_csv: &str,
    device_macs: &str,
    mac: q2_wake::MacAddr,
    mut wol_mac_for: impl FnMut(&str) -> String,
) -> bool {
    if let Some(id) = q2_wake::peer_for_mac(device_macs, mac) {
        if is_paired_peer_in(paired_csv, id) {
            return true;
        }
    }
    for id in paired_csv.split(',') {
        let id = id.trim();
        if id.is_empty() || !is_paired_peer_in(paired_csv, id) {
            continue;
        }
        if q2_wake::MacAddr::parse(wol_mac_for(id).trim()) == Some(mac) {
            return true;
        }
    }
    false
}

pub fn is_paired_peer(ip: &str) -> bool {
    is_paired_peer_in(&Config::get_option(PAIRED_KEY), ip)
}

fn is_paired_peer_in(paired_csv: &str, ip: &str) -> bool {
    // `ip` is the socket address, never a name the client typed.
    let Ok(addr) = ip.parse::<std::net::IpAddr>() else {
        return false;
    };
    q2_net::service_allowed_addr(paired_csv, addr)
}

pub fn refresh() {
    if !refresh_due() {
        return;
    }
    apply_whitelist();
    match q2_net::read_status() {
        Ok(status) => {
            *CONSECUTIVE_TIMEOUTS.lock().unwrap() = 0;
            let message = q2_net::status_message(&status).unwrap_or_default();
            *TAILSCALE_RUNNING.lock().unwrap() = message.is_empty();
            LocalConfig::set_flutter_option(NET_ERROR_KEY.to_owned(), message);
            store_peers(&status.peers);
        }
        Err(err) => {
            let already_up = *TAILSCALE_RUNNING.lock().unwrap();
            if matches!(err, q2_net::NetError::TimedOut) && already_up {
                let mut timeouts = CONSECUTIVE_TIMEOUTS.lock().unwrap();
                *timeouts = (*timeouts).saturating_add(1);
                if *timeouts < 3 {
                    return;
                }
                drop(timeouts);
                LocalConfig::set_flutter_option(NET_ERROR_KEY.to_owned(), err.to_string());
                notify();
                return;
            }
            *CONSECUTIVE_TIMEOUTS.lock().unwrap() = 0;
            *TAILSCALE_RUNNING.lock().unwrap() = false;
            let down = matches!(err, q2_net::NetError::TailscaleNotRunning);
            LocalConfig::set_flutter_option(NET_ERROR_KEY.to_owned(), err.to_string());
            if down {
                mark_tailscale_offline();
            }
            notify();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn passwordless_login_gate_rechecks_pairing_and_rejects_hostile_addresses() {
        let pair = "100.64.0.2";
        assert!(is_paired_peer_in(pair, "100.64.0.2"));
        assert!(!is_paired_peer_in("", "100.64.0.2"));
        assert!(!is_paired_peer_in(pair, "100.64.0.3"));
        assert!(!is_paired_peer_in(pair, "192.168.1.9"));
        assert!(!is_paired_peer_in(pair, "10.0.0.2"));
        assert!(!is_paired_peer_in(pair, "fd7a:115c::2"));
        assert!(!is_paired_peer_in(
            "broken,100.64.0.2/32,fd7a:115c::2,192.168.1.9",
            "100.64.0.2"
        ));
    }

    #[test]
    fn wake_mac_authorization_is_revoked_when_its_peer_is_unpaired() {
        let mac = q2_wake::MacAddr::parse("aa:bb:cc:dd:ee:ff").unwrap();
        let device_macs = "100.64.0.2=aa:bb:cc:dd:ee:ff";
        assert!(paired_peer_has_mac_in(
            "100.64.0.2",
            device_macs,
            mac,
            |_| { String::new() }
        ));
        assert!(!paired_peer_has_mac_in("", device_macs, mac, |_| {
            String::new()
        }));
        assert!(!paired_peer_has_mac_in(
            "192.168.1.9",
            "192.168.1.9=aa:bb:cc:dd:ee:ff",
            mac,
            |_| String::new()
        ));

        assert!(paired_peer_has_mac_in(
            "100.64.0.2",
            "",
            mac,
            |_: &str| "aa:bb:cc:dd:ee:ff".to_owned()
        ));
        assert!(!paired_peer_has_mac_in("", "", mac, |_| {
            "aa:bb:cc:dd:ee:ff".to_owned()
        }));
    }
}

fn store_peers(status: &[Peer]) {
    let local_ips: Vec<Ipv4Addr> = status
        .iter()
        .filter(|p| p.this_machine)
        .filter_map(|p| q2_net::connect_ip(p))
        .collect();
    {
        let mut map = TAILSCALE_ONLINE.lock().unwrap();
        let entries = map.get_or_insert_with(HashMap::new);
        entries.clear();
        for remote in status.iter().filter(|p| !p.this_machine) {
            if let Some(ip) = q2_net::connect_ip(remote) {
                if local_ips.contains(&ip) {
                    continue;
                }
                entries.insert(ip.to_string(), remote.online);
            }
        }
        // This computer is up whenever Tailscale listed it. A query for its
        // own 100.x address must not come back offline (orange dot).
        for ip in &local_ips {
            entries.insert(ip.to_string(), true);
        }
    }
    let mut peers = LanPeers::load().peers;
    let mut seen = Vec::new();
    for remote in status.iter().filter(|p| !p.this_machine) {
        let Some(ip) = q2_net::connect_ip(remote) else {
            continue;
        };
        if local_ips.contains(&ip) {
            continue;
        }
        seen.push(ip);
        let id = ip.to_string();
        if let Some(existing) = peers.iter_mut().find(|p| p.id == id) {
            fill(existing, remote, ip);
        } else {
            let mut peer = DiscoveryPeer::default();
            fill(&mut peer, remote, ip);
            peers.insert(0, peer);
        }
    }
    peers.retain(|peer| !local_ips.iter().any(|ip| ip.to_string() == peer.id));
    for peer in peers.iter_mut() {
        if is_tailscale_peer_id(&peer.id) && !seen.iter().any(|ip| ip.to_string() == peer.id) {
            peer.online = false;
        }
    }
    LanPeers::store(&peers);
    notify();
}

fn fill(peer: &mut DiscoveryPeer, remote: &Peer, ip: Ipv4Addr) {
    peer.id = ip.to_string();
    peer.hostname = remote.hostname.clone();
    peer.username = if remote.dns_name.is_empty() {
        remote.hostname.clone()
    } else {
        remote.dns_name.clone()
    };
    peer.platform = remote.os.clone();
    peer.online = remote.online;
    peer.ip_mac.insert(ip.to_string(), String::new());
}

fn mark_tailscale_offline() {
    {
        let mut map = TAILSCALE_ONLINE.lock().unwrap();
        if let Some(entries) = map.as_mut() {
            for v in entries.values_mut() {
                *v = false;
            }
        }
    }
    let mut peers = LanPeers::load().peers;
    let mut changed = false;
    for peer in peers.iter_mut() {
        if is_tailscale_peer_id(&peer.id) && peer.online {
            peer.online = false;
            changed = true;
        }
    }
    if changed {
        LanPeers::store(&peers);
    }
}

fn refresh_due() -> bool {
    let mut last = LAST_REFRESH.lock().unwrap();
    if last.is_some_and(|t| t.elapsed() < REFRESH_GAP) {
        return false;
    }
    *last = Some(Instant::now());
    true
}

pub(crate) fn is_tailscale_peer_id(id: &str) -> bool {
    id.parse::<Ipv4Addr>()
        .map(q2_net::is_tailscale_ip)
        .unwrap_or(false)
}

fn notify() {
    #[cfg(feature = "flutter")]
    crate::flutter_ffi::main_load_lan_peers();
}
