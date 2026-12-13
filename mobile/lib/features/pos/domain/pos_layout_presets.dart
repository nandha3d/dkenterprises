import 'package:flutter/material.dart';

/// 10 business-oriented adaptive POS layout presets with 1:1 parity on Web & Mobile.
enum PosLayoutPreset {
  smartAuto(
    'smart_auto',
    'Smart Auto',
    'Auto Display Fit',
    'Auto-adapts categories, grid density & bill dock to any display',
    Icons.auto_awesome_rounded,
  ),
  leftTicketRightMenu(
    'left_ticket_right_menu',
    'Left Bill · Right Menu',
    'Cashier Favorite',
    'Ordered items list on the left, menu items & category tabs on the right',
    Icons.view_sidebar_rounded,
  ),
  rightTicketLeftMenu(
    'right_ticket_left_menu',
    'Left Menu · Right Bill',
    'Cafe & Bakery',
    'Side category tabs & menu boxes on the left, live bill on the right',
    Icons.space_dashboard_rounded,
  ),
  widescreenThreeCol(
    'widescreen_three_col',
    '3-Col Pro Counter',
    'Widescreen POS',
    'Dedicated 3 columns: Categories | Menu Catalog | Ordered Ticket',
    Icons.view_column_rounded,
  ),
  topTabsSpacious(
    'top_tabs_spacious',
    'Top Tabs Classic',
    'Restaurant / Retail',
    'Horizontal category tabs on top with spacious readable product cards',
    Icons.view_agenda_rounded,
  ),
  ultraDenseKeypad(
    'ultra_dense_keypad',
    'Ultra-Dense Keys',
    '60+ SKU Mart',
    'Micro quick-key boxes so maximum items fit on screen without scrolling',
    Icons.grid_on_rounded,
  ),
  fastListRows(
    'fast_list_rows',
    'Fast List Rows',
    'Wholesale / Depot',
    'Full-width crisp rows with SKU, stock, rate & quick qty steppers',
    Icons.view_list_rounded,
  ),
  bottomDockKiosk(
    'bottom_dock_kiosk',
    'Top Menu · Bottom Bill',
    'Portrait Kiosk',
    'Full-width menu above a persistent live bill & instant Pay dock',
    Icons.splitscreen_rounded,
  ),
  barcodeExpress(
    'barcode_express',
    'Barcode & Wide Bill',
    'Supermarket Scan',
    'Wide 46% left bill table + highlighted barcode/SKU scanner bar',
    Icons.qr_code_scanner_rounded,
  ),
  largeTouchHandheld(
    'large_touch_handheld',
    'Big Touch Tiles',
    'Sunmi / Handheld',
    'Large high-contrast thumb buttons with distraction-free chrome',
    Icons.touch_app_rounded,
  );

  final String id;
  final String title;
  final String businessTag;
  final String description;
  final IconData icon;

  const PosLayoutPreset(
    this.id,
    this.title,
    this.businessTag,
    this.description,
    this.icon,
  );

  static PosLayoutPreset fromId(String? raw) {
    if (raw == null || raw.isEmpty) return PosLayoutPreset.smartAuto;
    for (final preset in values) {
      if (preset.id == raw) return preset;
    }
    return PosLayoutPreset.smartAuto;
  }
}

enum PosTicketSide {
  auto('auto', 'Auto'),
  left('left', 'Left'),
  right('right', 'Right'),
  bottom('bottom', 'Bottom');

  final String id;
  final String label;
  const PosTicketSide(this.id, this.label);

  static PosTicketSide fromId(String? raw) {
    for (final v in values) {
      if (v.id == raw) return v;
    }
    return PosTicketSide.auto;
  }
}

enum PosCategoryPlacement {
  auto('auto', 'Auto'),
  leftRail('left_rail', 'Left Rail'),
  rightRail('right_rail', 'Right Rail'),
  topBar('top_bar', 'Top Tabs'),
  hidden('hidden', 'Hide');

