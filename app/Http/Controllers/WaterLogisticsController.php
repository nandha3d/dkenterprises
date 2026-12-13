<?php

namespace App\Http\Controllers;

use App\Models\Customer;
use App\Models\Employee;
use App\Models\Product;
use App\Models\WaterCanDelivery;
use App\Models\WaterCanRoute;
use App\Models\WaterTanker;
use App\Models\WaterTankerTrip;
use App\Services\Accounting\AccountingService;
use App\Services\Water\FleetDispatchService;
use App\Services\Water\VehicleTrackAuditService;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Validation\ValidationException;

class WaterLogisticsController extends Controller
{
    protected $accountingService;

    public function __construct(AccountingService $accountingService)
    {
        $this->accountingService = $accountingService;
    }

    private function resolveActiveCompanyId(Request $request): ?int
    {
        $companyContext = $request->attributes->get(\App\Services\Platform\CompanyContext::class);
        $companyId = $companyContext?->companyId ?? session('company_id');
        return $companyId ? (int) $companyId : null;
    }

    private function resolveActiveBranchId(Request $request, ?int $companyId): ?int
    {
        $companyContext = $request->attributes->get(\App\Services\Platform\CompanyContext::class);
        $branchId = $companyContext?->branchId ?? (session('branch_id') ? (int) session('branch_id') : null);
        if (!$branchId && $companyId) {
            $branchId = DB::table('company_branches')
                ->where('company_id', $companyId)
                ->where('is_active', 1)
                ->orderByRaw("CASE WHEN branch_type = 'main' THEN 0 ELSE 1 END")
                ->orderBy('id')
                ->value('id');
        }
        return $branchId ? (int) $branchId : null;
    }

    private function isMainBranch(?int $branchId): bool
    {
        if (!$branchId) {
            return true;
        }
        return DB::table('company_branches')->where('id', $branchId)->value('branch_type') === 'main';
    }

    private function resolveCompanyVertical(?int $companyId, ?\App\Models\Company $activeCompany): ?string
    {
        if ($companyId && Schema::hasTable('company_industry_settings')) {
            $profileKey = strtolower(trim((string) DB::table('company_industry_settings')->where('company_id', $companyId)->value('profile_key')));
            if (in_array($profileKey, ['bulk_water', 'packaged_water'], true)) {
                return $profileKey;
            }
        }

        if ($activeCompany) {
            $compInd = strtolower(trim((string) ($activeCompany->industry ?? '')));
            if (in_array($compInd, ['bulk_water', 'packaged_water'], true)) {
                return $compInd;
            }
            $haystack = strtolower(trim(($activeCompany->code ?? '') . ' ' . ($activeCompany->trade_name ?? '') . ' ' . ($activeCompany->legal_name ?? '')));
            if (str_contains($haystack, 'tanker') || str_contains($haystack, 'murugan') || str_contains($haystack, 'tmws') || str_contains($haystack, 'stmw') || str_contains($haystack, 'bulk')) {
                return 'bulk_water';
            }
            if (str_contains($haystack, 'drink') || str_contains($haystack, 'can') || str_contains($haystack, 'waters')) {
                return 'packaged_water';
            }
        }

        return null;
    }

    public function index(Request $request)
    {
        $companyId = $this->resolveActiveCompanyId($request);
        $branchId = $this->resolveActiveBranchId($request, $companyId);
        $isMainBranch = $this->isMainBranch($branchId);
        $activeCompany = $companyId ? \App\Models\Company::find($companyId) : null;
        $requestedVertical = strtolower(trim((string) $request->query('vertical', '')));
        $industry = in_array($requestedVertical, ['bulk_water', 'packaged_water'], true)
            ? $requestedVertical
            : ($this->resolveCompanyVertical($companyId, $activeCompany) ?? 'packaged_water');

        $dispatch = app(FleetDispatchService::class);
        $vehicleTypes = $dispatch->getVehicleTypes($companyId);
        $waterProducts = Product::withoutGlobalScopes()
            ->where('is_active', true)
            ->when($companyId, fn ($q) => $q->where(fn ($sub) => $sub->where('company_id', $companyId)->orWhereNull('company_id')))
            ->orderByDesc('is_water_logistics')
            ->orderBy('name')
            ->get();
        $empCols = ['id', 'name', 'phone_number', 'user_id'];
        foreach (['role_id', 'role_type', 'assigned_vehicle_type'] as $col) {
            if (Schema::hasColumn('employees', $col)) {
                $empCols[] = $col;
            }
        }
        $roleNamesById = Schema::hasTable('roles')
            ? DB::table('roles')->pluck('name', 'id')->all()
            : [];
        $employees = Employee::withoutGlobalScopes()
            ->where('is_active', true)
            ->when($companyId && Schema::hasColumn('employees', 'company_id'), fn ($q) => $q->where(fn ($sub) => $sub->where('company_id', $companyId)->orWhereNull('company_id')))
            ->orderBy('name')
            ->get($empCols)
            ->map(function ($emp) use ($roleNamesById) {
                if (empty($emp->role_type)) {
                    $rName = strtolower((string) ($roleNamesById[$emp->role_id ?? 0] ?? ''));
                    if (str_contains($rName, 'tanker')) {
                        $emp->role_type = 'tanker_driver';
                    } elseif (str_contains($rName, 'driver')) {
                        $emp->role_type = 'driver';
                    } else {
                        $emp->role_type = $rName ?: 'staff';
                    }
                }
                return $emp;
            });
        $fleetVehicles = collect([]);

        if ($industry === 'packaged_water') {
            // Strict Packaged Water isolation: Packaged drinking water only. Never query or compute bulk tankers.
            $tankers = collect([]);
            $trips = collect([]);
            $totalTankerTrips = 0;
            $totalWaterDispatchedKl = 0.0;
            $totalTankerRevenue = 0.0;
            $totalTankerExpenses = 0.0;

            $fleetVehicles = WaterTanker::where('is_active', true)
                ->with(['defaultProduct', 'driverEmployee'])
                ->when($companyId, fn ($q) => $q->where(fn ($sub) => $sub->where('company_id', $companyId)->orWhereNull('company_id')))
                ->where(fn ($q) => $q->where('vehicle_type', '!=', 'tanker')->orWhereNull('vehicle_type'))
                ->orderBy('vehicle_number')
                ->get();

            $routes = WaterCanRoute::where('is_active', true)
                ->when($companyId, fn ($q) => $q->where(fn ($sub) => $sub->where('company_id', $companyId)->orWhereNull('company_id')))
                ->get();
            $delHasBranchCol = Schema::hasColumn('water_can_deliveries', 'branch_id');
            $deliveries = WaterCanDelivery::with(['route', 'customer'])
                ->when($companyId, fn ($q) => $q->where(fn ($sub) => $sub->where('company_id', $companyId)->orWhereNull('company_id')))
                ->when($branchId && $delHasBranchCol, fn ($q) => $q->where(function ($sub) use ($branchId, $isMainBranch) {
                    $sub->where('branch_id', $branchId);
                    if ($isMainBranch) {
                        $sub->orWhereNull('branch_id');
                    }
                }))
                ->latest()->take(50)->get();
            $customers = Customer::where('is_active', true)
                ->when($companyId, fn ($q) => $q->where('company_id', $companyId))
                ->select('id', 'name', 'phone_number')
                ->get();

            $canInventories = DB::table('water_can_inventories')
                ->leftJoin('customers', 'water_can_inventories.customer_id', '=', 'customers.id')
                ->when($companyId && Schema::hasColumn('water_can_inventories', 'company_id'), fn ($q) => $q->where('water_can_inventories.company_id', $companyId))
                ->select('water_can_inventories.*', 'customers.name as customer_name', 'customers.phone_number')
                ->get();

            $nonCompletedStatuses = ['ordered', 'pending', 'dispatched', 'assigned', 'in_transit', 'cancelled'];
            $delBase = WaterCanDelivery::when($companyId, fn ($q) => $q->where('company_id', $companyId))
                ->when($branchId && $delHasBranchCol, fn ($q) => $q->where(function ($sub) use ($branchId, $isMainBranch) {
                    $sub->where('branch_id', $branchId);
                    if ($isMainBranch) {
                        $sub->orWhereNull('branch_id');
                    }
                }));
            $totalCanDeliveries = (int) (clone $delBase)->whereNotIn(DB::raw("LOWER(COALESCE(status, 'completed'))"), $nonCompletedStatuses)->sum('cans_delivered');
            $totalCanRevenue = (float) (clone $delBase)->whereNotIn(DB::raw("LOWER(COALESCE(status, 'completed'))"), $nonCompletedStatuses)->sum('total_amount');
            $invBase = DB::table('water_can_inventories')->when($companyId && Schema::hasColumn('water_can_inventories', 'company_id'), fn ($q) => $q->where('company_id', $companyId));
            $totalCansHeld = (int) (clone $invBase)->sum('total_cans_held');
            $totalDepositHeld = (float) (clone $invBase)->sum('deposit_held');
            $activeRoutesCount = $routes->count();
        } else {
            // Strict Bulk Water isolation: Bulk commercial water tankers only. Never query or compute packaged water routes.
            $routes = collect([]);
            $deliveries = collect([]);
            $canInventories = collect([]);
            $totalCanDeliveries = 0;
            $totalCanRevenue = 0.0;
            $totalCansHeld = 0;
            $totalDepositHeld = 0.0;
            $activeRoutesCount = 0;

            $tankers = WaterTanker::where('is_active', true)
                ->with(['defaultProduct', 'driverEmployee'])
                ->when($companyId, fn ($q) => $q->where(fn ($sub) => $sub->where('company_id', $companyId)->orWhereNull('company_id')))
                ->orderBy('vehicle_number')
                ->get();
            $fleetVehicles = $tankers;
            $tripHasBranchCol = Schema::hasColumn('water_tanker_trips', 'branch_id');
            $trips = WaterTankerTrip::with(['tanker', 'customer'])
                ->when($companyId, fn ($q) => $q->where(fn ($sub) => $sub->where('company_id', $companyId)->orWhereNull('company_id')))
                ->when($branchId && $tripHasBranchCol, fn ($q) => $q->where(function ($sub) use ($branchId, $isMainBranch) {
                    $sub->where('branch_id', $branchId);
                    if ($isMainBranch) {
                        $sub->orWhereNull('branch_id');
                    }
                }))
                ->latest()->take(50)->get();
            $customers = Customer::where('is_active', true)
                ->when($companyId, fn ($q) => $q->where('company_id', $companyId))
                ->select('id', 'name', 'phone_number')
                ->get();

            $tripBase = WaterTankerTrip::when($companyId, fn ($q) => $q->where(fn ($sub) => $sub->where('company_id', $companyId)->orWhereNull('company_id')))
                ->when($branchId && $tripHasBranchCol, fn ($q) => $q->where(function ($sub) use ($branchId, $isMainBranch) {
                    $sub->where('branch_id', $branchId);
                    if ($isMainBranch) {
                        $sub->orWhereNull('branch_id');
                    }
                }));
            $totalTankerTrips = (clone $tripBase)->count();
            $totalWaterDispatchedKl = (float) (clone $tripBase)->sum('water_quantity_kl');
            $totalTankerRevenue = (float) (clone $tripBase)->sum('trip_rate');
            $totalTankerExpenses = (float) (clone $tripBase)->sum(DB::raw('COALESCE(diesel_expense, 0) + COALESCE(driver_batta, 0) + COALESCE(toll_expense, 0)'));
        }

        return view('backend.water_logistics.index', compact(
            'tankers', 'fleetVehicles', 'trips', 'routes', 'deliveries', 'customers', 'canInventories',
            'vehicleTypes', 'waterProducts', 'employees',
            'totalTankerTrips', 'totalWaterDispatchedKl', 'totalCanDeliveries', 'totalTankerRevenue',
            'totalTankerExpenses', 'totalCanRevenue', 'totalCansHeld', 'totalDepositHeld', 'activeRoutesCount',
            'activeCompany', 'industry'
        ));
    }

