import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dk_track_mobile/core/network/api_client.dart';
import 'package:dk_track_mobile/core/network/api_result.dart';
import 'package:dk_track_mobile/core/providers.dart';
import 'package:dk_track_mobile/core/services/thermal_printer_service.dart';
import 'package:dk_track_mobile/core/storage/local_database.dart';
import 'package:dk_track_mobile/core/storage/secure_storage_service.dart';
import 'package:dk_track_mobile/core/theme/app_theme.dart';
import 'package:dk_track_mobile/features/operations/presentation/cafe_pos_screen.dart';
import 'package:dk_track_mobile/features/pos/data/pos_repository.dart';
import 'package:dk_track_mobile/features/pos/domain/pos_layout_presets.dart';
import 'package:dk_track_mobile/features/pos/domain/pos_models.dart';
import 'package:dk_track_mobile/features/pos/presentation/pos_notifier.dart';

class _AdaptiveTestPosRepo extends PosRepository {
  _AdaptiveTestPosRepo(super.client, super.db);

  @override
  Future<ApiResult<PosBootstrapData>> fetchBootstrap({int? warehouseId}) async {
    return const ApiSuccess(
      PosBootstrapData(
        companyId: 6,
        activeWarehouseId: 1,
        defaultCustomerId: 1,
        defaultBillerId: 1,
        categories: [
          PosCategory(id: 1, name: 'Tea & Coffee'),
          PosCategory(id: 2, name: 'Bakery Puffs'),
        ],
        products: [
          PosProduct(id: 101, name: 'Aran Spl Tea', code: 'TEA-01', price: 12, categoryId: 1, stockQty: 50, isFeatured: true),
          PosProduct(id: 102, name: 'Egg Puffs', code: 'PUF-01', price: 25, categoryId: 2, stockQty: 20),
        ],
        customers: [PosPartyOption(id: 1, name: 'Walk-in Customer')],
        tables: [PosTable(id: 1, name: 'Table 1', seats: 4, status: 'available')],
      ),
    );
  }
}

class _FakeThermalPrinterService extends ThermalPrinterService {
  int instantCalls = 0;
  String? lastReference;

  @override
  Future<({String transport, String format, bool autoPrintOnPay, int copies, String? btAddress, String? btName, String lanIp, int lanPort})> loadInstantPrintConfig() async {
    return (
      transport: 'usb',
      format: '80mm',
      autoPrintOnPay: false,
      copies: 1,
      btAddress: null,
      btName: null,
      lanIp: '192.168.1.100',
      lanPort: 9100,
    );
  }

  @override
  Future<ThermalPrintResult> printViaUsb({required Uint8List bytes, String? deviceName}) async {
    return const ThermalPrintResult(success: true, message: 'Printed USB');
  }

  @override
  Future<ThermalPrintResult> instantPrintReceipt({
    required String companyName,
    required String branchName,
    String? gstin,
    required String referenceNo,
    required String tokenNumber,
    required String customerName,
    required String orderType,
    required String paymentMethod,
    required List<({String name, double qty, double unitPrice, String? note})> items,
    double discount = 0,
    double packingCharge = 0,
    double taxAmount = 0,
    required double grandTotal,
  }) async {
    instantCalls++;
    lastReference = referenceNo;
    return const ThermalPrintResult(success: true, message: 'Instant printed to thermal printer.');
  }
}