  final String id;
  final String label;
  const PosCategoryPlacement(this.id, this.label);

  static PosCategoryPlacement fromId(String? raw) {
    for (final v in values) {
      if (v.id == raw) return v;
    }
    return PosCategoryPlacement.auto;
  }
}

enum PosCardDensity {
  auto('auto', 'Auto'),
  micro('micro', 'Micro'),
  compact('compact', 'Compact'),
  standard('standard', 'Classic'),
  large('large', 'Big Touch'),
  listRows('list_rows', 'List Rows');

  final String id;
  final String label;
  const PosCardDensity(this.id, this.label);

  static PosCardDensity fromId(String? raw) {
    for (final v in values) {
      if (v.id == raw) return v;
    }
    return PosCardDensity.auto;
  }
}

enum PosDisplayClass {
  handheldCompact,
  phonePortrait,
  portraitKiosk,
  compactLandscape,
  tabletLandscape,
  widescreenDesktop,
}

class PosDisplayProfile {
  final PosDisplayClass displayClass;
  final String label;
  final double width;
  final double height;
  final bool isPortrait;
  final List<PosLayoutPreset> recommendedPresets;

  const PosDisplayProfile({
    required this.displayClass,
    required this.label,
    required this.width,
    required this.height,
    required this.isPortrait,
    required this.recommendedPresets,
  });

  String get shortSummary => '$label (${width.round()}×${height.round()})';
}

class PosLayoutDimensions {
  final double ticketWidthPct;
  final double bottomDockHeightPct;
  final double catRailWidthPx;
  final double cardMinWidthPx;
  final double cardHeightPx;
  final double cartItemsMinHeightPx;

  const PosLayoutDimensions({
    required this.ticketWidthPct,
    required this.bottomDockHeightPct,
    required this.catRailWidthPx,
    required this.cardMinWidthPx,
    required this.cardHeightPx,
    required this.cartItemsMinHeightPx,
  });

  factory PosLayoutDimensions.defaultsFor(
    PosLayoutPreset preset, {
    bool compactBoxesLegacy = true,
  }) {
    return switch (preset) {
      PosLayoutPreset.barcodeExpress => const PosLayoutDimensions(
          ticketWidthPct: 45,
          bottomDockHeightPct: 36,
          catRailWidthPx: 112,
          cardMinWidthPx: 128,
          cardHeightPx: 74,
          cartItemsMinHeightPx: 165,
        ),
      PosLayoutPreset.widescreenThreeCol => const PosLayoutDimensions(
          ticketWidthPct: 33,
          bottomDockHeightPct: 36,
          catRailWidthPx: 132,
          cardMinWidthPx: 128,
          cardHeightPx: 78,
          cartItemsMinHeightPx: 160,
        ),
      PosLayoutPreset.ultraDenseKeypad => const PosLayoutDimensions(
          ticketWidthPct: 33,
          bottomDockHeightPct: 34,
          catRailWidthPx: 98,
          cardMinWidthPx: 108,
          cardHeightPx: 58,
          cartItemsMinHeightPx: 160,
        ),
      PosLayoutPreset.topTabsSpacious => const PosLayoutDimensions(
          ticketWidthPct: 37,
          bottomDockHeightPct: 36,
          catRailWidthPx: 114,
          cardMinWidthPx: 146,
          cardHeightPx: 92,
          cartItemsMinHeightPx: 155,
        ),
      PosLayoutPreset.largeTouchHandheld => const PosLayoutDimensions(
          ticketWidthPct: 38,
          bottomDockHeightPct: 36,
          catRailWidthPx: 106,
          cardMinWidthPx: 164,
          cardHeightPx: 108,
          cartItemsMinHeightPx: 150,
        ),
      PosLayoutPreset.bottomDockKiosk => const PosLayoutDimensions(
          ticketWidthPct: 37,
          bottomDockHeightPct: 36,
          catRailWidthPx: 108,
          cardMinWidthPx: 126,
          cardHeightPx: 76,
          cartItemsMinHeightPx: 140,
        ),
      _ => PosLayoutDimensions(
          ticketWidthPct: 37,
          bottomDockHeightPct: 36,
          catRailWidthPx: 114,
          cardMinWidthPx: compactBoxesLegacy ? 126 : 146,
          cardHeightPx: compactBoxesLegacy ? 74 : 92,
          cartItemsMinHeightPx: 155,
        ),
    };
  }

