import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/admin_auth_provider.dart';
import '../providers/admin_provider.dart';
import '../widgets/admin_widgets.dart';
import 'payments_view.dart';
import 'users_view.dart';

/// The signed-in console: a sidebar and the selected section.
class AdminShell extends StatefulWidget {
  const AdminShell({super.key});

  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final admin = context.watch<AdminProvider>();
    final auth = context.watch<AdminAuthProvider>();

    // Surface errors from background loads/actions once.
    final err = admin.takeError();
    if (err != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showAdminSnack(context, err, error: true);
      });
    }

    return Scaffold(
      body: Row(
        children: [
          Container(
            width: 250,
            color: AdminColors.panelAlt,
            padding: const EdgeInsets.fromLTRB(14, 22, 14, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      Icon(Icons.admin_panel_settings_outlined, color: AdminColors.accent, size: 26),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'SecureVision\nAdmin',
                          style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800, height: 1.15),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 26),
                _NavItem(
                  icon: Icons.payments_outlined,
                  label: 'Payments',
                  badge: admin.pendingCount,
                  selected: _index == 0,
                  onTap: () => setState(() => _index = 0),
                ),
                const SizedBox(height: 4),
                _NavItem(
                  icon: Icons.people_outline,
                  label: 'Users',
                  selected: _index == 1,
                  onTap: () => setState(() => _index = 1),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    auth.email ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ),
                const SizedBox(height: 8),
                AdminButton(
                  label: 'Sign out',
                  icon: Icons.logout,
                  onPressed: () => auth.signOut(),
                ),
              ],
            ),
          ),
          VerticalDivider(width: 1, color: AdminColors.border),
          Expanded(
            child: _index == 0 ? const PaymentsView() : const UsersView(),
          ),
        ],
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badge = 0,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: selected ? AdminColors.accent.withOpacity(0.16) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? AdminColors.accent.withOpacity(0.4) : Colors.transparent),
          ),
          child: Row(
            children: [
              Icon(icon, size: 19, color: selected ? Colors.white : Colors.white60),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: selected ? Colors.white : Colors.white70,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (badge > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: AdminColors.warn,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '$badge',
                    style: const TextStyle(color: Colors.black, fontSize: 11, fontWeight: FontWeight.w800),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
