import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../gps/gps_enforcement_gate.dart';
import '../providers.dart';
import '../routing/role_navigation.dart';
import '../sync/sync_worker.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'adaptive_layout.dart';
import 'company_switcher_sheet.dart';
import 'fluid_curved_nav_bar.dart';
import 'guided_tour_sheet.dart';
import 'quick_action_sheet.dart';

class AppScaffold extends ConsumerWidget {
  final Widget child;
  final int currentIndex;

  const AppScaffold({
    super.key,
    required this.child,
    required this.currentIndex,
  });

  Future<void> _confirmSignOut(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign Out'),
        content: const Text(
          'Sign out of this shift? Pending offline records will stay saved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: const Text('Sign Out'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(authNotifierProvider.notifier).logout();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authNotifierProvider);
    final syncState = ref.watch(syncWorkerProvider).state;
    final unreadNotifications = ref.watch(pushNotificationServiceProvider).unreadCount;
    final rippleRole = ref.watch(activeRippleRoleProvider);
    final skin = RippleSkin.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isAdmin = rippleRole == RippleRole.admin;

    final rawCompName = authState.activeCompany?.name.trim() ?? '';
    final companyName = rawCompName.isNotEmpty ? rawCompName : 'DK Enterprises';
    final rawBranchName = authState.activeBranch?.name.trim() ?? '';
    final branchName = rawBranchName.isNotEmpty ? rawBranchName : 'Main';

    final (syncColor, syncTooltip) = switch (syncState.status) {
      SyncStatus.synced => (AppColors.rippleMint, 'All records synced'),
      SyncStatus.syncing => (AppColors.rippleSky, 'Syncing offline records...'),
      SyncStatus.offline => (AppColors.rippleHoney, '${syncState.pendingCount} pending offline records'),
      SyncStatus.error => (AppColors.rippleRuby, 'Sync error: ${syncState.lastError ?? "Check connection"}'),
    };

    final roleTabs = navTabsForRole(rippleRole);
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final useTabletRail = viewportWidth >= 900;
    final isCompactPhone = viewportWidth < 520;
    final expandedRail = viewportWidth >= 1120;

    return Scaffold(
      extendBody: !useTabletRail,
      appBar: AppBar(
        backgroundColor: skin.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleSpacing: 16,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: skin.hairline, height: 1),
        ),
        title: InkWell(
          onTap: isAdmin ? () => CompanySwitcherSheet.show(context) : null,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: skin.primary.withValues(alpha: 0.11),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: skin.primary.withValues(alpha: 0.28)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Builder(builder: (context) {
                    final compLower = companyName.toLowerCase();
                    final ind = authState.activeCompany?.industry?.toLowerCase() ?? '';
                    final isDrinka = ind == 'packaged_water' ||
                        compLower.contains('drinka') ||
                        compLower.contains('mineral') ||
                        compLower.contains('20l') ||
                        compLower.contains('can');
                    return Container(
                      width: 22,
                      height: 22,
                      margin: const EdgeInsets.only(right: 6),
                      padding: const EdgeInsets.all(1.5),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(5),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 3,
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: Image.asset(
                          isDrinka ? 'assets/images/drinka_logo.png' : 'assets/images/dk_logo.png',
                          fit: BoxFit.contain,
                        ),
                      ),
                    );
                  }),
                  Flexible(
                    child: Text(
                      companyName,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: skin.primary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '($branchName)',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: skin.muted,
                    ),
                  ),
                  if (isAdmin) ...[
                    const SizedBox(width: 2),
                    Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: skin.primary),
                  ],
                ],
              ),
            ),
          ),
        ),
        actions: [
          if (!isCompactPhone)
            IconButton(
              icon: Icon(Icons.fingerprint_rounded, size: 20, color: skin.ink),
              tooltip: 'Geofenced Shift Attendance',
              onPressed: () => context.push('/hrm/attendance'),
            ),
          IconButton(
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(Icons.notifications_none_rounded, size: 22, color: skin.ink),
                if (unreadNotifications > 0)
                  Positioned(
                    right: -6,
                    top: -5,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF97316),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: skin.surface, width: 1.2),
                      ),
                      constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                      alignment: Alignment.center,
                      child: Text(
                        unreadNotifications > 99 ? '99+' : '$unreadNotifications',
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          height: 1.0,
                        ),
                      ),
                    ),
                  )
                else if (syncState.pendingCount > 0 || syncState.status == SyncStatus.error)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: syncColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
            tooltip: 'Notifications & Sync Center',
            onPressed: () {
              ref.read(pushNotificationServiceProvider).markLocalRead();
              context.push('/notifications');
            },
          ),
          if (!isCompactPhone) ...[
            if (rippleRole == RippleRole.cafe)
              IconButton(
                icon: Icon(Icons.person_outline_rounded, size: 20, color: skin.ink),
                tooltip: 'Profile & Account',
                onPressed: () => context.push('/profile'),
              ),
            IconButton(
              icon: Icon(isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded, size: 20),
              tooltip: isDark ? 'Switch to Light Theme' : 'Switch to Dark Theme',
              onPressed: () => ref.read(themeModeProvider.notifier).toggleTheme(),
            ),
            if (isAdmin)
              IconButton(
                icon: Icon(Icons.auto_stories_rounded, size: 20, color: skin.primary),
                tooltip: 'Beginner Setup Guided Tour',
                onPressed: () => GuidedSetupTourSheet.show(context),
              ),
            if (isAdmin)
              IconButton(
                icon: const Icon(Icons.domain_rounded, size: 20),
                tooltip: 'Group Workspace',
                onPressed: () => context.go('/workspace'),
              ),
          ],
          if (!isAdmin)
            IconButton(
              key: const Key('appbar_logout_btn'),
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.logout_rounded, size: 20, color: skin.ink),
              tooltip: 'Sign Out',
              onPressed: () => _confirmSignOut(context, ref),
            ),
          if (isCompactPhone)
            PopupMenuButton<String>(
              tooltip: 'Quick Tools',
              icon: Icon(Icons.tune_rounded, size: 20, color: skin.ink),
              onSelected: (value) {
                switch (value) {
                  case 'attendance':
                    context.push('/hrm/attendance');
                  case 'profile':
                    context.push('/profile');
                  case 'theme':
                    ref.read(themeModeProvider.notifier).toggleTheme();
                  case 'tour':
                    GuidedSetupTourSheet.show(context);
                  case 'workspace':
                    context.go('/workspace');
                  case 'logout':
                    _confirmSignOut(context, ref);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'attendance',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.fingerprint_rounded, size: 20),
                    title: Text('Shift Attendance'),
                  ),
                ),
                if (rippleRole == RippleRole.cafe)
                  const PopupMenuItem(
                    value: 'profile',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.person_outline_rounded, size: 20),
                      title: Text('Profile & Account'),
                    ),
                  ),
                PopupMenuItem(
                  value: 'theme',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                      size: 20,
                    ),
                    title: Text(isDark ? 'Light Theme' : 'Dark Theme'),
                  ),
                ),
                if (isAdmin) ...[
                  const PopupMenuItem(
                    value: 'tour',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.auto_stories_rounded, size: 20),
                      title: Text('10-Step Setup Guide'),
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'workspace',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.domain_rounded, size: 20),
                      title: Text('Group Workspace'),
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'logout',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.logout_rounded, size: 20),
                      title: Text('Sign Out'),
                    ),
                  ),
                ],
              ],
            ),
          Tooltip(
            message: syncTooltip,
            child: InkWell(
              onTap: () => context.push('/notifications'),
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(color: syncColor, shape: BoxShape.circle),
                    ),
                    if (syncState.pendingCount > 0) ...[
                      const SizedBox(width: 4),
                      Text(
                        syncState.pendingCount.toString(),
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: syncColor),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      body: GpsEnforcementGate(
        child: useTabletRail
            ? Row(
                children: [
                  _RippleTabletSideRail(
                    key: const Key('ripple_tablet_side_rail'),
                    tabs: roleTabs,
                    currentIndex: currentIndex.clamp(0, roleTabs.length - 1),
                    expanded: expandedRail,
                    syncColor: syncColor,
                    syncLabel: syncState.pendingCount > 0
                        ? '${syncState.pendingCount} Pending'
                        : 'Synced',
                    onTabSelected: (index) {
                      final tab = roleTabs[index];
                      if (!tab.isCenterAction && tab.route.isNotEmpty) {
                        context.go(tab.route);
                      }
                    },
                    onQuickActionTap: () => QuickActionSheet.show(context),
                  ),
                  Expanded(
                    child: AdaptivePageConstraint(
                      maxWidth: 1520,
                      child: child,
                    ),
                  ),
                ],
              )
            : AdaptivePageConstraint(
                maxWidth: 1600,
                child: child,
              ),
      ),
      bottomNavigationBar: useTabletRail
          ? null
          : SafeArea(
              top: false,
              child: FluidCurvedNavBar(
                currentIndex: currentIndex.clamp(0, roleTabs.length - 1),
                onTabSelected: (index) {
                  final tab = roleTabs[index];
                  if (!tab.isCenterAction && tab.route.isNotEmpty) {
                    context.go(tab.route);
                  }
                },
                items: roleTabs
                    .map(
                      (t) => FluidNavItem(
                        icon: t.icon,
                        activeIcon: t.activeIcon,
                        label: t.label,
                        tooltip: t.tooltip,
                        isActionOnly: t.isCenterAction,
                        onActionTap: t.isCenterAction ? () => QuickActionSheet.show(context) : null,
                      ),
                    )
                    .toList(),
              ),
            ),
    );
  }
}

