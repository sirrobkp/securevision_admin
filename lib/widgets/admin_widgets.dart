import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/subscription_model.dart';

class AdminColors {
  AdminColors._();
  static const Color bg = Color(0xFF0a0e1a);
  static const Color panel = Color(0xFF111827);
  static const Color panelAlt = Color(0xFF0f172a);
  static const Color accent = Color(0xFF3b82f6);
  static const Color good = Color(0xFF22c55e);
  static const Color warn = Color(0xFFf59e0b);
  static const Color bad = Color(0xFFef4444);
  static const Color phone = Color(0xFF7C3AED);
  static const Color desktop = Color(0xFF0EA5E9);
  static Color get border => Colors.white.withOpacity(0.08);
}

enum AdminButtonStyle { primary, secondary, danger }

class AdminButton extends StatelessWidget {
  const AdminButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.style = AdminButtonStyle.secondary,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final AdminButtonStyle style;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    Color fg = Colors.white;
    BoxDecoration deco;
    switch (style) {
      case AdminButtonStyle.primary:
        deco = BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF0EA5E9), Color(0xFF2563EB)]),
          borderRadius: BorderRadius.circular(10),
        );
        break;
      case AdminButtonStyle.danger:
        fg = const Color(0xFFFF8A8A);
        deco = BoxDecoration(
          color: AdminColors.bad.withOpacity(0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AdminColors.bad.withOpacity(0.45)),
        );
        break;
      case AdminButtonStyle.secondary:
        deco = BoxDecoration(
          color: Colors.white.withOpacity(0.07),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white.withOpacity(0.14)),
        );
        break;
    }
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onPressed,
          child: Ink(
            decoration: deco,
            padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 16, vertical: compact ? 8 : 11),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: compact ? 15 : 17, color: fg),
                  const SizedBox(width: 7),
                ],
                Text(
                  label,
                  style: TextStyle(color: fg, fontSize: compact ? 12 : 13, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.label, this.color, {super.key});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class PlanChip extends StatelessWidget {
  const PlanChip(this.tier, {super.key});

  final SubscriptionTier tier;

  @override
  Widget build(BuildContext context) {
    final color = switch (tier) {
      SubscriptionTier.pro => AdminColors.phone,
      SubscriptionTier.enterprise => AdminColors.desktop,
      _ => Colors.white54,
    };
    return StatusChip(SubscriptionModel.nameOf(tier), color);
  }
}

/// Copies [value] and says so.
Future<void> copyText(BuildContext context, String label, String value) async {
  await Clipboard.setData(ClipboardData(text: value));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text('$label copied'),
      duration: const Duration(seconds: 1),
      behavior: SnackBarBehavior.floating,
      width: 220,
    ));
}

void showAdminSnack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? AdminColors.bad : AdminColors.good,
      behavior: SnackBarBehavior.floating,
      duration: Duration(seconds: error ? 6 : 4),
    ));
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String formatDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')} ${_months[d.month - 1]} ${d.year}';

String formatDateTime(DateTime d) =>
    '${formatDate(d)}, ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String timeAgo(DateTime d) {
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  return '${diff.inDays} d ago';
}

/// A plain empty-state message (no spinners anywhere in this app).
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.subtitle});

  final IconData icon;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: Colors.white24),
            const SizedBox(height: 12),
            Text(title, style: const TextStyle(color: Colors.white70, fontSize: 15, fontWeight: FontWeight.w600)),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white38, fontSize: 12)),
            ],
          ],
        ),
      ),
    );
  }
}
