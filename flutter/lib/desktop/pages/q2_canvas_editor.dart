import 'dart:math';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/q2/q2_models.dart';
import 'package:flutter_hbb/desktop/q2/q2_theme.dart';
import 'package:flutter_hbb/desktop/q2/q2_workspace_chrome.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';

const double kCanvasOriginX = 48.0;
const double kCanvasOriginY = 36.0;
const double kCanvasPeerGapMm = 8.0;
const double kCanvasDetachedMm = 120.0;

Size canvasTileSize(Q2Monitor monitor, double scale) {
  return Size(
    max(1.0, monitor.widthMm * scale),
    max(1.0, monitor.heightMm * scale),
  );
}

Rect canvasMonitorRect(
  Q2Monitor monitor, {
  required double scale,
  required Offset pan,
}) {
  final size = canvasTileSize(monitor, scale);
  return Rect.fromLTWH(
    kCanvasOriginX + monitor.xMm * scale + pan.dx,
    kCanvasOriginY + monitor.yMm * scale + pan.dy,
    size.width,
    size.height,
  );
}

bool canvasTilesOverlap(Rect a, Rect b) => a.overlaps(b);

bool canvasTileIsCompact(Size size) => size.width < 128 || size.height < 86;

Offset defaultPeerOriginMm(
  List<Q2Monitor> monitors, {
  double gapMm = kCanvasPeerGapMm,
}) {
  final locals = monitors.where((m) => m.device == 'local').toList();
  final pool = locals.isNotEmpty ? locals : monitors;
  if (pool.isEmpty) return Offset(gapMm, 0);
  final right = pool.map((m) => m.xMm + m.widthMm).reduce(max);
  final top = pool.map((m) => m.yMm).reduce(min);
  return Offset(right + gapMm, top);
}

bool monitorNearCluster(
  Q2Monitor peer,
  List<Q2Monitor> locals, {
  double slackMm = kCanvasDetachedMm,
}) {
  if (locals.isEmpty) return true;
  final left = locals.map((m) => m.xMm).reduce(min) - slackMm;
  final top = locals.map((m) => m.yMm).reduce(min) - slackMm;
  final right = locals.map((m) => m.xMm + m.widthMm).reduce(max) + slackMm;
  final bottom = locals.map((m) => m.yMm + m.heightMm).reduce(max) + slackMm;
  final peerRight = peer.xMm + peer.widthMm;
  final peerBottom = peer.yMm + peer.heightMm;
  return peer.xMm < right &&
      peerRight > left &&
      peer.yMm < bottom &&
      peerBottom > top;
}

/// Canvas Editor for physical monitor layout, snapping, and placements
/// (R-UI-2, R-LAYOUT-1, R-LAYOUT-8, R-PLACE-5).
class Q2CanvasEditor extends StatefulWidget {
  const Q2CanvasEditor({Key? key}) : super(key: key);

  @override
  State<Q2CanvasEditor> createState() => Q2CanvasEditorState();
}

class Q2CanvasEditorState extends State<Q2CanvasEditor> {
  final List<Q2Monitor> _monitors = [];
  final Map<String, Q2Placement> _placements = {};
  final Set<String> _activeDevices = {'local'};
  int _version = 0;
  String _activeProfile = 'This computer';
  double _scale = 0.45;
  Offset _pan = Offset.zero;
  bool _needsFit = true;
  bool _fitScheduled = false;
  bool _viewLocked = false;
  Size? _fittedFor;
  final Map<String, List<double>> _savedOrigins = {};
  String? _draggingId;
  Set<String> _paired = {};

  Set<String> get activeDevices => Set.unmodifiable(_activeDevices);

  Map<String, Q2Placement> get placements => Map.unmodifiable(_placements);

  void syncPairing() {
    final before = _paired;
    _paired = parsePairedIds(_safeOption('q2-paired'));
    if (before.length == _paired.length && before.containsAll(_paired)) {
      return;
    }
    _syncPeersToMonitors();
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    gFFI.lanPeersModel.addListener(_onPeersChanged);
    _loadLayout();
    platformFFI.registerEventHandler('q2_layout_updated', 'q2_canvas_editor',
        (evt) async {
      if (mounted) {
        _loadLayout();
      }
    });
  }