    public function storeTankerTrip(Request $request)
    {
        $request->validate([
            'tanker_id' => 'required',
            'customer_id' => 'required',
            'destination_site' => 'required|string',
            'water_quantity_kl' => 'required|numeric|min:0.5',
            'trip_rate' => 'required|numeric|min:0',
        ]);

        $tripNumber = 'TRIP-' . date('Ymd') . '-' . rand(100, 999);
        $companyId = $this->resolveActiveCompanyId($request);
        $tanker = WaterTanker::find($request->tanker_id);
        $activeCompName = $companyId ? (DB::table('companies')->where('id', $companyId)->value('trade_name') ?? 'Mother Plant') : 'Mother Plant';
        $unloadedComps = $request->input('unloaded_compartments_json');
        if (is_string($unloadedComps) && $unloadedComps !== '') {
            $unloadedComps = json_decode($unloadedComps, true);
        }

        $tripRecord = DB::transaction(function () use ($request, $tripNumber, $companyId, $tanker, $activeCompName, $unloadedComps) {
            $paymentMode = (string) ($request->input('payment_mode') ?? 'Credit');
            $isCredit = stripos($paymentMode, 'credit') !== false;
            $paidAmount = $request->filled('paid_amount')
                ? ($isCredit && (float) $request->input('paid_amount') >= (float) $request->trip_rate
                    ? 0.0
                    : max(0.0, (float) $request->input('paid_amount')))
                : ($isCredit ? 0.0 : (float) $request->trip_rate);

            $tripCreateData = [
                'company_id' => $companyId ?? $tanker?->company_id,
                'trip_number' => $tripNumber,
                'tanker_id' => $request->tanker_id,
                'product_id' => $request->input('product_id') ?: $tanker?->default_product_id,
                'customer_id' => $request->customer_id,
                'trip_date' => $request->trip_date ?? now()->toDateString(),
                'source_plant' => $request->source_plant ?: ($activeCompName . ' RO Plant'),
                'destination_site' => $request->destination_site,
                'water_quantity_kl' => $request->water_quantity_kl,
                'unload_type' => $request->input('unload_type', 'full_load'),
                'billing_mode' => $request->input('billing_mode') ?: ($tanker?->billing_mode ?? 'volume_kl'),
                'segments_count' => is_array($unloadedComps) && count($unloadedComps) > 0 ? count($unloadedComps) : 1,
                'unloaded_compartments_json' => is_array($unloadedComps) ? $unloadedComps : null,
                'trip_rate' => $request->trip_rate,
                'diesel_expense' => $request->diesel_expense ?? 0,
                'toll_expense' => $request->toll_expense ?? 0,
                'driver_batta' => $request->driver_batta ?? 0,
                'site_receiver_name' => $request->site_receiver_name,
                'status' => 'delivered',
                'notes' => $request->notes,
                'created_by' => Auth::id() ?? 1,
            ];
            if (Schema::hasColumn('water_tanker_trips', 'payment_mode')) {
                $tripCreateData['payment_mode'] = $paymentMode;
            }
            if (Schema::hasColumn('water_tanker_trips', 'paid_amount')) {
                $tripCreateData['paid_amount'] = $paidAmount;
            }
            $resolvedCompId = (int) ($companyId ?? $tanker?->company_id ?? 1);
            $resolvedBranchId = $this->resolveActiveBranchId($request, $resolvedCompId);
            if ($resolvedBranchId && Schema::hasColumn('water_tanker_trips', 'branch_id')) {
                $tripCreateData['branch_id'] = $resolvedBranchId;
            }
            $trip = WaterTankerTrip::create($tripCreateData);

            // Sync completed Tanker Trip to ERP `sales` table so Customer Portal reflects credit dues immediately
            if ((int) $request->customer_id > 0 && (float) $request->trip_rate > 0) {
                try {
                    $klQty = max(0.5, (float) $request->water_quantity_kl);
                    $unitPrice = round(((float) $request->trip_rate) / $klQty, 4);
                    $saleId = app(\App\Services\ERP\VerticalSaleSyncService::class)->syncCompletedSale([
                        'company_id' => $resolvedCompId,
                        'branch_id' => $resolvedBranchId,
                        'customer_id' => (int) $request->customer_id,
                        'user_id' => Auth::id() ?? 1,
                        'reference_no' => $tripNumber,
                        'sale_date' => $request->trip_date ?? now()->toDateString(),
                        'paid_amount' => $paidAmount,
                        'payment_mode' => $paymentMode,
                        'sale_type' => 'water_tanker',
                        'credit_days' => $paidAmount < ((float) $request->trip_rate - 0.01) ? 15 : 0,
                        'sale_note' => "Bulk Tanker Supply ({$tripNumber}) - {$request->destination_site}",
                        'items' => [[
                            'product_code' => 'BLK-TANKER',
                            'name' => 'Bulk Tanker Water Supply (' . rtrim(rtrim(number_format($klQty, 2, '.', ''), '0'), '.') . ' KL)',
                            'qty' => $klQty,
                            'unit_price' => $unitPrice,
                            'discount' => 0.0,
                            'hsn_sac' => '22019090',
                        ]],
                    ]);
                    if ($saleId > 0 && Schema::hasColumn('water_tanker_trips', 'sale_id')) {
                        DB::table('water_tanker_trips')->where('id', $trip->id)->update(['sale_id' => $saleId]);
                    }
                } catch (\Throwable $e) {
                }
            }

            // Automatically post double-entry revenue & expense entries if sale sync did not already post them
            if ($request->trip_rate > 0 && empty($saleId)) {
                try {
                    $coaCash = DB::table('chart_of_accounts')->where('company_id', $resolvedCompId)->where('code', '1010')->value('id');
                    $coaAr = DB::table('chart_of_accounts')->where('company_id', $resolvedCompId)->where('code', '1030')->value('id');
                    $coaRev = DB::table('chart_of_accounts')->where('company_id', $resolvedCompId)->where('code', '4010')->value('id');
                    $coaExp = DB::table('chart_of_accounts')->where('company_id', $resolvedCompId)->where('code', '5020')->value('id');
                    if ($coaAr && $coaRev) {
                        $items = [
                            ['chart_of_account_id' => $coaAr, 'debit' => (float) $request->trip_rate, 'credit' => 0, 'memo' => 'Water Tanker AR receivable'],
                            ['chart_of_account_id' => $coaRev, 'debit' => 0, 'credit' => (float) $request->trip_rate, 'memo' => 'Bulk Water Tanker Logistics Revenue'],
                        ];
                        $diesel = (float) ($request->diesel_expense ?? 0);
                        $batta = (float) ($request->driver_batta ?? 0);
                        $expenses = $diesel + $batta;
                        if ($expenses > 0 && $coaExp && $coaCash) {
                            $items[] = ['chart_of_account_id' => $coaExp, 'debit' => $expenses, 'credit' => 0, 'memo' => 'Tanker Diesel & Driver Batta Trip Expense'];
                            $items[] = ['chart_of_account_id' => $coaCash, 'debit' => 0, 'credit' => $expenses, 'memo' => 'Cash disbursement for tanker trip expenses'];
                        }
                        $this->accountingService->postJournalEntry([
                            'entry_date' => $request->trip_date ?? now()->toDateString(),
                            'reference_type' => 'WaterTankerTrip',
                            'reference_id' => $trip->id,
                            'reference_no' => $tripNumber,
                            'description' => "Water Tanker Trip [{$tripNumber}] {$request->water_quantity_kl}KL to {$request->destination_site}",
                        ], $items);
                    }
                } catch (\Throwable $e) {
                }
            }
            return $trip;
        });

        return redirect()->back()->with('message', "Tanker Trip {$tripNumber} logged and financial ledger updated successfully.");
    }

