import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/pages/q2_canvas_editor.dart';
import 'package:flutter_hbb/desktop/q2/q2_models.dart';
import 'package:flutter_hbb/desktop/q2/q2_theme.dart';
import 'package:flutter_hbb/models/platform_model.dart';

const List<MapEntry<String, String>> kDefaultPlacementChoices = [
  MapEntry('beside', 'Beside'),
  MapEntry('inside-windowed', 'Inside (windowed)'),
  MapEntry('inside-fullscreen', 'Inside (fullscreen)'),
  MapEntry('lent', 'Lent'),
];

String normalizeDefaultPlacement(String raw) {
  final value = raw.trim().toLowerCase();
  for (final choice in kDefaultPlacementChoices) {
    if (choice.key == value) return choice.key;
  }
  if (value.contains('fullscreen')) return 'inside-fullscreen';
  if (value.startsWith('inside')) return 'inside-windowed';
  if (value == 'lent') return 'lent';
  return 'beside';
}

String pairedPeerCaption({
  required String id,
  String hostname = '',
  String alias = '',
}) {
  final name = displayNameFor(id: id, hostname: hostname, alias: alias);
  if (name == id) return id;
  return '$name · $id';
}

class Q2DefaultPlacementSelector extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;

  const Q2DefaultPlacementSelector({
    Key? key,
    required this.value,
    required this.onChanged,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final selected = normalizeDefaultPlacement(value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Default placement',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Q2Theme.text(context),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final choice in kDefaultPlacementChoices)
              _PlacementChoiceChip(
                label: choice.value,
                selected: selected == choice.key,
                onTap: () => onChanged(choice.key),
              ),
          ],
        ),
      ],
    );
  }
}

class _PlacementChoiceChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _PlacementChoiceChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? Q2Theme.accent : Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: selected ? Q2Theme.accent : Q2Theme.border(context),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: selected ? const Color(0xFF082016) : Q2Theme.text(context),
            ),
          ),
        ),
      ),
    );
  }
}

/// Settings tab for q2 Beside placement (R-INPUT-4, R-INPUT-5, R-INPUT-6).
/// Every option maps to a Config key. The control thread re-reads them live.

class Q2BesideSettings extends StatefulWidget {
  const Q2BesideSettings({Key? key}) : super(key: key);

  @override
  State<Q2BesideSettings> createState() => _Q2BesideSettingsState();
}

class _Q2BesideSettingsState extends State<Q2BesideSettings> {
  String _opt(String key) {
    try {
      return bind.mainGetOptionSync(key: key);
    } catch (_) {
      return '';
    }
  }

