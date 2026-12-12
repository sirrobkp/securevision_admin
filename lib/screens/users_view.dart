import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/subscription_model.dart';
import '../providers/admin_auth_provider.dart';
import '../providers/admin_provider.dart';
import '../widgets/admin_widgets.dart';

enum _Filter { all, active, expired, noPlan }

/// Users: everyone's plan at a glance, with manual activate / deactivate.
/// (Normal activations come from the Payments screen; this is for exceptions.)
class UsersView extends StatefulWidget {
  const UsersView({super.key});

  @override
  State<UsersView> createState() => _UsersViewState();
}

class _UsersViewState extends State<UsersView> {
  String _query = '';
  _Filter _filter = _Filter.all;

  (String, Color) _status(AdminUserSummary u) {
    if (u.isActive) return ('Active', AdminColors.good);
    if (u.isSubscribed && u.isExpired) return ('Expired', AdminColors.warn);
    return ('No plan', const Color(0xFF94a3b8));
  }

  bool _matchesFilter(AdminUserSummary u) {
    switch (_filter) {
      case _Filter.all:
        return true;
      case _Filter.active:
        return u.isActive;
      case _Filter.expired:
        return u.isSubscribed && u.isExpired;
      case _Filter.noPlan:
        return !u.isActive && !(u.isSubscribed && u.isExpired);
    }
  }

