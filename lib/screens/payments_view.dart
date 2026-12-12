import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/subscription_model.dart';
import '../providers/admin_auth_provider.dart';
import '../providers/admin_provider.dart';
import '../widgets/admin_widgets.dart';

/// Payments: users who say they have paid, waiting for the admin to confirm the
/// transfer in the bank statement and activate the account.
class PaymentsView extends StatefulWidget {
  const PaymentsView({super.key});

  @override
  State<PaymentsView> createState() => _PaymentsViewState();
}

class _PaymentsViewState extends State<PaymentsView> {
  bool _showHistory = false;

  Future<void> _activate(PaymentRequestModel r) async {
    final admin = context.read<AdminProvider>();
    final adminEmail = context.read<AdminAuthProvider>().email ?? 'admin';
    final plan = SubscriptionModel.nameOf(r.tier);
    final cameras = SubscriptionModel.camerasOf(r.tier);
    final expected = SubscriptionModel.priceLabelOf(r.tier);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Activate the $plan plan?'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Text(
            'Only continue if TZS $expected has arrived in the bank account with the reference '
            '${r.reference}.\n\nThis activates the $plan plan '
            '(${cameras == 1 ? '1 camera' : '$cameras cameras'}, 30 days) for ${r.userEmail}.',
            style: const TextStyle(height: 1.45),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Activate')),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    final expiry = await admin.approveRequest(r, adminLabel: adminEmail);
    if (!mounted) return;
    if (expiry != null) {
      showAdminSnack(context, 'Activated ${r.userEmail} — active until ${formatDate(expiry)}');
    } else {
      showAdminSnack(context, admin.takeError() ?? 'Could not activate the account', error: true);
    }
  }

  Future<void> _reject(PaymentRequestModel r) async {
    final admin = context.read<AdminProvider>();
    final adminEmail = context.read<AdminAuthProvider>().email ?? 'admin';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reject this payment?'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Text(
            'The user is told their payment could not be confirmed and can try again. '
            'Reference ${r.reference}, ${r.userEmail}.',
            style: const TextStyle(height: 1.45),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AdminColors.bad),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reject'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final done = await admin.rejectRequest(r, adminLabel: adminEmail);
    if (!mounted) return;
    if (done) {
      showAdminSnack(context, 'Payment rejected');
    } else {
      showAdminSnack(context, admin.takeError() ?? 'Could not reject the request', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final admin = context.watch<AdminProvider>();
    final list = _showHistory ? admin.history : admin.pendingRequests;

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 26, 28, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Payments', style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(
            'Check each payment in the bank statement, then activate the account.',
            style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 13),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              _Tab(
                label: 'Pending (${admin.pendingCount})',
                selected: !_showHistory,
                onTap: () => setState(() => _showHistory = false),
              ),
              const SizedBox(width: 8),
              _Tab(
                label: 'History',
                selected: _showHistory,
                onTap: () => setState(() => _showHistory = true),
              ),
              const Spacer(),
              if (_showHistory)
                AdminButton(
                  label: 'Refresh',
                  icon: Icons.refresh,
                  compact: true,
                  onPressed: () => admin.loadHistory(),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: list.isEmpty
                ? EmptyState(
                    icon: _showHistory ? Icons.history : Icons.inbox_outlined,
                    title: _showHistory
                        ? (admin.historyLoaded ? 'No payment history yet' : 'Loading…')
                        : 'No pending payments',
                    subtitle: _showHistory
                        ? null
                        : 'New payment notices appear here as soon as a user taps "I\'ve made the payment".',
                  )
                : ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, i) => _showHistory
                        ? _HistoryRow(request: list[i])
                        : _PendingCard(
                            request: list[i],
                            busy: admin.isBusy(list[i].id),
                            onActivate: () => _activate(list[i]),
                            onReject: () => _reject(list[i]),
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.label, required this.selected, required this.onTap});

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
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? AdminColors.accent.withOpacity(0.18) : Colors.white.withOpacity(0.05),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: selected ? AdminColors.accent.withOpacity(0.5) : Colors.transparent),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : Colors.white60,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _PendingCard extends StatelessWidget {
  const _PendingCard({
    required this.request,
    required this.busy,
    required this.onActivate,
    required this.onReject,
  });

  final PaymentRequestModel request;
  final bool busy;
  final VoidCallback onActivate;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final expected = SubscriptionModel.tierPrices[r.tier] ?? 0;
    final mismatch = r.amount != expected;
    final initial = r.userEmail.isNotEmpty ? r.userEmail[0].toUpperCase() : '?';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AdminColors.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AdminColors.warn.withOpacity(0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 19,
                backgroundColor: AdminColors.accent.withOpacity(0.2),
                child: Text(initial, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(
                      r.userEmail.isEmpty ? 'Unknown user' : r.userEmail,
                      style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${timeAgo(r.requestedAt)} · ${formatDateTime(r.requestedAt)}',
                      style: const TextStyle(color: Colors.white38, fontSize: 12),
                    ),
                  ],
                ),
              ),
              PlanChip(r.tier),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 32,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              _Fact(
                label: 'Amount to confirm',
                child: Text(
                  'TZS ${SubscriptionModel.formatAmount(expected)}',
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ),
              _Fact(
                label: 'Reference to look for',
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SelectableText(
                      r.reference,
                      style: const TextStyle(
                        color: Color(0xFFfbbf24),
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: 'Copy reference',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => copyText(context, 'Reference', r.reference),
                      icon: const Icon(Icons.copy_rounded, size: 16, color: Colors.white54),
                    ),
                  ],
                ),
              ),
              if (mismatch)
                StatusChip(
                  'Request says TZS ${SubscriptionModel.formatAmount(r.amount)}',
                  AdminColors.warn,
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              AdminButton(
                label: busy ? 'Working…' : 'Activate account',
                icon: Icons.check_circle_outline,
                style: AdminButtonStyle.primary,
                onPressed: busy ? null : onActivate,
              ),
              const SizedBox(width: 10),
              AdminButton(
                label: 'Reject',
                icon: Icons.close,
                style: AdminButtonStyle.danger,
                onPressed: busy ? null : onReject,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Colors.white38, fontSize: 11)),
        const SizedBox(height: 3),
        child,
      ],
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.request});

  final PaymentRequestModel request;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final approved = r.status == PaymentRequestStatus.approved;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AdminColors.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AdminColors.border),
      ),
      child: Row(
        children: [
          StatusChip(approved ? 'Approved' : 'Rejected', approved ? AdminColors.good : AdminColors.bad),
          const SizedBox(width: 14),
          Expanded(
            flex: 3,
            child: SelectableText(
              r.userEmail.isEmpty ? 'Unknown user' : r.userEmail,
              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          PlanChip(r.tier),
          const SizedBox(width: 14),
          SizedBox(
            width: 110,
            child: Text(
              'TZS ${SubscriptionModel.formatAmount(SubscriptionModel.tierPrices[r.tier] ?? 0)}',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ),
          SizedBox(
            width: 110,
            child: SelectableText(
              r.reference,
              style: const TextStyle(color: Color(0xFFfbbf24), fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
          SizedBox(
            width: 140,
            child: Text(
              formatDateTime(r.resolvedAt ?? r.requestedAt),
              textAlign: TextAlign.right,
              style: const TextStyle(color: Colors.white38, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
