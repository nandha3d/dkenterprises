<?php
$operationsApi = true;
require __DIR__.'/operations.php';

use Illuminate\Support\Facades\Route;
use App\Http\Controllers\Api\V1\AuthController;
use App\Http\Controllers\Api\V1\SaleApiController;
use App\Http\Controllers\Api\V1\PurchaseApiController;
use App\Http\Controllers\Api\V1\ProductApiController;
use App\Http\Controllers\Api\V1\InventoryApiController;
use App\Http\Controllers\Api\V1\AccountingApiController;
use App\Http\Controllers\Api\V1\PartnerApiController;
use App\Http\Controllers\Api\V1\WaterLogisticsApiController;
use App\Http\Controllers\Api\V1\CafeApiController;
use App\Http\Controllers\Api\V1\RepairApiController;
use App\Http\Controllers\Api\V1\AddonApiController;
use App\Http\Controllers\Api\V1\MeApiController;
use App\Http\Controllers\Api\V1\ExpenseApiController;
use App\Http\Controllers\Api\V1\HrmApiController;
use App\Http\Controllers\Api\V1\OnboardingTourApiController;
use App\Http\Controllers\Api\V1\ReportApiController;

/*
|--------------------------------------------------------------------------
| API Routes - zoloERP SaaS & Industry Addon Engine (API v1)
|--------------------------------------------------------------------------
|
| Versioned RESTful API endpoints for the zoloERP Enterprise Cloud Engine.
| All endpoints return standardized JSON payloads.
| Protected routes require a Bearer token via Laravel Sanctum.
|
*/

