import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart' hide Path;
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/ui/business_insights_card.dart';
import '../../../core/ui/company_switcher_sheet.dart';
import '../../../core/ui/daily_sales_chart.dart';
import '../../../core/ui/gps_map_interactive_sheets.dart';
import '../../../core/ui/guided_tour_sheet.dart';
import '../../../core/ui/ledger_transactions_section.dart';
import '../../../core/ui/ripple_components.dart';
import '../../../core/ui/sparkline_chart.dart';
import '../../auth/domain/auth_models.dart';
import 'can_delivery_driver_dashboard_screen.dart';
import 'cashier_dashboard_screen.dart';
import 'field_agent_dashboard_screen.dart';
import 'tanker_driver_dashboard_screen.dart';

/// 1x1 transparent PNG bytes used when running headless widget tests.
final Uint8List _kTransparentTilePng = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

class _MemoryStubTileProvider extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    return MemoryImage(_kTransparentTilePng);
  }
}

TileProvider _buildSafeTileProvider() {
  if (Platform.environment.containsKey('FLUTTER_TEST')) {
    return _MemoryStubTileProvider();
  }
  return NetworkTileProvider();
}

class ExecutiveDashboardScreen extends ConsumerStatefulWidget {
  const ExecutiveDashboardScreen({super.key});

  @override
  ConsumerState<ExecutiveDashboardScreen> createState() =>
      _ExecutiveDashboardScreenState();
}

