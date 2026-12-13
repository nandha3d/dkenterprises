import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/ui/amount_text.dart';
import '../../../core/ui/company_switcher_sheet.dart';
import '../../../core/ui/group_insights_charts.dart';
import '../../../core/ui/guided_tour_sheet.dart';
import '../../../core/ui/sparkline_chart.dart';
import '../../../core/ui/vertical_vector_art.dart';
import '../../auth/domain/auth_models.dart';

class WorkspaceScreen extends ConsumerStatefulWidget {
  const WorkspaceScreen({super.key});

  @override
  ConsumerState<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends ConsumerState<WorkspaceScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  Map<String, dynamic>? _workspaceData;
  late PageController _pageController;
  int _currentPage = 0;
  int _selectedChartDays = 14;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(viewportFraction: 0.90);
    _loadWorkspaceData();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  List<CompanyInfo> _parseWorkspaceCompanies(dynamic rawCompanies) {
    if (rawCompanies is! List) return const [];
    return rawCompanies
        .whereType<Map>()
        .map((c) => CompanyInfo.fromJson(Map<String, dynamic>.from(c)))
        .toList();
  }

  List<CompanyInfo> _resolveEffectiveCompanies(AuthState authState) {
    final wsCompanies = _parseWorkspaceCompanies(_workspaceData?['companies']);
    if (wsCompanies.isEmpty) return authState.companies;
    final byId = <int, CompanyInfo>{};
    for (final c in authState.companies) {
      byId[c.id] = c;
    }
    for (final wc in wsCompanies) {
      final existing = byId[wc.id];
      if (existing == null) {
        byId[wc.id] = wc;
      } else {
        byId[wc.id] = CompanyInfo(
          id: existing.id,
          name: (existing.name.trim().isNotEmpty && existing.name != 'DK Enterprises')
              ? existing.name
              : wc.name,
          code: (existing.code ?? '').trim().isNotEmpty ? existing.code : wc.code,
          industry: (existing.industry != null &&
                  existing.industry!.isNotEmpty &&
                  existing.industry != 'general')
              ? existing.industry
              : wc.industry,
          gstin: (existing.gstin ?? '').trim().isNotEmpty ? existing.gstin : wc.gstin,
          upiVpa: (existing.upiVpa ?? '').trim().isNotEmpty ? existing.upiVpa : wc.upiVpa,
          branches: existing.branches.isNotEmpty ? existing.branches : wc.branches,
          financialYears:
              existing.financialYears.isNotEmpty ? existing.financialYears : wc.financialYears,
        );
      }
    }
    return byId.values.toList();
  }

  Future<void> _syncAuthCompanies(Map<String, dynamic> data) async {
    final wsCompanies = _parseWorkspaceCompanies(data['companies']);
    if (wsCompanies.isEmpty) return;
    try {
      await ref
          .read(authNotifierProvider.notifier)
          .syncCompaniesFromWorkspace(wsCompanies);
    } catch (_) {}
  }

  Future<void> _loadWorkspaceData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final apiClient = ref.read(apiClientProvider);
    final db = ref.read(localDatabaseProvider);
    final authState = ref.read(authNotifierProvider);
    final branchId = authState.activeBranch?.id ?? 0;
    final fyId = authState.activeFinancialYear?.id ?? 0;
    final cacheKey = 'group_workspace_insights_b${branchId}_fy${fyId}_d$_selectedChartDays';

    // 1. Check local cache first
    try {
      final cached = await db.getCache(cacheKey).timeout(const Duration(milliseconds: 500));
      if (cached != null && cached is Map<String, dynamic> && mounted) {
        setState(() {
          _workspaceData = cached;
          _isLoading = false;
        });
        await _syncAuthCompanies(cached);
      }
    } catch (_) {}