  PosLayoutDimensions copyWith({
    double? ticketWidthPct,
    double? bottomDockHeightPct,
    double? catRailWidthPx,
    double? cardMinWidthPx,
    double? cardHeightPx,
    double? cartItemsMinHeightPx,
  }) {
    return PosLayoutDimensions(
      ticketWidthPct: ticketWidthPct ?? this.ticketWidthPct,
      bottomDockHeightPct: bottomDockHeightPct ?? this.bottomDockHeightPct,
      catRailWidthPx: catRailWidthPx ?? this.catRailWidthPx,
      cardMinWidthPx: cardMinWidthPx ?? this.cardMinWidthPx,
      cardHeightPx: cardHeightPx ?? this.cardHeightPx,
      cartItemsMinHeightPx: cartItemsMinHeightPx ?? this.cartItemsMinHeightPx,
    );
  }

  Map<String, dynamic> toJson() => {
        'ticketWidthPct': ticketWidthPct,
        'bottomDockHeightPct': bottomDockHeightPct,
        'catRailWidthPx': catRailWidthPx,
        'cardMinWidthPx': cardMinWidthPx,
        'cardHeightPx': cardHeightPx,
        'cartItemsMinHeightPx': cartItemsMinHeightPx,
      };

  static PosLayoutDimensions fromJson(
    Map<String, dynamic>? json,
    PosLayoutPreset preset, {
    bool compactBoxesLegacy = true,
  }) {
    final fallback = PosLayoutDimensions.defaultsFor(
      preset,
      compactBoxesLegacy: compactBoxesLegacy,
    );
    if (json == null) return fallback;
    double readNum(String k, double def, double min, double max) {
      final raw = json[k];
      if (raw is num) return raw.toDouble().clamp(min, max);
      return def;
    }

    return PosLayoutDimensions(
      ticketWidthPct: readNum('ticketWidthPct', fallback.ticketWidthPct, 22, 60),
      bottomDockHeightPct: readNum('bottomDockHeightPct', fallback.bottomDockHeightPct, 22, 65),
      catRailWidthPx: readNum('catRailWidthPx', fallback.catRailWidthPx, 72, 220),
      cardMinWidthPx: readNum('cardMinWidthPx', fallback.cardMinWidthPx, 84, 220),
      cardHeightPx: readNum('cardHeightPx', fallback.cardHeightPx, 52, 160),
      cartItemsMinHeightPx: readNum('cartItemsMinHeightPx', fallback.cartItemsMinHeightPx, 100, 380),
    );
  }
}

class PosElementPref {
  final String id;
  final String label;
  final bool visible;

  const PosElementPref({
    required this.id,
    required this.label,
    required this.visible,
  });

  PosElementPref copyWith({bool? visible}) => PosElementPref(
        id: id,
        label: label,
        visible: visible ?? this.visible,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'visible': visible,
      };
}

const List<PosElementPref> kDefaultPosTopElements = [
  PosElementPref(id: 'orderType', label: 'Dine-In / Takeaway / Delivery', visible: true),
  PosElementPref(id: 'customer', label: 'Customer Picker', visible: true),
  PosElementPref(id: 'table', label: 'Dining Table Picker', visible: true),
  PosElementPref(id: 'search', label: 'Search & Barcode Scanner', visible: true),
];

