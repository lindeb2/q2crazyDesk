import 'dart:convert';
import 'dart:math';

/// Pure helpers for q2crazyDesk Flutter UI. No FFI calls live here so
/// widget and unit tests can run without the native library.

bool isTailscalePeerId(String id) {
  final parts = id.split('.');
  if (parts.length != 4) return false;
  final a = int.tryParse(parts[0]);
  final b = int.tryParse(parts[1]);
  if (a != 100 || b == null) return false;
  return b >= 64 && b <= 127;
}

Set<String> parsePairedIds(String raw) {
  return raw.split(',').map((s) => s.trim()).where(isTailscalePeerId).toSet();
}

String encodePairedIds(Set<String> ids) {
  final sorted = ids.where(isTailscalePeerId).toList()..sort();
  return sorted.join(',');
}

String? macForPeer({
  required String peerId,
  required String deviceMacs,
  String storedMac = '',
}) {
  if (storedMac.trim().isNotEmpty) return storedMac.trim();
  for (final part in deviceMacs.split(',')) {
    final item = part.trim();
    if (item.isEmpty) continue;
    final eq = item.indexOf('=');
    if (eq <= 0) continue;
    final key = item.substring(0, eq).trim();
    final mac = item.substring(eq + 1).trim();
    if (key == peerId && mac.isNotEmpty) return mac;
  }
  return null;
}

enum Q2PlacementKind { beside, insideWindow, insideFullscreen, lent, inactive }

class Q2Placement {
  final Q2PlacementKind kind;
  final String host;
  final int hostMonitorIndex;
  final String monitorDevice;

  const Q2Placement({
    required this.kind,
    this.host = 'local',
    this.hostMonitorIndex = 0,
    this.monitorDevice = '',
  });

  String get label {
    switch (kind) {
      case Q2PlacementKind.beside:
        return 'Beside';
      case Q2PlacementKind.insideWindow:
        return 'Inside window';
      case Q2PlacementKind.insideFullscreen:
        return 'Inside fullscreen';
      case Q2PlacementKind.lent:
        return 'Lent';
      case Q2PlacementKind.inactive:
        return 'Inactive';
    }
  }

  String get optionValue {
    switch (kind) {
      case Q2PlacementKind.beside:
        return 'beside';
      case Q2PlacementKind.insideWindow:
        return 'inside-windowed';
      case Q2PlacementKind.insideFullscreen:
        return 'inside-fullscreen';
      case Q2PlacementKind.lent:
        return 'lent';
      case Q2PlacementKind.inactive:
        return 'inactive';
    }
  }

  dynamic toCanvasJson() {
    switch (kind) {
      case Q2PlacementKind.insideWindow:
        return {
          'Inside': {
            'host': host,
            'mode': 'Windowed',
            'window_mm': null,
          }
        };
      case Q2PlacementKind.insideFullscreen:
        return {
          'Inside': {
            'host': host,
            'mode': {
              'Fullscreen': {'host_monitor_index': hostMonitorIndex}
            },
            'window_mm': null,
          }
        };
      case Q2PlacementKind.lent:
        return {
          'Lent': {
            'borrower': host,
            'monitor': {
              'device': monitorDevice.isEmpty ? host : monitorDevice,
              'local_index': hostMonitorIndex,
            },
          }
        };
      case Q2PlacementKind.beside:
        return 'Beside';
      case Q2PlacementKind.inactive:
        return 'Inactive';
    }
  }

