import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/operations/presentation/fleet_dispatch_sheet.dart';
import '../network/api_endpoints.dart';
import '../providers.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../theme/app_typography.dart';
import 'company_switcher_sheet.dart';

/// Interactive 10-Step Beginner Setup Guided Tour modal accessible anytime on mobile.
class GuidedSetupTourSheet extends ConsumerStatefulWidget {
  final int? initialStep;

  const GuidedSetupTourSheet({super.key, this.initialStep});

  static Future<void> show(BuildContext parentContext, {int? initialStep}) async {
    final action = await showModalBottomSheet<Map<String, dynamic>>(
      context: parentContext,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => GuidedSetupTourSheet(initialStep: initialStep),
    );
    if (action == null || !parentContext.mounted) return;

    final type = (action['type'] ?? '').toString();
    final target = (action['target'] ?? '').toString();

    if (type == 'sheet') {
      if (target == 'company_switcher') {
        await CompanySwitcherSheet.show(parentContext);
      } else if (target == 'fleet_dispatch') {
        final tab = int.tryParse((action['tab'] ?? '0').toString()) ?? 0;
        await FleetDispatchSheet.show(parentContext, initialTab: tab);
      }
    } else if (type == 'route' && target.isNotEmpty) {
      parentContext.push(target);
    }
  }

  @override
  ConsumerState<GuidedSetupTourSheet> createState() =>
      _GuidedSetupTourSheetState();
}