const List<PosElementPref> kDefaultPosCartElements = [
  PosElementPref(id: 'cart_header', label: 'Ticket Title, Count & Clear', visible: true),
  PosElementPref(id: 'cart_items', label: 'Ordered Items Scrollable List', visible: true),
  PosElementPref(id: 'cart_subtotal', label: 'Subtotal Row', visible: true),
  PosElementPref(id: 'cart_discount', label: 'Order Discount Input', visible: true),
  PosElementPref(id: 'cart_packing', label: 'Packing / Parcel Input', visible: true),
  PosElementPref(id: 'cart_roundoff', label: 'Auto Round-Off Switch', visible: true),
  PosElementPref(id: 'cart_grand_total', label: 'Grand Total Display', visible: true),
  PosElementPref(id: 'cart_tender', label: 'Tender Modes (Cash / UPI / Card / Credit)', visible: true),
  PosElementPref(id: 'cart_actions', label: 'Hold Bill & Instant Print Buttons', visible: true),
  PosElementPref(id: 'cart_pay', label: 'Primary Pay CTA Button', visible: true),
];

List<PosElementPref> mergePosElementPrefs(
  List<dynamic>? rawList,
  List<PosElementPref> defaults,
) {
  final out = <PosElementPref>[];
  final seen = <String>{};
  if (rawList != null) {
    for (final entry in rawList) {
      if (entry is! Map) continue;
      final id = entry['id']?.toString();
      if (id == null || seen.contains(id)) continue;
      final defIndex = defaults.indexWhere((d) => d.id == id);
      if (defIndex < 0) continue;
      seen.add(id);
      out.add(defaults[defIndex].copyWith(visible: entry['visible'] != false));
    }
  }
  for (final def in defaults) {
    if (!seen.contains(def.id)) {
      out.add(def);
    }
  }
  return out;
}

class EffectivePosLayout {
  final PosLayoutPreset requestedPreset;
  final PosLayoutPreset resolvedPreset;
  final PosDisplayProfile displayProfile;
  final PosTicketSide ticketSide;
  final PosCategoryPlacement categoryPlacement;
  final PosCardDensity cardDensity;
  final bool useSplitTicket;
  final bool useThreeColumn;
  final double ticketFraction;
  final int catalogColumns;
  final bool emphasizeBarcode;
  final bool minimalChrome;
  final double bottomDockHeightPct;
  final double catRailWidthPx;
  final double cardMinWidthPx;
  final double cardHeightPx;
  final double cartItemsMinHeightPx;

  const EffectivePosLayout({
    required this.requestedPreset,
    required this.resolvedPreset,
    required this.displayProfile,
    required this.ticketSide,
    required this.categoryPlacement,
    required this.cardDensity,
    required this.useSplitTicket,
    required this.useThreeColumn,
    required this.ticketFraction,
    required this.catalogColumns,
    required this.emphasizeBarcode,
    required this.minimalChrome,
    this.bottomDockHeightPct = 36,
    this.catRailWidthPx = 114,
    this.cardMinWidthPx = 126,
    this.cardHeightPx = 74,
    this.cartItemsMinHeightPx = 155,
  });
}

