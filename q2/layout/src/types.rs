use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub struct DeviceId(pub String);

#[derive(Clone, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct MonitorId {
    pub device: DeviceId,
    pub local_index: u32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum Edge {
    Left,
    Right,
    Top,
    Bottom,
}

impl Edge {
    pub fn opposite(self) -> Self {
        match self {
            Edge::Left => Edge::Right,
            Edge::Right => Edge::Left,
            Edge::Top => Edge::Bottom,
            Edge::Bottom => Edge::Top,
        }
    }

    pub fn is_vertical(self) -> bool {
        matches!(self, Edge::Left | Edge::Right)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct SizeMm {
    pub width: f64,
    pub height: f64,
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct SizePx {
    pub width: u32,
    pub height: u32,
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
pub struct RectMm {
    pub x: f64,
    pub y: f64,
    pub w: f64,
    pub h: f64,
}

impl RectMm {
    pub fn right(self) -> f64 {
        self.x + self.w
    }

    pub fn bottom(self) -> f64 {
        self.y + self.h
    }

    pub fn contains(self, p: (f64, f64), eps: f64) -> bool {
        p.0 >= self.x - eps
            && p.0 <= self.right() + eps
            && p.1 >= self.y - eps
            && p.1 <= self.bottom() + eps
    }

    pub fn overlap_1d(a0: f64, a1: f64, b0: f64, b1: f64) -> Option<(f64, f64)> {
        let lo = a0.max(b0);
        let hi = a1.min(b1);
        if hi > lo {
            Some((lo, hi))
        } else {
            None
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Monitor {
    pub id: MonitorId,
    /// Top-left of the panel on the shared canvas, in millimetres.
    pub origin_mm: (f64, f64),
    pub physical_mm: SizeMm,
    pub pixels: SizePx,
    /// Windows per-monitor scale or macOS backing-scale (1.0, 1.25, 2.0, …).
    pub scale: f64,
    pub override_physical_mm: Option<SizeMm>,
}

impl Monitor {
    pub fn effective_mm(&self) -> SizeMm {
        self.override_physical_mm.unwrap_or(self.physical_mm)
    }

    pub fn rect(&self) -> RectMm {
        let s = self.effective_mm();
        RectMm {
            x: self.origin_mm.0,
            y: self.origin_mm.1,
            w: s.width,
            h: s.height,
        }
    }

    pub fn to_canvas(&self, local_mm: (f64, f64)) -> (f64, f64) {
        (
            self.origin_mm.0 + local_mm.0,
            self.origin_mm.1 + local_mm.1,
        )
    }

    pub fn from_canvas(&self, canvas_mm: (f64, f64)) -> (f64, f64) {
        (
            canvas_mm.0 - self.origin_mm.0,
            canvas_mm.1 - self.origin_mm.1,
        )
    }

    /// Logical pixels (what the OS reports after scaling) → local millimetres.
    pub fn px_to_local_mm(&self, px: (f64, f64)) -> (f64, f64) {
        let s = self.effective_mm();
        let w = self.pixels.width.max(1) as f64;
        let h = self.pixels.height.max(1) as f64;
        (px.0 / w * s.width, px.1 / h * s.height)
    }

    pub fn local_mm_to_px(&self, mm: (f64, f64)) -> (f64, f64) {
        let s = self.effective_mm();
        let w = self.pixels.width.max(1) as f64;
        let h = self.pixels.height.max(1) as f64;
        (
            mm.0 / s.width.max(1e-6) * w,
            mm.1 / s.height.max(1e-6) * h,
        )
    }
}

/// Along-edge range is local millimetres: from the top on a vertical edge,
/// from the left on a horizontal edge.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct EdgeLink {
    pub from: MonitorId,
    pub from_edge: Edge,
    pub from_along0: f64,
    pub from_along1: f64,
    pub to: MonitorId,
    pub to_edge: Edge,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum InsideMode {
    Windowed,
    Fullscreen { host_monitor_index: u32 },
    ChosenMonitor { host_monitor_index: u32 },
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub enum Placement {
    Beside,
    Inactive,
    Inside {
        host: DeviceId,
        mode: InsideMode,
        /// Windowed Inside region in the host monitor's local millimetres.
        window_mm: Option<RectMm>,
    },
    Lent {
        borrower: DeviceId,
        monitor: MonitorId,
    },
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct Canvas {
    pub monitors: Vec<Monitor>,
    pub placements: BTreeMap<DeviceId, Placement>,
    pub links: Vec<EdgeLink>,
    pub version: u64,
}

impl Canvas {
    pub fn new() -> Self {
        Self {
            monitors: Vec::new(),
            placements: BTreeMap::new(),
            links: Vec::new(),
            version: 0,
        }
    }

    pub fn monitor(&self, id: &MonitorId) -> Option<&Monitor> {
        self.monitors.iter().find(|m| m.id == *id)
    }

    pub fn monitors_of<'a>(&'a self, device: &'a DeviceId) -> impl Iterator<Item = &'a Monitor> {
        self.monitors.iter().filter(move |m| m.id.device == *device)
    }

    pub fn placement(&self, device: &DeviceId) -> Placement {
        self.placements
            .get(device)
            .cloned()
            .unwrap_or(Placement::Beside)
    }
}

impl Default for Canvas {
    fn default() -> Self {
        Self::new()
    }
}

const MAX_MONITORS: usize = 32;
const MAX_LINKS: usize = 128;
const MAX_ID: usize = 64;

fn finite_coord(v: f64) -> bool {
    v.is_finite() && v.abs() <= 100_000.0
}

fn finite_size(v: f64) -> bool {
    v.is_finite() && v > 0.0 && v <= 10_000.0
}

fn id_ok(id: &str) -> bool {
    !id.is_empty() && id.len() <= MAX_ID
}

/// Reject a canvas a peer could use to break crossing math or exhaust memory.
/// Empty canvases are rejected: a sync must not wipe the local monitors.
pub fn canvas_acceptable(canvas: &Canvas) -> bool {
    if canvas.monitors.is_empty()
        || canvas.monitors.len() > MAX_MONITORS
        || canvas.links.len() > MAX_LINKS
        || canvas.placements.len() > MAX_MONITORS
    {
        return false;
    }
    for (i, monitor) in canvas.monitors.iter().enumerate() {
        if !id_ok(&monitor.id.device.0) {
            return false;
        }
        if canvas.monitors[..i].iter().any(|other| other.id == monitor.id) {
            return false;
        }
        if !finite_coord(monitor.origin_mm.0) || !finite_coord(monitor.origin_mm.1) {
            return false;
        }
        let mm = monitor.effective_mm();
        if !finite_size(mm.width) || !finite_size(mm.height) {
            return false;
        }
        if monitor.pixels.width == 0
            || monitor.pixels.height == 0
            || monitor.pixels.width > 16_384
            || monitor.pixels.height > 16_384
        {
            return false;
        }
        if !monitor.scale.is_finite() || monitor.scale <= 0.0 || monitor.scale > 8.0 {
            return false;
        }
        if let Some(over) = monitor.override_physical_mm {
            if !finite_size(over.width) || !finite_size(over.height) {
                return false;
            }
        }
    }
    for link in &canvas.links {
        if canvas.monitor(&link.from).is_none() || canvas.monitor(&link.to).is_none() {
            return false;
        }
        if !link.from_along0.is_finite()
            || !link.from_along1.is_finite()
            || link.from_along1 < link.from_along0
        {
            return false;
        }
    }
    for (device, placement) in &canvas.placements {
        if !id_ok(&device.0) {
            return false;
        }
        match placement {
            Placement::Beside | Placement::Inactive => {}
            Placement::Inside {
                host, window_mm, ..
            } => {
                if !id_ok(&host.0) {
                    return false;
                }
                if let Some(rect) = window_mm {
                    if ![rect.x, rect.y, rect.w, rect.h]
                        .iter()
                        .all(|v| v.is_finite())
                    {
                        return false;
                    }
                }
            }
            Placement::Lent { borrower, monitor } => {
                if !id_ok(&borrower.0) || !id_ok(&monitor.device.0) {
                    return false;
                }
            }
        }
    }
    true
}

#[cfg(test)]
mod acceptable_tests {
    use super::*;

    fn monitor(device: &str) -> Monitor {
        Monitor {
            id: MonitorId {
                device: DeviceId(device.to_owned()),
                local_index: 0,
            },
            origin_mm: (0.0, 0.0),
            physical_mm: SizeMm {
                width: 500.0,
                height: 300.0,
            },
            pixels: SizePx {
                width: 1920,
                height: 1080,
            },
            scale: 1.0,
            override_physical_mm: None,
        }
    }

    #[test]
    fn rejects_empty_nan_and_dangling_links() {
        assert!(!canvas_acceptable(&Canvas::new()));
        let mut ok = Canvas::new();
        ok.monitors.push(monitor("local"));
        assert!(canvas_acceptable(&ok));
        let mut nan = ok.clone();
        nan.monitors[0].origin_mm.0 = f64::NAN;
        assert!(!canvas_acceptable(&nan));
        let mut dangling = ok;
        dangling.links.push(EdgeLink {
            from: MonitorId {
                device: DeviceId("local".into()),
                local_index: 0,
            },
            from_edge: Edge::Right,
            from_along0: 0.0,
            from_along1: 10.0,
            to: MonitorId {
                device: DeviceId("missing".into()),
                local_index: 0,
            },
            to_edge: Edge::Left,
        });
        assert!(!canvas_acceptable(&dangling));
    }
}