void main() {
  late SharedPreferences prefs;
  late SecureStorageService storage;
  late LocalDatabase db;
  late ApiClient client;

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    storage = SecureStorageService(const FlutterSecureStorage(), prefs);
    db = LocalDatabase();
    client = ApiClient(storage);
  });

  group('POS 10 Adaptive Layouts & Instant Print', () {
    test('defines 10 unique presets and adapts Smart Auto across display form factors', () {
      expect(PosLayoutPreset.values.length, 10);
      expect(PosLayoutPreset.values.map((p) => p.id).toSet().length, 10);

      // Handheld Sunmi (360x640)
      final handheld = resolveEffectivePosLayout(
        viewportSize: const Size(360, 640),
        preset: PosLayoutPreset.smartAuto,
      );
      expect(handheld.displayProfile.displayClass, PosDisplayClass.handheldCompact);
      expect(handheld.resolvedPreset, PosLayoutPreset.largeTouchHandheld);
      expect(handheld.useSplitTicket, isFalse);

      // Portrait Phone (390x844)
      final phone = resolveEffectivePosLayout(
        viewportSize: const Size(390, 844),
        preset: PosLayoutPreset.smartAuto,
      );
      expect(phone.displayProfile.displayClass, PosDisplayClass.phonePortrait);
      expect(phone.useSplitTicket, isFalse);

      // Portrait Kiosk (768x1024)
      final kiosk = resolveEffectivePosLayout(
        viewportSize: const Size(768, 1024),
        preset: PosLayoutPreset.smartAuto,
      );
      expect(kiosk.displayProfile.displayClass, PosDisplayClass.portraitKiosk);
      expect(kiosk.resolvedPreset, PosLayoutPreset.bottomDockKiosk);
      expect(kiosk.ticketSide, PosTicketSide.bottom);

      // Landscape Tablet (1280x900)
      final tablet = resolveEffectivePosLayout(
        viewportSize: const Size(1280, 900),
        preset: PosLayoutPreset.smartAuto,
      );
      expect(tablet.displayProfile.displayClass, PosDisplayClass.tabletLandscape);
      expect(tablet.resolvedPreset, PosLayoutPreset.rightTicketLeftMenu);
      expect(tablet.useSplitTicket, isTrue);

      // Widescreen POS (1920x1080)
      final wide = resolveEffectivePosLayout(
        viewportSize: const Size(1920, 1080),
        preset: PosLayoutPreset.smartAuto,
      );
      expect(wide.displayProfile.displayClass, PosDisplayClass.widescreenDesktop);
      expect(wide.resolvedPreset, PosLayoutPreset.widescreenThreeCol);
      expect(wide.useThreeColumn, isTrue);

      // Left Bill · Right Menu explicit preset
      final leftBill = resolveEffectivePosLayout(
        viewportSize: const Size(1280, 900),
        preset: PosLayoutPreset.leftTicketRightMenu,
      );
      expect(leftBill.ticketSide, PosTicketSide.left);
      expect(leftBill.categoryPlacement, PosCategoryPlacement.rightRail);
    });

    testWidgets(
      'CafePosScreen switches layouts on page, flips bill left / menu right, and triggers 1-tap instant print',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await prefs.remove('pos_layout_preset');
        await prefs.remove('pos_ticket_side');
        await prefs.remove('pos_category_placement');
        await prefs.remove('pos_card_density');

        final repo = _AdaptiveTestPosRepo(client, db);
        final fakePrinter = _FakeThermalPrinterService();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              localDatabaseProvider.overrideWithValue(db),
              posRepositoryProvider.overrideWithValue(repo),
            ],
            child: MaterialApp(
              theme: AppTheme.themeForRole(RippleRole.cafe, Brightness.light),
              home: CafePosScreen(printerService: fakePrinter),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Expand retracted toolbar bar to verify on-page 10-layout switcher
        expect(find.byKey(const Key('pos_onpage_layout_bar')), findsNothing);
        await tester.tap(find.byKey(const Key('pos_retract_toolbar_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pos_onpage_layout_bar')), findsOneWidget);

        // Catalog workspace & right order ticket share equal top-edge alignment
        final defaultCatalogTop = tester.getTopLeft(find.byKey(const Key('pos_catalog_workspace'))).dy;
        final defaultTicketTop = tester.getTopLeft(find.byKey(const Key('pos_order_ticket_pane'))).dy;
        expect((defaultCatalogTop - defaultTicketTop).abs(), lessThanOrEqualTo(4.0));

        // Switch to "Left Bill · Right Menu" right on the page
        final leftBillChip = find.byKey(const Key('pos_layout_chip_left_ticket_right_menu'));
        await tester.ensureVisible(leftBillChip);
        await tester.tap(leftBillChip);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('pos_split_left_ticket')), findsOneWidget);
        final ticketCenter = tester.getCenter(find.byKey(const Key('pos_order_ticket_pane')));
        final menuCenter = tester.getCenter(find.byKey(const Key('pos_catalog_workspace')));
        expect(ticketCenter.dx, lessThan(menuCenter.dx));
        expect(prefs.getString('pos_layout_preset'), 'left_ticket_right_menu');

        // Add product to cart and verify 1-tap Instant Print works immediately with no modal dialog
        await tester.tap(find.text('Aran Spl Tea').first);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('pos_instant_print_btn')));
        await tester.pumpAndSettle();
        expect(fakePrinter.instantCalls, 1);
        expect(find.text('Thermal Receipt & Label Studio'), findsNothing);

        // Switch to Fast List Rows and verify list view renders
        final listChip = find.byKey(const Key('pos_layout_chip_fast_list_rows'));
        await tester.ensureVisible(listChip);
        await tester.tap(listChip);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pos_catalog_list_view')), findsOneWidget);

        // Switch to Top Menu · Bottom Bill kiosk dock and verify vertical split
        final bottomDockChip = find.byKey(const Key('pos_layout_chip_bottom_dock_kiosk'));
        await tester.ensureVisible(bottomDockChip);
        await tester.tap(bottomDockChip);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pos_bottom_dock_kiosk_layout')), findsOneWidget);
        final topCatalog = tester.getTopLeft(find.byKey(const Key('pos_catalog_workspace')));
        final topTicket = tester.getTopLeft(find.byKey(const Key('pos_order_ticket_pane')));
        expect(topTicket.dy, greaterThan(topCatalog.dy));

        // Open 10-Layout Studio bottom sheet
        await tester.tap(find.byIcon(Icons.dashboard_customize_outlined));
        await tester.pumpAndSettle();
        expect(find.text('POS Adaptive Layout Studio (10)'), findsOneWidget);
      },
    );

    test('resolveEffectivePosLayout applies custom per-layout dimensions cleanly', () {
      const dims = PosLayoutDimensions(
        ticketWidthPct: 50,
        bottomDockHeightPct: 28,
        catRailWidthPx: 140,
        cardMinWidthPx: 150,
        cardHeightPx: 96,
        cartItemsMinHeightPx: 200,
      );
      final resolved = resolveEffectivePosLayout(
        viewportSize: const Size(1280, 800),
        preset: PosLayoutPreset.rightTicketLeftMenu,
        customDimensions: dims,
      );
      expect(resolved.ticketFraction, closeTo(0.50, 0.001));
      expect(resolved.bottomDockHeightPct, 28);
      expect(resolved.catRailWidthPx, 140);
      expect(resolved.cardHeightPx, 96);
      expect(resolved.catalogColumns, 3);
    });

    testWidgets(
      'Short tablet viewport (1024x600) renders without clipping and customizer tabs reorder/toggle elements',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await prefs.remove('pos_layout_preset');
        await prefs.remove('pos_layout_dims_v1');
        await prefs.remove('pos_cart_elements_v1');
        await prefs.remove('pos_top_elements_v1');
        await prefs.remove('pos_collapse_charges');

        final repo = _AdaptiveTestPosRepo(client, db);
        final fakePrinter = _FakeThermalPrinterService();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              localDatabaseProvider.overrideWithValue(db),
              posRepositoryProvider.overrideWithValue(repo),
            ],
            child: MaterialApp(
              theme: AppTheme.themeForRole(RippleRole.cafe, Brightness.light),
              home: CafePosScreen(printerService: fakePrinter),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('pos_order_ticket_pane')), findsOneWidget);

        // Open 3-Tab Customize sheet from Order Ticket header
        await tester.tap(find.byTooltip('Customize Cart Size & Elements'));
        await tester.pumpAndSettle();
        expect(find.text('Sizes'), findsOneWidget);
        expect(find.text('Workspace'), findsOneWidget);
        expect(find.text('Order Cart'), findsOneWidget);

        // Switch to Order Cart tab & move/toggle items (defaults collapsed = true)
        await tester.tap(find.text('Order Cart'));
        await tester.pumpAndSettle();
        expect(find.text('ARRANGE & TOGGLE CART ELEMENTS'), findsOneWidget);
        await tester.tap(find.text('Collapse Discount / Packing / Round-Off'));
        await tester.pumpAndSettle();
        expect(prefs.getBool('pos_collapse_charges'), isFalse);
      },
    );

    testWidgets(
      'Toolbar starts retracted with Card Size slider, Card pill is removed while Cash/UPI/Credit stay, and rush bill tabs isolate drafts',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await prefs.remove('pos_retract_toolbar_bar');
        await prefs.remove('pos_layout_preset');

        final repo = _AdaptiveTestPosRepo(client, db);
        final fakePrinter = _FakeThermalPrinterService();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              localDatabaseProvider.overrideWithValue(db),
              posRepositoryProvider.overrideWithValue(repo),
            ],
            child: MaterialApp(
              theme: AppTheme.themeForRole(RippleRole.cafe, Brightness.light),
              home: CafePosScreen(printerService: fakePrinter),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Inline Card pill is removed while Cash, UPI and Credit stay in the streamlined single row
        expect(find.text('Card'), findsNothing);
        expect(find.text('Cash'), findsOneWidget);
        expect(find.text('UPI'), findsOneWidget);
        expect(find.text('Credit'), findsOneWidget);

        // Toolbar starts retracted by default with inline Card Size slider accessible
        expect(find.byKey(const Key('pos_onpage_layout_bar')), findsNothing);
        expect(find.byKey(const Key('pos_quick_card_size_slider')), findsOneWidget);

        // Expand then retract toolbar cleanly
        await tester.tap(find.byKey(const Key('pos_retract_toolbar_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pos_onpage_layout_bar')), findsOneWidget);
        expect(prefs.getBool('pos_retract_toolbar_bar'), isFalse);

        final retractBtn = find.byKey(const Key('pos_retract_toolbar_btn'));
        await tester.ensureVisible(retractBtn);
        await tester.tap(retractBtn);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('pos_onpage_layout_bar')), findsNothing);
        expect(prefs.getBool('pos_retract_toolbar_bar'), isTrue);

        // Simultaneous rush-hour billing tabs: build Bill #1, open New Bill #2, switch back to Bill #1
        await tester.tap(find.text('Aran Spl Tea').first);
        await tester.pumpAndSettle();
        expect(find.text('Bill #1 (1)'), findsOneWidget);

        await tester.tap(find.byKey(const Key('pos_add_bill_tab_btn')));
        await tester.pumpAndSettle();
        expect(find.text('0 items'), findsOneWidget);

        await tester.tap(find.text('Egg Puffs').first);
        await tester.pumpAndSettle();
        expect(find.text('1 items'), findsOneWidget);

        await tester.tap(find.text('Bill #1 (1)'));
        await tester.pumpAndSettle();
        expect(find.text('1 items'), findsOneWidget);
      },
    );
  });
}
