import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/network/api_result.dart';
import '../../../core/providers.dart';
import '../../../core/services/thermal_printer_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/ui/pos_print_preview_sheet.dart';
import '../../../core/ui/ripple_components.dart';
import '../../auth/domain/auth_models.dart';
import '../../pos/domain/pos_layout_presets.dart';
import '../../pos/domain/pos_models.dart';
import '../../pos/presentation/pos_notifier.dart';

/// Stitch C-02..C-07: ERP-Connected Counter & Cafe POS Terminal.
///
/// Adapts dynamically across 10 business-oriented adaptive POS layouts and
/// supports 1-tap rush-hour instant thermal printing with separate settings.
class CafePosScreen extends ConsumerStatefulWidget {
  final ThermalPrinterService? printerService;

  const CafePosScreen({super.key, this.printerService});

  @override
  ConsumerState<CafePosScreen> createState() => _CafePosScreenState();
}

class _CafePosScreenState extends ConsumerState<CafePosScreen> {
  final _currency = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
  final _currencyExact = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
  final _searchController = TextEditingController();
  final _tabletDiscountController = TextEditingController(text: '0');
  final _tabletPackingController = TextEditingController(text: '0');
  String _tabletTenderMethod = 'Cash';
  PosOrderSummary? _lastCompletedOrder;
  bool _showKitchen = false;
  bool _showRushHour = true;
  bool _showRateSlabs = true;
  bool _compactBoxes = true;
  bool _showLayoutBar = true;
  bool _showCategories = true;
  bool _showCartPane = true;
  bool _collapseCartCharges = true;
  bool _retractToolbarBar = true;
  int _lastSyncedTabIndex = 0;
  PosLayoutPreset _layoutPreset = PosLayoutPreset.smartAuto;
  PosTicketSide _ticketSideOverride = PosTicketSide.auto;
  PosCategoryPlacement _categoryOverride = PosCategoryPlacement.auto;
  PosCardDensity _densityOverride = PosCardDensity.auto;
  Map<String, PosLayoutDimensions> _layoutDims = {};
  List<PosElementPref> _topElements = List<PosElementPref>.from(kDefaultPosTopElements);
  List<PosElementPref> _cartElements = List<PosElementPref>.from(kDefaultPosCartElements);
  PosColorTheme? _colorThemeOverride;
  final Map<int, String?> _catColorOverrides = {};
  final Map<int, String?> _prodColorOverrides = {};
  bool _savingPosColors = false;

  PosColorTheme _effectiveColorTheme(PosBootstrapData? b) {
    return _colorThemeOverride ?? PosColorTheme.fromJson(b?.posColors);
  }

  Color? _effectiveCategoryColor(PosCategory cat) {
    final hex = _catColorOverrides.containsKey(cat.id) ? _catColorOverrides[cat.id] : cat.colorHex;
    return PosColorTheme.parseHex(hex);
  }

  Color? _effectiveProductColor(PosProduct prod, PosBootstrapData? b) {
    final prodHex = _prodColorOverrides.containsKey(prod.id) ? _prodColorOverrides[prod.id] : prod.posColorHex;
    final parsedProd = PosColorTheme.parseHex(prodHex);
    if (parsedProd != null) return parsedProd;
    if (prod.categoryId != null && b != null) {
      for (final c in b.categories) {
        if (c.id == prod.categoryId) {
          final catClr = _effectiveCategoryColor(c);
          if (catClr != null) return catClr;
        }
      }
    }
    return PosColorTheme.parseHex(_effectiveColorTheme(b).cardAccent);
  }

  @override
  void initState() {
    super.initState();
    final prefs = ref.read(sharedPreferencesProvider);
    _showKitchen = prefs.getBool('pos_show_kitchen') ?? false;
    _showRushHour = prefs.getBool('pos_show_rush_hour') ?? true;
    _showRateSlabs = prefs.getBool('pos_show_rate_slabs') ?? true;
    _compactBoxes = prefs.getBool('pos_compact_boxes') ?? true;
    _showLayoutBar = prefs.getBool('pos_show_layout_bar') ?? true;
    _showCategories = prefs.getBool('pos_show_categories') ?? true;
    _showCartPane = prefs.getBool('pos_show_cart_pane') ?? true;
    _collapseCartCharges = prefs.getBool('pos_collapse_charges') ?? true;
    _retractToolbarBar = prefs.getBool('pos_retract_toolbar_bar') ?? true;
    _layoutPreset = PosLayoutPreset.fromId(prefs.getString('pos_layout_preset'));
    _ticketSideOverride = PosTicketSide.fromId(prefs.getString('pos_ticket_side'));
    _categoryOverride = PosCategoryPlacement.fromId(prefs.getString('pos_category_placement'));
    _densityOverride = PosCardDensity.fromId(prefs.getString('pos_card_density'));
    _loadCustomLayoutPrefs(prefs);
    Future.microtask(() {
      final st = ref.read(posNotifierProvider);
      final authState = ref.read(authNotifierProvider);
      final activeCompanyId = authState.activeCompany?.id;
      final activeBranchId = authState.activeBranch?.id;
      final mismatch = st.bootstrap == null ||
          (activeCompanyId != null && st.bootstrap!.companyId != activeCompanyId) ||
          (activeBranchId != null && st.bootstrap!.branchId != null && st.bootstrap!.branchId != activeBranchId);
      if (mismatch) {
        ref.read(posNotifierProvider.notifier).loadBootstrap(resetSelection: true);
      }
      if (!_showKitchen && st.kotFirstMode) {
        ref.read(posNotifierProvider.notifier).setKotFirstMode(false);
      }
    });
  }

  void _loadCustomLayoutPrefs(dynamic prefs) {
    try {
      final rawDims = prefs.getString('pos_layout_dims_v1') as String?;
      if (rawDims != null && rawDims.isNotEmpty) {
        final decoded = jsonDecode(rawDims);
        if (decoded is Map) {
          final parsed = <String, PosLayoutDimensions>{};
          decoded.forEach((k, v) {
            final key = k.toString();
            final preset = PosLayoutPreset.fromId(key);
            if (v is Map) {
              parsed[key] = PosLayoutDimensions.fromJson(
                Map<String, dynamic>.from(v),
                preset,
                compactBoxesLegacy: _compactBoxes,
              );
            }
          });
          _layoutDims = parsed;
        }
      }
      final rawTop = prefs.getString('pos_top_elements_v1') as String?;
      if (rawTop != null && rawTop.isNotEmpty) {
        final list = jsonDecode(rawTop);
        if (list is List) {
          _topElements = mergePosElementPrefs(list, kDefaultPosTopElements);
        }
      }
      final rawCart = prefs.getString('pos_cart_elements_v1') as String?;
      if (rawCart != null && rawCart.isNotEmpty) {
        final list = jsonDecode(rawCart);
        if (list is List) {
          _cartElements = mergePosElementPrefs(list, kDefaultPosCartElements);
        }
      }
    } catch (_) {
      // Fall back cleanly to defaults if stored JSON is malformed
    }
  }

  PosLayoutDimensions _dimsForPreset(PosLayoutPreset resolvedPreset) {
    return _layoutDims[resolvedPreset.id] ??
        PosLayoutDimensions.defaultsFor(resolvedPreset, compactBoxesLegacy: _compactBoxes);
  }

  PosLayoutPreset _currentResolvedPreset(BuildContext ctx) {
    final size = MediaQuery.sizeOf(ctx);
    return resolveEffectivePosLayout(
      viewportSize: size,
      preset: _layoutPreset,
      ticketSideOverride: _ticketSideOverride,
      categoryOverride: _categoryOverride,
      densityOverride: _densityOverride,
      compactBoxesLegacy: _compactBoxes,
    ).resolvedPreset;
  }

  Future<void> _saveDimsForPreset(PosLayoutPreset preset, PosLayoutDimensions dims) async {
    setState(() {
      _layoutDims = {
        ..._layoutDims,
        preset.id: dims,
      };
    });
    final prefs = ref.read(sharedPreferencesProvider);
    final encoded = jsonEncode(_layoutDims.map((k, v) => MapEntry(k, v.toJson())));
    await prefs.setString('pos_layout_dims_v1', encoded);
  }

  Future<void> _resetDimsForPreset(PosLayoutPreset preset) async {
    setState(() {
      final copy = Map<String, PosLayoutDimensions>.from(_layoutDims);
      copy.remove(preset.id);
      _layoutDims = copy;
    });
    final prefs = ref.read(sharedPreferencesProvider);
    final encoded = jsonEncode(_layoutDims.map((k, v) => MapEntry(k, v.toJson())));
    await prefs.setString('pos_layout_dims_v1', encoded);
  }

  Future<void> _saveTopElements(List<PosElementPref> next) async {
    setState(() => _topElements = next);
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setString('pos_top_elements_v1', jsonEncode(next.map((e) => e.toJson()).toList()));
  }

  Future<void> _saveCartElements(List<PosElementPref> next) async {
    setState(() => _cartElements = next);
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setString('pos_cart_elements_v1', jsonEncode(next.map((e) => e.toJson()).toList()));
  }

  bool _isTopElementVisible(String id) {
    for (final e in _topElements) {
      if (e.id == id) return e.visible;
    }
    return true;
  }

  bool _isCartElementVisible(String id) {
    for (final e in _cartElements) {
      if (e.id == id) return e.visible;
    }
    return true;
  }

  Future<void> _updatePosPref(String key, bool value) async {
    final prefs = ref.read(sharedPreferencesProvider);
    await prefs.setBool(key, value);
  }

  Future<void> _saveLayoutSelection({
    PosLayoutPreset? preset,
    PosTicketSide? ticketSide,
    PosCategoryPlacement? category,
    PosCardDensity? density,
  }) async {
    final prefs = ref.read(sharedPreferencesProvider);
    setState(() {
      if (preset != null) {
        _layoutPreset = preset;
        // Selecting a preset resets manual overrides to Auto unless caller supplied explicit override
        if (ticketSide == null) _ticketSideOverride = PosTicketSide.auto;
        if (category == null) _categoryOverride = PosCategoryPlacement.auto;
        if (density == null) _densityOverride = PosCardDensity.auto;
      }
      if (ticketSide != null) _ticketSideOverride = ticketSide;
      if (category != null) _categoryOverride = category;
      if (density != null) _densityOverride = density;
    });
    await prefs.setString('pos_layout_preset', _layoutPreset.id);
    await prefs.setString('pos_ticket_side', _ticketSideOverride.id);
    await prefs.setString('pos_category_placement', _categoryOverride.id);
    await prefs.setString('pos_card_density', _densityOverride.id);
  }

  Future<void> _showLayoutStudioSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final skin = RippleSkin.of(ctx);
          final size = MediaQuery.sizeOf(ctx);
          final effective = resolveEffectivePosLayout(
            viewportSize: size,
            preset: _layoutPreset,
            ticketSideOverride: _ticketSideOverride,
            categoryOverride: _categoryOverride,
            densityOverride: _densityOverride,
            compactBoxesLegacy: _compactBoxes,
          );
          final profile = effective.displayProfile;
          final cols = size.width >= 680 ? 2 : 1;