/// Inspects viewport dimensions and orientation to classify the live display hardware.
PosDisplayProfile detectPosDisplayProfile(Size size) {
  final w = size.width;
  final h = size.height;
  final isPortrait = h > w;

  if (w < 380) {
    return PosDisplayProfile(
      displayClass: PosDisplayClass.handheldCompact,
      label: 'Handheld / Sunmi',
      width: w,
      height: h,
      isPortrait: isPortrait,
      recommendedPresets: const [
        PosLayoutPreset.largeTouchHandheld,
        PosLayoutPreset.fastListRows,
      ],
    );
  }

  if (w < 640 && isPortrait) {
    return PosDisplayProfile(
      displayClass: PosDisplayClass.phonePortrait,
      label: 'Portrait Phone',
      width: w,
      height: h,
      isPortrait: true,
      recommendedPresets: const [
        PosLayoutPreset.rightTicketLeftMenu,
        PosLayoutPreset.bottomDockKiosk,
      ],
    );
  }

  if (w >= 640 && w < 900 && isPortrait) {
    return PosDisplayProfile(
      displayClass: PosDisplayClass.portraitKiosk,
      label: 'Portrait Kiosk / Tablet',
      width: w,
      height: h,
      isPortrait: true,
      recommendedPresets: const [
        PosLayoutPreset.bottomDockKiosk,
        PosLayoutPreset.leftTicketRightMenu,
      ],
    );
  }

  if (w >= 1440 && !isPortrait) {
    return PosDisplayProfile(
      displayClass: PosDisplayClass.widescreenDesktop,
      label: 'Widescreen POS',
      width: w,
      height: h,
      isPortrait: false,
      recommendedPresets: const [
        PosLayoutPreset.widescreenThreeCol,
        PosLayoutPreset.leftTicketRightMenu,
      ],
    );
  }

  if (w >= 840) {
    return PosDisplayProfile(
      displayClass: PosDisplayClass.tabletLandscape,
      label: 'Landscape Tablet',
      width: w,
      height: h,
      isPortrait: false,
      recommendedPresets: const [
        PosLayoutPreset.leftTicketRightMenu,
        PosLayoutPreset.rightTicketLeftMenu,
      ],
    );
  }

  return PosDisplayProfile(
    displayClass: PosDisplayClass.compactLandscape,
    label: 'Compact Landscape',
    width: w,
    height: h,
    isPortrait: isPortrait,
    recommendedPresets: const [
      PosLayoutPreset.leftTicketRightMenu,
      PosLayoutPreset.ultraDenseKeypad,
    ],
  );
}

