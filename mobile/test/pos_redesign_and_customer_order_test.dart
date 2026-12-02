import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dk_track_mobile/core/network/api_client.dart';
import 'package:dk_track_mobile/core/network/api_endpoints.dart';
import 'package:dk_track_mobile/core/network/api_result.dart';
import 'package:dk_track_mobile/core/providers.dart';
import 'package:dk_track_mobile/core/services/thermal_printer_service.dart';
import 'package:dk_track_mobile/core/storage/local_database.dart';
import 'package:dk_track_mobile/core/storage/secure_storage_service.dart';
import 'package:dk_track_mobile/core/theme/app_theme.dart';
import 'package:dk_track_mobile/core/ui/pos_print_preview_sheet.dart';
import 'package:dk_track_mobile/features/auth/presentation/login_screen.dart';
import 'package:dk_track_mobile/features/operations/presentation/cafe_pos_screen.dart';
import 'package:dk_track_mobile/features/operations/presentation/can_order_screen.dart';
import 'package:dk_track_mobile/features/pos/data/pos_repository.dart';
import 'package:dk_track_mobile/features/pos/domain/pos_models.dart';
import 'package:dk_track_mobile/features/pos/presentation/pos_notifier.dart';
import 'package:dk_track_mobile/features/sales/presentation/new_sale_bill_screen.dart';

class _TestPosRepo extends PosRepository {
  _TestPosRepo(super.client, super.db);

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

class _TestApiClient extends ApiClient {
  _TestApiClient(super.storage);

  @override
  Future<ApiResult<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    required T Function(dynamic data) fromJson,
  }) async {
    if (path == ApiEndpoints.customers) {
      return ApiSuccess(
        fromJson({
          'data': [
            {'id': 51, 'name': 'One Cup Cafe', 'phone_number': '9842700001', 'can_rate': 35},
            {'id': 52, 'name': 'Ramesh Agencies', 'phone_number': '9842700002', 'can_rate': 30},
          ],
        }),
      );
    }
    if (path == ApiEndpoints.products) {
      return ApiSuccess(
        fromJson({
          'data': [
            {'id': 1, 'name': '20L Can', 'price': 35},
            {'id': 2, 'name': '1L Box (12 Bottles)', 'price': 120},
          ],
        }),
      );
    }
    if (path == ApiEndpoints.driverManifest) {
      return ApiSuccess(
        fromJson({
          'data': {
            'vehicle': {'id': 10, 'vehicle_no': 'TN-33-1001'},
            'can_inventory': {'remaining_full_cans': 45},
            'customers': [
              {'id': 51, 'name': 'One Cup Cafe'},
            ],
            'products': [
              {'id': 1, 'name': '20L Can', 'price': 35},
            ],
          },
        }),
      );
    }
    return ApiSuccess(fromJson({'data': const []}));
  }
}

void main() {
  late SharedPreferences prefs;
  late SecureStorageService storage;
  late LocalDatabase db;
  late _TestApiClient client;

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    storage = SecureStorageService(const FlutterSecureStorage(), prefs);
    db = LocalDatabase();
    client = _TestApiClient(storage);
  });

  testWidgets(
    'CafePosScreen shows vertical category side tabs, hides Kitchen by default, and toggles Kitchen in Customize POS',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await prefs.remove('pos_show_kitchen');
      final repo = _TestPosRepo(client, db);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            localDatabaseProvider.overrideWithValue(db),
            posRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            theme: AppTheme.themeForRole(RippleRole.cafe, Brightness.light),
            home: const CafePosScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Side category tabs appear vertically alongside products
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Tea & Coffee'), findsOneWidget);
      expect(find.text('Bakery Puffs'), findsOneWidget);

      // Kitchen & Table controls are hidden by default (#10)
      expect(find.byIcon(Icons.soup_kitchen_outlined), findsNothing);
      expect(find.text('No Table'), findsNothing);

      // Open Customize POS sheet and enable Kitchen controls
      await tester.tap(find.byIcon(Icons.tune_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Customize POS Layout'), findsOneWidget);

      await tester.tap(find.text('Kitchen, Tables & KOT Controls'));
      await tester.pumpAndSettle();

      // Close sheet and confirm Kitchen + Tables now show
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.soup_kitchen_outlined), findsOneWidget);
      expect(find.text('No Table'), findsOneWidget);
    },
  );

  testWidgets(
    'NewSaleBillScreen renders customer dropdown and CanOrderScreen supports multi-product lines',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            apiClientProvider.overrideWithValue(client),
          ],
          child: MaterialApp(
            theme: AppTheme.themeForRole(RippleRole.driver, Brightness.light),
            home: const NewSaleBillScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('One Cup Cafe'), findsWidgets);
      expect(find.text('+ Add & Pin'), findsOneWidget);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            apiClientProvider.overrideWithValue(client),
          ],
          child: MaterialApp(
            theme: AppTheme.themeForRole(RippleRole.driver, Brightness.light),
            home: CanOrderScreen(
              gpsFetcher: () async => null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('+ Add Another Product'), findsOneWidget);
      await tester.tap(find.text('+ Add Another Product'));
      await tester.pumpAndSettle();
      expect(find.text('Additional Order Products'), findsOneWidget);
    },
  );

  testWidgets(
    'PosPrintPreviewSheet dispatches real MethodChannel calls via ThermalPrinterService',
    (tester) async {
      final calls = <MethodCall>[];
      const channel = MethodChannel(ThermalPrinterService.channelName);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeForRole(RippleRole.cafe, Brightness.light),
          home: const Scaffold(
            body: PosPrintPreviewSheet(
              companyName: 'Aran Cafe',
              referenceNo: 'POS-9901',
              customerName: 'Walk-in',
              items: [
                PosPrintLineItem(name: 'Filter Coffee', code: 'CF-01', qty: 2, unitPrice: 35),
              ],
              grandTotal: 70,
              paidAmount: 70,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('System / WiFi Print'));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.print_rounded).last);
      await tester.pumpAndSettle();

      expect(calls.any((c) => c.method == 'printSystemHtml'), isTrue);
    },
  );

  testWidgets(
    'LoginScreen hides all demo credentials and localhost shortcuts for production APK',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            apiClientProvider.overrideWithValue(client),
          ],
          child: MaterialApp(
            theme: AppTheme.themeForRole(RippleRole.admin, Brightness.light),
            home: const LoginScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sign In to Account'), findsOneWidget);
      expect(find.text('Demo Role Fast-Login Options'), findsNothing);
      expect(find.text('1-Tap Fill'), findsNothing);
      expect(find.textContaining('driver123'), findsNothing);
      expect(find.textContaining('cashier123'), findsNothing);
      expect(find.textContaining('agent123'), findsNothing);
    },
  );
}
