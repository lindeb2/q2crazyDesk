import 'package:flutter/material.dart';

/// Dark-first visual tokens for the q2crazyDesk desktop UI.
class Q2Theme {
  Q2Theme._();

  static const Color accent = Color(0xFF3DDC97);
  static const Color accentDim = Color(0xFF1F8A62);
  static const Color ink = Color(0xFFE8EEF2);
  static const Color muted = Color(0xFF93A0AA);
  static const Color line = Color(0xFF2A333C);
  static const Color surface = Color(0xFF141A20);
  static const Color surfaceRaised = Color(0xFF1B232B);
  static const Color canvas = Color(0xFF0E1318);
  static const Color online = Color(0xFF3DDC97);
  static const Color available = Color(0xFF5BA8FF);
  static const Color asleep = Color(0xFF8B969E);
  static const Color unpaired = Color(0xFFE0B15A);
  static const Color danger = Color(0xFFE06C75);
  static const Color inside = Color(0xFFB794F4);
  static const Color lent = Color(0xFFF0A35E);

  static const Color lightSurface = Color(0xFFF4F7F8);
  static const Color lightRaised = Color(0xFFFFFFFF);
  static const Color lightLine = Color(0xFFD5DEE3);
  static const Color lightInk = Color(0xFF152026);
  static const Color lightMuted = Color(0xFF5C6B73);

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color bg(BuildContext context) =>
      isDark(context) ? canvas : lightSurface;

  static Color card(BuildContext context) =>
      isDark(context) ? surfaceRaised : lightRaised;

  static Color border(BuildContext context) =>
      isDark(context) ? line : lightLine;

  static Color text(BuildContext context) =>
      isDark(context) ? ink : lightInk;

  static Color secondary(BuildContext context) =>
      isDark(context) ? muted : lightMuted;

  static BoxDecoration panel(BuildContext context) => BoxDecoration(
        color: card(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border(context)),
      );
}

class Q2StatusPill extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;

  const Q2StatusPill({
    Key? key,
    required this.label,
    required this.color,
    this.icon,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withOpacity(0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 5),
          ] else ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
              letterSpacing: 0.1,
            ),
          ),
        ],
      ),
    );
  }
}

class Q2ActionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool filled;
  final Color? color;

  const Q2ActionButton({
    Key? key,
    required this.label,
    required this.icon,
    this.onPressed,
    this.filled = false,
    this.color,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final tone = color ?? Q2Theme.accent;
    final enabled = onPressed != null;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Material(
        color: filled ? tone : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(9),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: filled ? tone : Q2Theme.border(context),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: filled ? const Color(0xFF082016) : tone),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: filled ? const Color(0xFF082016) : Q2Theme.text(context),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