  static Q2Placement parse(dynamic raw) {
    if (raw == null) return const Q2Placement(kind: Q2PlacementKind.beside);
    if (raw is String) {
      final v = raw.trim();
      if (v == 'Inactive') {
        return const Q2Placement(kind: Q2PlacementKind.inactive);
      }
      if (v == 'Beside' || v.toLowerCase() == 'beside') {
        return const Q2Placement(kind: Q2PlacementKind.beside);
      }
      if (v == 'Inside:Fullscreen' ||
          v == 'inside-fullscreen' ||
          v.toLowerCase().contains('fullscreen')) {
        return const Q2Placement(kind: Q2PlacementKind.insideFullscreen);
      }
      if (v.startsWith('Inside') || v.toLowerCase().startsWith('inside')) {
        return const Q2Placement(kind: Q2PlacementKind.insideWindow);
      }
      if (v.startsWith('Lent') || v.toLowerCase() == 'lent') {
        return const Q2Placement(kind: Q2PlacementKind.lent);
      }
      return const Q2Placement(kind: Q2PlacementKind.beside);
    }
    if (raw is Map) {
      if (raw.containsKey('Inside')) {
        final inside = raw['Inside'];
        if (inside is Map) {
          final host = inside['host']?.toString() ?? 'local';
          final mode = inside['mode'];
          if (mode is Map && mode.containsKey('Fullscreen')) {
            final idx = (mode['Fullscreen'] is Map)
                ? ((mode['Fullscreen']['host_monitor_index'] as num?)
                        ?.toInt() ??
                    0)
                : 0;
            return Q2Placement(
              kind: Q2PlacementKind.insideFullscreen,
              host: host,
              hostMonitorIndex: idx,
            );
          }
          return Q2Placement(kind: Q2PlacementKind.insideWindow, host: host);
        }
        return const Q2Placement(kind: Q2PlacementKind.insideWindow);
      }
      if (raw.containsKey('Lent')) {
        final lent = raw['Lent'];
        var borrower = 'local';
        var monitorIndex = 0;
        var monitorDevice = '';
        if (lent is Map) {
          borrower = lent['borrower']?.toString() ?? 'local';
          final monitor = lent['monitor'];
          if (monitor is Map) {
            monitorIndex = (monitor['local_index'] as num?)?.toInt() ?? 0;
            monitorDevice = monitor['device']?.toString() ?? '';
          }
        }
        return Q2Placement(
          kind: Q2PlacementKind.lent,
          host: borrower,
          hostMonitorIndex: monitorIndex,
          monitorDevice: monitorDevice,
        );
      }
      if (raw.keys.isNotEmpty) {
        return parse(raw.keys.first.toString());
      }
    }
    return const Q2Placement(kind: Q2PlacementKind.beside);
  }
}

class Q2Monitor {
  final String device;
  final int index;
  String name;
  double xMm;
  double yMm;
  double widthMm;
  double heightMm;
  int widthPx;
  int heightPx;

  Q2Monitor({
    required this.device,
    required this.index,
    this.name = '',
    required this.xMm,
    required this.yMm,
    required this.widthMm,
    required this.heightMm,
    required this.widthPx,
    required this.heightPx,
  });

  String get id => '$device:$index';

  Map<String, dynamic> toCanvasJson() => {
        'id': {'device': device, 'local_index': index},
        'origin_mm': [xMm, yMm],
        'physical_mm': {'width': widthMm, 'height': heightMm},
        'pixels': {'width': widthPx, 'height': heightPx},
        'scale': 1.0,
        'override_physical_mm': null,
      };
}

class Q2CanvasView {
  final double scale;
  final double panX;
  final double panY;

  const Q2CanvasView(this.scale, this.panX, this.panY);
}

Q2CanvasView fitCanvasView(
  List<Q2Monitor> monitors, {
  required double width,
  required double height,
}) {
  if (monitors.isEmpty || width <= 0 || height <= 0) {
    return const Q2CanvasView(0.45, 0, 0);
  }
  const horizontalPadding = 96.0;
  const verticalPadding = 70.0;
  const originX = 48.0;
  const originY = 36.0;
  final minX = monitors.map((m) => m.xMm).reduce(min);
  final minY = monitors.map((m) => m.yMm).reduce(min);
  final maxX = monitors.map((m) => m.xMm + m.widthMm).reduce(max);
  final maxY = monitors.map((m) => m.yMm + m.heightMm).reduce(max);
  final contentWidth = max(1.0, maxX - minX);
  final contentHeight = max(1.0, maxY - minY);
  final scale = min(
    0.7,
    min((width - horizontalPadding) / contentWidth,
        (height - verticalPadding) / contentHeight),
  ).clamp(0.12, 0.7).toDouble();
  final panX = (width - contentWidth * scale) / 2 - originX - minX * scale;
  final panY = (height - contentHeight * scale) / 2 - originY - minY * scale;
  return Q2CanvasView(scale, panX, panY);
}

