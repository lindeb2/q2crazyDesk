//! Last-writer-wins documents for layout, profiles, and settings (R-LAYOUT-7).

pub mod service;

use q2_layout::DeviceId;
use serde::{de::DeserializeOwned, Deserialize, Serialize};

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Versioned<T> {
    pub version: u64,
    pub writer: DeviceId,
    pub value: T,
}

impl<T> Versioned<T> {
    pub fn new(writer: DeviceId, value: T) -> Self {
        Self {
            version: 1,
            writer,
            value,
        }
    }

    pub fn bump(&mut self, writer: DeviceId, value: T) {
        self.version = self.version.saturating_add(1);
        self.writer = writer;
        self.value = value;
    }

    /// Keep `incoming` when its version is higher, or when versions tie and
    /// the incoming writer id is greater. Returns true if we replaced ours.
    pub fn merge_incoming(&mut self, incoming: Self) -> bool
    where
        T: Clone,
    {
        let take = incoming.version > self.version
            || (incoming.version == self.version && incoming.writer > self.writer);
        if take {
            *self = incoming;
            true
        } else {
            false
        }
    }
}

pub fn encode<T: Serialize>(doc: &Versioned<T>) -> Result<Vec<u8>, serde_json::Error> {
    serde_json::to_vec(doc)
}

pub fn decode<T: DeserializeOwned>(bytes: &[u8]) -> Result<Versioned<T>, serde_json::Error> {
    serde_json::from_slice(bytes)
}

#[cfg(test)]
mod tests {
    use q2_layout::Canvas;

    use super::*;

    fn id(s: &str) -> DeviceId {
        DeviceId(s.into())
    }

    #[test]
    fn higher_version_wins() {
        let mut local = Versioned::new(id("win1"), 1u32);
        let mut remote = Versioned::new(id("mac"), 1u32);
        remote.version = 3;
        remote.value = 9;
        assert!(local.merge_incoming(remote));
        assert_eq!(local.value, 9);
        assert_eq!(local.version, 3);
    }

    #[test]
    fn stale_incoming_dropped() {
        let mut local = Versioned::new(id("win1"), Canvas::new());
        local.version = 5;
        let incoming = Versioned::new(id("mac"), Canvas::new());
        assert!(!local.merge_incoming(incoming));
        assert_eq!(local.version, 5);
    }

    #[test]
    fn flutter_layout_document_round_trips() {
        let raw = r#"{
            "writer": "local",
            "version": 3,
            "value": {
                "monitors": [
                    {
                        "id": {"device": "local", "local_index": 0},
                        "origin_mm": [0.0, 0.0],
                        "physical_mm": {"width": 520.0, "height": 293.0},
                        "pixels": {"width": 1920, "height": 1080},
                        "scale": 1.0,
                        "override_physical_mm": null
                    },
                    {
                        "id": {"device": "100.64.0.2", "local_index": 0},
                        "origin_mm": [540.0, 10.0],
                        "physical_mm": {"width": 520.0, "height": 293.0},
                        "pixels": {"width": 1920, "height": 1080},
                        "scale": 1.0,
                        "override_physical_mm": null
                    }
                ],
                "placements": {
                    "100.64.0.2": "Beside",
                    "100.64.0.3": {
                        "Inside": {
                            "host": "local",
                            "mode": "Windowed",
                            "window_mm": null
                        }
                    },
                    "100.64.0.4": {
                        "Inside": {
                            "host": "local",
                            "mode": {"Fullscreen": {"host_monitor_index": 1}},
                            "window_mm": null
                        }
                    },
                    "100.64.0.5": {
                        "Lent": {
                            "borrower": "100.64.0.5",
                            "monitor": {"device": "local", "local_index": 0}
                        }
                    },
                    "100.64.0.6": "Inactive"
                },
                "links": [
                    {
                        "from": {"device": "local", "local_index": 0},
                        "from_edge": "Right",
                        "from_along0": 0.0,
                        "from_along1": 293.0,
                        "to": {"device": "100.64.0.2", "local_index": 0},
                        "to_edge": "Left"
                    }
                ],
                "version": 3
            },
            "data": {}
        }"#;
        let doc: Versioned<Canvas> = serde_json::from_str(raw).unwrap();
        assert_eq!(doc.version, 3);
        assert_eq!(doc.writer.0, "local");
        assert_eq!(doc.value.monitors.len(), 2);
        assert_eq!(doc.value.monitors[1].origin_mm, (540.0, 10.0));
        assert_eq!(doc.value.links.len(), 1);
        assert_eq!(doc.value.links[0].from_edge, q2_layout::Edge::Right);
        assert!(matches!(
            doc.value.placement(&q2_layout::DeviceId("100.64.0.2".into())),
            q2_layout::Placement::Beside
        ));
        assert!(matches!(
            doc.value.placement(&q2_layout::DeviceId("100.64.0.3".into())),
            q2_layout::Placement::Inside {
                mode: q2_layout::InsideMode::Windowed,
                ..
            }
        ));
        assert!(matches!(
            doc.value.placement(&q2_layout::DeviceId("100.64.0.4".into())),
            q2_layout::Placement::Inside {
                mode: q2_layout::InsideMode::Fullscreen {
                    host_monitor_index: 1
                },
                ..
            }
        ));
        assert!(matches!(
            doc.value.placement(&q2_layout::DeviceId("100.64.0.5".into())),
            q2_layout::Placement::Lent { .. }
        ));
        assert!(matches!(
            doc.value.placement(&q2_layout::DeviceId("100.64.0.6".into())),
            q2_layout::Placement::Inactive
        ));
        assert!(q2_layout::canvas_acceptable(&doc.value));
    }

    #[test]
    fn tie_breaks_on_writer_id() {
        let mut a = Versioned {
            version: 2,
            writer: id("mac"),
            value: 1u32,
        };
        let b = Versioned {
            version: 2,
            writer: id("win1"),
            value: 7u32,
        };
        assert!(a.merge_incoming(b));
        assert_eq!(a.value, 7);
    }
}
