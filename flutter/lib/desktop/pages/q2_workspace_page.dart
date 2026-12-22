import 'dart:async';

import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart';
import 'package:flutter_hbb/desktop/pages/desktop_tab_page.dart';
import 'package:flutter_hbb/desktop/pages/q2_canvas_editor.dart';
import 'package:flutter_hbb/desktop/q2/q2_device_card.dart';
import 'package:flutter_hbb/desktop/q2/q2_models.dart';
import 'package:flutter_hbb/desktop/q2/q2_theme.dart';
import 'package:flutter_hbb/desktop/q2/q2_workspace_chrome.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';

/// Primary home workspace for q2crazyDesk.
class Q2WorkspacePage extends StatefulWidget {
  const Q2WorkspacePage({Key? key}) : super(key: key);

  @override
  State<Q2WorkspacePage> createState() => _Q2WorkspacePageState();
}

class _Q2WorkspacePageState extends State<Q2WorkspacePage> {
  final GlobalKey<Q2CanvasEditorState> _canvasKey =
      GlobalKey<Q2CanvasEditorState>();
  Timer? _refresh;
  String _netError = '';
  Set<String> _paired = {};
  final Set<String> _waking = {};

  @override
  void initState() {
    super.initState();
    gFFI.lanPeersModel.addListener(_onPeersChanged);
    _reloadMeta();
    try {
      bind.mainLoadLanPeers();
    } catch (_) {}
    _refresh = Timer.periodic(const Duration(seconds: 4), (_) {
      try {
        bind.mainLoadLanPeers();
      } catch (_) {}
      _reloadMeta();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    gFFI.lanPeersModel.removeListener(_onPeersChanged);
    super.dispose();
  }

  void _onPeersChanged() {
    if (mounted) setState(() {});
  }

  String _opt(String key) {
    try {
      return bind.mainGetOptionSync(key: key);
    } catch (_) {
      return '';
    }
  }

  void _reloadMeta() {
    final paired = parsePairedIds(_opt('q2-paired'));
    final err = _opt('q2-net-error');
    if (!mounted) return;
    setState(() {
      _paired = paired;
      _netError = err;
    });
    _canvasKey.currentState?.syncPairing();
  }

  Future<void> _setPaired(String id, bool paired) async {
    final ids = parsePairedIds(_opt('q2-paired'));
    if (paired) {
      ids.add(id);
    } else {
      ids.remove(id);
    }
    await bind.mainSetOption(key: 'q2-paired', value: encodePairedIds(ids));
    _reloadMeta();
    BotToast.showText(
        text: paired
            ? pairingHint(name: id, paired: true)
            : 'Unpaired $id');
  }

  void _connect(Peer peer, {bool files = false}) {
    if (!_paired.contains(peer.id)) {
      BotToast.showText(text: 'Pair ${displayNameFor(id: peer.id, hostname: peer.hostname, alias: peer.alias)} first');
      return;
    }
    connect(context, peer.id, isFileTransfer: files);
  }

  String _name(Peer peer) => displayNameFor(
      id: peer.id, hostname: peer.hostname, alias: peer.alias);

  bool _readyForPlacement(Peer peer, String action) {
    if (!_paired.contains(peer.id)) {
      BotToast.showText(text: 'Pair ${_name(peer)} before using $action');
      return false;
    }
    if (!peer.online) {
      BotToast.showText(text: '${_name(peer)} is asleep. Wake it first.');
      return false;
    }
    return true;
  }

  void _beside(Peer peer) {
    if (!_readyForPlacement(peer, 'Beside')) return;
    _canvasKey.currentState
        ?.setPlacement(peer.id, const Q2Placement(kind: Q2PlacementKind.beside));
    BotToast.showText(
        text:
            'Beside is on for ${_name(peer)}. Move the pointer across a linked edge.');
  }

  void _inside(Peer peer) {
    if (!_readyForPlacement(peer, 'Inside')) return;
    _canvasKey.currentState?.setPlacement(
        peer.id, const Q2Placement(kind: Q2PlacementKind.insideWindow));
    connect(context, peer.id);
    BotToast.showText(
        text: 'Inside is on for ${_name(peer)}. The remote screen opens in a window.');
  }

  void _lent(Peer peer) {
    if (!_readyForPlacement(peer, 'Lent')) return;
    _canvasKey.currentState?.setPlacement(
      peer.id,
      Q2Placement(
        kind: Q2PlacementKind.lent,
        host: 'local',
        monitorDevice: peer.id,
      ),
    );
    BotToast.showText(
        text:
            'Lent is on for ${_name(peer)}. That monitor becomes an extra display for this computer.');
  }

  Future<void> _wake(Peer peer) async {
    final mac = macForPeer(
      peerId: peer.id,
      deviceMacs: _opt('q2-device-macs'),
      storedMac: _opt('q2-wol-mac-${peer.id}'),
    );
    if (mac == null) {
      BotToast.showText(
          text:
              'No MAC address stored for ${_name(peer)}. Add it under Settings → Beside.');
      DesktopTabPage.onAddSetting(initialPage: SettingsTabKey.q2beside);
      return;
    }
    setState(() => _waking.add(peer.id));
    final res = _opt('q2-wake-peer:$mac');
    if (res != 'OK') {
      setState(() => _waking.remove(peer.id));
      BotToast.showText(text: 'MAC is not registered to a paired device.');
      return;
    }
    try {
      await bind.mainSetOption(key: 'q2-wake-trigger', value: mac);
    } catch (_) {
      setState(() => _waking.remove(peer.id));
      BotToast.showText(text: 'Could not queue the wake request.');
      return;
    }
    BotToast.showText(text: 'Wake request queued for ${_name(peer)}.');
    Future.delayed(const Duration(seconds: 12), () {
      if (!mounted) return;
      setState(() => _waking.remove(peer.id));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Q2Theme.bg(context),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Q2WorkspaceHeader(
            tailscaleOk: _netError.isEmpty,
            onlineCount: gFFI.lanPeersModel.peers.where((p) => p.online).length + 1,
            onDiagnostics: () => DesktopTabPage.onAddSetting(
                initialPage: SettingsTabKey.q2diagnostics),
            onSettings: () => DesktopTabPage.onAddSetting(),
          ),
          Q2NetBanner(message: _netError),
          Expanded(
            child: LayoutBuilder(builder: (context, constraints) {
              final stacked = constraints.maxWidth < 980;
              if (stacked) {
                final railHeight =
                    (constraints.maxHeight * 0.42).clamp(180.0, 280.0);
                return Column(
                  children: [
                    SizedBox(
                        height: railHeight, child: _buildDeviceRail(context)),
                    Expanded(child: Q2CanvasEditor(key: _canvasKey)),
                  ],
                );
              }
              final railWidth = constraints.maxWidth < 1200 ? 300.0 : 340.0;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: railWidth, child: _buildDeviceRail(context)),
                  VerticalDivider(width: 1, color: Q2Theme.border(context)),
                  Expanded(child: Q2CanvasEditor(key: _canvasKey)),
                ],
              );
            }),
          ),
        ],
      ),
    );
  }

  Widget _buildDeviceRail(BuildContext context) {
    final lanPeers = gFFI.lanPeersModel.peers
        .where((p) => isTailscalePeerId(p.id))
        .toList();
    final canvas = _canvasKey.currentState;
    final layout = parseLayoutDoc(_opt('q2-layout-doc'));

    return Container(
      color: Q2Theme.bg(context),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 18),
        children: [
          Text(
            'Computers',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: Q2Theme.secondary(context),
            ),
          ),
          const SizedBox(height: 10),
          const Q2DeviceCard(
            data: Q2DeviceCardData(
              id: 'local',
              name: 'This computer',
              platform: 'windows',
              isLocal: true,
              online: true,
              paired: true,
              besideActive: true,
              placementLabel: 'Host',
            ),
          ),
          const SizedBox(height: 10),
          if (lanPeers.isEmpty)
            Q2EmptyPeers(tailscaleDown: isTailscaleDown(_netError)),
          ...lanPeers.map((peer) {
            final paired = _paired.contains(peer.id);
            final placement = canvas?.placementOf(peer.id) ??
                layout.placements[peer.id] ??
                const Q2Placement(kind: Q2PlacementKind.beside);
            final besideActive = paired &&
                peer.online &&
                placement.kind == Q2PlacementKind.beside &&
                (canvas?.activeDevices.contains(peer.id) ?? false);
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Q2DeviceCard(
                data: Q2DeviceCardData(
                  id: peer.id,
                  name: displayNameFor(
                      id: peer.id, hostname: peer.hostname, alias: peer.alias),
                  platform: peer.platform,
                  isLocal: false,
                  online: peer.online,
                  paired: paired,
                  besideActive: besideActive,
                  placementLabel: placement.label,
                  waking: _waking.contains(peer.id) && !peer.online,
                  mac: macForPeer(
                    peerId: peer.id,
                    deviceMacs: _opt('q2-device-macs'),
                    storedMac: _opt('q2-wol-mac-${peer.id}'),
                  ),
                ),
                onConnect: () => _connect(peer),
                onBeside: () => _beside(peer),
                onInside: () => _inside(peer),
                onLent: () => _lent(peer),
                onFiles: () => _connect(peer, files: true),
                onWake: () => unawaited(_wake(peer)),
                onPair: () => _setPaired(peer.id, !_paired.contains(peer.id)),
                onManage: () => DesktopTabPage.onAddSetting(
                    initialPage: SettingsTabKey.q2beside),
              ),
            );
          }),
        ],
      ),
    );
  }
}
