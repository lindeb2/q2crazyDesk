//! Wake-on-LAN magic packet and the away-from-home relay (R-WAKE).

use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct MacAddr(pub [u8; 6]);

impl MacAddr {
    pub fn parse(s: &str) -> Option<Self> {
        let parts: Vec<&str> = s.split([':', '-']).collect();
        if parts.len() != 6 {
            return None;
        }
        let mut bytes = [0u8; 6];
        for (i, p) in parts.iter().enumerate() {
            bytes[i] = u8::from_str_radix(p, 16).ok()?;
        }
        Some(Self(bytes))
    }
}

/// The peer id in `id=mac` entries whose MAC is `mac`.
pub fn peer_for_mac(device_macs: &str, mac: MacAddr) -> Option<&str> {
    for part in device_macs.split(',') {
        let item = part.trim();
        let Some((id, raw)) = item.split_once('=') else {
            continue;
        };
        let id = id.trim();
        if id.is_empty() {
            continue;
        }
        if MacAddr::parse(raw.trim()) == Some(mac) {
            return Some(id);
        }
    }
    None
}

/// 6 × 0xFF followed by the MAC repeated 16 times.
pub fn magic_packet(mac: MacAddr) -> [u8; 102] {
    let mut pkt = [0u8; 102];
    for b in pkt.iter_mut().take(6) {
        *b = 0xff;
    }
    for i in 0..16 {
        let off = 6 + i * 6;
        pkt[off..off + 6].copy_from_slice(&mac.0);
    }
    pkt
}


fn send_magic_packet_to(mac: MacAddr, addrs: &[std::net::SocketAddr]) -> std::io::Result<()> {
    let socket = std::net::UdpSocket::bind("0.0.0.0:0")?;
    socket.set_broadcast(true)?;
    let pkt = magic_packet(mac);
    let mut sent = false;
    let mut first_err = None;
    for addr in addrs {
        match socket.send_to(&pkt, addr) {
            Ok(_) => sent = true,
            Err(err) if first_err.is_none() => first_err = Some(err),
            Err(_) => {}
        }
    }
    if sent {
        Ok(())
    } else {
        Err(first_err.unwrap_or_else(|| {
            std::io::Error::new(std::io::ErrorKind::InvalidInput, "no target addresses")
        }))
    }
}

/// Send a Wake-on-LAN magic packet over local UDP broadcast.
pub fn send_magic_packet(mac: MacAddr) -> std::io::Result<()> {
    let targets = [
        std::net::SocketAddr::from(([255, 255, 255, 255], 9)),
        std::net::SocketAddr::from(([255, 255, 255, 255], 7)),
    ];
    send_magic_packet_to(mac, &targets)
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct WakeRelayRequest {
    pub target_mac: MacAddr,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum WakePath {
    /// Requester is on the home LAN and sends the packet itself.
    Direct,
    /// Requester is away; an online home peer must send it (R-WAKE-2).
    Relay,
}

pub fn choose_path(requester_on_home_lan: bool) -> WakePath {
    if requester_on_home_lan {
        WakePath::Direct
    } else {
        WakePath::Relay
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn packet_layout() {
        let mac = MacAddr::parse("aa:bb:cc:dd:ee:ff").unwrap();
        let pkt = magic_packet(mac);
        assert!(pkt[..6].iter().all(|b| *b == 0xff));
        assert_eq!(&pkt[6..12], &mac.0);
        assert_eq!(&pkt[96..102], &mac.0);
        assert_eq!(pkt.len(), 102);
    }

    #[test]
    fn parse_hyphen_and_colon() {
        assert_eq!(
            MacAddr::parse("AA-BB-CC-DD-EE-FF").unwrap().0,
            [0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff]
        );
        assert!(MacAddr::parse("not-a-mac").is_none());
    }

    #[test]
    fn peer_for_mac_matches_one_entry() {
        let mac = MacAddr::parse("aa:bb:cc:dd:ee:ff").unwrap();
        assert_eq!(
            peer_for_mac("100.64.0.2=AA:BB:CC:DD:EE:FF,100.90.0.3=11:22:33:44:55:66", mac),
            Some("100.64.0.2")
        );
        assert_eq!(peer_for_mac("not-a-pair", mac), None);
        assert_eq!(peer_for_mac("100.64.0.2=00:11:22:33:44:55", mac), None);
    }

    #[test]
    fn away_uses_relay() {
        assert_eq!(choose_path(true), WakePath::Direct);
        assert_eq!(choose_path(false), WakePath::Relay);
    }

    #[test]
    fn send_magic_packet_succeeds() {
        let mac = MacAddr::parse("11:22:33:44:55:66").unwrap();
        let recv = std::net::UdpSocket::bind("127.0.0.1:0").unwrap();
        recv.set_read_timeout(Some(std::time::Duration::from_secs(2)))
            .unwrap();
        let addr = recv.local_addr().unwrap();
        assert!(send_magic_packet_to(mac, &[addr]).is_ok());
        let mut buf = [0u8; 128];
        let (n, _) = recv.recv_from(&mut buf).unwrap();
        assert_eq!(n, 102);
        assert_eq!(&buf[..102], &magic_packet(mac));
    }
}