  Future<void> _set(String key, String value) async {
    await bind.mainSetOption(key: key, value: value);
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
      children: [
        _section(
          context,
          title: 'Desk layout',
          subtitle:
              'Drag monitors to their physical positions. Save sends the layout to paired computers.',
          child: Container(
            height: 380,
            decoration: BoxDecoration(
              border: Border.all(color: Q2Theme.border(context)),
              borderRadius: BorderRadius.circular(12),
            ),
            clipBehavior: Clip.antiAlias,
            child: const Q2CanvasEditor(),
          ),
        ),
        _section(
          context,
          title: 'Pairing',
          subtitle:
              'A computer can connect only after both sides approve the pair.',
          child: _pairingBody(context),
        ),
        _section(
          context,
          title: 'Placement and video',
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Q2DefaultPlacementSelector(
                  value: _opt('q2-placement-default'),
                  onChanged: (next) async {
                    await _set('q2-placement-default', next);
                    if (mounted) setState(() {});
                  },
                ),
              ),
              _boolOption(context, 'Auto-connect after start', 'q2-auto-connect',
                  defaultValue: true),
              _boolOption(context, '4:4:4 colour for sharp text', 'q2-inside-444',
                  defaultValue: true),
              _boolOption(context, 'Each remote monitor in its own window',
                  'displays-as-individual-windows'),
              _boolOption(context, 'Use all local displays for a fullscreen session',
                  'use-all-my-displays-for-the-remote-session'),
              _boolOption(context, 'Forward peer audio to this computer',
                  'q2-forward-audio'),
            ],
          ),
        ),
        _section(
          context,
          title: 'Switch guards',
          child: Column(
            children: [
              _textOption(
                context,
                label: 'Corner dead zone (mm)',
                optionKey: 'q2-corner-dead-zone-mm',
                hint: '0',
                helper: 'No crossing within this many millimetres of a corner',
                digitsOnly: true,
              ),
              _boolOption(
                  context, 'Hold Ctrl to cross an edge', 'q2-require-modifier'),
              _boolOption(context, 'Block crossing while an app is fullscreen',
                  'q2-block-fullscreen'),
              _textOption(
                context,
                label: 'Fullscreen ignore list',
                optionKey: 'q2-fullscreen-ignore',
                hint: 'vlc.exe, game.exe',
                helper: 'Comma-separated executable names',
              ),
            ],
          ),
        ),
        _section(
          context,
          title: 'Hotkeys',
          child: Column(
            children: [
              _textOption(
                context,
                label: 'Return home',
                optionKey: 'q2-hotkey-home',
                hint: 'ctrl+alt+shift+escape',
                helper: 'Release the cursor back to this computer',
              ),
              _textOption(
                context,
                label: 'Jump to peer',
                optionKey: 'q2-hotkey-peer',
                hint: 'ctrl+alt+f1',
                helper: 'Move control to the paired computer',
              ),
            ],
          ),
        ),
        _section(
          context,
          title: 'Cursor',
          child: _boolOption(
              context, 'Draw a cursor on a computer with no mouse', 'q2-draw-cursor'),
        ),
        _section(
          context,
          title: 'Wake-on-LAN',
          child: Column(
            children: [
              _textOption(
                context,
                label: 'Device MAC addresses',
                optionKey: 'q2-device-macs',
                hint: '100.64.0.2=AA:BB:CC:DD:EE:FF',
                helper: 'peer address=MAC, comma-separated',
              ),
              _wakeNow(context),
            ],
          ),
        ),
      ],
    );
  }

  String _pairedPeerLabel(String id) {
    try {
      for (final peer in gFFI.lanPeersModel.peers) {
        if (peer.id == id) {
          return pairedPeerCaption(
            id: id,
            hostname: peer.hostname,
            alias: peer.alias,
          );
        }
      }
    } catch (_) {}
    return id;
  }

  Widget _pairingBody(BuildContext context) {
    final paired = parsePairedIds(_opt('q2-paired'));
    if (paired.isEmpty) {
      return Text(
        'No computers are paired yet. Use Pair on the workspace card, then do the same on the other computer.',
        style: TextStyle(fontSize: 13, color: Q2Theme.secondary(context), height: 1.4),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: paired
          .map((id) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    const Q2StatusPill(label: 'Paired', color: Q2Theme.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(_pairedPeerLabel(id),
                          style: TextStyle(color: Q2Theme.text(context))),
                    ),
                    Q2ActionButton(
                      label: 'Unpair',
                      icon: Icons.link_off,
                      onPressed: () async {
                        paired.remove(id);
                        await _set('q2-paired', encodePairedIds(paired));
                        if (mounted) setState(() {});
                      },
                    ),
                  ],
                ),
              ))
          .toList(),
    );
  }

  Widget _wakeNow(BuildContext context) {
    final controller = TextEditingController();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              decoration: const InputDecoration(
                labelText: 'Send wake packet to MAC',
                hintText: 'AA:BB:CC:DD:EE:FF',
              ),
            ),
          ),
          const SizedBox(width: 8),
          Q2ActionButton(
            label: 'Wake',
            icon: Icons.alarm,
            filled: true,
            onPressed: () async {
              final mac = controller.text.trim();
              if (mac.isEmpty) return;
              final res = _opt('q2-wake-peer:$mac');
              if (res != 'OK') {
                BotToast.showText(
                    text: 'MAC is not registered to a paired device.');
                return;
              }
              await _set('q2-wake-trigger', mac);
              BotToast.showText(text: 'Wake request queued.');
            },
          ),
        ],
      ),
    );
  }

  Widget _section(BuildContext context,
      {required String title, String? subtitle, required Widget child}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: Q2Theme.panel(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Q2Theme.text(context))),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(subtitle,
                style: TextStyle(
                    fontSize: 12, color: Q2Theme.secondary(context), height: 1.35)),
          ],
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _boolOption(BuildContext context, String label, String key,
      {bool defaultValue = false}) {
    final raw = _opt(key);
    var value = raw.isEmpty ? defaultValue : raw == 'Y';
    return StatefulBuilder(builder: (context, setLocal) {
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label, style: TextStyle(fontSize: 13, color: Q2Theme.text(context))),
        value: value,
        activeColor: Q2Theme.accent,
        onChanged: (v) async {
          await _set(key, v ? 'Y' : 'N');
          setLocal(() => value = v);
        },
      );
    });
  }

  Widget _textOption(
    BuildContext context, {
    required String label,
    required String optionKey,
    String hint = '',
    String? helper,
    bool digitsOnly = false,
  }) {
    final stored = _opt(optionKey);
    final controller = TextEditingController(text: stored);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              inputFormatters: digitsOnly
                  ? [FilteringTextInputFormatter.allow(RegExp(r'^[0-9]{0,3}$'))]
                  : null,
              decoration: InputDecoration(
                labelText: label,
                hintText: hint,
                helperText: helper,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Q2ActionButton(
              label: 'Save',
              icon: Icons.check,
              onPressed: () async {
                await _set(optionKey, controller.text.trim());
                BotToast.showText(text: 'Saved $label');
              },
            ),
          ),
        ],
      ),
    );
  }
}