class Q2LayoutDoc {
  int version;
  String writer;
  List<Q2Monitor> monitors;
  Map<String, Q2Placement> placements;

  Q2LayoutDoc({
    this.version = 0,
    this.writer = 'local',
    List<Q2Monitor>? monitors,
    Map<String, Q2Placement>? placements,
  })  : monitors = monitors ?? [],
        placements = placements ?? {};

  Map<String, List<double>> origins() {
    final out = <String, List<double>>{};
    for (final m in monitors) {
      out[m.id] = [m.xMm, m.yMm];
    }
    return out;
  }
}

double _asDouble(dynamic v, [double fallback = 0]) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? fallback;
  return fallback;
}

int _asInt(dynamic v, [int fallback = 0]) {
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? fallback;
  return fallback;
}

Q2LayoutDoc parseLayoutDoc(String raw) {
  final doc = Q2LayoutDoc();
  if (raw.trim().isEmpty) return doc;
  try {
    final parsed = jsonDecode(raw);
    if (parsed is! Map) return doc;
    doc.version = _asInt(parsed['version']);
    doc.writer = parsed['writer']?.toString() ?? 'local';
    final data = parsed['value'] ?? parsed['data'] ?? parsed;
    if (data is! Map) return doc;
    final mons = data['monitors'];
    if (mons is List) {
      for (final item in mons) {
        if (item is! Map) continue;
        final id = item['id'];
        String device = 'unknown';
        int index = 0;
        if (id is Map) {
          device = id['device']?.toString() ?? 'unknown';
          index = _asInt(id['local_index']);
        }
        final origin = item['origin_mm'];
        double x = 0;
        double y = 0;
        if (origin is List && origin.length >= 2) {
          x = _asDouble(origin[0]);
          y = _asDouble(origin[1]);
        }
        final physical = item['physical_mm'];
        double wMm = 520;
        double hMm = 293;
        if (physical is Map) {
          wMm = _asDouble(physical['width'], 520);
          hMm = _asDouble(physical['height'], 293);
        }
        final pixels = item['pixels'];
        int wPx = 1920;
        int hPx = 1080;
        if (pixels is Map) {
          wPx = _asInt(pixels['width'], 1920);
          hPx = _asInt(pixels['height'], 1080);
        }
        doc.monitors.add(Q2Monitor(
          device: device,
          index: index,
          xMm: x,
          yMm: y,
          widthMm: wMm <= 0 ? 520 : wMm,
          heightMm: hMm <= 0 ? 293 : hMm,
          widthPx: wPx <= 0 ? 1920 : wPx,
          heightPx: hPx <= 0 ? 1080 : hPx,
        ));
      }
    }
    final pls = data['placements'];
    if (pls is Map) {
      pls.forEach((k, v) {
        doc.placements[k.toString()] = Q2Placement.parse(v);
      });
    }
  } catch (_) {
    return Q2LayoutDoc();
  }
  return doc;
}