  @override
  void dispose() {
    gFFI.lanPeersModel.removeListener(_onPeersChanged);
    platformFFI.unregisterEventHandler('q2_layout_updated', 'q2_canvas_editor');
    super.dispose();
  }

  void _onPeersChanged() {
    _syncPeersToMonitors();
    if (mounted) setState(() {});
  }

  Q2Placement placementOf(String device) =>
      _placements[device] ?? const Q2Placement(kind: Q2PlacementKind.beside);

  void setPlacement(String device, Q2Placement placement) {
    setState(() {
      _placements[device] = placement;
      if (placement.kind == Q2PlacementKind.inactive) {
        _activeDevices.remove(device);
      } else {
        _activeDevices.add(device);
      }
    });
    bind.mainSetOption(
        key: 'q2-placement-$device', value: placement.optionValue);
    _saveAndSync();
  }

  void setDeviceSessionActive(String device, bool active) {
    setState(() {
      _needsFit = true;
      if (active) {
        _activeDevices.add(device);
        if (_placements[device] == null ||
            _placements[device]!.kind == Q2PlacementKind.inactive) {
          _placements[device] = const Q2Placement(kind: Q2PlacementKind.beside);
        }
        if (!_monitors.any((m) => m.device == device)) {
          _addPeerMonitor(device);
        }
      } else {
        _activeDevices.remove(device);
        _placements[device] = const Q2Placement(kind: Q2PlacementKind.inactive);
      }
    });
    _saveAndSync();
  }

  void _addPeerMonitor(String device) {
    Peer? peer;
    for (final p in gFFI.lanPeersModel.peers) {
      if (p.id == device) {
        peer = p;
        break;
      }
    }
    final peerName = displayNameFor(
      id: device,
      hostname: peer?.hostname ?? '',
      alias: peer?.alias ?? '',
    );
    final saved = _savedOrigins['$device:0'];
    final fallback = defaultPeerOriginMm(_monitors);
    _monitors.add(Q2Monitor(
      device: device,
      index: 0,
      name: peerName,
      xMm: saved != null ? saved[0] : fallback.dx,
      yMm: saved != null ? saved[1] : fallback.dy,
      widthMm: 520.0,
      heightMm: 293.0,
      widthPx: 1920,
      heightPx: 1080,
    ));
  }

  void _placeDetachedPeersBesideLocal() {
    final locals = _monitors.where((m) => m.device == 'local').toList();
    if (locals.isEmpty) return;
    var right = locals.map((m) => m.xMm + m.widthMm).reduce(max);
    final top = locals.map((m) => m.yMm).reduce(min);
    for (final peer in _monitors.where((m) => m.device != 'local')) {
      if (monitorNearCluster(peer, locals)) {
        right = max(right, peer.xMm + peer.widthMm);
        continue;
      }
      peer.xMm = right + kCanvasPeerGapMm;
      peer.yMm = top;
      right = peer.xMm + peer.widthMm;
    }
  }

