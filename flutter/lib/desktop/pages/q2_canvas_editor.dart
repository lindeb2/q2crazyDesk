import 'dart:math';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/q2/q2_models.dart';
import 'package:flutter_hbb/desktop/q2/q2_theme.dart';
import 'package:flutter_hbb/desktop/q2/q2_workspace_chrome.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';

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
  final Map<String, List<double>> _savedOrigins = {};
  String? _draggingId;

  Set<String> get activeDevices => Set.unmodifiable(_activeDevices);

  Map<String, Q2Placement> get placements => Map.unmodifiable(_placements);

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
    final nextRightMm =
        _monitors.fold<double>(0.0, (prev, m) => max(prev, m.xMm + m.widthMm)) +
            15.0;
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
    _monitors.add(Q2Monitor(
      device: device,
      index: 0,
      name: peerName,
      xMm: saved != null ? saved[0] : nextRightMm,
      yMm: saved != null ? saved[1] : 0.0,
      widthMm: 520.0,
      heightMm: 293.0,
      widthPx: 1920,
      heightPx: 1080,
    ));
  }

  void _syncPeersToMonitors() {
    final lanPeers =
        gFFI.lanPeersModel.peers.where((p) => isTailscalePeerId(p.id)).toList();
    var changed = false;
    for (final peer in lanPeers) {
      if (!_monitors.any((m) => m.device == peer.id)) {
        _addPeerMonitor(peer.id);
        _placements.putIfAbsent(
            peer.id, () => const Q2Placement(kind: Q2PlacementKind.beside));
        _activeDevices.add(peer.id);
        changed = true;
      }
    }
    if (changed) {
      _needsFit = true;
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
    _savedOrigins.clear();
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
      final current = _placements[peer.id];
      if (current == null || current.kind != Q2PlacementKind.inactive) {
        _activeDevices.add(peer.id);
        _placements.putIfAbsent(
            peer.id, () => const Q2Placement(kind: Q2PlacementKind.beside));
      }
      _addPeerMonitor(peer.id);
    }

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
              _scale = min(0.7, _scale + 0.04);
            }),
          ),
          IconButton(
            icon: const Icon(Icons.filter_center_focus, size: 18),
            tooltip: 'Reset view',
            onPressed: () => setState(() => _needsFit = true),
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
      if (_needsFit && !_fitScheduled) {
        _fitScheduled = true;
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _fitScheduled = false;
          if (!mounted || !_needsFit) return;
          final view = fitCanvasView(
            _monitors,
            width: size.width,
            height: size.height,
          );
          setState(() {
            _scale = view.scale;
            _pan = Offset(view.panX, view.panY);
            _needsFit = false;
          });
        });
      }
      return GestureDetector(
        onPanUpdate: (details) {
          if (_draggingId != null) return;
          setState(() {
            _needsFit = false;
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
    final left = 48.0 + m.xMm * _scale + _pan.dx;
    final top = 36.0 + m.yMm * _scale + _pan.dy;
    final width = max(92.0, m.widthMm * _scale);
    final height = max(m.device == 'local' ? 64.0 : 96.0, m.heightMm * _scale);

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
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      m.name.isNotEmpty ? m.name : '${m.device} [${m.index}]',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 11,
                        color: isOnline
                            ? Q2Theme.text(context)
                            : Q2Theme.secondary(context),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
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
              ),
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