    public function storeCanDelivery(Request $request)
    {
        $request->validate([
            'route_id' => 'required',
            'customer_id' => 'required',
            'cans_delivered' => 'required|integer|min:1',
            'can_rate' => 'required|numeric|min:1',
        ]);

        $delNumber = 'CAN-' . date('Ymd') . '-' . rand(100, 999);
        $totalAmount = (int)$request->cans_delivered * (float)$request->can_rate;
        $paymentMode = (string) ($request->payment_mode ?? 'Cash');
        $isCredit = stripos($paymentMode, 'credit') !== false;
        $paidAmount = $request->filled('paid_amount')
            ? ($isCredit && (float) $request->paid_amount >= $totalAmount ? 0.0 : max(0.0, (float) $request->paid_amount))
            : ($isCredit ? 0.0 : $totalAmount);
        $companyId = $this->resolveActiveCompanyId($request);
        $branchId = $this->resolveActiveBranchId($request, $companyId);

        DB::transaction(function () use ($request, $delNumber, $totalAmount, $paidAmount, $paymentMode, $companyId, $branchId) {
            // Calculate customer live can balance
            $prevHeld = DB::table('water_can_inventories')->where('customer_id', $request->customer_id)->value('total_cans_held') ?? 0;
            $newHeld = $prevHeld + (int)$request->cans_delivered - (int)($request->empty_cans_returned ?? 0);

            $routeDefaultLoad = (int) (DB::table('water_can_routes')->where('id', $request->route_id)->value('daily_avg_cans') ?? 0);
            $deliveryData = [
                'delivery_no' => $delNumber,
                'delivery_date' => $request->delivery_date ?? now()->toDateString(),
                'route_id' => $request->route_id,
                'customer_id' => $request->customer_id,
                'morning_loaded_cans' => $request->morning_loaded_cans ?? $routeDefaultLoad,
                'cans_delivered' => $request->cans_delivered,
                'empty_cans_returned' => $request->empty_cans_returned ?? 0,
                'can_rate' => $request->can_rate,
                'total_amount' => $totalAmount,
                'paid_amount' => $paidAmount,
                'payment_mode' => $paymentMode,
                'balance_cans_held' => $newHeld,
                'status' => 'delivered',
                'created_by' => Auth::id() ?? 1,
            ];
            if ($branchId && Schema::hasColumn('water_can_deliveries', 'branch_id')) {
                $deliveryData['branch_id'] = $branchId;
            }
            $delivery = WaterCanDelivery::create($deliveryData);

            if ((int) $request->customer_id > 0 && $totalAmount > 0) {
                try {
                    $resolvedCompId = (int) ($companyId ?? DB::table('customers')->where('id', $request->customer_id)->value('company_id') ?? 1);
                    $saleId = app(\App\Services\ERP\VerticalSaleSyncService::class)->syncCompletedSale([
                        'company_id' => $resolvedCompId,
                        'branch_id' => $branchId ?: $this->resolveActiveBranchId($request, $resolvedCompId),
                        'customer_id' => (int) $request->customer_id,
                        'user_id' => Auth::id() ?? 1,
                        'reference_no' => $delNumber,
                        'sale_date' => $request->delivery_date ?? now()->toDateString(),
                        'paid_amount' => $paidAmount,
                        'payment_mode' => $paymentMode,
                        'sale_type' => 'water_can',
                        'credit_days' => $paidAmount < ($totalAmount - 0.01) ? 15 : 0,
                        'sale_note' => "20L Can Supply ({$delNumber})",
                        'items' => [[
                            'product_code' => 'WAT-CAN20L',
                            'name' => '20L Packaged Drinking Water',
                            'qty' => (int) $request->cans_delivered,
                            'unit_price' => (float) $request->can_rate,
                            'discount' => 0.0,
                            'hsn_sac' => '22011010',
                        ]],
                    ]);
                    if ($saleId > 0 && Schema::hasColumn('water_can_deliveries', 'sale_id')) {
                        DB::table('water_can_deliveries')->where('id', $delivery->id)->update(['sale_id' => $saleId]);
                    }
                } catch (\Throwable $e) {
                }
            }

            // Update anti-theft live can balance
            DB::table('water_can_inventories')->updateOrInsert(
                ['customer_id' => $request->customer_id],
                [
                    'total_cans_held' => $newHeld,
                    'last_delivery_date' => now(),
                    'updated_at' => now(),
                ]
            );

            // Double entry fallback if sale sync did not already post journal
            if ($totalAmount > 0 && empty($saleId)) {
                try {
                    $resolvedCompId = (int) ($companyId ?? DB::table('customers')->where('id', $request->customer_id)->value('company_id') ?? 1);
                    $coaCash = DB::table('chart_of_accounts')->where('company_id', $resolvedCompId)->where('code', '1010')->value('id');
                    $coaAr = DB::table('chart_of_accounts')->where('company_id', $resolvedCompId)->where('code', '1030')->value('id');
                    $coaRev = DB::table('chart_of_accounts')->where('company_id', $resolvedCompId)->where('code', '4010')->value('id');
                    if ($coaRev && ($paidAmount <= 0 || $coaCash) && (($totalAmount - $paidAmount) <= 0 || $coaAr)) {
                        $items = [];
                        if ($paidAmount > 0 && $coaCash) {
                            $items[] = ['chart_of_account_id' => $coaCash, 'debit' => $paidAmount, 'credit' => 0, 'memo' => 'Packaged Drinking Water Cash/UPI collection'];
                        }
                        $due = $totalAmount - $paidAmount;
                        if ($due > 0 && $coaAr) {
                            $items[] = ['chart_of_account_id' => $coaAr, 'debit' => $due, 'credit' => 0, 'memo' => 'Packaged Drinking Water Customer Due balance'];
                        }
                        $items[] = ['chart_of_account_id' => $coaRev, 'debit' => 0, 'credit' => $totalAmount, 'memo' => 'Packaged Drinking Water Sales Revenue'];

                        $this->accountingService->postJournalEntry([
                            'entry_date' => $request->delivery_date ?? now()->toDateString(),
                            'reference_type' => 'WaterCanDelivery',
                            'reference_id' => $delivery->id,
                            'reference_no' => $delNumber,
                            'description' => "Packaged Drinking Water Delivery [{$delNumber}] {$request->cans_delivered} units",
                        ], $items);
                    }
                } catch (\Throwable $e) {
                }
            }
        });

        return redirect()->back()->with('message', "Packaged Drinking Water Delivery {$delNumber} recorded. Customer container balance updated.");
    }

    private function applyPackagedWaterRequestContext(Request $request): void
    {
        $activeId = $this->resolveActiveCompanyId($request);
        if ($activeId) {
            $activeComp = \App\Models\Company::find($activeId);
            if ($this->resolveCompanyVertical($activeId, $activeComp) === 'packaged_water') {
                $request->headers->set('X-Company-ID', (string) $activeId);
                $request->attributes->set('erp.company_id', $activeId);
                return;
            }
        }
        $user = Auth::user();
        if ($user && \App\Support\StaffIdentityResolver::isSuperAdmin($user)) {
            $pwCompanyId = (int) (DB::table('company_industry_settings')->where('profile_key', 'packaged_water')->value('company_id')
                ?? (Schema::hasColumn('companies', 'industry') ? DB::table('companies')->where('industry', 'packaged_water')->value('id') : null)
                ?? ($activeId ?: 1));
            $request->headers->set('X-Company-ID', (string) $pwCompanyId);
            $request->attributes->set('erp.company_id', $pwCompanyId);
        }
    }

    private function applyBulkWaterRequestContext(Request $request): void
    {
        $activeId = $this->resolveActiveCompanyId($request);
        if ($activeId) {
            $activeComp = \App\Models\Company::find($activeId);
            if ($this->resolveCompanyVertical($activeId, $activeComp) === 'bulk_water') {
                $request->headers->set('X-Company-ID', (string) $activeId);
                $request->attributes->set('erp.company_id', $activeId);
                return;
            }
        }
        $user = Auth::user();
        if ($user && \App\Support\StaffIdentityResolver::isSuperAdmin($user)) {
            $bwCompanyId = (int) (DB::table('company_industry_settings')->where('profile_key', 'bulk_water')->value('company_id')
                ?? (Schema::hasColumn('companies', 'industry') ? DB::table('companies')->where('industry', 'bulk_water')->value('id') : null)
                ?? ($activeId ?: 1));
            $request->headers->set('X-Company-ID', (string) $bwCompanyId);
            $request->attributes->set('erp.company_id', $bwCompanyId);
        }
    }

