<?php

namespace App\Services\Platform;

use App\Models\Company;
use App\Models\Employee;
use App\Support\StaffIdentityResolver;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Route;
use Illuminate\Support\Facades\Schema;

class OnboardingTourService
{
    public const TOTAL_STEPS = 10;

    public const STEP_KEYS = [
        'company_profile',
        'warehouses',
        'roles_staff',
        'vehicles',
        'drivers',
        'products',
        'parties',
        'billing_dispatch',
        'expenses_bills',
        'hrm_accounting_gst',
    ];

    /**
     * Resolve an authorized company ID for the given user with safe fallbacks.
     */
    public function resolveCompanyIdForUser(object $user, ?int $requestedCompanyId = null): int
    {
        try {
            $resolved = StaffIdentityResolver::resolveLockedCompanyId($user, $requestedCompanyId);
            if ($resolved > 0 && Schema::hasTable('companies') && DB::table('companies')->where('id', $resolved)->exists()) {
                return $resolved;
            }
        } catch (\Throwable $e) {
            // Fall through to safe DB lookup.
        }

        if ($requestedCompanyId && $requestedCompanyId > 0 && Schema::hasTable('companies')) {
            if (DB::table('companies')->where('id', $requestedCompanyId)->where('status', 'active')->exists()) {
                return $requestedCompanyId;
            }
        }

        if (Schema::hasTable('company_user') && isset($user->id)) {
            $defaultCompanyId = DB::table('company_user')
                ->where('user_id', $user->id)
                ->orderByDesc('is_default')
                ->orderBy('company_id')
                ->value('company_id');
            if ($defaultCompanyId) {
                return (int) $defaultCompanyId;
            }
        }

        if (Schema::hasTable('companies')) {
            $firstActive = DB::table('companies')->where('status', 'active')->orderBy('id')->value('id')
                ?? DB::table('companies')->orderBy('id')->value('id');
            if ($firstActive) {
                return (int) $firstActive;
            }
        }

        return 1;
    }