          return Material(
            color: skin.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(skin.heroRadius)),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: size.height * 0.88),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 14, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('POS Adaptive Layout Studio (10)', style: AppTypography.title.copyWith(color: skin.ink)),
                              const SizedBox(height: 2),
                              Text(
                                'Detected: ${profile.shortSummary} · ${profile.isPortrait ? 'Portrait' : 'Landscape'}',
                                style: AppTypography.caption.copyWith(color: skin.primary, fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 20),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: skin.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: skin.primary.withValues(alpha: 0.25)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.auto_awesome_rounded, size: 18, color: skin.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Recommended for ${profile.label}: ${profile.recommendedPresets.map((p) => p.title).join(' or ')}',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: skin.ink),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: cols,
                              crossAxisSpacing: 10,
                              mainAxisSpacing: 10,
                              mainAxisExtent: 94,
                            ),
                            itemCount: PosLayoutPreset.values.length,
                            itemBuilder: (_, idx) {
                              final preset = PosLayoutPreset.values[idx];
                              final selected = _layoutPreset == preset;
                              final isRecommended = profile.recommendedPresets.contains(preset);
                              return InkWell(
                                onTap: () async {
                                  await _saveLayoutSelection(preset: preset);
                                  setSheetState(() {});
                                },
                                borderRadius: BorderRadius.circular(14),
                                child: Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: selected ? skin.primary.withValues(alpha: 0.10) : skin.surface2.withValues(alpha: 0.55),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: selected ? skin.primary : skin.hairline,
                                      width: selected ? 2 : 1,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      _LayoutMiniWireframe(preset: preset, selected: selected, skin: skin),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    preset.title,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      fontWeight: FontWeight.w800,
                                                      color: selected ? skin.primary : skin.ink,
                                                    ),
                                                  ),
                                                ),
                                                if (isRecommended)
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                    decoration: BoxDecoration(
                                                      color: AppColors.rippleMint.withValues(alpha: 0.16),
                                                      borderRadius: BorderRadius.circular(999),
                                                    ),
                                                    child: const Text(
                                                      'Fit',
                                                      style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: AppColors.rippleMint),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              preset.businessTag,
                                              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: skin.primary),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              preset.description,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(fontSize: 10.5, color: skin.muted, height: 1.2),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (selected)
                                        Icon(Icons.check_circle_rounded, color: skin.primary, size: 18),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 14),
                          Text('FINE-TUNE STRUCTURE OVERRIDES', style: AppTypography.label.copyWith(color: skin.muted, fontSize: 11)),
                          const SizedBox(height: 6),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.tune_rounded, size: 16),
                              label: const Text('Customize Sizes & Elements (Width / Height / Order)'),
                              onPressed: () {
                                Navigator.pop(ctx);
                                _showCustomizePosSheet();
                              },
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final side in PosTicketSide.values)
                                ChoiceChip(
                                  visualDensity: VisualDensity.compact,
                                  label: Text('Bill: ${side.label}', style: const TextStyle(fontSize: 11)),
                                  selected: _ticketSideOverride == side,
                                  onSelected: (_) async {
                                    await _saveLayoutSelection(ticketSide: side);
                                    setSheetState(() {});
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final cat in PosCategoryPlacement.values)
                                ChoiceChip(
                                  visualDensity: VisualDensity.compact,
                                  label: Text('Cats: ${cat.label}', style: const TextStyle(fontSize: 11)),
                                  selected: _categoryOverride == cat,
                                  onSelected: (_) async {
                                    await _saveLayoutSelection(category: cat);
                                    setSheetState(() {});
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final den in PosCardDensity.values)
                                ChoiceChip(
                                  visualDensity: VisualDensity.compact,
                                  label: Text('Cards: ${den.label}', style: const TextStyle(fontSize: 11)),
                                  selected: _densityOverride == den,
                                  onSelected: (_) async {
                                    await _saveLayoutSelection(density: den);
                                    setSheetState(() {});
                                  },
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
          );
        },
      ),
    );
  }

  Future<void> _showCustomizePosSheet({int initialTabIndex = 0}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final skin = RippleSkin.of(ctx);
          final resolvedPreset = _currentResolvedPreset(ctx);
          final dims = _dimsForPreset(resolvedPreset);
          final sheetH = (MediaQuery.sizeOf(ctx).height * 0.84).clamp(380.0, 720.0);

          Widget buildSliderRow(
            String title,
            String valueLabel,
            double value,
            double min,
            double max,
            int divisions,
            ValueChanged<double> onChanged,
          ) {
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              decoration: BoxDecoration(
                color: skin.surface2,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: skin.hairline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: AppTypography.label.copyWith(color: skin.ink),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        valueLabel,
                        style: AppTypography.label.copyWith(color: skin.primary, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  Slider(
                    value: value.clamp(min, max),
                    min: min,
                    max: max,
                    divisions: divisions,
                    onChanged: onChanged,
                  ),
                ],
              ),
            );
          }

          Widget buildElementList(
            List<PosElementPref> items,
            Future<void> Function(List<PosElementPref>) onSave,
          ) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int i = 0; i < items.length; i++)
                  Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: skin.surface2,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: skin.hairline),
                    ),
                    child: Row(
                      children: [
                        Checkbox(
                          visualDensity: VisualDensity.compact,
                          value: items[i].visible,
                          onChanged: (v) async {
                            final next = List<PosElementPref>.from(items);
                            next[i] = next[i].copyWith(visible: v ?? true);
                            await onSave(next);
                            setSheetState(() {});
                          },
                        ),
                        Expanded(
                          child: Text(
                            items[i].label,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: items[i].visible ? skin.ink : skin.muted,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.arrow_upward_rounded, size: 17),
                          onPressed: i == 0
                              ? null
                              : () async {
                                  final next = List<PosElementPref>.from(items);
                                  final item = next.removeAt(i);
                                  next.insert(i - 1, item);
                                  await onSave(next);
                                  setSheetState(() {});
                                },
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.arrow_downward_rounded, size: 17),
                          onPressed: i == items.length - 1
                              ? null
                              : () async {
                                  final next = List<PosElementPref>.from(items);
                                  final item = next.removeAt(i);
                                  next.insert(i + 1, item);
                                  await onSave(next);
                                  setSheetState(() {});
                                },
                        ),
                      ],
                    ),
                  ),
              ],
            );
          }

          return SizedBox(
            height: sheetH,
            child: Material(
              color: skin.surface,
              borderRadius: BorderRadius.vertical(top: Radius.circular(skin.heroRadius)),
              clipBehavior: Clip.antiAlias,
              child: DefaultTabController(
                length: 4,
                initialIndex: initialTabIndex.clamp(0, 3),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 14, 14, 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Customize POS Layout', style: AppTypography.title.copyWith(color: skin.ink)),
                                Text(
                                  'Sizes, arrangement & show/hide for ${resolvedPreset.title}',
                                  style: AppTypography.caption.copyWith(color: skin.muted),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                    ),
                    TabBar(
                      labelColor: skin.primary,
                      unselectedLabelColor: skin.muted,
                      indicatorColor: skin.primary,
                      tabs: const [
                        Tab(text: 'Workspace'),
                        Tab(text: 'Sizes'),
                        Tab(text: 'Order Cart'),
                        Tab(text: 'Colors'),
                      ],
                    ),
                    Expanded(
                      child: TabBarView(
                        children: [
                          SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Kitchen, Tables & KOT Controls'),
                                  subtitle: const Text('Show Kitchen Display, Dining Tables & KOT First toggle'),
                                  value: _showKitchen,
                                  onChanged: (v) async {
                                    setState(() => _showKitchen = v);
                                    setSheetState(() {});
                                    await _updatePosPref('pos_show_kitchen', v);
                                    if (!v && ref.read(posNotifierProvider).kotFirstMode) {
                                      ref.read(posNotifierProvider.notifier).setKotFirstMode(false);
                                    }
                                  },
                                ),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Rush Hour Top Sellers'),
                                  subtitle: const Text('Quick 1-tap strip above product grid'),
                                  value: _showRushHour,
                                  onChanged: (v) async {
                                    setState(() => _showRushHour = v);
                                    setSheetState(() {});
                                    await _updatePosPref('pos_show_rush_hour', v);
                                  },
                                ),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Rate Slabs Bar'),
                                  subtitle: const Text('Retail MRP, Wholesale, Staff & Aggregator tiers'),
                                  value: _showRateSlabs,
                                  onChanged: (v) async {
                                    setState(() => _showRateSlabs = v);
                                    setSheetState(() {});
                                    await _updatePosPref('pos_show_rate_slabs', v);
                                  },
                                ),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Compact Product Boxes'),
                                  subtitle: const Text('Smaller boxes so more items fit top to bottom'),
                                  value: _compactBoxes,
                                  onChanged: (v) async {
                                    setState(() => _compactBoxes = v);
                                    setSheetState(() {});
                                    await _updatePosPref('pos_compact_boxes', v);
                                  },
                                ),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('On-Page 10-Layout Switcher Bar'),
                                  subtitle: const Text('Keep instant Left Bill / Right Menu & 10 presets visible on page'),
                                  value: _showLayoutBar,
                                  onChanged: (v) async {
                                    setState(() => _showLayoutBar = v);
                                    setSheetState(() {});
                                    await _updatePosPref('pos_show_layout_bar', v);
                                  },
                                ),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Show Category Tabs'),
                                  value: _showCategories,
                                  onChanged: (v) async {
                                    setState(() => _showCategories = v);
                                    setSheetState(() {});
                                    await _updatePosPref('pos_show_categories', v);
                                  },
                                ),
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Show Order Ticket Pane'),
                                  value: _showCartPane,
                                  onChanged: (v) async {
                                    setState(() => _showCartPane = v);
                                    setSheetState(() {});
                                    await _updatePosPref('pos_show_cart_pane', v);
                                  },
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'TOP BAR ELEMENT ORDER',
                                        style: AppTypography.label.copyWith(color: skin.muted, fontSize: 11),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () async {
                                        await _saveTopElements(List<PosElementPref>.from(kDefaultPosTopElements));
                                        setSheetState(() {});
                                      },
                                      child: const Text('Reset'),
                                    ),
                                  ],
                                ),
                                buildElementList(_topElements, _saveTopElements),
                              ],
                            ),
                          ),
                          SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Saved per layout: ${resolvedPreset.title}',
                                        style: AppTypography.caption.copyWith(
                                          color: skin.primary,
                                          fontWeight: FontWeight.w800,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () async {
                                        await _resetDimsForPreset(resolvedPreset);
                                        setSheetState(() {});
                                      },
                                      child: const Text('Reset Sizes'),
                                    ),
                                  ],
                                ),
                                buildSliderRow(
                                  'Menu Card Overall Size (%)',
                                  '${((dims.cardMinWidthPx / 126.0) * 100).round().clamp(60, 140)}%',
                                  ((dims.cardMinWidthPx / 126.0) * 100).clamp(60, 140),
                                  60,
                                  140,
                                  16,
                                  (v) async {
                                    final s = v / 100.0;
                                    await _saveDimsForPreset(
                                      resolvedPreset,
                                      dims.copyWith(
                                        cardMinWidthPx: (126.0 * s).clamp(84.0, 220.0),
                                        cardHeightPx: (78.0 * s).clamp(52.0, 160.0),
                                      ),
                                    );
                                    setSheetState(() {});
                                  },
                                ),
                                buildSliderRow(
                                  'Order Cart Width (%)',
                                  '${dims.ticketWidthPct.round()}%',
                                  dims.ticketWidthPct,
                                  22,
                                  60,
                                  38,
                                  (v) async {
                                    await _saveDimsForPreset(resolvedPreset, dims.copyWith(ticketWidthPct: v));
                                    setSheetState(() {});
                                  },
                                ),
                                buildSliderRow(
                                  'Bottom Dock Cart Height (%)',
                                  '${dims.bottomDockHeightPct.round()}%',
                                  dims.bottomDockHeightPct,
                                  22,
                                  65,
                                  43,
                                  (v) async {
                                    await _saveDimsForPreset(resolvedPreset, dims.copyWith(bottomDockHeightPct: v));
                                    setSheetState(() {});
                                  },
                                ),
                                buildSliderRow(
                                  'Category Rail Width (px)',
                                  '${dims.catRailWidthPx.round()} px',
                                  dims.catRailWidthPx,
                                  72,
                                  220,
                                  37,
                                  (v) async {
                                    await _saveDimsForPreset(resolvedPreset, dims.copyWith(catRailWidthPx: v));
                                    setSheetState(() {});
                                  },
                                ),
                                buildSliderRow(
                                  'Menu Card Min Width (px)',
                                  '${dims.cardMinWidthPx.round()} px',
                                  dims.cardMinWidthPx,
                                  84,
                                  220,
                                  34,
                                  (v) async {
                                    await _saveDimsForPreset(resolvedPreset, dims.copyWith(cardMinWidthPx: v));
                                    setSheetState(() {});
                                  },
                                ),
                                buildSliderRow(
                                  'Menu Card Height (px)',
                                  '${dims.cardHeightPx.round()} px',
                                  dims.cardHeightPx,
                                  52,
                                  160,
                                  27,
                                  (v) async {
                                    await _saveDimsForPreset(resolvedPreset, dims.copyWith(cardHeightPx: v));
                                    setSheetState(() {});
                                  },
                                ),
                              ],
                            ),
                          ),
                          SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SwitchListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: const Text('Collapse Discount / Packing / Round-Off'),
                                  subtitle: const Text('Keep Order Cart items list extra tall on compact displays'),
                                  value: _collapseCartCharges,
                                  onChanged: (v) async {
                                    setState(() => _collapseCartCharges = v);
                                    setSheetState(() {});
                                    await _updatePosPref('pos_collapse_charges', v);
                                  },
                                ),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'ARRANGE & TOGGLE CART ELEMENTS',
                                        style: AppTypography.label.copyWith(color: skin.muted, fontSize: 11),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () async {
                                        await _saveCartElements(List<PosElementPref>.from(kDefaultPosCartElements));
                                        setSheetState(() {});
                                      },
                                      child: const Text('Reset'),
                                    ),
                                  ],
                                ),
                                buildElementList(_cartElements, _saveCartElements),
                              ],
                            ),
                          ),
                          _buildPosColorsCustomizerTab(ctx, setSheetState, skin),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.dashboard_customize_outlined, size: 17),
                              label: Text('10 Layouts (${_layoutPreset.title})', overflow: TextOverflow.ellipsis),
                              onPressed: () {
                                Navigator.pop(ctx);
                                _showLayoutStudioSheet();
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.print_rounded, size: 17),
                              label: const Text('Print Settings', overflow: TextOverflow.ellipsis),
                              onPressed: () {
                                Navigator.pop(ctx);
                                _showPrinterSettingsSheet();
                              },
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
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    _tabletDiscountController.dispose();
    _tabletPackingController.dispose();
    super.dispose();
  }

  static const List<String> _posSwatchHexes = [
    '#FFFFFF',
    '#FBF4EA',
    '#F1F5F9',
    '#FFF7ED',
    '#ECFDF5',
    '#EFF6FF',
    '#C2542D',
    '#0284C7',
    '#059669',
    '#7C3AED',
    '#D97706',
    '#E11D48',
  ];

  Widget _buildPosColorsCustomizerTab(
    BuildContext sheetCtx,
    StateSetter setSheetState,
    RippleSkin skin,
  ) {
    final bootstrap = ref.read(posNotifierProvider).bootstrap;
    final theme = _effectiveColorTheme(bootstrap);
    final categories = bootstrap?.categories ?? const <PosCategory>[];
    final products = (bootstrap?.products ?? const <PosProduct>[]).take(30).toList();

    Widget buildSwatchRow(String label, String? currentHex, ValueChanged<String?> onPick) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                if (currentHex != null)
                  Text(currentHex, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: skin.muted)),
              ],
            ),
            const SizedBox(height: 5),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  InkWell(
                    onTap: () => onPick(null),
                    child: Container(
                      width: 28,
                      height: 28,
                      margin: const EdgeInsets.only(right: 6),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: currentHex == null ? skin.primary : skin.hairline,
                          width: currentHex == null ? 2 : 1,
                        ),
                      ),
                      child: const Icon(Icons.block_rounded, size: 14),
                    ),
                  ),
                  for (final hex in _posSwatchHexes)
                    Builder(
                      builder: (_) {
                        final col = PosColorTheme.parseHex(hex) ?? Colors.white;
                        final isSel = currentHex?.toUpperCase() == hex;
                        return InkWell(
                          onTap: () => onPick(hex),
                          child: Container(
                            width: 28,
                            height: 28,
                            margin: const EdgeInsets.only(right: 6),
                            decoration: BoxDecoration(
                              color: col,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isSel ? skin.primary : skin.hairline,
                                width: isSel ? 2.4 : 1,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('POS SECTION COLORS', style: AppTypography.label.copyWith(color: skin.muted, fontSize: 11)),
              TextButton(
                onPressed: _savingPosColors
                    ? null
                    : () async {
                        setSheetState(() => _savingPosColors = true);
                        await ref.read(apiClientProvider).post(
                          ApiEndpoints.posColors,
                          data: const {'reset': true},
                          fromJson: (d) => d,
                        );
                        setState(() {
                          _colorThemeOverride = PosColorTheme.defaults;
                          for (final c in categories) {
                            _catColorOverrides[c.id] = null;
                          }
                          for (final p in products) {
                            _prodColorOverrides[p.id] = null;
                          }
                        });
                        setSheetState(() => _savingPosColors = false);
                        unawaited(ref.read(posNotifierProvider.notifier).loadBootstrap());
                      },
                child: const Text('Reset All'),
              ),
            ],
          ),
          buildSwatchRow('Canvas Background', theme.canvasBg, (hex) {
            setState(() {
              _colorThemeOverride = PosColorTheme(
                headerBg: theme.headerBg,
                sidebarBg: theme.sidebarBg,
                canvasBg: hex,
                cartBg: theme.cartBg,
                cardBg: theme.cardBg,
                cardAccent: theme.cardAccent,
                primaryBtn: theme.primaryBtn,
              );
            });
            setSheetState(() {});
          }),
          buildSwatchRow('Top Header Bar', theme.headerBg, (hex) {
            setState(() {
              _colorThemeOverride = PosColorTheme(
                headerBg: hex,
                sidebarBg: theme.sidebarBg,
                canvasBg: theme.canvasBg,
                cartBg: theme.cartBg,
                cardBg: theme.cardBg,
                cardAccent: theme.cardAccent,
                primaryBtn: theme.primaryBtn,
              );
            });
            setSheetState(() {});
          }),
          buildSwatchRow('Category Sidebar / Rail', theme.sidebarBg, (hex) {
            setState(() {
              _colorThemeOverride = PosColorTheme(
                headerBg: theme.headerBg,
                sidebarBg: hex,
                canvasBg: theme.canvasBg,
                cartBg: theme.cartBg,
                cardBg: theme.cardBg,
                cardAccent: theme.cardAccent,
                primaryBtn: theme.primaryBtn,
              );
            });
            setSheetState(() {});
          }),
          buildSwatchRow('Menu Card Background', theme.cardBg, (hex) {
            setState(() {
              _colorThemeOverride = PosColorTheme(
                headerBg: theme.headerBg,
                sidebarBg: theme.sidebarBg,
                canvasBg: theme.canvasBg,
                cartBg: theme.cartBg,
                cardBg: hex,
                cardAccent: theme.cardAccent,
                primaryBtn: theme.primaryBtn,
              );
            });
            setSheetState(() {});
          }),
          buildSwatchRow('Card Accent Highlight', theme.cardAccent, (hex) {
            setState(() {
              _colorThemeOverride = PosColorTheme(
                headerBg: theme.headerBg,
                sidebarBg: theme.sidebarBg,
                canvasBg: theme.canvasBg,
                cartBg: theme.cartBg,
                cardBg: theme.cardBg,
                cardAccent: hex,
                primaryBtn: theme.primaryBtn,
              );
            });
            setSheetState(() {});
          }),
          if (categories.isNotEmpty) ...[
            const Divider(),
            Text('CATEGORIES', style: AppTypography.label.copyWith(color: skin.muted, fontSize: 11)),
            const SizedBox(height: 6),
            for (final cat in categories)
              buildSwatchRow(
                cat.name,
                _catColorOverrides.containsKey(cat.id) ? _catColorOverrides[cat.id] : cat.colorHex,
                (hex) {
                  setState(() => _catColorOverrides[cat.id] = hex);
                  setSheetState(() {});
                },
              ),
          ],
          if (products.isNotEmpty) ...[
            const Divider(),
            Text('ITEMS (TOP 30)', style: AppTypography.label.copyWith(color: skin.muted, fontSize: 11)),
            const SizedBox(height: 6),
            for (final prod in products)
              buildSwatchRow(
                prod.name,
                _prodColorOverrides.containsKey(prod.id) ? _prodColorOverrides[prod.id] : prod.posColorHex,
                (hex) {
                  setState(() => _prodColorOverrides[prod.id] = hex);
                  setSheetState(() {});
                },
              ),
          ],
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: FilledButton.icon(
              onPressed: _savingPosColors
                  ? null
                  : () async {
                      setSheetState(() => _savingPosColors = true);
                      final catPayload = _catColorOverrides.entries
                          .map((e) => {'id': e.key, 'color_hex': e.value})
                          .toList();
                      final prodPayload = _prodColorOverrides.entries
                          .map((e) => {'id': e.key, 'pos_color_hex': e.value})
                          .toList();
                      await ref.read(apiClientProvider).post(
                        ApiEndpoints.posColors,
                        data: {
                          'pos_colors': _effectiveColorTheme(bootstrap).toJson(),
                          'category_colors': catPayload,
                          'product_colors': prodPayload,
                        },
                        fromJson: (d) => d,
                      );
                      setSheetState(() => _savingPosColors = false);
                      if (!mounted) return;
                      Navigator.pop(sheetCtx);
                      unawaited(ref.read(posNotifierProvider.notifier).loadBootstrap());
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('POS colors saved and synced cleanly!'),
                          backgroundColor: AppColors.success,
                        ),
                      );
                    },
              icon: _savingPosColors
                  ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.save_rounded, size: 17),
              label: Text(_savingPosColors ? 'Saving Colors...' : 'Save POS Colors'),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showTablesSheet() async {
    final tables = ref.read(posNotifierProvider).bootstrap?.tables ?? const [];
    final selectedId = ref.read(posNotifierProvider).selectedTableId;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final skin = RippleSkin.of(ctx);
        final sheetHeight = MediaQuery.sizeOf(ctx).height * 0.72;
        return Container(
          constraints: BoxConstraints(maxHeight: sheetHeight),
          decoration: BoxDecoration(
            color: skin.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(skin.heroRadius)),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Dining Tables', style: AppTypography.title.copyWith(color: skin.ink)),
                  TextButton(
                    onPressed: () {
                      ref.read(posNotifierProvider.notifier).setTable(null);
                      Navigator.pop(ctx);
                    },
                    child: const Text('Clear Table'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (tables.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text(
                      'No dining tables configured in ERP for this company.',
                      style: AppTypography.body.copyWith(color: skin.muted),
                    ),
                  ),
                )
              else
                Expanded(
                  child: Builder(
                    builder: (gridCtx) {
                      final cols = MediaQuery.sizeOf(gridCtx).width >= 580 ? 3 : 2;
                      return GridView.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: cols,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          mainAxisExtent: rippleGridTileExtent(
                            gridCtx,
                            baseHeight: 68,
                            textBudget: 56,
                          ),
                        ),
                        itemCount: tables.length,
                        itemBuilder: (_, idx) {
                          final table = tables[idx];
                          final isSelected = table.id == selectedId;
                          final accent = isSelected
                              ? skin.primary
                              : (table.isOccupied
                                  ? AppColors.rippleHoney
                                  : AppColors.rippleMint);
                          return RippleMenuTileCard(
                            icon: table.isOccupied
                                ? Icons.restaurant_rounded
                                : Icons.table_restaurant_rounded,
                            title: table.name,
                            subtitle: table.isOccupied
                                ? 'Occupied · ${_currency.format(table.heldGrandTotal ?? 0)}'
                                : '${table.seats} seats · Free',
                            accentColor: accent,
                            badge: isSelected
                                ? 'ACTIVE'
                                : (table.isOccupied ? 'BUSY' : 'FREE'),
                            onTap: () async {
                              Navigator.pop(ctx);
                              if (table.isOccupied && table.heldSaleId != null) {
                                await ref
                                    .read(posNotifierProvider.notifier)
                                    .loadHeldOrder(table.heldSaleId!);
                              } else {
                                ref
                                    .read(posNotifierProvider.notifier)
                                    .setTable(table.id);
                              }
                            },
                          );
                        },
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showCustomerPicker() async {
    final customers = ref.read(posNotifierProvider).bootstrap?.customers ?? const [];
    final selectedId = ref.read(posNotifierProvider).selectedCustomerId;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final skin = RippleSkin.of(ctx);
        final sheetHeight = MediaQuery.sizeOf(ctx).height * 0.65;
        return Container(
          constraints: BoxConstraints(maxHeight: sheetHeight),
          decoration: BoxDecoration(
            color: skin.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(skin.heroRadius)),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Select Customer', style: AppTypography.title.copyWith(color: skin.ink)),
              const SizedBox(height: 12),
              Expanded(
                child: ListView.builder(
                  itemCount: customers.length,
                  itemBuilder: (_, idx) {
                    final c = customers[idx];
                    final selected = c.id == selectedId;
                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: skin.primary.withValues(alpha: 0.14),
                        child: Text(
                          c.name.isEmpty ? 'W' : c.name[0].toUpperCase(),
                          style: TextStyle(color: skin.primary, fontWeight: FontWeight.w800),
                        ),
                      ),
                      title: Text(c.name, style: AppTypography.bodyMedium.copyWith(color: skin.ink)),
                      subtitle: c.phone != null ? Text(c.phone!) : null,
                      trailing: selected ? Icon(Icons.check_circle_rounded, color: skin.primary) : null,
                      onTap: () {
                        ref.read(posNotifierProvider.notifier).setCustomer(c.id);
                        Navigator.pop(ctx);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _toggleProduct86(PosProduct item) async {
    final nextAvailable = !item.isAvailable;
    final res = await ref.read(posRepositoryProvider).toggleProductAvailability(
          item.id,
          isAvailable: nextAvailable,
        );
    if (!mounted) return;
    if (res is ApiSuccess<Map<String, dynamic>>) {
      await ref.read(posNotifierProvider.notifier).loadBootstrap();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            nextAvailable
                ? '${item.name} restored to active POS menu.'
                : '${item.name} marked 86 (Sold Out).',
          ),
          backgroundColor: nextAvailable ? AppColors.rippleMint : AppColors.rippleHoney,
        ),
      );
    }
  }

  Future<void> _holdBill() async {
    final posState = ref.read(posNotifierProvider);
    final res = await ref.read(posNotifierProvider.notifier).submitOrder(
          hold: true,
          payments: const [],
          saleNote: posState.kotFirstMode
              ? 'KOT First Fire Ticket (${posState.priceTier})'
              : 'Held / KOT from Counter POS (${posState.priceTier})',
        );
    if (!mounted) return;
    switch (res) {
      case ApiSuccess<PosOrderSummary>(data: final order):
        _lastCompletedOrder = order;
        _tabletDiscountController.text = '0';
        _tabletPackingController.text = '0';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Order ${order.referenceNo} held / sent to KOT.'),
            backgroundColor: AppColors.rippleHoney,
          ),
        );
      case ApiFailure<PosOrderSummary>(failure: final f):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(f.message), backgroundColor: AppColors.danger),
        );
    }
  }

  Future<void> _quickPayTablet(PosTerminalState posState) async {
    if (posState.cart.isEmpty) return;
    final discount = double.tryParse(_tabletDiscountController.text.trim()) ?? 0;
    final packing = double.tryParse(_tabletPackingController.text.trim()) ?? 0;
    final notifier = ref.read(posNotifierProvider.notifier);
    notifier.setOrderDiscount(discount);
    notifier.setPackingCharge(packing);

    final updatedState = ref.read(posNotifierProvider);
    final totalDue = updatedState.grandTotal;
    final paidAmount = _tabletTenderMethod == 'Credit' ? 0.0 : totalDue;
    final shortfall = updatedState.customerCreditShortfall(paidAmount);
    if (shortfall > 0.01) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Credit Limit Exceeded by ${_currencyExact.format(shortfall)} for ${updatedState.selectedCustomer?.name ?? 'Customer'}. Collect Cash/UPI or reduce balance.',
          ),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    final splits = _tabletTenderMethod == 'Credit'
        ? const <PosPaymentSplit>[]
        : <PosPaymentSplit>[PosPaymentSplit(method: _tabletTenderMethod, amount: totalDue)];

    final res = await notifier.submitOrder(
          hold: false,
          paymentMethod: _tabletTenderMethod,
          payments: splits,
          saleNote: 'Tablet Counter POS (${updatedState.orderType.toUpperCase()} · ${updatedState.priceTier})',
        );
    if (!mounted) return;
    switch (res) {
      case ApiSuccess<PosOrderSummary>(data: final order):
        _lastCompletedOrder = order;
        _tabletDiscountController.text = '0';
        _tabletPackingController.text = '0';
        await _maybeAutoPrintOnPay(order);
        if (mounted) _showReceiptSuccessSheet(order);
      case ApiFailure<PosOrderSummary>(failure: final f):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(f.message), backgroundColor: AppColors.danger),
        );
    }
  }

  Future<void> _showCartLineModifierSheet(PosCartItem line) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CartLineModifierSheet(line: line),
    );
  }

  Future<void> _openCheckoutSheet() async {
    final posState = ref.read(posNotifierProvider);
    final methods = posState.bootstrap?.paymentMethods ?? const ['Cash', 'UPI', 'Card', 'Credit'];

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _PosCheckoutSheet(
        state: posState,
        paymentMethods: methods,
        currencyExact: _currencyExact,
        onCompleted: (order) async {
          Navigator.pop(ctx);
          _lastCompletedOrder = order;
          _tabletDiscountController.text = '0';
          _tabletPackingController.text = '0';
          await _maybeAutoPrintOnPay(order);
          if (mounted) _showReceiptSuccessSheet(order);
        },
      ),
    );
  }

  ThermalPrinterService get _thermalPrinter =>
      widget.printerService ?? const ThermalPrinterService();

  Future<void> _maybeAutoPrintOnPay(PosOrderSummary order) async {
    final cfg = await _thermalPrinter.loadInstantPrintConfig();
    if (cfg.autoPrintOnPay && mounted) {
      await _instantPrintReceipt(completedOrder: order);
    }
  }

  Future<void> _instantPrintReceipt({PosOrderSummary? completedOrder}) async {
    final posState = ref.read(posNotifierProvider);
    final bootstrap = posState.bootstrap;
    final activeCompany = ref.read(authNotifierProvider).activeCompany;
    final companyName = (bootstrap?.companyName?.isNotEmpty == true ? bootstrap!.companyName! : null) ??
        activeCompany?.name ??
        'POS Terminal';
    final gstin = bootstrap?.gstin ?? activeCompany?.gstin;
    final order = completedOrder ?? _lastCompletedOrder;

    final printItems = posState.cart.isNotEmpty
        ? posState.cart
            .map(
              (c) => (
                name: c.product.name,
                qty: c.qty,
                unitPrice: c.unitPrice,
                note: c.note,
              ),
            )
            .toList()
        : (order != null && order.items.isNotEmpty
            ? order.items
                .map(
                  (i) => (
                    name: i.productName,
                    qty: i.qty,
                    unitPrice: i.netUnitPrice,
                    note: i.note,
                  ),
                )
                .toList()
            : <({String name, double qty, double unitPrice, String? note})>[]);

    if (printItems.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Add items or complete a bill before instant print.')),
        );
      }
      return;
    }

    if (order != null && order.id > 0 && posState.cart.isEmpty) {
      final cfg = await _thermalPrinter.loadInstantPrintConfig();
      ref.read(posRepositoryProvider).printOrderJob(order.id, format: cfg.format);
    }

    final total = posState.cart.isNotEmpty ? posState.grandTotal : (order?.grandTotal ?? 0.0);
    final res = await _thermalPrinter.instantPrintReceipt(
      companyName: companyName,
      branchName: _formatBranchLabel(ref.read(authNotifierProvider).activeBranch),
      gstin: gstin,
      referenceNo: order?.referenceNo ??
          'POS-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}',
      tokenNumber: ((order?.id ?? 0) % 999).toString().padLeft(4, '0'),
      customerName: order?.customerName ?? posState.selectedCustomer?.name ?? 'Walk-in Customer',
      orderType: posState.orderType.toUpperCase(),
      paymentMethod: _tabletTenderMethod,
      items: printItems,
      discount: posState.cart.isNotEmpty ? posState.orderDiscount : 0.0,
      packingCharge: posState.cart.isNotEmpty ? posState.packingCharge : 0.0,
      grandTotal: total,
    );

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res.message),
        backgroundColor: res.success ? AppColors.rippleMint : AppColors.danger,
        action: SnackBarAction(
          label: 'Settings',
          textColor: Colors.white,
          onPressed: _showPrinterSettingsSheet,
        ),
      ),
    );
  }

  Future<void> _showPrinterSettingsSheet() async {
    final initial = await _thermalPrinter.loadInstantPrintConfig();
    if (!mounted) return;
    var transport = initial.transport;
    var format = initial.format;
    var autoPrint = initial.autoPrintOnPay;
    var copies = initial.copies;
    var btName = initial.btName;
    var btAddress = initial.btAddress;
    final lanIpCtrl = TextEditingController(text: initial.lanIp);
    final lanPortCtrl = TextEditingController(text: initial.lanPort.toString());

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final skin = RippleSkin.of(ctx);
          return Material(
            color: skin.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(skin.heroRadius)),
            clipBehavior: Clip.antiAlias,
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 24 + MediaQuery.viewInsetsOf(ctx).bottom),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '1-Tap Instant Print Settings',
                          style: AppTypography.title.copyWith(color: skin.ink),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  Text(
                    'Configure default printer & paper once so Print triggers directly with your saved default.',
                    style: AppTypography.caption.copyWith(color: skin.muted),
                  ),
                  const SizedBox(height: 12),
                  Text('DEFAULT TRANSPORT', style: AppTypography.label.copyWith(color: skin.muted, fontSize: 11)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final opt in const [
                        ('auto', 'Auto Detect'),
                        ('bluetooth', 'Bluetooth'),
                        ('usb', 'USB / OTG'),
                        ('lan', 'LAN Wi-Fi'),
                        ('system', 'System Print'),
                      ])
                        ChoiceChip(
                          label: Text(opt.$2, style: const TextStyle(fontSize: 11.5)),
                          selected: transport == opt.$1,
                          onSelected: (_) async {
                            setSheetState(() => transport = opt.$1);
                            await _thermalPrinter.saveInstantPrintConfig(transport: opt.$1);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (transport == 'bluetooth' || transport == 'auto')
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: skin.canvas,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: skin.hairline),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.bluetooth_connected_rounded, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              btAddress != null && btAddress!.isNotEmpty
                                  ? '${btName ?? 'Bluetooth Printer'} ($btAddress)'
                                  : 'No Bluetooth printer paired yet',
                              style: AppTypography.caption.copyWith(color: skin.ink),
                            ),
                          ),
                          TextButton(
                            onPressed: () async {
                              try {
                                final devices = await _thermalPrinter.listBluetoothPrinters();
                                if (!ctx.mounted) return;
                                if (devices.isEmpty) {
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                    const SnackBar(content: Text('No paired Bluetooth printers found.')),
                                  );
                                  return;
                                }
                                final picked = await showDialog<ThermalPrinterDevice>(
                                  context: ctx,
                                  builder: (dCtx) => AlertDialog(
                                    title: const Text('Select Paired Printer'),
                                    content: SizedBox(
                                      width: 300,
                                      child: ListView.builder(
                                        shrinkWrap: true,
                                        itemCount: devices.length,
                                        itemBuilder: (_, i) => ListTile(
                                          title: Text(devices[i].name),
                                          subtitle: Text(devices[i].address),
                                          onTap: () => Navigator.pop(dCtx, devices[i]),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                                if (picked != null) {
                                  await _thermalPrinter.saveBluetoothTarget(picked);
                                  await _thermalPrinter.saveInstantPrintConfig(transport: 'bluetooth');
                                  setSheetState(() {
                                    btName = picked.name;
                                    btAddress = picked.address;
                                    transport = 'bluetooth';
                                  });
                                }
                              } catch (e) {
                                if (ctx.mounted) {
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                    SnackBar(content: Text('$e')),
                                  );
                                }
                              }
                            },
                            child: const Text('Pick Printer'),
                          ),
                        ],
                      ),
                    ),
                  if (transport == 'lan' || transport == 'auto') ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: lanIpCtrl,
                            decoration: const InputDecoration(
                              labelText: 'LAN Printer IP',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: lanPortCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Port',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  Text('PAPER SIZE & COPIES', style: AppTypography.label.copyWith(color: skin.muted, fontSize: 11)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final f in const ['80mm', '58mm', 'a4'])
                        ChoiceChip(
                          label: Text(f.toUpperCase()),
                          selected: format == f,
                          onSelected: (_) async {
                            setSheetState(() => format = f);
                            await _thermalPrinter.saveInstantPrintConfig(format: f);
                          },
                        ),
                      for (final c in const [1, 2])
                        ChoiceChip(
                          label: Text('$c Copy${c > 1 ? 'ies' : ''}'),
                          selected: copies == c,
                          onSelected: (_) async {
                            setSheetState(() => copies = c);
                            await _thermalPrinter.saveInstantPrintConfig(copies: c);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auto-Print immediately on Pay'),
                    subtitle: const Text('Fire thermal print automatically after posting bill'),
                    value: autoPrint,
                    onChanged: (v) async {
                      setSheetState(() => autoPrint = v);
                      await _thermalPrinter.saveInstantPrintConfig(autoPrintOnPay: v);
                    },
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.qr_code_2_rounded, size: 17),
                          label: const Text('Print Studio'),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _openPrintStudio(
                              initialFormat: format == '58mm'
                                  ? PosPrintFormat.thermal58mm
                                  : PosPrintFormat.thermal80mm,
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: skin.action,
                            foregroundColor: skin.actionInk,
                          ),
                          icon: const Icon(Icons.flash_on_rounded, size: 17),
                          label: const Text('Save Default'),
                          onPressed: () async {
                            final ip = lanIpCtrl.text.trim();
                            final port = int.tryParse(lanPortCtrl.text.trim()) ?? 9100;
                            if (ip.isNotEmpty) {
                              await _thermalPrinter.saveLanTarget(ip, port);
                            }
                            await _thermalPrinter.saveInstantPrintConfig(
                              transport: transport,
                              format: format,
                              copies: copies,
                              autoPrintOnPay: autoPrint,
                            );
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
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
    );
    lanIpCtrl.dispose();
    lanPortCtrl.dispose();
  }

  void _openPrintStudio({
    PosOrderSummary? completedOrder,
    PosPrintFormat initialFormat = PosPrintFormat.thermal80mm,
  }) {
    final posState = ref.read(posNotifierProvider);
    final bootstrap = posState.bootstrap;
    final activeCompany = ref.read(authNotifierProvider).activeCompany;
    final companyName = (bootstrap?.companyName?.isNotEmpty == true ? bootstrap!.companyName! : null) ??
        activeCompany?.name ??
        'POS Terminal';
    final gstin = bootstrap?.gstin ?? activeCompany?.gstin;
    final upiVpa = bootstrap?.upiVpa ?? activeCompany?.upiVpa;
    final order = completedOrder ?? _lastCompletedOrder;

    final printItems = posState.cart.isNotEmpty
        ? posState.cart
            .map(
              (c) => PosPrintLineItem(
                name: c.product.name,
                code: c.product.code.isNotEmpty ? c.product.code : 'SKU-${c.product.id}',
                qty: c.qty,
                unitPrice: c.unitPrice,
                note: c.note,
              ),
            )
            .toList()
        : (order != null && order.items.isNotEmpty
            ? order.items
                .map(
                  (i) => PosPrintLineItem(
                    name: i.productName,
                    code: i.productCode.isNotEmpty ? i.productCode : 'SKU-${i.productId}',
                    qty: i.qty,
                    unitPrice: i.netUnitPrice,
                    note: i.note,
                  ),
                )
                .toList()
            : <PosPrintLineItem>[]);

    if (printItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add items to cart or select a completed bill before opening Print Studio.'),
        ),
      );
      return;
    }

    final total = posState.cart.isNotEmpty
        ? posState.grandTotal
        : (order?.grandTotal ?? 0.0);

    final activeBranchName = ref.read(authNotifierProvider).activeBranch?.name ??
        posState.bootstrap?.branchName ??
        'Counter POS Terminal';

    PosPrintPreviewSheet.show(
      context,
      companyName: companyName,
      branchName: activeBranchName,
      gstin: gstin,
      upiVpa: upiVpa,
      referenceNo: order?.referenceNo ??
          'POS-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}',
      tokenNumber: ((order?.id ?? 0) % 999).toString().padLeft(4, '0'),
      customerName: order?.customerName ?? posState.selectedCustomer?.name ?? 'Walk-in Customer',
      orderType: posState.orderType.toUpperCase(),
      priceTier: posState.priceTier,
      paymentMethod: _tabletTenderMethod,
      items: printItems,
      discount: posState.orderDiscount,
      packingCharge: posState.cart.isNotEmpty ? posState.packingCharge : 0.0,
      roundOff: posState.cart.isNotEmpty ? posState.roundOffAmount : 0.0,
      grandTotal: total,
      paidAmount: total,
      initialFormat: initialFormat,
    );
  }

  Future<void> _printLastReceipt() async {
    await _instantPrintReceipt(completedOrder: _lastCompletedOrder);
  }

  void _showReceiptSuccessSheet(PosOrderSummary order) {
    final skin = RippleSkin.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: skin.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(skin.heroRadius)),
        ),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppColors.rippleMint.withValues(alpha: 0.16),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.check_rounded, color: AppColors.rippleMint, size: 32),
            ),
            const SizedBox(height: 12),
            Text(
              order.isOfflineQueued ? 'Queued Offline (Sync Pending)' : 'Bill Posted to ERP',
              style: AppTypography.title.copyWith(color: skin.ink),
            ),
            const SizedBox(height: 4),
            Text(
              'Ref: ${order.referenceNo} · ${_currencyExact.format(order.grandTotal)}',
              style: AppTypography.bodyMedium.copyWith(color: skin.primary),
            ),
            const SizedBox(height: 18),
            if (!order.isOfflineQueued && order.id > 0) ...[
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _instantPrintReceipt(completedOrder: order);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: skin.primary,
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.print_rounded, size: 18),
                      label: const Text('Instant Print'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _showPrinterSettingsSheet();
                      },
                      child: const Text('Settings'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      context.push('/pos/orders');
                    },
                    child: const Text('View Orders'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Next Bill'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authNotifierProvider, (prev, next) {
      if (prev?.activeCompany?.id != next.activeCompany?.id ||
          prev?.activeBranch?.id != next.activeBranch?.id) {
        if (mounted) {
          setState(() {
            _colorThemeOverride = null;
            _catColorOverrides.clear();
            _prodColorOverrides.clear();
          });
        }
      }
    });
    final skin = RippleSkin.of(context);
    final posState = ref.watch(posNotifierProvider);
    final bootstrap = posState.bootstrap;
    final products = posState.filteredProducts;
    final allProducts = bootstrap?.products ?? const <PosProduct>[];

    final cartQuantities = <int, double>{
      for (final item in posState.cart) item.product.id: item.qty,
    };

    final rushHourProducts = allProducts.where((p) => p.isFeatured).take(4).toList();
    final topSellers = rushHourProducts.isNotEmpty
        ? rushHourProducts
        : allProducts.take(4).toList();

    String selectedCustomerName = 'Walk-in';
    for (final c in bootstrap?.customers ?? const <PosPartyOption>[]) {
      if (c.id == posState.selectedCustomerId) {
        selectedCustomerName = c.name;
        break;
      }
    }

    String? selectedTableName;
    for (final t in bootstrap?.tables ?? const <PosTable>[]) {
      if (t.id == posState.selectedTableId) {
        selectedTableName = t.name;
        break;
      }
    }

    final authState = ref.watch(authNotifierProvider);
    final activeCompany = authState.activeCompany;
    final activeBranch = authState.activeBranch;
    final companyLabel = activeCompany?.name ?? 'ERP Company';
    final branchLabel = _formatBranchLabel(activeBranch);
    final shiftText = posState.activeShift != null
        ? 'Shift #${posState.activeShift!.id} Open · ${bootstrap?.heldOrdersCount ?? 0} Held'
        : 'No open drawer shift';

    final colorTheme = _effectiveColorTheme(bootstrap);
    final customCanvasColor = PosColorTheme.parseHex(colorTheme.canvasBg);
    final customHeaderColor = PosColorTheme.parseHex(colorTheme.headerBg);

    return Scaffold(
      backgroundColor: customCanvasColor ?? skin.canvas,
      appBar: AppBar(
        toolbarHeight: 44,
        titleSpacing: 8,
        backgroundColor: customHeaderColor,
        title: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Counter POS Terminal',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    '$companyLabel · $branchLabel · $shiftText',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: posState.activeShift != null ? AppColors.rippleMint : AppColors.warning,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            iconSize: 19,
            icon: const Icon(Icons.dashboard_customize_outlined),
            tooltip: 'POS Layouts (10)',
            onPressed: _showLayoutStudioSheet,
          ),
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            iconSize: 19,
            icon: const Icon(Icons.tune_rounded),
            tooltip: 'Customize POS',
            onPressed: _showCustomizePosSheet,
          ),
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            iconSize: 19,
            icon: const Icon(Icons.palette_outlined),
            tooltip: 'POS Colors',
            onPressed: () => _showCustomizePosSheet(initialTabIndex: 3),
          ),
          if (_showKitchen && (bootstrap?.tables.isNotEmpty ?? false))
            IconButton(
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 34, height: 34),
              iconSize: 19,
              icon: const Icon(Icons.table_restaurant_rounded),
              tooltip: 'Tables',
              onPressed: _showTablesSheet,
            ),
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            iconSize: 19,
            icon: const Icon(Icons.print_rounded),
            tooltip: 'Instant Print',
            onPressed: () => _instantPrintReceipt(),
          ),
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            iconSize: 19,
            icon: const Icon(Icons.qr_code_2_rounded),
            tooltip: 'Print & Barcode Label Studio',
            onPressed: () => _openPrintStudio(initialFormat: PosPrintFormat.stickerLabel50x25),
          ),
          if (_showKitchen)
            IconButton(
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 34, height: 34),
              iconSize: 19,
              icon: const Icon(Icons.soup_kitchen_outlined),
              tooltip: 'Kitchen Display & 86 Stock',
              onPressed: () => context.push('/pos/kitchen'),
            ),
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            iconSize: 19,
            icon: const Icon(Icons.receipt_long_rounded),
            tooltip: 'Held & Recent Orders',
            onPressed: () => context.push('/pos/orders'),
          ),
          IconButton(
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 34, height: 34),
            iconSize: 19,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Reload Catalog',
            onPressed: () => ref.read(posNotifierProvider.notifier).loadBootstrap(),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final viewportSize = MediaQuery.sizeOf(context);
          final baseEffective = resolveEffectivePosLayout(
            viewportSize: viewportSize,
            preset: _layoutPreset,
            ticketSideOverride: _ticketSideOverride,
            categoryOverride: !_showCategories ? PosCategoryPlacement.hidden : _categoryOverride,
            densityOverride: _densityOverride,
            compactBoxesLegacy: _compactBoxes,
          );
          final customDims = _layoutDims[baseEffective.resolvedPreset.id];
          final effective = customDims != null
              ? resolveEffectivePosLayout(
                  viewportSize: viewportSize,
                  preset: _layoutPreset,
                  ticketSideOverride: _ticketSideOverride,
                  categoryOverride: !_showCategories ? PosCategoryPlacement.hidden : _categoryOverride,
                  densityOverride: _densityOverride,
                  compactBoxesLegacy: _compactBoxes,
                  customDimensions: customDims,
                )
              : baseEffective;
          final maxWidth = constraints.maxWidth.isFinite ? constraints.maxWidth : viewportSize.width;

          Widget workspace;
          if (effective.ticketSide == PosTicketSide.bottom) {
            workspace = _buildBottomDockKioskLayout(
              context: context,
              skin: skin,
              posState: posState,
              bootstrap: bootstrap,
              products: products,
              topSellers: topSellers,
              cartQuantities: cartQuantities,
              selectedCustomerName: selectedCustomerName,
              selectedTableName: selectedTableName,
              effective: effective,
              maxWidth: maxWidth,
            );
          } else if (effective.useSplitTicket) {
            workspace = _buildTabletSplitLayout(
              context: context,
              skin: skin,
              posState: posState,
              bootstrap: bootstrap,
              products: products,
              topSellers: topSellers,
              cartQuantities: cartQuantities,
              selectedCustomerName: selectedCustomerName,
              selectedTableName: selectedTableName,
              effective: effective,
              maxWidth: maxWidth,
            );
          } else {
            workspace = _buildCompactPhoneLayout(
              context: context,
              skin: skin,
              posState: posState,
              bootstrap: bootstrap,
              products: products,
              topSellers: topSellers,
              cartQuantities: cartQuantities,
              selectedCustomerName: selectedCustomerName,
              selectedTableName: selectedTableName,
              effective: effective,
              maxWidth: maxWidth,
            );
          }

          return Column(
            children: [
              _buildUnifiedTopControls(
                skin: skin,
                posState: posState,
                bootstrap: bootstrap,
                selectedCustomerName: selectedCustomerName,
                selectedTableName: selectedTableName,
                topSellers: topSellers,
                cartQuantities: cartQuantities,
                effective: effective,
                maxWidth: maxWidth,
              ),
              Expanded(child: workspace),
            ],
          );
        },
      ),
    );
  }

  String _formatBranchLabel(BranchInfo? b) {
    if (b == null) return 'Main';
    final name = b.name.trim();
    if (name.isNotEmpty) return name;
    final code = (b.code ?? '').trim().toUpperCase();
    return code.isNotEmpty ? code : 'Main';
  }

  Widget _buildBranchSwitcherBar(RippleSkin skin) {
    final authState = ref.watch(authNotifierProvider);
    final activeCompany = authState.activeCompany;
    final activeBranch = authState.activeBranch;
    final branches = activeCompany?.branches ?? const <BranchInfo>[];
    final isAdmin = ref.watch(activeRippleRoleProvider) == RippleRole.admin;
    final canSwitch = isAdmin && activeCompany != null && branches.length > 1;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            if (canSwitch) ...[
              Icon(Icons.store_mall_directory_rounded, size: 15, color: skin.primary),
              const SizedBox(width: 6),
              Text(
                'Branch:',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: skin.muted),
              ),
              const SizedBox(width: 8),
              for (final branch in branches) ...[
                ChoiceChip(
                  selected: activeBranch?.id == branch.id,
                  visualDensity: VisualDensity.compact,
                  label: Text(
                    _formatBranchLabel(branch),
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                  ),
                  onSelected: (selected) async {
                    if (!selected || activeBranch?.id == branch.id) return;
                    await ref.read(authNotifierProvider.notifier).switchCompany(
                          activeCompany,
                          branch: branch,
                          fy: authState.activeFinancialYear,
                        );
                    await ref.read(posNotifierProvider.notifier).loadBootstrap(resetSelection: true);
                  },
                ),
                const SizedBox(width: 6),
              ],
            ] else ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: skin.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: skin.primary.withValues(alpha: 0.28)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isAdmin ? Icons.store_rounded : Icons.lock_outline_rounded,
                      size: 13,
                      color: skin.primary,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Branch: ${_formatBranchLabel(activeBranch)}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: skin.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            Builder(
              builder: (ctx) {
                final posSt = ref.watch(posNotifierProvider);
                final whList = posSt.bootstrap?.warehouses ?? const <PosPartyOption>[];
                if (whList.length <= 1) return const SizedBox.shrink();
                final activeWhId = posSt.selectedWarehouseId ?? posSt.bootstrap?.activeWarehouseId;
                return Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: DropdownButton<int>(
                    value: whList.any((w) => w.id == activeWhId) ? activeWhId : null,
                    underline: const SizedBox.shrink(),
                    isDense: true,
                    items: whList
                        .map((w) => DropdownMenuItem<int>(
                              value: w.id,
                              child: Text(
                                w.name,
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: skin.ink),
                              ),
                            ))
                        .toList(),
                    onChanged: (id) {
                      if (id != null && id != activeWhId) {
                        ref.read(posNotifierProvider.notifier).selectWarehouse(id);
                      }
                    },
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  bool _shouldShowBranchBar() {
    final authState = ref.watch(authNotifierProvider);
    final activeCompany = authState.activeCompany;
    final branches = activeCompany?.branches ?? const <BranchInfo>[];
    final isAdmin = ref.watch(activeRippleRoleProvider) == RippleRole.admin;
    final multiBranch = isAdmin && activeCompany != null && branches.length > 1;
    final whList = ref.watch(posNotifierProvider).bootstrap?.warehouses ?? const <PosPartyOption>[];
    return multiBranch || whList.length > 1;
  }

  Widget _buildUnifiedTopControls({
    required RippleSkin skin,
    required PosTerminalState posState,
    required PosBootstrapData? bootstrap,
    required String selectedCustomerName,
    required String? selectedTableName,
    required List<PosProduct> topSellers,
    required Map<int, double> cartQuantities,
    required EffectivePosLayout effective,
    required double maxWidth,
  }) {
    final isWide = maxWidth >= 840;
    final minimalChrome = effective.minimalChrome;
    final emphasizeBarcode = effective.emphasizeBarcode;

    final orderSegmented = SegmentedButton<String>(
      showSelectedIcon: false,
      style: ButtonStyle(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: WidgetStateProperty.all(const EdgeInsets.symmetric(horizontal: 6)),
      ),
      segments: const [
        ButtonSegment(value: 'dine_in', label: Text('Dine-In', style: TextStyle(fontSize: 11))),
        ButtonSegment(value: 'takeaway', label: Text('Takeaway', style: TextStyle(fontSize: 11))),
        ButtonSegment(value: 'delivery', label: Text('Delivery', style: TextStyle(fontSize: 11))),
      ],
      selected: {posState.orderType},
      onSelectionChanged: (set) {
        ref.read(posNotifierProvider.notifier).setOrderType(set.first);
      },
    );

    final customerBtn = OutlinedButton.icon(
      onPressed: _showCustomerPicker,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 32),
        maximumSize: const Size(180, 32),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: const Icon(Icons.person_outline_rounded, size: 14),
      label: Text(
        selectedCustomerName,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
      ),
    );

    final tableBtn = _showKitchen
        ? OutlinedButton.icon(
            onPressed: _showTablesSheet,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 32),
              maximumSize: const Size(130, 32),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: const Icon(Icons.table_bar_rounded, size: 14),
            label: Text(
              selectedTableName ?? 'No Table',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
            ),
          )
        : null;

    final searchBox = SizedBox(
      height: 34,
      child: TextField(
        controller: _searchController,
        textInputAction: TextInputAction.done,
        style: const TextStyle(fontSize: 12.5),
        decoration: InputDecoration(
          hintText: 'Search menu items or scan barcode + Enter...',
          hintStyle: const TextStyle(fontSize: 11.5),
          prefixIcon: Icon(
            emphasizeBarcode ? Icons.qr_code_scanner_rounded : Icons.search_rounded,
            size: 18,
            color: emphasizeBarcode ? skin.primary : null,
          ),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          enabledBorder: emphasizeBarcode
              ? OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: skin.primary, width: 1.8),
                )
              : null,
          focusedBorder: emphasizeBarcode
              ? OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: skin.primary, width: 2.2),
                )
              : null,
          suffixIcon: posState.searchQuery.isNotEmpty
              ? IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                  icon: const Icon(Icons.close_rounded, size: 16),
                  onPressed: () {
                    _searchController.clear();
                    ref.read(posNotifierProvider.notifier).setSearchQuery('');
                  },
                )
              : IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 17),
                  tooltip: 'Add exact PLU / Barcode',
                  onPressed: () {
                    final added = ref.read(posNotifierProvider.notifier).addByBarcodeOrQuery(_searchController.text);
                    if (added) _searchController.clear();
                  },
                ),
        ),
        onChanged: (v) => ref.read(posNotifierProvider.notifier).setSearchQuery(v),
        onSubmitted: (v) {
          final added = ref.read(posNotifierProvider.notifier).addByBarcodeOrQuery(v);
          if (added) {
            _searchController.clear();
          } else if (v.trim().isNotEmpty && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('No exact SKU/PLU match for "${v.trim()}"')),
            );
          }
        },
      ),
    );

    final printIcons = <Widget>[
      IconButton(
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 32, height: 32),
        iconSize: 18,
        icon: Icon(Icons.print_rounded, color: skin.primary),
        tooltip: 'Instant Print',
        onPressed: () => _instantPrintReceipt(),
      ),
      IconButton(
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 32, height: 32),
        iconSize: 17,
        icon: Icon(Icons.settings_outlined, color: skin.muted),
        tooltip: 'Print Settings',
        onPressed: _showPrinterSettingsSheet,
      ),
    ];

    final showRates = !minimalChrome && (_showRateSlabs || _showKitchen);
    final showRush = !minimalChrome &&
        _showRushHour &&
        topSellers.isNotEmpty &&
        posState.searchQuery.isEmpty &&
        posState.selectedCategoryId == null;

    return Container(
      decoration: BoxDecoration(
        color: skin.surface,
        border: Border(bottom: BorderSide(color: skin.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (posState.isFromCache)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
              color: AppColors.chipWarningBgLight,
              child: const Text(
                'Offline mode: cached menu active (checkouts queue for sync).',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.warning),
              ),
            ),
          if (!minimalChrome && _shouldShowBranchBar()) _buildBranchSwitcherBar(skin),
          if (isWide)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 3),
              child: Row(
                children: [
                  for (final pref in _topElements.where((e) => e.visible)) ...[
                    if (pref.id == 'orderType') ...[
                      SizedBox(width: 224, child: orderSegmented),
                      const SizedBox(width: 6),
                    ] else if (pref.id == 'customer') ...[
                      customerBtn,
                      const SizedBox(width: 6),
                    ] else if (pref.id == 'table' && tableBtn != null) ...[
                      tableBtn,
                      const SizedBox(width: 6),
                    ] else if (pref.id == 'search') ...[
                      Expanded(child: searchBox),
                      const SizedBox(width: 4),
                    ],
                  ],
                  if (!_isTopElementVisible('search')) const Spacer(),
                  ...printIcons,
                ],
              ),
            )
          else ...[
            if (_isTopElementVisible('orderType') ||
                _isTopElementVisible('customer') ||
                (_isTopElementVisible('table') && tableBtn != null))
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 3, 8, 2),
                child: Row(
                  children: [
                    for (final pref in _topElements.where((e) => e.visible && e.id != 'search')) ...[
                      if (pref.id == 'orderType')
                        Expanded(flex: 6, child: orderSegmented)
                      else if (pref.id == 'customer') ...[
                        const SizedBox(width: 6),
                        Flexible(flex: 4, child: customerBtn),
                      ] else if (pref.id == 'table' && tableBtn != null) ...[
                        const SizedBox(width: 4),
                        Flexible(flex: 3, child: tableBtn),
                      ],
                    ],
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 1, 8, 2),
              child: Row(
                children: [
                  if (_isTopElementVisible('search'))
                    Expanded(child: searchBox)
                  else
                    const Spacer(),
                  const SizedBox(width: 4),
                  ...printIcons,
                ],
              ),
            ),
          ],
          if ((showRates || _showLayoutBar) && !_retractToolbarBar)
            Padding(
              padding: EdgeInsets.fromLTRB(isWide ? 10 : 8, 2, isWide ? 10 : 8, 4),
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (showRates) ...[
                    if (_showRateSlabs) ...[
                      Text(
                        'SLAB:',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: skin.muted),
                      ),
                      for (final tier in const ['Retail MRP', 'Wholesale', 'Staff Rate', 'Online Aggregator'])
                        ChoiceChip(
                          selected: posState.priceTier == tier,
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          label: Text(tier, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700)),
                          onSelected: (_) => ref.read(posNotifierProvider.notifier).setPriceTier(tier),
                        ),
                    ],
                    if (_showKitchen)
                      FilterChip(
                        selected: posState.kotFirstMode,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        avatar: Icon(
                          posState.kotFirstMode ? Icons.restaurant_menu_rounded : Icons.bolt_rounded,
                          size: 13,
                        ),
                        label: Text(
                          posState.kotFirstMode ? 'KOT First' : 'Fast Bill',
                          style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800),
                        ),
                        onSelected: (v) => ref.read(posNotifierProvider.notifier).setKotFirstMode(v),
                      ),
                  ],
                  if (_showLayoutBar)
                    Wrap(
                      key: const Key('pos_onpage_layout_bar'),
                      spacing: 4,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ActionChip(
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          avatar: Icon(Icons.devices_rounded, size: 13, color: skin.primary),
                          label: Text(
                            effective.displayProfile.label,
                            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: skin.primary),
                          ),
                          onPressed: _showLayoutStudioSheet,
                        ),
                        for (final preset in PosLayoutPreset.values)
                          ChoiceChip(
                            key: Key('pos_layout_chip_${preset.id}'),
                            selected: _layoutPreset == preset,
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            avatar: Icon(
                              preset.icon,
                              size: 12.5,
                              color: _layoutPreset == preset ? skin.primary : skin.muted,
                            ),
                            label: Text(
                              preset.title,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: _layoutPreset == preset ? FontWeight.w800 : FontWeight.w600,
                              ),
                            ),
                            onSelected: (_) => _saveLayoutSelection(preset: preset),
                          ),
                        ActionChip(
                          key: const Key('pos_flip_ticket_chip'),
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          avatar: Icon(Icons.swap_horiz_rounded, size: 13, color: skin.ink),
                          label: Text(
                            effective.ticketSide == PosTicketSide.left
                                ? 'Bill: Left'
                                : (effective.ticketSide == PosTicketSide.bottom ? 'Bill: Bottom' : 'Bill: Right'),
                            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700),
                          ),
                          onPressed: () {
                            final next = effective.ticketSide == PosTicketSide.left
                                ? PosTicketSide.right
                                : PosTicketSide.left;
                            _saveLayoutSelection(ticketSide: next);
                          },
                        ),
                      ],
                    ),
                  ActionChip(
                    key: const Key('pos_retract_toolbar_btn'),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    label: const Text('Hide ▲', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
                    onPressed: () {
                      setState(() => _retractToolbarBar = true);
                      _updatePosPref('pos_retract_toolbar_bar', true);
                    },
                  ),
                ],
              ),
            )
          else if (showRates || _showLayoutBar)
            Padding(
              padding: EdgeInsets.fromLTRB(isWide ? 10 : 8, 1, isWide ? 10 : 8, 2),
              child: Row(
                children: [
                  InkWell(
                    key: const Key('pos_retract_toolbar_btn'),
                    borderRadius: BorderRadius.circular(999),
                    onTap: () {
                      setState(() => _retractToolbarBar = false);
                      _updatePosPref('pos_retract_toolbar_bar', false);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                      decoration: BoxDecoration(
                        color: skin.surface2,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: skin.hairline),
                      ),
                      child: Text(
                        'Slabs & Layouts ▼',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: skin.muted),
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'Card:',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: skin.muted),
                  ),
                  SizedBox(
                    width: isWide ? 130 : 96,
                    height: 24,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2.5,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
                      ),
                      child: Slider(
                        key: const Key('pos_quick_card_size_slider'),
                        value: ((_dimsForPreset(effective.resolvedPreset).cardMinWidthPx / 126.0) * 100).clamp(60.0, 140.0),
                        min: 60,
                        max: 140,
                        divisions: 16,
                        onChanged: (v) {
                          final cur = _dimsForPreset(effective.resolvedPreset);
                          final s = v / 100.0;
                          _saveDimsForPreset(
                            effective.resolvedPreset,
                            cur.copyWith(
                              cardMinWidthPx: (126.0 * s).clamp(84.0, 220.0),
                              cardHeightPx: (78.0 * s).clamp(52.0, 160.0),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  Text(
                    '${((_dimsForPreset(effective.resolvedPreset).cardMinWidthPx / 126.0) * 100).round().clamp(60, 140)}%',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: skin.primary),
                  ),
                ],
              ),
            ),
          if (showRush)
            SizedBox(
              height: 30,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.fromLTRB(isWide ? 10 : 8, 0, isWide ? 10 : 8, 3),
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.bolt_rounded, size: 14, color: skin.primary),
                      const SizedBox(width: 2),
                      Text(
                        'Rush Hour Super-Fast',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: skin.primary),
                      ),
                    ],
                  ),
                  const SizedBox(width: 8),
                  for (final item in topSellers) ...[
                    Builder(
                      builder: (_) {
                        final qty = cartQuantities[item.id] ?? 0;
                        final livePrice = posState.priceForProduct(item);
                        final qtyTxt = (qty - qty.roundToDouble()).abs() < 0.001
                            ? qty.round().toString()
                            : qty.toStringAsFixed(2);
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: InkWell(
                            onTap: () => ref.read(posNotifierProvider.notifier).addProduct(item),
                            borderRadius: BorderRadius.circular(999),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                              decoration: BoxDecoration(
                                color: qty > 0 ? skin.primary.withValues(alpha: 0.12) : skin.surface2,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: qty > 0 ? skin.primary : skin.hairline,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '${item.name} · ${_currency.format(livePrice)}${qty > 0 ? ' (${qtyTxt}x)' : ''}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: skin.ink,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(Icons.add_circle_rounded, size: 14, color: skin.primary),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCategoryTopBar({
    required RippleSkin skin,
    required PosTerminalState posState,
    required PosBootstrapData? bootstrap,
  }) {
    final categories = bootstrap?.categories ?? const [];
    if (categories.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      key: const Key('pos_category_top_bar'),
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        children: [
          ChoiceChip(
            label: const Text('All', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
            visualDensity: VisualDensity.compact,
            selected: posState.selectedCategoryId == null,
            onSelected: (_) => ref.read(posNotifierProvider.notifier).setCategory(null),
          ),
          const SizedBox(width: 6),
          for (final cat in categories) ...[
            Builder(
              builder: (_) {
                final catBg = _effectiveCategoryColor(cat);
                final sel = posState.selectedCategoryId == cat.id;
                return ChoiceChip(
                  label: Text(
                    cat.name,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: catBg != null && sel ? Colors.white : null,
                    ),
                  ),
                  selectedColor: catBg,
                  backgroundColor: catBg?.withValues(alpha: 0.14),
                  visualDensity: VisualDensity.compact,
                  selected: sel,
                  onSelected: (_) => ref.read(posNotifierProvider.notifier).setCategory(cat.id),
                );
              },
            ),
            const SizedBox(width: 6),
          ],
        ],
      ),
    );
  }

  Widget _buildCategorySideRail({
    required RippleSkin skin,
    required PosTerminalState posState,
    required PosBootstrapData? bootstrap,
    required bool isTablet,
    bool isRightSide = false,
    double? railWidthOverride,
    EdgeInsetsGeometry margin = EdgeInsets.zero,
  }) {
    final categories = bootstrap?.categories ?? const [];
    final railWidth = railWidthOverride ?? (isTablet ? 114.0 : 84.0);
    final sidebarBg = PosColorTheme.parseHex(_effectiveColorTheme(bootstrap).sidebarBg);
    return Container(
      width: railWidth,
      margin: margin,
      decoration: BoxDecoration(
        color: sidebarBg ?? skin.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: skin.hairline),
      ),
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        children: [
          _buildSideCategoryTab(
            skin: skin,
            label: 'All',
            selected: posState.selectedCategoryId == null,
            onTap: () => ref.read(posNotifierProvider.notifier).setCategory(null),
          ),
          for (final cat in categories) ...[
            const SizedBox(height: 6),
            _buildSideCategoryTab(
              skin: skin,
              label: cat.name,
              selected: posState.selectedCategoryId == cat.id,
              customColor: _effectiveCategoryColor(cat),
              onTap: () => ref.read(posNotifierProvider.notifier).setCategory(cat.id),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSideCategoryTab({
    required RippleSkin skin,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    Color? customColor,
  }) {
    final activeColor = customColor ?? skin.primary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? activeColor.withValues(alpha: 0.16)
              : (customColor != null ? customColor.withValues(alpha: 0.08) : skin.surface2.withValues(alpha: 0.45)),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? activeColor : (customColor?.withValues(alpha: 0.45) ?? skin.hairline),
            width: selected ? 1.8 : 1.0,
          ),
        ),
        child: Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected ? activeColor : skin.ink,
            height: 1.2,
          ),
        ),
      ),
    );
  }

  Widget _buildCatalogBody({
    required RippleSkin skin,
    required PosTerminalState posState,
    required List<PosProduct> products,
    required Map<int, double> cartQuantities,
    required int crossAxisCount,
    required PosCardDensity density,
    double? customCardHeightPx,
  }) {
    if (posState.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (products.isEmpty) {
      return Center(
        child: Text(
          posState.errorMessage ?? 'No products available in this company catalog.',
          style: AppTypography.body.copyWith(color: skin.muted),
          textAlign: TextAlign.center,
        ),
      );
    }

    if (density == PosCardDensity.listRows) {
      return ListView.separated(
        key: const Key('pos_catalog_list_view'),
        padding: const EdgeInsets.only(bottom: 8),
        itemCount: products.length,
        separatorBuilder: (_, __) => const SizedBox(height: 6),
        itemBuilder: (_, idx) {
          final item = products[idx];
          final qty = cartQuantities[item.id] ?? 0;
          final livePrice = posState.priceForProduct(item);
          final soldOut = !item.isAvailable;
          final qtyTxt = (qty - qty.roundToDouble()).abs() < 0.001
              ? qty.round().toString()
              : qty.toStringAsFixed(2);
          return InkWell(
            onTap: soldOut ? null : () => ref.read(posNotifierProvider.notifier).addProduct(item),
            onLongPress: () => _toggleProduct86(item),
            borderRadius: BorderRadius.circular(12),
            child: Opacity(
              opacity: soldOut ? 0.58 : 1.0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: skin.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: qty > 0 ? skin.primary : skin.hairline,
                    width: qty > 0 ? 1.8 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    if (item.code.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                        decoration: BoxDecoration(
                          color: skin.surface2,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          item.code,
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: skin.muted),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: skin.ink),
                          ),
                          Text(
                            soldOut
                                ? 'Sold Out'
                                : (item.type == 'service' ? 'Prep Item' : '${item.stockQty.toStringAsFixed(0)} in stock'),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: soldOut ? AppColors.danger : skin.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _currencyExact.format(livePrice),
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: skin.primary),
                    ),
                    const SizedBox(width: 8),
                    if (qty > 0)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          InkWell(
                            onTap: () => ref.read(posNotifierProvider.notifier).decrementItem(item.id),
                            child: Icon(Icons.remove_circle_outline_rounded, size: 22, color: skin.primary),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Text(qtyTxt, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: skin.ink)),
                          ),
                          InkWell(
                            onTap: () => ref.read(posNotifierProvider.notifier).incrementItem(item.id),
                            child: Icon(Icons.add_circle_rounded, size: 22, color: skin.primary),
                          ),
                        ],
                      )
                    else
                      Icon(
                        soldOut ? Icons.block_rounded : Icons.add_circle_outline_rounded,
                        size: 22,
                        color: soldOut ? AppColors.danger : skin.primary,
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    }

    final (double defaultH, double budget) = switch (density) {
      PosCardDensity.micro => (58.0, 34.0),
      PosCardDensity.large => (108.0, 74.0),
      PosCardDensity.standard => (92.0, 66.0),
      _ => (74.0, 46.0),
    };
    final baseH = customCardHeightPx ?? defaultH;

    return GridView.builder(
      padding: const EdgeInsets.only(bottom: 8),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        crossAxisSpacing: density == PosCardDensity.micro ? 6 : 8,
        mainAxisSpacing: density == PosCardDensity.micro ? 6 : 8,
        mainAxisExtent: rippleGridTileExtent(
          context,
          baseHeight: baseH,
          textBudget: budget,
        ),
      ),
      itemCount: products.length,
      itemBuilder: (_, idx) {
        final item = products[idx];
        final qty = cartQuantities[item.id] ?? 0;
        final bootstrap = posState.bootstrap;
        final colorTheme = _effectiveColorTheme(bootstrap);
        return _PosProductCard(
          product: item,
          displayPrice: posState.priceForProduct(item),
          qtyInCart: qty,
          currency: _currency,
          density: density,
          customCardBg: PosColorTheme.parseHex(colorTheme.cardBg),
          customAccent: _effectiveProductColor(item, bootstrap),
          onAdd: () => ref.read(posNotifierProvider.notifier).addProduct(item),
          onIncrement: () => ref.read(posNotifierProvider.notifier).incrementItem(item.id),
          onDecrement: () => ref.read(posNotifierProvider.notifier).decrementItem(item.id),
          onToggle86: () => _toggleProduct86(item),
        );
      },
    );
  }

  Widget _buildCatalogWorkspace({
    required RippleSkin skin,
    required PosTerminalState posState,
    required PosBootstrapData? bootstrap,
    required List<PosProduct> products,
    required Map<int, double> cartQuantities,
    required EffectivePosLayout effective,
    bool suppressRailForThreeCol = false,
    EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(8, 6, 6, 8),
  }) {
    final hasCategories = (bootstrap?.categories ?? []).isNotEmpty;
    final showTopCats = hasCategories && effective.categoryPlacement == PosCategoryPlacement.topBar;
    final showLeftRail = !suppressRailForThreeCol && hasCategories && effective.categoryPlacement == PosCategoryPlacement.leftRail;
    final showRightRail = !suppressRailForThreeCol && hasCategories && effective.categoryPlacement == PosCategoryPlacement.rightRail;

    return Padding(
      key: const Key('pos_catalog_workspace'),
      padding: padding,
      child: Column(
        children: [
          if (showTopCats) ...[
            _buildCategoryTopBar(skin: skin, posState: posState, bootstrap: bootstrap),
            const SizedBox(height: 4),
          ],
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showLeftRail) ...[
                  _buildCategorySideRail(
                    skin: skin,
                    posState: posState,
                    bootstrap: bootstrap,
                    isTablet: effective.useSplitTicket,
                    railWidthOverride: effective.catRailWidthPx,
                    isRightSide: false,
                  ),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: _buildCatalogBody(
                    skin: skin,
                    posState: posState,
                    products: products,
                    cartQuantities: cartQuantities,
                    crossAxisCount: effective.catalogColumns,
                    density: effective.cardDensity,
                    customCardHeightPx: _layoutDims.containsKey(effective.resolvedPreset.id)
                        ? effective.cardHeightPx
                        : null,
                  ),
                ),
                if (showRightRail) ...[
                  const SizedBox(width: 6),
                  _buildCategorySideRail(
                    skin: skin,
                    posState: posState,
                    bootstrap: bootstrap,
                    isTablet: effective.useSplitTicket,
                    railWidthOverride: effective.catRailWidthPx,
                    isRightSide: true,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactPhoneLayout({
    required BuildContext context,
    required RippleSkin skin,
    required PosTerminalState posState,
    required PosBootstrapData? bootstrap,
    required List<PosProduct> products,
    required List<PosProduct> topSellers,
    required Map<int, double> cartQuantities,
    required String selectedCustomerName,
    required String? selectedTableName,
    required EffectivePosLayout effective,
    required double maxWidth,
  }) {
    final phoneCols = maxWidth >= 540
        ? (effective.cardDensity == PosCardDensity.micro ? 4 : 3)
        : (effective.cardDensity == PosCardDensity.micro ? 3 : 2);
    final phoneEffective = EffectivePosLayout(
      requestedPreset: effective.requestedPreset,
      resolvedPreset: effective.resolvedPreset,
      displayProfile: effective.displayProfile,
      ticketSide: effective.ticketSide,
      categoryPlacement: effective.categoryPlacement,
      cardDensity: effective.cardDensity,
      useSplitTicket: false,
      useThreeColumn: false,
      ticketFraction: effective.ticketFraction,
      catalogColumns: effective.cardDensity == PosCardDensity.listRows ? 1 : phoneCols,
      emphasizeBarcode: effective.emphasizeBarcode,
      minimalChrome: effective.minimalChrome,
    );

    return Column(
      children: [
        if (posState.billTabs.length > 1 || posState.cart.isNotEmpty)
          _buildBillTabsBar(skin, posState),
        Expanded(
          child: _buildCatalogWorkspace(
            skin: skin,
            posState: posState,
            bootstrap: bootstrap,
            products: products,
            cartQuantities: cartQuantities,
            effective: phoneEffective,
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
          ),
        ),
        if (posState.cart.isNotEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            decoration: BoxDecoration(
              color: skin.surface,
              border: Border(top: BorderSide(color: skin.hairline)),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          '${posState.totalItemsCount} items · ${posState.priceTier}${posState.resumingOrderId != null ? ' · Resuming Held' : ''}',
                          style: AppTypography.label.copyWith(color: skin.muted),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.tune_rounded, size: 19),
                            tooltip: 'Edit Qty / Kitchen Notes',
                            onPressed: posState.cart.isEmpty
                                ? null
                                : () => _showCartLineModifierSheet(posState.cart.last),
                          ),
                          Text(
                            _currencyExact.format(posState.grandTotal),
                            style: AppTypography.numberCard.copyWith(color: skin.ink),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline_rounded, size: 20),
                            tooltip: 'Clear Cart',
                            onPressed: () => ref.read(posNotifierProvider.notifier).clearCart(),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: posState.isSubmitting ? null : _holdBill,
                          icon: Icon(
                            posState.kotFirstMode ? Icons.restaurant_menu_rounded : Icons.pause_circle_outline_rounded,
                            size: 18,
                          ),
                          label: Text(posState.kotFirstMode ? 'Fire KOT' : 'Hold'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton.icon(
                          onPressed: posState.isSubmitting ? null : _openCheckoutSheet,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: skin.action,
                            foregroundColor: skin.actionInk,
                          ),
                          icon: const Icon(Icons.payments_rounded, size: 18),
                          label: Text(
                            posState.isSubmitting
                                ? 'Posting...'
                                : 'Pay ${_currencyExact.format(posState.grandTotal)}',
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
    );
  }

  Widget _buildBottomDockKioskLayout({
    required BuildContext context,
    required RippleSkin skin,
    required PosTerminalState posState,
    required PosBootstrapData? bootstrap,
    required List<PosProduct> products,
    required List<PosProduct> topSellers,
    required Map<int, double> cartQuantities,
    required String selectedCustomerName,
    required String? selectedTableName,
    required EffectivePosLayout effective,
    required double maxWidth,
  }) {
    final methods = bootstrap?.paymentMethods ?? const ['Cash', 'UPI', 'Card', 'Credit'];
    final orderTypeLabel = switch (posState.orderType) {
      'takeaway' => 'Takeaway',
      'delivery' => 'Delivery',
      _ => 'Dine-In',
    };
    final kioskCols = effective.cardDensity == PosCardDensity.listRows
        ? 1
        : (maxWidth / (effective.cardDensity == PosCardDensity.micro ? 120 : 155)).floor().clamp(2, 6);
    final catalogEffective = EffectivePosLayout(
      requestedPreset: effective.requestedPreset,
      resolvedPreset: effective.resolvedPreset,
      displayProfile: effective.displayProfile,
      ticketSide: effective.ticketSide,
      categoryPlacement: effective.categoryPlacement,
      cardDensity: effective.cardDensity,
      useSplitTicket: false,
      useThreeColumn: false,
      ticketFraction: effective.ticketFraction,
      catalogColumns: kioskCols,
      emphasizeBarcode: effective.emphasizeBarcode,
      minimalChrome: effective.minimalChrome,
    );

    final dockFlex = effective.bottomDockHeightPct.round().clamp(18, 70);
    final menuFlex = (100 - dockFlex).clamp(30, 82);

    if (!_showCartPane) {
      return Column(
        key: const Key('pos_bottom_dock_kiosk_layout'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: ActionChip(
                avatar: Icon(Icons.shopping_cart_rounded, size: 15, color: skin.primary),
                label: Text('Show Order Ticket (${posState.totalItemsCount} items)'),
                onPressed: () {
                  setState(() => _showCartPane = true);
                  _updatePosPref('pos_show_cart_pane', true);
                },
              ),
            ),
          ),
          Expanded(
            child: _buildCatalogWorkspace(
              skin: skin,
              posState: posState,
              bootstrap: bootstrap,
              products: products,
              cartQuantities: cartQuantities,
              effective: catalogEffective,
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
            ),
          ),
        ],
      );
    }

    return LayoutBuilder(
      key: const Key('pos_bottom_dock_kiosk_layout'),
      builder: (context, box) {
        final totalH = box.maxHeight.isFinite && box.maxHeight > 200 ? box.maxHeight : 760.0;
        return Column(
          children: [
            Expanded(
              flex: menuFlex,
              child: _buildCatalogWorkspace(
                skin: skin,
                posState: posState,
                bootstrap: bootstrap,
                products: products,
                cartQuantities: cartQuantities,
                effective: catalogEffective,
                padding: const EdgeInsets.fromLTRB(10, 6, 10, 2),
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate: (details) {
                final curDims = _dimsForPreset(effective.resolvedPreset);
                final deltaPct = (-details.delta.dy / totalH) * 100.0;
                final nextPct = (curDims.bottomDockHeightPct + deltaPct).clamp(20.0, 68.0);
                _saveDimsForPreset(
                  effective.resolvedPreset,
                  curDims.copyWith(bottomDockHeightPct: nextPct),
                );
              },
              child: Container(
                height: 12,
                alignment: Alignment.center,
                child: Container(
                  width: 52,
                  height: 4,
                  decoration: BoxDecoration(
                    color: skin.hairline,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            ),
            Expanded(
              flex: dockFlex,
              child: Container(
                key: const Key('pos_order_ticket_pane'),
                margin: const EdgeInsets.fromLTRB(12, 2, 12, 10),
                decoration: BoxDecoration(
                  color: skin.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: skin.hairline),
                ),
            child: Column(
              children: [
                _buildBillTabsBar(skin, posState),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 5, 6, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Order Ticket (${posState.totalItemsCount} items · $orderTypeLabel · $selectedCustomerName)',
                          style: AppTypography.label.copyWith(color: skin.ink, fontWeight: FontWeight.w800),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        _currencyExact.format(posState.grandTotal),
                        style: AppTypography.numberCard.copyWith(color: skin.primary, fontSize: 18),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.delete_outline_rounded, size: 18),
                        tooltip: 'Clear Cart',
                        onPressed: posState.cart.isEmpty
                            ? null
                            : () => ref.read(posNotifierProvider.notifier).clearCart(),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: skin.hairline),
                Expanded(
                  child: maxWidth >= 660
                      ? Row(
                          children: [
                            Expanded(
                              flex: 54,
                              child: _buildTicketItemsList(skin: skin, posState: posState, compact: true),
                            ),
                            VerticalDivider(width: 1, color: skin.hairline),
                            Expanded(
                              flex: 46,
                              child: SingleChildScrollView(
                                padding: const EdgeInsets.all(10),
                                child: _buildTicketControlsFooter(
                                  skin: skin,
                                  posState: posState,
                                  methods: methods,
                                  compactDock: true,
                                ),
                              ),
                            ),
                          ],
                        )
                      : Column(
                          children: [
                            Expanded(
                              child: _buildTicketItemsList(skin: skin, posState: posState, compact: true),
                            ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: (posState.cart.isEmpty || posState.isSubmitting) ? null : _holdBill,
                                      child: const Text('Hold', style: TextStyle(fontSize: 12)),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    flex: 2,
                                    child: ElevatedButton.icon(
                                      onPressed: (posState.cart.isEmpty || posState.isSubmitting)
                                          ? null
                                          : () => _quickPayTablet(posState),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: skin.action,
                                        foregroundColor: skin.actionInk,
                                      ),
                                      icon: const Icon(Icons.payments_rounded, size: 17),
                                      label: Text('Pay ${_currencyExact.format(posState.grandTotal)}'),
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
      ],
    );
      },
    );
  }

  Widget _buildTabletSplitLayout({
    required BuildContext context,
    required RippleSkin skin,
    required PosTerminalState posState,
    required PosBootstrapData? bootstrap,
    required List<PosProduct> products,
    required List<PosProduct> topSellers,
    required Map<int, double> cartQuantities,
    required String selectedCustomerName,
    required String? selectedTableName,
    required EffectivePosLayout effective,
    required double maxWidth,
  }) {
    final hasCategories = _showCategories && (bootstrap?.categories ?? []).isNotEmpty;
    if (!_showCartPane) {
      return Column(
        key: Key(effective.ticketSide == PosTicketSide.left
            ? 'pos_split_left_ticket'
            : 'pos_split_right_ticket'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: ActionChip(
                avatar: Icon(Icons.shopping_cart_rounded, size: 15, color: skin.primary),
                label: Text('Show Order Ticket (${posState.totalItemsCount} items)'),
                onPressed: () {
                  setState(() => _showCartPane = true);
                  _updatePosPref('pos_show_cart_pane', true);
                },
              ),
            ),
          ),
          Expanded(
            child: _buildCatalogWorkspace(
              skin: skin,
              posState: posState,
              bootstrap: bootstrap,
              products: products,
              cartQuantities: cartQuantities,
              effective: effective,
              suppressRailForThreeCol: false,
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
            ),
          ),
        ],
      );
    }

    final ticketWidth = (maxWidth * effective.ticketFraction).clamp(240.0, maxWidth * 0.62);

    final ticketPane = _buildTicketPane(
      skin: skin,
      posState: posState,
      bootstrap: bootstrap,
      selectedCustomerName: selectedCustomerName,
      selectedTableName: selectedTableName,
      width: ticketWidth,
      margin: effective.ticketSide == PosTicketSide.left
          ? const EdgeInsets.fromLTRB(10, 6, 2, 8)
          : const EdgeInsets.fromLTRB(2, 6, 10, 8),
    );

    final verticalResizer = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (details) {
        final curDims = _dimsForPreset(effective.resolvedPreset);
        final sign = effective.ticketSide == PosTicketSide.left ? 1.0 : -1.0;
        final deltaPct = (details.delta.dx * sign / maxWidth) * 100.0;
        final nextPct = (curDims.ticketWidthPct + deltaPct).clamp(22.0, 60.0);
        _saveDimsForPreset(
          effective.resolvedPreset,
          curDims.copyWith(ticketWidthPct: nextPct),
        );
      },
      child: Container(
        width: 10,
        alignment: Alignment.center,
        child: Container(
          width: 3.5,
          height: 44,
          decoration: BoxDecoration(
            color: skin.hairline,
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      ),
    );

    final catalogPane = Expanded(
      child: _buildCatalogWorkspace(
        skin: skin,
        posState: posState,
        bootstrap: bootstrap,
        products: products,
        cartQuantities: cartQuantities,
        effective: effective,
        suppressRailForThreeCol: effective.useThreeColumn,
        padding: effective.ticketSide == PosTicketSide.left
            ? const EdgeInsets.fromLTRB(2, 6, 10, 8)
            : const EdgeInsets.fromLTRB(10, 6, 2, 8),
      ),
    );

    if (effective.useThreeColumn && hasCategories) {
      final railPane = _buildCategorySideRail(
        skin: skin,
        posState: posState,
        bootstrap: bootstrap,
        isTablet: true,
        railWidthOverride: effective.catRailWidthPx,
        isRightSide: effective.ticketSide == PosTicketSide.left,
        margin: effective.ticketSide == PosTicketSide.left
            ? const EdgeInsets.fromLTRB(0, 6, 10, 8)
            : const EdgeInsets.fromLTRB(10, 6, 0, 8),
      );
      return Row(
        key: const Key('pos_three_col_layout'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: effective.ticketSide == PosTicketSide.left
            ? [ticketPane, verticalResizer, catalogPane, railPane]
            : [railPane, catalogPane, verticalResizer, ticketPane],
      );
    }

    return Row(
      key: Key(effective.ticketSide == PosTicketSide.left
          ? 'pos_split_left_ticket'
          : 'pos_split_right_ticket'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: effective.ticketSide == PosTicketSide.left
          ? [ticketPane, verticalResizer, catalogPane]
          : [catalogPane, verticalResizer, ticketPane],
    );
  }

  Widget _buildTicketPane({
    required RippleSkin skin,
    required PosTerminalState posState,
    required PosBootstrapData? bootstrap,
    required String selectedCustomerName,
    required String? selectedTableName,
    required double width,
    required EdgeInsets margin,
  }) {
    final methods = bootstrap?.paymentMethods ?? const ['Cash', 'UPI', 'Card', 'Credit'];
    final orderTypeLabel = switch (posState.orderType) {
      'takeaway' => 'Takeaway',
      'delivery' => 'Delivery',
      _ => 'Dine-In',
    };

    if (_lastSyncedTabIndex != posState.activeBillTabIndex) {
      _lastSyncedTabIndex = posState.activeBillTabIndex;
      _tabletDiscountController.text = posState.orderDiscount == 0 ? '0' : posState.orderDiscount.toStringAsFixed(0);
      _tabletPackingController.text = posState.packingCharge == 0 ? '0' : posState.packingCharge.toStringAsFixed(0);
    }

    final showHeader = _isCartElementVisible('cart_header');
    final showItems = _isCartElementVisible('cart_items');
    final headerIdx = _cartElements.indexWhere((e) => e.id == 'cart_header');
    final itemsIdx = _cartElements.indexWhere((e) => e.id == 'cart_items');
    final itemsAboveHeader = showHeader && showItems && itemsIdx >= 0 && headerIdx >= 0 && itemsIdx < headerIdx;

    final tabsStrip = _buildBillTabsBar(skin, posState);

    final headerWidget = Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 6, 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        'Current Order Ticket',
                        style: AppTypography.section.copyWith(color: skin.ink, fontSize: 13.5),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                      decoration: BoxDecoration(
                        color: AppColors.rippleHoney.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(skin.pillRadius),
                      ),
                      child: Text(
                        '${posState.totalItemsCount} items',
                        style: AppTypography.caption.copyWith(
                          color: skin.primary,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  '$orderTypeLabel · ${selectedTableName ?? 'Counter'} · $selectedCustomerName',
                  style: AppTypography.caption.copyWith(color: skin.muted, fontSize: 10.5),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 30, height: 30),
            icon: const Icon(Icons.aspect_ratio_rounded, size: 17),
            tooltip: 'Customize Cart Size & Elements',
            onPressed: () => _showCustomizePosSheet(initialTabIndex: 1),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 30, height: 30),
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            tooltip: 'Clear Cart',
            onPressed: posState.cart.isEmpty
                ? null
                : () => ref.read(posNotifierProvider.notifier).clearCart(),
          ),
        ],
      ),
    );

    final itemsWidget = Expanded(
      child: _buildTicketItemsList(skin: skin, posState: posState, compact: false),
    );

    final topChildren = <Widget>[
      tabsStrip,
      if (itemsAboveHeader) ...[
        itemsWidget,
        Divider(height: 1, color: skin.hairline),
        headerWidget,
      ] else ...[
        if (showHeader) ...[
          headerWidget,
          Divider(height: 1, color: skin.hairline),
        ],
        if (showItems) itemsWidget,
      ],
      if (!showItems) const Spacer(),
    ];

    return Container(
      key: const Key('pos_order_ticket_pane'),
      width: width,
      margin: margin,
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: skin.hairline),
      ),
      child: LayoutBuilder(
        builder: (context, paneConstraints) {
          final paneH = paneConstraints.maxHeight.isFinite ? paneConstraints.maxHeight : 640.0;
          final footerMaxH = showItems ? (paneH * 0.55).clamp(140.0, 430.0) : (paneH * 0.85).clamp(160.0, 620.0);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...topChildren,
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: footerMaxH),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                  decoration: BoxDecoration(
                    color: skin.surface2,
                    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(18)),
                  ),
                  child: SingleChildScrollView(
                    child: _buildTicketControlsFooter(
                      skin: skin,
                      posState: posState,
                      methods: methods,
                      compactDock: false,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTicketItemsList({
    required RippleSkin skin,
    required PosTerminalState posState,
    required bool compact,
  }) {
    if (posState.cart.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.shopping_basket_outlined, size: compact ? 24 : 32, color: skin.muted),
              const SizedBox(height: 6),
              Text(
                'Tap any menu item to build bill',
                style: AppTypography.bodyMedium.copyWith(color: skin.ink),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(
                'Supports Dine-In KOT, Hold Bill & Split Tender',
                style: AppTypography.caption.copyWith(color: skin.muted),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 16, vertical: compact ? 6 : 10),
      itemCount: posState.cart.length,
      separatorBuilder: (_, __) => Divider(height: compact ? 8 : 14, color: skin.hairline),
      itemBuilder: (_, idx) {
        final line = posState.cart[idx];
        return InkWell(
          onTap: () => _showCartLineModifierSheet(line),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        line.product.name,
                        style: AppTypography.label.copyWith(
                          color: skin.ink,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              '${_currencyExact.format(line.unitPrice)} each',
                              style: AppTypography.caption.copyWith(
                                color: (line.unitPriceOverride != null &&
                                        (line.unitPriceOverride! - line.product.price).abs() > 0.01)
                                    ? AppColors.warning
                                    : skin.primary,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(Icons.edit_rounded, size: 11, color: skin.muted),
                          Flexible(
                            child: Text(
                              line.note != null && line.note!.isNotEmpty
                                  ? ' · ${line.note}'
                                  : ' · Tap to edit price / note',
                              style: AppTypography.caption.copyWith(
                                color: line.note != null && line.note!.isNotEmpty ? skin.primary : skin.muted,
                                fontSize: 11,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.remove_circle_outline_rounded, size: 20, color: skin.primary),
                      onPressed: () => ref
                          .read(posNotifierProvider.notifier)
                          .decrementItem(line.product.id),
                    ),
                    InkWell(
                      onTap: () => _showCartLineModifierSheet(line),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                        child: Text(
                          line.qtyLabel,
                          style: AppTypography.label.copyWith(
                            color: skin.ink,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.add_circle_rounded, size: 20, color: skin.primary),
                      onPressed: () => ref
                          .read(posNotifierProvider.notifier)
                          .incrementItem(line.product.id),
                    ),
                  ],
                ),
                SizedBox(
                  width: 68,
                  child: Text(
                    _currencyExact.format(line.lineTotal),
                    textAlign: TextAlign.right,
                    style: AppTypography.label.copyWith(
                      color: skin.ink,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTicketControlsFooter({
    required RippleSkin skin,
    required PosTerminalState posState,
    required List<String> methods,
    required bool compactDock,
  }) {
    Widget? buildFooterElement(String id) {
      if (id == 'cart_subtotal') {
        if (!compactDock && _collapseCartCharges) return null;
        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'Subtotal (${posState.priceTier})',
                  style: AppTypography.caption.copyWith(color: skin.muted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _currencyExact.format(posState.subtotal),
                style: AppTypography.label.copyWith(color: skin.ink),
              ),
            ],
          ),
        );
      }
      if (id == 'cart_discount') {
        if (compactDock || _collapseCartCharges) return null;
        return Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'Order Discount (₹)',
                  style: AppTypography.caption.copyWith(color: skin.muted),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 84,
                height: 26,
                child: TextField(
                  controller: _tabletDiscountController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.right,
                  style: AppTypography.label.copyWith(color: skin.ink, fontSize: 12),
                  decoration: const InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                  ),
                  onChanged: (v) {
                    final d = double.tryParse(v.trim()) ?? 0;
                    ref.read(posNotifierProvider.notifier).setOrderDiscount(d);
                  },
                ),
              ),
            ],
          ),
        );
      }
      if (id == 'cart_packing') {
        if (compactDock || _collapseCartCharges) return null;
        return Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'Packing / Parcel (₹)',
                  style: AppTypography.caption.copyWith(color: skin.muted),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 84,
                height: 26,
                child: TextField(
                  controller: _tabletPackingController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.right,
                  style: AppTypography.label.copyWith(color: skin.ink, fontSize: 12),
                  decoration: const InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                  ),
                  onChanged: (v) {
                    final p = double.tryParse(v.trim()) ?? 0;
                    ref.read(posNotifierProvider.notifier).setPackingCharge(p);
                  },
                ),
              ),
            ],
          ),
        );
      }
      if (id == 'cart_roundoff') {
        if (compactDock || _collapseCartCharges) return null;
        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        'Auto Round-Off',
                        style: AppTypography.caption.copyWith(color: skin.muted),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Switch.adaptive(
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      value: posState.autoRoundOff,
                      onChanged: (v) => ref.read(posNotifierProvider.notifier).setAutoRoundOff(v),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Text(
                posState.autoRoundOff
                    ? '${posState.roundOffAmount >= 0 ? '+' : ''}${posState.roundOffAmount.toStringAsFixed(2)}'
                    : '₹0.00',
                style: AppTypography.caption.copyWith(color: skin.muted, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        );
      }
      if (id == 'cart_grand_total') {
        if (compactDock) return null;
        return Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        'Total',
                        style: AppTypography.bodyMedium.copyWith(color: skin.ink, fontSize: 13.5),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () async {
                        final next = !_collapseCartCharges;
                        setState(() => _collapseCartCharges = next);
                        await _updatePosPref('pos_collapse_charges', next);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: skin.primary.withValues(alpha: 0.09),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          _collapseCartCharges ? 'Disc / Tax ▸' : 'Disc / Tax ▾',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: skin.primary,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Text(
                _currencyExact.format(posState.grandTotal),
                style: AppTypography.numberCard.copyWith(color: skin.primary, fontSize: 19),
              ),
            ],
          ),
        );
      }
      if (id == 'cart_tender') {
        // Rendered inline inside cart_actions row for single-line sleek footer
        return null;
      }
      if (id == 'cart_actions') {
        final showTenderInline = _isCartElementVisible('cart_tender');
        final fastMethods = methods.where((m) => m == 'Cash' || m == 'UPI' || m == 'Credit').toList();
        final activeFastMethods = fastMethods.isNotEmpty ? fastMethods : const ['Cash', 'UPI', 'Credit'];
        if (!activeFastMethods.contains(_tabletTenderMethod)) {
          _tabletTenderMethod = activeFastMethods.first;
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (showTenderInline)
                for (final m in activeFastMethods)
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    label: Text(m, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700)),
                    selected: _tabletTenderMethod == m,
                    onSelected: (_) => setState(() => _tabletTenderMethod = m),
                  ),
              OutlinedButton.icon(
                onPressed: (posState.cart.isEmpty || posState.isSubmitting) ? null : _holdBill,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: Icon(
                  posState.kotFirstMode ? Icons.restaurant_menu_rounded : Icons.pause_circle_outline_rounded,
                  size: 13,
                ),
                label: Text(
                  _showKitchen ? (posState.kotFirstMode ? 'KOT' : 'Hold') : 'Hold',
                  style: const TextStyle(fontSize: 10.5),
                ),
              ),
              OutlinedButton.icon(
                key: const Key('pos_instant_print_btn'),
                onPressed: _printLastReceipt,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.print_rounded, size: 13),
                label: const Text('Print', style: TextStyle(fontSize: 10.5)),
              ),
            ],
          ),
        );
      }
      if (id == 'cart_pay') {
        return SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            onPressed: (posState.cart.isEmpty || posState.isSubmitting)
                ? null
                : () => _quickPayTablet(posState),
            style: ElevatedButton.styleFrom(
              backgroundColor: skin.action,
              foregroundColor: skin.actionInk,
              minimumSize: Size(double.infinity, compactDock ? 36 : 40),
            ),
            icon: const Icon(Icons.payments_rounded, size: 17),
            label: Text(
              posState.isSubmitting
                  ? 'Posting...'
                  : 'Pay $_tabletTenderMethod (${_currencyExact.format(posState.grandTotal)})',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
            ),
          ),
        );
      }
      return null;
    }

    final footerWidgets = <Widget>[];
    for (final pref in _cartElements) {
      if (!pref.visible) continue;
      if (pref.id == 'cart_header' || pref.id == 'cart_items') continue;
      final built = buildFooterElement(pref.id);
      if (built != null) footerWidgets.add(built);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (posState.selectedCustomer != null && posState.selectedCustomer!.creditLimit > 0) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: skin.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: skin.hairline),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    '${posState.selectedCustomer!.name} Due: ${_currencyExact.format(posState.selectedCustomer!.dueAmount)} / ${_currencyExact.format(posState.selectedCustomer!.creditLimit)}',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: (_tabletTenderMethod == 'Credit' && posState.isCreditBlocked(0))
                          ? AppColors.danger
                          : skin.muted,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (_tabletTenderMethod == 'Credit' && posState.isCreditBlocked(0))
                  const Text(
                    'LIMIT EXCEEDED',
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: AppColors.danger),
                  ),
              ],
            ),
          ),
        ],
        ...footerWidgets,
      ],
    );
  }

  Widget _buildBillTabsBar(RippleSkin skin, PosTerminalState posState) {
    final tabs = posState.billTabs;
    return Container(
      key: const Key('pos_bill_tabs_bar'),
      padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
      decoration: BoxDecoration(
        color: skin.surface2,
        border: Border(bottom: BorderSide(color: skin.hairline)),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (int i = 0; i < tabs.length; i++) ...[
              Builder(
                builder: (_) {
                  final active = i == posState.activeBillTabIndex;
                  final count = active ? posState.totalItemsCount : tabs[i].totalItemsCount;
                  final badge = count > 0 ? ' ($count)' : '';
                  return Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => ref.read(posNotifierProvider.notifier).switchBillTab(i),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: active ? skin.primary : skin.surface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: active ? skin.primary : skin.hairline),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${tabs[i].label}$badge',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: active ? Colors.white : skin.ink,
                              ),
                            ),
                            if (tabs.length > 1) ...[
                              const SizedBox(width: 4),
                              InkWell(
                                onTap: () => ref.read(posNotifierProvider.notifier).closeBillTab(i),
                                child: Icon(
                                  Icons.close_rounded,
                                  size: 13,
                                  color: active ? Colors.white.withValues(alpha: 0.9) : skin.muted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
            ActionChip(
              key: const Key('pos_add_bill_tab_btn'),
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              avatar: Icon(Icons.add_rounded, size: 14, color: skin.primary),
              label: Text(
                'New Bill',
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: skin.primary),
              ),
              onPressed: () => ref.read(posNotifierProvider.notifier).createNewBillTab(),
            ),
          ],
        ),
      ),
    );
  }
}