    public function storeCanOrder(Request $request)
    {
        $this->applyPackagedWaterRequestContext($request);
        $request->merge(['order_source' => Auth::user() && \App\Support\StaffIdentityResolver::isSuperAdmin(Auth::user()) ? 'web_admin' : 'web_driver']);
        $res = app(\App\Http\Controllers\Api\V1\WaterLogisticsApiController::class)->storeCanOrder($request);
        $payload = $res->getData(true);

        if ($res->getStatusCode() >= 400 || empty($payload['success'])) {
            return redirect()->back()->with('not_permitted', $payload['message'] ?? 'Unable to create can order.');
        }

        $orderNo = $payload['data']['sales_order_no'] ?? $payload['data']['order_no'] ?? '';
        return redirect()->back()->with('message', "Can Sales Order {$orderNo} created & owner notified.");
    }

    public function adjustCanOrder(Request $request, int $id)
    {
        $this->applyPackagedWaterRequestContext($request);
        $res = app(\App\Http\Controllers\Api\V1\WaterLogisticsApiController::class)->updateCanOrder($request, $id);
        $payload = $res->getData(true);

        if ($res->getStatusCode() >= 400 || empty($payload['success'])) {
            return redirect()->back()->with('not_permitted', $payload['message'] ?? 'Unable to adjust can order.');
        }

        return redirect()->back()->with('message', $payload['message'] ?? 'Can Sales Order customized.');
    }

    public function storeTankerOrder(Request $request)
    {
        $this->applyBulkWaterRequestContext($request);
        $res = app(\App\Http\Controllers\Api\V1\WaterLogisticsApiController::class)->storeTankerOrder($request);
        $payload = $res->getData(true);

        if ($res->getStatusCode() >= 400 || empty($payload['success'])) {
            return redirect()->back()->with('not_permitted', $payload['message'] ?? 'Unable to create tanker order.');
        }

        $orderNo = $payload['data']['sales_order_no'] ?? $payload['data']['trip_number'] ?? '';
        return redirect()->back()->with('message', "Bulk Tanker Sales Order {$orderNo} created & owner notified.");
    }

    public function adjustTankerOrder(Request $request, int $id)
    {
        $this->applyBulkWaterRequestContext($request);
        $res = app(\App\Http\Controllers\Api\V1\WaterLogisticsApiController::class)->updateTankerOrder($request, $id);
        $payload = $res->getData(true);

        if ($res->getStatusCode() >= 400 || empty($payload['success'])) {
            return redirect()->back()->with('not_permitted', $payload['message'] ?? 'Unable to adjust tanker order.');
        }

        return redirect()->back()->with('message', $payload['message'] ?? 'Tanker Sales Order customized.');
    }

    public function schedules(Request $request)
    {
        $user = Auth::user();
        $reqVertical = strtolower(trim((string) $request->query('vertical', '')));
        if ($user && \App\Support\StaffIdentityResolver::isSuperAdmin($user)) {
            if ($reqVertical === 'tanker') {
                $this->applyBulkWaterRequestContext($request);
                $request->merge(['vertical_type' => 'tanker']);
            } elseif ($reqVertical === 'can') {
                $this->applyPackagedWaterRequestContext($request);
                $request->merge(['vertical_type' => 'can']);
            } else {
                $ctxCompanyId = $this->resolveActiveCompanyId($request);
                $ctxCompany = $ctxCompanyId ? \App\Models\Company::find($ctxCompanyId) : null;
                $industry = $this->resolveCompanyVertical($ctxCompanyId, $ctxCompany) ?? 'packaged_water';
                if ($industry === 'bulk_water') {
                    $this->applyBulkWaterRequestContext($request);
                    $request->merge(['vertical_type' => 'tanker']);
                } else {
                    $this->applyPackagedWaterRequestContext($request);
                    $request->merge(['vertical_type' => 'can']);
                }
            }
        } elseif ($reqVertical !== '') {
            $request->merge(['vertical_type' => $reqVertical]);
        }

        $res = app(\App\Http\Controllers\Api\V1\WaterLogisticsApiController::class)->schedulesIndex($request);
        if ($res->getStatusCode() >= 400) {
            abort(403, $res->getData(true)['message'] ?? 'Forbidden');
        }
        $data = $res->getData(true)['data'] ?? [];
        return view('backend.water_logistics.schedules', [
            'verticalType' => $data['vertical_type'] ?? 'can',
            'companyId' => $data['company_id'] ?? null,
            'schedules' => $data['schedules'] ?? [],
            'customers' => $data['customers'] ?? [],
            'routes' => $data['routes'] ?? [],
            'tankers' => $data['tankers'] ?? [],
            'isSuperAdmin' => $user && \App\Support\StaffIdentityResolver::isSuperAdmin($user),
        ]);
    }

    public function storeSchedule(Request $request)
    {
        $vt = strtolower(trim((string) ($request->input('vertical_type') ?? 'can')));
        if ($vt === 'tanker') {
            $this->applyBulkWaterRequestContext($request);
        } else {
            $this->applyPackagedWaterRequestContext($request);
        }
        $res = app(\App\Http\Controllers\Api\V1\WaterLogisticsApiController::class)->storeSchedule($request);
        $payload = $res->getData(true);
        if ($res->getStatusCode() >= 400 || empty($payload['success'])) {
            return redirect()->back()->with('not_permitted', $payload['message'] ?? 'Unable to save schedule.');
        }
        return redirect()->back()->with('message', $payload['message'] ?? 'Recurring delivery schedule created.');
    }

    public function toggleSchedule(Request $request, int $id)
    {
        $vt = strtolower(trim((string) ($request->input('vertical_type') ?? '')));
        if ($vt === 'tanker') {
            $this->applyBulkWaterRequestContext($request);
        } elseif ($vt === 'can') {
            $this->applyPackagedWaterRequestContext($request);
        }
        $res = app(\App\Http\Controllers\Api\V1\WaterLogisticsApiController::class)->toggleSchedule($request, $id);
        $payload = $res->getData(true);
        return redirect()->back()->with('message', $payload['message'] ?? 'Schedule updated.');
    }

    public function skipSchedule(Request $request, int $id)
    {
        $vt = strtolower(trim((string) ($request->input('vertical_type') ?? '')));
        if ($vt === 'tanker') {
            $this->applyBulkWaterRequestContext($request);
        } elseif ($vt === 'can') {
            $this->applyPackagedWaterRequestContext($request);
        }
        $res = app(\App\Http\Controllers\Api\V1\WaterLogisticsApiController::class)->skipSchedule($request, $id);
        $payload = $res->getData(true);
        return redirect()->back()->with('message', $payload['message'] ?? 'Next occurrence skipped.');
    }

    public function generateScheduleNow(Request $request, int $id)
    {
        $vt = strtolower(trim((string) ($request->input('vertical_type') ?? '')));
        if ($vt === 'tanker') {
            $this->applyBulkWaterRequestContext($request);
        } elseif ($vt === 'can') {
            $this->applyPackagedWaterRequestContext($request);
        }
        $res = app(\App\Http\Controllers\Api\V1\WaterLogisticsApiController::class)->generateScheduleNow($request, $id);
        $payload = $res->getData(true);
        return redirect()->back()->with('message', $payload['message'] ?? 'Scheduled Sales Order generated.');
    }

    public function generateDueSchedules(Request $request)
    {
        $vt = strtolower(trim((string) ($request->input('vertical_type') ?? '')));
        if ($vt === 'tanker') {
            $this->applyBulkWaterRequestContext($request);
        } elseif ($vt === 'can') {
            $this->applyPackagedWaterRequestContext($request);
        }
        $res = app(\App\Http\Controllers\Api\V1\WaterLogisticsApiController::class)->generateDueSchedules($request);
        $payload = $res->getData(true);
        return redirect()->back()->with('message', $payload['message'] ?? 'Due schedules processed.');
    }

    public function startCanOrder(Request $request, int $id)
    {
        $this->applyPackagedWaterRequestContext($request);
        $res = app(\App\Http\Controllers\Api\V1\WaterLogisticsApiController::class)->startCanOrder($request, $id);
        $payload = $res->getData(true);

        return redirect()->back()->with('message', $payload['message'] ?? 'Order status updated to In Transit.');
    }

    public function closeCanOrder(Request $request, int $id)
    {
        $this->applyPackagedWaterRequestContext($request);
        $res = app(\App\Http\Controllers\Api\V1\WaterLogisticsApiController::class)->closeCanOrder($request, $id);
        $payload = $res->getData(true);

        return redirect()->back()->with('message', $payload['message'] ?? 'Order closed & delivered.');
    }