/// Resolves user preset + fine-tune overrides + per-layout dimensions into concrete UI rules.
EffectivePosLayout resolveEffectivePosLayout({
  required Size viewportSize,
  required PosLayoutPreset preset,
  PosTicketSide ticketSideOverride = PosTicketSide.auto,
  PosCategoryPlacement categoryOverride = PosCategoryPlacement.auto,
  PosCardDensity densityOverride = PosCardDensity.auto,
  bool compactBoxesLegacy = true,
  PosLayoutDimensions? customDimensions,
}) {
  final profile = detectPosDisplayProfile(viewportSize);
  final w = viewportSize.width;

  final PosLayoutPreset resolvedPreset;
  if (preset != PosLayoutPreset.smartAuto) {
    resolvedPreset = preset;
  } else {
    resolvedPreset = switch (profile.displayClass) {
      PosDisplayClass.handheldCompact => PosLayoutPreset.largeTouchHandheld,
      PosDisplayClass.phonePortrait => PosLayoutPreset.rightTicketLeftMenu,
      PosDisplayClass.portraitKiosk => PosLayoutPreset.bottomDockKiosk,
      PosDisplayClass.compactLandscape => PosLayoutPreset.leftTicketRightMenu,
      PosDisplayClass.tabletLandscape => PosLayoutPreset.rightTicketLeftMenu,
      PosDisplayClass.widescreenDesktop => PosLayoutPreset.widescreenThreeCol,
    };
  }

  final PosTicketSide baseTicketSide = switch (resolvedPreset) {
    PosLayoutPreset.leftTicketRightMenu => PosTicketSide.left,
    PosLayoutPreset.barcodeExpress => PosTicketSide.left,
    PosLayoutPreset.bottomDockKiosk => PosTicketSide.bottom,
    _ => PosTicketSide.right,
  };

  final resolvedTicketSide =
      ticketSideOverride == PosTicketSide.auto ? baseTicketSide : ticketSideOverride;

  final PosCategoryPlacement baseCategoryPlacement = switch (resolvedPreset) {
    PosLayoutPreset.leftTicketRightMenu => PosCategoryPlacement.rightRail,
    PosLayoutPreset.topTabsSpacious => PosCategoryPlacement.topBar,
    PosLayoutPreset.bottomDockKiosk => PosCategoryPlacement.topBar,
    PosLayoutPreset.barcodeExpress => PosCategoryPlacement.topBar,
    _ => PosCategoryPlacement.leftRail,
  };

  final resolvedCategoryPlacement = categoryOverride == PosCategoryPlacement.auto
      ? baseCategoryPlacement
      : categoryOverride;

  final PosCardDensity baseDensity = switch (resolvedPreset) {
    PosLayoutPreset.ultraDenseKeypad => PosCardDensity.micro,
    PosLayoutPreset.topTabsSpacious => PosCardDensity.standard,
    PosLayoutPreset.fastListRows => PosCardDensity.listRows,
    PosLayoutPreset.largeTouchHandheld => PosCardDensity.large,
    _ => compactBoxesLegacy ? PosCardDensity.compact : PosCardDensity.standard,
  };

  final resolvedDensity =
      densityOverride == PosCardDensity.auto ? baseDensity : densityOverride;

  final minSplitWidth = preset == PosLayoutPreset.smartAuto ? 840.0 : 720.0;
  final useSplitTicket =
      resolvedTicketSide != PosTicketSide.bottom && w >= minSplitWidth;

  final useThreeColumn = useSplitTicket &&
      resolvedPreset == PosLayoutPreset.widescreenThreeCol &&
      resolvedCategoryPlacement != PosCategoryPlacement.topBar &&
      resolvedCategoryPlacement != PosCategoryPlacement.hidden;

  final defaults = PosLayoutDimensions.defaultsFor(
    resolvedPreset,
    compactBoxesLegacy: compactBoxesLegacy,
  );
  final dims = customDimensions ?? defaults;

  final double ticketFraction = customDimensions != null
      ? (dims.ticketWidthPct / 100.0).clamp(0.22, 0.60)
      : switch (resolvedPreset) {
          PosLayoutPreset.barcodeExpress => 0.45,
          PosLayoutPreset.widescreenThreeCol => 0.33,
          PosLayoutPreset.ultraDenseKeypad => 0.33,
          _ => 0.37,
        };

  final double catRailWidthPx = customDimensions != null
      ? dims.catRailWidthPx.clamp(72.0, 220.0)
      : (w >= 720 ? 116.0 : 88.0);

  final railReserve = (resolvedCategoryPlacement == PosCategoryPlacement.leftRail ||
          resolvedCategoryPlacement == PosCategoryPlacement.rightRail)
      ? catRailWidthPx
      : 0.0;
  final availableCatalogW = (useSplitTicket ? w * (1 - ticketFraction) : w) - railReserve;

  int columns;
  if (resolvedDensity == PosCardDensity.listRows) {
    columns = 1;
  } else if (customDimensions != null) {
    columns = (availableCatalogW / dims.cardMinWidthPx.clamp(84.0, 220.0)).floor().clamp(1, 8);
  } else if (resolvedDensity == PosCardDensity.micro) {
    columns = (availableCatalogW / 118).floor().clamp(3, 7);
  } else if (resolvedDensity == PosCardDensity.large) {
    columns = (availableCatalogW / 170).floor().clamp(2, 4);
  } else if (resolvedDensity == PosCardDensity.standard) {
    columns = (availableCatalogW / 150).floor().clamp(2, 5);
  } else {
    columns = availableCatalogW >= 680
        ? 5
        : (availableCatalogW >= 480 ? 4 : (availableCatalogW >= 320 ? 3 : 2));
  }

  return EffectivePosLayout(
    requestedPreset: preset,
    resolvedPreset: resolvedPreset,
    displayProfile: profile,
    ticketSide: resolvedTicketSide,
    categoryPlacement: resolvedCategoryPlacement,
    cardDensity: resolvedDensity,
    useSplitTicket: useSplitTicket,
    useThreeColumn: useThreeColumn,
    ticketFraction: ticketFraction,
    catalogColumns: columns,
    emphasizeBarcode: resolvedPreset == PosLayoutPreset.barcodeExpress,
    minimalChrome: resolvedPreset == PosLayoutPreset.largeTouchHandheld,
    bottomDockHeightPct: dims.bottomDockHeightPct,
    catRailWidthPx: catRailWidthPx,
    cardMinWidthPx: dims.cardMinWidthPx,
    cardHeightPx: dims.cardHeightPx,
    cartItemsMinHeightPx: dims.cartItemsMinHeightPx,
  );
}