    // 2. Fetch live multi-company insights
    try {
      final result = await apiClient.get(
        '${ApiEndpoints.workspace}?days=$_selectedChartDays',
        fromJson: (data) => data as Map<String, dynamic>,
      ).timeout(const Duration(seconds: 15));

      if (!mounted) return;

      if (result.isSuccess) {
        final rawData = result.dataOrNull ?? <String, dynamic>{};
        final liveData = rawData['data'] is Map<String, dynamic>
            ? rawData['data'] as Map<String, dynamic>
            : (rawData['data'] is Map ? Map<String, dynamic>.from(rawData['data'] as Map) : rawData);
        await db.saveCache(cacheKey, liveData);
        await _syncAuthCompanies(liveData);
        if (mounted) {
          setState(() {
            _workspaceData = liveData;
            _errorMessage = null;
          });
        }
      } else {
        if (_workspaceData == null && mounted) {
          setState(() {
            _errorMessage = result.failureOrNull?.message ?? 'Failed to load group insights';
          });
        }
      }
    } catch (e) {
      if (_workspaceData == null && mounted) {
        setState(() {
          _errorMessage = 'Network timeout. Pull down to refresh.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _selectCompany(BuildContext context, CompanyInfo company) async {
    await ref.read(authNotifierProvider.notifier).switchCompany(company);
    if (context.mounted) {
      context.go('/home');
    }
  }

  Future<void> _selectCompanyAndOpen(BuildContext context, CompanyInfo company, String targetRoute) async {
    await ref.read(authNotifierProvider.notifier).switchCompany(company);
    if (context.mounted) {
      context.go('/home');
      context.push(targetRoute);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authNotifierProvider, (previous, next) {
      if (previous?.activeCompany?.id != next.activeCompany?.id ||
          previous?.activeBranch?.id != next.activeBranch?.id ||
          previous?.activeFinancialYear?.id != next.activeFinancialYear?.id) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _loadWorkspaceData();
        });
      }
    });
    final authState = ref.watch(authNotifierProvider);
    final themeNotifier = ref.read(themeModeProvider.notifier);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? AppColors.darkCard : AppColors.lightCard;
    final borderCol = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final textCol = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final mutedCol = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    final summary = _workspaceData?['summary'] as Map<String, dynamic>?;
    final charts = _workspaceData?['charts'] is Map
        ? Map<String, dynamic>.from(_workspaceData!['charts'] as Map)
        : const <String, dynamic>{};
    final dailySeries = (charts['daily_series'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final monthlyTrend = (charts['monthly_trend'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final revenueDistribution = (charts['revenue_distribution'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    final groupTurnover = summary?['total_turnover'] as num? ?? 0;
    final groupCashBank = summary?['total_cash_and_bank'] as num? ?? 0;
    final groupReceivables = summary?['total_receivables'] as num? ?? 0;
    final groupExpenses = summary?['total_expenses'] as num? ?? 0;
    final groupNetProfit = summary?['net_profit'] as num? ?? 0;
    final groupMarginPct = summary?['margin_percent'] as num? ?? 0;
    final groupCollectionPct = summary?['collection_rate_pct'] as num? ?? 0;

    final companies = _resolveEffectiveCompanies(authState);
    final selectedCompany = authState.activeCompany != null &&
            companies.any((c) => c.id == authState.activeCompany!.id)
        ? companies.firstWhere((c) => c.id == authState.activeCompany!.id)
        : (companies.isNotEmpty ? companies.first : null);
    final activeBranches = selectedCompany?.branches ?? const <BranchInfo>[];
    final selectedBranchId = authState.activeBranch != null &&
            activeBranches.any((b) => b.id == authState.activeBranch!.id)
        ? authState.activeBranch!.id
        : (activeBranches.isNotEmpty ? activeBranches.first.id : null);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(9),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.08),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(7),
                child: Image.asset('assets/images/dk_logo.png', fit: BoxFit.contain),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'DK Enterprises Group',
                    style: GoogleFonts.inter(fontSize: 15.5, fontWeight: FontWeight.bold),
                  ),
                  Text(
                    '${companies.length} Operating Entities • Multi-Tenant Workspace',
                    style: GoogleFonts.inter(fontSize: 11, color: mutedCol, fontWeight: FontWeight.normal),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          // Beginner Setup Guided Tour
          IconButton(
            icon: const Icon(Icons.auto_stories_rounded, size: 20),
            tooltip: 'Beginner Setup Guided Tour',
            onPressed: () => GuidedSetupTourSheet.show(context),
          ),
          // Theme Switcher Toggle (Light / Dark)
          IconButton(
            icon: Icon(isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded, size: 20),
            tooltip: isDark ? 'Switch to Light Theme' : 'Switch to Dark Theme',
            onPressed: () => themeNotifier.toggleTheme(),
          ),
          // Logout Button
          IconButton(
            icon: const Icon(Icons.logout_rounded, size: 20),
            tooltip: 'Sign Out',
            onPressed: () async {
              await ref.read(authNotifierProvider.notifier).logout();
              if (context.mounted) context.go('/login');
            },
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: RefreshIndicator(
            onRefresh: _loadWorkspaceData,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              children: [
                if (_isLoading)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: LinearProgressIndicator(minHeight: 2),
                  ),

                if (_errorMessage != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    margin: const EdgeInsets.only(bottom: 12),
                    decoration: BoxDecoration(
                      color: AppColors.danger.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.danger.withOpacity(0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.danger),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _errorMessage ?? 'An error occurred',
                            style: const TextStyle(fontSize: 12, color: AppColors.danger),
                          ),
                        ),
                        TextButton(
                          onPressed: _loadWorkspaceData,
                          child: const Text('Retry', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  ),

                // Main Company & Branch Command Deck (Editorial Hero + Inline Branch Editing)
                if (selectedCompany != null)
                  Container(
                    padding: const EdgeInsets.all(14),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: borderCol, width: 1.2),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.04),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppColors.dkBrandGreen.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.account_tree_rounded,
                                size: 17,
                                color: AppColors.dkBrandGreen,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Active Company & Main Branch Context',
                                    style: AppTypography.label.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: textCol,
                                    ),
                                  ),
                                  Text(
                                    'Switch entity or customize operating branch code & details inline',
                                    style: AppTypography.caption.copyWith(
                                      fontSize: 11,
                                      color: mutedCol,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            if (MediaQuery.sizeOf(context).width >= 760) ...[
                              const SizedBox(width: 12),
                              Container(
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF0F172A)
                                      : const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: borderCol),
                                ),
                                child: WorkspaceHeroVectorArt(
                                  isDark: isDark,
                                  width: 150,
                                  height: 54,
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          alignment: WrapAlignment.end,
                          children: [
                            if (activeBranches.isNotEmpty)
                              OutlinedButton.icon(
                                key: const Key('workspace_edit_branch_btn'),
                                onPressed: () async {
                                  final activeBr = activeBranches
                                          .where((b) => b.id == selectedBranchId)
                                          .firstOrNull ??
                                      activeBranches.first;
                                  final updated = await CompanySwitcherSheet.showEditBranchModal(
                                    context,
                                    ref,
                                    company: selectedCompany,
                                    branch: activeBr,
                                  );
                                  if (updated != null && mounted) {
                                    await _loadWorkspaceData();
                                  }
                                },
                                icon: const Icon(Icons.edit_location_alt_outlined, size: 15),
                                label: const Text(
                                  'Edit Branch',
                                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                                ),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  minimumSize: Size.zero,
                                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                                ),
                              ),
                            TextButton.icon(
                              onPressed: () {
                                CompanySwitcherSheet.showCreateBranchModal(
                                  context,
                                  ref,
                                  company: selectedCompany,
                                );
                              },
                              icon: const Icon(Icons.add_business_rounded, size: 15),
                              label: const Text('New Branch', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              flex: 5,
                              child: DropdownButtonFormField<int>(
                                value: companies.any((c) => c.id == selectedCompany.id) ? selectedCompany.id : null,
                                isExpanded: true,
                                decoration: InputDecoration(
                                  labelText: 'Company',
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                items: companies
                                    .map(
                                      (c) => DropdownMenuItem<int>(
                                        value: c.id,
                                        child: Text(
                                          c.name,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w600),
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (compId) async {
                                  if (compId == null || compId == selectedCompany.id) return;
                                  final picked = companies.where((c) => c.id == compId).firstOrNull;
                                  if (picked != null) {
                                    await ref.read(authNotifierProvider.notifier).switchCompany(picked);
                                    if (mounted) await _loadWorkspaceData();
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 6,
                              child: DropdownButtonFormField<int>(
                                value: selectedBranchId != null && activeBranches.any((b) => b.id == selectedBranchId)
                                    ? selectedBranchId
                                    : null,
                                isExpanded: true,
                                decoration: InputDecoration(
                                  labelText: 'Main Branch',
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                items: [
                                  ...activeBranches.asMap().entries.map((entry) {
                                    final idx = entry.key;
                                    final br = entry.value;
                                    final brCode = br.code ?? '';
                                    final isMain = br.isMain || br.branchType == 'main' || idx == 0;
                                    return DropdownMenuItem<int>(
                                      value: br.id,
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              brCode.isNotEmpty ? '${br.name} ($brCode)' : br.name,
                                              overflow: TextOverflow.ellipsis,
                                              style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w600),
                                            ),
                                          ),
                                          if (isMain) ...[
                                            const SizedBox(width: 4),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                              decoration: BoxDecoration(
                                                color: AppColors.primary.withOpacity(0.14),
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                              child: const Text(
                                                'MAIN',
                                                style: TextStyle(
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w800,
                                                  color: AppColors.primary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    );
                                  }),
                                  const DropdownMenuItem<int>(
                                    value: -1,
                                    child: Row(
                                      children: [
                                        Icon(Icons.add_circle_outline_rounded, size: 15, color: AppColors.primary),
                                        SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            '+ Create New Company Branch...',
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.primary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                                onChanged: (val) async {
                                  if (val == null) return;
                                  if (val == -1) {
                                    CompanySwitcherSheet.showCreateBranchModal(
                                      context,
                                      ref,
                                      company: selectedCompany,
                                    );
                                    return;
                                  }
                                  final pickedBranch = activeBranches.where((b) => b.id == val).firstOrNull;
                                  if (pickedBranch != null) {
                                    await ref
                                        .read(authNotifierProvider.notifier)
                                        .switchCompany(selectedCompany, branch: pickedBranch);
                                    if (mounted) await _loadWorkspaceData();
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                // 1. Company Workspaces at Top (Immediate click-through into each operating entity)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: AppColors.primary.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(Icons.dashboard_customize_rounded, size: 16, color: AppColors.primary),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'Company Workspaces',
                              style: GoogleFonts.inter(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: textCol,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      onPressed: () => CompanySwitcherSheet.showCreateBranchModal(
                        context,
                        ref,
                        company: authState.activeCompany ?? (companies.isNotEmpty ? companies.first : null),
                      ),
                      icon: const Icon(Icons.account_tree_rounded, size: 15),
                      label: const Text('+ Branch', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    const SizedBox(width: 4),
                    FilledButton.tonalIcon(
                      onPressed: () => CompanySwitcherSheet.showCreateCompanyModal(context, ref),
                      icon: const Icon(Icons.add_business_rounded, size: 15),
                      label: const Text('+ Company', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Responsive Layout: Zero-Company Onboarding Hero, Mobile Carousel, or Tablet Grid
                if (companies.isEmpty)
                  _buildFreshOnboardingHero(
                    context: context,
                    isDark: isDark,
                    cardBg: cardBg,
                    borderCol: borderCol,
                    textCol: textCol,
                    mutedCol: mutedCol,
                  )
                else
                  Builder(
                    builder: (context) {
                      final availableWidth = MediaQuery.sizeOf(context).width;
                      final isTabletOrDesktop = availableWidth >= 680;

                      if (isTabletOrDesktop) {
                        // Tablet/Desktop: 2 or 3-column architectural vector cards grid with fixed safe extent
                        final crossAxisCount = availableWidth >= 980 ? 3 : 2;
                        return GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: crossAxisCount,
                            crossAxisSpacing: 16,
                            mainAxisSpacing: 16,
                            mainAxisExtent: 454,
                          ),
                          itemCount: companies.length,
                          itemBuilder: (context, index) {
                            return _buildSquareCompanyCard(
                              context: context,
                              company: companies[index],
                              isDark: isDark,
                              textCol: textCol,
                              mutedCol: mutedCol,
                            );
                          },
                        );
                      } else {
                        // Mobile: Modern Swipeable PageView Carousel with Indicator Dots & Arrows
                        return Column(
                          children: [
                            SizedBox(
                              height: 454,
                              child: PageView.builder(
                                controller: _pageController,
                                itemCount: companies.length,
                                onPageChanged: (index) {
                                  setState(() => _currentPage = index);
                                },
                                itemBuilder: (context, index) {
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                    child: _buildSquareCompanyCard(
                                      context: context,
                                      company: companies[index],
                                      isDark: isDark,
                                      textCol: textCol,
                                      mutedCol: mutedCol,
                                    ),
                                  );
                                },
                              ),
                            ),
                            const SizedBox(height: 12),
                            // Modern Navigation Bar with Dot Indicators & Swipe Arrows
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 14),
                                  onPressed: _currentPage > 0
                                      ? () {
                                          _pageController.previousPage(
                                            duration: const Duration(milliseconds: 300),
                                            curve: Curves.easeInOut,
                                          );
                                        }
                                      : null,
                                  color: textCol,
                                  tooltip: 'Previous Company',
                                ),
                                const SizedBox(width: 8),
                                ...List.generate(companies.length, (index) {
                                  final isActive = index == _currentPage;
                                  return AnimatedContainer(
                                    duration: const Duration(milliseconds: 250),
                                    margin: const EdgeInsets.symmetric(horizontal: 4),
                                    height: 8,
                                    width: isActive ? 24 : 8,
                                    decoration: BoxDecoration(
                                      color: isActive
                                          ? AppColors.primary
                                          : (isDark ? Colors.white24 : Colors.black12),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  );
                                }),
                                const SizedBox(width: 8),
                                IconButton(
                                  icon: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                                  onPressed: _currentPage < companies.length - 1
                                      ? () {
                                          _pageController.nextPage(
                                            duration: const Duration(milliseconds: 300),
                                            curve: Curves.easeInOut,
                                          );
                                        }
                                      : null,
                                  color: textCol,
                                  tooltip: 'Next Company',
                                ),
                              ],
                            ),
                            Text(
                              'Tap any company card to switch & open workspace (${_currentPage + 1} of ${companies.length})',
                              style: GoogleFonts.inter(fontSize: 11, color: mutedCol, fontWeight: FontWeight.w500),
                            ),
                          ],
                        );
                      }
                    },
                  ),

                if (companies.isNotEmpty) ...[
                const SizedBox(height: 24),

                // 2. Whole Company Insights & Analytics (Shown after company cards)
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.insights_rounded, size: 16, color: AppColors.primary),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'WHOLE COMPANY INSIGHTS & ANALYTICS',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.6,
                              color: textCol,
                            ),
                          ),
                          Text(
                            'Consolidated performance, daily trends, 6-month P&L and financial breakdown',
                            style: GoogleFonts.inter(fontSize: 10.5, color: mutedCol),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // 3. Editorial Group Executive Card (Obsidian/Emerald Dark or Crisp Architectural Light — No AI Purple)
                Container(
                  decoration: BoxDecoration(
                    color: isDark ? null : cardBg,
                    gradient: isDark
                        ? const LinearGradient(
                            colors: [
                              Color(0xFF121820),
                              Color(0xFF18222E),
                              Color(0xFF0F1720),
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          )
                        : LinearGradient(
                            colors: [
                              cardBg,
                              const Color(0xFFF6F8F6),
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: isDark
                          ? AppColors.dkBrandGreen.withValues(alpha: 0.35)
                          : borderCol,
                      width: 1.3,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.05),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Top Badge Row
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? AppColors.dkBrandGreen.withValues(alpha: 0.16)
                                          : const Color(0xFFF2F9EC),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: AppColors.dkBrandGreen.withValues(alpha: 0.3),
                                      ),
                                    ),
                                    child: Icon(
                                      Icons.corporate_fare_rounded,
                                      size: 18,
                                      color: isDark ? AppColors.dkBrandGreen : const Color(0xFF36631A),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'DK Enterprises Group',
                                          style: GoogleFonts.inter(
                                            fontSize: 14.5,
                                            fontWeight: FontWeight.w900,
                                            color: isDark ? Colors.white : textCol,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        Text(
                                          'Consolidated Multi-Tenant Treasury',
                                          style: GoogleFonts.inter(
                                            fontSize: 10.5,
                                            color: isDark ? Colors.white.withOpacity(0.7) : mutedCol,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? AppColors.brandEmerald.withOpacity(0.2)
                                    : const Color(0xFFECFDF5),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isDark
                                      ? AppColors.brandEmerald.withOpacity(0.5)
                                      : const Color(0xFFA7F3D0),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.circle,
                                    size: 6,
                                    color: isDark ? AppColors.brandEmerald : const Color(0xFF059669),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    'ACTIVE ROLLUP',
                                    style: GoogleFonts.inter(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w900,
                                      color: isDark ? AppColors.brandEmerald : const Color(0xFF059669),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        // 3 KPIs in theme-adaptive surface
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: isDark
                                ? Colors.black.withOpacity(0.25)
                                : const Color(0xFFF1F5F9).withOpacity(0.8),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isDark ? Colors.white.withOpacity(0.10) : borderCol,
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.trending_up_rounded,
                                          size: 13,
                                          color: isDark ? Colors.white.withOpacity(0.7) : mutedCol,
                                        ),
                                        const SizedBox(width: 4),
                                        Expanded(
                                          child: Text(
                                            'Group Turnover',
                                            style: GoogleFonts.inter(
                                              fontSize: 10.5,
                                              color: isDark ? Colors.white.withOpacity(0.7) : mutedCol,
                                              fontWeight: FontWeight.w600,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    AmountText(
                                      amount: groupTurnover,
                                      color: isDark ? Colors.white : textCol,
                                      style: GoogleFonts.inter(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w900,
                                        color: isDark ? Colors.white : textCol,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                width: 1,
                                height: 32,
                                color: isDark ? Colors.white24 : borderCol,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.account_balance_rounded,
                                          size: 13,
                                          color: isDark
                                              ? AppColors.brandEmerald.withOpacity(0.9)
                                              : const Color(0xFF059669),
                                        ),
                                        const SizedBox(width: 4),
                                        Expanded(
                                          child: Text(
                                            'Cash & Bank',
                                            style: GoogleFonts.inter(
                                              fontSize: 10.5,
                                              color: isDark ? Colors.white.withOpacity(0.7) : mutedCol,
                                              fontWeight: FontWeight.w600,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    AmountText(
                                      amount: groupCashBank,
                                      color: isDark ? const Color(0xFF34D399) : const Color(0xFF059669),
                                      style: GoogleFonts.inter(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w900,
                                        color: isDark ? const Color(0xFF34D399) : const Color(0xFF059669),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                width: 1,
                                height: 32,
                                color: isDark ? Colors.white24 : borderCol,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.call_received_rounded,
                                          size: 13,
                                          color: isDark
                                              ? const Color(0xFFFBBF24).withOpacity(0.9)
                                              : const Color(0xFFD97706),
                                        ),
                                        const SizedBox(width: 4),
                                        Expanded(
                                          child: Text(
                                            'Receivables',
                                            style: GoogleFonts.inter(
                                              fontSize: 10.5,
                                              color: isDark ? Colors.white.withOpacity(0.7) : mutedCol,
                                              fontWeight: FontWeight.w600,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    AmountText(
                                      amount: groupReceivables,
                                      color: isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
                                      style: GoogleFonts.inter(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w900,
                                        color: isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        // Executive KPI Chips (Net Profit, Margin %, Collection Rate, Expenses, Payables)
                        Builder(
                          builder: (context) {
                            final groupPayables = summary?['total_payables'] as num? ?? 0;
                            final chipBg = isDark
                                ? Colors.white.withOpacity(0.08)
                                : const Color(0xFFF1F5F9);
                            final chipBorder = isDark
                                ? Colors.white.withOpacity(0.14)
                                : const Color(0xFFCBD5E1);
                            Widget buildKpiPill({
                              required String label,
                              required Widget valueWidget,
                              required IconData icon,
                              required Color accent,
                            }) {
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                decoration: BoxDecoration(
                                  color: chipBg,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: chipBorder),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(icon, size: 13, color: accent),
                                    const SizedBox(width: 5),
                                    Text(
                                      '$label: ',
                                      style: GoogleFonts.inter(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: isDark ? Colors.white70 : mutedCol,
                                      ),
                                    ),
                                    valueWidget,
                                  ],
                                ),
                              );
                            }

                            final netPositive = groupNetProfit >= 0;
                            return Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                buildKpiPill(
                                  label: 'Net Profit',
                                  icon: netPositive ? Icons.trending_up_rounded : Icons.trending_down_rounded,
                                  accent: netPositive ? AppColors.success : AppColors.danger,
                                  valueWidget: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      AmountText(
                                        amount: groupNetProfit,
                                        color: netPositive
                                            ? (isDark ? const Color(0xFF34D399) : const Color(0xFF059669))
                                            : AppColors.danger,
                                        style: GoogleFonts.inter(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: netPositive
                                              ? (isDark ? const Color(0xFF34D399) : const Color(0xFF059669))
                                              : AppColors.danger,
                                        ),
                                      ),
                                      Text(
                                        ' (${groupMarginPct.toStringAsFixed(1)}%)',
                                        style: GoogleFonts.inter(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: isDark ? Colors.white70 : mutedCol,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                buildKpiPill(
                                  label: 'Collection',
                                  icon: Icons.check_circle_outline_rounded,
                                  accent: AppColors.primary,
                                  valueWidget: Text(
                                    '${groupCollectionPct.toStringAsFixed(1)}%',
                                    style: GoogleFonts.inter(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: isDark ? Colors.white : textCol,
                                    ),
                                  ),
                                ),
                                buildKpiPill(
                                  label: 'Expenses',
                                  icon: Icons.receipt_long_rounded,
                                  accent: AppColors.warning,
                                  valueWidget: AmountText(
                                    amount: groupExpenses,
                                    color: isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309),
                                    style: GoogleFonts.inter(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309),
                                    ),
                                  ),
                                ),
                                buildKpiPill(
                                  label: 'Payables',
                                  icon: Icons.outbound_rounded,
                                  accent: AppColors.danger,
                                  valueWidget: AmountText(
                                    amount: groupPayables,
                                    color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFFDC2626),
                                    style: GoogleFonts.inter(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFFDC2626),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 12),
                        // Mini Sparkline preview for Group Turnover
                        SizedBox(
                          height: 24,
                          child: SparklineChart(
                            data: (summary?['turnover_trend'] is List &&
                                    (summary!['turnover_trend'] as List).whereType<num>().isNotEmpty)
                                ? (summary['turnover_trend'] as List).whereType<num>().toList()
                                : (groupTurnover > 0 ? <num>[0, groupTurnover] : const <num>[]),
                            lineColor: isDark ? const Color(0xFF818CF8) : const Color(0xFF4F46E5),
                            showEndDot: true,
                            fillGradient: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),

                // Whole Company Insights Charts & Analytics Suite
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.insights_rounded, size: 16, color: AppColors.primary),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'WHOLE COMPANY INSIGHTS & GRAPHS',
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                              color: textCol,
                            ),
                          ),
                          Text(
                            'Consolidated revenue, collections, 6-month P&L & entity comparison',
                            style: GoogleFonts.inter(fontSize: 10.5, color: mutedCol),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (ctx, constraints) {
                    final dailyCard = GroupDailyTrendChartCard(
                      series: dailySeries,
                      selectedDays: _selectedChartDays,
                      onDaysChanged: (days) {
                        setState(() => _selectedChartDays = days);
                        _loadWorkspaceData();
                      },
                      isDark: isDark,
                      cardBg: cardBg,
                      borderCol: borderCol,
                      textCol: textCol,
                      mutedCol: mutedCol,
                    );
                    final donutCard = GroupRevenueDonutChartCard(
                      distribution: revenueDistribution,
                      totalTurnover: groupTurnover.toDouble(),
                      isDark: isDark,
                      cardBg: cardBg,
                      borderCol: borderCol,
                      textCol: textCol,
                      mutedCol: mutedCol,
                    );
                    final monthlyCard = GroupMonthlyPerformanceChartCard(
                      monthlyTrend: monthlyTrend,
                      isDark: isDark,
                      cardBg: cardBg,
                      borderCol: borderCol,
                      textCol: textCol,
                      mutedCol: mutedCol,
                    );
                    final compareCard = GroupEntityComparisonChartCard(
                      distribution: revenueDistribution,
                      isDark: isDark,
                      cardBg: cardBg,
                      borderCol: borderCol,
                      textCol: textCol,
                      mutedCol: mutedCol,
                    );

                    if (constraints.maxWidth >= 820) {
                      return Column(
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: dailyCard),
                              const SizedBox(width: 14),
                              Expanded(child: donutCard),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: monthlyCard),
                              const SizedBox(width: 14),
                              Expanded(child: compareCard),
                            ],
                          ),
                        ],
                      );
                    }

                    return Column(
                      children: [
                        dailyCard,
                        const SizedBox(height: 12),
                        donutCard,
                        const SizedBox(height: 12),
                        monthlyCard,
                        const SizedBox(height: 12),
                        compareCard,
                      ],
                    );
                  },
                ),
                const SizedBox(height: 20),

                // 4. Group Revenue Share & Multi-Vertical Insights Chart Card
                _buildGroupRevenueShareGraphCard(
                  context: context,
                  isDark: isDark,
                  textCol: textCol,
                  mutedCol: mutedCol,
                  cardBg: cardBg,
                  borderCol: borderCol,
                  groupTurnover: groupTurnover,
                  companies: companies,
                ),

                const SizedBox(height: 20),

                // 5. Operations & Live Service Carts Section
                _buildOperationalCartsSection(
                  context: context,
                  isDark: isDark,
                  textCol: textCol,
                  mutedCol: mutedCol,
                  cardBg: cardBg,
                  borderCol: borderCol,
                  companies: companies,
                ),

                const SizedBox(height: 20),

                // 6. Group Treasury & Capital Liquidity Card
                _buildLiquidityTreasuryCard(
                  context: context,
                  isDark: isDark,
                  textCol: textCol,
                  mutedCol: mutedCol,
                  cardBg: cardBg,
                  borderCol: borderCol,
                  groupCashBank: groupCashBank,
                  groupReceivables: groupReceivables,
                ),
                ], // end if (companies.isNotEmpty)

                const SizedBox(height: 30),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFreshOnboardingHero({
    required BuildContext context,
    required bool isDark,
    required Color cardBg,
    required Color borderCol,
    required Color textCol,
    required Color mutedCol,
  }) {
    final starters = [
      (
        title: 'Bulk Water Tankers',
        subtitle: 'KL trips, compartments & pickup points',
        industry: 'bulk_water',
        icon: Icons.local_shipping_rounded,
        color: const Color(0xFF0284C7),
      ),
      (
        title: '20L Packaged Water',
        subtitle: 'Jar beat routes, deposits & empties',
        industry: 'packaged_water',
        icon: Icons.water_drop_rounded,
        color: const Color(0xFF2563EB),
      ),
      (
        title: 'Cafe & Bakery POS',
        subtitle: 'Touch POS, KOT kitchen & drawer',
        industry: 'cafe_bakery',
        icon: Icons.local_cafe_rounded,
        color: AppColors.chaiPrimary,
      ),
      (
        title: 'General / Retail Trade',
        subtitle: 'Invoices, stock, suppliers & GST books',
        industry: 'general',
        icon: Icons.storefront_rounded,
        color: AppColors.primary,
      ),
    ];

    return Container(
      key: const Key('fresh_workspace_onboarding_hero'),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: borderCol),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'FRESH ERP INSTANCE READY',
                        style: AppTypography.caption.copyWith(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Set Up Your First Company',
                      style: AppTypography.title.copyWith(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: textCol,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Pick your business vertical below to auto-provision branches, warehouses, GST series, and operational dashboards in one step.',
                      style: AppTypography.body.copyWith(
                        fontSize: 13,
                        height: 1.4,
                        color: mutedCol,
                      ),
                    ),
                  ],
                ),
              ),
              if (MediaQuery.sizeOf(context).width >= 600) ...[
                const SizedBox(width: 16),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: borderCol),
                  ),
                  child: WorkspaceHeroVectorArt(isDark: isDark, width: 190, height: 88),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (ctx, constraints) {
              final twoCols = constraints.maxWidth >= 560;
              final tileW = twoCols ? (constraints.maxWidth - 12) / 2 : constraints.maxWidth;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: starters.map((s) {
                  return SizedBox(
                    width: tileW,
                    child: Material(
                      color: isDark ? Colors.white.withValues(alpha: 0.04) : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        onTap: () => CompanySwitcherSheet.showCreateCompanyModal(
                          context,
                          ref,
                          initialIndustry: s.industry,
                        ),
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: borderCol),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: s.color.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(s.icon, color: s.color, size: 22),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      s.title,
                                      style: GoogleFonts.inter(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                        color: textCol,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      s.subtitle,
                                      style: GoogleFonts.inter(
                                        fontSize: 11.5,
                                        color: mutedCol,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(Icons.arrow_forward_ios_rounded, size: 14, color: mutedCol),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                onPressed: () => CompanySwitcherSheet.showCreateCompanyModal(context, ref),
                icon: const Icon(Icons.add_business_rounded, size: 18),
                label: const Text('Create First Company'),
              ),
              OutlinedButton.icon(
                onPressed: () => GuidedSetupTourSheet.show(context),
                icon: const Icon(Icons.auto_stories_rounded, size: 18),
                label: const Text('Launch 10-Step Setup Guide'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGroupRevenueShareGraphCard({
    required BuildContext context,
    required bool isDark,
    required Color textCol,
    required Color mutedCol,
    required Color cardBg,
    required Color borderCol,
    required num groupTurnover,
    required List<CompanyInfo> companies,
  }) {
    final compDataList = (_workspaceData?['companies'] as List<dynamic>?) ?? [];
    final palette = [
      const Color(0xFFD97706),
      const Color(0xFF2563EB),
      const Color(0xFF0284C7),
      const Color(0xFF059669),
    ];

    final entityRows = <({
      CompanyInfo company,
      num turnover,
      Color color,
      IconData icon,
      String subtitle,
      List<num> sparkline,
    })>[];

    for (var i = 0; i < companies.length; i++) {
      final c = companies[i];
      Map<String, dynamic> metrics = const {};
      for (final item in compDataList) {
        if (item is Map && (item['id'] == c.id || item['id']?.toString() == c.id.toString())) {
          final rawM = item['metrics'];
          if (rawM is Map) {
            metrics = Map<String, dynamic>.from(rawM);
          }
          break;
        }
      }
      final t = metrics['sales_turnover'] as num? ?? 0;
      final apiSpark = (metrics['sparkline'] is List)
          ? (metrics['sparkline'] as List).whereType<num>().toList()
          : <num>[];
      final spark = apiSpark.isNotEmpty
          ? apiSpark
          : (t > 0 ? <num>[0, t] : const <num>[]);
      final style = switch (c.industry) {
        'cafe_bakery' => (color: const Color(0xFFD97706), icon: Icons.restaurant_rounded, sub: 'Bakery Counter & Dining POS'),
        'bulk_water' => (color: const Color(0xFF2563EB), icon: Icons.fire_truck_rounded, sub: 'Heavy Bulk Tanker Freight'),
        'packaged_water' => (color: const Color(0xFF0284C7), icon: Icons.water_drop_rounded, sub: 'Packaged Water Can Beat Delivery'),
        _ => (color: palette[i % palette.length], icon: Icons.business_rounded, sub: 'Enterprise Operations'),
      };
      entityRows.add((
        company: c,
        turnover: t,
        color: style.color,
        icon: style.icon,
        subtitle: style.sub,
        sparkline: spark,
      ));
    }

    final totalTurnoverSum = entityRows.fold<num>(0, (acc, r) => acc + r.turnover);
    final denominator = totalTurnoverSum > 0 ? totalTurnoverSum : groupTurnover;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderCol, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: const Color(0xFF6366F1).withOpacity(0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.analytics_rounded, size: 18, color: Color(0xFF6366F1)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Revenue Share & Multi-Vertical Insights',
                            style: GoogleFonts.inter(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: textCol,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            'Live turnover distribution across operating entities',
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              color: mutedCol,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.brandEmerald.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.brandEmerald.withOpacity(0.4)),
                ),
                child: Text(
                  '₹${groupTurnover.toStringAsFixed(0)} TOTAL',
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    color: AppColors.brandEmerald,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Multi-Segment Horizontal Progress Chart Bar
          if (entityRows.isNotEmpty) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                height: 12,
                child: Row(
                  children: [
                    for (var i = 0; i < entityRows.length; i++) ...[
                      if (i > 0) const SizedBox(width: 2),
                      Expanded(
                        flex: (entityRows[i].turnover * 10).toInt().clamp(1, 10000),
                        child: Container(color: entityRows[i].color),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < entityRows.length; i++) ...[
              if (i > 0) const Divider(height: 16),
              _buildRevenueEntityRow(
                context: context,
                name: entityRows[i].company.name,
                subtitle: entityRows[i].subtitle,
                amount: entityRows[i].turnover,
                pct: denominator > 0
                    ? '${((entityRows[i].turnover / denominator) * 100).toStringAsFixed(1)}%'
                    : '0.0%',
                color: entityRows[i].color,
                icon: entityRows[i].icon,
                sparkline: entityRows[i].sparkline,
                textCol: textCol,
                mutedCol: mutedCol,
                isDark: isDark,
              ),
            ],
          ] else
            Text(
              'No company turnover data synced yet.',
              style: GoogleFonts.inter(fontSize: 12, color: mutedCol),
            ),
        ],
      ),
    );
  }

  Widget _buildRevenueEntityRow({
    required BuildContext context,
    required String name,
    required String subtitle,
    required num amount,
    required String pct,
    required Color color,
    required IconData icon,
    required List<num> sparkline,
    required Color textCol,
    required Color mutedCol,
    required bool isDark,
  }) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          showModalBottomSheet(
            context: context,
            backgroundColor: Colors.transparent,
            builder: (ctx) => Container(
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkCard : AppColors.lightCard,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              ),
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(icon, color: color, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(name, style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800, color: textCol)),
                      ),
                      Text(pct, style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w900, color: color)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(subtitle, style: GoogleFonts.inter(fontSize: 12, color: mutedCol)),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Turnover Share', style: GoogleFonts.inter(fontSize: 12.5, color: mutedCol)),
                      AmountText(
                        amount: amount,
                        style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w900, color: textCol),
                      ),
                    ],
                  ),
                  if (sparkline.length >= 2) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 44,
                      width: double.infinity,
                      child: SparklineChart(
                        data: sparkline,
                        lineColor: color,
                        height: 44,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Row(
      children: [
        Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: color.withOpacity(0.15),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 16, color: color),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 4,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w800, color: textCol),
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                subtitle,
                style: GoogleFonts.inter(fontSize: 10, color: mutedCol),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        SizedBox(
          width: 50,
          height: 22,
          child: SparklineChart(
            data: sparkline,
            lineColor: color,
            showEndDot: true,
            fillGradient: true,
          ),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            AmountText(
              amount: amount,
              style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w900, color: textCol),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: color.withOpacity(0.15),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                pct,
                style: GoogleFonts.inter(fontSize: 9, fontWeight: FontWeight.w800, color: color),
              ),
            ),
          ],
        ),
      ],
    ),
        ),
      ),
    );
  }

  Widget _buildOperationalCartsSection({
    required BuildContext context,
    required bool isDark,
    required Color textCol,
    required Color mutedCol,
    required Color cardBg,
    required Color borderCol,
    required List<CompanyInfo> companies,
  }) {
    final compDataList = (_workspaceData?['companies'] as List<dynamic>?) ?? [];
    final palette = [
      const Color(0xFFD97706),
      const Color(0xFF2563EB),
      const Color(0xFF0284C7),
      const Color(0xFF059669),
    ];

    final cards = <Widget>[];
    for (var i = 0; i < companies.length; i++) {
      final c = companies[i];
      Map<String, dynamic> metrics = const {};
      for (final item in compDataList) {
        if (item is Map && (item['id'] == c.id || item['id']?.toString() == c.id.toString())) {
          final rawM = item['metrics'];
          if (rawM is Map) {
            metrics = Map<String, dynamic>.from(rawM);
          }
          break;
        }
      }
      final turnover = metrics['sales_turnover'] as num? ?? 0;
      final receivables = metrics['receivables'] as num? ?? 0;
      final cashBank = metrics['cash_and_bank'] as num? ?? 0;

      final spec = switch (c.industry) {
        'cafe_bakery' => (
            title: '${c.name} POS Desk',
            badge: '${metrics['today_orders'] ?? metrics['orders_count'] ?? 0} Orders',
            m1: 'Order Volume: ₹$turnover',
            m2: 'Kitchen KOT & Counter Billing',
            status: 'POS Terminal Ready',
            color: const Color(0xFFD97706),
            icon: Icons.restaurant_menu_rounded,
          ),
        'bulk_water' => (
            title: '${c.name} Tanker Logistics',
            badge: '${metrics['kl_dispatched'] ?? 0} KL Dispatched',
            m1: 'Tanker Trips: ${metrics['trips_count'] ?? 0} · Sales: ₹$turnover',
            m2: 'Receivables: ₹$receivables',
            status: 'GPS & Odometer Audit',
            color: const Color(0xFF2563EB),
            icon: Icons.fire_truck_rounded,
          ),
        'packaged_water' => (
            title: '${c.name} Can Delivery',
            badge: '${metrics['cans_delivered'] ?? 0} Cans / ${metrics['stops_count'] ?? 0} Stops',
            m1: 'Empties Returned: ${metrics['empties_returned'] ?? 0}',
            m2: 'Turnover: ₹$turnover',
            status: '7-Layer Route Shield',
            color: const Color(0xFF0284C7),
            icon: Icons.water_drop_rounded,
          ),
        _ => (
            title: '${c.name} Operations',
            badge: '₹$turnover Sales',
            m1: 'Cash & Bank: ₹$cashBank',
            m2: 'Receivables: ₹$receivables',
            status: 'ERP Ledger Synced',
            color: palette[i % palette.length],
            icon: Icons.business_center_rounded,
          ),
      };

      cards.add(
        _buildCartInsightItem(
          context: context,
          title: spec.title,
          badge: spec.badge,
          metric1: spec.m1,
          metric2: spec.m2,
          status: spec.status,
          color: spec.color,
          icon: spec.icon,
          isDark: isDark,
          textCol: textCol,
          mutedCol: mutedCol,
          borderCol: borderCol,
          cardBg: cardBg,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Section Header
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0284C7).withOpacity(0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.shopping_cart_checkout_rounded, size: 18, color: Color(0xFF0284C7)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Operations & Service Carts',
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: textCol,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          'Live order carts, dispatch volumes & delivery beats',
                          style: GoogleFonts.inter(
                            fontSize: 10.5,
                            color: mutedCol,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFF0284C7).withOpacity(0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '${companies.length} ${companies.length == 1 ? 'VERTICAL' : 'VERTICALS'}',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  color: const Color(0xFF0284C7),
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        if (cards.isEmpty)
          Text(
            'No operational metrics synced yet.',
            style: GoogleFonts.inter(fontSize: 12, color: mutedCol),
          )
        else
          Builder(
            builder: (context) {
              final isTablet = MediaQuery.sizeOf(context).width >= 720;
              if (isTablet) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < cards.length; i++) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(child: cards[i]),
                    ],
                  ],
                );
              } else {
                return Column(
                  children: [
                    for (var i = 0; i < cards.length; i++) ...[
                      if (i > 0) const SizedBox(height: 10),
                      cards[i],
                    ],
                  ],
                );
              }
            },
          ),
      ],
    );
  }

  Widget _buildCartInsightItem({
    required BuildContext context,
    required String title,
    required String badge,
    required String metric1,
    required String metric2,
    required String status,
    required Color color,
    required IconData icon,
    required bool isDark,
    required Color textCol,
    required Color mutedCol,
    required Color borderCol,
    required Color cardBg,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderCol, width: 1.1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.03),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: color.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(icon, size: 16, color: color),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title,
                        style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w800, color: textCol),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  badge,
                  style: GoogleFonts.inter(fontSize: 9.5, fontWeight: FontWeight.w800, color: color),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(Icons.check_circle_rounded, size: 13, color: AppColors.brandEmerald),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  metric1,
                  style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600, color: textCol),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              const Icon(Icons.check_circle_rounded, size: 13, color: AppColors.brandEmerald),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  metric2,
                  style: GoogleFonts.inter(fontSize: 11, color: mutedCol),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: color.withOpacity(isDark ? 0.08 : 0.05),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: color.withOpacity(0.2)),
            ),
            child: Row(
              children: [
                Icon(Icons.bolt_rounded, size: 13, color: color),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    status,
                    style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w700, color: color),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLiquidityTreasuryCard({
    required BuildContext context,
    required bool isDark,
    required Color textCol,
    required Color mutedCol,
    required Color cardBg,
    required Color borderCol,
    required num groupCashBank,
    required num groupReceivables,
  }) {
    final totalCapital = groupCashBank + groupReceivables;
    final liquidRatio = totalCapital > 0 ? (groupCashBank / totalCapital * 100).toStringAsFixed(1) : '99.5';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderCol, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: AppColors.brandEmerald.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.account_balance_rounded, size: 18, color: AppColors.brandEmerald),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Group Treasury & Capital Liquidity',
                            style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w800, color: textCol),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            'Liquid Cash & Bank vs Outstanding Customer Dues',
                            style: GoogleFonts.inter(fontSize: 10.5, color: mutedCol),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.brandEmerald.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.brandEmerald.withOpacity(0.4)),
                ),
                child: Text(
                  '$liquidRatio% LIQUID',
                  style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w900, color: AppColors.brandEmerald),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 10,
              child: Row(
                children: [
                  Expanded(
                    flex: (groupCashBank * 10).toInt().clamp(1, 100000),
                    child: Container(color: AppColors.brandEmerald),
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    flex: (groupReceivables * 10).toInt().clamp(1, 100000),
                    child: Container(color: const Color(0xFFFBBF24)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            runSpacing: 8,
            spacing: 12,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 8, height: 8, decoration: const BoxDecoration(color: AppColors.brandEmerald, shape: BoxShape.circle)),
                  const SizedBox(width: 6),
                  Text('Cash & Bank: ', style: GoogleFonts.inter(fontSize: 11, color: mutedCol)),
                  AmountText(amount: groupCashBank, style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w800, color: textCol)),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 8, height: 8, decoration: const BoxDecoration(color: Color(0xFFFBBF24), shape: BoxShape.circle)),
                  const SizedBox(width: 6),
                  Text('Receivables: ', style: GoogleFonts.inter(fontSize: 11, color: mutedCol)),
                  AmountText(amount: groupReceivables, style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w800, color: AppColors.warning)),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSquareCompanyCard({
    required BuildContext context,
    required CompanyInfo company,
    required bool isDark,
    required Color textCol,
    required Color mutedCol,
  }) {
    final industry = company.industry ?? '';
    final nameLower = company.name.toLowerCase();
    final isDrinka = industry == 'packaged_water' ||
        nameLower.contains('drinka') ||
        nameLower.contains('mineral') ||
        nameLower.contains('20l') ||
        nameLower.contains('can');
    final isDkGroup = industry == 'bulk_water' ||
        nameLower.contains('dk') ||
        nameLower.contains('tanker') ||
        industry == 'general' ||
        industry.isEmpty;

    final vectorIndustry = switch (industry) {
      'cafe_bakery' || 'packaged_water' || 'bulk_water' => industry,
      _ => isDrinka ? 'packaged_water' : (isDkGroup && industry == 'bulk_water' ? 'bulk_water' : 'general'),
    };

    // Calibrated architectural tokens (Zero generic AI purple)
    final (
      badgeLabel,
      iconData,
      primaryColor,
      bannerBg,
      cartInsightTitle,
      cartInsightValue,
      opFeature1,
    ) = switch (industry) {
      'cafe_bakery' => (
          'Bakery & POS',
          Icons.restaurant_rounded,
          const Color(0xFFC2542D),
          isDark ? const Color(0xFF281A14) : const Color(0xFFFFF7ED),
          'POS Carts & Counter Bills',
          'Touch Billing Active',
          'Kitchen Display & Dining Orders',
        ),
      'bulk_water' => (
          'DK Tanker Logistics (16-40 KL)',
          Icons.local_shipping_rounded,
          AppColors.dkBrandGreen,
          isDark ? const Color(0xFF142211) : const Color(0xFFF2F9EC),
          'Tanker Dispatch & Decanting',
          'Multi-Segment Trips Active',
          'Compartment Tankers & Meter Audit',
        ),
      'packaged_water' => (
          'Drinka 20L Can Delivery',
          Icons.water_drop_rounded,
          AppColors.drinkaBrandBlue,
          isDark ? const Color(0xFF0E212E) : const Color(0xFFF0F9FF),
          'Drinka Route Beats & Can Carts',
          'Tata Ace Van Manifest Active',
          'Can Delivery, Deposit & Empty Reconcile',
        ),
      'textile' => (
          'Textile & Fabric Loom',
          Icons.inventory_2_rounded,
          const Color(0xFF0F766E),
          isDark ? const Color(0xFF0E2322) : const Color(0xFFF0FDFA),
          'Bale & Yard Inventory',
          'Wholesale DC & Loom Rolls',
          'Fabric Grading & GST E-Way Bill',
        ),
      _ => (
          isDrinka
              ? 'Drinka 20L Can Delivery'
              : (isDkGroup ? 'DK Enterprises Group' : 'Enterprise Workspace'),
          isDrinka ? Icons.water_drop_rounded : Icons.business_rounded,
          isDrinka
              ? AppColors.drinkaBrandBlue
              : (isDkGroup ? AppColors.dkBrandGreen : const Color(0xFF334155)),
          isDark ? const Color(0xFF16202C) : const Color(0xFFF8FAFC),
          'General Operations',
          'Multi-Branch Consolidated',
          'Sales, Purchases & Double-Entry Ledger',
        ),
    };

    final authState = ref.read(authNotifierProvider);
    final isCurrentCompany = authState.activeCompany?.id == company.id;
    final compBranches = company.branches;
    final primaryBranch = compBranches.isNotEmpty
        ? (compBranches.where((b) => isCurrentCompany && b.id == authState.activeBranch?.id).firstOrNull ??
            compBranches.first)
        : null;

    final compDataList = (_workspaceData?['companies'] as List<dynamic>?) ?? [];
    Map<String, dynamic>? matchData;
    for (final item in compDataList) {
      if (item is Map && (item['id'] == company.id || item['id']?.toString() == company.id.toString())) {
        matchData = item is Map<String, dynamic> ? item : Map<String, dynamic>.from(item);
        break;
      }
    }

    final metrics = matchData?['metrics'] is Map ? matchData!['metrics'] as Map : <String, dynamic>{};
    final turnover = metrics['sales_turnover'] as num? ?? 0;
    final cashBank = metrics['cash_and_bank'] as num? ?? 0;
    final receivables = metrics['receivables'] as num? ?? 0;
    final surfaceBg = isDark ? AppColors.darkCard : Colors.white;
    final hairline = isDark ? AppColors.darkBorder : const Color(0xFFE4E4E7);

    return Container(
      decoration: BoxDecoration(
        color: surfaceBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isCurrentCompany
              ? primaryColor.withValues(alpha: 0.65)
              : primaryColor.withValues(alpha: isDark ? 0.32 : 0.22),
          width: isCurrentCompany ? 1.8 : 1.3,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(19),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _selectCompany(context, company),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. Bespoke Vector Header Canvas
                Container(
                  height: 92,
                  padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
                  decoration: BoxDecoration(
                    color: bannerBg,
                    border: Border(
                      bottom: BorderSide(color: primaryColor.withValues(alpha: 0.16)),
                    ),
                  ),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        right: -4,
                        bottom: -6,
                        child: VerticalVectorIllustration(
                          industry: vectorIndustry,
                          accentColor: primaryColor,
                          isDark: isDark,
                          width: 152,
                          height: 82,
                        ),
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: primaryColor.withValues(alpha: 0.35)),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.08),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: isDrinka
                                  ? Image.asset('assets/images/drinka_logo.png', fit: BoxFit.contain)
                                  : (isDkGroup
                                      ? Image.asset('assets/images/dk_logo.png', fit: BoxFit.contain)
                                      : Container(
                                          color: primaryColor.withValues(alpha: 0.12),
                                          child: Icon(iconData, color: primaryColor, size: 24),
                                        )),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: surfaceBg.withValues(alpha: isDark ? 0.85 : 0.92),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(color: primaryColor.withValues(alpha: 0.3)),
                                  ),
                                  child: Text(
                                    badgeLabel,
                                    style: AppTypography.caption.copyWith(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: primaryColor,
                                    ),
                                  ),
                                ),
                                if ((company.code ?? '').trim().isNotEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: isDark ? Colors.black45 : Colors.white.withValues(alpha: 0.85),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: hairline),
                                    ),
                                    child: Text(
                                      company.code!,
                                      style: const TextStyle(
                                        fontFamily: AppTypography.fontMono,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // 2. Card Body
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                company.name,
                                style: AppTypography.section.copyWith(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                  color: textCol,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (isCurrentCompany)
                              Container(
                                margin: const EdgeInsets.only(left: 6),
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppColors.success.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Text(
                                  'ACTIVE',
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.success,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),

                        // Inline Branch Pill + 1-tap Edit / Add Branch
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF6F7F9),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: hairline),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.account_tree_rounded, size: 13.5, color: primaryColor),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  primaryBranch != null
                                      ? '${primaryBranch.name}${compBranches.length > 1 ? ' (+${compBranches.length - 1})' : ''}'
                                      : 'No branch yet',
                                  style: AppTypography.caption.copyWith(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: textCol,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (primaryBranch != null)
                                InkWell(
                                  onTap: () async {
                                    final updated = await CompanySwitcherSheet.showEditBranchModal(
                                      context,
                                      ref,
                                      company: company,
                                      branch: primaryBranch,
                                    );
                                    if (updated != null && mounted) {
                                      await _loadWorkspaceData();
                                    }
                                  },
                                  borderRadius: BorderRadius.circular(6),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                    child: Icon(Icons.edit_outlined, size: 14, color: mutedCol),
                                  ),
                                ),
                              InkWell(
                                onTap: () {
                                  CompanySwitcherSheet.showCreateBranchModal(
                                    context,
                                    ref,
                                    company: company,
                                  );
                                },
                                borderRadius: BorderRadius.circular(6),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                  child: Icon(Icons.add_circle_outline_rounded, size: 14.5, color: primaryColor),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),

                        // Tabular Financial HUD
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF0F172A) : const Color(0xFFFAFAFA),
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(color: hairline),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Turnover', style: TextStyle(fontSize: 10, color: mutedCol)),
                                    const SizedBox(height: 2),
                                    AmountText(
                                      amount: turnover,
                                      style: AppTypography.numberInline.copyWith(
                                        fontSize: 12,
                                        color: textCol,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(width: 1, height: 24, color: hairline),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Cash & Bank', style: TextStyle(fontSize: 10, color: mutedCol)),
                                    const SizedBox(height: 2),
                                    AmountText(
                                      amount: cashBank,
                                      style: AppTypography.numberInline.copyWith(
                                        fontSize: 12,
                                        color: AppColors.success,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(width: 1, height: 24, color: hairline),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Receivables', style: TextStyle(fontSize: 10, color: mutedCol)),
                                    const SizedBox(height: 2),
                                    AmountText(
                                      amount: receivables,
                                      style: AppTypography.numberInline.copyWith(
                                        fontSize: 12,
                                        color: AppColors.warning,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),

                        // Operational Focus Strip
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: bannerBg.withValues(alpha: isDark ? 0.65 : 0.75),
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(color: primaryColor.withValues(alpha: 0.16)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      cartInsightTitle,
                                      style: AppTypography.caption.copyWith(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: primaryColor,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: InkWell(
                                      onTap: () {
                                        final targetRoute = switch (industry) {
                                          'packaged_water' => '/operations/driver-manifest',
                                          'bulk_water' => '/operations/tanker-dashboard',
                                          'cafe_bakery' => '/operations/cafe-pos',
                                          _ => '/modules',
                                        };
                                        _selectCompanyAndOpen(context, company, targetRoute);
                                      },
                                      borderRadius: BorderRadius.circular(6),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: primaryColor.withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          cartInsightValue,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            color: primaryColor,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 5),
                              Row(
                                children: [
                                  const Icon(Icons.check_circle_outline_rounded, size: 12.5, color: AppColors.success),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      opFeature1,
                                      style: AppTypography.caption.copyWith(fontSize: 10.5, color: textCol),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        const Spacer(),

                        // Bottom-Aligned CTA Bar
                        Row(
                          children: [
                            if (industry == 'bulk_water' || industry == 'packaged_water') ...[
                              OutlinedButton.icon(
                                onPressed: () => _selectCompanyAndOpen(
                                  context,
                                  company,
                                  '/fleet/gps?mode=$industry',
                                ),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: primaryColor,
                                  side: BorderSide(color: primaryColor.withValues(alpha: 0.55)),
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                                ),
                                icon: const Icon(Icons.radar_rounded, size: 15),
                                label: const Text(
                                  'GPS Map',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              child: ElevatedButton(
                                onPressed: () => _selectCompany(context, company),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: isDark ? primaryColor : const Color(0xFF18181B),
                                  foregroundColor: isDark ? Colors.black : Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                                  elevation: 0,
                                ),
                                child: const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        'Open Workspace',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                                      ),
                                    ),
                                    SizedBox(width: 6),
                                    Icon(Icons.arrow_forward_rounded, size: 15),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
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
