import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/q2/q2_models.dart';
import 'package:flutter_hbb/desktop/q2/q2_theme.dart';

class Q2WorkspaceHeader extends StatelessWidget {
  final bool tailscaleOk;
  final int onlineCount;
  final VoidCallback? onDiagnostics;
  final VoidCallback? onSettings;

  const Q2WorkspaceHeader({
    Key? key,
    required this.tailscaleOk,
    required this.onlineCount,
    this.onDiagnostics,
    this.onSettings,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      decoration: BoxDecoration(
        color: Q2Theme.card(context),
        border: Border(bottom: BorderSide(color: Q2Theme.border(context))),
      ),
      child: LayoutBuilder(builder: (context, constraints) {
        final compact = constraints.maxWidth < 760;
        return Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: Q2Theme.accent.withOpacity(0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.hub_outlined,
                      size: 18, color: Q2Theme.accent),
                ),
                const SizedBox(width: 10),
                ConstrainedBox(
                  constraints: BoxConstraints(
                      maxWidth: compact ? 180 : 280),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'q2crazyDesk',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Q2Theme.text(context),
                          letterSpacing: -0.3,
                        ),
                      ),
                      if (!compact)
                        Text(
                          'One desk across your computers',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 12,
                              color: Q2Theme.secondary(context)),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            Q2StatusPill(
              label: tailscaleOk
                  ? 'Tailscale · $onlineCount online'
                  : 'Tailscale offline',
              color: tailscaleOk ? Q2Theme.online : Q2Theme.danger,
            ),
            Q2ActionButton(
              label: compact ? 'Info' : 'Diagnostics',
              icon: Icons.monitor_heart_outlined,
              onPressed: onDiagnostics,
            ),
            Q2ActionButton(
              label: compact ? 'Setup' : 'Settings',
              icon: Icons.settings_outlined,
              onPressed: onSettings,
            ),
          ],
        );
      }),
    );
  }
}

class Q2NetBanner extends StatelessWidget {
  final String message;

  const Q2NetBanner({Key? key, required this.message}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final text = tailscaleBannerText(message);
    if (text.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: Q2Theme.danger.withOpacity(0.12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.wifi_off, size: 16, color: Q2Theme.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                  color: Q2Theme.danger, fontSize: 12, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

class Q2EmptyPeers extends StatelessWidget {
  final bool tailscaleDown;

  const Q2EmptyPeers({Key? key, required this.tailscaleDown}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: Q2Theme.panel(context),
      child: Text(
        tailscaleDown
            ? 'No computers can be listed until Tailscale is running and signed in.'
            : 'No other Tailscale computers are visible yet. Start q2crazyDesk on the other machines and keep Tailscale signed in.',
        style: TextStyle(
            fontSize: 12, height: 1.4, color: Q2Theme.secondary(context)),
      ),
    );
  }
}

class Q2PlacementSwitcher extends StatelessWidget {
  final Q2PlacementKind kind;
  final ValueChanged<Q2PlacementKind>? onChanged;

  const Q2PlacementSwitcher({
    Key? key,
    required this.kind,
    this.onChanged,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    Widget chip(String label, Q2PlacementKind value, Color color) {
      final selected = kind == value ||
          (value == Q2PlacementKind.insideWindow &&
              kind == Q2PlacementKind.insideFullscreen);
      return InkWell(
        onTap: onChanged == null ? null : () => onChanged!(value),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: selected ? color : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: color.withOpacity(0.7)),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 9,
              color: selected ? Colors.white : color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      );
    }

    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        chip('Beside', Q2PlacementKind.beside, Q2Theme.online),
        chip('Inside', Q2PlacementKind.insideWindow, Q2Theme.inside),
        chip('Lent', Q2PlacementKind.lent, Q2Theme.lent),
      ],
    );
  }
}