  Future<SubscriptionTier?> _pickPlan(String email, {SubscriptionTier? current}) {
    SubscriptionTier selected = current != null && SubscriptionModel.sellablePlans.contains(current)
        ? current
        : SubscriptionModel.sellablePlans.first;
    return showDialog<SubscriptionTier>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Choose a plan'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Activate for $email for 30 days.',
                    style: const TextStyle(color: Colors.white60, height: 1.4)),
                const SizedBox(height: 12),
                for (final tier in SubscriptionModel.sellablePlans)
                  RadioListTile<SubscriptionTier>(
                    value: tier,
                    groupValue: selected,
                    onChanged: (v) => setLocal(() => selected = v ?? selected),
                    title: Text(SubscriptionModel.nameOf(tier)),
                    subtitle: Text(
                      'TZS ${SubscriptionModel.priceLabelOf(tier)} · '
                      '${SubscriptionModel.camerasOf(tier) == 1 ? '1 camera' : '${SubscriptionModel.camerasOf(tier)} cameras'}',
                    ),
                  ),
                const SizedBox(height: 4),
                const Text(
                  'This does not check any payment. Use it only when you have already '
                  'confirmed the money (or for an exception).',
                  style: TextStyle(color: Colors.white38, fontSize: 12, height: 1.4),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, selected), child: const Text('Activate')),
          ],
        ),
      ),
    );
  }

  Future<void> _activate(AdminUserSummary u) async {
    final admin = context.read<AdminProvider>();
    final adminEmail = context.read<AdminAuthProvider>().email ?? 'admin';
    final email = admin.emailFor(u);
    final tier = await _pickPlan(email, current: u.isActive ? u.tier : null);
    if (tier == null || !mounted) return;
    final expiry = await admin.activateUser(u.uid, tier, adminLabel: adminEmail);
    if (!mounted) return;
    if (expiry != null) {
      showAdminSnack(context, 'Activated $email — active until ${formatDate(expiry)}');
    } else {
      showAdminSnack(context, admin.takeError() ?? 'Could not activate the account', error: true);
    }
  }

  Future<void> _deactivate(AdminUserSummary u) async {
    final admin = context.read<AdminProvider>();
    final email = admin.emailFor(u);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Deactivate this account?'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Text(
            '$email will be locked out of the app until a plan is activated again. '
            'There is no free plan to fall back to.',
            style: const TextStyle(height: 1.45),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AdminColors.bad),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Deactivate'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final done = await admin.deactivateUser(u.uid);
    if (!mounted) return;
    if (done) {
      showAdminSnack(context, 'Deactivated $email');
    } else {
      showAdminSnack(context, admin.takeError() ?? 'Could not deactivate the account', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final admin = context.watch<AdminProvider>();
    final q = _query.trim().toLowerCase();

    final users = admin.users.where(_matchesFilter).where((u) {
      if (q.isEmpty) return true;
      return admin.emailFor(u).toLowerCase().contains(q) || u.uid.toLowerCase().contains(q);
    }).toList()
      ..sort((a, b) => admin.emailFor(a).toLowerCase().compareTo(admin.emailFor(b).toLowerCase()));

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 26, 28, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Users', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(
            '${admin.users.length} accounts · '
            '${admin.users.where((u) => u.isActive).length} with an active plan',
            style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 13),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              SizedBox(
                width: 320,
                child: TextField(
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Search by email or user id',
                    prefixIcon: const Icon(Icons.search, size: 18),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              for (final f in _Filter.values) ...[
                _FilterChip(
                  label: switch (f) {
                    _Filter.all => 'All',
                    _Filter.active => 'Active',
                    _Filter.expired => 'Expired',
                    _Filter.noPlan => 'No plan',
                  },
                  selected: _filter == f,
                  onTap: () => setState(() => _filter = f),
                ),
                const SizedBox(width: 6),
              ],
              const Spacer(),
              AdminButton(
                label: 'Refresh',
                icon: Icons.refresh,
                compact: true,
                onPressed: () => admin.loadUsers(),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const _HeaderRow(),
          const SizedBox(height: 6),
          Expanded(
            child: users.isEmpty
                ? EmptyState(
                    icon: Icons.people_outline,
                    title: admin.usersLoaded ? 'No users match' : 'Loading…',
                  )
                : ListView.separated(
                    itemCount: users.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (context, i) {
                      final u = users[i];
                      final (label, color) = _status(u);
                      final busy = admin.isBusy(u.uid);
                      return Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                        decoration: BoxDecoration(
                          color: AdminColors.panel,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AdminColors.border),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 4,
                              child: SelectableText(
                                admin.emailFor(u),
                                style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: u.isSubscribed && u.tier != SubscriptionTier.free
                                    ? PlanChip(u.tier)
                                    : const Text('—', style: TextStyle(color: Colors.white38)),
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Align(alignment: Alignment.centerLeft, child: StatusChip(label, color)),
                            ),
                            Expanded(
                              flex: 1,
                              child: Text(
                                u.isActive ? '${u.maxCameras}' : '—',
                                style: const TextStyle(color: Colors.white70, fontSize: 13),
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Text(
                                u.expiryDate == null ? '—' : formatDate(u.expiryDate!),
                                style: TextStyle(
                                  color: u.isExpired ? AdminColors.warn : Colors.white70,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 250,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  AdminButton(
                                    label: u.isActive ? 'Change / renew' : 'Activate',
                                    icon: Icons.check_circle_outline,
                                    compact: true,
                                    onPressed: busy ? null : () => _activate(u),
                                  ),
                                  if (u.isActive) ...[
                                    const SizedBox(width: 8),
                                    AdminButton(
                                      label: 'Deactivate',
                                      icon: Icons.block,
                                      compact: true,
                                      style: AdminButtonStyle.danger,
                                      onPressed: busy ? null : () => _deactivate(u),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow();

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(color: Colors.white38, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6);
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(flex: 4, child: Text('EMAIL', style: style)),
          Expanded(flex: 2, child: Text('PLAN', style: style)),
          Expanded(flex: 2, child: Text('STATUS', style: style)),
          Expanded(flex: 1, child: Text('CAMERAS', style: style)),
          Expanded(flex: 2, child: Text('EXPIRES', style: style)),
          SizedBox(width: 250),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? AdminColors.accent.withOpacity(0.18) : Colors.white.withOpacity(0.05),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: selected ? AdminColors.accent.withOpacity(0.5) : Colors.transparent),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : Colors.white60,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