Route::prefix('v1')->group(function () {

    // Public Health & Ping Endpoints
    Route::get('health', function () {
        return response()->json([
            'status' => 'OK',
            'system' => 'DK Enterprises ERP API v1',
            'timestamp' => now()->toIso8601String(),
        ]);
    })->name('api.v1.health');

    Route::get('ping', function () {
        return response()->json([
            'status' => 'OK',
            'system' => 'DK Enterprises ERP API v1',
            'timestamp' => now()->toIso8601String(),
        ]);
    })->name('api.v1.ping');

    // Public Authentication Endpoints
    Route::prefix('auth')->group(function () {
        Route::post('login', [AuthController::class, 'login'])->middleware('throttle:api-login')->name('api.v1.auth.login');
        Route::post('forgot-password', [AuthController::class, 'forgotPassword'])->middleware('throttle:api-login')->name('api.v1.auth.forgot-password');
    });

    // Public Mobile Authentication & Bootstrap
    Route::prefix('mobile')->group(function () {
        Route::post('login', [WaterLogisticsApiController::class, 'mobileLogin'])->middleware('throttle:api-login')->name('api.v1.mobile.login');
        Route::post('forgot-password', [AuthController::class, 'forgotPassword'])->middleware('throttle:api-login')->name('api.v1.mobile.forgot-password');
        Route::get('bootstrap', [WaterLogisticsApiController::class, 'mobileBootstrap'])->name('api.v1.mobile.bootstrap');
    });

    // Public Tenant Addons Status
    Route::get('addons/status', [AddonApiController::class, 'status'])->name('api.v1.addons.status');

    // Protected ERP Endpoints (Sanctum Token Required)
    Route::middleware('auth:sanctum')->group(function () {

        // Global Me & Identity Endpoint
        Route::get('me', [MeApiController::class, 'me'])->name('api.v1.me');

        // Mobile & Self-Service Company & Branch Creation
        Route::get('companies/creation-options', [MeApiController::class, 'companyCreationOptions'])->name('api.v1.companies.creation-options');
        Route::post('companies', [MeApiController::class, 'createCompany'])->name('api.v1.companies.create');
        Route::get('companies/{company}', [MeApiController::class, 'showCompany'])->whereNumber('company')->name('api.v1.companies.show');
        Route::match(['put', 'patch'], 'companies/{company}', [MeApiController::class, 'updateCompany'])->whereNumber('company')->name('api.v1.companies.update');
        Route::get('me/companies', [MeApiController::class, 'listCompanies'])->name('api.v1.me.companies.index');
        Route::post('me/companies', [MeApiController::class, 'createCompany'])->name('api.v1.me.companies.create');
        Route::get('me/companies/{company}', [MeApiController::class, 'showCompany'])->whereNumber('company')->name('api.v1.me.companies.show');
        Route::match(['put', 'patch'], 'me/companies/{company}', [MeApiController::class, 'updateCompany'])->whereNumber('company')->name('api.v1.me.companies.update');
        Route::get('companies/{company}/setup', [MeApiController::class, 'setupSummary'])->whereNumber('company')->name('api.v1.companies.setup');
        Route::get('companies/{company}/branches', [MeApiController::class, 'listBranches'])->whereNumber('company')->name('api.v1.companies.branches.index');
        Route::post('companies/{company}/branches', [MeApiController::class, 'createBranch'])->whereNumber('company')->name('api.v1.companies.branches.store');
        Route::match(['put', 'patch'], 'companies/{company}/branches/{branch}', [MeApiController::class, 'updateBranch'])->whereNumber('company')->whereNumber('branch')->name('api.v1.companies.branches.update');
        Route::post('companies/{company}/warehouses', [MeApiController::class, 'createWarehouse'])->whereNumber('company')->name('api.v1.companies.warehouses.store');
        Route::match(['put', 'patch'], 'companies/{company}/warehouses/{warehouse}', [MeApiController::class, 'updateWarehouse'])->whereNumber('company')->whereNumber('warehouse')->name('api.v1.companies.warehouses.update');
        Route::post('me/branches', [MeApiController::class, 'createBranch'])->name('api.v1.me.branches.store');

        // Beginner Setup Guided Tour (available anytime)
        Route::get('onboarding/guided-tour', [OnboardingTourApiController::class, 'show'])->name('api.v1.onboarding.guided-tour');
        Route::post('onboarding/guided-tour/progress', [OnboardingTourApiController::class, 'updateProgress'])->name('api.v1.onboarding.guided-tour.progress');

        // Setup deliberately does not require an existing branch or financial year.
        Route::get('company-context/financial-years', [\App\Http\Controllers\CompanyFinancialYearController::class, 'index'])->name('api.v1.company.financial-years.setup');
        Route::post('company-context/financial-years', [\App\Http\Controllers\CompanyFinancialYearController::class, 'store'])->name('api.v1.company.financial-years.store');

        // User & Session
        Route::prefix('auth')->group(function () {
            Route::get('me', [MeApiController::class, 'me'])->name('api.v1.auth.me');
            Route::post('change-password', [AuthController::class, 'changePassword'])->name('api.v1.auth.change-password');
            Route::post('logout', [AuthController::class, 'logout'])->name('api.v1.auth.logout');
        });

        // Protected Mobile API Endpoints (Sanctum Required)
        Route::prefix('mobile')->group(function () {
            Route::post('change-password', [AuthController::class, 'changePassword'])->name('api.v1.mobile.change-password');
            Route::get('dashboard/{role}', [WaterLogisticsApiController::class, 'roleDashboard'])->name('api.v1.mobile.dashboard');
            Route::get('workspace', [WaterLogisticsApiController::class, 'groupWorkspaceInsights'])->name('api.v1.mobile.workspace');
            Route::get('customers', [WaterLogisticsApiController::class, 'customersList'])->name('api.v1.mobile.customers');
            Route::post('customers', [WaterLogisticsApiController::class, 'customerOnboard'])->name('api.v1.mobile.customers.create');
            Route::get('products', [WaterLogisticsApiController::class, 'productsList'])->name('api.v1.mobile.products');
            Route::get('invoices', [WaterLogisticsApiController::class, 'invoicesList'])->name('api.v1.mobile.invoices');
            Route::get('sales-analytics', [WaterLogisticsApiController::class, 'salesAnalytics'])->name('api.v1.mobile.sales-analytics');
            Route::get('financials', [WaterLogisticsApiController::class, 'financials'])->name('api.v1.mobile.financials');
            Route::post('customer-onboard', [WaterLogisticsApiController::class, 'customerOnboard'])->name('api.v1.mobile.customer-onboard');
            Route::post('collect-payment', [WaterLogisticsApiController::class, 'collectPayment'])->name('api.v1.mobile.collect-payment');
            Route::post('spot-audit', [WaterLogisticsApiController::class, 'spotAudit'])->name('api.v1.mobile.spot-audit');
            Route::post('driver-surrender', [WaterLogisticsApiController::class, 'driverCashSurrender'])->name('api.v1.mobile.driver-surrender');
            Route::get('fleet/live', [WaterLogisticsApiController::class, 'fleetLive'])->name('api.v1.mobile.fleet.live');
            Route::get('fleet/driver-activity', [WaterLogisticsApiController::class, 'driverActivityTimeline'])->name('api.v1.mobile.fleet.driver-activity');
            Route::post('fleet/ping', [WaterLogisticsApiController::class, 'fleetPing'])->name('api.v1.mobile.fleet.ping');
            Route::post('fleet/ping/batch', [WaterLogisticsApiController::class, 'fleetPingBatch'])->name('api.v1.mobile.fleet.ping.batch');
            Route::get('fleet/tracks', [WaterLogisticsApiController::class, 'fleetTracks'])->name('api.v1.mobile.fleet.tracks');
            Route::get('fleet/tracks/summary', [WaterLogisticsApiController::class, 'fleetTracksSummary'])->name('api.v1.mobile.fleet.tracks.summary');
            Route::get('customers/{id}/history', [WaterLogisticsApiController::class, 'customerFullHistory'])->name('api.v1.mobile.customers.history');
            Route::post('customers/{id}/location', [WaterLogisticsApiController::class, 'updateCustomerLocation'])->name('api.v1.mobile.customers.location');
            Route::get('driver/manifest', [WaterLogisticsApiController::class, 'driverManifest'])->name('api.v1.mobile.driver.manifest');
        });

        // Direct Mobile Convenience Aliases
        Route::get('customers', [WaterLogisticsApiController::class, 'customersList'])->name('api.v1.customers.index');
        Route::post('customers', [WaterLogisticsApiController::class, 'customerOnboard'])->name('api.v1.customers.create.alias');
        Route::post('customer-onboard', [WaterLogisticsApiController::class, 'customerOnboard'])->name('api.v1.customer-onboard.alias');
        Route::get('financials', [WaterLogisticsApiController::class, 'financials'])->name('api.v1.financials.alias');
        Route::get('sales-analytics', [WaterLogisticsApiController::class, 'salesAnalytics'])->name('api.v1.sales-analytics.alias');
        Route::get('invoices', [WaterLogisticsApiController::class, 'invoicesList'])->name('api.v1.invoices.alias');
        Route::post('collect-payment', [WaterLogisticsApiController::class, 'collectPayment'])->name('api.v1.collect-payment.alias');
        Route::post('can-deliveries', [WaterLogisticsApiController::class, 'storeCanDelivery'])->name('api.v1.can-deliveries.alias');
        Route::post('trip-sheets', [WaterLogisticsApiController::class, 'storeTripSheet'])->name('api.v1.trip-sheets.alias');
        Route::post('plant-intakes', [WaterLogisticsApiController::class, 'storePlantIntake'])->name('api.v1.plant-intakes.alias');
        Route::get('routes', [WaterLogisticsApiController::class, 'routes'])->name('api.v1.routes.alias');
        Route::post('driver-surrender', [WaterLogisticsApiController::class, 'driverCashSurrender'])->name('api.v1.driver-surrender.alias');
        Route::post('spot-audit', [WaterLogisticsApiController::class, 'spotAudit'])->name('api.v1.spot-audit.alias');
        Route::get('customers/{id}/history', [WaterLogisticsApiController::class, 'customerFullHistory'])->name('api.v1.customers.history.alias');
        Route::post('operations/cafe-pos', [CafeApiController::class, 'storeOrder'])->middleware('company.context')->name('api.v1.cafe-pos.alias');
        Route::post('mobile/operations/cafe-pos', [CafeApiController::class, 'storeOrder'])->middleware('company.context')->name('api.v1.mobile.cafe-pos.alias');
        Route::post('cafe-orders', [CafeApiController::class, 'storeOrder'])->middleware('company.context')->name('api.v1.cafe-orders.alias');
        Route::post('stock-count', [InventoryApiController::class, 'stockCount'])->middleware('company.context')->name('api.v1.stock-count.alias');
        Route::post('admin/reset-demo-data', [WaterLogisticsApiController::class, 'resetDemoDataForGolive'])->name('api.v1.admin.reset-demo-data');

        // Sales & Invoicing
        Route::prefix('sales')->group(function () {
            Route::get('/', [SaleApiController::class, 'index'])->middleware('company.context')->name('api.v1.sales.index');
            Route::post('/', [SaleApiController::class, 'store'])->middleware('company.context')->name('api.v1.sales.store');
            Route::get('{id}', [SaleApiController::class, 'show'])->middleware('company.context')->name('api.v1.sales.show');
            Route::post('{id}/payments', [SaleApiController::class, 'addPayment'])->middleware('company.context')->name('api.v1.sales.add-payment');
            Route::post('{id}/reverse', [SaleApiController::class, 'reverse'])->middleware('company.context')->name('api.v1.sales.reverse');
            Route::delete('{id}', [SaleApiController::class, 'destroy'])->middleware('company.context')->name('api.v1.sales.destroy');
        });

        // Quotations & Proforma Estimates (A-14)
        Route::prefix('quotations')->middleware('company.context')->group(function () {
            Route::get('/', [SaleApiController::class, 'quotations'])->name('api.v1.quotations.index');
            Route::post('/', [SaleApiController::class, 'storeQuotation'])->name('api.v1.quotations.store');
            Route::post('{id}/convert', [SaleApiController::class, 'convertQuotation'])->name('api.v1.quotations.convert');
        });

        // Purchases & Procurement
        Route::prefix('purchases')->group(function () {
            Route::get('regular-vendors', [PurchaseApiController::class, 'regularVendors'])->middleware('company.context')->name('api.v1.purchases.regular-vendors');
            Route::post('quick', [PurchaseApiController::class, 'quickStore'])->middleware('company.context')->name('api.v1.purchases.quick');
            Route::get('/', [PurchaseApiController::class, 'index'])->middleware('company.context')->name('api.v1.purchases.index');
            Route::post('/', [PurchaseApiController::class, 'store'])->middleware('company.context')->name('api.v1.purchases.store');
            Route::get('{id}', [PurchaseApiController::class, 'show'])->middleware('company.context')->name('api.v1.purchases.show');
            Route::post('{id}/payments', [PurchaseApiController::class, 'addPayment'])->middleware('company.context')->name('api.v1.purchases.add-payment');
        });

        // Products & Catalog
        Route::prefix('products')->group(function () {
            Route::get('metadata', [ProductApiController::class, 'metadata'])->middleware('company.context')->name('api.v1.products.metadata');
            Route::get('branch-import/preview', [\App\Http\Controllers\Api\V1\BranchImportController::class, 'preview'])->middleware('company.context')->name('api.v1.products.branch-import.preview');
            Route::post('branch-import/execute', [\App\Http\Controllers\Api\V1\BranchImportController::class, 'execute'])->middleware('company.context')->name('api.v1.products.branch-import.execute');
            Route::get('/', [ProductApiController::class, 'index'])->middleware('company.context')->name('api.v1.products.index');
            Route::post('/', [ProductApiController::class, 'store'])->middleware('company.context')->name('api.v1.products.store');
            Route::get('search/{term}', [ProductApiController::class, 'search'])->middleware('company.context')->name('api.v1.products.search');
            Route::get('{id}', [ProductApiController::class, 'show'])->middleware('company.context')->name('api.v1.products.show');
            Route::put('{id}', [ProductApiController::class, 'update'])->middleware('company.context')->name('api.v1.products.update');
        });

        // Inventory & Warehouse Logistics
        Route::prefix('inventory')->group(function () {
            Route::get('valuation', [InventoryApiController::class, 'valuation'])->middleware('company.context')->name('api.v1.inventory.valuation');
            Route::post('transfer', [InventoryApiController::class, 'transfer'])->middleware('company.context')->name('api.v1.inventory.transfer');
            Route::post('stock-count', [InventoryApiController::class, 'stockCount'])->middleware('company.context')->name('api.v1.inventory.stock-count.direct');
        });

        // Double-Entry Accounting & Financial Ledger
        Route::prefix('accounting')->group(function () {
            Route::get('chart-of-accounts', [AccountingApiController::class, 'chartOfAccounts'])->middleware('company.context')->name('api.v1.accounting.coa');
            Route::get('trial-balance', [AccountingApiController::class, 'trialBalance'])->middleware('company.context')->name('api.v1.accounting.trial-balance');
            Route::get('profit-and-loss', [AccountingApiController::class, 'profitAndLoss'])->middleware('company.context')->name('api.v1.accounting.pnl');
            Route::get('balance-sheet', [AccountingApiController::class, 'balanceSheet'])->middleware('company.context')->name('api.v1.accounting.balance-sheet');
            Route::get('general-ledger/{id}', [AccountingApiController::class, 'generalLedger'])->middleware('company.context')->name('api.v1.accounting.gl');
            Route::post('journal-entries', [AccountingApiController::class, 'storeJournalEntry'])->middleware('company.context')->name('api.v1.accounting.journal-entry.store');
            Route::middleware('company.context')->controller(\App\Http\Controllers\Accounting\VoucherController::class)->group(function () {
                Route::post('vouchers', 'store')->name('api.v1.accounting.vouchers.store');
                Route::post('journal-entries/{id}/reverse', 'reverse')->name('api.v1.accounting.journal.reverse');
                Route::get('open-items', 'openItems')->name('api.v1.accounting.open-items');
                Route::post('allocations', 'allocate')->name('api.v1.accounting.allocations.store');
                Route::post('allocations/{id}/reverse', 'reverseAllocation')->name('api.v1.accounting.allocations.reverse');
                Route::post('period', 'period')->name('api.v1.accounting.period');
                Route::get('day-book', 'book')->defaults('type', 'day')->name('api.v1.accounting.day-book');
                Route::get('cash-book', 'book')->defaults('type', 'cash')->name('api.v1.accounting.cash-book');
                Route::get('ageing', 'ageing')->name('api.v1.accounting.ageing');
                Route::get('monthly-ledger/{id}', 'monthly')->name('api.v1.accounting.monthly-ledger');
            });
            Route::middleware('company.context')->controller(\App\Http\Controllers\Accounting\CollectionController::class)->group(function () {
                Route::get('collections', 'index')->name('api.v1.accounting.collections');
                Route::post('collections', 'store')->name('api.v1.accounting.collections.store');
                Route::put('collections/{id}', 'update')->name('api.v1.accounting.collections.update');
                Route::post('collection-preview', 'preview')->name('api.v1.accounting.collections.preview');
            });
        });

        // Partners (Customers & Suppliers)
        Route::get('partners/customers', [PartnerApiController::class, 'customers'])->middleware('company.context')->name('api.v1.partners.customers.index');
        Route::post('customers/{id}/credit-limit', [PartnerApiController::class, 'updateCreditLimit'])->middleware('company.context')->name('api.v1.customers.credit-limit');
        Route::get('suppliers', [PartnerApiController::class, 'suppliers'])->middleware('company.context')->name('api.v1.suppliers.index');
        Route::post('suppliers/{id}/pay', [PartnerApiController::class, 'paySupplier'])->middleware('company.context')->name('api.v1.suppliers.pay');

        // Unified Notifications & Push Tokens (G-04)
        Route::get('notifications', [WaterLogisticsApiController::class, 'notifications'])->name('api.v1.notifications.index');
        Route::post('notifications/{id}/read', [WaterLogisticsApiController::class, 'markNotificationRead'])->name('api.v1.notifications.read');
        Route::post('devices/push-token', [WaterLogisticsApiController::class, 'registerPushToken'])->name('api.v1.devices.push-token');

        // INDUSTRY ADDON: Water Logistics
        Route::prefix('water')->group(function () {
            // Customizable Vehicle Types (Add & Delete in-place)
            Route::get('vehicle-types', [WaterLogisticsApiController::class, 'vehicleTypesIndex'])->name('api.v1.water.vehicle-types.index');
            Route::post('vehicle-types', [WaterLogisticsApiController::class, 'storeVehicleType'])->name('api.v1.water.vehicle-types.store');
            Route::delete('vehicle-types/{code}', [WaterLogisticsApiController::class, 'destroyVehicleType'])->name('api.v1.water.vehicle-types.destroy');

            // Fleet Vehicles (Truck, Auto, Tanker, Can Vehicle, or Custom Type)
            Route::get('vehicles', [WaterLogisticsApiController::class, 'vehiclesIndex'])->name('api.v1.water.vehicles.index');
            Route::post('vehicles', [WaterLogisticsApiController::class, 'storeVehicle'])->name('api.v1.water.vehicles.store');
            Route::get('vehicles/{id}', [WaterLogisticsApiController::class, 'showVehicle'])->name('api.v1.water.vehicles.show');
            Route::match(['put', 'patch'], 'vehicles/{id}', [WaterLogisticsApiController::class, 'updateVehicle'])->name('api.v1.water.vehicles.update');
            Route::delete('vehicles/{id}', [WaterLogisticsApiController::class, 'destroyVehicle'])->name('api.v1.water.vehicles.destroy');

            // Two-Step Order-to-Dispatch Assignment Workflow
            Route::get('orders', [WaterLogisticsApiController::class, 'unifiedWaterOrders'])->name('api.v1.water.orders.index');
            Route::post('orders/{id}/assign-vehicle', [WaterLogisticsApiController::class, 'assignVehicleToOrder'])->name('api.v1.water.orders.assign-vehicle');
            Route::get('available-drivers', [WaterLogisticsApiController::class, 'availableDrivers'])->name('api.v1.water.available-drivers');
            Route::post('orders/{id}/assign-driver', [WaterLogisticsApiController::class, 'assignDriverToOrder'])->name('api.v1.water.orders.assign-driver');
            Route::post('can-orders/{id}/assign-vehicle', [WaterLogisticsApiController::class, 'assignVehicleToOrder'])->defaults('default_order_type', 'can')->name('api.v1.water.can-orders.assign-vehicle');
            Route::post('can-orders/{id}/assign-driver', [WaterLogisticsApiController::class, 'assignDriverToOrder'])->defaults('default_order_type', 'can')->name('api.v1.water.can-orders.assign-driver');
            Route::post('tanker-orders/{id}/assign-vehicle', [WaterLogisticsApiController::class, 'assignVehicleToOrder'])->defaults('default_order_type', 'tanker')->name('api.v1.water.tanker-orders.assign-vehicle');
            Route::post('tanker-orders/{id}/assign-driver', [WaterLogisticsApiController::class, 'assignDriverToOrder'])->defaults('default_order_type', 'tanker')->name('api.v1.water.tanker-orders.assign-driver');

            Route::get('routes', [WaterLogisticsApiController::class, 'routes'])->name('api.v1.water.routes');
            Route::get('pickup-points', [WaterLogisticsApiController::class, 'pickupPointsIndex'])->name('api.v1.water.pickup-points.index');
            Route::post('pickup-points', [WaterLogisticsApiController::class, 'storePickupPoint'])->name('api.v1.water.pickup-points.store');
            Route::post('payments/verify-proof', [WaterLogisticsApiController::class, 'verifyWaterPaymentProof'])->name('api.v1.water.payments.verify-proof');
            Route::get('trips', [WaterLogisticsApiController::class, 'trips'])->name('api.v1.water.trips.index');
            Route::get('trips/{id}/trail', [WaterLogisticsApiController::class, 'tripTrail'])->name('api.v1.water.trips.trail');
            Route::post('trips/{id}/process', [WaterLogisticsApiController::class, 'processTripOrder'])->name('api.v1.water.trips.process');
            Route::post('trip-sheets', [WaterLogisticsApiController::class, 'storeTripSheet'])->name('api.v1.water.trip-sheets');
            Route::get('can-orders', [WaterLogisticsApiController::class, 'canOrders'])->name('api.v1.water.can-orders.index');
            Route::post('can-orders', [WaterLogisticsApiController::class, 'storeCanOrder'])->name('api.v1.water.can-orders.store');
            Route::match(['put', 'patch'], 'can-orders/{id}', [WaterLogisticsApiController::class, 'updateCanOrder'])->name('api.v1.water.can-orders.update');
            Route::post('can-orders/{id}/adjust', [WaterLogisticsApiController::class, 'updateCanOrder'])->name('api.v1.water.can-orders.adjust');
            Route::post('can-orders/{id}/start', [WaterLogisticsApiController::class, 'startCanOrder'])->name('api.v1.water.can-orders.start');
            Route::post('can-orders/{id}/close', [WaterLogisticsApiController::class, 'closeCanOrder'])->name('api.v1.water.can-orders.close');
            Route::post('can-orders/{id}/cancel', [WaterLogisticsApiController::class, 'cancelCanOrder'])->name('api.v1.water.can-orders.cancel');
            Route::get('tanker-orders', [WaterLogisticsApiController::class, 'tankerOrders'])->name('api.v1.water.tanker-orders.index');
            Route::post('tanker-orders', [WaterLogisticsApiController::class, 'storeTankerOrder'])->name('api.v1.water.tanker-orders.store');
            Route::match(['put', 'patch'], 'tanker-orders/{id}', [WaterLogisticsApiController::class, 'updateTankerOrder'])->name('api.v1.water.tanker-orders.update');
            Route::post('tanker-orders/{id}/adjust', [WaterLogisticsApiController::class, 'updateTankerOrder'])->name('api.v1.water.tanker-orders.adjust');
            Route::post('tanker-orders/{id}/cancel', [WaterLogisticsApiController::class, 'cancelTankerOrder'])->name('api.v1.water.tanker-orders.cancel');
            Route::get('schedules', [WaterLogisticsApiController::class, 'schedulesIndex'])->name('api.v1.water.schedules.index');
            Route::post('schedules', [WaterLogisticsApiController::class, 'storeSchedule'])->name('api.v1.water.schedules.store');
            Route::match(['put', 'patch'], 'schedules/{id}', [WaterLogisticsApiController::class, 'updateSchedule'])->name('api.v1.water.schedules.update');
            Route::post('schedules/{id}/toggle', [WaterLogisticsApiController::class, 'toggleSchedule'])->name('api.v1.water.schedules.toggle');
            Route::post('schedules/{id}/skip', [WaterLogisticsApiController::class, 'skipSchedule'])->name('api.v1.water.schedules.skip');
            Route::post('schedules/{id}/generate-now', [WaterLogisticsApiController::class, 'generateScheduleNow'])->name('api.v1.water.schedules.generate-now');
            Route::post('schedules/generate-due', [WaterLogisticsApiController::class, 'generateDueSchedules'])->name('api.v1.water.schedules.generate-due');
            Route::post('can-deliveries', [WaterLogisticsApiController::class, 'storeCanDelivery'])->name('api.v1.water.can-deliveries');
            Route::get('plant-intakes', [WaterLogisticsApiController::class, 'plantIntakesIndex'])->name('api.v1.water.plant-intakes.index');
            Route::post('plant-intakes', [WaterLogisticsApiController::class, 'storePlantIntake'])->name('api.v1.water.plant-intakes');
            Route::post('driver-surrender', [WaterLogisticsApiController::class, 'driverCashSurrender'])->name('api.v1.water.driver-surrender');
            Route::get('driver-ledger', [WaterLogisticsApiController::class, 'driverLedger'])->name('api.v1.water.driver-ledger');
            Route::get('driver-settlements', [WaterLogisticsApiController::class, 'driverSettlements'])->name('api.v1.water.driver-settlements');
        });

        Route::get('mobile/driver/ledger', [WaterLogisticsApiController::class, 'driverLedger'])->name('api.v1.mobile.driver.ledger');
        Route::get('mobile/driver-settlements', [WaterLogisticsApiController::class, 'driverSettlements'])->name('api.v1.mobile.driver-settlements');

        // Fleet Dispatch & Vehicle Aliases (maps ApiEndpoints.fleet* directly)
        Route::prefix('fleet')->group(function () {
            Route::get('vehicles', [WaterLogisticsApiController::class, 'vehiclesIndex'])->name('api.v1.fleet.vehicles.index');
            Route::post('vehicles', [WaterLogisticsApiController::class, 'storeVehicle'])->name('api.v1.fleet.vehicles.store');
            Route::get('vehicles/{id}', [WaterLogisticsApiController::class, 'showVehicle'])->name('api.v1.fleet.vehicles.show');
            Route::match(['put', 'patch'], 'vehicles/{id}', [WaterLogisticsApiController::class, 'updateVehicle'])->name('api.v1.fleet.vehicles.update');
            Route::delete('vehicles/{id}', [WaterLogisticsApiController::class, 'destroyVehicle'])->name('api.v1.fleet.vehicles.destroy');
            Route::get('available-drivers', [WaterLogisticsApiController::class, 'availableDrivers'])->name('api.v1.fleet.available-drivers');
            Route::post('orders/{id}/assign-vehicle', [WaterLogisticsApiController::class, 'assignVehicleToOrder'])->name('api.v1.fleet.orders.assign-vehicle');
            Route::post('orders/{id}/assign-driver', [WaterLogisticsApiController::class, 'assignDriverToOrder'])->name('api.v1.fleet.orders.assign-driver');
            Route::get('driver-activity', [WaterLogisticsApiController::class, 'driverActivityTimeline'])->name('api.v1.fleet.driver-activity.alias');
            Route::post('tracks/batch', [WaterLogisticsApiController::class, 'fleetPingBatch'])->name('api.v1.fleet.tracks.batch');
            Route::get('tracks', [WaterLogisticsApiController::class, 'fleetTracks'])->name('api.v1.fleet.tracks');
            Route::get('tracks/summary', [WaterLogisticsApiController::class, 'fleetTracksSummary'])->name('api.v1.fleet.tracks.summary');
        });

        // INDUSTRY ADDON: Bakery & Cafe POS
        Route::prefix('cafe')->middleware('company.context')->group(function () {
            Route::get('menu', [CafeApiController::class, 'menu'])->name('api.v1.cafe.menu');
            Route::post('orders', [CafeApiController::class, 'storeOrder'])->name('api.v1.cafe.orders');
            Route::post('cafe-orders', [CafeApiController::class, 'storeOrder'])->name('api.v1.cafe.cafe-orders');
            Route::post('drawer-reconcile', [CafeApiController::class, 'reconcileDrawer'])->name('api.v1.cafe.drawer-reconcile');
        });

        // ERP POINT OF SALE (Shifts X/Z, Tables, Held Drafts, Split Payments, Returns, KDS, Kitchen Ops, Thermal Print)
        Route::prefix('pos')->middleware('company.context')->group(function () {
            Route::get('bootstrap', [\App\Http\Controllers\Api\V1\PosApiController::class, 'bootstrap'])->name('api.v1.pos.bootstrap');
            Route::get('tables', [\App\Http\Controllers\Api\V1\PosApiController::class, 'tables'])->name('api.v1.pos.tables');
            Route::get('shifts/current', [\App\Http\Controllers\Api\V1\PosApiController::class, 'currentShift'])->name('api.v1.pos.shifts.current');
            Route::post('shifts/open', [\App\Http\Controllers\Api\V1\PosApiController::class, 'openShift'])->name('api.v1.pos.shifts.open');
            Route::post('shifts/close', [\App\Http\Controllers\Api\V1\PosApiController::class, 'closeShift'])->name('api.v1.pos.shifts.close');
            Route::get('orders', [\App\Http\Controllers\Api\V1\PosApiController::class, 'orders'])->name('api.v1.pos.orders.index');
            Route::post('orders', [\App\Http\Controllers\Api\V1\PosApiController::class, 'storeOrder'])->name('api.v1.pos.orders.store');
            Route::get('orders/{id}', [\App\Http\Controllers\Api\V1\PosApiController::class, 'showOrder'])->name('api.v1.pos.orders.show');
            Route::post('orders/{id}/resume', [\App\Http\Controllers\Api\V1\PosApiController::class, 'resumeHeldOrder'])->name('api.v1.pos.orders.resume');
            Route::delete('orders/{id}/held', [\App\Http\Controllers\Api\V1\PosApiController::class, 'cancelHeldOrder'])->name('api.v1.pos.orders.cancel-held');
            Route::post('orders/{id}/refund', [\App\Http\Controllers\Api\V1\PosApiController::class, 'refundOrder'])->name('api.v1.pos.orders.refund');
            Route::post('orders/{id}/print-job', [\App\Http\Controllers\Api\V1\PosApiController::class, 'printOrderJob'])->name('api.v1.pos.orders.print-job');
            Route::get('kds', [\App\Http\Controllers\Api\V1\PosApiController::class, 'kds'])->name('api.v1.pos.kds.index');
            Route::post('kds/{id}/status', [\App\Http\Controllers\Api\V1\PosApiController::class, 'updateKdsStatus'])->name('api.v1.pos.kds.status');
            Route::patch('products/{id}/availability', [\App\Http\Controllers\Api\V1\PosApiController::class, 'toggleProductAvailability'])->name('api.v1.pos.products.availability');
            Route::post('production-batches', [\App\Http\Controllers\Api\V1\PosApiController::class, 'storeProductionBatch'])->name('api.v1.pos.production-batches.store');
            Route::post('wastage', [\App\Http\Controllers\Api\V1\PosApiController::class, 'storeWastage'])->name('api.v1.pos.wastage.store');
            Route::get('reorder-requests', [\App\Http\Controllers\Api\V1\PosApiController::class, 'reorderRequests'])->name('api.v1.pos.reorder-requests.index');
            Route::post('reorder-requests', [\App\Http\Controllers\Api\V1\PosApiController::class, 'storeReorderRequest'])->name('api.v1.pos.reorder-requests.store');
            Route::post('colors', [\App\Http\Controllers\Api\V1\PosApiController::class, 'saveColors'])->name('api.v1.pos.colors.save');
        });

        // INDUSTRY ADDON: Repair & RMA Service Center
        Route::prefix('repair')->group(function () {
            Route::get('jobs', [RepairApiController::class, 'jobs'])->name('api.v1.repair.jobs');
            Route::post('jobs', [RepairApiController::class, 'storeJob'])->name('api.v1.repair.store-job');
            Route::put('jobs/{id}/status', [RepairApiController::class, 'updateStatus'])->name('api.v1.repair.update-status');
        });

        // Expenses & Operational Outflows
        Route::prefix('expenses')->group(function () {
            Route::get('/', [ExpenseApiController::class, 'index'])->name('api.v1.expenses.index');
            Route::post('/', [ExpenseApiController::class, 'store'])->name('api.v1.expenses.store');
            Route::post('batch', [ExpenseApiController::class, 'storeBatch'])->name('api.v1.expenses.batch');
            Route::get('accounts-summary', [ExpenseApiController::class, 'accountsSummary'])->name('api.v1.expenses.accounts-summary');
            Route::get('categories', [ExpenseApiController::class, 'categories'])->name('api.v1.expenses.categories');
            Route::post('categories', [ExpenseApiController::class, 'storeCategory'])->name('api.v1.expenses.categories.store');
            Route::delete('{id}', [ExpenseApiController::class, 'destroy'])->name('api.v1.expenses.destroy');
        });

        // Organization & HRM (Attendance, Leaves, Staff, Drivers & Payroll)
        Route::prefix('hrm')->group(function () {
            Route::get('metadata', [HrmApiController::class, 'metadata'])->name('api.v1.hrm.metadata');
            // Drivers Configuration & Available List
            Route::get('drivers', [HrmApiController::class, 'driversIndex'])->name('api.v1.hrm.drivers.index');
            Route::post('drivers', [HrmApiController::class, 'storeDriver'])->name('api.v1.hrm.drivers.store');
            Route::match(['put', 'patch'], 'drivers/{id}', [HrmApiController::class, 'updateDriver'])->name('api.v1.hrm.drivers.update');

            // Staff & HRM Employees
            Route::get('employees', [HrmApiController::class, 'employeesIndex'])->name('api.v1.hrm.employees.index');
            Route::post('employees', [HrmApiController::class, 'storeEmployee'])->name('api.v1.hrm.employees.store');
            Route::match(['put', 'patch'], 'employees/{id}', [HrmApiController::class, 'updateEmployee'])->name('api.v1.hrm.employees.update');

            // Attendance Tracking & Calculation Summary
            Route::get('attendance/geofence', [HrmApiController::class, 'getGeofenceConfig'])->name('api.v1.hrm.attendance.geofence.get');
            Route::post('attendance/geofence', [HrmApiController::class, 'updateGeofenceConfig'])->name('api.v1.hrm.attendance.geofence.update');
            Route::get('attendance/delegates', [HrmApiController::class, 'attendanceDelegates'])->name('api.v1.hrm.attendance.delegates');
            Route::post('attendance/delegates', [HrmApiController::class, 'saveAttendanceDelegates'])->name('api.v1.hrm.attendance.delegates.save');
            Route::get('attendance/roster', [HrmApiController::class, 'attendanceRoster'])->name('api.v1.hrm.attendance.roster');
            Route::post('attendance/bulk-mark', [HrmApiController::class, 'bulkMarkAttendance'])->name('api.v1.hrm.attendance.bulk-mark');
            Route::post('attendance/geofence-heartbeat', [HrmApiController::class, 'geofenceHeartbeat'])->name('api.v1.hrm.attendance.geofence-heartbeat');
            Route::get('attendance/daily-summary', [HrmApiController::class, 'dailySummary'])->name('api.v1.hrm.attendance.daily-summary');
            Route::get('attendance/status', [HrmApiController::class, 'status'])->name('api.v1.hrm.attendance.status');
            Route::post('attendance/check-in', [HrmApiController::class, 'checkIn'])->name('api.v1.hrm.check-in');
            Route::post('attendance/check-out', [HrmApiController::class, 'checkOut'])->name('api.v1.hrm.check-out');
            Route::get('attendance/summary', [HrmApiController::class, 'attendanceSummary'])->name('api.v1.hrm.attendance.summary');

            // Payroll Calculations, Disbursals & Employee Transactions
            Route::post('payroll/calculate', [HrmApiController::class, 'calculatePayrollPreview'])->name('api.v1.hrm.payroll.calculate');
            Route::get('payroll', [HrmApiController::class, 'payrollsIndex'])->name('api.v1.hrm.payroll.index');
            Route::post('payroll', [HrmApiController::class, 'storePayroll'])->name('api.v1.hrm.payroll.store');
            Route::post('transactions', [HrmApiController::class, 'storeEmployeeTransaction'])->name('api.v1.hrm.transactions.store');

            Route::get('leaves', [HrmApiController::class, 'leaves'])->name('api.v1.hrm.leaves');
            Route::post('leaves', [HrmApiController::class, 'applyLeave'])->name('api.v1.hrm.apply-leave');
            Route::post('leaves/{id}/approve', [HrmApiController::class, 'approveLeave'])->name('api.v1.hrm.leaves.approve');
            Route::post('leaves/{id}/reject', [HrmApiController::class, 'rejectLeave'])->name('api.v1.hrm.leaves.reject');
            Route::get('leave-types', [HrmApiController::class, 'leaveTypes'])->name('api.v1.hrm.leave-types');
        });

        // Mobile Analytics & Reporting
        Route::prefix('reports')->group(function () {
            Route::get('sales', [ReportApiController::class, 'sales'])->name('api.v1.reports.sales');
            Route::get('purchases', [ReportApiController::class, 'purchases'])->name('api.v1.reports.purchases');
            Route::get('stock', [ReportApiController::class, 'stock'])->name('api.v1.reports.stock');
            Route::get('customers/{id}/ledger', [ReportApiController::class, 'customerLedger'])->name('api.v1.reports.customer-ledger');
        });

        // Super Admin Role & Staff Read/Write Permission Matrix
        Route::prefix('permissions')->group(function () {
            Route::get('matrix', [\App\Http\Controllers\Api\V1\PermissionMatrixApiController::class, 'matrix'])->name('api.v1.permissions.matrix');
            Route::put('roles/{roleId}', [\App\Http\Controllers\Api\V1\PermissionMatrixApiController::class, 'updateRole'])->name('api.v1.permissions.roles.update');
            Route::get('users/{userId}', [\App\Http\Controllers\Api\V1\PermissionMatrixApiController::class, 'showUser'])->name('api.v1.permissions.users.show');
            Route::put('users/{userId}', [\App\Http\Controllers\Api\V1\PermissionMatrixApiController::class, 'updateUser'])->name('api.v1.permissions.users.update');
        });
    });
});

require __DIR__.'/compliance_api.php';
