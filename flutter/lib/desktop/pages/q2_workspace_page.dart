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
            ? 'Paired $id on this computer. Pair this computer on the other side too.'
            : 'Unpaired $id');
  }

  void _connect(Peer peer, {bool files = false}) {
    if (!_paired.contains(peer.id)) {
      BotToast.showText(text: 'Pair ${displayNameFor(id: peer.id, hostname: peer.hostname, alias: peer.alias)} first');
      return;
    }
    connect(context, peer.id, isFileTransfer: files);
  }

  void _beside(Peer peer) {
    if (!_paired.contains(peer.id)) {
      BotToast.showText(text: 'Pair this computer before using Beside');
      return;
    }
    if (!peer.online) {
      BotToast.showText(text: 'That computer is asleep. Wake it first.');
      return;
    }
    _canvasKey.currentState
        ?.setPlacement(peer.id, const Q2Placement(kind: Q2PlacementKind.beside));
    BotToast.showText(
        text:
            'Beside is on for ${displayNameFor(id: peer.id, hostname: peer.hostname, alias: peer.alias)}. Move the pointer across a linked edge.');
  }

  void _wake(Peer peer) {
    final mac = macForPeer(
      peerId: peer.id,
      deviceMacs: _opt('q2-device-macs'),
      storedMac: _opt('q2-wol-mac-${peer.id}'),
    );
    if (mac == null) {
      BotToast.showText(
          text:
              'No MAC address stored for ${displayNameFor(id: peer.id, hostname: peer.hostname, alias: peer.alias)}. Add it under Settings → Beside.');
      DesktopTabPage.onAddSetting(initialPage: SettingsTabKey.q2beside);
      return;
    }
    final res = _opt('q2-wake-peer:$mac');
    bind.mainSetOption(key: 'q2-wake-trigger', value: mac);
    if (res == 'OK') {
      BotToast.showText(
          text:
              'Wake packet sent to ${displayNameFor(id: peer.id, hostname: peer.hostname, alias: peer.alias)}');
    } else {
      BotToast.showText(text: 'Could not send the wake packet');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Q2Theme.bg(context),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(context),
          if (_netError.isNotEmpty) _buildNetError(context),
          Expanded(
            child: LayoutBuilder(builder: (context, constraints) {
              final stacked = constraints.maxWidth < 980;
              if (stacked) {
                return Column(
                  children: [
                    SizedBox(height: 280, child: _buildDeviceRail(context)),
                    Expanded(child: Q2CanvasEditor(key: _canvasKey)),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: 340, child: _buildDeviceRail(context)),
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

  Widget _buildHeader(BuildContext context) {
    final lanPeers = gFFI.lanPeersModel.peers;
    final onlineCount = lanPeers.where((p) => p.online).length + 1;
    final tailscaleOk = _netError.isEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
      decoration: BoxDecoration(
        color: Q2Theme.card(context),
        border: Border(bottom: BorderSide(color: Q2Theme.border(context))),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: Q2Theme.accent.withOpacity(0.16),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.hub_outlined, size: 18, color: Q2Theme.accent),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'q2crazyDesk',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Q2Theme.text(context),
                  letterSpacing: -0.3,
                ),
              ),
              Text(
                'One desk across your computers',
                style: TextStyle(fontSize: 12, color: Q2Theme.secondary(context)),
              ),
            ],
          ),
          const SizedBox(width: 16),
          Q2StatusPill(
            label: tailscaleOk
                ? 'Tailscale · $onlineCount online'
                : 'Tailscale needs attention',
            color: tailscaleOk ? Q2Theme.online : Q2Theme.danger,
          ),
          const Spacer(),
          Q2ActionButton(
            label: 'Diagnostics',
            icon: Icons.monitor_heart_outlined,
            onPressed: () => DesktopTabPage.onAddSetting(
                initialPage: SettingsTabKey.q2diagnostics),
          ),
          const SizedBox(width: 8),
          Q2ActionButton(
            label: 'Settings',
            icon: Icons.settings_outlined,
            onPressed: () => DesktopTabPage.onAddSetting(),
          ),
        ],
      ),
    );
  }

  Widget _buildNetError(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      color: Q2Theme.danger.withOpacity(0.12),
      child: Text(
        _netError,
        style: const TextStyle(color: Q2Theme.danger, fontSize: 12),
      ),
    );
  }

  Widget _buildDeviceRail(BuildContext context) {
    final lanPeers = gFFI.lanPeersModel.peers
        .where((p) => isTailscalePeerId(p.id) || p.id.isNotEmpty)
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
            Container(
              padding: const EdgeInsets.all(14),
              decoration: Q2Theme.panel(context),
              child: Text(
                'No other Tailscale computers are visible yet. Start q2crazyDesk on the other machines and keep Tailscale signed in.',
                style: TextStyle(
                    fontSize: 12, height: 1.4, color: Q2Theme.secondary(context)),
              ),
            ),
          ...lanPeers.map((peer) {
            final placement = canvas?.placementOf(peer.id) ??
                layout.placements[peer.id] ??
                const Q2Placement(kind: Q2PlacementKind.beside);
            final besideActive =
                canvas?.activeDevices.contains(peer.id) ?? peer.online;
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
                  paired: _paired.contains(peer.id),
                  besideActive: besideActive && peer.online,
                  placementLabel: placement.label,
                  mac: macForPeer(
                    peerId: peer.id,
                    deviceMacs: _opt('q2-device-macs'),
                    storedMac: _opt('q2-wol-mac-${peer.id}'),
                  ),
                ),
                onConnect: () => _connect(peer),
                onBeside: () => _beside(peer),
                onFiles: () => _connect(peer, files: true),
                onWake: () => _wake(peer),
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