    public function creditAgingBoard(?Request $request = null)
    {
        $request = $request ?? request();
        $companyId = $this->resolveActiveCompanyId($request);
        // Corporate B2B Invoicing & Credit Aging Board (0-30, 31-60, 60+ days)
        $customers = Customer::where('is_active', true)
            ->when($companyId, fn ($q) => $q->where('company_id', $companyId))
            ->get();
        $agingData = [];

        $hasSalesReversed = Schema::hasColumn('sales', 'reversed_at');
        $hasDelSaleId = Schema::hasColumn('water_can_deliveries', 'sale_id');
        $hasTripSaleId = Schema::hasColumn('water_tanker_trips', 'sale_id');
        $hasTripPaid = Schema::hasColumn('water_tanker_trips', 'paid_amount');

        foreach ($customers as $c) {
            $saleDue = (float) DB::table('sales')
                ->where('customer_id', $c->id)
                ->when($companyId, fn ($q) => $q->where('company_id', $companyId))
                ->whereNull('deleted_at')
                ->when($hasSalesReversed, fn ($q) => $q->whereNull('reversed_at'))
                ->selectRaw('COALESCE(SUM(GREATEST(grand_total - COALESCE(paid_amount, 0), 0)), 0) as due')
                ->value('due');

            $unsyncedCanDue = 0.0;
            if (Schema::hasTable('water_can_deliveries')) {
                $unsyncedCanDue = (float) DB::table('water_can_deliveries')
                    ->where('customer_id', $c->id)
                    ->when($companyId && Schema::hasColumn('water_can_deliveries', 'company_id'), fn ($q) => $q->where('company_id', $companyId))
                    ->when($hasDelSaleId, fn ($q) => $q->whereNull('sale_id'))
                    ->selectRaw('COALESCE(SUM(GREATEST(total_amount - COALESCE(paid_amount, 0), 0)), 0) as due')
                    ->value('due');
            }

            $unsyncedTripDue = 0.0;
            if (Schema::hasTable('water_tanker_trips')) {
                $tripExpr = $hasTripPaid
                    ? 'COALESCE(SUM(GREATEST(trip_rate - COALESCE(paid_amount, 0), 0)), 0) as due'
                    : 'COALESCE(SUM(trip_rate), 0) as due';
                $unsyncedTripDue = (float) DB::table('water_tanker_trips')
                    ->where('customer_id', $c->id)
                    ->when($companyId && Schema::hasColumn('water_tanker_trips', 'company_id'), fn ($q) => $q->where('company_id', $companyId))
                    ->when($hasTripSaleId, fn ($q) => $q->whereNull('sale_id'))
                    ->selectRaw($tripExpr)
                    ->value('due');
            }

            $totalDue = round((float) ($c->opening_balance ?? 0) + $saleDue + $unsyncedCanDue + $unsyncedTripDue, 2);
            if ($totalDue > 0.009) {
                $oldestUnpaidDate = DB::table('sales')
                    ->where('customer_id', $c->id)
                    ->when($companyId, fn ($q) => $q->where('company_id', $companyId))
                    ->whereNull('deleted_at')
                    ->when($hasSalesReversed, fn ($q) => $q->whereNull('reversed_at'))
                    ->whereColumn('paid_amount', '<', 'grand_total')
                    ->min('created_at');
                $days = $oldestUnpaidDate
                    ? max(1, (int) \Carbon\Carbon::parse($oldestUnpaidDate)->diffInDays(now()))
                    : max(1, (int) ($c->updated_at ? \Carbon\Carbon::parse($c->updated_at)->diffInDays(now()) : 1));
                $bucket = $days <= 30 ? '0-30' : ($days <= 60 ? '31-60' : '60+');
                $agingData[] = [
                    'customer' => $c,
                    'total_due' => $totalDue,
                    'days_outstanding' => $days,
                    'bucket' => $bucket
                ];
            }
        }

        return view('backend.water_logistics.credit_aging', compact('agingData'));
    }

    public function creditAging()
    {
        return $this->creditAgingBoard();
    }

    public function storeTripSheet(Request $request)
    {
        if ($request->filled('trip_id')) {
            return $this->processTankerOrder($request, (int) $request->input('trip_id'));
        }

        $requestedStatus = strtolower(trim((string) ($request->input('status') ?? '')));
        if (in_array($requestedStatus, ['pending', 'assigned', 'dispatched'], true)) {
            $this->applyBulkWaterRequestContext($request);
            $res = app(\App\Http\Controllers\Api\V1\WaterLogisticsApiController::class)->storeTankerOrder($request);
            $payload = $res->getData(true);
            if ($res->getStatusCode() >= 400 || empty($payload['success'])) {
                return redirect()->back()->with('not_permitted', $payload['message'] ?? 'Unable to dispatch tanker order.');
            }
            $tripNumber = $payload['data']['trip_number'] ?? '';
            $salesOrderNo = $payload['data']['sales_order_no'] ?? '';
            return redirect()->back()->with('message', "Tanker Sales Order {$tripNumber}" . ($salesOrderNo ? " ({$salesOrderNo})" : '') . " dispatched to driver portal queue.");
        }

        return $this->storeTankerTrip($request);
    }

    public function processTankerOrder(Request $request, int $id)
    {
        $trip = WaterTankerTrip::findOrFail($id);

        $targetStatus = strtolower(trim((string) ($request->input('status') ?? 'completed')));
        $allowedStatuses = ['dispatched', 'assigned', 'in_transit', 'at_site', 'decanting', 'completed', 'delivered'];
        if (!in_array($targetStatus, $allowedStatuses, true)) {
            $targetStatus = 'completed';
        }

        $tanker = WaterTanker::find($trip->tanker_id);
        $startKm = (int) ($request->input('start_km') ?? ($trip->start_km ?: ($tanker?->current_odometer_km ?? 0)));
        $endKm = (int) ($request->input('end_km') ?? $trip->end_km ?? 0);
        $totalKm = $endKm >= $startKm && $endKm > 0 ? ($endKm - $startKm) : (int) ($trip->total_km ?? 0);

        $motorMinutes = (int) ($request->input('motor_pumping_minutes') ?? $trip->motor_pumping_minutes ?? 0);
        if ($motorMinutes === 0 && $request->filled('motor_started_at') && $request->filled('motor_stopped_at')) {
            try {
                $mStart = \Carbon\Carbon::parse($request->input('motor_started_at'));
                $mStop = \Carbon\Carbon::parse($request->input('motor_stopped_at'));
                if ($mStop->lessThan($mStart)) {
                    $mStop->addDay();
                }
                $motorMinutes = max(0, (int) ceil($mStart->diffInSeconds($mStop) / 60));
            } catch (\Throwable $e) {
            }
        }
        $motorCharge = $request->filled('motor_pumping_charge')
            ? (float) $request->input('motor_pumping_charge')
            : ($motorMinutes > 0 ? round(150.0 + (max(0, $motorMinutes - 15) * 5.0), 2) : (float) ($trip->motor_pumping_charge ?? 0));

        $waitingMinutes = (int) ($request->input('waiting_minutes') ?? $trip->waiting_minutes ?? 0);
        $waitingCharge = $request->filled('waiting_charge')
            ? (float) $request->input('waiting_charge')
            : ($waitingMinutes > 0 ? round($waitingMinutes * 2.50, 2) : (float) ($trip->waiting_charge ?? 0));

        $tripRate = (float) ($request->input('trip_rate') ?? $trip->trip_rate ?? 0);
        $diesel = (float) ($request->input('diesel_expense') ?? $trip->diesel_expense ?? 0);
        $toll = (float) ($request->input('toll_expense') ?? $trip->toll_expense ?? 0);
        $batta = (float) ($request->input('driver_batta') ?? $trip->driver_batta ?? 0);

        $existingNotes = [];
        if (!empty($trip->notes) && is_string($trip->notes) && str_starts_with(trim($trip->notes), '{')) {
            $existingNotes = json_decode($trip->notes, true) ?: [];
        }
        $mergedNotes = array_merge($existingNotes, array_filter([
            'trip_started_at' => $request->input('trip_started_at'),
            'site_arrived_at' => $request->input('site_arrived_at'),
            'site_departed_at' => $request->input('site_departed_at'),
            'motor_started_at' => $request->input('motor_started_at'),
            'motor_stopped_at' => $request->input('motor_stopped_at'),
            'travel_duration_minutes' => $request->input('travel_duration_minutes'),
            'site_dwell_minutes' => $request->input('site_dwell_minutes'),
            'gps_tracked_km' => $request->input('gps_tracked_km'),
            'processed_by' => Auth::id(),
            'processed_at' => now()->toIso8601String(),
        ], static fn ($v) => $v !== null && $v !== ''));

        $wasAlreadyCompleted = in_array(strtolower((string) $trip->status), ['completed', 'delivered'], true);
        $isCompleting = in_array($targetStatus, ['completed', 'delivered'], true);

        DB::transaction(function () use (
            $trip, $tanker, $request, $targetStatus, $startKm, $endKm, $totalKm,
            $motorMinutes, $motorCharge, $waitingMinutes, $waitingCharge,
            $tripRate, $diesel, $toll, $batta, $mergedNotes, $wasAlreadyCompleted, $isCompleting
        ) {
            DB::table('water_tanker_trips')->where('id', $trip->id)->update([
                'water_quantity_kl' => $request->filled('water_quantity_kl') ? (float) $request->input('water_quantity_kl') : $trip->water_quantity_kl,
                'destination_site' => $request->filled('destination_site') ? $request->input('destination_site') : $trip->destination_site,
                'start_km' => $startKm,
                'end_km' => $endKm,
                'total_km' => $totalKm,
                'trip_rate' => $tripRate,
                'diesel_expense' => $diesel,
                'toll_expense' => $toll,
                'driver_batta' => $batta,
                'motor_pumping_minutes' => $motorMinutes,
                'motor_pumping_charge' => $motorCharge,
                'waiting_minutes' => $waitingMinutes,
                'waiting_charge' => $waitingCharge,
                'site_receiver_name' => $request->filled('site_receiver_name') ? $request->input('site_receiver_name') : $trip->site_receiver_name,
                'status' => $targetStatus,
                'notes' => json_encode($mergedNotes),
                'updated_at' => now(),
            ]);

            if ($tanker && $endKm > (int) $tanker->current_odometer_km) {
                DB::table('water_tankers')->where('id', $tanker->id)->update([
                    'current_odometer_km' => $endKm,
                    'updated_at' => now(),
                ]);
            }

            if ($isCompleting && !$wasAlreadyCompleted && $tripRate > 0) {
                try {
                    $items = [
                        ['account_code' => '1030', 'debit' => $tripRate, 'credit' => 0, 'memo' => 'Bulk Tanker Trip Bill'],
                        ['account_code' => '4020', 'debit' => 0, 'credit' => $tripRate, 'memo' => 'Water Tanker Freight & Supply Revenue'],
                    ];
                    if (($diesel + $toll + $batta) > 0) {
                        $exp = $diesel + $toll + $batta;
                        $items[] = ['account_code' => '5030', 'debit' => $exp, 'credit' => 0, 'memo' => 'Tanker Fleet Trip Fuel & Batta'];
                        $items[] = ['account_code' => '1010', 'debit' => 0, 'credit' => $exp, 'memo' => 'Cash / Fleet Expense Paid'];
                    }

                    $this->accountingService->postJournalEntry([
                        'entry_date' => $trip->trip_date ?: now()->toDateString(),
                        'reference_type' => 'WaterTankerTrip',
                        'reference_id' => $trip->trip_number,
                        'narration' => "Bulk Water Tanker Trip [{$trip->trip_number}] Completed",
                        'items' => $items,
                    ]);
                } catch (\Throwable $e) {
                }
            }
        });

        if ($isCompleting && $tripRate > 0 && $trip->customer_id) {
            try {
                $notifyCompanyId = (int) ($trip->company_id
                    ?? request()->attributes->get(\App\Services\Platform\CompanyContext::class)?->companyId
                    ?? session('company_id')
                    ?? DB::table('company_industry_settings')->where('profile_key', 'bulk_water')->value('company_id')
                    ?? DB::table('companies')->where('industry', 'bulk_water')->value('id')
                    ?? 1);
                $freshTrip = DB::table('water_tanker_trips')->where('id', $trip->id)->first();
                if ($freshTrip) {
                    $kl = max(1.0, (float) ($freshTrip->water_quantity_kl ?? 10.0));
                    $erpSync = app(\App\Services\ERP\VerticalSaleSyncService::class);
                    $salesOrderId = !empty($freshTrip->sales_order_id) ? (int) $freshTrip->sales_order_id : null;
                    if (!$salesOrderId) {
                        $salesOrderId = $erpSync->syncSalesOrder([
                            'company_id' => $notifyCompanyId,
                            'customer_id' => (int) $freshTrip->customer_id,
                            'user_id' => (int) ($freshTrip->created_by ?? auth()->id() ?? 1),
                            'business_date' => (string) ($freshTrip->trip_date ?? now()->toDateString()),
                            'promised_date' => (string) ($freshTrip->trip_date ?? now()->toDateString()),
                            'note' => 'Bulk Tanker Order ' . $freshTrip->trip_number,
                            'source_type' => 'water_tanker',
                            'source_ref' => (string) $freshTrip->trip_number,
                            'order_origin' => $freshTrip->order_origin ?? 'on_day',
                            'schedule_id' => $freshTrip->schedule_id ?? null,
                            'schedule_label' => $freshTrip->schedule_label ?? 'Created Today (On-Day)',
                            'product_code' => 'BW-10KL',
                            'product_name' => 'Bulk RO/Industrial Tanker Water (' . $kl . ' KL)',
                            'qty' => $kl,
                            'unit_rate' => round($tripRate / $kl, 4),
                        ]);
                        if ($salesOrderId > 0) {
                            DB::table('water_tanker_trips')->where('id', $trip->id)->update(['sales_order_id' => $salesOrderId]);
                        }
                    }

                    $saleId = $erpSync->syncCompletedSale([
                        'existing_sale_id' => $freshTrip->sale_id ?? null,
                        'sales_order_id' => $salesOrderId,
                        'company_id' => $notifyCompanyId,
                        'customer_id' => (int) $freshTrip->customer_id,
                        'user_id' => (int) ($freshTrip->created_by ?? auth()->id() ?? 1),
                        'reference_no' => (string) ($freshTrip->trip_number ?: ('TRP-' . $freshTrip->id)),
                        'sale_date' => (string) ($freshTrip->trip_date ?? now()->toDateString()),
                        'discount' => (float) ($freshTrip->discount_amount ?? 0),
                        'paid_amount' => 0.0,
                        'payment_mode' => 'Credit',
                        'sale_type' => 'water_tanker',
                        'credit_days' => 15,
                        'sale_note' => 'Bulk Tanker Supply (' . $freshTrip->trip_number . ') - ' . ($freshTrip->destination_site ?? ''),
                        'items' => [[
                            'product_code' => 'BW-10KL',
                            'name' => 'Bulk RO/Industrial Tanker Water (' . $kl . ' KL)',
                            'qty' => $kl,
                            'unit_price' => round(($tripRate + (float) ($freshTrip->discount_amount ?? 0)) / $kl, 4),
                            'discount' => (float) ($freshTrip->discount_amount ?? 0),
                            'hsn_sac' => '22019090',
                        ]],
                    ]);
                    if ($saleId > 0 && \Illuminate\Support\Facades\Schema::hasColumn('water_tanker_trips', 'sale_id')) {
                        DB::table('water_tanker_trips')->where('id', $trip->id)->update(['sale_id' => $saleId]);
                    }
                }
            } catch (\Throwable $e) {
            }
        }

        return redirect()->back()->with('message', "Tanker Order {$trip->trip_number} updated to status [" . strtoupper($targetStatus) . '].');
    }