class _ExecutiveDashboardScreenState
    extends ConsumerState<ExecutiveDashboardScreen>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  static final NumberFormat _inrWhole = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );
  static final NumberFormat _inrCompact = NumberFormat.compactCurrency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 1,
  );

  bool _isLoading = true;
  String? _errorMessage;
  int _loadSeq = 0;
  Map<String, dynamic>? _financials;
  DateTime? _lastRefreshedAt;
  bool _isFromCache = false;

  String _salesPeriod = 'this_month';
  String _heroPeriod = 'today';
  int _heroPageIndex = 0;
  late final PageController _heroPageCtrl;
  int _dailyChartDays = 14;
  DateTime? _salesStartDate;
  DateTime? _salesEndDate;

  String _ledgerPeriod = 'today';
  DateTime? _ledgerStartDate;
  DateTime? _ledgerEndDate;

  String _settlementPeriod = 'today';
  DateTime? _settlementStartDate;
  DateTime? _settlementEndDate;
  Map<String, dynamic>? _settlementsPayload;
  bool _loadingSettlements = false;

  String _attendanceDate = DateFormat('yyyy-MM-dd').format(DateTime.now());
  Map<String, dynamic>? _attendanceSummaryPayload;
  bool _loadingAttendance = false;

  Map<String, dynamic>? _fleetLiveSnapshot;
  late final MapController _ownerMapController;
  bool _ownerMapReady = false;
  String _ownerMapFilter = 'all';
  int? _ownerSelectedCustomerId;
  String? _ownerSelectedVehicleKey;
  Map<String, dynamic>? _guidedTourSummary;
  bool _tourBannerHidden = false;

  @override
  void initState() {
    super.initState();
    _ownerMapController = MapController();
    _heroPageCtrl = PageController();
    _loadDashboardData();
  }

  Future<void> _loadGuidedTourBanner() async {
    try {
      final authState = ref.read(authNotifierProvider);
      final companyId = authState.activeCompany?.id ?? 0;
      if (companyId <= 0) return;

      final db = ref.read(localDatabaseProvider);
      final cachedDismissed = await db
          .getCache('guided_tour_dismissed_$companyId')
          .timeout(const Duration(milliseconds: 400));
      if (cachedDismissed == true && mounted) {
        setState(() => _tourBannerHidden = true);
        return;
      }

      final client = ref.read(apiClientProvider);
      final res = await client.get<Map<String, dynamic>>(
        ApiEndpoints.onboardingGuidedTour,
        fromJson: (raw) {
          if (raw is Map && raw['data'] is Map) {
            return Map<String, dynamic>.from(raw['data'] as Map);
          }
          return raw is Map
              ? Map<String, dynamic>.from(raw)
              : <String, dynamic>{};
        },
      );
      if (!mounted) return;
      if (res.isSuccess && res.dataOrNull != null) {
        final data = res.dataOrNull!;
        setState(() {
          _guidedTourSummary = data;
          _tourBannerHidden = data['should_auto_show'] != true;
        });
      }
    } catch (_) {}
  }

  Future<void> _dismissGuidedTourBanner() async {
    setState(() => _tourBannerHidden = true);
    try {
      final companyId = ref.read(authNotifierProvider).activeCompany?.id ?? 0;
      if (companyId > 0) {
        await ref
            .read(localDatabaseProvider)
            .saveCache('guided_tour_dismissed_$companyId', true);
      }
      await ref.read(apiClientProvider).post<Map<String, dynamic>>(
        ApiEndpoints.onboardingGuidedTourProgress,
        data: const {'dismissed_auto_show': true},
        fromJson: (raw) =>
            raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{},
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    _ownerMapController.dispose();
    _heroPageCtrl.dispose();
    super.dispose();
  }

  String _resolveEffectiveIndustry(CompanyInfo? company) {
    final raw = (company?.industry ?? '').trim().toLowerCase();
    if (raw == 'bulk_water' || raw == 'packaged_water' || raw == 'cafe_bakery') {
      return raw;
    }
    final code = (company?.code ?? '').trim().toLowerCase();
    final name = (company?.name ?? '').trim().toLowerCase();
    if (code == 'tmws' || name.contains('murugan') || name.contains('tanker') || name.contains('bulk')) {
      return 'bulk_water';
    }
    if (code.contains('dkw') || name.contains('dk water') || name.contains('can') || name.contains('packaged')) {
      return 'packaged_water';
    }
    if (code.contains('aran') || name.contains('cafe') || name.contains('bakery')) {
      return 'cafe_bakery';
    }
    return raw;
  }

  double? _parseCoord(dynamic raw) {
    if (raw == null) return null;
    final val = double.tryParse(raw.toString());
    if (val == null || val.abs() < 0.0001) return null;
    return val;
  }

  double _numVal(dynamic raw) => double.tryParse(raw?.toString() ?? '0') ?? 0.0;

  String _customerPaymentStatus(Map<String, dynamic> c) {
    final explicit = (c['payment_status'] ?? '').toString().toLowerCase();
    if (explicit == 'overdue' || _numVal(c['overdue_amount']) > 0.01) {
      return 'overdue';
    }
    if (explicit == 'due' || _numVal(c['due_amount']) > 0.01) {
      return 'due';
    }
    return 'paid';
  }

  Color _colorForPaymentStatus(String status) {
    return switch (status) {
      'overdue' => AppColors.danger,
      'due' => AppColors.warning,
      _ => AppColors.success,
    };
  }

  List<Map<String, dynamic>> _extractFleetVehicles(
    Map<String, dynamic>? snapshot,
    bool isBulk,
  ) {
    final raw = isBulk
        ? (snapshot?['tankers'] as List<dynamic>? ?? const [])
        : (snapshot?['can_routes'] as List<dynamic>? ?? const []);
    return raw.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
  }

  List<Map<String, dynamic>> _extractFleetCustomers(Map<String, dynamic>? snapshot) {
    final raw = snapshot?['customers'] as List<dynamic>? ?? const [];
    return raw
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .where((c) => _parseCoord(c['latitude']) != null && _parseCoord(c['longitude']) != null)
        .toList();
  }

  Future<void> _loadDashboardData() async {
    final seq = ++_loadSeq;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    unawaited(_loadGuidedTourBanner());

    final apiClient = ref.read(apiClientProvider);
    final db = ref.read(localDatabaseProvider);
    final authState = ref.read(authNotifierProvider);
    final companyId = authState.activeCompany?.id ?? 0;
    final branchId = authState.activeBranch?.id ?? 0;
    final fyId = authState.activeFinancialYear?.id ?? 0;
    final cacheKey =
        'financials_c${companyId}_b${branchId}_fy${fyId}_s_${_salesPeriod}_l_${_ledgerPeriod}_d_$_dailyChartDays';

    try {
      final cached = await db.getCache(cacheKey).timeout(const Duration(milliseconds: 500));
      final cacheTime = await db.getCacheTimestamp(cacheKey).timeout(const Duration(milliseconds: 500));
      if (cached != null && cached is Map<String, dynamic> && mounted && seq == _loadSeq) {
        setState(() {
          _financials = cached;
          _lastRefreshedAt = cacheTime;
          _isFromCache = true;
          _isLoading = false;
        });
      }
    } catch (_) {}

    final queryParams = <String, dynamic>{
      'sales_period': _salesPeriod,
      'ledger_period': _ledgerPeriod,
      'days': _dailyChartDays,
    };
    if (_salesStartDate != null) {
      queryParams['sales_start_date'] = DateFormat('yyyy-MM-dd').format(_salesStartDate!);
    }
    if (_salesEndDate != null) {
      queryParams['sales_end_date'] = DateFormat('yyyy-MM-dd').format(_salesEndDate!);
    }
    if (_ledgerStartDate != null) {
      queryParams['ledger_start_date'] = DateFormat('yyyy-MM-dd').format(_ledgerStartDate!);
    }
    if (_ledgerEndDate != null) {
      queryParams['ledger_end_date'] = DateFormat('yyyy-MM-dd').format(_ledgerEndDate!);
    }

    final industry = _resolveEffectiveIndustry(authState.activeCompany);
    final Future<dynamic> wsFuture = authState.companies.length <= 1
        ? () async {
            try {
              return await apiClient
                  .get(
                    ApiEndpoints.workspace,
                    fromJson: (data) =>
                        data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{},
                  )
                  .timeout(const Duration(seconds: 4));
            } catch (_) {
              return null;
            }
          }()
        : Future<dynamic>.value(null);

    Future<dynamic> fetchFleetFor(String ind, Duration timeout) async {
      try {
        return await apiClient
            .get(
              ApiEndpoints.fleetLive,
              queryParameters: {'vertical': ind, 'industry': ind},
              fromJson: (data) => data is Map
                  ? Map<String, dynamic>.from(data)
                  : <String, dynamic>{},
            )
            .timeout(timeout);
      } catch (_) {
        return null;
      }
    }

    final Future<dynamic> fleetFuture =
        (industry == 'bulk_water' || industry == 'packaged_water')
            ? fetchFleetFor(industry, const Duration(seconds: 4))
            : Future<dynamic>.value(null);

    try {
      final result = await apiClient
          .get(
            ApiEndpoints.financials,
            queryParameters: queryParams,
            fromJson: (data) => data as Map<String, dynamic>,
          )
          .timeout(const Duration(seconds: 15));

      if (!mounted || seq != _loadSeq) return;

      if (result.isSuccess) {
        final rawData = result.dataOrNull ?? <String, dynamic>{};
        final liveData = rawData['data'] is Map<String, dynamic>
            ? rawData['data'] as Map<String, dynamic>
            : (rawData['data'] is Map
                ? Map<String, dynamic>.from(rawData['data'] as Map)
                : rawData);
        await db.saveCache(cacheKey, liveData);
        if (mounted && seq == _loadSeq) {
          setState(() {
            _financials = liveData;
            _isFromCache = false;
            _errorMessage = null;
            _isLoading = false;
            _lastRefreshedAt = DateTime.now();
            if (liveData['driver_settlements'] is Map) {
              _settlementsPayload = Map<String, dynamic>.from(liveData['driver_settlements'] as Map);
            }
            if (liveData['attendance_today'] is Map) {
              _attendanceSummaryPayload = Map<String, dynamic>.from(liveData['attendance_today'] as Map);
            }
          });
        }
      } else if (mounted && seq == _loadSeq) {
        final msg = result.failureOrNull?.message ?? 'Failed to load live ledger balances';
        setState(() {
          _isLoading = false;
          _errorMessage = msg;
        });
        if (_financials != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Showing cached data · $msg')),
          );
        }
      }
    } catch (_) {
      if (mounted && seq == _loadSeq) {
        const msg = 'Connection timeout. Pull down to refresh.';
        setState(() {
          _isLoading = false;
          _errorMessage = msg;
        });
        if (_financials != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Showing cached data · $msg')),
          );
        }
      }
    }

    final wsRes = await wsFuture;
    if (wsRes != null && wsRes.isSuccess == true && wsRes.dataOrNull != null && mounted) {
      final rawWs = wsRes.dataOrNull as Map<String, dynamic>;
      final wsData = rawWs['data'] is Map
          ? Map<String, dynamic>.from(rawWs['data'] as Map)
          : rawWs;
      final rawComps = wsData['companies'];
      if (rawComps is List && rawComps.isNotEmpty) {
        final parsedComps = rawComps
            .whereType<Map>()
            .map((c) => CompanyInfo.fromJson(Map<String, dynamic>.from(c)))
            .toList();
        if (parsedComps.isNotEmpty) {
          try {
            await ref
                .read(authNotifierProvider.notifier)
                .syncCompaniesFromWorkspace(parsedComps);
          } catch (_) {}
        }
      }
    }

    var fleetRes = await fleetFuture;
    final resolvedAfterSync = mounted
        ? _resolveEffectiveIndustry(ref.read(authNotifierProvider).activeCompany)
        : industry;
    if (fleetRes == null &&
        mounted &&
        (resolvedAfterSync == 'bulk_water' || resolvedAfterSync == 'packaged_water')) {
      fleetRes = await fetchFleetFor(resolvedAfterSync, const Duration(seconds: 3));
    }

    if (fleetRes != null &&
        fleetRes.isSuccess == true &&
        fleetRes.dataOrNull != null &&
        mounted) {
      final rawFleet = fleetRes.dataOrNull as Map<String, dynamic>;
      final fData = rawFleet['data'] is Map
          ? Map<String, dynamic>.from(rawFleet['data'] as Map)
          : rawFleet;
      setState(() {
        _fleetLiveSnapshot = fData;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_ownerMapReady) return;
        final isBulk = resolvedAfterSync == 'bulk_water';
        _fitOwnerMapBounds(
          _extractFleetCustomers(fData),
          _extractFleetVehicles(fData, isBulk),
        );
      });
    } else if (resolvedAfterSync != 'bulk_water' &&
        resolvedAfterSync != 'packaged_water' &&
        mounted) {
      setState(() {
        _fleetLiveSnapshot = null;
      });
    }

    if (mounted) {
      setState(() {
        _isLoading = false;
      });
    }
  }

  String _greetingText() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen<AuthState>(authNotifierProvider, (previous, next) {
      if (previous?.activeCompany?.id != next.activeCompany?.id ||
          previous?.activeBranch?.id != next.activeBranch?.id ||
          previous?.activeFinancialYear?.id != next.activeFinancialYear?.id) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          setState(() {
            _financials = null;
            _settlementsPayload = null;
            _attendanceSummaryPayload = null;
            _fleetLiveSnapshot = null;
            _ownerMapFilter = 'all';
            _ownerSelectedCustomerId = null;
            _ownerSelectedVehicleKey = null;
          });
          _loadDashboardData();
        });
      }
    });

    ref.listen<int>(
      syncWorkerProvider.select((w) => w.state.pendingCount),
      (previous, next) {
        if (previous != null && next < previous) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _loadDashboardData();
          });
        }
      },
    );

    ref.listen<int>(dashboardRefreshSignalProvider, (previous, next) {
      if (previous != null && next != previous) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _loadDashboardData();
        });
      }
    });

    final authState = ref.watch(authNotifierProvider);
    final rippleRole = ref.watch(activeRippleRoleProvider);
    final driverFlavor = ref.watch(activeDriverFlavorProvider);

    if (!authState.isSuperAdmin && rippleRole != RippleRole.admin) {
      if (rippleRole == RippleRole.driver) {
        return driverFlavor == RippleDriverFlavor.tanker
            ? const TankerDriverDashboardScreen()
            : const CanDeliveryDriverDashboardScreen();
      } else if (rippleRole == RippleRole.cafe) {
        return const CashierDashboardScreen();
      } else if (rippleRole == RippleRole.fieldAgent || rippleRole == RippleRole.staff) {
        return const FieldAgentDashboardScreen();
      }
    }

    final skin = RippleSkin.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final industry = _resolveEffectiveIndustry(authState.activeCompany);
    final isWaterVertical =
        industry == 'bulk_water' || industry == 'packaged_water';
    final displayName =
        authState.user?.name.trim().isNotEmpty == true
            ? authState.user!.name.trim()
            : 'Executive';

    final cashBalance = _financials?['cash_balance'] as num? ??
        _financials?['cash_in_hand_1010'] as num? ??
        0;
    final bankBalance = _financials?['bank_balance'] as num? ??
        _financials?['bank_account_1020'] as num? ??
        0;
    final receivables = _financials?['receivables'] as num? ??
        _financials?['accounts_receivable_1030'] as num? ??
        0;
    final payables = _financials?['payables'] as num? ?? 0;
    final todayCollections = _financials?['collections_today'] as num? ??
        _financials?['today_collections'] as num? ??
        0;
    final cashInTransit = _financials?['cash_in_transit_drivers'] as num? ?? 0;

    final salesAmount = _financials?['sales_amount'] as num? ?? 0;
    final salesToday = _financials?['sales_today'] as num? ?? 0;
    final salesCount = (_financials?['sales_count'] as num?)?.toInt() ?? 0;
    final salesPeriodLabel =
        _financials?['sales_period_label'] as String? ?? 'This Month';

    final expensesAmount = _financials?['expenses_amount'] as num? ?? 0;
    final expensesCount = (_financials?['expenses_count'] as num?)?.toInt() ?? 0;
    final expensesToday = _financials?['expenses_today'] as num? ?? 0;
    final expensesTodayCount = (_financials?['expenses_today_count'] as num?)?.toInt() ?? 0;
    final cogsAmount = _financials?['cogs_amount'] as num? ?? 0;
    final cogsToday = _financials?['cogs_today'] as num? ?? 0;
    final grossProfitAmount = _financials?['gross_profit_amount'] as num? ?? (salesAmount - cogsAmount);
    final grossProfitToday = _financials?['gross_profit_today'] as num? ?? (salesToday - cogsToday);
    final profitAmount = _financials?['profit_amount'] as num? ?? (grossProfitAmount - expensesAmount);
    final profitToday = _financials?['profit_today'] as num? ?? (grossProfitToday - expensesToday);

    final heroIsToday = _heroPeriod == 'today';
    final heroSalesVal = heroIsToday ? salesToday : salesAmount;
    final heroExpensesVal = heroIsToday ? expensesToday : expensesAmount;
    final heroExpensesCnt = heroIsToday ? expensesTodayCount : expensesCount;
    final heroCogsVal = heroIsToday ? cogsToday : cogsAmount;
    final heroGrossProfitVal = heroIsToday ? grossProfitToday : grossProfitAmount;
    final heroProfitVal = heroIsToday ? profitToday : profitAmount;
    final heroMarginPct = heroSalesVal > 0 ? ((heroProfitVal / heroSalesVal) * 100).toDouble() : 0.0;
    final heroPeriodTag = switch (_heroPeriod) {
      'yesterday' => 'Yesterday',
      'this_week' => '7D',
      'this_month' => 'Month',
      _ => 'Today',
    };

    final expensesTrend = (_financials?['expenses_trend'] as List<dynamic>?)
            ?.map<num>((e) => e as num)
            .toList() ??
        const <num>[];
    final profitTrend = (_financials?['profit_trend'] as List<dynamic>?)
            ?.map<num>((e) => e as num)
            .toList() ??
        const <num>[];

    final salesTrendRaw = _financials?['sales_trend'] as List<dynamic>? ?? [];
    final salesTrend = salesTrendRaw
        .map<({String label, double amount})>((e) {
          if (e is Map) {
            return (
              label: (e['label'] ?? e['date'] ?? '').toString(),
              amount: (e['amount'] as num? ?? 0).toDouble(),
            );
          }
          if (e is num) {
            return (label: '', amount: e.toDouble());
          }
          return (label: '', amount: 0.0);
        })
        .toList();

    final cashTrend = (_financials?['cash_trend'] as List<dynamic>?)
            ?.map<num>((e) => e as num)
            .toList() ??
        const <num>[];

    final ledgerEntries = _financials?['ledger_entries'] as List<dynamic>? ??
        _financials?['recent_transactions'] as List<dynamic>? ??
        [];
    final ledgerPeriodLabel =
        _financials?['ledger_period_label'] as String? ?? 'Today';

    final dailySalesSeries =
        (_financials?['daily_sales_series'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
    final dailyCollectedTotal =
        (_financials?['daily_collected_total'] as num? ?? 0).toDouble();
    final dailyDueTotal =
        (_financials?['daily_due_total'] as num? ?? 0).toDouble();
    final dailyGstTotal =
        (_financials?['daily_gst_total'] as num? ?? 0).toDouble();

    final isInitialLoading = _isLoading && _financials == null;

    return Container(
      color: skin.canvas,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: RefreshIndicator(
            onRefresh: _loadDashboardData,
            color: skin.primary,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 118),
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_isLoading)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: LinearProgressIndicator(
                          minHeight: 2,
                          color: skin.primary,
                          backgroundColor: skin.hairline,
                        ),
                      ),
                    if (_errorMessage != null && !isInitialLoading)
                      _buildErrorBanner(skin),
                  ],
                ),

                // 1. Greeting Header & Role Badge
                _buildGreetingHeader(
                  skin: skin,
                  displayName: displayName,
                  companyName: authState.activeCompany?.name.trim().isNotEmpty == true
                      ? authState.activeCompany!.name.trim()
                      : 'DK Enterprises',
                ),
                const SizedBox(height: 12),

                // 1B. Admin Company Switcher & Group Insights Strip
                _buildCompanySwitcherStrip(
                  skin: skin,
                  companies: authState.companies,
                  activeCompanyId: authState.activeCompany?.id,
                ),
                const SizedBox(height: 14),

                if (authState.companies.isEmpty && authState.activeCompany == null) ...[
                  Container(
                    key: const Key('exec_zero_company_setup_banner'),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: skin.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: skin.primary.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: skin.primary.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(Icons.add_business_rounded, color: skin.primary),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'No Active Company Yet',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: skin.ink,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Create your first business entity to unlock live ledgers, POS & GPS.',
                                style: TextStyle(fontSize: 12, color: skin.muted),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () => CompanySwitcherSheet.showCreateCompanyModal(context, ref),
                          child: const Text('Set Up Company'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                if (!_tourBannerHidden &&
                    _guidedTourSummary != null &&
                    _guidedTourSummary!['should_auto_show'] == true) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF7C3AED)
                          .withValues(alpha: isDark ? 0.22 : 0.08),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: const Color(0xFF7C3AED).withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.auto_stories_rounded,
                              color: Color(0xFF7C3AED),
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Beginner Setup Tour (${_guidedTourSummary!['completed_steps'] ?? 0}/${_guidedTourSummary!['total_steps'] ?? 10} Ready)',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: skin.ink,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: _dismissGuidedTourBanner,
                              child: const Text('Hide'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Configure user roles, trucks/autos, HRM drivers, products, billing & expenses step-by-step.',
                          style: TextStyle(fontSize: 12, color: skin.muted),
                        ),
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF7C3AED),
                          ),
                          onPressed: () async {
                            await GuidedSetupTourSheet.show(context);
                            await _loadGuidedTourBanner();
                          },
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text('Continue Tour'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],

                // 1C. Owner Live GPS Command Center (Primary View for Bulk Water & Can Delivery)
                if (isWaterVertical) ...[
                  _buildOwnerWaterGpsCommandSection(
                    skin: skin,
                    isDark: isDark,
                    industry: industry,
                  ),
                  const SizedBox(height: 16),
                ],

                // 2. Swipeable Hero Cards (Sales -> Expenses -> Net Profit -> Cash in Hand)
                _buildSwipeableHeroCarousel(
                  skin: skin,
                  isDark: isDark,
                  isLoading: isInitialLoading,
                  heroPeriodTag: heroPeriodTag,
                  heroSales: heroSalesVal,
                  salesCount: salesCount,
                  heroExpenses: heroExpensesVal,
                  heroExpensesCount: heroExpensesCnt,
                  heroCogs: heroCogsVal,
                  heroGrossProfit: heroGrossProfitVal,
                  heroProfit: heroProfitVal,
                  heroMarginPct: heroMarginPct,
                  cashBalance: cashBalance,
                  todayCollections: todayCollections,
                  salesSpark: salesTrend.map<num>((p) => p.amount).toList(),
                  expensesSpark: expensesTrend,
                  profitSpark: profitTrend,
                  cashTrend: cashTrend,
                ),
                const SizedBox(height: 12),

                // 3. Horizontal Attention / Operational Pills Strip
                _buildAttentionStrip(
                  skin: skin,
                  isDark: isDark,
                  industry: industry,
                  receivables: receivables,
                  cashInTransit: isWaterVertical ? cashInTransit : 0,
                ),
                const SizedBox(height: 14),

                // 4. 2x2 Bento Metric Grid (Bank, Receivables, Payables, Profit)
                _buildBentoMetricGrid(
                  skin: skin,
                  isDark: isDark,
                  isLoading: isInitialLoading,
                  bankBalance: bankBalance,
                  receivables: receivables,
                  payables: payables,
                  profitValue: heroProfitVal,
                  grossProfitValue: heroGrossProfitVal,
                  expensesValue: heroExpensesVal,
                  profitMarginPct: heroMarginPct,
                  periodTag: heroPeriodTag,
                ),
                const SizedBox(height: 16),

                // 5. Sales Performance Card (Today | 7D | Month + Line Chart)
                _buildSalesPerformanceSection(
                  skin: skin,
                  isDark: isDark,
                  salesAmount: salesAmount,
                  salesToday: salesToday,
                  salesCount: salesCount,
                  salesPeriodLabel: salesPeriodLabel,
                  salesTrend: salesTrend,
                ),
                const SizedBox(height: 16),

                // 5B. Daily Sales & Collections Bar Graph (Synced ERP + GST)
                DailySalesChart(
                  series: dailySalesSeries,
                  selectedDays: _dailyChartDays,
                  onDaysChanged: (days) {
                    if (days == _dailyChartDays) return;
                    setState(() => _dailyChartDays = days);
                    _loadDashboardData();
                  },
                  collectedTotal: dailyCollectedTotal,
                  dueTotal: dailyDueTotal,
                  gstTotal: dailyGstTotal,
                  skin: skin,
                  isDark: isDark,
                ),
                const SizedBox(height: 16),

                // 5C. Business-Oriented Product, Seasonality & Cost-Cutting Intelligence
                BusinessInsightsCard(
                  insights: _financials?['business_insights'] is Map
                      ? Map<String, dynamic>.from(_financials!['business_insights'] as Map)
                      : null,
                  skin: skin,
                  isDark: isDark,
                  isLoading: isInitialLoading,
                ),
                const SizedBox(height: 16),

                // 6. Live Fleet & Driver Settlements (Bulk Tanker & Can Supply verticals ONLY)
                if (isWaterVertical) ...[
                  _buildLiveFleetStrip(
                    skin: skin,
                    isDark: isDark,
                    industry: industry,
                  ),
                  const SizedBox(height: 16),
                  _buildDriverSettlementsCard(
                    skin: skin,
                    isDark: isDark,
                  ),
                  const SizedBox(height: 16),
                ],

                // 6C. Live Staff Attendance Summary Card (Present / Late / Leave / Absent)
                _buildAttendanceOverviewCard(
                  skin: skin,
                ),
                const SizedBox(height: 16),

                // 7. Primary Action Pill CTA
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton.icon(
                    onPressed: () => context.push('/sales/new'),
                    style: FilledButton.styleFrom(
                      backgroundColor:
                          isDark ? skin.primary : AppColors.rippleLightInk,
                      foregroundColor: Colors.white,
                      shape: const StadiumBorder(),
                      elevation: 0,
                    ),
                    icon: const Icon(Icons.receipt_long_rounded, size: 20),
                    label: const Text(
                      'Issue New Commercial Sale Bill',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 22),

                // 8. Daily Activity (Deduplicated Sales & Expenses -> 80mm Thermal Bill Popup)
                LedgerTransactionsSection(
                  entries: ledgerEntries,
                  activePeriod: _ledgerPeriod,
                  activePeriodLabel: ledgerPeriodLabel,
                  verticalIndustry: industry,
                  companyName: authState.activeCompany?.name.trim().isNotEmpty == true
                      ? authState.activeCompany!.name.trim()
                      : 'DK Enterprises',
                  branchName: authState.activeBranch?.name.trim().isNotEmpty == true
                      ? authState.activeBranch!.name.trim()
                      : 'Main Branch',
                  openSalesAsThermal: true,
                  maxVisibleEntries: 10,
                  onDateFilterSelected: (period, {startDate, endDate}) {
                    setState(() {
                      _ledgerPeriod = period;
                      _ledgerStartDate = startDate;
                      _ledgerEndDate = endDate;
                    });
                    _loadDashboardData();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildErrorBanner(RippleSkin skin) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppColors.rippleRuby.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.rippleRuby.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded,
              size: 16, color: AppColors.rippleRuby),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _errorMessage ?? 'An error occurred',
              style: const TextStyle(fontSize: 12, color: AppColors.rippleRuby),
            ),
          ),
          TextButton(
            onPressed: _loadDashboardData,
            child: const Text('Retry',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Widget _buildGreetingHeader({
    required RippleSkin skin,
    required String displayName,
    required String companyName,
  }) {
    final dateStr = DateFormat('d MMM yyyy').format(DateTime.now());
    final syncLabel = _isFromCache ? 'Cached' : 'Live';
    final syncColor = _isFromCache ? AppColors.rippleHoney : AppColors.rippleMint;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${_greetingText()}, $displayName',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: skin.ink,
                  letterSpacing: -0.5,
                  height: 1.15,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Flexible(
                    child: Text(
                      '$dateStr • $companyName',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: skin.muted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: syncColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _lastRefreshedAt != null
                        ? '$syncLabel · ${DateFormat('h:mm a').format(_lastRefreshedAt!)}'
                        : syncLabel,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: syncColor,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: skin.primary.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: skin.primary.withValues(alpha: 0.25)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.verified_user_outlined, size: 14, color: skin.primary),
              const SizedBox(width: 4),
              Text(
                skin.skinName.toUpperCase(),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: skin.primary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCompanySwitcherStrip({
    required RippleSkin skin,
    required List<CompanyInfo> companies,
    required int? activeCompanyId,
  }) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          ActionChip(
            avatar: Icon(Icons.corporate_fare_rounded, size: 16, color: skin.primary),
            label: const Text(
              'Group Insights',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            onPressed: () => context.go('/workspace'),
          ),
          for (final company in companies) ...[
            const SizedBox(width: 8),
            ChoiceChip(
              avatar: Icon(
                switch (company.industry) {
                  'cafe_bakery' => Icons.restaurant_rounded,
                  'bulk_water' => Icons.fire_truck_rounded,
                  'packaged_water' => Icons.water_drop_rounded,
                  _ => Icons.business_rounded,
                },
                size: 15,
                color: company.id == activeCompanyId ? Colors.white : skin.primary,
              ),
              selected: company.id == activeCompanyId,
              label: Text(
                company.name,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              onSelected: (selected) async {
                if (!selected || company.id == activeCompanyId) return;
                try {
                  await ref.read(authNotifierProvider.notifier).switchCompany(company);
                } catch (_) {}
              },
            ),
          ],
        ],
      ),
    );
  }

  void _onHeroPeriodChanged(String period) {
    if (period == _heroPeriod) return;
    setState(() {
      _heroPeriod = period;
      _salesPeriod = period;
      _salesStartDate = null;
      _salesEndDate = null;
    });
    _loadDashboardData();
  }

  Widget _buildSwipeableHeroCarousel({
    required RippleSkin skin,
    required bool isDark,
    required bool isLoading,
    required String heroPeriodTag,
    required num heroSales,
    required int salesCount,
    required num heroExpenses,
    required int heroExpensesCount,
    required num heroCogs,
    required num heroGrossProfit,
    required num heroProfit,
    required double heroMarginPct,
    required num cashBalance,
    required num todayCollections,
    required List<num> salesSpark,
    required List<num> expensesSpark,
    required List<num> profitSpark,
    required List<num> cashTrend,
  }) {
    final isLoss = heroProfit < 0;
    final cards = <Widget>[
      _buildGradientHeroCard(
        skin: skin,
        isDark: isDark,
        topColor: isDark ? const Color(0xFF0A4A41) : AppColors.lagoonPrimary,
        bottomColor: isDark ? const Color(0xFF052E28) : const Color(0xFF00443B),
        accent: AppColors.lagoonAction,
        eyebrow: 'SALES · $heroPeriodTag'.toUpperCase(),
        badgeText: _heroPeriod == 'today' ? 'Live' : '$salesCount bills',
        valueText: isLoading ? '₹...' : _inrWhole.format(heroSales),
        sparkData: salesSpark,
        footerIcon: Icons.receipt_long_rounded,
        footerLeft: '80mm Thermal Bills & Peak Hours',
        footerRight: 'Open →',
        showPeriodBar: true,
        onTap: () => context.push('/sales/analytics?period=$_heroPeriod'),
      ),
      _buildGradientHeroCard(
        skin: skin,
        isDark: isDark,
        topColor: isDark ? const Color(0xFF7F1D1D) : const Color(0xFFB91C1C),
        bottomColor: isDark ? const Color(0xFF450A0A) : const Color(0xFF7F1D1D),
        accent: const Color(0xFFFDE68A),
        eyebrow: 'EXPENSES · $heroPeriodTag'.toUpperCase(),
        badgeText: '$heroExpensesCount entries',
        valueText: isLoading ? '₹...' : _inrWhole.format(heroExpenses),
        sparkData: expensesSpark,
        footerIcon: Icons.payments_outlined,
        footerLeft: 'Category & Entry Breakdown',
        footerRight: 'Details →',
        showPeriodBar: true,
        onTap: () => context.push('/expenses/list?period=$_heroPeriod'),
      ),
      _buildGradientHeroCard(
        skin: skin,
        isDark: isDark,
        topColor: isLoss
            ? (isDark ? const Color(0xFF7C2D12) : const Color(0xFFC2410C))
            : (isDark ? const Color(0xFF14532D) : const Color(0xFF0F766E)),
        bottomColor: isLoss
            ? (isDark ? const Color(0xFF431407) : const Color(0xFF7C2D12))
            : (isDark ? const Color(0xFF052E16) : const Color(0xFF115E59)),
        accent: isLoss ? const Color(0xFFFED7AA) : const Color(0xFFBBF7D0),
        eyebrow: 'NET PROFIT · $heroPeriodTag'.toUpperCase(),
        badgeText: '${heroMarginPct.toStringAsFixed(1)}% margin',
        valueText: isLoading ? '₹...' : _inrWhole.format(heroProfit),
        sparkData: profitSpark,
        footerIcon: Icons.trending_up_rounded,
        footerLeft: 'Gross ${_inrCompact.format(heroGrossProfit)} · COGS ${_inrCompact.format(heroCogs)}',
        footerRight: 'Books →',
        showPeriodBar: true,
        onTap: () => context.push('/accounting/books'),
      ),
      _buildGradientHeroCard(
        skin: skin,
        isDark: isDark,
        topColor: isDark ? const Color(0xFF0A4A41) : AppColors.lagoonPrimary,
        bottomColor: isDark ? const Color(0xFF052E28) : const Color(0xFF00443B),
        accent: AppColors.lagoonAction,
        eyebrow: 'CASH IN HAND',
        badgeText: todayCollections > 0
            ? '+${_inrCompact.format(todayCollections)} today'
            : 'GL 1010',
        valueText: isLoading ? '₹...' : _inrWhole.format(cashBalance),
        sparkData: cashTrend,
        footerIcon: Icons.account_balance_wallet_outlined,
        footerLeft: 'Main Cash Account (GL 1010)',
        footerRight: 'Today: ${_inrWhole.format(todayCollections)}',
        showPeriodBar: false,
        onTap: () => context.push('/accounting/books'),
      ),
    ];

    return Column(
      children: [
        SizedBox(
          height: 192,
          child: PageView.builder(
            controller: _heroPageCtrl,
            itemCount: cards.length,
            onPageChanged: (idx) => setState(() => _heroPageIndex = idx),
            itemBuilder: (_, idx) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: cards[idx],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(
            cards.length,
            (idx) => GestureDetector(
              onTap: () => _heroPageCtrl.animateToPage(
                idx,
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOut,
              ),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: idx == _heroPageIndex ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: idx == _heroPageIndex
                      ? skin.primary
                      : skin.muted.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildGradientHeroCard({
    required RippleSkin skin,
    required bool isDark,
    required Color topColor,
    required Color bottomColor,
    required Color accent,
    required String eyebrow,
    required String badgeText,
    required String valueText,
    required List<num> sparkData,
    required IconData footerIcon,
    required String footerLeft,
    required String footerRight,
    required bool showPeriodBar,
    required VoidCallback onTap,
  }) {
    final sparkPoints = sparkData.length >= 2 ? sparkData : <num>[1, 1];
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(skin.heroRadius),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [topColor, bottomColor],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(skin.heroRadius),
            boxShadow: [
              BoxShadow(
                color: bottomColor.withValues(alpha: isDark ? 0.35 : 0.20),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Stack(
            children: [
              Positioned(
                right: -32,
                top: -32,
                child: IgnorePointer(
                  child: Container(
                    width: 132,
                    height: 132,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: accent.withValues(alpha: 0.09),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            eyebrow,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                              color: Colors.white.withValues(alpha: 0.85),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: accent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            badgeText,
                            style: const TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.rippleLightInk,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              valueText,
                              style: TextStyle(
                                fontSize: 32,
                                fontWeight: FontWeight.w900,
                                color: accent,
                                letterSpacing: -0.8,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SparklineChart(
                          data: sparkPoints,
                          lineColor: accent,
                          height: 30,
                          width: 72,
                        ),
                      ],
                    ),
                    if (showPeriodBar) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          for (final p in const [
                            ('today', 'Today'),
                            ('yesterday', 'Yest'),
                            ('this_week', '7D'),
                            ('this_month', 'Month'),
                          ])
                            Padding(
                              padding: const EdgeInsets.only(right: 5),
                              child: GestureDetector(
                                onTap: () => _onHeroPeriodChanged(p.$1),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: _heroPeriod == p.$1
                                        ? Colors.white
                                        : Colors.white.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    p.$2,
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      color: _heroPeriod == p.$1
                                          ? AppColors.rippleLightInk
                                          : Colors.white.withValues(alpha: 0.9),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ] else
                      const SizedBox(height: 22),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.12),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(footerIcon, size: 14, color: accent),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              footerLeft,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Colors.white.withValues(alpha: 0.92),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            footerRight,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAttentionStrip({
    required RippleSkin skin,
    required bool isDark,
    required String industry,
    required num receivables,
    required num cashInTransit,
  }) {
    final items = <({
      String label,
      IconData icon,
      Color accent,
      String route,
    })>[
      if (industry == 'bulk_water' || industry == 'packaged_water')
        (
          label: 'Live GPS & Due Map',
          icon: Icons.map_rounded,
          accent: AppColors.rippleSky,
          route: '/fleet/gps?mode=$industry',
        ),
      (
        label: receivables > 0
            ? 'Customer Dues (${_inrCompact.format(receivables)})'
            : 'Receivables Clear',
        icon: receivables > 0
            ? Icons.warning_amber_rounded
            : Icons.check_circle_outline_rounded,
        accent: receivables > 0 ? AppColors.rippleCoral : AppColors.rippleMint,
        route: '/accounting/collect',
      ),
      if (cashInTransit > 0)
        (
          label: 'Surrender Queue (${_inrCompact.format(cashInTransit)})',
          icon: Icons.payments_outlined,
          accent: AppColors.rippleHoney,
          route: '/operations/driver-surrender',
        ),
      if (industry == 'packaged_water')
        (
          label: 'Can Route Manifest',
          icon: Icons.local_shipping_outlined,
          accent: AppColors.aquaPrimary,
          route: '/operations/driver-manifest',
        )
      else if (industry == 'bulk_water')
        (
          label: 'Tanker Driver Desk',
          icon: Icons.local_shipping_outlined,
          accent: AppColors.aquaPrimary,
          route: '/operations/tanker-dashboard',
        )
      else if (industry == 'cafe_bakery')
        (
          label: 'Open Touch POS',
          icon: Icons.point_of_sale_rounded,
          accent: AppColors.chaiPrimary,
          route: '/operations/cafe-pos',
        ),
      (
        label: 'Stock Audit',
        icon: Icons.inventory_2_outlined,
        accent: AppColors.rippleHoney,
        route: '/inventory/stock-count',
      ),
    ];

    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final pill = items[index];
          return Material(
            color: pill.accent.withValues(alpha: isDark ? 0.16 : 0.11),
            borderRadius: BorderRadius.circular(999),
            child: InkWell(
              onTap: () => context.push(pill.route),
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: pill.accent.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(pill.icon, size: 15, color: pill.accent),
                    const SizedBox(width: 6),
                    Text(
                      pill.label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: pill.accent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildBentoMetricGrid({
    required RippleSkin skin,
    required bool isDark,
    required bool isLoading,
    required num bankBalance,
    required num receivables,
    required num payables,
    required num profitValue,
    required num grossProfitValue,
    required num expensesValue,
    required double profitMarginPct,
    required String periodTag,
  }) {
    final isLoss = profitValue < 0;
    final cards = [
      _BentoMetricData(
        title: 'BANK BALANCES',
        value: isLoading ? '...' : _inrWhole.format(bankBalance),
        subtitle: 'Active Bank & UPI',
        badgeText: 'GL 1020',
        badgeColor: AppColors.rippleSky,
        onTap: () => context.push('/accounting/books'),
      ),
      _BentoMetricData(
        title: 'RECEIVABLES',
        value: isLoading ? '...' : _inrWhole.format(receivables),
        subtitle: 'Customer Dues',
        badgeText: receivables > 0 ? 'Due' : 'Clear',
        badgeColor:
            receivables > 0 ? AppColors.rippleCoral : AppColors.rippleMint,
        valueColor: receivables > 0 ? AppColors.rippleCoral : skin.ink,
        onTap: () => context.push('/accounting/collect'),
      ),
      _BentoMetricData(
        title: 'PAYABLES',
        value: isLoading ? '...' : _inrWhole.format(payables),
        subtitle: 'Supplier Dues',
        badgeText: 'GL 2010',
        badgeColor: AppColors.rippleHoney,
        onTap: () => context.push('/purchases'),
      ),
      _BentoMetricData(
        title: 'PROFIT ($periodTag)',
        value: isLoading ? '...' : _inrWhole.format(profitValue),
        subtitle: 'Gross ${_inrCompact.format(grossProfitValue)} − Exp ${_inrCompact.format(expensesValue)}',
        badgeText: '${profitMarginPct.toStringAsFixed(0)}%',
        badgeColor: isLoss ? AppColors.rippleCoral : AppColors.rippleMint,
        valueColor: isLoss ? AppColors.rippleCoral : AppColors.rippleMint,
        onTap: () => context.push('/accounting/books'),
      ),
    ];

    return Builder(
      builder: (context) {
        final isWide = MediaQuery.sizeOf(context).width >= 720;
        if (isWide) {
          return Row(
            children: [
              for (int i = 0; i < cards.length; i++) ...[
                Expanded(child: _buildBentoCard(skin, cards[i])),
                if (i < cards.length - 1) const SizedBox(width: 10),
              ],
            ],
          );
        }
        return Column(
          children: [
            Row(
              children: [
                Expanded(child: _buildBentoCard(skin, cards[0])),
                const SizedBox(width: 10),
                Expanded(child: _buildBentoCard(skin, cards[1])),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _buildBentoCard(skin, cards[2])),
                const SizedBox(width: 10),
                Expanded(child: _buildBentoCard(skin, cards[3])),
              ],
            ),
          ],
        );
      },
    );
  }

  ({IconData icon, Color color}) _metricVisual(_BentoMetricData data) {
    final t = data.title.toUpperCase();
    if (t.contains('CASH')) {
      return (icon: Icons.account_balance_wallet_rounded, color: data.badgeColor);
    }
    if (t.contains('DUE') || t.contains('RECEIVABLE') || t.contains('CREDIT')) {
      return (icon: Icons.request_quote_rounded, color: data.badgeColor);
    }
    if (t.contains('CAN') || t.contains('WATER') || t.contains('TANK')) {
      return (icon: Icons.water_drop_rounded, color: data.badgeColor);
    }
    if (t.contains('PROFIT') || t.contains('SALES') || t.contains('REV')) {
      return (icon: Icons.trending_up_rounded, color: data.badgeColor);
    }
    if (t.contains('EXPENSE')) {
      return (icon: Icons.receipt_long_rounded, color: data.badgeColor);
    }
    return (icon: Icons.analytics_rounded, color: data.badgeColor);
  }

  Widget _buildBentoCard(RippleSkin skin, _BentoMetricData data) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final visual = _metricVisual(data);
    final accent = visual.color;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            Color.alphaBlend(
              accent.withValues(alpha: isDark ? 0.11 : 0.05),
              skin.surface,
            ),
            skin.surface,
          ],
        ),
        borderRadius: BorderRadius.circular(skin.cardRadius),
        border: Border.all(
          color: accent.withValues(alpha: isDark ? 0.28 : 0.18),
        ),
        boxShadow: [
          BoxShadow(
            color: (isDark ? Colors.black : accent)
                .withValues(alpha: isDark ? 0.16 : 0.045),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(skin.cardRadius),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: data.onTap,
            borderRadius: BorderRadius.circular(skin.cardRadius),
            child: Stack(
              children: [
                PositionedDirectional(
                  end: -8,
                  bottom: -8,
                  child: ExcludeSemantics(
                    child: Icon(
                      visual.icon,
                      size: 52,
                      color: accent.withValues(alpha: isDark ? 0.065 : 0.045),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(13),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          RippleIconBadge(
                            icon: visual.icon,
                            accentColor: accent,
                            size: 28,
                            iconSize: 15,
                            radius: 9,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              data.title,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.5,
                                color: skin.muted,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: data.badgeColor.withValues(alpha: 0.13),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              data.badgeText,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: isDark
                                    ? Color.lerp(data.badgeColor, Colors.white, 0.22)!
                                    : data.badgeColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          data.value,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: data.valueColor ?? skin.ink,
                            letterSpacing: -0.4,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        data.subtitle,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: skin.muted,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSalesPerformanceSection({
    required RippleSkin skin,
    required bool isDark,
    required num salesAmount,
    required num salesToday,
    required int salesCount,
    required String salesPeriodLabel,
    required List<({String label, double amount})> salesTrend,
  }) {
    final periods = [
      (key: 'today', label: 'Today'),
      (key: 'this_week', label: '7D'),
      (key: 'this_month', label: 'Month'),
    ];

    final hasTrend = salesTrend.any((p) => p.amount > 0);
    final peakPoint = salesTrend.isNotEmpty
        ? salesTrend.reduce((a, b) => a.amount >= b.amount ? a : b)
        : (label: '', amount: 0.0);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.circular(skin.cardRadius),
        border: Border.all(color: skin.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sales Performance',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: skin.ink,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$salesPeriodLabel · Ledger pacing',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: skin.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: skin.surface2,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final p in periods)
                      GestureDetector(
                        onTap: () {
                          setState(() {
                            _salesPeriod = p.key;
                            _salesStartDate = null;
                            _salesEndDate = null;
                          });
                          _loadDashboardData();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: _salesPeriod == p.key
                                ? (isDark ? skin.primary : skin.surface)
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            p.label,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _salesPeriod == p.key
                                  ? (isDark ? Colors.white : skin.ink)
                                  : skin.muted,
                            ),
                          ),
                        ),
                      ),
                    IconButton(
                      onPressed: () => _pickCustomSalesDateRange(context),
                      icon: Icon(Icons.date_range_rounded,
                          size: 16, color: skin.primary),
                      tooltip: 'Custom Date Range',
                      visualDensity: VisualDensity.compact,
                      constraints:
                          const BoxConstraints(minWidth: 28, minHeight: 28),
                      padding: EdgeInsets.zero,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Total Invoiced',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: skin.muted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _inrWhole.format(salesAmount),
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: skin.ink,
                        letterSpacing: -0.5,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'Volume',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: skin.muted,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$salesCount bills · Today ${_inrCompact.format(salesToday)}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: skin.primary,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (hasTrend) ...[
            if (peakPoint.amount > 0)
              Center(
                child: Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.rippleLightInk,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Peak${peakPoint.label.isNotEmpty ? ' (${peakPoint.label})' : ''}: ${_inrWhole.format(peakPoint.amount)}',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            _InteractiveAreaLineChart(
              points: salesTrend,
              skin: skin,
              inrWhole: _inrWhole,
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (salesTrend.isNotEmpty)
                  Text(
                    salesTrend.first.label,
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: skin.muted),
                  ),
                if (salesTrend.length > 2)
                  Text(
                    salesTrend[salesTrend.length ~/ 2].label,
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: skin.muted),
                  ),
                if (salesTrend.isNotEmpty)
                  Text(
                    salesTrend.last.label,
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: skin.muted),
                  ),
              ],
            ),
          ] else
            Container(
              height: 92,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: skin.surface2.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                'No sales invoices recorded in this window yet.',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: skin.muted,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _pickCustomSalesDateRange(BuildContext context) async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now(),
    );
    if (range != null && mounted) {
      setState(() {
        _salesPeriod = 'custom';
        _salesStartDate = range.start;
        _salesEndDate = range.end;
      });
      _loadDashboardData();
    }
  }

  Widget _buildLiveFleetStrip({
    required RippleSkin skin,
    required bool isDark,
    required String industry,
  }) {
    final isBulk = industry == 'bulk_water';
    final rawUnits = isBulk
        ? (_fleetLiveSnapshot?['tankers'] as List<dynamic>? ?? const [])
        : (_fleetLiveSnapshot?['can_routes'] as List<dynamic>? ?? const []);

    final units = rawUnits.whereType<Map>().map((item) {
      final mapCopy = Map<String, dynamic>.from(item);
      if (isBulk) {
        final reg = (item['tanker_number'] ??
                item['vehicle_number'] ??
                item['name'] ??
                'Tanker')
            .toString();
        final cap = item['capacity_liters'] != null
            ? '${((item['capacity_liters'] as num) / 1000).toStringAsFixed(0)} KL Tanker'
            : (item['driver_name']?.toString() ?? 'Bulk Water Unit');
        final rawSpeed = item['current_speed'] ?? item['speed_kmh'];
        final speed = rawSpeed != null
            ? '$rawSpeed km/h'
            : (item['latitude'] != null ? 'GPS Active' : 'Telemetry Pending');
        final status =
            (item['status'] ?? 'ACTIVE').toString().toUpperCase();
        return (
          raw: mapCopy,
          title: reg,
          subtitle: cap,
          status: status,
          metricLabel: 'LIVE SPEED',
          metricValue: speed,
        );
      }
      final routeName = (item['route_name'] ??
              item['vehicle_no'] ??
              item['vehicle_number'] ??
              'Delivery Route')
          .toString();
      final driverName = (item['driver_name'] ??
              item['vehicle_no'] ??
              item['vehicle_number'] ??
              'Active Beat')
          .toString();
      final rawSpeed = item['current_speed'] ?? item['speed_kmh'];
      final speed = rawSpeed != null
          ? '$rawSpeed km/h'
          : (item['latitude'] != null ? 'GPS Active' : 'Route Ready');
      return (
        raw: mapCopy,
        title: routeName,
        subtitle: driverName,
        status: 'ACTIVE BEAT',
        metricLabel: 'ROUTE STATUS',
        metricValue: speed,
      );
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Live Fleet Strip',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: skin.ink,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.rippleMint.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '${units.length} ACTIVE',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: AppColors.rippleMint,
                ),
              ),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: () => context.push('/fleet/gps?mode=$industry'),
              icon: Icon(Icons.radar_rounded, size: 16, color: skin.primary),
              label: Text(
                'Open Radar',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: skin.primary),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (units.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: skin.surface,
              borderRadius: BorderRadius.circular(skin.cardRadius),
              border: Border.all(color: skin.hairline),
            ),
            child: Row(
              children: [
                Icon(Icons.local_shipping_outlined,
                    size: 20, color: skin.muted),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'No active fleet telemetry units reported by server for this company.',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: skin.muted,
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          SizedBox(
            height: 142,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: units.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final u = units[index];
                return InkWell(
                  borderRadius: BorderRadius.circular(skin.cardRadius),
                  onTap: () => _openOwnerDriverDetails(u.raw, isBulk),
                  child: Container(
                    width: 248,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: skin.surface,
                      borderRadius: BorderRadius.circular(skin.cardRadius),
                      border: Border.all(color: skin.hairline),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                u.title,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: skin.ink,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: AppColors.rippleMint.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                u.status,
                                style: const TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.rippleMint,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          u.subtitle,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: skin.muted,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const Spacer(),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    u.metricLabel,
                                    style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                      color: skin.muted,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                  Text(
                                    u.metricValue,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: skin.ink,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                            FilledButton(
                              onPressed: () =>
                                  context.push('/fleet/gps?mode=$industry'),
                              style: FilledButton.styleFrom(
                                backgroundColor: isDark
                                    ? skin.primary
                                    : AppColors.rippleLightInk,
                                foregroundColor: Colors.white,
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 8),
                                minimumSize: const Size(0, 34),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: const Text(
                                'Track / Nav',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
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

  Future<void> _fetchDriverSettlements(String period, {DateTime? start, DateTime? end}) async {
    setState(() {
      _settlementPeriod = period;
      _settlementStartDate = start;
      _settlementEndDate = end;
      _loadingSettlements = true;
    });

    final client = ref.read(apiClientProvider);
    final query = <String, dynamic>{'period': period};
    if (period == 'custom' && start != null) {
      final df = DateFormat('yyyy-MM-dd').format(start);
      final dt = DateFormat('yyyy-MM-dd').format(end ?? start);
      query['date_from'] = df;
      query['date_to'] = dt;
      query['start_date'] = df;
      query['end_date'] = dt;
    }

    final res = await client.get<Map<String, dynamic>>(
      ApiEndpoints.driverSettlements,
      queryParameters: query,
      fromJson: (raw) {
        if (raw is Map && raw['data'] is Map) {
          return Map<String, dynamic>.from(raw['data'] as Map);
        }
        return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      },
    );

    if (!mounted) return;
    setState(() {
      _loadingSettlements = false;
      if (res.isSuccess && res.dataOrNull != null) {
        _settlementsPayload = res.dataOrNull;
      }
    });
  }

  Future<void> _pickSettlementDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 1),
      initialDateRange: _settlementStartDate != null && _settlementEndDate != null
          ? DateTimeRange(start: _settlementStartDate!, end: _settlementEndDate!)
          : DateTimeRange(start: now.subtract(const Duration(days: 6)), end: now),
    );
    if (picked != null && mounted) {
      await _fetchDriverSettlements('custom', start: picked.start, end: picked.end);
    }
  }

  Widget _buildDriverSettlementsCard({
    required RippleSkin skin,
    required bool isDark,
  }) {
    final payload = _settlementsPayload ??
        (_financials?['driver_settlements'] is Map
            ? Map<String, dynamic>.from(_financials!['driver_settlements'] as Map)
            : const <String, dynamic>{});
    final summary = payload['summary'] is Map
        ? Map<String, dynamic>.from(payload['summary'] as Map)
        : const <String, dynamic>{};
    final rangeMap = payload['range'] is Map
        ? Map<String, dynamic>.from(payload['range'] as Map)
        : const <String, dynamic>{};
    final activities = (payload['activities'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    final totalSurrendered = _numVal(summary['total_surrendered']);
    final pendingCash = _numVal(summary['total_pending_cash']);
    final settlementCount = int.tryParse((summary['settlement_count'] ?? 0).toString()) ?? 0;
    final quickCount = int.tryParse((summary['quick_count'] ?? 0).toString()) ?? 0;
    final manualCount = int.tryParse((summary['manual_count'] ?? 0).toString()) ?? 0;
    final rangeLabel = (rangeMap['label'] ?? 'Today').toString();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.circular(skin.cardRadius),
        border: Border.all(color: skin.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: skin.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.payments_outlined, color: skin.primary, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Driver Cash Settlements',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: skin.ink,
                      ),
                    ),
                    Text(
                      '$rangeLabel · $settlementCount settlements ($quickCount quick / $manualCount manual)',
                      style: TextStyle(fontSize: 11, color: skin.muted),
                    ),
                  ],
                ),
              ),
              if (_loadingSettlements)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final opt in const [
                  ('today', 'Today'),
                  ('yesterday', 'Yesterday'),
                  ('7d', '7D'),
                  ('this_month', 'Month'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(opt.$2, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                      selected: _settlementPeriod == opt.$1,
                      onSelected: (_) => _fetchDriverSettlements(opt.$1),
                    ),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.date_range_rounded, size: 14),
                  label: Text(
                    _settlementPeriod == 'custom' && _settlementStartDate != null
                        ? '${DateFormat('dd MMM').format(_settlementStartDate!)} - ${DateFormat('dd MMM').format(_settlementEndDate ?? _settlementStartDate!)}'
                        : 'Custom Range',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                  onPressed: _pickSettlementDateRange,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.success.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('SURRENDERED', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: skin.muted)),
                      const SizedBox(height: 2),
                      Text(
                        '₹${totalSurrendered.toStringAsFixed(0)}',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.success),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: (pendingCash > 0 ? AppColors.warning : AppColors.success).withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('PENDING HAND', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: skin.muted)),
                      const SizedBox(height: 2),
                      Text(
                        '₹${pendingCash.toStringAsFixed(0)}',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: pendingCash > 0 ? AppColors.warning : AppColors.success,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (activities.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'No driver settlements recorded in this date range.',
                style: TextStyle(fontSize: 12, color: skin.muted),
              ),
            )
          else
            Column(
              children: activities.take(6).map((a) {
                final cash = _numVal(a['cash_surrendered']);
                final variance = _numVal(a['variance_amount']);
                final isQuick = (a['surrender_mode'] ?? 'manual').toString() == 'quick_full';
                final hasShortage = variance < -0.5;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    (a['driver_name'] ?? 'Driver').toString(),
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: skin.ink),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: (isQuick ? AppColors.rippleMint : skin.primary).withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    isQuick ? 'QUICK' : 'MANUAL',
                                    style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                      color: isQuick ? AppColors.rippleMint : skin.primary,
                                    ),
                                  ),
                                ),
                                if (hasShortage) ...[
                                  const SizedBox(width: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: AppColors.danger.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      'SHORT ₹${variance.abs().toStringAsFixed(0)}',
                                      style: const TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.danger,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            Text(
                              '${a['vehicle_no'] ?? ''} · ${a['date'] ?? ''} ${a['time'] ?? ''}',
                              style: TextStyle(fontSize: 11, color: skin.muted),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '₹${cash.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: AppColors.success,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  Future<void> _fetchAttendanceSummary(DateTime date) async {
    final dateStr = DateFormat('yyyy-MM-dd').format(date);
    setState(() {
      _attendanceDate = dateStr;
      _loadingAttendance = true;
    });
    final res = await ref.read(apiClientProvider).get<Map<String, dynamic>>(
      ApiEndpoints.attendanceDailySummary,
      queryParameters: {'date': dateStr},
      fromJson: (raw) {
        if (raw is Map && raw['data'] is Map) {
          return Map<String, dynamic>.from(raw['data'] as Map);
        }
        return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      },
    );
    if (!mounted) return;
    setState(() {
      _loadingAttendance = false;
      if (res.isSuccess && res.dataOrNull != null) {
        _attendanceSummaryPayload = res.dataOrNull;
      }
    });
  }

  Widget _buildAttendanceOverviewCard({required RippleSkin skin}) {
    final payload = _attendanceSummaryPayload ??
        (_financials?['attendance_today'] is Map
            ? Map<String, dynamic>.from(_financials!['attendance_today'] as Map)
            : const <String, dynamic>{});
    final counts = payload['counts'] is Map
        ? Map<String, dynamic>.from(payload['counts'] as Map)
        : const <String, dynamic>{};
    final totalStaff = int.tryParse((counts['total_staff'] ?? 0).toString()) ?? 0;
    final presentCount = int.tryParse((counts['present_count'] ?? 0).toString()) ?? 0;
    final lateCount = int.tryParse((counts['late_count'] ?? 0).toString()) ?? 0;
    final leaveCount = int.tryParse((counts['on_leave_count'] ?? 0).toString()) ?? 0;
    final absentCount = int.tryParse((counts['absent_count'] ?? 0).toString()) ?? 0;

    List<Map<String, dynamic>> bucketList(String key) =>
        (payload[key] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();

    final lateList = bucketList('late');
    final leaveList = bucketList('on_leave');
    final presentList = bucketList('present');
    final absentList = bucketList('absent');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.circular(skin.cardRadius),
        border: Border.all(color: skin.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.success.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.groups_rounded, color: AppColors.success, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Staff Attendance Overview',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: skin.ink),
                    ),
                    Text(
                      '$_attendanceDate · $totalStaff total staff',
                      style: TextStyle(fontSize: 11, color: skin.muted),
                    ),
                  ],
                ),
              ),
              if (_loadingAttendance)
                const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              else
                IconButton(
                  tooltip: 'Pick Date',
                  icon: const Icon(Icons.calendar_today_rounded, size: 17),
                  onPressed: () async {
                    final now = DateTime.now();
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: DateTime.tryParse(_attendanceDate) ?? now,
                      firstDate: DateTime(now.year - 1),
                      lastDate: now.add(const Duration(days: 7)),
                    );
                    if (picked != null && mounted) {
                      await _fetchAttendanceSummary(picked);
                    }
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _attCountBox('Present', presentCount, AppColors.success, skin),
              const SizedBox(width: 6),
              _attCountBox('Late', lateCount, AppColors.warning, skin),
              const SizedBox(width: 6),
              _attCountBox('Leave', leaveCount, AppColors.info, skin),
              const SizedBox(width: 6),
              _attCountBox('Absent', absentCount, AppColors.danger, skin),
            ],
          ),
          if (presentList.isNotEmpty || lateList.isNotEmpty || leaveList.isNotEmpty || absentList.isNotEmpty) ...[
            const SizedBox(height: 10),
            if (presentList.isNotEmpty)
              _attBucketNames('Present: ', presentList.map((e) => (e['name'] ?? '').toString()).toList(), AppColors.success, skin),
            if (lateList.isNotEmpty)
              _attBucketNames('Late: ', lateList.map((e) => (e['name'] ?? '').toString()).toList(), AppColors.warning, skin),
            if (leaveList.isNotEmpty)
              _attBucketNames('On Leave: ', leaveList.map((e) => '${e['name'] ?? ''} (${e['leave_type'] ?? 'Leave'})').toList(), AppColors.info, skin),
            if (absentList.isNotEmpty)
              _attBucketNames('Absent: ', absentList.map((e) => (e['name'] ?? '').toString()).toList(), AppColors.danger, skin),
          ],
        ],
      ),
    );
  }

  Widget _attCountBox(String label, int count, Color color, RippleSkin skin) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Text(
              '$count',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: color),
            ),
            Text(
              label,
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: skin.muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _attBucketNames(String prefix, List<String> names, Color color, RippleSkin skin) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: RichText(
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        text: TextSpan(
          children: [
            TextSpan(
              text: prefix,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: color),
            ),
            TextSpan(
              text: names.join(', '),
              style: TextStyle(fontSize: 11.5, color: skin.ink),
            ),
          ],
        ),
      ),
    );
  }

  void _fitOwnerMapBounds(
    List<Map<String, dynamic>> customers,
    List<Map<String, dynamic>> vehicles,
  ) {
    if (!_ownerMapReady || !mounted) return;
    final points = <LatLng>[];
    for (final c in customers) {
      final lat = _parseCoord(c['latitude']);
      final lng = _parseCoord(c['longitude']);
      if (lat != null && lng != null) points.add(LatLng(lat, lng));
    }
    for (final v in vehicles) {
      final lat = _parseCoord(v['latitude']);
      final lng = _parseCoord(v['longitude']);
      if (lat != null && lng != null) points.add(LatLng(lat, lng));
    }
    if (points.isEmpty) {
      _ownerMapController.move(const LatLng(9.9252, 78.1198), 12.6);
      return;
    }
    if (points.length == 1) {
      _ownerMapController.move(points.first, 14.8);
      return;
    }
    final bounds = LatLngBounds.fromPoints(points);
    _ownerMapController.fitCamera(
      CameraFit.bounds(
        bounds: bounds,
        padding: const EdgeInsets.fromLTRB(36, 44, 36, 36),
      ),
    );
  }

  void _focusOwnerMapOnPoint(LatLng target, {double zoom = 15.2}) {
    if (!_ownerMapReady || !mounted) return;
    _ownerMapController.move(target, zoom);
  }

  String _ownerVehicleKeyOf(Map<String, dynamic> v, bool isBulk) {
    return '${isBulk ? 'tanker' : 'route'}_${v['id'] ?? v['vehicle_number'] ?? v['vehicle_no'] ?? v['route_name'] ?? ''}';
  }

  Map<String, dynamic>? _findOwnerSelectedCustomer(
    List<Map<String, dynamic>> customers,
  ) {
    if (_ownerSelectedCustomerId == null) return null;
    for (final c in customers) {
      final cid = int.tryParse(c['id']?.toString() ?? '') ?? -1;
      if (cid == _ownerSelectedCustomerId) return c;
    }
    return null;
  }

  Map<String, dynamic>? _findOwnerSelectedVehicle(
    List<Map<String, dynamic>> vehicles,
    bool isBulk,
  ) {
    if (_ownerSelectedVehicleKey == null) return null;
    for (final v in vehicles) {
      if (_ownerVehicleKeyOf(v, isBulk) == _ownerSelectedVehicleKey) return v;
    }
    return null;
  }

  void _onOwnerCustomerPinTapped(Map<String, dynamic> customer) {
    final cid = int.tryParse(customer['id']?.toString() ?? '') ?? 0;
    final lat = _parseCoord(customer['latitude']);
    final lng = _parseCoord(customer['longitude']);
    setState(() {
      _ownerSelectedCustomerId = cid;
      _ownerSelectedVehicleKey = null;
    });
    if (lat != null && lng != null) {
      _focusOwnerMapOnPoint(LatLng(lat + 0.0022, lng), zoom: 15.0);
    }
  }

  void _onOwnerVehiclePinTapped(Map<String, dynamic> vehicle, bool isBulk) {
    final lat = _parseCoord(vehicle['latitude']);
    final lng = _parseCoord(vehicle['longitude']);
    setState(() {
      _ownerSelectedVehicleKey = _ownerVehicleKeyOf(vehicle, isBulk);
      _ownerSelectedCustomerId = null;
    });
    if (lat != null && lng != null) {
      _focusOwnerMapOnPoint(LatLng(lat + 0.0022, lng), zoom: 15.0);
    }
  }

  void _openOwnerDriverDetails(Map<String, dynamic> vehicle, bool isBulk) {
    final lat = _parseCoord(vehicle['latitude']);
    final lng = _parseCoord(vehicle['longitude']);
    if (lat != null && lng != null) {
      _focusOwnerMapOnPoint(LatLng(lat, lng));
    }
    showDriverFullDetailsSheet(
      context,
      ref: ref,
      vehicle: vehicle,
      isTanker: isBulk,
      onCenterOnMap: (lat != null && lng != null)
          ? () => _focusOwnerMapOnPoint(LatLng(lat, lng))
          : null,
    );
  }

  void _openOwnerCustomerDetails(
    Map<String, dynamic> customer,
    String industry,
  ) {
    showCustomerFullDetailsSheet(
      context,
      ref: ref,
      customer: customer,
      isPackagedWater: industry == 'packaged_water',
    );
  }

  Widget _buildOwnerWaterGpsCommandSection({
    required RippleSkin skin,
    required bool isDark,
    required String industry,
  }) {
    final isBulk = industry == 'bulk_water';
    final vehicles = _extractFleetVehicles(_fleetLiveSnapshot, isBulk);
    final allCustomers = _extractFleetCustomers(_fleetLiveSnapshot);

    final paidCustomers =
        allCustomers.where((c) => _customerPaymentStatus(c) == 'paid').toList();
    final dueCustomers =
        allCustomers.where((c) => _customerPaymentStatus(c) != 'paid').toList();
    final overdueCustomers = allCustomers
        .where((c) => _customerPaymentStatus(c) == 'overdue')
        .toList();

    final totalPaid =
        allCustomers.fold<double>(0, (s, c) => s + _numVal(c['total_paid']));
    final totalDue =
        allCustomers.fold<double>(0, (s, c) => s + _numVal(c['due_amount']));
    final totalOverdue = allCustomers.fold<double>(
      0,
      (s, c) => s + _numVal(c['overdue_amount']),
    );

    final visibleCustomers = switch (_ownerMapFilter) {
      'drivers' => const <Map<String, dynamic>>[],
      'paid' => paidCustomers,
      'due' => dueCustomers,
      'overdue' => overdueCustomers,
      _ => allCustomers,
    };

    final selectedOwnerCustomer = _findOwnerSelectedCustomer(visibleCustomers);
    final selectedOwnerVehicle = _findOwnerSelectedVehicle(vehicles, isBulk);

    final filters = [
      (key: 'all', label: 'All (${vehicles.length + allCustomers.length})', color: skin.primary),
      (key: 'drivers', label: 'Drivers Only (${vehicles.length})', color: AppColors.rippleSky),
      (key: 'due', label: 'Due (${dueCustomers.length})', color: AppColors.warning),
      (key: 'overdue', label: 'Overdue (${overdueCustomers.length})', color: AppColors.danger),
      (key: 'paid', label: 'Paid (${paidCustomers.length})', color: AppColors.success),
    ];

    return Container(
      key: const ValueKey('owner_water_gps_command_section'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.circular(skin.heroRadius),
        border: Border.all(
          color: AppColors.rippleSky.withValues(alpha: isDark ? 0.35 : 0.25),
        ),
        boxShadow: [
          BoxShadow(
            color: (isDark ? Colors.black : AppColors.rippleSky)
                .withValues(alpha: isDark ? 0.22 : 0.06),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Header Row
          Row(
            children: [
              const RippleIconBadge(
                icon: Icons.radar_rounded,
                accentColor: AppColors.rippleSky,
                size: 38,
                iconSize: 20,
                radius: 12,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isBulk
                          ? 'Owner Live GPS: Bulk Tankers & Customer Map'
                          : 'Owner Live GPS: Delivery Boys & Customer Map',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: skin.ink,
                        letterSpacing: -0.2,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Live driver locations & customer Paid / Due / Overdue status',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: skin.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: () => context.push('/fleet/gps?mode=$industry'),
                style: FilledButton.styleFrom(
                  backgroundColor: skin.primary,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  minimumSize: const Size(0, 34),
                  shape: const StadiumBorder(),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.open_in_full_rounded, size: 14),
                label: const Text(
                  'Full Screen Map',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // 2. Owner KPI Summary Pills
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _OwnerKpiChip(
                  label: isBulk ? 'Tankers Live' : 'Drivers Live',
                  value: '${vehicles.length}',
                  color: AppColors.rippleSky,
                  onTap: () => setState(() => _ownerMapFilter = 'drivers'),
                ),
                const SizedBox(width: 8),
                _OwnerKpiChip(
                  label: 'Paid (${paidCustomers.length})',
                  value: _inrCompact.format(totalPaid),
                  color: AppColors.success,
                  onTap: () => setState(() => _ownerMapFilter = 'paid'),
                ),
                const SizedBox(width: 8),
                _OwnerKpiChip(
                  label: 'Due (${dueCustomers.length})',
                  value: _inrCompact.format(totalDue),
                  color: AppColors.warning,
                  onTap: () => setState(() => _ownerMapFilter = 'due'),
                ),
                const SizedBox(width: 8),
                _OwnerKpiChip(
                  label: 'Overdue (${overdueCustomers.length})',
                  value: _inrCompact.format(totalOverdue),
                  color: AppColors.danger,
                  onTap: () => setState(() => _ownerMapFilter = 'overdue'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // 3. Interactive Filter Chips
          SizedBox(
            height: 32,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: filters.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final f = filters[index];
                final selected = _ownerMapFilter == f.key;
                return GestureDetector(
                  onTap: () => setState(() => _ownerMapFilter = f.key),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? f.color
                          : skin.surface2.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: selected ? f.color : skin.hairline,
                      ),
                    ),
                    child: Text(
                      f.label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: selected ? Colors.white : skin.ink,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),

          // 4. Embedded Live Interactive FlutterMap
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              height: 300,
              width: double.infinity,
              child: Stack(
                children: [
                  FlutterMap(
                    mapController: _ownerMapController,
                    options: MapOptions(
                      initialCenter: const LatLng(9.9252, 78.1198),
                      initialZoom: 12.6,
                      onMapReady: () {
                        if (!mounted) return;
                        _ownerMapReady = true;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) {
                            _fitOwnerMapBounds(visibleCustomers, vehicles);
                          }
                        });
                      },
                      onTap: (_, __) {
                        if (_ownerSelectedCustomerId != null ||
                            _ownerSelectedVehicleKey != null) {
                          setState(() {
                            _ownerSelectedCustomerId = null;
                            _ownerSelectedVehicleKey = null;
                          });
                        }
                      },
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName:
                            'com.dkenterprises.dk_track_mobile',
                        tileProvider: _buildSafeTileProvider(),
                      ),
                      if (visibleCustomers.isNotEmpty)
                        CircleLayer(
                          circles: [
                            for (final c in visibleCustomers)
                              if (_parseCoord(c['latitude']) != null &&
                                  _parseCoord(c['longitude']) != null)
                                CircleMarker(
                                  point: LatLng(
                                    _parseCoord(c['latitude'])!,
                                    _parseCoord(c['longitude'])!,
                                  ),
                                  radius: _numVal(c['geofence_radius']) > 0
                                      ? _numVal(c['geofence_radius'])
                                      : 150,
                                  useRadiusInMeter: true,
                                  color: _colorForPaymentStatus(
                                    _customerPaymentStatus(c),
                                  ).withValues(alpha: 0.12),
                                  borderColor: _colorForPaymentStatus(
                                    _customerPaymentStatus(c),
                                  ).withValues(alpha: 0.55),
                                  borderStrokeWidth: 1.5,
                                ),
                          ],
                        ),
                      MarkerLayer(
                        markers: [
                          for (final c in visibleCustomers)
                            if (_parseCoord(c['latitude']) != null &&
                                _parseCoord(c['longitude']) != null)
                              Marker(
                                point: LatLng(
                                  _parseCoord(c['latitude'])!,
                                  _parseCoord(c['longitude'])!,
                                ),
                                width: 146,
                                height: 54,
                                alignment: Alignment.bottomCenter,
                                child: GestureDetector(
                                  onTap: () => _onOwnerCustomerPinTapped(c),
                                  child: CompactCustomerMapPin(
                                    name: c['name']?.toString() ?? 'Customer',
                                    paidAmount: _numVal(c['total_paid']),
                                    dueAmount: _numVal(c['due_amount']),
                                    status: _customerPaymentStatus(c),
                                    isSelected: _ownerSelectedCustomerId ==
                                        (int.tryParse(c['id']?.toString() ?? '') ??
                                            -1),
                                    compactFormatter: _inrCompact,
                                  ),
                                ),
                              ),
                          for (final v in vehicles)
                            if (_parseCoord(v['latitude']) != null &&
                                _parseCoord(v['longitude']) != null)
                              Marker(
                                point: LatLng(
                                  _parseCoord(v['latitude'])!,
                                  _parseCoord(v['longitude'])!,
                                ),
                                width: 176,
                                height: 50,
                                alignment: Alignment.center,
                                child: GestureDetector(
                                  onTap: () =>
                                      _onOwnerVehiclePinTapped(v, isBulk),
                                  child: _OwnerDriverMapPin(
                                    driverName: (v['driver_name'] ??
                                            v['assigned_driver'] ??
                                            'Driver')
                                        .toString(),
                                    vehicleNo: (v['vehicle_number'] ??
                                            v['vehicle_no'] ??
                                            v['tanker_number'] ??
                                            v['route_name'] ??
                                            'Unit')
                                        .toString()
                                        .split(' ')
                                        .first,
                                    speedKmh: _numVal(
                                      v['current_speed'] ?? v['speed_kmh'],
                                    ),
                                    isTanker: isBulk,
                                  ),
                                ),
                              ),
                        ],
                      ),
                    ],
                  ),
                  if (selectedOwnerCustomer != null ||
                      selectedOwnerVehicle != null)
                    Positioned(
                      top: 8,
                      left: 10,
                      right: 54,
                      child: Center(
                        child: selectedOwnerCustomer != null
                            ? CustomerMapCalloutBubble(
                                key: ValueKey(
                                  'customer_map_callout_bubble_${selectedOwnerCustomer['id']}',
                                ),
                                customer: selectedOwnerCustomer,
                                onClose: () => setState(
                                  () => _ownerSelectedCustomerId = null,
                                ),
                                onOpenFullDetails: () {
                                  final target = selectedOwnerCustomer;
                                  setState(
                                    () => _ownerSelectedCustomerId = null,
                                  );
                                  _openOwnerCustomerDetails(target, industry);
                                },
                              )
                            : DriverMapCalloutBubble(
                                key: const ValueKey(
                                  'driver_map_callout_bubble',
                                ),
                                vehicle: selectedOwnerVehicle!,
                                isTanker: isBulk,
                                onClose: () => setState(
                                  () => _ownerSelectedVehicleKey = null,
                                ),
                                onOpenFullDetails: () {
                                  final target = selectedOwnerVehicle;
                                  setState(
                                    () => _ownerSelectedVehicleKey = null,
                                  );
                                  _openOwnerDriverDetails(target, isBulk);
                                },
                              ),
                      ),
                    ),
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Column(
                      children: [
                        Material(
                          color: skin.surface.withValues(alpha: 0.94),
                          shape: const CircleBorder(),
                          elevation: 2,
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () =>
                                _fitOwnerMapBounds(visibleCustomers, vehicles),
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Icon(
                                Icons.fit_screen_rounded,
                                size: 18,
                                color: skin.primary,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Material(
                          color: skin.surface.withValues(alpha: 0.94),
                          shape: const CircleBorder(),
                          elevation: 2,
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () =>
                                context.push('/fleet/gps?mode=$industry'),
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Icon(
                                Icons.fullscreen_rounded,
                                size: 18,
                                color: skin.primary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_fleetLiveSnapshot == null ||
                      (vehicles.isEmpty && visibleCustomers.isEmpty))
                    Positioned(
                      left: 10,
                      right: 10,
                      bottom: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: skin.surface.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: skin.hairline),
                        ),
                        child: Text(
                          _isLoading
                              ? 'Syncing live GPS fleet & customer pins...'
                              : 'Waiting for GPS telemetry or pull to refresh',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: skin.muted,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          // 5. Active Drivers / Delivery Boys Locator Strip
          if (vehicles.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    isBulk
                        ? 'Active Tanker Drivers (${vehicles.length})'
                        : 'Active Delivery Boys (${vehicles.length})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: skin.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Tap driver for today timeline',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: skin.muted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 68,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: vehicles.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final v = vehicles[index];
                  final driverName =
                      (v['driver_name'] ?? v['assigned_driver'] ?? 'Driver')
                          .toString();
                  final vehicleNo = (v['vehicle_number'] ??
                          v['vehicle_no'] ??
                          v['tanker_number'] ??
                          v['route_name'] ??
                          'Unit')
                      .toString();
                  final speed =
                      _numVal(v['current_speed'] ?? v['speed_kmh']);

                  return Material(
                    color: skin.canvas,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _openOwnerDriverDetails(v, isBulk),
                      onLongPress: () => _openOwnerDriverDetails(v, isBulk),
                      child: Container(
                        width: 196,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: AppColors.rippleSky.withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 16,
                              backgroundColor:
                                  AppColors.rippleSky.withValues(alpha: 0.14),
                              child: Icon(
                                isBulk
                                    ? Icons.local_shipping_rounded
                                    : Icons.fire_truck_rounded,
                                size: 16,
                                color: AppColors.rippleSky,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    driverName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: skin.ink,
                                    ),
                                  ),
                                  Text(
                                    '$vehicleNo · ${speed.toStringAsFixed(0)} km/h',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.rippleSky,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _OwnerKpiChip extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final VoidCallback onTap;

  const _OwnerKpiChip({
    required this.label,
    required this.value,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              '$label: $value',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OwnerDriverMapPin extends StatelessWidget {
  final String driverName;
  final String vehicleNo;
  final double speedKmh;
  final bool isTanker;

  const _OwnerDriverMapPin({
    required this.driverName,
    required this.vehicleNo,
    required this.speedKmh,
    required this.isTanker,
  });

  @override
  Widget build(BuildContext context) {
    final bg = isTanker ? const Color(0xFF0369A1) : const Color(0xFF0EA5E9);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: [
          BoxShadow(
            color: bg.withValues(alpha: 0.38),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isTanker ? Icons.local_shipping_rounded : Icons.fire_truck_rounded,
            color: Colors.white,
            size: 14,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  driverName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '$vehicleNo · ${speedKmh.toStringAsFixed(0)} km/h',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 8.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BentoMetricData {
  final String title;
  final String value;
  final String subtitle;
  final String badgeText;
  final Color badgeColor;
  final Color? valueColor;
  final VoidCallback onTap;

  const _BentoMetricData({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.badgeText,
    required this.badgeColor,
    this.valueColor,
    required this.onTap,
  });
}

class _InteractiveAreaLineChart extends StatefulWidget {
  final List<({String label, double amount})> points;
  final RippleSkin skin;
  final NumberFormat inrWhole;

  const _InteractiveAreaLineChart({
    required this.points,
    required this.skin,
    required this.inrWhole,
  });

  @override
  State<_InteractiveAreaLineChart> createState() =>
      _InteractiveAreaLineChartState();
}

class _InteractiveAreaLineChartState extends State<_InteractiveAreaLineChart> {
  int? _selectedIdx;

  void _selectAt(double dx, double width) {
    if (widget.points.isEmpty || width <= 0) return;
    final idx = widget.points.length == 1
        ? 0
        : ((dx.clamp(0.0, width) / width) * (widget.points.length - 1))
            .round()
            .clamp(0, widget.points.length - 1);
    if (_selectedIdx != idx) {
      setState(() => _selectedIdx = idx);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeIdx = (_selectedIdx != null && _selectedIdx! < widget.points.length)
        ? _selectedIdx
        : null;
    final activePt = activeIdx != null ? widget.points[activeIdx] : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (activePt != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: widget.skin.ink,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '${activePt.label.isNotEmpty ? '${activePt.label}: ' : ''}${widget.inrWhole.format(activePt.amount)}',
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        SizedBox(
          height: 120,
          width: double.infinity,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _selectAt(d.localPosition.dx, w),
                onHorizontalDragUpdate: (d) => _selectAt(d.localPosition.dx, w),
                child: CustomPaint(
                  painter: _StitchAreaLinePainter(
                    values: widget.points.map((e) => e.amount).toList(),
                    lineColor: widget.skin.primary,
                    gridColor: widget.skin.hairline,
                    selectedIndex: activeIdx,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _StitchAreaLinePainter extends CustomPainter {
  final List<double> values;
  final Color lineColor;
  final Color gridColor;
  final int? selectedIndex;

  _StitchAreaLinePainter({
    required this.values,
    required this.lineColor,
    required this.gridColor,
    this.selectedIndex,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.width <= 0 || size.height <= 0) return;

    // 3 dashed horizontal grid lines
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final ratio in [0.15, 0.5, 0.85]) {
      final y = size.height * ratio;
      double x = 0;
      while (x < size.width) {
        canvas.drawLine(
          Offset(x, y),
          Offset(math.min(x + 5, size.width), y),
          gridPaint,
        );
        x += 9;
      }
    }

    final minVal = values.reduce(math.min);
    final maxVal = values.reduce(math.max);
    final range = (maxVal - minVal) <= 0 ? 1.0 : (maxVal - minVal);
    const padV = 12.0;
    final usableH = math.max(1.0, size.height - padV * 2);

    final points = <Offset>[];
    final divisor = values.length > 1 ? values.length - 1 : 1;
    for (int i = 0; i < values.length; i++) {
      final x = values.length == 1 ? size.width / 2 : (i / divisor) * size.width;
      final norm = (maxVal - minVal) <= 0 ? 0.5 : (values[i] - minVal) / range;
      final y = padV + usableH * (1 - norm);
      points.add(Offset(x, y));
    }

    final linePath = Path()..moveTo(points.first.dx, points.first.dy);
    for (int i = 0; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      final ctrlX = (p0.dx + p1.dx) / 2;
      linePath.cubicTo(ctrlX, p0.dy, ctrlX, p1.dy, p1.dx, p1.dy);
    }

    final fillPath = Path.from(linePath)
      ..lineTo(points.last.dx, size.height)
      ..lineTo(points.first.dx, size.height)
      ..close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          lineColor.withValues(alpha: 0.24),
          lineColor.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fillPath, fillPaint);

    final strokePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(linePath, strokePaint);

    final activeIdx = (selectedIndex != null && selectedIndex! < points.length)
        ? selectedIndex!
        : -1;
    if (activeIdx >= 0) {
      final selPt = points[activeIdx];
      canvas.drawLine(
        Offset(selPt.dx, 0),
        Offset(selPt.dx, size.height),
        Paint()
          ..color = lineColor.withValues(alpha: 0.45)
          ..strokeWidth = 1.4,
      );
      canvas.drawCircle(selPt, 6.5, Paint()..color = lineColor.withValues(alpha: 0.25));
      canvas.drawCircle(selPt, 4.5, Paint()..color = lineColor);
      canvas.drawCircle(selPt, 2.0, Paint()..color = Colors.white);
    } else {
      final peak = points.reduce((a, b) => a.dy <= b.dy ? a : b);
      canvas.drawCircle(peak, 5, Paint()..color = lineColor);
      canvas.drawCircle(
          peak,
          2.5,
          Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(covariant _StitchAreaLinePainter oldDelegate) {
    return oldDelegate.values != values ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.selectedIndex != selectedIndex;
  }
}