class _PosProductCard extends StatelessWidget {
  final PosProduct product;
  final double displayPrice;
  final double qtyInCart;
  final NumberFormat currency;
  final PosCardDensity density;
  final Color? customCardBg;
  final Color? customAccent;
  final VoidCallback onAdd;
  final VoidCallback onIncrement;
  final VoidCallback onDecrement;
  final VoidCallback onToggle86;

  const _PosProductCard({
    required this.product,
    required this.displayPrice,
    required this.qtyInCart,
    required this.currency,
    this.density = PosCardDensity.compact,
    this.customCardBg,
    this.customAccent,
    required this.onAdd,
    required this.onIncrement,
    required this.onDecrement,
    required this.onToggle86,
  });

  bool get _isMicro => density == PosCardDensity.micro;
  bool get _isCompact => density == PosCardDensity.compact || density == PosCardDensity.micro;
  bool get _isLarge => density == PosCardDensity.large;

  String get _qtyBadge {
    final formatted = (qtyInCart - qtyInCart.roundToDouble()).abs() < 0.001
        ? qtyInCart.round().toString()
        : qtyInCart.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    return '$formatted×';
  }

  ({IconData icon, Color color}) _productVisual(RippleSkin skin) {
    final lower = '${product.name} ${product.code} ${product.type}'.toLowerCase();
    if (lower.contains('water') ||
        lower.contains('20l') ||
        lower.contains('jar') ||
        lower.contains('can ')) {
      return (icon: Icons.water_drop_rounded, color: AppColors.aquaPrimary);
    }
    if (lower.contains('chai') ||
        lower.contains('tea') ||
        lower.contains('coffee') ||
        lower.contains('espresso') ||
        lower.contains('latte') ||
        lower.contains('filter')) {
      return (icon: Icons.local_cafe_rounded, color: AppColors.chaiPrimary);
    }
    if (lower.contains('juice') ||
        lower.contains('shake') ||
        lower.contains('soda') ||
        lower.contains('lime') ||
        lower.contains('lassi') ||
        lower.contains('cooler')) {
      return (icon: Icons.local_bar_rounded, color: const Color(0xFF0284C7));
    }
    if (lower.contains('puff') ||
        lower.contains('cake') ||
        lower.contains('bun') ||
        lower.contains('bread') ||
        lower.contains('croissant') ||
        lower.contains('muffin') ||
        lower.contains('bakery')) {
      return (icon: Icons.bakery_dining_rounded, color: const Color(0xFFD97706));
    }
    if (lower.contains('samosa') ||
        lower.contains('sandwich') ||
        lower.contains('burger') ||
        lower.contains('roll') ||
        lower.contains('snack') ||
        lower.contains('vada')) {
      return (icon: Icons.lunch_dining_rounded, color: AppColors.brandEmerald);
    }
    if (product.type == 'service') {
      return (icon: Icons.room_service_rounded, color: AppColors.info);
    }
    return (icon: Icons.local_mall_rounded, color: skin.primary);
  }