class _RippleTabletSideRail extends StatelessWidget {
  final List<RoleNavTab> tabs;
  final int currentIndex;
  final bool expanded;
  final Color syncColor;
  final String syncLabel;
  final ValueChanged<int> onTabSelected;
  final VoidCallback onQuickActionTap;

  const _RippleTabletSideRail({
    super.key,
    required this.tabs,
    required this.currentIndex,
    required this.expanded,
    required this.syncColor,
    required this.syncLabel,
    required this.onTabSelected,
    required this.onQuickActionTap,
  });

  @override
  Widget build(BuildContext context) {
    final skin = RippleSkin.of(context);
    final railWidth = expanded ? 220.0 : 88.0;

    return Container(
      width: railWidth,
      decoration: BoxDecoration(
        color: skin.surface,
        border: Border(right: BorderSide(color: skin.hairline, width: 1)),
      ),
      padding: EdgeInsets.fromLTRB(expanded ? 14 : 10, 14, expanded ? 14 : 10, 16),
      child: Column(
        children: [
          // Quick Action Primary CTA at top of rail
          SizedBox(
            width: double.infinity,
            child: Material(
              color: skin.primary,
              borderRadius: BorderRadius.circular(16),
              elevation: 0,
              child: InkWell(
                key: const Key('tablet_rail_quick_action_btn'),
                onTap: onQuickActionTap,
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: expanded ? 14 : 8,
                    vertical: 12,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add_rounded, color: skin.navActiveIcon, size: 22),
                      if (expanded) ...[
                        const SizedBox(width: 8),
                        const Text(
                          'Quick Action',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: ListView.separated(
              itemCount: tabs.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (_, idx) {
                final tab = tabs[idx];
                if (tab.isCenterAction) return const SizedBox.shrink();
                final isSelected = idx == currentIndex;
                return Material(
                  color: isSelected
                      ? skin.primary.withValues(alpha: 0.13)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    onTap: () => onTabSelected(idx),
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: expanded ? 12 : 6,
                        vertical: expanded ? 11 : 10,
                      ),
                      child: expanded
                          ? Row(
                              children: [
                                Icon(
                                  isSelected ? tab.activeIcon : tab.icon,
                                  color: isSelected ? skin.primary : skin.muted,
                                  size: 21,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    tab.label,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                      color: isSelected ? skin.primary : skin.ink,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            )
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isSelected ? tab.activeIcon : tab.icon,
                                  color: isSelected ? skin.primary : skin.muted,
                                  size: 22,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  tab.label,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                    color: isSelected ? skin.primary : skin.muted,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                    ),
                  ),
                );
              },
            ),
          ),
          // Sync Badge Footer
          Container(
            padding: EdgeInsets.symmetric(horizontal: expanded ? 12 : 6, vertical: 8),
            decoration: BoxDecoration(
              color: skin.surface2,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: skin.hairline),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: syncColor, shape: BoxShape.circle),
                ),
                if (expanded) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      syncLabel,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: skin.muted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