  void _applyLocalPanelOrigins(List<Map<String, dynamic>> panels) {
    if (panels.isEmpty) return;
    Map<String, dynamic>? anchor;
    for (final panel in panels) {
      final x = (panel['x'] as num?)?.toInt() ?? 0;
      final y = (panel['y'] as num?)?.toInt() ?? 0;
      final w = (panel['width'] as num?)?.toInt() ?? 0;
      final h = (panel['height'] as num?)?.toInt() ?? 0;
      if (x <= 0 && y <= 0 && x + w > 0 && y + h > 0) {
        anchor = panel;
        break;
      }
    }
    anchor ??= panels.reduce((a, b) {
      final ay = (a['y'] as num?)?.toInt() ?? 0;
      final by = (b['y'] as num?)?.toInt() ?? 0;
      if (ay != by) return ay <= by ? a : b;
      final ax = (a['x'] as num?)?.toInt() ?? 0;
      final bx = (b['x'] as num?)?.toInt() ?? 0;
      return ax <= bx ? a : b;
    });
    final ax = (anchor['x'] as num?)?.toDouble() ?? 0;
    final ay = (anchor['y'] as num?)?.toDouble() ?? 0;
    final aw = max(1, (anchor['width'] as num?)?.toInt() ?? 1);
    final ah = max(1, (anchor['height'] as num?)?.toInt() ?? 1);
    var awMm = (anchor['width_mm'] as num?)?.toDouble() ?? 0;
    var ahMm = (anchor['height_mm'] as num?)?.toDouble() ?? 0;
    if (awMm <= 0) awMm = aw * 25.4 / 96.0;
    if (ahMm <= 0) ahMm = ah * 25.4 / 96.0;
    final mmPerPxX = awMm / aw;
    final mmPerPxY = ahMm / ah;
    for (final monitor in _monitors.where((m) => m.device == 'local')) {
      if (_savedOrigins.containsKey(monitor.id)) continue;
      Map<String, dynamic>? panel;
      for (final item in panels) {
        if (((item['index'] as num?)?.toInt() ?? 0) == monitor.index) {
          panel = item;
          break;
        }
      }
      if (panel == null) continue;
      final px = (panel['x'] as num?)?.toDouble() ?? 0;
      final py = (panel['y'] as num?)?.toDouble() ?? 0;
      monitor.xMm = (px - ax) * mmPerPxX;
      monitor.yMm = (py - ay) * mmPerPxY;
    }
  }

  void _syncPeersToMonitors() {
    _paired = parsePairedIds(_safeOption('q2-paired'));
    final lanPeers =
        gFFI.lanPeersModel.peers.where((p) => isTailscalePeerId(p.id)).toList();
    var changed = false;
    _monitors.removeWhere((monitor) {
      if (monitor.device == 'local') return false;
      final visible = _paired.contains(monitor.device) &&
          lanPeers.any((p) => p.id == monitor.device);
      if (!visible) {
        _activeDevices.remove(monitor.device);
        changed = true;
      }
      return !visible;
    });
    for (final peer in lanPeers) {
      if (!_paired.contains(peer.id)) continue;
      if (!_monitors.any((m) => m.device == peer.id)) {
        _addPeerMonitor(peer.id);
        _placements.putIfAbsent(
            peer.id, () => const Q2Placement(kind: Q2PlacementKind.beside));
        _activeDevices.add(peer.id);
        changed = true;
      }
    }
    if (changed) {
      _placeDetachedPeersBesideLocal();
      _needsFit = true;
      _viewLocked = false;
      _updateProfileIndicator();
    }
  }

  String _safeOption(String key) {
    try {
      return bind.mainGetOptionSync(key: key);
    } catch (_) {
      return '';
    }
  }