  @override
  Widget build(BuildContext context) {
    final skin = RippleSkin.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selected = qtyInCart > 0;
    final soldOut = !product.isAvailable;
    final visual = _productVisual(skin);
    final elAccent = customAccent ?? (selected ? skin.primary : visual.color);
    final tileAccent = selected ? skin.primary : elAccent;
    final baseSurface = customCardBg ?? skin.surface;
    final darkCard = baseSurface.computeLuminance() < 0.35;
    final cardInk = darkCard ? Colors.white : skin.ink;
    final cardMuted = darkCard ? Colors.white70 : skin.muted;
    final radius = _isMicro ? 10.0 : (_isCompact ? 12.0 : skin.cardRadius);
    final pad = _isMicro ? 6.0 : (_isCompact ? 8.0 : (_isLarge ? 13.0 : 11.0));
    final hasCustomTint = customAccent != null;
    final topTintAlpha = hasCustomTint
        ? (selected ? (isDark ? 0.26 : 0.16) : (isDark ? 0.20 : 0.11))
        : (selected ? (isDark ? 0.16 : 0.08) : (isDark ? 0.12 : 0.06));
    final bottomTintAlpha = hasCustomTint
        ? (selected ? (isDark ? 0.14 : 0.08) : (isDark ? 0.10 : 0.04))
        : 0.0;

    return InkWell(
      onTap: soldOut ? null : onAdd,
      onLongPress: onToggle86,
      borderRadius: BorderRadius.circular(radius),
      child: Opacity(
        opacity: soldOut ? 0.58 : 1.0,
        child: Container(
          padding: EdgeInsets.all(pad),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: AlignmentDirectional.topStart,
              end: AlignmentDirectional.bottomEnd,
              colors: [
                Color.alphaBlend(
                  elAccent.withValues(alpha: topTintAlpha),
                  baseSurface,
                ),
                bottomTintAlpha > 0
                    ? Color.alphaBlend(
                        elAccent.withValues(alpha: bottomTintAlpha),
                        baseSurface,
                      )
                    : baseSurface,
              ],
            ),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(
              color: selected
                  ? elAccent
                  : tileAccent.withValues(alpha: hasCustomTint ? 0.45 : (isDark ? 0.24 : 0.16)),
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  if (!_isMicro) ...[
                    RippleIconBadge(
                      icon: visual.icon,
                      accentColor: visual.color,
                      size: _isLarge ? 40 : (_isCompact ? 26 : 36),
                      iconSize: _isLarge ? 21 : (_isCompact ? 14 : 19),
                      radius: _isLarge ? 12 : (_isCompact ? 8 : 11),
                    ),
                    const SizedBox(width: 5),
                  ],
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: _isCompact ? 5 : 7,
                          vertical: _isCompact ? 1.5 : 3,
                        ),
                        decoration: BoxDecoration(
                          color: soldOut
                              ? AppColors.danger.withValues(alpha: 0.14)
                              : (hasCustomTint
                                  ? elAccent.withValues(alpha: 0.16)
                                  : (darkCard ? Colors.white.withValues(alpha: 0.14) : skin.surface2)),
                          borderRadius: BorderRadius.circular(skin.pillRadius),
                        ),
                        child: Text(
                          soldOut
                              ? 'Sold Out'
                              : (_isMicro && product.code.isNotEmpty
                                  ? product.code
                                  : (product.type == 'service'
                                      ? 'Prep'
                                      : '${product.stockQty.toStringAsFixed(0)} left')),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: _isMicro ? 9 : (_isCompact ? 9.5 : 10.5),
                            fontWeight: FontWeight.w700,
                            color: soldOut
                                ? AppColors.danger
                                : (hasCustomTint ? elAccent : cardMuted),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (selected) ...[
                    const SizedBox(width: 4),
                    Container(
                      padding: EdgeInsets.symmetric(horizontal: _isCompact ? 5 : 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: elAccent,
                        borderRadius: BorderRadius.circular(skin.pillRadius),
                      ),
                      child: Text(
                        _qtyBadge,
                        style: TextStyle(
                          fontSize: _isCompact ? 9.5 : 10.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              Text(
                product.name,
                style: AppTypography.bodyMedium.copyWith(
                  color: cardInk,
                  fontSize: _isMicro ? 11.5 : (_isLarge ? 14.5 : (_isCompact ? 12 : 13.5)),
                  height: 1.15,
                ),
                maxLines: _isMicro ? 1 : 2,
                overflow: TextOverflow.ellipsis,
              ),
              if (selected)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      currency.format(displayPrice),
                      style: AppTypography.numberInline.copyWith(
                        color: elAccent,
                        fontSize: _isMicro ? 12 : (_isCompact ? 13 : 14),
                      ),
                    ),
                    Row(
                      children: [
                        InkWell(
                          onTap: onDecrement,
                          child: Icon(Icons.remove_circle_outline_rounded, size: _isMicro ? 17 : (_isCompact ? 19 : 22), color: elAccent),
                        ),
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: onIncrement,
                          child: Icon(Icons.add_circle_rounded, size: _isMicro ? 17 : (_isCompact ? 19 : 22), color: elAccent),
                        ),
                      ],
                    ),
                  ],
                )
              else
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      currency.format(displayPrice),
                      style: AppTypography.numberCard.copyWith(
                        color: hasCustomTint ? elAccent : (darkCard ? Colors.white : skin.primary),
                        fontSize: _isMicro ? 12.5 : (_isLarge ? 18 : (_isCompact ? 14 : 17)),
                      ),
                    ),
                    Icon(
                      soldOut ? Icons.block_rounded : Icons.add_circle_outline_rounded,
                      size: _isMicro ? 15 : (_isCompact ? 17 : 20),
                      color: soldOut ? AppColors.danger : elAccent,
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LayoutMiniWireframe extends StatelessWidget {
  final PosLayoutPreset preset;
  final bool selected;
  final RippleSkin skin;

  const _LayoutMiniWireframe({
    required this.preset,
    required this.selected,
    required this.skin,
  });

  Widget _box(Color color, {double? width, double? height}) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = selected ? skin.primary : skin.muted.withValues(alpha: 0.55);
    final soft = skin.primary.withValues(alpha: selected ? 0.25 : 0.14);
    final frame = Container(
      width: 56,
      height: 46,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: selected ? skin.primary : skin.hairline, width: selected ? 1.5 : 1),
      ),
      child: switch (preset) {
        PosLayoutPreset.leftTicketRightMenu || PosLayoutPreset.barcodeExpress => Row(
            children: [
              _box(accent, width: preset == PosLayoutPreset.barcodeExpress ? 20 : 16),
              const SizedBox(width: 3),
              Expanded(child: _box(soft)),
              if (preset == PosLayoutPreset.leftTicketRightMenu) ...[
                const SizedBox(width: 2),
                _box(skin.hairline, width: 6),
              ],
            ],
          ),
        PosLayoutPreset.widescreenThreeCol => Row(
            children: [
              _box(skin.hairline, width: 9),
              const SizedBox(width: 2),
              Expanded(child: _box(soft)),
              const SizedBox(width: 2),
              _box(accent, width: 15),
            ],
          ),
        PosLayoutPreset.topTabsSpacious => Column(
            children: [
              _box(skin.hairline, height: 6),
              const SizedBox(height: 3),
              Expanded(
                child: Row(
                  children: [
                    Expanded(child: _box(soft)),
                    const SizedBox(width: 3),
                    _box(accent, width: 15),
                  ],
                ),
              ),
            ],
          ),
        PosLayoutPreset.bottomDockKiosk => Column(
            children: [
              Expanded(flex: 6, child: _box(soft)),
              const SizedBox(height: 3),
              Expanded(flex: 4, child: _box(accent)),
            ],
          ),
        PosLayoutPreset.fastListRows => Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _box(soft, height: 7),
                    _box(soft, height: 7),
                    _box(soft, height: 7),
                    _box(soft, height: 7),
                  ],
                ),
              ),
              const SizedBox(width: 3),
              _box(accent, width: 14),
            ],
          ),
        _ => Row(
            children: [
              _box(skin.hairline, width: 7),
              const SizedBox(width: 2),
              Expanded(child: _box(soft)),
              const SizedBox(width: 3),
              _box(accent, width: 15),
            ],
          ),
      },
    );
    return frame;
  }
}