    /**
     * Attach ERP Sales / Paid / Due / Overdue summary onto customer models/records for web map pins.
     */
    private function enrichCustomersWithFinancials($customers)
    {
        $ids = collect($customers)->pluck('id')->filter()->values()->all();
        if (empty($ids)) {
            return $customers;
        }
        $rows = DB::table('sales')
            ->whereIn('customer_id', $ids)
            ->whereNull('deleted_at')
            ->where(fn ($q) => $q->whereNull('sale_status')->orWhere('sale_status', 1))
            ->selectRaw('customer_id, COALESCE(SUM(grand_total), 0) as total_sales, COALESCE(SUM(paid_amount), 0) as total_paid')
            ->groupBy('customer_id')
            ->get()
            ->keyBy('customer_id');

        foreach ($customers as $c) {
            $r = $rows->get($c->id);
            $sales = round((float) ($r->total_sales ?? 0), 2);
            $paid = round((float) ($r->total_paid ?? 0), 2);
            $due = round(max(0.0, $sales - $paid), 2);
            $c->total_sales = $sales;
            $c->total_paid = $paid;
            $c->due_amount = $due;
            $c->payment_status = $due > 0.01 ? 'due' : 'paid';
        }
        return $customers;
    }

    public function fleetTracking()
    {
        $companyContext = request()->attributes->get(\App\Services\Platform\CompanyContext::class);
        $company = $companyContext?->company ?? \App\Models\Company::find(session('company_id'));
        $industry = request('vertical') ?? $company?->industry;

        if (!in_array($industry, ['bulk_water', 'packaged_water'])) {
            $industry = ($company && ($company->code === 'TMWS' || str_contains(strtolower($company->trade_name ?? ''), 'tanker') || str_contains(strtolower($company->trade_name ?? ''), 'murugan')))
                ? 'bulk_water'
                : 'packaged_water';
        }

        if ($industry === 'packaged_water') {
            // Strict DK Waters isolation: Packaged drinking water delivery only
            $tankers = collect([]);
            $canRoutes = WaterCanRoute::where('is_active', true)->get();
            $recentTrips = collect([]);
            $customers = Customer::where('is_active', true)
                ->where('company_id', $company?->id ?? 3)
                ->whereNotNull('latitude')
                ->select('id', 'name', 'company_name', 'phone_number', 'address', 'city', 'latitude', 'longitude', 'geofence_radius')
                ->get();
            if ($customers->isEmpty()) {
                $customers = Customer::where('is_active', true)
                    ->whereNotNull('latitude')
                    ->select('id', 'name', 'company_name', 'phone_number', 'address', 'city', 'latitude', 'longitude', 'geofence_radius')
                    ->get();
            }
        } else {
            // Strict TMWS isolation: Bulk commercial water tankers only
            $tankers = WaterTanker::where('is_active', true)->get();
            $canRoutes = collect([]);
            $recentTrips = WaterTankerTrip::with(['tanker', 'customer'])->latest()->take(10)->get();
            $customers = Customer::where('is_active', true)
                ->where('company_id', $company?->id ?? 2)
                ->whereNotNull('latitude')
                ->select('id', 'name', 'company_name', 'phone_number', 'address', 'city', 'latitude', 'longitude', 'geofence_radius')
                ->get();
            if ($customers->isEmpty()) {
                $customers = Customer::where('is_active', true)
                    ->whereNotNull('latitude')
                    ->select('id', 'name', 'company_name', 'phone_number', 'address', 'city', 'latitude', 'longitude', 'geofence_radius')
                    ->get();
            }
        }

        $customers = $this->enrichCustomersWithFinancials($customers);
        $totalVehicles = $tankers->count() + $canRoutes->count();
        $movingVehicles = $tankers->where('current_speed', '>', 0)->count() + $canRoutes->where('current_speed', '>', 0)->count();
        $geofencedSites = $customers->count();

        return view('backend.water_logistics.fleet_tracking', compact(
            'tankers', 'canRoutes', 'customers', 'recentTrips',
            'totalVehicles', 'movingVehicles', 'geofencedSites', 'industry'
        ));
    }