  void _loadLayout() {
    _needsFit = true;
    _viewLocked = false;
    _savedOrigins.clear();
    _paired = parsePairedIds(_safeOption('q2-paired'));
    final parsed = parseLayoutDoc(_safeOption('q2-layout-doc'));
    _version = parsed.version;
    _savedOrigins.addAll(parsed.origins());
    _placements
      ..clear()
      ..addAll(parsed.placements);

    _monitors.clear();
    _activeDevices
      ..clear()
      ..add('local');

    final localPanels = parsePanelList(_safeOption('q2-local-panels'));
    if (localPanels.isNotEmpty) {
      for (final p in localPanels) {
        final idx = (p['index'] as num?)?.toInt() ?? 0;
        final monitor = Q2Monitor(
          device: 'local',
          index: idx,
          name: 'Screen ${idx + 1}',
          xMm: 0,
          yMm: 0,
          widthMm: 597,
          heightMm: 336,
          widthPx: 2560,
          heightPx: 1440,
        );
        applyPanelSize(monitor, p);
        final saved = _savedOrigins['local:$idx'];
        monitor.xMm =
            saved != null ? saved[0] : (idx * (monitor.widthMm + 8.0));
        monitor.yMm = saved != null ? saved[1] : 0.0;
        _monitors.add(monitor);
      }
      _applyLocalPanelOrigins(localPanels);
    } else {
      final saved = _savedOrigins['local:0'];
      _monitors.add(Q2Monitor(
        device: 'local',
        index: 0,
        name: 'Main display',
        xMm: saved != null ? saved[0] : 0.0,
        yMm: saved != null ? saved[1] : 0.0,
        widthMm: 597.0,
        heightMm: 336.0,
        widthPx: 2560,
        heightPx: 1440,
      ));
    }

    final lanPeers =
        gFFI.lanPeersModel.peers.where((p) => isTailscalePeerId(p.id)).toList();
    for (final peer in lanPeers) {
      if (!_paired.contains(peer.id)) continue;
      final current = _placements[peer.id];
      if (current == null || current.kind != Q2PlacementKind.inactive) {
        _activeDevices.add(peer.id);
        _placements.putIfAbsent(
            peer.id, () => const Q2Placement(kind: Q2PlacementKind.beside));
      }
      _addPeerMonitor(peer.id);
    }
    _placeDetachedPeersBesideLocal();

    Future.microtask(() async {
      for (final peer in lanPeers) {
        if (!peer.online) continue;
        String peerRaw;
        try {
          peerRaw =
              await bind.mainGetOption(key: 'q2-peer-monitors:${peer.id}');
        } catch (_) {
          continue;
        }
        final list = parsePanelList(peerRaw);
        if (list.isEmpty || !mounted) continue;
        for (final m in _monitors) {
          if (m.device == peer.id && m.index == 0) {
            applyPanelSize(m, list[0]);
          }
        }
        if (mounted) setState(() => _needsFit = true);
      }
    });

    _updateProfileIndicator();
    if (mounted) setState(() {});
  }

  void _updateProfileIndicator() {
    final names = <String>[];
    for (final m in _monitors) {
      if (m.device == 'local') {
        if (!names.contains('This computer')) names.add('This computer');
      } else if (!names.contains(m.name.isNotEmpty ? m.name : m.device)) {
        names.add(m.name.isNotEmpty ? m.name : m.device);
      }
    }
    _activeProfile = names.isEmpty ? 'This computer' : names.join(' · ');
  }

  void _checkBesideOrInside(Q2Monitor moving) {
    if (moving.device == 'local') return;
    if (placementOf(moving.device).kind == Q2PlacementKind.lent) {
      _snapMonitor(moving);
      return;
    }

    Q2Monitor? host;
    var maxOverlap = 0.0;
    for (final other in _monitors) {
      if (other.device != 'local') continue;
      final x0 = max(moving.xMm, other.xMm);
      final x1 = min(moving.xMm + moving.widthMm, other.xMm + other.widthMm);
      final y0 = max(moving.yMm, other.yMm);
      final y1 = min(moving.yMm + moving.heightMm, other.yMm + other.heightMm);
      if (x1 > x0 && y1 > y0) {
        final area = (x1 - x0) * (y1 - y0);
        if (area > maxOverlap) {
          maxOverlap = area;
          host = other;
        }
      }
    }

    final movingArea = max(1.0, moving.widthMm * moving.heightMm);
    if (host != null && (maxOverlap / movingArea) > 0.40) {
      final current = placementOf(moving.device);
      if (current.kind != Q2PlacementKind.insideWindow &&
          current.kind != Q2PlacementKind.insideFullscreen) {
        _placements[moving.device] = Q2Placement(
          kind: Q2PlacementKind.insideWindow,
          host: 'local',
          hostMonitorIndex: host.index,
        );
        bind.mainSetOption(
            key: 'q2-placement-${moving.device}', value: 'inside-windowed');
      }
    } else {
      if (placementOf(moving.device).kind == Q2PlacementKind.insideWindow ||
          placementOf(moving.device).kind == Q2PlacementKind.insideFullscreen) {
        _placements[moving.device] =
            const Q2Placement(kind: Q2PlacementKind.beside);
        bind.mainSetOption(
            key: 'q2-placement-${moving.device}', value: 'beside');
      }
      _snapMonitor(moving);
    }
  }