@immutable
class PosColorTheme {
  final String? headerBg;
  final String? sidebarBg;
  final String? canvasBg;
  final String? cartBg;
  final String? cardBg;
  final String? cardAccent;
  final String? primaryBtn;
  final String? categoryChipBg;
  final String? categoryChipText;

  const PosColorTheme({
    this.headerBg,
    this.sidebarBg,
    this.canvasBg,
    this.cartBg,
    this.cardBg,
    this.cardAccent,
    this.primaryBtn,
    this.categoryChipBg,
    this.categoryChipText,
  });

  static const PosColorTheme defaults = PosColorTheme();

  factory PosColorTheme.fromJson(Map<String, dynamic>? json) {
    if (json == null || json.isEmpty) return defaults;
    String? pick(String key) {
      final s = json[key]?.toString().trim() ?? '';
      return s.isEmpty ? null : s;
    }

    return PosColorTheme(
      headerBg: pick('header_bg'),
      sidebarBg: pick('sidebar_bg'),
      canvasBg: pick('canvas_bg'),
      cartBg: pick('cart_bg'),
      cardBg: pick('card_bg'),
      cardAccent: pick('card_accent'),
      primaryBtn: pick('primary_btn'),
      categoryChipBg: pick('category_chip_bg'),
      categoryChipText: pick('category_chip_text'),
    );
  }

  Map<String, dynamic> toJson() => {
        if (headerBg != null) 'header_bg': headerBg,
        if (sidebarBg != null) 'sidebar_bg': sidebarBg,
        if (canvasBg != null) 'canvas_bg': canvasBg,
        if (cartBg != null) 'cart_bg': cartBg,
        if (cardBg != null) 'card_bg': cardBg,
        if (cardAccent != null) 'card_accent': cardAccent,
        if (primaryBtn != null) 'primary_btn': primaryBtn,
        if (categoryChipBg != null) 'category_chip_bg': categoryChipBg,
        if (categoryChipText != null) 'category_chip_text': categoryChipText,
      };

  static Color? parseHex(String? raw) {
    if (raw == null) return null;
    final clean = raw.trim().replaceFirst('#', '');
    if (!RegExp(r'^[0-9A-Fa-f]{6}$').hasMatch(clean)) return null;
    final val = int.tryParse('FF$clean', radix: 16);
    return val != null ? Color(val) : null;
  }

  PosColorTheme copyWith({
    String? headerBg,
    String? sidebarBg,
    String? canvasBg,
    String? cartBg,
    String? cardBg,
    String? cardAccent,
    String? primaryBtn,
    String? categoryChipBg,
    String? categoryChipText,
  }) {
    return PosColorTheme(
      headerBg: headerBg ?? this.headerBg,
      sidebarBg: sidebarBg ?? this.sidebarBg,
      canvasBg: canvasBg ?? this.canvasBg,
      cartBg: cartBg ?? this.cartBg,
      cardBg: cardBg ?? this.cardBg,
      cardAccent: cardAccent ?? this.cardAccent,
      primaryBtn: primaryBtn ?? this.primaryBtn,
      categoryChipBg: categoryChipBg ?? this.categoryChipBg,
      categoryChipText: categoryChipText ?? this.categoryChipText,
    );
  }
}