    public function fleetTelematicsLive()
    {
        $companyContext = request()->attributes->get(\App\Services\Platform\CompanyContext::class);
        $company = $companyContext?->company ?? \App\Models\Company::find(session('company_id'));
        $industry = request('vertical') ?? $company?->industry;

        if (!in_array($industry, ['bulk_water', 'packaged_water'])) {
            $industry = ($company && ($company->code === 'TMWS' || str_contains(strtolower($company->trade_name ?? ''), 'tanker') || str_contains(strtolower($company->trade_name ?? ''), 'murugan')))
                ? 'bulk_water'
                : 'packaged_water';
        }

        if ($industry === 'packaged_water') {
            $tankers = collect([]);
            $canRoutes = WaterCanRoute::where('is_active', true)->get();
            $customers = Customer::where('is_active', true)->where('company_id', $company?->id ?? 3)->whereNotNull('latitude')->get();
            if ($customers->isEmpty()) {
                $customers = Customer::where('is_active', true)->whereNotNull('latitude')->get();
            }
        } else {
            $tankers = WaterTanker::where('is_active', true)->get();
            $canRoutes = collect([]);
            $customers = Customer::where('is_active', true)->where('company_id', $company?->id ?? 2)->whereNotNull('latitude')->get();
            if ($customers->isEmpty()) {
                $customers = Customer::where('is_active', true)->whereNotNull('latitude')->get();
            }
        }

        $customers = $this->enrichCustomersWithFinancials($customers);

        return response()->json([
            'success' => true,
            'industry' => $industry,
            'tankers' => $tankers,
            'can_routes' => $canRoutes,
            'customers' => $customers,
            'server_time' => now()->toIso8601String()
        ]);
    }

    public function fleetTelematicsPing(Request $request)
    {
        $request->validate([
            'vehicle_type' => 'required|in:tanker,route',
            'vehicle_id' => 'required',
            'latitude' => 'required|numeric',
            'longitude' => 'required|numeric',
            'speed' => 'nullable|numeric',
            'odometer' => 'nullable|numeric',
        ]);

        $lat = (float)$request->latitude;
        $lng = (float)$request->longitude;
        $speed = (float)($request->speed ?? 0);

        if ($request->vehicle_type === 'tanker') {
            $vehicle = WaterTanker::find($request->vehicle_id);
            if ($vehicle) {
                $vehicle->update([
                    'latitude' => $lat,
                    'longitude' => $lng,
                    'current_speed' => $speed,
                    'current_odometer_km' => $request->odometer ?: $vehicle->current_odometer_km,
                    'last_ping_at' => now(),
                ]);
            }
        } else {
            $vehicle = WaterCanRoute::find($request->vehicle_id);
            if ($vehicle) {
                $vehicle->update([
                    'latitude' => $lat,
                    'longitude' => $lng,
                    'current_speed' => $speed,
                    'last_ping_at' => now(),
                ]);
            }
        }

        $companyId = $this->resolveActiveCompanyId($request) ?? 1;
        $track = app(VehicleTrackAuditService::class)->recordPoint(
            $request->all(),
            Auth::user(),
            $companyId,
            'web_ping'
        );

        // Check if inside any customer geofence (Haversine formula in meters)
        $insideCustomer = null;
        if ($track->customer_id !== null) {
            $insideCustomer = [
                'id' => $track->customer_id,
                'name' => $track->customer_name,
            ];
        } else {
            $customers = Customer::where('is_active', true)->whereNotNull('latitude')->get();
            foreach ($customers as $c) {
                $dist = $this->calculateDistanceMeters($lat, $lng, (float) $c->latitude, (float) $c->longitude);
                $radius = (int) ($c->geofence_radius ?: 150);
                if ($dist <= $radius) {
                    $insideCustomer = [
                        'id' => $c->id,
                        'name' => $c->name,
                        'distance_meters' => round($dist, 1),
                        'radius_meters' => $radius,
                    ];
                    break;
                }
            }
        }

        return response()->json([
            'success' => true,
            'track_id' => $track->id,
            'inside_geofence' => (bool) $insideCustomer,
            'customer' => $insideCustomer,
            'timestamp' => $track->recorded_at?->toIso8601String() ?? now()->toIso8601String(),
        ]);
    }

    public function fleetTrackHistory(Request $request)
    {
        $companyId = $this->resolveActiveCompanyId($request) ?? 0;
        $service = app(VehicleTrackAuditService::class);

        if (! $request->filled('vehicle_id')) {
            return response()->json([
                'success' => true,
                'data' => $service->getFleetAuditSummary(
                    $companyId,
                    $request->query('date'),
                    $request->query('vertical')
                ),
            ]);
        }

        $validated = $request->validate([
            'vehicle_type' => 'required|in:tanker,route',
            'vehicle_id' => 'required|integer|min:1',
            'date' => 'nullable|date',
            'from' => 'nullable|date',
            'to' => 'nullable|date',
            'trip_id' => 'nullable|integer',
        ]);

        return response()->json([
            'success' => true,
            'data' => $service->getVehicleAuditTrack(
                $companyId,
                $validated['vehicle_type'],
                (int) $validated['vehicle_id'],
                $validated['date'] ?? null,
                $validated['from'] ?? null,
                $validated['to'] ?? null,
                isset($validated['trip_id']) ? (int) $validated['trip_id'] : null
            ),
        ]);
    }

    public function fleetTrackExportCsv(Request $request)
    {
        $validated = $request->validate([
            'vehicle_type' => 'required|in:tanker,route',
            'vehicle_id' => 'required|integer|min:1',
            'date' => 'nullable|date',
        ]);

        $companyId = $this->resolveActiveCompanyId($request) ?? 0;
        $audit = app(VehicleTrackAuditService::class)->getVehicleAuditTrack(
            $companyId,
            $validated['vehicle_type'],
            (int) $validated['vehicle_id'],
            $validated['date'] ?? null
        );

        $dateStr = $audit['date'];
        $filename = "vehicle_route_audit_{$validated['vehicle_type']}_{$validated['vehicle_id']}_{$dateStr}.csv";
        $vehicleLabel = $audit['vehicle']['route_name']
            ? ($audit['vehicle']['route_name'] . ' (' . $audit['vehicle']['vehicle_number'] . ')')
            : ($audit['vehicle']['vehicle_number'] ?? ('Vehicle #' . $validated['vehicle_id']));

        return response()->streamDownload(function () use ($audit, $validated, $vehicleLabel) {
            $out = fopen('php://output', 'w');
            fputcsv($out, [
                'Recorded At',
                'Vehicle Type',
                'Vehicle / Route',
                'Driver',
                'Latitude',
                'Longitude',
                'Speed (km/h)',
                'Segment Distance (m)',
                'Movement State',
                'Customer Site',
                'GPS Enabled',
                'Background GPS',
                'Mock GPS',
                'Source',
            ]);

            foreach ($audit['points'] as $pt) {
                fputcsv($out, [
                    $pt['recorded_at'] ?? '',
                    $validated['vehicle_type'],
                    $vehicleLabel,
                    $pt['driver_name'] ?? '',
                    $pt['latitude'] ?? '',
                    $pt['longitude'] ?? '',
                    $pt['speed_kmh'] ?? 0,
                    $pt['distance_from_prev_meters'] ?? 0,
                    $pt['movement_state'] ?? '',
                    $pt['customer_name'] ?? '',
                    ! empty($pt['gps_enabled']) ? 'YES' : 'NO',
                    ! empty($pt['background_gps_enabled']) ? 'YES' : 'NO',
                    ! empty($pt['is_mocked']) ? 'YES' : 'NO',
                    $pt['source'] ?? 'mobile',
                ]);
            }
            fclose($out);
        }, $filename, [
            'Content-Type' => 'text/csv; charset=UTF-8',
        ]);
    }

    private function calculateDistanceMeters($lat1, $lon1, $lat2, $lon2)
    {
        $earthRadius = 6371000;
        $dLat = deg2rad($lat2 - $lat1);
        $dLon = deg2rad($lon2 - $lon1);
        $a = sin($dLat / 2) * sin($dLat / 2) +
             cos(deg2rad($lat1)) * cos(deg2rad($lat2)) *
             sin($dLon / 2) * sin($dLon / 2);
        $c = 2 * atan2(sqrt($a), sqrt(1 - $a));
        return $earthRadius * $c;
    }