  void _snapMonitor(Q2Monitor moving) {
    const snapThresholdMm = 20.0;
    const gapMm = 8.0;

    for (final other in _monitors) {
      if (identical(other, moving)) continue;

      final movingLeftToOtherRight =
          (moving.xMm - (other.xMm + other.widthMm + gapMm)).abs();
      if (movingLeftToOtherRight < snapThresholdMm) {
        moving.xMm = other.xMm + other.widthMm + gapMm;
      }

      final movingRightToOtherLeft =
          ((moving.xMm + moving.widthMm + gapMm) - other.xMm).abs();
      if (movingRightToOtherLeft < snapThresholdMm) {
        moving.xMm = other.xMm - moving.widthMm - gapMm;
      }

      if ((moving.yMm - other.yMm).abs() < snapThresholdMm) {
        moving.yMm = other.yMm;
      }
    }
  }

  Future<void> _saveAndSync() async {
    _version += 1;
    final rawJson = encodeLayoutDoc(
      version: _version,
      writer: 'local',
      monitors: _monitors,
      placements: _placements,
    );
    try {
      await bind.mainSetOption(key: 'q2-layout-doc', value: rawJson);
    } catch (e) {
      debugPrint('Failed to save q2-layout-doc: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildToolbar(context),
        Expanded(child: _buildCanvas(context)),
      ],
    );
  }