List<Map<String, dynamic>> computeEdgeLinks(List<Q2Monitor> monitors,
    {double gapMm = 20}) {
  final links = <Map<String, dynamic>>[];
  for (var i = 0; i < monitors.length; i++) {
    for (var j = 0; j < monitors.length; j++) {
      if (i == j) continue;
      final a = monitors[i];
      final b = monitors[j];
      final aRight = a.xMm + a.widthMm;
      final bRight = b.xMm + b.widthMm;
      final aBottom = a.yMm + a.heightMm;
      final bBottom = b.yMm + b.heightMm;

      if ((b.xMm - aRight).abs() <= gapMm) {
        final y0 = max(a.yMm, b.yMm);
        final y1 = min(aBottom, bBottom);
        if (y1 > y0) {
          links.add({
            'from': {'device': a.device, 'local_index': a.index},
            'from_edge': 'Right',
            'from_along0': y0 - a.yMm,
            'from_along1': y1 - a.yMm,
            'to': {'device': b.device, 'local_index': b.index},
            'to_edge': 'Left',
          });
          links.add({
            'from': {'device': b.device, 'local_index': b.index},
            'from_edge': 'Left',
            'from_along0': y0 - b.yMm,
            'from_along1': y1 - b.yMm,
            'to': {'device': a.device, 'local_index': a.index},
            'to_edge': 'Right',
          });
        }
      }
      if ((b.yMm - aBottom).abs() <= gapMm) {
        final x0 = max(a.xMm, b.xMm);
        final x1 = min(aRight, bRight);
        if (x1 > x0) {
          links.add({
            'from': {'device': a.device, 'local_index': a.index},
            'from_edge': 'Bottom',
            'from_along0': x0 - a.xMm,
            'from_along1': x1 - a.xMm,
            'to': {'device': b.device, 'local_index': b.index},
            'to_edge': 'Top',
          });
          links.add({
            'from': {'device': b.device, 'local_index': b.index},
            'from_edge': 'Top',
            'from_along0': x0 - b.xMm,
            'from_along1': x1 - b.xMm,
            'to': {'device': a.device, 'local_index': a.index},
            'to_edge': 'Bottom',
          });
        }
      }
    }
  }
  return links;
}

String encodeLayoutDoc({
  required int version,
  required String writer,
  required List<Q2Monitor> monitors,
  required Map<String, Q2Placement> placements,
}) {
  final canvas = {
    'monitors': monitors.map((m) => m.toCanvasJson()).toList(),
    'placements': {
      for (final e in placements.entries) e.key: e.value.toCanvasJson(),
    },
    'links': computeEdgeLinks(monitors),
    'version': version,
  };
  return jsonEncode({
    'writer': writer,
    'version': version,
    'value': canvas,
    'data': canvas,
  });
}

List<Map<String, dynamic>> parsePanelList(String raw) {
  if (raw.trim().isEmpty) return [];
  try {
    final parsed = jsonDecode(raw);
    if (parsed is! List) return [];
    return parsed
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  } catch (_) {
    return [];
  }
}

void applyPanelSize(Q2Monitor monitor, Map<String, dynamic> panel) {
  final wPx = _asInt(panel['width'], monitor.widthPx);
  final hPx = _asInt(panel['height'], monitor.heightPx);
  var wMm = _asDouble(panel['width_mm']);
  var hMm = _asDouble(panel['height_mm']);
  if (wMm <= 0) wMm = wPx * 25.4 / 96.0;
  if (hMm <= 0) hMm = hPx * 25.4 / 96.0;
  monitor.widthPx = wPx;
  monitor.heightPx = hPx;
  monitor.widthMm = wMm;
  monitor.heightMm = hMm;
}

String displayNameFor({
  required String id,
  String hostname = '',
  String alias = '',
}) {
  if (hostname.trim().isNotEmpty) return hostname.trim();
  if (alias.trim().isNotEmpty) return alias.trim();
  return id;
}

String pairingHint({required String name, required bool paired}) {
  if (paired) {
    return 'Paired on this computer. Confirm Pair on $name as well.';
  }
  return 'Pair $name here, then open q2crazyDesk on $name and pair this computer.';
}

String tailscaleBannerText(String netError) {
  if (netError.trim().isEmpty) return '';
  final lower = netError.toLowerCase();
  if (lower.contains('not running')) {
    return 'Tailscale is not running. Install it from tailscale.com/download, sign in, and keep it connected.';
  }
  if (lower.contains('did not answer') || lower.contains('timed out')) {
    return 'Tailscale did not answer. Check that it is running and signed in.';
  }
  return netError;
}

bool isTailscaleDown(String netError) => netError.trim().isNotEmpty;
