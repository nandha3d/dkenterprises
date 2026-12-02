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

/// Resolves user preset + fine-tune overrides + live screen geometry into concrete UI layout rules.
EffectivePosLayout resolveEffectivePosLayout({
  required Size viewportSize,
  required PosLayoutPreset preset,
  PosTicketSide ticketSideOverride = PosTicketSide.auto,
  PosCategoryPlacement categoryOverride = PosCategoryPlacement.auto,
  PosCardDensity densityOverride = PosCardDensity.auto,
  bool compactBoxesLegacy = true,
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

  final double ticketFraction = switch (resolvedPreset) {
    PosLayoutPreset.barcodeExpress => 0.45,
    PosLayoutPreset.widescreenThreeCol => 0.33,
    PosLayoutPreset.ultraDenseKeypad => 0.33,
    _ => 0.37,
  };

  final railReserve = (resolvedCategoryPlacement == PosCategoryPlacement.leftRail ||
          resolvedCategoryPlacement == PosCategoryPlacement.rightRail)
      ? (w >= 720 ? 116.0 : 88.0)
      : 0.0;
  final availableCatalogW = (useSplitTicket ? w * (1 - ticketFraction) : w) - railReserve;

  int columns;
  if (resolvedDensity == PosCardDensity.listRows) {
    columns = 1;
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
  );
}