    public function calculateTankerTrip(Request $request)
    {
        $companyContext = $request->attributes->get(\App\Services\Platform\CompanyContext::class);
        $companyId = $companyContext?->companyId ?? session('company_id');

        $tanker = WaterTanker::find($request->tanker_id);
        $capKl = $tanker ? (float)$tanker->capacity_kl : (float)($request->capacity_kl ?? 10);

        // Dynamically find matching bulk water product without hardcoded capacity arrays
        $product = null;
        if ($request->filled('product_id')) {
            $product = \App\Models\Product::find($request->product_id);
        }
        if (!$product && $companyId) {
            $product = \App\Models\Product::where('company_id', $companyId)
                ->where('is_active', true)
                ->where(function ($q) use ($capKl) {
                    $q->where('water_capacity_spec', 'LIKE', "%{$capKl}%")
                      ->orWhere('code', 'LIKE', "%{$capKl}%")
                      ->orWhere('name', 'LIKE', "%{$capKl}%");
                })
                ->first();

            if (!$product) {
                $product = \App\Models\Product::where('company_id', $companyId)
                    ->where('is_active', true)
                    ->where(function ($q) {
                        $q->where('is_water_logistics', true)
                          ->where('water_vertical_type', 'bulk_water')
                          ->orWhere('code', 'LIKE', 'BW-%');
                    })
                    ->first();
            }
        }

        $ratePerKl = (float)($product?->price ? ($product->price / max(1, (float)($product->water_capacity_spec ?: $capKl))) : 120.0);
        $defaultTripRate = $product?->price ?: round($capKl * $ratePerKl);
        $baseRate = (float)($request->base_rate ?: $defaultTripRate);
        $baseCode = $product?->code ?: ('BW-' . round($capKl) . 'KL');
        $baseName = $product?->name ?: ("Commercial Bulk Water Supply (" . $capKl . "KL Tanker Trip)");

        $baseInfo = [
            'code' => $baseCode,
            'name' => $baseName,
            'rate' => $baseRate,
            'product_id' => $product?->id,
        ];

        $startKm = (float)($request->start_km ?? ($tanker->current_odometer_km ?? 0));
        $endKm = (float)($request->end_km ?? 0);
        $totalKm = max(0, $endKm - $startKm);
        if ($request->filled('total_km') && $totalKm == 0) {
            $totalKm = (float)$request->total_km;
        }

        $baseKmLimit = (float)($request->base_km_limit ?: ($product?->base_km_limit ?: 10));
        $excessKm = max(0, $totalKm - $baseKmLimit);
        $excessRate = (float)($request->excess_km_rate ?: ($product?->excess_km_rate ?: 45));
        $excessCharge = $excessKm * $excessRate;

        $pumpMins = (int)($request->motor_pumping_minutes ?? 0);
        $pumpRate = (float)($request->pump_rate ?: 10);
        $pumpCharge = $pumpMins * $pumpRate;

        $waitMins = (int)($request->waiting_minutes ?? 0);
        $waitRate = (float)($request->waiting_rate ?: 15);
        $waitCharge = $waitMins * $waitRate;

        $discount = (float)($request->discount_amount ?? 0);

        $subtotal = $baseRate + $excessCharge + $pumpCharge + $waitCharge;
        $netTotal = max(0, $subtotal - $discount);

        return response()->json([
            'success' => true,
            'tanker' => $tanker,
            'capacity_kl' => $capKl,
            'base_product' => $baseInfo,
            'base_charge' => $baseRate,
            'start_km' => $startKm,
            'end_km' => $endKm,
            'total_km' => $totalKm,
            'base_km_limit' => $baseKmLimit,
            'excess_km' => $excessKm,
            'excess_rate' => $excessRate,
            'excess_charge' => $excessCharge,
            'motor_pumping_minutes' => $pumpMins,
            'pump_rate' => $pumpRate,
            'pumping_charge' => $pumpCharge,
            'waiting_minutes' => $waitMins,
            'wait_rate' => $waitRate,
            'waiting_charge' => $waitCharge,
            'discount' => $discount,
            'subtotal' => $subtotal,
            'net_total' => $netTotal,
            'lines' => array_values(array_filter([
                [
                    'code' => $baseInfo['code'],
                    'name' => $baseInfo['name'],
                    'qty' => 1,
                    'unit' => 'TRIP',
                    'rate' => $baseRate,
                    'amount' => $baseRate
                ],
                $excessKm > 0 ? [
                    'code' => 'SRV-KM',
                    'name' => 'Excess Distance Delivery Mileage (' . $excessKm . ' KM excess @ ₹' . $excessRate . '/KM)',
                    'qty' => $excessKm,
                    'unit' => 'KM',
                    'rate' => $excessRate,
                    'amount' => $excessCharge
                ] : null,
                $pumpMins > 0 ? [
                    'code' => 'SRV-PUMP',
                    'name' => 'Motor Pumping Operating Service (' . $pumpMins . ' mins @ ₹' . $pumpRate . '/min)',
                    'qty' => $pumpMins,
                    'unit' => 'MIN',
                    'rate' => $pumpRate,
                    'amount' => $pumpCharge
                ] : null,
                $waitMins > 0 ? [
                    'code' => 'SRV-WAIT',
                    'name' => 'On-Site Tanker Waiting Delay Charge (' . $waitMins . ' mins @ ₹' . $waitRate . '/min)',
                    'qty' => $waitMins,
                    'unit' => 'MIN',
                    'rate' => $waitRate,
                    'amount' => $waitCharge
                ] : null,
            ]))
        ]);
    }

    public function storeVehicle(Request $request)
    {
        return $this->persistVehicleFromWeb($request, null);
    }

    public function updateVehicle(Request $request, int $id)
    {
        return $this->persistVehicleFromWeb($request, $id);
    }

    private function persistVehicleFromWeb(Request $request, ?int $id)
    {
        $companyId = $this->resolveActiveCompanyId($request) ?? 1;
        $data = $request->all();

        if (empty($data['default_product_id']) && !empty($data['product_name'])) {
            $data['new_product'] = [
                'name' => trim((string) $data['product_name']),
                'price' => $data['full_load_rate'] ?? ($data['rate_per_kl'] ?? 0),
                'rate_per_kl' => $data['rate_per_kl'] ?? null,
                'full_load_price' => $data['full_load_rate'] ?? null,
            ];
        }

        try {
            $vehicle = app(FleetDispatchService::class)->upsertVehicle($data, $id, $companyId);
        } catch (ValidationException $e) {
            if ($request->expectsJson()) {
                return response()->json(['success' => false, 'message' => collect($e->errors())->flatten()->first(), 'errors' => $e->errors()], 422);
            }
            return redirect()->back()->withErrors($e->errors())->with('not_permitted', collect($e->errors())->flatten()->first());
        }

        if ($request->expectsJson()) {
            return response()->json(['success' => true, 'data' => $vehicle, 'message' => $id ? 'Vehicle updated successfully.' : 'Vehicle added successfully.'], $id ? 200 : 201);
        }

        $actionLabel = $id ? 'updated' : 'added';
        return redirect()->back()->with('message', "Vehicle {$vehicle->vehicle_number} {$actionLabel} and compartment/product configuration saved.");
    }

    public function destroyVehicle(Request $request, int $id)
    {
        $companyId = $this->resolveActiveCompanyId($request);
        $vehicle = WaterTanker::when($companyId, fn ($q) => $q->where(fn ($sub) => $sub->where('company_id', $companyId)->orWhereNull('company_id')))
            ->findOrFail($id);

        $hasTrips = WaterTankerTrip::where('tanker_id', $vehicle->id)->exists();
        if ($hasTrips) {
            $vehicle->update(['is_active' => false]);
        } else {
            $vehicle->delete();
        }

        if ($request->expectsJson()) {
            return response()->json(['success' => true, 'message' => "Vehicle {$vehicle->vehicle_number} removed."]);
        }

        return redirect()->back()->with('message', "Vehicle {$vehicle->vehicle_number} removed from active fleet.");
    }

    public function storeVehicleType(Request $request)
    {
        $companyId = $this->resolveActiveCompanyId($request) ?? 1;
        try {
            $res = app(FleetDispatchService::class)->addVehicleType($companyId, $request->all());
        } catch (ValidationException $e) {
            if ($request->expectsJson()) {
                return response()->json(['success' => false, 'message' => collect($e->errors())->flatten()->first(), 'errors' => $e->errors()], 422);
            }
            return redirect()->back()->withErrors($e->errors())->with('not_permitted', collect($e->errors())->flatten()->first());
        }

        if ($request->expectsJson()) {
            return response()->json(['success' => true, 'data' => $res, 'message' => 'Vehicle type added.'], 201);
        }

        return redirect()->back()->with('message', "Vehicle type '{$res['type']['label']}' added.");
    }

    public function destroyVehicleType(Request $request, string $code)
    {
        $companyId = $this->resolveActiveCompanyId($request) ?? 1;
        try {
            $res = app(FleetDispatchService::class)->deleteVehicleType($companyId, $code);
        } catch (ValidationException $e) {
            if ($request->expectsJson()) {
                return response()->json(['success' => false, 'message' => collect($e->errors())->flatten()->first(), 'errors' => $e->errors()], 422);
            }
            return redirect()->back()->withErrors($e->errors())->with('not_permitted', collect($e->errors())->flatten()->first());
        }

        if ($request->expectsJson()) {
            return response()->json(['success' => true, 'data' => $res, 'message' => 'Vehicle type deleted.']);
        }

        return redirect()->back()->with('message', "Vehicle type deleted.");
    }

    public function driverLedger(Request $request)
    {
        $apiController = app(\App\Http\Controllers\Api\V1\WaterLogisticsApiController::class);
        $payload = $apiController->driverLedger($request)->getData(true);
        $ledger = $payload['data'] ?? [];
        return view('backend.water_logistics.driver_ledger', compact('ledger'));
    }

    public function storePlantIntake(Request $request)
    {
        $apiController = app(\App\Http\Controllers\Api\V1\WaterLogisticsApiController::class);
        $response = $apiController->storePlantIntake($request);
        $payload = $response->getData(true);
        if ($request->expectsJson() || $request->ajax()) {
            return $response;
        }
        if ($response->getStatusCode() >= 400 || empty($payload['success'])) {
            return redirect()->back()->with('not_permitted', $payload['message'] ?? 'Failed to log plant intake.');
        }
        return redirect()->back()->with('message', $payload['message'] ?? 'Plant intake recorded.');
    }

    public function driverCashSurrender(Request $request)
    {
        $apiController = app(\App\Http\Controllers\Api\V1\WaterLogisticsApiController::class);
        $response = $apiController->driverCashSurrender($request);
        $payload = $response->getData(true);
        if ($request->expectsJson() || $request->ajax()) {
            return $response;
        }
        if ($response->getStatusCode() >= 400 || empty($payload['success'])) {
            return redirect()->back()->with('not_permitted', $payload['message'] ?? 'Cash surrender failed.');
        }
        return redirect()->back()->with('message', $payload['message'] ?? 'Cash surrender settled.');
    }
}
