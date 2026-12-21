import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/q2/q2_models.dart';
import 'package:flutter_hbb/desktop/q2/q2_theme.dart';

class Q2DeviceCardData {
  final String id;
  final String name;
  final String platform;
  final bool isLocal;
  final bool online;
  final bool paired;
  final bool besideActive;
  final String placementLabel;
  final String? mac;
  final bool waking;

  const Q2DeviceCardData({
    required this.id,
    required this.name,
    required this.platform,
    required this.isLocal,
    required this.online,
    required this.paired,
    required this.besideActive,
    required this.placementLabel,
    this.mac,
    this.waking = false,
  });
}

class Q2DeviceCard extends StatelessWidget {
  final Q2DeviceCardData data;
  final VoidCallback? onConnect;
  final VoidCallback? onBeside;
  final VoidCallback? onInside;
  final VoidCallback? onLent;
  final VoidCallback? onFiles;
  final VoidCallback? onWake;
  final VoidCallback? onPair;
  final VoidCallback? onManage;

  const Q2DeviceCard({
    Key? key,
    required this.data,
    this.onConnect,
    this.onBeside,
    this.onInside,
    this.onLent,
    this.onFiles,
    this.onWake,
    this.onPair,
    this.onManage,
  }) : super(key: key);

  IconData get _osIcon {
    final p = data.platform.toLowerCase();
    if (p.contains('mac') || p.contains('darwin')) return Icons.laptop_mac;
    if (p.contains('android')) return Icons.phone_android;
    if (p.contains('linux')) return Icons.desktop_windows_outlined;
    return Icons.desktop_windows;
  }

  Color get _placementColor {
    if (data.placementLabel.startsWith('Inside')) return Q2Theme.inside;
    if (data.placementLabel == 'Lent') return Q2Theme.lent;
    return Q2Theme.available;
  }

  @override
  Widget build(BuildContext context) {
    final statusColor = data.isLocal || (data.online && data.besideActive)
        ? Q2Theme.online
        : data.waking
            ? Q2Theme.unpaired
            : data.online
                ? Q2Theme.available
                : Q2Theme.asleep;
    final statusLabel = data.isLocal
        ? 'This computer'
        : data.waking
            ? 'Waking'
            : data.online
                ? (data.besideActive ? 'Beside active' : 'Online')
                : 'Asleep';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: Q2Theme.panel(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(_osIcon, size: 18, color: statusColor),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      data.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Q2Theme.text(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      data.isLocal ? 'Controller' : data.id,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: Q2Theme.secondary(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Q2StatusPill(label: statusLabel, color: statusColor),
              if (!data.isLocal)
                Q2StatusPill(
                  label: data.paired ? 'Paired' : 'Unpaired',
                  color: data.paired ? Q2Theme.accent : Q2Theme.unpaired,
                ),
              if (!data.isLocal)
                Q2StatusPill(
                  label: data.placementLabel,
                  color: _placementColor,
                ),
            ],
          ),
          if (!data.isLocal) ...[
            const SizedBox(height: 8),
            Text(
              pairingHint(name: data.name, paired: data.paired),
              style: TextStyle(
                fontSize: 11,
                height: 1.35,
                color: Q2Theme.secondary(context),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (data.online && data.paired)
                  Q2ActionButton(
                    label: 'Connect',
                    icon: Icons.login,
                    filled: true,
                    onPressed: onConnect,
                  ),
                if (data.online && data.paired)
                  Q2ActionButton(
                    label: data.placementLabel == 'Beside' ? 'Beside on' : 'Beside',
                    icon: Icons.swap_horiz,
                    color: Q2Theme.online,
                    onPressed: onBeside,
                  ),
                if (data.online && data.paired)
                  Q2ActionButton(
                    label: 'Inside',
                    icon: Icons.web_asset,
                    color: Q2Theme.inside,
                    onPressed: onInside,
                  ),
                if (data.online && data.paired)
                  Q2ActionButton(
                    label: 'Lent',
                    icon: Icons.desktop_access_disabled_outlined,
                    color: Q2Theme.lent,
                    onPressed: onLent,
                  ),
                if (data.online && data.paired)
                  Q2ActionButton(
                    label: 'Files',
                    icon: Icons.folder_open,
                    onPressed: onFiles,
                  ),
                if (!data.online)
                  Q2ActionButton(
                    label: data.waking ? 'Waking…' : 'Wake',
                    icon: Icons.alarm,
                    onPressed: data.waking ? null : onWake,
                  ),
                Q2ActionButton(
                  label: data.paired ? 'Unpair' : 'Pair',
                  icon: data.paired ? Icons.link_off : Icons.link,
                  onPressed: onPair,
                ),
                Q2ActionButton(
                  label: 'Manage',
                  icon: Icons.tune,
                  onPressed: onManage,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
