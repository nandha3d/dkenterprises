import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers.dart';
import '../../../core/sync/sync_worker.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/ui/adaptive_layout.dart';
import '../../../core/ui/company_switcher_sheet.dart';
import '../../../core/ui/guided_tour_sheet.dart';
import '../../../core/ui/status_chip.dart';

class ProfileScreen extends ConsumerWidget {
  final bool embedded;

  const ProfileScreen({super.key, this.embedded = true});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authNotifierProvider);
    final syncWorker = ref.watch(syncWorkerProvider);
    final syncState = syncWorker.state;
    final skin = RippleSkin.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final user = authState.user;
    final role = (user?.role ?? '').toLowerCase();
    final username = (user?.username ?? user?.name ?? '').toLowerCase();
    final isStaffOrDriver = role == 'tankerdriver' ||
        role == 'deliverydriver' ||
        role == 'driver' ||
        role == 'cashier' ||
        role == 'fieldagent' ||
        role == 'agent' ||
        username == 'tanker_driver' ||
        username == 'driver' ||
        username == 'cashier' ||
        username == 'agent';

    final canSwitchCompany = !isStaffOrDriver;

    final identityCard = _ProfileSurface(
      child: Row(
        children: [
          CircleAvatar(
            radius: 30,
            backgroundColor: skin.primary.withValues(alpha: 0.14),
            child: Text(
              authState.user?.name.isNotEmpty == true
                  ? authState.user!.name.substring(0, 1).toUpperCase()
                  : 'U',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                color: skin.primary,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  authState.user?.name ?? 'User Profile',
                  style: AppTypography.title.copyWith(fontSize: 18, color: skin.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  '@${authState.user?.username ?? ""} • ${authState.user?.role.toUpperCase() ?? ""}',
                  style: AppTypography.caption.copyWith(color: skin.muted),
                ),
                if (authState.user?.phone != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Phone: ${authState.user!.phone}',
                    style: AppTypography.caption.copyWith(color: skin.muted),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );

    final organizationCard = _ProfileSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Active Organization',
                style: AppTypography.section.copyWith(fontSize: 15, color: skin.ink),
              ),
              if (canSwitchCompany)
                TextButton.icon(
                  onPressed: () => CompanySwitcherSheet.show(context),
                  icon: const Icon(Icons.swap_horiz_rounded, size: 16),
                  label: const Text('Switch / Add'),
                ),
            ],
          ),
          Divider(height: 16, color: skin.hairline),
          _buildDetailRow('Company', authState.activeCompany?.name ?? '—', skin),
          _buildDetailRow('Industry', authState.activeCompany?.industry ?? 'Standard ERP', skin),
          _buildDetailRow('Branch', authState.activeBranch?.name ?? 'Main Branch', skin),
          _buildDetailRow('Financial Year', authState.activeFinancialYear?.name ?? 'FY 2026-27', skin),
        ],
      ),
    );

    final syncCard = _ProfileSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Offline Sync Centre',
                style: AppTypography.section.copyWith(fontSize: 15, color: skin.ink),
              ),
              StatusChip(
                status: syncState.status == SyncStatus.synced
                    ? DocumentStatus.synced
                    : syncState.status == SyncStatus.syncing
                        ? DocumentStatus.syncing
                        : DocumentStatus.offline,
                customLabel: syncState.status == SyncStatus.synced
                    ? 'Synced'
                    : '${syncState.pendingCount} Pending',
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'All field sales, tanker trips, attendance, and expense records are safely held in local SQLite storage until server connectivity is verified.',
            style: AppTypography.caption.copyWith(color: skin.muted),
          ),
          if (syncState.lastSyncedAt != null) ...[
            const SizedBox(height: 6),
            Text(
              'Last Sync: ${DateFormat('dd MMM yyyy, hh:mm:ss a').format(syncState.lastSyncedAt!)}',
              style: AppTypography.caption.copyWith(color: skin.muted, fontSize: 11),
            ),
          ],
          const SizedBox(height: 14),
          ElevatedButton.icon(
            onPressed: () async {
              final count = syncWorker.state.pendingCount;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    count > 0
                        ? 'Syncing $count offline record(s) to server...'
                        : 'Checking server sync status...',
                  ),
                  duration: const Duration(seconds: 1),
                ),
              );
              await syncWorker.drainOutbox();
              if (context.mounted) {
                ref.read(dashboardRefreshSignalProvider.notifier).state++;
                final remaining = syncWorker.state.pendingCount;
                if (remaining == 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('All offline records successfully synced to ERP server!'),
                      backgroundColor: AppColors.success,
                    ),
                  );
                } else {
                  final err = syncWorker.state.lastError ?? 'Server rejected sync.';
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('$remaining records pending. $err'),
                      backgroundColor: AppColors.warning,
                    ),
                  );
                }
              }
            },
            icon: const Icon(Icons.sync_rounded, size: 18),
            label: const Text('Sync Outbox Now'),
          ),
        ],
      ),
    );

    final preferencesCard = _ProfileSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Preferences & Setup',
            style: AppTypography.section.copyWith(fontSize: 15, color: skin.ink),
          ),
          Divider(height: 16, color: skin.hairline),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.domain_rounded, color: skin.primary),
            title: Text('Company & Workspace Directory', style: TextStyle(fontSize: 14, color: skin.ink)),
            subtitle: Text(
              '${authState.activeCompany?.name ?? "Select"} • All Entities',
              style: TextStyle(fontSize: 12, color: skin.muted),
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push('/workspace'),
          ),
          Divider(height: 16, color: skin.hairline),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.auto_stories_rounded, color: skin.primary),
            title: Text('Beginner Setup Guided Tour', style: TextStyle(fontSize: 14, color: skin.ink)),
            subtitle: Text('Step-by-step owner setup guide — open anytime', style: TextStyle(fontSize: 12, color: skin.muted)),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => GuidedSetupTourSheet.show(context),
          ),
          Divider(height: 16, color: skin.hairline),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded, color: skin.primary),
            title: Text('Theme Appearance', style: TextStyle(fontSize: 14, color: skin.ink)),
            subtitle: Text(isDark ? 'Dark Theme' : 'Light Theme', style: TextStyle(fontSize: 12, color: skin.muted)),
            trailing: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'light', label: Text('Light')),
                ButtonSegment(value: 'dark', label: Text('Dark')),
              ],
              selected: {isDark ? 'dark' : 'light'},
              onSelectionChanged: (selected) {
                ref.read(themeModeProvider.notifier).setThemeMode(
                      selected.first == 'dark' ? ThemeMode.dark : ThemeMode.light,
                    );
              },
            ),
          ),
          Divider(height: 16, color: skin.hairline),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.notifications_none_rounded, color: skin.primary),
            title: Text('Notifications & Sync Center', style: TextStyle(fontSize: 14, color: skin.ink)),
            subtitle: Text('Outbox queue status & low-stock alerts', style: TextStyle(fontSize: 12, color: skin.muted)),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push('/notifications'),
          ),
        ],
      ),
    );

    final footerAndLogout = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Column(
            children: [
              Text(
                'DK Enterprises Mobile v1.0.0+1 (Build 2026.11)',
                style: AppTypography.caption.copyWith(color: skin.muted, fontSize: 11),
              ),
              Text(
                'API: ${ApiEndpoints.baseUrl}',
                style: AppTypography.caption.copyWith(color: skin.muted, fontSize: 11),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: () async {
            final confirm = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Confirm Sign Out'),
                content: const Text('Are you sure you want to end your current ERP session?'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(false),
                    child: const Text('Cancel'),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: const Text('Sign Out'),
                  ),
                ],
              ),
            );

            if (confirm == true) {
              await ref.read(authNotifierProvider.notifier).logout();
              if (context.mounted) {
                context.go('/login');
              }
            }
          },
          icon: const Icon(Icons.logout_rounded, color: AppColors.danger, size: 20),
          label: const Text(
            'Sign Out of Account',
            style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.bold),
          ),
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: AppColors.danger, width: 1.5),
          ),
        ),
        const SizedBox(height: 32),
      ],
    );

    return Scaffold(
      backgroundColor: skin.canvas,
      appBar: embedded ? null : AppBar(title: const Text('My Profile & Settings')),
      body: AdaptivePageConstraint(
        maxWidth: 1120,
        child: LayoutBuilder(
          builder: (ctx, constraints) {
            if (constraints.maxWidth < 760) {
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  identityCard,
                  const SizedBox(height: 14),
                  organizationCard,
                  const SizedBox(height: 14),
                  syncCard,
                  const SizedBox(height: 14),
                  preferencesCard,
                  const SizedBox(height: 18),
                  footerAndLogout,
                ],
              );
            }

            return SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          children: [
                            identityCard,
                            const SizedBox(height: 14),
                            organizationCard,
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          children: [
                            syncCard,
                            const SizedBox(height: 14),
                            preferencesCard,
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  footerAndLogout,
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildDetailRow(String label, String value, RippleSkin skin) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: AppTypography.caption.copyWith(color: skin.muted)),
          Text(value, style: AppTypography.label.copyWith(color: skin.ink, fontSize: 13)),
        ],
      ),
    );
  }
}

class _ProfileSurface extends StatelessWidget {
  final Widget child;

  const _ProfileSurface({required this.child});

  @override
  Widget build(BuildContext context) {
    final skin = RippleSkin.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: skin.hairline),
      ),
      child: child,
    );
  }
}
