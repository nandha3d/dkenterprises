<?php

namespace App\Http\Controllers\Api\V1;

use App\Models\Company;
use App\Models\User;
use App\Services\Platform\CapabilityService;
use App\Services\Platform\CompanyContext;
use App\Services\Platform\CompanySetupService;
use App\Services\Platform\LegacyModuleAdapter;
use App\Support\StaffIdentityResolver;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Facades\Validator;

class MeApiController extends BaseApiController
{
    /**
     * Retrieve the authenticated user's identity, roles, permissions,
     * accessible companies, branches, financial years, and enabled capabilities.
     */
    public function me(Request $request, CapabilityService $capabilities): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            return $this->sendError('Unauthenticated', ['auth' => 'Valid Sanctum token required.'], 401);
        }

        // 1. Roles, Identity & Vertical Locking
        $roles = StaffIdentityResolver::resolveUserRoles($user);
        $isSuperAdmin = StaffIdentityResolver::isSuperAdmin($user, $roles);
        $roleSlug = StaffIdentityResolver::resolveRoleSlug($user, $roles);
        $roleLabel = StaffIdentityResolver::resolveRoleLabel($roleSlug);
        $allowedCompanyIds = StaffIdentityResolver::resolveAllowedCompanyIds($user, $roleSlug);

        $permissions = app(\App\Services\Platform\PermissionResolverService::class)
            ->effectivePermissionsForUser($user);

        // 2. Accessible Companies (Super Admin = all active group companies; Staff/Drivers = single assigned vertical)
        $memberships = DB::table('companies')
            ->leftJoin('company_user', function ($join) use ($user) {
                $join->on('companies.id', '=', 'company_user.company_id')
                    ->where('company_user.user_id', '=', $user->id);
            })
            ->whereIn('companies.id', $allowedCompanyIds)
            ->where('companies.status', 'active')
            ->select(
                'companies.id',
                'companies.code',
                'companies.legal_name',
                'companies.trade_name',
                'companies.base_currency_id',
                'companies.timezone',
                'companies.country_code',
                'companies.state_code',
                DB::raw('COALESCE(company_user.is_default, 0) as is_default')
            )
            ->orderByDesc('is_default')
            ->orderBy('companies.id')
            ->get();

        $companiesData = [];
        $defaultCompanyId = null;

        foreach ($memberships as $membership) {
            if ($membership->is_default || $defaultCompanyId === null) {
                $defaultCompanyId = $membership->id;
            }

            // Company industry profile
            $industrySetting = DB::table('company_industry_settings')
                ->where('company_id', $membership->id)
                ->first();
            $industry = $industrySetting ? $industrySetting->profile_key : 'general';
            $subtype = $industrySetting ? $industrySetting->subtype : null;

            // Branches accessible by user in this company (respecting company_user_branches + warehouse branch fallback)
            $userBranchIds = DB::table('company_user_branches')
                ->where('company_id', $membership->id)
                ->where('user_id', $user->id)
                ->pluck('branch_id');

            $warehouseBranchId = $user->warehouse_id
                ? DB::table('warehouses')
                    ->where('id', $user->warehouse_id)
                    ->where('company_id', $membership->id)
                    ->value('branch_id')
                : null;

            if ($userBranchIds->isEmpty() && $warehouseBranchId && !$isSuperAdmin) {
                $userBranchIds = collect([(int) $warehouseBranchId]);
            }

            $branches = DB::table('company_branches')
                ->where('company_id', $membership->id)
                ->where('is_active', true)
                ->when($userBranchIds->isNotEmpty(), fn ($q) => $q->whereIn('id', $userBranchIds))
                ->when($warehouseBranchId, fn ($q) => $q->orderByRaw('CASE WHEN id = ? THEN 0 ELSE 1 END', [(int) $warehouseBranchId]))
                ->orderByRaw("CASE WHEN branch_type = 'main' THEN 0 ELSE 1 END")
                ->orderBy('id')
                ->get(['id', 'code', 'name', 'branch_type', 'address', 'phone', 'email', 'is_active']);

            // Financial years
            $fiscalYears = DB::table('fiscal_years')
                ->where('company_id', $membership->id)
                ->select('id', 'name as financial_year', 'start_date', 'end_date', 'is_closed')
                ->orderBy('start_date', 'desc')
                ->get();

            // Enabled capabilities & active modules
            $companyContext = new CompanyContext(
                $membership->id,
                $branches->first()?->id ?? 1,
                $fiscalYears->where('is_closed', false)->first()?->id ?? ($fiscalYears->first()?->id ?? 1)
            );

            $activeModules = [];
            foreach (array_keys(LegacyModuleAdapter::MODULES) as $modKey) {
                if ($capabilities->enabled($modKey, $companyContext)) {
                    $activeModules[] = $modKey;
                }
            }

            $companiesData[] = [
                'id' => $membership->id,
                'code' => $membership->code,
                'legal_name' => $membership->legal_name,
                'trade_name' => $membership->trade_name ?: $membership->legal_name,
                'industry' => $industry,
                'subtype' => $subtype,
                'is_default' => (bool) $membership->is_default,
                'base_currency_id' => $membership->base_currency_id,
                'timezone' => $membership->timezone,
                'branches' => $branches,
                'fiscal_years' => $fiscalYears,
                'active_modules' => $activeModules,
                'capabilities' => $capabilities->forNavigation($companyContext),
            ];
        }

        // Active context determination (non-super-admin cannot cross verticals via X-Company-ID)
        $requestedCompanyId = $request->header('X-Company-ID') ? (int) $request->header('X-Company-ID') : null;
        $hasCompanies = count($companiesData) > 0;
        $activeCompanyId = !$hasCompanies
            ? null
            : (($isSuperAdmin && $requestedCompanyId && collect($companiesData)->firstWhere('id', $requestedCompanyId))
                ? $requestedCompanyId
                : (int) ($defaultCompanyId ?? $companiesData[0]['id']));
        $activeCompany = $activeCompanyId !== null ? collect($companiesData)->firstWhere('id', $activeCompanyId) : null;
        $requestedBranchId = $request->header('X-Branch-ID') ? (int) $request->header('X-Branch-ID') : null;
        $permittedBranches = $activeCompany !== null ? collect($activeCompany['branches'] ?? []) : collect();
        $activeBranchId = $activeCompany !== null
            ? (int) (($requestedBranchId && $permittedBranches->firstWhere('id', $requestedBranchId))
                ? $requestedBranchId
                : ($permittedBranches->first()?->id ?? 1))
            : null;
        $activeFiscalYearId = $activeCompany !== null
            ? (int) ($request->header('X-Financial-Year-ID') ?? ($activeCompany['fiscal_years'][0]->id ?? 1))
            : null;

        $primaryRole = $roles[0] ?? 'Staff';
        $displayName = StaffIdentityResolver::resolveDisplayName($user, $roleSlug, $activeCompanyId);

        $geoService = app(\App\Services\Hrm\GeofenceAttendanceService::class);
        $geoCfg = $activeCompanyId ? $geoService->getConfig($activeCompanyId, $activeBranchId) : [];

        return $this->sendResponse([
            'user' => [
                'id' => $user->id,
                'name' => $displayName,
                'username' => $user->name,
                'display_name' => $displayName,
                'email' => $user->email,
                'phone' => $user->phone,
                'role' => $primaryRole,
                'role_slug' => $roleSlug,
                'role_label' => $roleLabel,
                'role_id' => $user->role_id,
                'warehouse_id' => $user->warehouse_id,
                'biller_id' => $user->biller_id,
            ],
            'roles' => $roles,
            'permissions' => $permissions,
            'can_mark_team_attendance' => $activeCompanyId
                ? $geoService->canUserTakeTeamAttendance($user, $activeCompanyId, $activeBranchId)
                : false,
            'geofence_auto_enabled' => (bool) (($geoCfg['auto_geofence_checkin'] ?? false) || ($geoCfg['auto_geofence_checkout'] ?? false)),
            'needs_company_setup' => !$hasCompanies,
            'can_switch_companies' => $isSuperAdmin && count($companiesData) > 1,
            'can_create_companies' => app(CompanySetupService::class)->canCreateCompanies($user->id),
            'companies' => $companiesData,
            'active_context' => [
                'company_id' => $activeCompanyId,
                'branch_id' => $activeBranchId,
                'financial_year_id' => $activeFiscalYearId,
            ],
        ], 'User identity and company context retrieved successfully');
    }

    /**
     * List accessible active companies for the authenticated user (returns [] cleanly when fresh/unseeded).
     */
    public function listCompanies(Request $request): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            return $this->sendError('Unauthenticated', [], 401);
        }

        $roles = StaffIdentityResolver::resolveUserRoles($user);
        $isSuperAdmin = StaffIdentityResolver::isSuperAdmin($user, $roles);
        $roleSlug = StaffIdentityResolver::resolveRoleSlug($user, $roles);
        $allowedCompanyIds = StaffIdentityResolver::resolveAllowedCompanyIds($user, $roleSlug);

        if (empty($allowedCompanyIds)) {
            return $this->sendResponse([], 'No companies configured yet');
        }

        $companies = DB::table('companies')
            ->whereIn('id', $allowedCompanyIds)
            ->where('status', 'active')
            ->orderBy('id')
            ->get()
            ->map(function ($c) use ($user, $isSuperAdmin) {
                $industrySetting = Schema::hasTable('company_industry_settings')
                    ? DB::table('company_industry_settings')->where('company_id', $c->id)->first()
                    : null;

                $branches = $this->enrichedCompanyBranches((int) $c->id);
                if (!$isSuperAdmin) {
                    $userBranchIds = DB::table('company_user_branches')
                        ->where('company_id', $c->id)
                        ->where('user_id', $user->id)
                        ->pluck('branch_id')
                        ->map(fn ($id) => (int) $id)
                        ->all();
                    if ($userBranchIds === [] && $user->warehouse_id) {
                        $whBranch = DB::table('warehouses')->where('id', $user->warehouse_id)->where('company_id', $c->id)->value('branch_id');
                        if ($whBranch) {
                            $userBranchIds = [(int) $whBranch];
                        }
                    }
                    if ($userBranchIds !== []) {
                        $branches = collect($branches)->filter(fn ($b) => in_array((int) ($b->id ?? $b['id'] ?? 0), $userBranchIds, true))->values()->all();
                    }
                }

                return [
                    'id' => (int) $c->id,
                    'code' => $c->code,
                    'legal_name' => $c->legal_name,
                    'trade_name' => $c->trade_name ?: $c->legal_name,
                    'industry' => $industrySetting->profile_key ?? 'general',
                    'subtype' => $industrySetting->subtype ?? null,
                    'base_currency_id' => $c->base_currency_id ?? 'INR',
                    'timezone' => $c->timezone ?? 'Asia/Kolkata',
                    'country_code' => $c->country_code ?? 'IN',
                    'state_code' => $c->state_code ?? null,
                    'status' => $c->status,
                    'branches' => $branches,
                    'fiscal_years' => DB::table('fiscal_years')
                        ->where('company_id', $c->id)
                        ->orderByDesc('start_date')
                        ->get(['id', 'name as financial_year', 'start_date', 'end_date', 'is_closed']),
                ];
            })
            ->values();

        return $this->sendResponse($companies, 'Companies retrieved successfully');
    }

    /**
     * Retrieve single company profile, branches, and fiscal years.
     */
    public function showCompany(Request $request, int $company): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            return $this->sendError('Unauthenticated', [], 401);
        }

        $companyRow = Company::where('status', 'active')->find($company);
        if (!$companyRow) {
            return $this->sendError('Company not found.', [], 404);
        }

        $isSuperAdmin = StaffIdentityResolver::isSuperAdmin($user);
        $hasAccess = $isSuperAdmin || DB::table('company_user')
            ->where('company_id', $company)
            ->where('user_id', $user->id)
            ->exists();
        if (!$hasAccess) {
            return $this->sendError('Unauthorized for this company.', [], 403);
        }

        $industrySetting = Schema::hasTable('company_industry_settings')
            ? DB::table('company_industry_settings')->where('company_id', $company)->first()
            : null;

        return $this->sendResponse([
            'id' => (int) $companyRow->id,
            'code' => $companyRow->code,
            'legal_name' => $companyRow->legal_name,
            'trade_name' => $companyRow->trade_name ?: $companyRow->legal_name,
            'industry' => $industrySetting->profile_key ?? 'general',
            'subtype' => $industrySetting->subtype ?? null,
            'base_currency_id' => $companyRow->base_currency_id ?? 'INR',
            'timezone' => $companyRow->timezone ?? 'Asia/Kolkata',
            'country_code' => $companyRow->country_code ?? 'IN',
            'state_code' => $companyRow->state_code,
            'address' => $companyRow->address ?? null,
            'phone' => $companyRow->phone ?? null,
            'email' => $companyRow->email ?? null,
            'branches' => $this->enrichedCompanyBranches($company),
            'fiscal_years' => DB::table('fiscal_years')
                ->where('company_id', $company)
                ->orderByDesc('start_date')
                ->get(['id', 'name as financial_year', 'start_date', 'end_date', 'is_closed']),
        ], 'Company profile retrieved successfully');
    }

    /**
     * Update an existing company's editable profile fields.
     */
    public function updateCompany(Request $request, CompanySetupService $setupService, int $company): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            return $this->sendError('Unauthenticated', [], 401);
        }

        $companyRow = Company::where('status', 'active')->find($company);
        if (!$companyRow) {
            return $this->sendError('Company not found.', [], 404);
        }

        if (!$setupService->canManageCompany($user->id, $company)) {
            return $this->sendError('Unauthorized to update this company.', [], 403);
        }

        $validator = Validator::make($request->all(), [
            'legal_name' => 'sometimes|required|string|max:191',
            'trade_name' => 'nullable|string|max:191',
            'state_code' => 'nullable|string|max:20',
            'gstin' => 'nullable|string|max:32',
            'tax_number' => 'nullable|string|max:32',
            'pan' => 'nullable|string|max:20',
            'phone' => 'nullable|string|max:40',
            'email' => 'nullable|email|max:191',
            'address' => 'nullable|string|max:500',
            'city' => 'nullable|string|max:100',
            'state' => 'nullable|string|max:100',
            'pincode' => 'nullable|string|max:20',
            'industry' => 'nullable|string|max:64',
            'subtype' => 'nullable|string|max:64',
        ]);
        if ($validator->fails()) {
            return $this->sendError('Validation failed', $validator->errors(), 422);
        }

        $data = $validator->validated();
        $directCols = ['legal_name', 'trade_name', 'state_code', 'gstin', 'tax_number', 'pan', 'phone', 'email', 'address', 'city', 'state', 'pincode'];
        foreach ($directCols as $col) {
            if (array_key_exists($col, $data) && Schema::hasColumn('companies', $col)) {
                $companyRow->{$col} = $data[$col];
            }
        }
        $companyRow->save();

        if (array_key_exists('industry', $data) && Schema::hasTable('company_industry_settings')) {
            DB::table('company_industry_settings')->updateOrInsert(
                ['company_id' => $companyRow->id],
                array_filter([
                    'profile_key' => $data['industry'],
                    'subtype' => $data['subtype'] ?? null,
                    'updated_at' => now(),
                ], fn ($v) => $v !== null)
            );
        }

        return $this->showCompany($request, $company);
    }

    /**
     * Return selectable industries, tax statuses, states, and currency options for mobile company creation.
     */
    public function companyCreationOptions(Request $request, CompanySetupService $setupService): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            return $this->sendError('Unauthenticated', [], 401);
        }
        $options = $setupService->creationOptions($user->id);
        return $this->sendResponse($options, 'Company creation options retrieved');
    }

    /**
     * Create a brand new company directly from mobile or REST API.
     * Provisions default branch, financial year, chart of accounts, document series,
     * industry capabilities, and links creator as admin/owner immediately.
     */
    public function createCompany(Request $request, CompanySetupService $setupService): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            return $this->sendError('Unauthenticated', [], 401);
        }

        try {
            $created = $setupService->createFromInput($user->id, $request->all(), $request->file('logo'));
            return $this->sendResponse($created, 'Company created successfully. Ready for immediate use.', 201);
        } catch (\Illuminate\Validation\ValidationException $e) {
            return $this->sendError('Validation failed', $e->errors(), 422);
        } catch (\Illuminate\Auth\Access\AuthorizationException $e) {
            return $this->sendError($e->getMessage(), [], 403);
        } catch (\Throwable $e) {
            return $this->sendError('Failed to create company: ' . $e->getMessage(), [], 500);
        }
    }

    /**
     * List active branches (with linked warehouses & main indicator) for a company.
     */
    public function listBranches(Request $request, int $company): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            return $this->sendError('Unauthenticated', [], 401);
        }

        $companyId = $company;
        $companyRow = Company::where('status', 'active')->find($companyId);
        if (!$companyRow) {
            return $this->sendError('Company not found.', [], 404);
        }

        $isSuperAdmin = StaffIdentityResolver::isSuperAdmin($user);
        $hasAccess = $isSuperAdmin || DB::table('company_user')
            ->where('company_id', $companyId)
            ->where('user_id', $user->id)
            ->exists();
        if (!$hasAccess) {
            return $this->sendError('Unauthorized for this company.', [], 403);
        }

        $branches = $this->enrichedCompanyBranches($companyId);

        return $this->sendResponse($branches, 'Branches retrieved successfully');
    }

    /**
     * Return full webapp-parity company setup metadata (company details, main branch, branches + warehouses, fiscal years, branch types).
     */
    public function setupSummary(Request $request, CompanySetupService $setupService, int $company): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            return $this->sendError('Unauthenticated', [], 401);
        }

        $companyRow = Company::where('status', 'active')->find($company);
        if (!$companyRow) {
            return $this->sendError('Company not found.', [], 404);
        }

        $isSuperAdmin = StaffIdentityResolver::isSuperAdmin($user);
        $hasAccess = $isSuperAdmin || DB::table('company_user')
            ->where('company_id', $company)
            ->where('user_id', $user->id)
            ->exists();
        if (!$hasAccess) {
            return $this->sendError('Unauthorized for this company.', [], 403);
        }

        $branches = $this->enrichedCompanyBranches($company);
        $mainBranch = collect($branches)->firstWhere('is_main', true) ?? ($branches[0] ?? null);
        $fiscalYears = DB::table('fiscal_years')
            ->where('company_id', $company)
            ->orderByDesc('start_date')
            ->get(['id', 'name', 'start_date', 'end_date', 'status', 'is_closed']);

        return $this->sendResponse([
            'company' => $companyRow->only(['id', 'code', 'legal_name', 'trade_name', 'state_code', 'address', 'phone', 'email']),
            'main_branch_id' => $mainBranch ? (int) $mainBranch['id'] : null,
            'branches' => $branches,
            'fiscal_years' => $fiscalYears,
            'branch_types' => [
                ['code' => 'branch', 'label' => 'Branch Office'],
                ['code' => 'depot', 'label' => 'Depot / Distribution Hub'],
                ['code' => 'plant', 'label' => 'Plant / Production Unit'],
                ['code' => 'retail_outlet', 'label' => 'Retail Outlet / Counter'],
                ['code' => 'warehouse', 'label' => 'Warehouse / Godown'],
                ['code' => 'main', 'label' => 'Main / Head Office'],
            ],
            'can_manage' => $setupService->canManageCompany($user->id, $company),
        ], 'Company setup summary retrieved');
    }

    /**
     * Create a new operational branch (with document series seeding, admin access, & optional linked warehouse)
     * directly from mobile or REST API with full webapp setup parity.
     */
    public function createBranch(Request $request, CompanySetupService $setupService, ?int $company = null): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            return $this->sendError('Unauthenticated', [], 401);
        }

        $companyId = $company
            ?? ($request->input('company_id') ? (int) $request->input('company_id') : null)
            ?? ($request->header('X-Company-ID') ? (int) $request->header('X-Company-ID') : null);

        $input = $request->all();
        if (!array_key_exists('create_warehouse', $input)) {
            $input['create_warehouse'] = true;
        }
        if (!array_key_exists('grant_all_admins', $input)) {
            $input['grant_all_admins'] = true;
        }

        try {
            $branch = $setupService->branch($user->id, $companyId, $input);
            $warehouse = DB::table('warehouses')
                ->where('company_id', $branch->company_id)
                ->where('branch_id', $branch->id)
                ->where('is_active', true)
                ->first();
            $seededYears = (int) DB::table('fiscal_years')
                ->where('company_id', $branch->company_id)
                ->where('is_closed', false)
                ->count();

            return $this->sendResponse([
                'company_id' => (int) $branch->company_id,
                'branch' => $branch->only(['id', 'company_id', 'code', 'name', 'branch_type', 'address', 'phone', 'email', 'is_active']),
                'warehouse' => $warehouse,
                'document_series_seeded_years' => $seededYears,
                'branches' => $this->enrichedCompanyBranches((int) $branch->company_id),
            ], 'Branch created successfully and ready for immediate use.', 201);
        } catch (\Illuminate\Validation\ValidationException $e) {
            return $this->sendError('Validation failed', $e->errors(), 422);
        } catch (\Illuminate\Auth\Access\AuthorizationException $e) {
            return $this->sendError($e->getMessage(), [], 403);
        } catch (\Throwable $e) {
            return $this->sendError('Failed to create branch: ' . $e->getMessage(), [], 500);
        }
    }

    /**
     * Update an existing branch's details or type.
     */
    public function updateBranch(Request $request, CompanySetupService $setupService, int $company, int $branch): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            return $this->sendError('Unauthenticated', [], 401);
        }

        try {
            $updated = $setupService->updateBranch($user->id, $company, $branch, $request->all());
            return $this->sendResponse([
                'company_id' => (int) $updated->company_id,
                'branch' => $updated->only(['id', 'company_id', 'code', 'name', 'branch_type', 'address', 'phone', 'email', 'is_active']),
                'branches' => $this->enrichedCompanyBranches((int) $updated->company_id),
            ], 'Branch updated successfully.');
        } catch (\Illuminate\Validation\ValidationException $e) {
            return $this->sendError('Validation failed', $e->errors(), 422);
        } catch (\Illuminate\Auth\Access\AuthorizationException $e) {
            return $this->sendError($e->getMessage(), [], 403);
        } catch (\Throwable $e) {
            return $this->sendError('Failed to update branch: ' . $e->getMessage(), [], 500);
        }
    }

    /**
     * Create an operational warehouse / godown under a branch for full webapp setup parity.
     */
    public function createWarehouse(Request $request, CompanySetupService $setupService, int $company): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            return $this->sendError('Unauthenticated', [], 401);
        }

        try {
            $input = $request->all();
            if (empty($input['branch_id']) && $request->header('X-Branch-ID')) {
                $input['branch_id'] = (int) $request->header('X-Branch-ID');
            }
            $warehouse = $setupService->location($user->id, $company, $input);
            return $this->sendResponse([
                'company_id' => (int) $warehouse->company_id,
                'warehouse' => [
                    'id' => (int) $warehouse->id,
                    'company_id' => (int) $warehouse->company_id,
                    'branch_id' => (int) $warehouse->branch_id,
                    'is_shared' => (bool) ($warehouse->is_shared ?? false),
                    'shared_branch_ids' => $warehouse->sharedBranchIds(),
                    'name' => $warehouse->name,
                    'address' => $warehouse->address,
                    'phone' => $warehouse->phone,
                    'email' => $warehouse->email,
                    'is_active' => (bool) $warehouse->is_active,
                ],
            ], 'Warehouse created successfully.', 201);
        } catch (\Illuminate\Validation\ValidationException $e) {
            return $this->sendError('Validation failed', $e->errors(), 422);
        } catch (\Illuminate\Auth\Access\AuthorizationException $e) {
            return $this->sendError($e->getMessage(), [], 403);
        } catch (\Throwable $e) {
            return $this->sendError('Failed to create warehouse: ' . $e->getMessage(), [], 500);
        }
    }

    /**
     * Update warehouse settings or share/common multi-branch access.
     */
    public function updateWarehouse(Request $request, CompanySetupService $setupService, int $company, int $warehouse): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            return $this->sendError('Unauthenticated', [], 401);
        }

        try {
            $updated = $setupService->updateWarehouse($user->id, $company, $warehouse, $request->all());
            return $this->sendResponse([
                'company_id' => (int) $updated->company_id,
                'warehouse' => [
                    'id' => (int) $updated->id,
                    'company_id' => (int) $updated->company_id,
                    'branch_id' => (int) $updated->branch_id,
                    'is_shared' => (bool) ($updated->is_shared ?? false),
                    'shared_branch_ids' => $updated->sharedBranchIds(),
                    'name' => $updated->name,
                    'address' => $updated->address,
                    'phone' => $updated->phone,
                    'email' => $updated->email,
                    'is_active' => (bool) $updated->is_active,
                ],
            ], 'Warehouse updated successfully.');
        } catch (\Illuminate\Validation\ValidationException $e) {
            return $this->sendError('Validation failed', $e->errors(), 422);
        } catch (\Illuminate\Auth\Access\AuthorizationException $e) {
            return $this->sendError($e->getMessage(), [], 403);
        } catch (\Throwable $e) {
            return $this->sendError('Failed to update warehouse: ' . $e->getMessage(), [], 500);
        }
    }

    private function enrichedCompanyBranches(int $companyId): array
    {
        $branches = DB::table('company_branches')
            ->where('company_id', $companyId)
            ->where('is_active', true)
            ->orderByRaw("CASE WHEN branch_type = 'main' THEN 0 ELSE 1 END")
            ->orderBy('id')
            ->get(['id', 'company_id', 'code', 'name', 'branch_type', 'address', 'phone', 'email', 'is_active']);

        $warehouses = \App\Models\Warehouse::withoutGlobalScope('request_company')
            ->where('company_id', $companyId)
            ->where('is_active', true)
            ->orderBy('id')
            ->get();

        $out = [];
        foreach ($branches as $idx => $b) {
            $bWarehouses = $warehouses
                ->filter(fn ($w) => $w->isAccessibleInBranch((int) $b->id))
                ->map(fn ($w) => [
                    'id' => (int) $w->id,
                    'branch_id' => (int) $w->branch_id,
                    'is_shared' => (bool) ($w->is_shared ?? false),
                    'shared_branch_ids' => $w->sharedBranchIds(),
                    'name' => $w->name,
                    'address' => $w->address,
                    'phone' => $w->phone,
                    'email' => $w->email,
                ])
                ->values()
                ->all();
            $out[] = [
                'id' => (int) $b->id,
                'company_id' => (int) $b->company_id,
                'code' => $b->code,
                'name' => $b->name,
                'branch_type' => $b->branch_type ?: ($idx === 0 ? 'main' : 'branch'),
                'is_main' => ($b->branch_type === 'main') || ($idx === 0 && !$branches->contains('branch_type', 'main')),
                'address' => $b->address,
                'phone' => $b->phone,
                'email' => $b->email,
                'is_active' => (bool) $b->is_active,
                'warehouses_count' => count($bWarehouses),
                'warehouses' => $bWarehouses,
            ];
        }
        return $out;
    }
}