class _CartLineModifierSheet extends ConsumerStatefulWidget {
  final PosCartItem line;

  const _CartLineModifierSheet({required this.line});

  @override
  ConsumerState<_CartLineModifierSheet> createState() => _CartLineModifierSheetState();
}

class _CartLineModifierSheetState extends ConsumerState<_CartLineModifierSheet> {
  static const _presetModifiers = [
    'No Sugar',
    'Less Sugar',
    'Extra Strong',
    'Extra Hot',
    'Parcel Pack',
    'Spicy',
    'No Onion',
    'Low Ice',
  ];
  static const _quickFractions = [0.25, 0.5, 1.0, 1.5, 2.0, 5.0];

  late final TextEditingController _qtyCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _noteCtrl;

  @override
  void initState() {
    super.initState();
    _qtyCtrl = TextEditingController(text: widget.line.qtyLabel);
    _priceCtrl = TextEditingController(text: widget.line.unitPrice.toStringAsFixed(2));
    _noteCtrl = TextEditingController(text: widget.line.note ?? '');
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _priceCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = RippleSkin.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final currentTags = _noteCtrl.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    return Container(
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(skin.heroRadius)),
      ),
      padding: EdgeInsets.fromLTRB(20, 20, 20, bottomInset + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    '${widget.line.product.name} · Line Modifiers',
                    style: AppTypography.title.copyWith(color: skin.ink),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('Fractional / Quick Qty', style: AppTypography.label.copyWith(color: skin.muted)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _quickFractions.map((q) {
                final label = (q - q.roundToDouble()).abs() < 0.001
                    ? q.round().toString()
                    : q.toStringAsFixed(2);
                return ActionChip(
                  label: Text('${label}x'),
                  onPressed: () => setState(() => _qtyCtrl.text = label),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _qtyCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Quantity (e.g. 0.50, 1.5)'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _priceCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Unit Rate (₹)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text('Kitchen Prep Modifiers', style: AppTypography.label.copyWith(color: skin.muted)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _presetModifiers.map((tag) {
                final selected = currentTags.contains(tag);
                return FilterChip(
                  label: Text(tag, style: const TextStyle(fontSize: 12)),
                  selected: selected,
                  onSelected: (v) {
                    setState(() {
                      final next = List<String>.from(currentTags);
                      if (v) {
                        if (!next.contains(tag)) next.add(tag);
                      } else {
                        next.remove(tag);
                      }
                      _noteCtrl.text = next.join(', ');
                    });
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Custom KOT / Line Prep Note',
                hintText: 'e.g. Less oil, separate chutney...',
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      ref.read(posNotifierProvider.notifier).setItemQuantity(widget.line.product.id, 0);
                      Navigator.pop(context);
                    },
                    child: const Text('Remove Item'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: skin.action,
                      foregroundColor: skin.actionInk,
                    ),
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Apply Line Changes'),
                    onPressed: () {
                      final parsedQty = double.tryParse(_qtyCtrl.text.trim()) ?? widget.line.qty;
                      final parsedPrice = double.tryParse(_priceCtrl.text.trim()) ?? widget.line.unitPrice;
                      ref.read(posNotifierProvider.notifier).setItemPriceAndModifiers(
                            widget.line.product.id,
                            qty: parsedQty,
                            unitPriceOverride: parsedPrice,
                            note: _noteCtrl.text,
                          );
                      Navigator.pop(context);
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PosCheckoutSheet extends ConsumerStatefulWidget {
  final PosTerminalState state;
  final List<String> paymentMethods;
  final NumberFormat currencyExact;
  final ValueChanged<PosOrderSummary> onCompleted;

  const _PosCheckoutSheet({
    required this.state,
    required this.paymentMethods,
    required this.currencyExact,
    required this.onCompleted,
  });

  @override
  ConsumerState<_PosCheckoutSheet> createState() => _PosCheckoutSheetState();
}

class _PosCheckoutSheetState extends ConsumerState<_PosCheckoutSheet> {
  late String _primaryMethod;
  bool _splitTender = false;
  late TextEditingController _primaryAmountCtrl;
  late TextEditingController _secondaryAmountCtrl;
  String _secondaryMethod = 'UPI';
  final _discountCtrl = TextEditingController(text: '0');
  final _packingCtrl = TextEditingController(text: '0');

  @override
  void initState() {
    super.initState();
    _primaryMethod = widget.paymentMethods.first;
    if (_primaryMethod == 'UPI' && widget.paymentMethods.contains('Cash')) {
      _secondaryMethod = 'Cash';
    }
    _discountCtrl.text = widget.state.orderDiscount.toStringAsFixed(0);
    _packingCtrl.text = widget.state.packingCharge.toStringAsFixed(0);
    _primaryAmountCtrl = TextEditingController(
      text: widget.state.grandTotal.toStringAsFixed(2),
    );
    _secondaryAmountCtrl = TextEditingController(text: '0.00');
  }

  @override
  void dispose() {
    _primaryAmountCtrl.dispose();
    _secondaryAmountCtrl.dispose();
    _discountCtrl.dispose();
    _packingCtrl.dispose();
    super.dispose();
  }

  Future<void> _confirmAndPost() async {
    final discount = double.tryParse(_discountCtrl.text.trim()) ?? 0;
    final packing = double.tryParse(_packingCtrl.text.trim()) ?? 0;
    final notifier = ref.read(posNotifierProvider.notifier);
    notifier.setOrderDiscount(discount);
    notifier.setPackingCharge(packing);

    final latestState = ref.read(posNotifierProvider);
    final totalDue = latestState.grandTotal;
    final splits = <PosPaymentSplit>[];

    double paidSum = 0;
    if (_primaryMethod == 'Credit') {
      // Credit sale: no immediate payment split; server marks payment_status = 2 (Due).
    } else if (_splitTender) {
      final p1 = double.tryParse(_primaryAmountCtrl.text.trim()) ?? 0;
      final p2 = double.tryParse(_secondaryAmountCtrl.text.trim()) ?? 0;
      if (p1 > 0) splits.add(PosPaymentSplit(method: _primaryMethod, amount: p1));
      if (p2 > 0) splits.add(PosPaymentSplit(method: _secondaryMethod, amount: p2));
      paidSum = p1 + p2;
    } else {
      final paid = double.tryParse(_primaryAmountCtrl.text.trim()) ?? totalDue;
      splits.add(PosPaymentSplit(method: _primaryMethod, amount: paid.toDouble()));
      paidSum = paid.toDouble();
    }

    final shortfall = latestState.customerCreditShortfall(paidSum);
    if (shortfall > 0.01) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Credit Limit Exceeded by ${widget.currencyExact.format(shortfall)}. Collect Cash/UPI before posting.',
          ),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    final res = await notifier.submitOrder(
          hold: false,
          paymentMethod: _primaryMethod,
          payments: splits,
          saleNote: 'Counter POS (${latestState.orderType.toUpperCase()} · ${latestState.priceTier})',
        );
    if (!mounted) return;
    switch (res) {
      case ApiSuccess<PosOrderSummary>(data: final order):
        widget.onCompleted(order);
      case ApiFailure<PosOrderSummary>(failure: final f):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(f.message), backgroundColor: AppColors.danger),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = RippleSkin.of(context);
    final posState = ref.watch(posNotifierProvider);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final customer = posState.selectedCustomer;
    final creditBlocked = posState.isCreditBlocked(_primaryMethod == 'Credit' ? 0 : posState.grandTotal);

    return Container(
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(skin.heroRadius)),
      ),
      padding: EdgeInsets.fromLTRB(20, 20, 20, bottomInset + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Payment & Checkout', style: AppTypography.title.copyWith(color: skin.ink)),
                Text(
                  widget.currencyExact.format(posState.grandTotal),
                  style: AppTypography.numberCard.copyWith(color: skin.primary),
                ),
              ],
            ),
            if (customer != null && customer.creditLimit > 0) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: creditBlocked ? AppColors.danger.withValues(alpha: 0.12) : skin.surface2,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: creditBlocked ? AppColors.danger : skin.hairline),
                ),
                child: Text(
                  creditBlocked
                      ? '${customer.name}: Credit Limit Exceeded (Due ${widget.currencyExact.format(customer.dueAmount)} / Limit ${widget.currencyExact.format(customer.creditLimit)})'
                      : '${customer.name}: Due ${widget.currencyExact.format(customer.dueAmount)} / Limit ${widget.currencyExact.format(customer.creditLimit)}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: creditBlocked ? AppColors.danger : skin.muted,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Text('Primary Tender', style: AppTypography.label.copyWith(color: skin.muted)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: widget.paymentMethods.map((m) {
                return ChoiceChip(
                  label: Text(m),
                  selected: _primaryMethod == m,
                  onSelected: (_) {
                    setState(() {
                      _primaryMethod = m;
                      if (m == 'Credit') {
                        _splitTender = false;
                        _primaryAmountCtrl.text = '0.00';
                      } else if ((double.tryParse(_primaryAmountCtrl.text) ?? 0) == 0) {
                        _primaryAmountCtrl.text = posState.grandTotal.toStringAsFixed(2);
                      }
                    });
                  },
                );
              }).toList(),
            ),
            if (_primaryMethod != 'Credit') ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _primaryAmountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(labelText: '$_primaryMethod Amount (₹)'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _discountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Discount (₹)'),
                      onChanged: (v) {
                        ref.read(posNotifierProvider.notifier).setOrderDiscount(double.tryParse(v.trim()) ?? 0);
                        if (!_splitTender) {
                          _primaryAmountCtrl.text = ref.read(posNotifierProvider).grandTotal.toStringAsFixed(2);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _packingCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Packing (₹)'),
                      onChanged: (v) {
                        ref.read(posNotifierProvider.notifier).setPackingCharge(double.tryParse(v.trim()) ?? 0);
                        if (!_splitTender) {
                          _primaryAmountCtrl.text = ref.read(posNotifierProvider).grandTotal.toStringAsFixed(2);
                        }
                      },
                    ),
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  'Auto Round-Off (${posState.roundOffAmount >= 0 ? '+' : ''}${posState.roundOffAmount.toStringAsFixed(2)})',
                  style: AppTypography.label.copyWith(color: skin.ink),
                ),
                value: posState.autoRoundOff,
                onChanged: (v) {
                  ref.read(posNotifierProvider.notifier).setAutoRoundOff(v);
                  if (!_splitTender) {
                    _primaryAmountCtrl.text = ref.read(posNotifierProvider).grandTotal.toStringAsFixed(2);
                  }
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Split payment across 2 methods', style: AppTypography.label.copyWith(color: skin.ink)),
                value: _splitTender,
                onChanged: (v) {
                  setState(() {
                    _splitTender = v;
                    if (v) {
                      final half = (posState.grandTotal / 2);
                      _primaryAmountCtrl.text = half.toStringAsFixed(2);
                      _secondaryAmountCtrl.text = (posState.grandTotal - half).toStringAsFixed(2);
                    }
                  });
                },
              ),
              if (_splitTender) ...[
                Wrap(
                  spacing: 8,
                  children: widget.paymentMethods
                      .where((m) => m != 'Credit' && m != _primaryMethod)
                      .map((m) => ChoiceChip(
                            label: Text(m),
                            selected: _secondaryMethod == m,
                            onSelected: (_) => setState(() => _secondaryMethod = m),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _secondaryAmountCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: '$_secondaryMethod Amount (₹)'),
                ),
              ],
            ],
            const SizedBox(height: 18),
            ElevatedButton.icon(
              onPressed: posState.isSubmitting ? null : _confirmAndPost,
              style: ElevatedButton.styleFrom(
                backgroundColor: skin.action,
                foregroundColor: skin.actionInk,
              ),
              icon: const Icon(Icons.check_circle_rounded),
              label: Text(posState.isSubmitting ? 'Posting to ERP...' : 'Complete & Post Bill'),
            ),
          ],
        ),
      ),
    );
  }
}