    /**
     * Build the complete 10-step beginner onboarding tour with live company metrics and user progress.
     */
    public function buildForCompany(int $companyId, ?int $userId = null): array
    {
        $company = Schema::hasTable('companies') ? Company::find($companyId) : null;
        $companyName = $company?->trade_name ?: ($company?->legal_name ?: 'DK Enterprises');

        $industrySetting = Schema::hasTable('company_industry_settings')
            ? DB::table('company_industry_settings')->where('company_id', $companyId)->first()
            : null;
        $industry = (string) ($industrySetting->profile_key ?? 'general');

        // Read per-user guided tour progress from companies.settings_json
        $settings = [];
        if ($company) {
            $settings = is_array($company->settings_json)
                ? $company->settings_json
                : (json_decode((string) $company->settings_json, true) ?: []);
        }
        $userKey = (string) ($userId ?? 0);
        $userState = $settings['guided_tour']['users'][$userKey] ?? [];
        if (!is_array($userState)) {
            $userState = [];
        }

        $dismissedAutoShow = (bool) ($userState['dismissed_auto_show'] ?? false);
        $acknowledgedSteps = array_values(array_unique(array_filter(
            is_array($userState['acknowledged_steps'] ?? null) ? $userState['acknowledged_steps'] : [],
            fn ($k) => is_string($k) && in_array($k, self::STEP_KEYS, true)
        )));
        $completedAt = isset($userState['completed_at']) && is_string($userState['completed_at'])
            ? $userState['completed_at']
            : null;

        // Gather live company metrics safely
        $branchesCount = $this->safeCompanyCount('company_branches', $companyId, true);
        $fiscalYearsCount = $this->safeCompanyCount('fiscal_years', $companyId);
        $accountsCount = $this->safeCompanyCount('accounts', $companyId, true);
        $hasPanOrGst = !empty($company?->pan) || !empty($settings['gstin']);
        if (!$hasPanOrGst && Schema::hasTable('tax_registrations') && Schema::hasColumn('tax_registrations', 'company_id')) {
            $hasPanOrGst = DB::table('tax_registrations')->where('company_id', $companyId)->exists();
        }

        $warehousesCount = $this->safeCompanyCount('warehouses', $companyId, true);

        // Roles & Users (global tables; company_user links users to companies)
        $rolesCount = $this->safeCount('roles', fn ($q) => Schema::hasColumn('roles', 'is_active') ? $q->where('is_active', true) : $q);
        $driverRolesExist = Schema::hasTable('roles') && DB::table('roles')->whereRaw("LOWER(name) LIKE '%driver%'")->exists();
        $employeesCount = $this->safeCompanyCount('employees', $companyId, true);
        $companyUsersCount = Schema::hasTable('company_user')
            ? (int) DB::table('company_user')->where('company_id', $companyId)->count()
            : 0;
        $shiftsCount = $this->safeCompanyCount('shifts', $companyId, true);

        // Vehicles breakdown on water_tankers
        $vehiclesTotal = $this->safeCompanyCount('water_tankers', $companyId, true);
        $trucksCount = 0;
        $autosCount = 0;
        $tankersCount = 0;
        $canVehiclesCount = 0;
        if (Schema::hasTable('water_tankers') && Schema::hasColumn('water_tankers', 'vehicle_type')) {
            $typeCounts = DB::table('water_tankers')
                ->where('company_id', $companyId)
                ->when(Schema::hasColumn('water_tankers', 'is_active'), fn ($q) => $q->where('is_active', true))
                ->select('vehicle_type', DB::raw('COUNT(*) as cnt'))
                ->groupBy('vehicle_type')
                ->pluck('cnt', 'vehicle_type');
            $trucksCount = (int) ($typeCounts['truck'] ?? 0);
            $autosCount = (int) ($typeCounts['auto'] ?? 0);
            $tankersCount = (int) ($typeCounts['tanker'] ?? 0);
            $canVehiclesCount = (int) ($typeCounts['can_vehicle'] ?? 0);
        }

        // HRM Drivers (enforced via Employee::scopeDrivers)
        $driversCount = 0;
        if (Schema::hasTable('employees')) {
            try {
                $driversCount = (int) Employee::withoutGlobalScopes()
                    ->where('company_id', $companyId)
                    ->drivers()
                    ->count();
            } catch (\Throwable $e) {
                $driversCount = 0;
            }
        }

        // Products, Categories & Taxes
        $productsCount = $this->safeCompanyCount('products', $companyId, true);
        $categoriesCount = $this->safeCompanyCount('categories', $companyId, true);
        $taxesCount = $this->safeCompanyCount('taxes', $companyId, true);

        // Parties
        $customersCount = $this->safeCompanyCount('customers', $companyId, true);
        $suppliersCount = $this->safeCompanyCount('suppliers', $companyId, true);

        // Sales & Dispatch
        $salesCount = $this->safeCompanyCount('sales', $companyId);
        $canDeliveriesCount = $this->safeCompanyCount('water_can_deliveries', $companyId);
        $tankerTripsCount = $this->safeCompanyCount('water_tanker_trips', $companyId);

        // Purchases & Expenses
        $expensesCount = $this->safeCompanyCount('expenses', $companyId);
        $purchasesCount = $this->safeCompanyCount('purchases', $companyId);
        $expenseCategoriesCount = $this->safeCount('expense_categories', fn ($q) => Schema::hasColumn('expense_categories', 'is_active') ? $q->where('is_active', true) : $q);

        // Attendance, Payroll & Accounting
        $attendancesCount = $this->safeCompanyCount('attendances', $companyId);
        $payrollsCount = $this->safeCompanyCount('payrolls', $companyId);
        $coaCount = $this->safeCompanyCount('chart_of_accounts', $companyId, true);

        $rawSteps = [
            [
                'step' => 1,
                'key' => 'company_profile',
                'short_label' => 'Company',
                'pill' => 'Foundation Setup',
                'theme' => 'purple',
                'icon' => 'building',
                'title' => '1. Company Profile, GST & Financial Year',
                'summary' => 'Verify legal & trade names, GST registration status (Regular / Composition / Unregistered), state code, MAIN branch, active Fiscal Year, and Cash/Bank accounts.',
                'checklist' => [
                    ['title' => 'Legal & Trade Identity', 'detail' => 'Confirm business legal name, trade name, address, and contact phone/email for GST headers.'],
                    ['title' => 'GST & State Code', 'detail' => 'Set PAN, GSTIN, and home state code so CGST/SGST vs IGST calculates accurately.'],
                    ['title' => 'Fiscal Year, Series & Settlement Accounts', 'detail' => 'Ensure an active financial year, voucher numbering series, and Cash/Bank payment accounts exist.'],
                ],
                'pro_tip' => 'Every voucher, challan, and journal entry stays strictly isolated to your active company, branch, and fiscal year.',
                'auto_completed' => ($company !== null && $branchesCount > 0 && $fiscalYearsCount > 0 && $accountsCount > 0),
                'status_badge' => ($branchesCount > 0 && $fiscalYearsCount > 0)
                    ? "{$branchesCount} Branch • {$fiscalYearsCount} FY"
                    : 'Needs Setup',
                'metrics' => [
                    'branches' => $branchesCount,
                    'fiscal_years' => $fiscalYearsCount,
                    'accounts' => $accountsCount,
                    'has_pan_or_gst' => $hasPanOrGst,
                ],
                'web_actions' => [
                    ['label' => 'Company Profile & GST', 'route' => 'settings.company', 'url' => $this->safeRoute('settings.company'), 'style' => 'primary'],
                    ['label' => 'Financial Years', 'route' => 'company.financial-years.setup', 'url' => $this->safeRoute('company.financial-years.setup'), 'style' => 'outline'],
                ],
                'mobile_action' => [
                    'type' => 'sheet',
                    'target' => 'company_switcher',
                    'label' => 'Manage / Create Company',
                    'secondary_route' => '/workspace',
                    'secondary_label' => 'Open Workspace',
                ],
            ],
            [
                'step' => 2,
                'key' => 'warehouses',
                'short_label' => 'Godowns',
                'pill' => 'Inventory Architecture',
                'theme' => 'sky',
                'icon' => 'warehouse',
                'title' => '2. Warehouses, Plants & Storage Godowns',
                'summary' => 'Configure your bottling plant, main godown, or branch stores so stock levels and bin movements stay tracked per location.',
                'checklist' => [
                    ['title' => 'Central Plant / Main Godown', 'detail' => 'Verify your primary warehouse address, contact phone, and email for stock inward/outward.'],
                    ['title' => 'Branch Stock Isolation', 'detail' => 'Create extra godowns if you stock jars/goods at satellite depots or retail counters.'],
                    ['title' => 'Opening Stock Count', 'detail' => 'Run an initial Stock Count to establish accurate opening quantities and valuation.'],
                ],
                'pro_tip' => 'Invoices, GRNs, and stock transfers automatically adjust inventory bins inside your chosen warehouse.',
                'auto_completed' => $warehousesCount > 0,
                'status_badge' => $warehousesCount > 0 ? "{$warehousesCount} Active" : '0 Warehouses',
                'metrics' => [
                    'warehouses' => $warehousesCount,
                ],
                'web_actions' => [
                    ['label' => 'Manage Warehouses', 'route' => 'warehouse.index', 'url' => $this->safeRoute('warehouse.index'), 'style' => 'info'],
                    ['label' => 'Stock Count', 'route' => 'stock-count.index', 'url' => $this->safeRoute('stock-count.index'), 'style' => 'outline'],
                ],
                'mobile_action' => [
                    'type' => 'route',
                    'target' => '/inventory',
                    'label' => 'Open Inventory & Stock',
                ],
            ],
            [
                'step' => 3,
                'key' => 'roles_staff',
                'short_label' => 'Roles',
                'pill' => 'Team & Permissions',
                'theme' => 'violet',
                'icon' => 'shield',
                'title' => '3. User Roles, Permissions & HRM Staff',
                'summary' => 'Define user roles (Owner, Manager, Cashier, Field Agent, Driver), set module permissions, and onboard staff logins linked to HRM Employees.',
                'checklist' => [
                    ['title' => 'Review Roles & Permissions', 'detail' => 'Verify Owner, Manager, Cashier, Field Agent, and Driver permissions before issuing logins.'],
                    ['title' => 'Create Staff User Logins', 'detail' => 'Assign each team member an active role and branch access for web/mobile authentication.'],
                    ['title' => 'Link HRM Employees & Shifts', 'detail' => 'Connect staff users to HRM Departments, Designations, and Work Shifts for payroll sync.'],
                ],
                'pro_tip' => 'Mobile app navigation adapts automatically per role — Drivers only see their manifests & trips, while Owners access full ERP controls.',
                'auto_completed' => ($driverRolesExist && ($employeesCount > 0 || $companyUsersCount > 1)),
                'status_badge' => "{$employeesCount} Staff • {$rolesCount} Roles",
                'metrics' => [
                    'roles' => $rolesCount,
                    'staff_employees' => $employeesCount,
                    'company_users' => $companyUsersCount,
                    'shifts' => $shiftsCount,
                ],
                'web_actions' => [
                    ['label' => 'Roles & Permissions', 'route' => 'role.index', 'url' => $this->safeRoute('role.index'), 'style' => 'primary'],
                    ['label' => 'Staff Users', 'route' => 'user.index', 'url' => $this->safeRoute('user.index'), 'style' => 'outline'],
                    ['label' => 'HRM Employees', 'route' => 'employees.index', 'url' => $this->safeRoute('employees.index'), 'style' => 'outline'],
                ],
                'mobile_action' => [
                    'type' => 'sheet',
                    'target' => 'fleet_dispatch',
                    'tab' => 1,
                    'label' => 'Configure Staff & Drivers',
                    'secondary_route' => '/profile',
                    'secondary_label' => 'Profile & Org',
                ],
            ],
            [
                'step' => 4,
                'key' => 'vehicles',
                'short_label' => 'Vehicles',
                'pill' => 'Fleet Configuration',
                'theme' => 'cyan',
                'icon' => 'truck',
                'title' => '4. Vehicle Fleet Setup (Truck, Auto, Tanker)',
                'summary' => 'Register all delivery Trucks, Autos, Bulk Tankers, and Can Vehicles with registration plates, capacity, fuel type, and GPS tracker IDs.',
                'checklist' => [
                    ['title' => 'Vehicle Classification', 'detail' => 'Choose exact type: truck, auto, tanker, or can_vehicle for proper dispatch filtering.'],
                    ['title' => 'Capacity & Unit Specs', 'detail' => 'Set capacity in KL (tankers), cans (20L load vans), or liters, plus diesel/petrol fuel type.'],
                    ['title' => 'GPS & Availability Status', 'detail' => 'Link optional GPS tracker ID and keep status set to Available so dispatchers can assign orders.'],
                ],
                'pro_tip' => 'Vehicles added here appear immediately in Step 1 of the Order Dispatch modal for Managers and Owners.',
                'auto_completed' => $vehiclesTotal > 0,
                'status_badge' => $vehiclesTotal > 0 ? "{$vehiclesTotal} Vehicles" : '0 Vehicles',
                'metrics' => [
                    'vehicles_total' => $vehiclesTotal,
                    'trucks' => $trucksCount,
                    'autos' => $autosCount,
                    'tankers' => $tankersCount,
                    'can_vehicles' => $canVehiclesCount,
                ],
                'web_actions' => [
                    ['label' => 'Fleet & Water Logistics', 'route' => 'water-logistics.index', 'url' => $this->safeRoute('water-logistics.index'), 'style' => 'info'],
                    ['label' => 'Live Fleet GPS', 'route' => 'fleet.tracking', 'url' => $this->safeRoute('fleet.tracking'), 'style' => 'outline'],
                ],
                'mobile_action' => [
                    'type' => 'sheet',
                    'target' => 'fleet_dispatch',
                    'tab' => 0,
                    'label' => 'Add / Configure Vehicles',
                ],
            ],
            [
                'step' => 5,
                'key' => 'drivers',
                'short_label' => 'Drivers',
                'pill' => 'HRM Driver Setup',
                'theme' => 'teal',
                'icon' => 'driver',
                'title' => '5. Driver Setup in Staff / HRM (Role Enforced)',
                'summary' => 'Configure every driver inside Staff/HRM with a mandatory Driver role, Driving License number & expiry, assigned vehicle type, and trip allowance rate.',
                'checklist' => [
                    ['title' => 'Assign Driver Role', 'detail' => 'Set role to Driver, Can Driver, or Tanker Driver. Non-driver staff are strictly blocked from Truck/Auto dispatch.'],
                    ['title' => 'License & Vehicle Pairing', 'detail' => 'Record DL number, license expiry date, and preferred vehicle type (truck, auto, tanker, both).'],
                    ['title' => 'Salary & Per-Trip Batta', 'detail' => 'Enter monthly basic salary plus per-trip allowance rate so Payroll auto-calculates trip earnings.'],
                ],
                'pro_tip' => 'ERP Guard: Only active employees holding a Driver role (not on leave/absent/active trip) can be assigned to a dispatched vehicle.',
                'auto_completed' => $driversCount > 0,
                'status_badge' => $driversCount > 0 ? "{$driversCount} Active Drivers" : '0 Drivers',
                'metrics' => [
                    'drivers' => $driversCount,
                ],
                'web_actions' => [
                    ['label' => 'Configure Drivers in HRM', 'route' => 'employees.index', 'url' => $this->safeRoute('employees.index'), 'style' => 'success'],
                    ['label' => 'Driver Roles', 'route' => 'role.index', 'url' => $this->safeRoute('role.index'), 'style' => 'outline'],
                ],
                'mobile_action' => [
                    'type' => 'sheet',
                    'target' => 'fleet_dispatch',
                    'tab' => 1,
                    'label' => 'Add / Manage HRM Drivers',
                ],
            ],
            [
                'step' => 6,
                'key' => 'products',
                'short_label' => 'Products',
                'pill' => 'Catalog & GST',
                'theme' => 'emerald',
                'icon' => 'box',
                'title' => '6. Product Creation, Categories & GST Tax Slabs',
                'summary' => 'Build your catalog of water cans, PET bottles, bulk tanker KL, or bakery/retail goods along with HSN codes, GST slabs, and pricing.',
                'checklist' => [
                    ['title' => 'Categories, Units & GST Slabs', 'detail' => 'Configure categories, measurement units (Nos, Box, KL), HSN codes, and GST rates (0%, 5%, 12%, 18%).'],
                    ['title' => 'Add Saleable & Raw Items', 'detail' => 'Set product SKU/barcode, purchase cost, selling rate, and reorder alert threshold.'],
                    ['title' => 'Can Deposits & Variants', 'detail' => 'Configure returnable 20L jar deposits or combo/recipe items where applicable.'],
                ],
                'pro_tip' => 'Once your products and tax slabs are created, GST splits (CGST/SGST vs IGST) compute automatically on every invoice.',
                'auto_completed' => $productsCount > 0,
                'status_badge' => $productsCount > 0 ? "{$productsCount} Products" : '0 Products',
                'metrics' => [
                    'products' => $productsCount,
                    'categories' => $categoriesCount,
                    'taxes' => $taxesCount,
                ],
                'web_actions' => [
                    ['label' => 'Add New Product', 'route' => 'products.create', 'url' => $this->safeRoute('products.create'), 'style' => 'success'],
                    ['label' => 'Product Catalog', 'route' => 'products.index', 'url' => $this->safeRoute('products.index'), 'style' => 'outline'],
                    ['label' => 'Tax Slabs (GST)', 'route' => 'tax.index', 'url' => $this->safeRoute('tax.index'), 'style' => 'outline'],
                ],
                'mobile_action' => [
                    'type' => 'route',
                    'target' => '/products/new',
                    'label' => 'Create First Product',
                    'secondary_route' => '/products',
                    'secondary_label' => 'Product Catalog',
                ],
            ],
            [
                'step' => 7,
                'key' => 'parties',
                'short_label' => 'Parties',
                'pill' => 'Customers & Vendors',
                'theme' => 'indigo',
                'icon' => 'users',
                'title' => '7. Customers, Groups & Suppliers Master',
                'summary' => 'Add retail, apartment, and corporate B2B customers with delivery GPS pins & credit limits, plus raw-material and fuel suppliers.',
                'checklist' => [
                    ['title' => 'Customer Groups & Pricing', 'detail' => 'Organize walk-in, regular route, and wholesale customers with group-specific rate tiers.'],
                    ['title' => 'GSTIN, GPS & Can Security Deposit', 'detail' => 'Save B2B GSTIN, state code, delivery coordinates, credit limit, and empty jar deposit balance.'],
                    ['title' => 'Supplier / Vendor Directory', 'detail' => 'Register packaging, diesel, and plant-maintenance vendors to record incoming purchase bills cleanly.'],
                ],
                'pro_tip' => 'Recording B2B customer GSTINs unlocks automatic B2B vs B2C classification inside GSTR-1 compliance reports.',
                'auto_completed' => $customersCount > 0,
                'status_badge' => "{$customersCount} Customers • {$suppliersCount} Vendors",
                'metrics' => [
                    'customers' => $customersCount,
                    'suppliers' => $suppliersCount,
                ],
                'web_actions' => [
                    ['label' => 'Manage Customers', 'route' => 'customer.index', 'url' => $this->safeRoute('customer.index'), 'style' => 'primary'],
                    ['label' => 'Manage Suppliers', 'route' => 'supplier.index', 'url' => $this->safeRoute('supplier.index'), 'style' => 'outline'],
                ],
                'mobile_action' => [
                    'type' => 'route',
                    'target' => '/customers/new',
                    'label' => 'Add Customer',
                    'secondary_route' => '/customers',
                    'secondary_label' => 'Customer List',
                ],
            ],
            [
                'step' => 8,
                'key' => 'billing_dispatch',
                'short_label' => 'Dispatch',
                'pill' => 'Orders & Billing',
                'theme' => 'amber',
                'icon' => 'dispatch',
                'title' => '8. Orders, 2-Step Fleet Dispatch & Sales Bills',
                'summary' => 'Take customer orders, assign the Truck/Auto/Tanker first, then assign an available HRM driver second, and issue GST invoices or Delivery Challans.',
                'checklist' => [
                    ['title' => 'Step 1 — Assign Vehicle First', 'detail' => 'Pick the order and allocate an available Truck, Auto, Tanker, or Can Vehicle first.'],
                    ['title' => 'Step 2 — Assign Available Driver', 'detail' => 'Select a verified HRM Driver; the system blocks driver assignment if no vehicle is attached.'],
                    ['title' => 'Challan & GST Sales Invoice', 'detail' => 'Vehicle number and driver details automatically snapshot onto Delivery Challans and Sales Bills.'],
                ],
                'pro_tip' => 'Two-step dispatch strictly prevents unallocated trips: assign Vehicle -> then Driver -> Dispatch & Bill.',
                'auto_completed' => ($salesCount + $canDeliveriesCount + $tankerTripsCount) > 0,
                'status_badge' => ($salesCount + $canDeliveriesCount + $tankerTripsCount) > 0
                    ? "{$salesCount} Bills • " . ($canDeliveriesCount + $tankerTripsCount) . ' Trips'
                    : 'No Orders Yet',
                'metrics' => [
                    'sales' => $salesCount,
                    'can_deliveries' => $canDeliveriesCount,
                    'tanker_trips' => $tankerTripsCount,
                ],
                'web_actions' => [
                    ['label' => 'Create Sales Bill', 'route' => 'sales.create', 'url' => $this->safeRoute('sales.create'), 'style' => 'warning'],
                    ['label' => '2-Step Fleet Dispatch', 'route' => 'water-logistics.index', 'url' => $this->safeRoute('water-logistics.index'), 'style' => 'outline'],
                    ['label' => 'Delivery Challans', 'route' => 'delivery-challans.index', 'url' => $this->safeRoute('delivery-challans.index'), 'style' => 'outline'],
                ],
                'mobile_action' => [
                    'type' => 'sheet',
                    'target' => 'fleet_dispatch',
                    'tab' => 2,
                    'label' => 'Open 2-Step Dispatch',
                    'secondary_route' => '/sales/new',
                    'secondary_label' => 'New Sales Bill',
                ],
            ],
            [
                'step' => 9,
                'key' => 'expenses_bills',
                'short_label' => 'Expenses',
                'pill' => 'Bills & Expenses',
                'theme' => 'orange',
                'icon' => 'receipt',
                'title' => '9. Purchase Bills, Expenses & Driver Cash Surrender',
                'summary' => 'Organize Expense Categories (Diesel, Repairs, Plant Power, Toll), log supplier purchase bills, clear due ledgers, and reconcile driver cash handovers.',
                'checklist' => [
                    ['title' => 'Expense Categories & Daily Slips', 'detail' => 'Configure fuel, vehicle repair, electricity, and miscellaneous categories before posting slips.'],
                    ['title' => 'Supplier Purchase Bills & GRNs', 'detail' => 'Enter vendor invoices to increase warehouse stock and claim Input Tax Credit (ITC).'],
                    ['title' => 'Driver Cash Surrender & Dues', 'detail' => 'Verify daily route cash surrendered by drivers and settle outstanding customer/supplier dues.'],
                ],
                'pro_tip' => 'Every approved expense and purchase bill automatically generates balanced double-entry accounting vouchers.',
                'auto_completed' => ($expensesCount + $purchasesCount) > 0,
                'status_badge' => "{$expensesCount} Expenses • {$purchasesCount} Purchases",
                'metrics' => [
                    'expenses' => $expensesCount,
                    'purchases' => $purchasesCount,
                    'expense_categories' => $expenseCategoriesCount,
                ],
                'web_actions' => [
                    ['label' => 'Record Expenses', 'route' => 'expenses.index', 'url' => $this->safeRoute('expenses.index'), 'style' => 'danger'],
                    ['label' => 'Expense Categories', 'route' => 'expense_categories.index', 'url' => $this->safeRoute('expense_categories.index'), 'style' => 'outline'],
                    ['label' => 'Purchase Bills', 'route' => 'purchases.index', 'url' => $this->safeRoute('purchases.index'), 'style' => 'outline'],
                    ['label' => 'Due Command Center', 'route' => 'dues.index', 'url' => $this->safeRoute('dues.index'), 'style' => 'outline'],
                ],
                'mobile_action' => [
                    'type' => 'route',
                    'target' => '/expenses/new',
                    'label' => 'Add Expense',
                    'secondary_route' => '/purchases',
                    'secondary_label' => 'Purchase Bills',
                ],
            ],
            [
                'step' => 10,
                'key' => 'hrm_accounting_gst',
                'short_label' => 'Payroll',
                'pill' => 'HRM, Accounts & GST',
                'theme' => 'rose',
                'icon' => 'chart',
                'title' => '10. Attendance, Payroll & Accounting / GST Reports',
                'summary' => 'Track daily geofenced staff & driver attendance, calculate payroll dynamically (with trip allowances & advances), and review Profit & Loss and GST filings.',
                'checklist' => [
                    ['title' => 'Geofenced Shift Attendance', 'detail' => 'Staff and drivers clock in/out at the plant/depot to record present days, half-days, lates, and OT.'],
                    ['title' => '1-Click Attendance Payroll & GL', 'detail' => 'Auto-compute Basic + Overtime + Completed Trips Allowance - Advances/Shortages and post to ledger.'],
                    ['title' => 'P&L, Balance Sheet & GST Returns', 'detail' => 'Review real-time Profit & Loss, Trial Balance, Chart of Accounts, and GST return summaries anytime.'],
                ],
                'pro_tip' => 'Finalizing Payroll in HRM settles open employee advance debits and posts a balanced Salaries Expense voucher directly to Accounting.',
                'auto_completed' => ($attendancesCount + $payrollsCount) > 0,
                'status_badge' => "{$attendancesCount} Att. • {$payrollsCount} Payrolls",
                'metrics' => [
                    'attendances' => $attendancesCount,
                    'payrolls' => $payrollsCount,
                    'chart_of_accounts' => $coaCount,
                ],
                'web_actions' => [
                    ['label' => 'Attendance', 'route' => 'attendance.index', 'url' => $this->safeRoute('attendance.index'), 'style' => 'primary'],
                    ['label' => 'Run Payroll', 'route' => 'payroll.index', 'url' => $this->safeRoute('payroll.index'), 'style' => 'outline'],
                    ['label' => 'P&L & Accounts', 'route' => 'accounting.profit-loss', 'url' => $this->safeRoute('accounting.profit-loss'), 'style' => 'outline'],
                    ['label' => 'GST Returns', 'route' => 'compliance.gst-returns', 'url' => $this->safeRoute('compliance.gst-returns'), 'style' => 'outline'],
                ],
                'mobile_action' => [
                    'type' => 'sheet',
                    'target' => 'fleet_dispatch',
                    'tab' => 3,
                    'label' => 'Attendance Payroll',
                    'secondary_route' => '/reports',
                    'secondary_label' => 'Financial Reports',
                ],
            ],
        ];

        $steps = [];
        $completedStepsCount = 0;
        $recommendedStep = null;

        foreach ($rawSteps as $step) {
            $manualCompleted = in_array($step['key'], $acknowledgedSteps, true);
            $isCompleted = (bool) $step['auto_completed'] || $manualCompleted;
            if ($isCompleted) {
                $completedStepsCount++;
            } elseif ($recommendedStep === null) {
                $recommendedStep = $step['step'];
            }

            $step['manual_completed'] = $manualCompleted;
            $step['is_completed'] = $isCompleted;
            $steps[] = $step;
        }

        if ($recommendedStep === null) {
            $recommendedStep = 1;
        }

        $lastStep = (int) ($userState['last_step'] ?? $recommendedStep);
        if ($lastStep < 1 || $lastStep > self::TOTAL_STEPS) {
            $lastStep = $recommendedStep;
        }

        $completionPercent = (int) round(($completedStepsCount / self::TOTAL_STEPS) * 100);
        $shouldAutoShow = !$dismissedAutoShow && $completedStepsCount < self::TOTAL_STEPS;

        return [
            'company_id' => $companyId,
            'company_name' => $companyName,
            'industry' => $industry,
            'total_steps' => self::TOTAL_STEPS,
            'completed_steps' => $completedStepsCount,
            'completion_percent' => $completionPercent,
            'recommended_step' => $recommendedStep,
            'last_step' => $lastStep,
            'dismissed_auto_show' => $dismissedAutoShow,
            'should_auto_show' => $shouldAutoShow,
            'completed_at' => $completedAt,
            'steps' => $steps,
        ];
    }