class _GuidedSetupTourSheetState extends ConsumerState<GuidedSetupTourSheet> {
  late Map<String, dynamic> _tourData;
  int _currentStep = 1;
  bool _isLoading = true;
  bool _isSaving = false;
  bool _showChecklist = false;
  bool _pendingOnlyFilter = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _tourData = _defaultTourPayload();
    if (widget.initialStep != null &&
        widget.initialStep! >= 1 &&
        widget.initialStep! <= 10) {
      _currentStep = widget.initialStep!;
    }
    _fetchLiveTour();
  }

  Future<void> _fetchLiveTour() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _statusMessage = null;
      });
    }

    final companyId = ref.read(authNotifierProvider).activeCompany?.id ?? 1;
    final db = ref.read(localDatabaseProvider);
    final cacheKey = 'guided_tour_payload_$companyId';

    try {
      final cached =
          await db.getCache(cacheKey).timeout(const Duration(milliseconds: 400));
      if (cached is Map && cached['steps'] is List && mounted) {
        setState(() {
          _tourData = Map<String, dynamic>.from(cached);
          if (widget.initialStep == null) {
            final lastStep =
                int.tryParse((_tourData['last_step'] ?? 1).toString()) ?? 1;
            _currentStep = lastStep.clamp(1, _steps.length);
          }
        });
      }
    } catch (_) {}

    final client = ref.read(apiClientProvider);
    final res = await client.get<Map<String, dynamic>>(
      ApiEndpoints.onboardingGuidedTour,
      fromJson: (raw) {
        if (raw is Map && raw['data'] is Map) {
          return Map<String, dynamic>.from(raw['data'] as Map);
        }
        return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      },
    );

    if (!mounted) return;

    if (res.isSuccess &&
        res.dataOrNull != null &&
        res.dataOrNull!['steps'] is List) {
      final live = res.dataOrNull!;
      await db.saveCache(cacheKey, live);
      setState(() {
        _tourData = live;
        if (widget.initialStep == null) {
          final lastStep =
              int.tryParse((live['last_step'] ?? live['recommended_step'] ?? 1).toString()) ??
                  1;
          _currentStep = lastStep.clamp(1, _steps.length);
        }
        _isLoading = false;
      });
    } else {
      setState(() {
        _isLoading = false;
        _statusMessage = 'Offline preview mode (live metrics will sync online)';
      });
    }
  }

  Future<void> _saveProgress(Map<String, dynamic> payload) async {
    if (_isSaving) return;
    setState(() => _isSaving = true);

    final client = ref.read(apiClientProvider);
    final res = await client.post<Map<String, dynamic>>(
      ApiEndpoints.onboardingGuidedTourProgress,
      data: payload,
      fromJson: (raw) {
        if (raw is Map && raw['data'] is Map) {
          return Map<String, dynamic>.from(raw['data'] as Map);
        }
        return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      },
    );

    final companyId = ref.read(authNotifierProvider).activeCompany?.id ?? 1;
    final db = ref.read(localDatabaseProvider);

    if (payload.containsKey('dismissed_auto_show')) {
      await db.saveCache(
        'guided_tour_dismissed_$companyId',
        payload['dismissed_auto_show'] == true,
      );
    }
    if (payload['reset'] == true) {
      await db.saveCache('guided_tour_dismissed_$companyId', false);
    }

    if (!mounted) return;

    if (res.isSuccess &&
        res.dataOrNull != null &&
        res.dataOrNull!['steps'] is List) {
      await db.saveCache('guided_tour_payload_$companyId', res.dataOrNull!);
      setState(() {
        _tourData = res.dataOrNull!;
        _isSaving = false;
      });
    } else {
      setState(() => _isSaving = false);
    }
  }

  List<Map<String, dynamic>> get _steps {
    final raw = _tourData['steps'];
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return const [];
  }

  Map<String, dynamic> get _activeStep {
    final steps = _steps;
    if (steps.isEmpty) return <String, dynamic>{};
    final idx = (_currentStep - 1).clamp(0, steps.length - 1);
    return steps[idx];
  }

  Color _themeAccent(String theme) {
    return switch (theme) {
      'purple' => const Color(0xFF7C3AED),
      'sky' => const Color(0xFF0284C7),
      'violet' => const Color(0xFF6D28D9),
      'cyan' => const Color(0xFF0891B2),
      'teal' => const Color(0xFF0D9488),
      'emerald' => const Color(0xFF059669),
      'indigo' => const Color(0xFF4338CA),
      'amber' => const Color(0xFFD97706),
      'orange' => const Color(0xFFEA580C),
      'rose' => const Color(0xFFE11D48),
      _ => AppColors.rippleSky,
    };
  }

  IconData _stepIcon(String iconKey) {
    return switch (iconKey) {
      'building' => Icons.domain_rounded,
      'warehouse' => Icons.warehouse_rounded,
      'shield' => Icons.admin_panel_settings_rounded,
      'truck' => Icons.local_shipping_rounded,
      'driver' => Icons.badge_rounded,
      'box' => Icons.inventory_2_rounded,
      'users' => Icons.groups_rounded,
      'dispatch' => Icons.receipt_long_rounded,
      'receipt' => Icons.payments_rounded,
      'chart' => Icons.analytics_rounded,
      _ => Icons.checklist_rounded,
    };
  }

  void _launchMobileAction(Map<String, dynamic> action) {
    Navigator.of(context).pop(action);
  }

  @override
  Widget build(BuildContext context) {
    final skin = RippleSkin.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final steps = _steps;
    final total = int.tryParse((_tourData['total_steps'] ?? 10).toString()) ?? 10;
    final completed =
        int.tryParse((_tourData['completed_steps'] ?? 0).toString()) ?? 0;
    final pct =
        int.tryParse((_tourData['completion_percent'] ?? 0).toString()) ?? 0;
    final companyName =
        (_tourData['company_name'] ?? 'DK Enterprises').toString();
    final dismissedAuto = _tourData['dismissed_auto_show'] == true;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.92,
      ),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: skin.hairline, width: 1)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Center(
            child: Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: skin.muted.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF7C3AED), Color(0xFF4F46E5)],
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.auto_stories_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Beginner Setup Guided Tour',
                        style: AppTypography.title.copyWith(
                          color: skin.ink,
                          fontSize: 16,
                        ),
                      ),
                      Text(
                        '$companyName • $completed/$total Ready ($pct%)',
                        style: AppTypography.caption.copyWith(color: skin.muted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh Setup Status',
                  onPressed: _isLoading ? null : _fetchLiveTour,
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                ),
                IconButton(
                  tooltip: 'Reset Tour Progress',
                  onPressed: _isSaving
                      ? null
                      : () async {
                          await _saveProgress({'reset': true});
                          if (mounted) {
                            setState(() {
                              _showChecklist = false;
                              _currentStep = 1;
                            });
                          }
                        },
                  icon: const Icon(Icons.restart_alt_rounded, size: 20),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ),
          // Progress Bar + Mode Toggle
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Column(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    minHeight: 6,
                    value: total > 0 ? (completed / total).clamp(0.0, 1.0) : 0,
                    backgroundColor: skin.hairline,
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color(0xFF10B981),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(
                            value: false,
                            icon: Icon(Icons.play_circle_outline_rounded, size: 16),
                            label: Text('Walkthrough'),
                          ),
                          ButtonSegment(
                            value: true,
                            icon: Icon(Icons.checklist_rounded, size: 16),
                            label: Text('Checklist (10)'),
                          ),
                        ],
                        selected: {_showChecklist},
                        onSelectionChanged: (sel) {
                          setState(() => _showChecklist = sel.first);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          if (_statusMessage != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 0),
              child: Row(
                children: [
                  Icon(Icons.info_outline_rounded, size: 14, color: skin.muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _statusMessage!,
                      style: AppTypography.caption.copyWith(
                        color: skin.muted,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          // Step Pill Rail (Walkthrough mode)
          if (!_showChecklist && steps.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 36,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                scrollDirection: Axis.horizontal,
                itemCount: steps.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (ctx, i) {
                  final s = steps[i];
                  final sNum = int.tryParse((s['step'] ?? i + 1).toString()) ?? (i + 1);
                  final isDone = s['is_completed'] == true;
                  final isCurrent = sNum == _currentStep;
                  final shortLabel = (s['short_label'] ?? 'Step $sNum').toString();

                  return InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () {
                      setState(() => _currentStep = sNum);
                      _saveProgress({'last_step': sNum});
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: isCurrent
                            ? skin.primary.withValues(alpha: 0.14)
                            : (isDone
                                ? const Color(0xFF10B981).withValues(alpha: 0.12)
                                : skin.surface2),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: isCurrent
                              ? skin.primary
                              : (isDone
                                  ? const Color(0xFF10B981).withValues(alpha: 0.5)
                                  : skin.hairline),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isDone ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                            size: 14,
                            color: isDone
                                ? const Color(0xFF059669)
                                : (isCurrent ? skin.primary : skin.muted),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '$sNum. $shortLabel',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w600,
                              color: isCurrent
                                  ? skin.primary
                                  : (isDone ? const Color(0xFF059669) : skin.ink),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 10),
          // Content Body
          Expanded(
            child: _showChecklist
                ? _buildChecklistView(skin, steps)
                : _buildWalkthroughView(skin, isDark),
          ),
          // Bottom Navigation Bar
          Container(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
            decoration: BoxDecoration(
              color: skin.surface2,
              border: Border(top: BorderSide(color: skin.hairline)),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Checkbox(
                        value: dismissedAuto,
                        visualDensity: VisualDensity.compact,
                        onChanged: (val) {
                          _saveProgress({'dismissed_auto_show': val ?? false});
                        },
                      ),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => _saveProgress({'dismissed_auto_show': !dismissedAuto}),
                          child: Text(
                            "Don't auto-show on startup (reopen anytime)",
                            style: AppTypography.caption.copyWith(color: skin.muted),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (_currentStep > 1 && !_showChecklist)
                        OutlinedButton.icon(
                          onPressed: () {
                            final prev = _currentStep - 1;
                            setState(() => _currentStep = prev);
                            _saveProgress({'last_step': prev});
                          },
                          icon: const Icon(Icons.chevron_left_rounded, size: 18),
                          label: const Text('Back'),
                        ),
                      const Spacer(),
                      if (_showChecklist)
                        FilledButton.icon(
                          onPressed: () => setState(() => _showChecklist = false),
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text('Back to Walkthrough'),
                        )
                      else if (_currentStep < steps.length)
                        FilledButton.icon(
                          onPressed: () {
                            final next = _currentStep + 1;
                            setState(() => _currentStep = next);
                            _saveProgress({'last_step': next});
                          },
                          icon: const Icon(Icons.chevron_right_rounded, size: 18),
                          label: const Text('Next Step'),
                        )
                      else
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF059669),
                          ),
                          onPressed: () async {
                            await _saveProgress({
                              'mark_completed': true,
                              'dismissed_auto_show': true,
                            });
                            if (mounted) Navigator.of(context).pop();
                          },
                          icon: const Icon(Icons.check_rounded, size: 18),
                          label: const Text('Finish Tour'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWalkthroughView(RippleSkin skin, bool isDark) {
    final s = _activeStep;
    if (s.isEmpty) {
      return const Center(child: Text('No setup steps available.'));
    }

    final accent = _themeAccent((s['theme'] ?? 'purple').toString());
    final iconData = _stepIcon((s['icon'] ?? 'building').toString());
    final isDone = s['is_completed'] == true;
    final isManual = s['manual_completed'] == true;
    final stepKey = (s['key'] ?? '').toString();
    final checklist = (s['checklist'] is List)
        ? (s['checklist'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : const <Map<String, dynamic>>[];
    final mobileAction = s['mobile_action'] is Map
        ? Map<String, dynamic>.from(s['mobile_action'] as Map)
        : null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
      children: [
        // Hero Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: isDark ? 0.18 : 0.08),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: accent.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: skin.surface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(iconData, color: accent, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                (s['pill'] ?? 'Setup Step').toString().toUpperCase(),
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: accent,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: isDone
                                    ? const Color(0xFF10B981).withValues(alpha: 0.18)
                                    : const Color(0xFFF59E0B).withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                (s['status_badge'] ??
                                        (isDone ? 'Configured' : 'Pending'))
                                    .toString(),
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: isDone
                                      ? const Color(0xFF059669)
                                      : const Color(0xFFB45309),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          (s['title'] ?? '').toString(),
                          style: AppTypography.title.copyWith(
                            color: skin.ink,
                            fontSize: 15.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                (s['summary'] ?? '').toString(),
                style: TextStyle(
                  fontSize: 13,
                  color: skin.ink.withValues(alpha: 0.85),
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'What the Owner Needs to Set Up',
          style: AppTypography.section.copyWith(color: skin.ink, fontSize: 14),
        ),
        const SizedBox(height: 8),
        ...checklist.map(
          (item) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.check_circle_outline_rounded,
                    size: 18,
                    color: Color(0xFF059669),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: RichText(
                    text: TextSpan(
                      style: TextStyle(
                        fontSize: 13,
                        color: skin.ink,
                        height: 1.38,
                      ),
                      children: [
                        TextSpan(
                          text: '${item['title'] ?? ''}: ',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        TextSpan(
                          text: (item['detail'] ?? '').toString(),
                          style: TextStyle(color: skin.muted),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if ((s['pro_tip'] ?? '').toString().isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF2563EB).withValues(alpha: isDark ? 0.16 : 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: const Color(0xFF2563EB).withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.lightbulb_outline_rounded,
                  size: 18,
                  color: Color(0xFF2563EB),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'ERP Rule & Tip: ${s['pro_tip']}',
                    style: TextStyle(
                      fontSize: 12,
                      color: isDark ? const Color(0xFFBFDBFE) : const Color(0xFF1E3A8A),
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        // Actions Card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: skin.surface2,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: skin.hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (mobileAction != null) ...[
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: accent),
                  onPressed: () => _launchMobileAction(mobileAction),
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  label: Text((mobileAction['label'] ?? 'Open & Set Up Now').toString()),
                ),
                if ((mobileAction['secondary_route'] ?? '').toString().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => _launchMobileAction({
                      'type': 'route',
                      'target': mobileAction['secondary_route'],
                    }),
                    icon: const Icon(Icons.launch_rounded, size: 16),
                    label: Text(
                      (mobileAction['secondary_label'] ?? 'More Options').toString(),
                    ),
                  ),
                ],
                const Divider(height: 20),
              ],
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  isManual ? 'Step Marked Reviewed' : 'Mark Step Reviewed',
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  isManual
                      ? 'Recorded in your company setup progress'
                      : 'Confirm after reviewing or configuring this area',
                  style: TextStyle(fontSize: 11.5, color: skin.muted),
                ),
                value: isManual,
                onChanged: _isSaving || stepKey.isEmpty
                    ? null
                    : (val) {
                        _saveProgress(
                          val
                              ? {'acknowledge_step': stepKey}
                              : {'unacknowledge_step': stepKey},
                        );
                      },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildChecklistView(
    RippleSkin skin,
    List<Map<String, dynamic>> steps,
  ) {
    final visibleSteps = _pendingOnlyFilter
        ? steps.where((s) => s['is_completed'] != true).toList()
        : steps;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'All Initial Setup Areas',
                  style: AppTypography.section.copyWith(color: skin.ink, fontSize: 14),
                ),
              ),
              FilterChip(
                label: Text(_pendingOnlyFilter ? 'Pending Only' : 'Show All (${steps.length})'),
                selected: _pendingOnlyFilter,
                onSelected: (v) => setState(() => _pendingOnlyFilter = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: visibleSteps.isEmpty
              ? Center(
                  child: Text(
                    'All setup areas are complete! Switch filter to review all 10 steps.',
                    style: AppTypography.caption.copyWith(color: skin.muted),
                    textAlign: TextAlign.center,
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
                  itemCount: visibleSteps.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (ctx, idx) {
                    final s = visibleSteps[idx];
                    final sNum = int.tryParse((s['step'] ?? idx + 1).toString()) ?? (idx + 1);
                    final isDone = s['is_completed'] == true;
                    final mobileAction = s['mobile_action'] is Map
                        ? Map<String, dynamic>.from(s['mobile_action'] as Map)
                        : null;

                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        setState(() {
                          _currentStep = sNum;
                          _showChecklist = false;
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDone
                              ? const Color(0xFF10B981).withValues(alpha: 0.08)
                              : skin.surface2,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isDone
                                ? const Color(0xFF10B981).withValues(alpha: 0.4)
                                : skin.hairline,
                          ),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 15,
                              backgroundColor: isDone
                                  ? const Color(0xFF059669)
                                  : skin.primary.withValues(alpha: 0.14),
                              child: isDone
                                  ? const Icon(Icons.check, size: 16, color: Colors.white)
                                  : Text(
                                      '$sNum',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: skin.primary,
                                      ),
                                    ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    (s['title'] ?? '').toString(),
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: skin.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    (s['status_badge'] ?? '').toString(),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: isDone
                                          ? const Color(0xFF059669)
                                          : const Color(0xFFB45309),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (mobileAction != null)
                              TextButton(
                                onPressed: () => _launchMobileAction(mobileAction),
                                child: const Text('Open'),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  static Map<String, dynamic> _defaultTourPayload() {
    return {
      'company_id': 1,
      'company_name': 'DK Enterprises',
      'total_steps': 10,
      'completed_steps': 0,
      'completion_percent': 0,
      'recommended_step': 1,
      'last_step': 1,
      'dismissed_auto_show': false,
      'should_auto_show': false,
      'steps': [
        {
          'step': 1,
          'key': 'company_profile',
          'short_label': 'Company',
          'pill': 'Foundation Setup',
          'theme': 'purple',
          'icon': 'building',
          'title': '1. Company Profile, GST & Financial Year',
          'summary':
              'Verify company legal & trade name, GST status, state code, active branch, and fiscal year.',
          'checklist': [
            {
              'title': 'Company & GST Identity',
              'detail': 'Check trade name, GSTIN/PAN, state code, and branch.'
            },
            {
              'title': 'Create Multiple Companies',
              'detail': 'Open Company Switcher anytime to spin up new operating units from mobile.'
            },
          ],
          'pro_tip': 'Each company isolates its own stock, billing series, and double-entry books.',
          'is_completed': false,
          'manual_completed': false,
          'status_badge': 'Loading...',
          'mobile_action': {
            'type': 'sheet',
            'target': 'company_switcher',
            'label': 'Manage / Create Company',
            'secondary_route': '/workspace',
            'secondary_label': 'Open Workspace',
          },
        },
        {
          'step': 2,
          'key': 'warehouses',
          'short_label': 'Godowns',
          'pill': 'Inventory Architecture',
          'theme': 'sky',
          'icon': 'warehouse',
          'title': '2. Warehouses, Plants & Storage Godowns',
          'summary': 'Configure plant depots and main storage godowns for stock tracking.',
          'checklist': [
            {
              'title': 'Stock Overview & Counts',
              'detail': 'Verify plant stock quantities and run physical stock audits.'
            },
          ],
          'pro_tip': 'Sales invoices and delivery challans automatically deduct from your warehouse stock.',
          'is_completed': false,
          'manual_completed': false,
          'status_badge': 'Pending Setup',
          'mobile_action': {
            'type': 'route',
            'target': '/inventory',
            'label': 'Open Inventory & Stock',
          },
        },
        {
          'step': 3,
          'key': 'roles_staff',
          'short_label': 'Roles',
          'pill': 'Team & Permissions',
          'theme': 'violet',
          'icon': 'shield',
          'title': '3. User Roles, Permissions & HRM Staff',
          'summary': 'Review Owner, Manager, Cashier, Field Agent & Driver roles and onboard staff.',
          'checklist': [
            {
              'title': 'Role-Based Access',
              'detail': 'Only Driver roles can be assigned to Truck/Auto dispatch.'
            },
          ],
          'pro_tip': 'Staff users linked with HRM sync seamlessly with attendance and payroll.',
          'is_completed': false,
          'manual_completed': false,
          'status_badge': 'Pending Setup',
          'mobile_action': {
            'type': 'sheet',
            'target': 'fleet_dispatch',
            'tab': 1,
            'label': 'Configure Staff & Drivers',
            'secondary_route': '/profile',
            'secondary_label': 'Profile & Org',
          },
        },
        {
          'step': 4,
          'key': 'vehicles',
          'short_label': 'Vehicles',
          'pill': 'Fleet Configuration',
          'theme': 'cyan',
          'icon': 'truck',
          'title': '4. Vehicle Fleet Setup (Truck, Auto, Tanker)',
          'summary': 'Register your Trucks, Autos, Tankers, and Can Vehicles before dispatching orders.',
          'checklist': [
            {
              'title': 'Registration & Type',
              'detail': 'Add vehicle number, vehicle type, capacity (KL/cans), and fuel type.'
            },
          ],
          'pro_tip': 'Vehicles must be registered first to execute Step 1 of Order Dispatch.',
          'is_completed': false,
          'manual_completed': false,
          'status_badge': 'Pending Setup',
          'mobile_action': {
            'type': 'sheet',
            'target': 'fleet_dispatch',
            'tab': 0,
            'label': 'Add / Configure Vehicles',
          },
        },
        {
          'step': 5,
          'key': 'drivers',
          'short_label': 'Drivers',
          'pill': 'HRM Driver Setup',
          'theme': 'teal',
          'icon': 'driver',
          'title': '5. Driver Setup in Staff / HRM (Role Enforced)',
          'summary': 'Add drivers with Driver role, Driving License number, salary, and per-trip allowance.',
          'checklist': [
            {
              'title': 'Mandatory Driver Role',
              'detail': 'ERP rejects non-driver employees on Truck/Auto dispatch assignments.'
            },
          ],
          'pro_tip': 'Per-trip allowances are added dynamically during monthly payroll generation.',
          'is_completed': false,
          'manual_completed': false,
          'status_badge': 'Pending Setup',
          'mobile_action': {
            'type': 'sheet',
            'target': 'fleet_dispatch',
            'tab': 1,
            'label': 'Add / Manage HRM Drivers',
          },
        },
        {
          'step': 6,
          'key': 'products',
          'short_label': 'Products',
          'pill': 'Catalog & GST',
          'theme': 'emerald',
          'icon': 'box',
          'title': '6. Product Creation, Categories & GST Tax Slabs',
          'summary': 'Add 20L water cans, bottled water, bulk tanker SKUs, HSN codes, and GST rates.',
          'checklist': [
            {
              'title': 'SKU Pricing & Tax',
              'detail': 'Enter cost price, sale rate, tax slab, and stock alert thresholds.'
            },
          ],
          'pro_tip': 'GST rates auto-split CGST/SGST and IGST on customer invoices.',
          'is_completed': false,
          'manual_completed': false,
          'status_badge': 'Pending Setup',
          'mobile_action': {
            'type': 'route',
            'target': '/products/new',
            'label': 'Create First Product',
            'secondary_route': '/products',
            'secondary_label': 'Product Catalog',
          },
        },
        {
          'step': 7,
          'key': 'parties',
          'short_label': 'Parties',
          'pill': 'Customers & Vendors',
          'theme': 'indigo',
          'icon': 'users',
          'title': '7. Customers, Groups & Suppliers Master',
          'summary': 'Add customers with GPS pins, GSTIN, credit limits, and jar deposits.',
          'checklist': [
            {
              'title': 'Customers & Vendors',
              'detail': 'Register regular delivery buyers and raw-material / diesel suppliers.'
            },
          ],
          'pro_tip': 'Pinning customer GPS enables live driver navigation and geofenced verification.',
          'is_completed': false,
          'manual_completed': false,
          'status_badge': 'Pending Setup',
          'mobile_action': {
            'type': 'route',
            'target': '/customers/new',
            'label': 'Add Customer',
            'secondary_route': '/customers',
            'secondary_label': 'Customer List',
          },
        },
        {
          'step': 8,
          'key': 'billing_dispatch',
          'short_label': 'Dispatch',
          'pill': 'Orders & Billing',
          'theme': 'amber',
          'icon': 'dispatch',
          'title': '8. Orders, 2-Step Fleet Dispatch & Sales Bills',
          'summary': 'Assign vehicle first, then assign an available HRM driver, and generate GST bills.',
          'checklist': [
            {
              'title': 'Vehicle-First Sequence',
              'detail': 'Step 1: Assign Vehicle -> Step 2: Assign Available Driver -> Challan/Invoice.'
            },
          ],
          'pro_tip': 'Vehicle & driver details copy onto Delivery Challans and Sales Invoices automatically.',
          'is_completed': false,
          'manual_completed': false,
          'status_badge': 'Pending Setup',
          'mobile_action': {
            'type': 'sheet',
            'target': 'fleet_dispatch',
            'tab': 2,
            'label': 'Open 2-Step Dispatch',
            'secondary_route': '/sales/new',
            'secondary_label': 'New Sales Bill',
          },
        },
        {
          'step': 9,
          'key': 'expenses_bills',
          'short_label': 'Expenses',
          'pill': 'Bills & Expenses',
          'theme': 'orange',
          'icon': 'receipt',
          'title': '9. Purchase Bills, Expenses & Driver Cash Surrender',
          'summary': 'Record diesel/maintenance expenses, supplier purchase bills, and cash surrenders.',
          'checklist': [
            {
              'title': 'Expenses & Bills',
              'detail': 'Track fuel slips, vehicle repairs, electricity, and vendor purchase bills.'
            },
          ],
          'pro_tip': 'Every expense and purchase bill updates double-entry accounting automatically.',
          'is_completed': false,
          'manual_completed': false,
          'status_badge': 'Pending Setup',
          'mobile_action': {
            'type': 'route',
            'target': '/expenses/new',
            'label': 'Add Expense',
            'secondary_route': '/purchases',
            'secondary_label': 'Purchase Bills',
          },
        },
        {
          'step': 10,
          'key': 'hrm_accounting_gst',
          'short_label': 'Payroll',
          'pill': 'HRM, Accounts & GST',
          'theme': 'rose',
          'icon': 'chart',
          'title': '10. Attendance, Payroll & Accounting / GST Reports',
          'summary': 'Track daily attendance, run attendance-driven payroll, and inspect P&L & GST reports.',
          'checklist': [
            {
              'title': 'Payroll & Ledger Posting',
              'detail': 'Compute Present Days + Trips - Advances and post directly to General Ledger.'
            },
          ],
          'pro_tip': 'Review Profit & Loss, Trial Balance, and Balance Sheet anytime under Reports.',
          'is_completed': false,
          'manual_completed': false,
          'status_badge': 'Pending Setup',
          'mobile_action': {
            'type': 'sheet',
            'target': 'fleet_dispatch',
            'tab': 3,
            'label': 'Attendance Payroll',
            'secondary_route': '/reports',
            'secondary_label': 'Financial Reports',
          },
        },
      ],
    };
  }
}