  Widget _buildToolbar(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      decoration: BoxDecoration(
        color: Q2Theme.card(context),
        border: Border(bottom: BorderSide(color: Q2Theme.border(context))),
      ),
      child: Wrap(
        spacing: 4,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(Icons.space_dashboard_outlined, size: 18, color: Q2Theme.accent),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: Text(
              _activeProfile,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: Q2Theme.text(context),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.remove, size: 18),
            tooltip: 'Zoom out',
            onPressed: () => setState(() {
              _needsFit = false;
              _viewLocked = true;
              _scale = max(0.12, _scale - 0.04);
            }),
          ),
          Text('${(_scale * 360).round()}%',
              style:
                  TextStyle(fontSize: 12, color: Q2Theme.secondary(context))),
          IconButton(
            icon: const Icon(Icons.add, size: 18),
            tooltip: 'Zoom in',
            onPressed: () => setState(() {
              _needsFit = false;
              _viewLocked = true;
              _scale = min(0.7, _scale + 0.04);
            }),
          ),
          IconButton(
            icon: const Icon(Icons.filter_center_focus, size: 18),
            tooltip: 'Reset view',
            onPressed: () => setState(() {
              _needsFit = true;
              _viewLocked = false;
            }),
          ),
          Q2ActionButton(
            label: 'Save layout',
            icon: Icons.sync,
            filled: true,
            onPressed: () async {
              await _saveAndSync();
              BotToast.showText(
                  text: 'Layout saved and sent to paired computers');
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCanvas(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final size = Size(constraints.maxWidth, constraints.maxHeight);
      final sizeReady = size.width >= 32 && size.height >= 32;
      if (sizeReady &&
          !_viewLocked &&
          !_fitScheduled &&
          (_needsFit || _fittedFor != size)) {
        _fitScheduled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _fitScheduled = false;
          if (!mounted || _viewLocked) return;
          if (!_needsFit && _fittedFor == size) return;
          final visible = _monitors
              .where((m) => _activeDevices.contains(m.device))
              .toList();
          final view = fitCanvasView(
            visible.isEmpty ? _monitors : visible,
            width: size.width,
            height: size.height,
          );
          setState(() {
            _scale = view.scale;
            _pan = Offset(view.panX, view.panY);
            _needsFit = false;
            _fittedFor = size;
          });
        });
      }
      return GestureDetector(
        onPanUpdate: (details) {
          if (_draggingId != null) return;
          setState(() {
            _needsFit = false;
            _viewLocked = true;
            _pan += details.delta;
          });
        },
        child: Container(
          color: Q2Theme.bg(context),
          child: ClipRect(
            child: Stack(
              children: [
                CustomPaint(
                  size: Size.infinite,
                  painter: _GridAndLinksPainter(
                    monitors: _monitors
                        .where((m) => _activeDevices.contains(m.device))
                        .toList(),
                    scale: _scale,
                    pan: _pan,
                    dark: Q2Theme.isDark(context),
                  ),
                ),
                ..._monitors.map((m) => _buildDraggableMonitor(context, m)),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 14,
                  child: Text(
                    'Drag to match the desk. Drop onto a screen for Inside. Use Lent to borrow that monitor. Linked edges are the exits.',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: Q2Theme.secondary(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }

  Widget _buildDraggableMonitor(BuildContext context, Q2Monitor m) {
    if (m.device != 'local' && !_paired.contains(m.device)) {
      return const SizedBox.shrink();
    }
    final rect = canvasMonitorRect(m, scale: _scale, pan: _pan);
    final left = rect.left;
    final top = rect.top;
    final width = rect.width;
    final height = rect.height;
    final compact = canvasTileIsCompact(Size(width, height));

    final isLocal = m.device == 'local';
    final placement = placementOf(m.device);
    final isActive = _activeDevices.contains(m.device);

    Peer? peer;
    if (!isLocal) {
      for (final p in gFFI.lanPeersModel.peers) {
        if (p.id == m.device) {
          peer = p;
          break;
        }
      }
    }
    final isOnline = isLocal || (peer?.online ?? false);

    Color borderColor;
    Color fillColor;
    String modeBadge;

    if (!isOnline) {
      borderColor = Q2Theme.asleep;
      fillColor = Q2Theme.asleep.withOpacity(0.08);
      modeBadge = 'Asleep';
    } else if (!isActive) {
      borderColor = Q2Theme.available;
      fillColor = Q2Theme.available.withOpacity(0.08);
      modeBadge = 'Idle';
    } else if (placement.kind == Q2PlacementKind.insideWindow ||
        placement.kind == Q2PlacementKind.insideFullscreen) {
      borderColor = Q2Theme.inside;
      fillColor = Q2Theme.inside.withOpacity(0.14);
      modeBadge = placement.label;
    } else if (placement.kind == Q2PlacementKind.lent) {
      borderColor = Q2Theme.lent;
      fillColor = Q2Theme.lent.withOpacity(0.14);
      modeBadge = 'Lent';
    } else {
      borderColor = isLocal ? Q2Theme.accent : Q2Theme.online;
      fillColor = (isLocal ? Q2Theme.accent : Q2Theme.online).withOpacity(0.12);
      modeBadge = isLocal ? 'Host' : 'Beside';
    }

    return Positioned(
      left: left,
      top: top,
      child: GestureDetector(
        onPanStart: (_) {
          _needsFit = false;
          _viewLocked = true;
          _draggingId = m.id;
        },
        onPanUpdate: (details) {
          setState(() {
            m.xMm += details.delta.dx / _scale;
            m.yMm += details.delta.dy / _scale;
            _checkBesideOrInside(m);
          });
        },
        onPanEnd: (_) {
          _draggingId = null;
          _saveAndSync();
        },
        child: Container(
          width: width,
          height: height,
          clipBehavior: Clip.hardEdge,
          decoration: BoxDecoration(
            color: fillColor,
            border: Border.all(color: borderColor, width: isActive ? 2 : 1.2),
            borderRadius: BorderRadius.circular(10),
          ),
          padding: EdgeInsets.all(compact ? 4 : 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        m.name.isNotEmpty ? m.name : '${m.device} [${m.index}]',
                        maxLines: 1,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: compact ? 10 : 11,
                          color: isOnline
                              ? Q2Theme.text(context)
                              : Q2Theme.secondary(context),
                        ),
                      ),
                    ),
                  ),
                  if (!compact) ...[
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        modeBadge,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 9,
                          color: borderColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (!compact) ...[
                const Spacer(),
                Text(
                  '${m.widthMm.round()}×${m.heightMm.round()} mm',
                  style:
                      TextStyle(fontSize: 10, color: Q2Theme.secondary(context)),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '${m.widthPx}×${m.heightPx}',
                  style:
                      TextStyle(fontSize: 10, color: Q2Theme.secondary(context)),
                  overflow: TextOverflow.ellipsis,
                ),
                if (!isLocal && isActive) ...[
                  const SizedBox(height: 4),
                  Q2PlacementSwitcher(
                    kind: placement.kind,
                    onChanged: (kind) {
                      if (kind == Q2PlacementKind.lent) {
                        setPlacement(
                          m.device,
                          Q2Placement(
                            kind: Q2PlacementKind.lent,
                            host: 'local',
                            monitorDevice: m.device,
                            hostMonitorIndex: m.index,
                          ),
                        );
                      } else if (kind == Q2PlacementKind.insideWindow) {
                        setPlacement(
                            m.device,
                            const Q2Placement(
                                kind: Q2PlacementKind.insideWindow));
                      } else {
                        setPlacement(m.device,
                            const Q2Placement(kind: Q2PlacementKind.beside));
                      }
                    },
                  ),
                  if (placement.kind == Q2PlacementKind.insideWindow ||
                      placement.kind == Q2PlacementKind.insideFullscreen) ...[
                    const SizedBox(height: 4),
                    _buildInsideModeSelector(m.device, placement),
                  ],
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInsideModeSelector(String dev, Q2Placement current) {
    final isFullscreen = current.kind == Q2PlacementKind.insideFullscreen;
    Widget chip(String label, bool selected, VoidCallback onTap) {
      return InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: selected ? Q2Theme.inside : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 9,
              color: selected ? Colors.white : Q2Theme.inside,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        chip('Window', !isFullscreen, () {
          setPlacement(
              dev, const Q2Placement(kind: Q2PlacementKind.insideWindow));
        }),
        const SizedBox(width: 4),
        chip('Fullscreen', isFullscreen, () {
          setPlacement(
              dev, const Q2Placement(kind: Q2PlacementKind.insideFullscreen));
        }),
      ],
    );
  }
}

class _GridAndLinksPainter extends CustomPainter {
  final List<Q2Monitor> monitors;
  final double scale;
  final Offset pan;
  final bool dark;

  _GridAndLinksPainter({
    required this.monitors,
    required this.scale,
    required this.pan,
    required this.dark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paintGrid = Paint()
      ..color = (dark ? Colors.white : Colors.black).withOpacity(0.04)
      ..strokeWidth = 1;

    const step = 28.0;
    for (double x = pan.dx % step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paintGrid);
    }
    for (double y = pan.dy % step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paintGrid);
    }

    final paintLink = Paint()
      ..color = Q2Theme.accent
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    for (int i = 0; i < monitors.length; i++) {
      for (int j = i + 1; j < monitors.length; j++) {
        final a = monitors[i];
        final b = monitors[j];
        final ax = 48.0 + a.xMm * scale + pan.dx;
        final ay = 36.0 + a.yMm * scale + pan.dy;
        final aw = a.widthMm * scale;
        final ah = a.heightMm * scale;
        final bx = 48.0 + b.xMm * scale + pan.dx;
        final by = 36.0 + b.yMm * scale + pan.dy;
        final bw = b.widthMm * scale;
        final bh = b.heightMm * scale;

        if ((bx - (ax + aw)).abs() < 20 * scale ||
            (ax - (bx + bw)).abs() < 20 * scale) {
          final top = max(ay, by);
          final bottom = min(ay + ah, by + bh);
          if (bottom > top) {
            final x = (bx >= ax) ? ax + aw : bx + bw;
            canvas.drawLine(Offset(x, top), Offset(x, bottom), paintLink);
          }
        }
        if ((by - (ay + ah)).abs() < 20 * scale ||
            (ay - (by + bh)).abs() < 20 * scale) {
          final left = max(ax, bx);
          final right = min(ax + aw, bx + bw);
          if (right > left) {
            final y = (by >= ay) ? ay + ah : by + bh;
            canvas.drawLine(Offset(left, y), Offset(right, y), paintLink);
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GridAndLinksPainter oldDelegate) => true;
}