    /**
     * Persist per-company & per-user onboarding tour state inside companies.settings_json.
     */
    public function updateProgress(int $companyId, int $userId, array $payload): array
    {
        $company = Schema::hasTable('companies') ? Company::find($companyId) : null;
        if (!$company) {
            return $this->buildForCompany($companyId, $userId);
        }
        $settings = is_array($company->settings_json)
            ? $company->settings_json
            : (json_decode((string) $company->settings_json, true) ?: []);

        if (!isset($settings['guided_tour']) || !is_array($settings['guided_tour'])) {
            $settings['guided_tour'] = [];
        }
        if (!isset($settings['guided_tour']['users']) || !is_array($settings['guided_tour']['users'])) {
            $settings['guided_tour']['users'] = [];
        }

        $userKey = (string) $userId;
        $userState = $settings['guided_tour']['users'][$userKey] ?? [];
        if (!is_array($userState)) {
            $userState = [];
        }

        if (!empty($payload['reset'])) {
            $userState = [
                'dismissed_auto_show' => false,
                'acknowledged_steps' => [],
                'last_step' => 1,
                'completed_at' => null,
            ];
        } else {
            $acknowledged = is_array($userState['acknowledged_steps'] ?? null)
                ? $userState['acknowledged_steps']
                : [];

            if (array_key_exists('dismissed_auto_show', $payload) && $payload['dismissed_auto_show'] !== null) {
                $userState['dismissed_auto_show'] = filter_var($payload['dismissed_auto_show'], FILTER_VALIDATE_BOOLEAN);
            }

            if (array_key_exists('last_step', $payload) && $payload['last_step'] !== null) {
                $step = (int) $payload['last_step'];
                $userState['last_step'] = max(1, min(self::TOTAL_STEPS, $step));
            }

            if (!empty($payload['acknowledge_step']) && is_string($payload['acknowledge_step'])) {
                $key = trim($payload['acknowledge_step']);
                if (in_array($key, self::STEP_KEYS, true) && !in_array($key, $acknowledged, true)) {
                    $acknowledged[] = $key;
                }
            }

            if (!empty($payload['unacknowledge_step']) && is_string($payload['unacknowledge_step'])) {
                $key = trim($payload['unacknowledge_step']);
                $acknowledged = array_values(array_filter($acknowledged, fn ($k) => $k !== $key));
            }

            $userState['acknowledged_steps'] = array_values(array_unique(array_filter(
                $acknowledged,
                fn ($k) => is_string($k) && in_array($k, self::STEP_KEYS, true)
            )));

            if (array_key_exists('mark_completed', $payload) && $payload['mark_completed'] !== null) {
                $done = filter_var($payload['mark_completed'], FILTER_VALIDATE_BOOLEAN);
                if ($done) {
                    $userState['completed_at'] = now()->toIso8601String();
                    $userState['dismissed_auto_show'] = true;
                } else {
                    $userState['completed_at'] = null;
                }
            }
        }

        $settings['guided_tour']['users'][$userKey] = $userState;
        $company->settings_json = $settings;
        $company->save();

        return $this->buildForCompany($companyId, $userId);
    }

    private function safeRoute(string $name, string $fallback = '/dashboard'): string
    {
        try {
            if (Route::has($name)) {
                return route($name);
            }
        } catch (\Throwable $e) {
            // Fall through to URL fallback.
        }

        return url($fallback);
    }

    private function safeCompanyCount(string $table, int $companyId, bool $onlyActive = false): int
    {
        if (!Schema::hasTable($table)) {
            return 0;
        }

        $query = DB::table($table);
        if (Schema::hasColumn($table, 'company_id')) {
            $query->where('company_id', $companyId);
        }
        if ($onlyActive && Schema::hasColumn($table, 'is_active')) {
            $query->where('is_active', true);
        }

        return (int) $query->count();
    }

    private function safeCount(string $table, ?callable $queryModifier = null): int
    {
        if (!Schema::hasTable($table)) {
            return 0;
        }

        $query = DB::table($table);
        if ($queryModifier !== null) {
            $modified = $queryModifier($query);
            if ($modified !== null) {
                $query = $modified;
            }
        }

        return (int) $query->count();
    }
}
