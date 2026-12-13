<?php

namespace App\Services\Platform;

use App\Models\Company;
use App\Models\User;
use App\Models\Warehouse;
use App\Services\Industry\IndustryCatalog;
use App\Services\Industry\IndustryProfileService;
use App\Services\Tax\Gstin;
use App\Support\StaffIdentityResolver;
use Carbon\CarbonImmutable;
use Illuminate\Auth\Access\AuthorizationException;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Facades\Validator;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;

class CompanySetupService
{
    public function choices(int $actor): array
    {
        $result = [];
        foreach (Company::whereIn('id', DB::table('company_user')->where('user_id', $actor)->select('company_id'))->where('status', 'active')->get() as $company) {
            app(CompanyContextResolver::class)->authorizedCompany($actor, $company->id);
            $result[] = $company->only(['id', 'code', 'legal_name']) + [
                'branches' => $company->branches()->where('is_active', true)->whereIn('id', DB::table('company_user_branches')
                    ->where('company_id', $company->id)->where('user_id', $actor)->select('branch_id'))->get(['id', 'name'])->toArray(),
                'years' => $company->fiscalYears()->get(['id', 'name', 'status'])->toArray(),
            ];
        }
        return $result;
    }

    public function company(int $actor, ?int $id): Company
    {
        $resolver = app(CompanyContextResolver::class);
        $company = $resolver->authorizedCompany($actor, $id);
        if (!$resolver->canManageFinancialYears($actor, $company->id)) {
            throw new AuthorizationException('Company administrator required for setup.');
        }
        return $company;
    }

    public function update(int $actor, ?int $id, array $input): Company
    {
        $company = $this->company($actor, $id);
        $data = Validator::make($input, [
            'legal_name' => 'required|string|max:255', 'trade_name' => 'nullable|string|max:255',
            'state_code' => 'required|string|max:20', 'base_currency_id' => 'required|integer|exists:currencies,id',
            'print_format' => 'required|in:a4,thermal,dot_matrix',
        ])->validate();
        return DB::transaction(function () use ($company, $actor, $data) {
            $company = Company::whereKey($company->id)->lockForUpdate()->firstOrFail();
            $before = $company->only(['legal_name', 'trade_name', 'state_code', 'base_currency_id']);
            $settings = $company->settings_json ?? [];
            $settings['print_format'] = $data['print_format'];
            $company->fill(array_diff_key($data, ['print_format' => true]));
            $company->settings_json = $settings;
            $company->save();
            $this->audit($company->id, $actor, 'company_setup', $before, $data);
            return $company;
        });
    }

    public function location(int $actor, ?int $id, array $input): Warehouse
    {
        $company = $this->company($actor, $id);
        $data = Validator::make($input, [
            'branch_id' => 'required|integer|min:1',
            'name' => 'required|string|max:255',
            'address' => 'required|string|max:1000',
            'phone' => 'nullable|string|max:50',
            'email' => 'nullable|email|max:255',
            'is_shared' => 'nullable|boolean',
            'branch_ids' => 'nullable|array',
            'branch_ids.*' => 'integer|min:1',
        ])->validate();
        $isShared = filter_var($data['is_shared'] ?? false, FILTER_VALIDATE_BOOLEAN);
        $sharedBranchIds = array_values(array_unique(array_map('intval', $data['branch_ids'] ?? [])));

        return DB::transaction(function () use ($company, $actor, $data, $isShared, $sharedBranchIds) {
            Company::whereKey($company->id)->lockForUpdate()->firstOrFail();
            $branch = $company->branches()->where('is_active', true)->whereKey($data['branch_id'])
                ->whereIn('id', DB::table('company_user_branches')->where('company_id', $company->id)->where('user_id', $actor)->select('branch_id'))->firstOrFail();
            $existing = Warehouse::where('company_id', $company->id)->where('branch_id', $branch->id)->where('name', $data['name'])->first();
            if ($existing) {
                foreach (['address', 'phone', 'email'] as $field) {
                    if (($existing->$field ?? null) !== ($data[$field] ?? null)) {
                        throw ValidationException::withMessages(['name' => 'This warehouse name already has different details.']);
                    }
                }
                if (Schema::hasColumn('warehouses', 'is_shared')) {
                    $existing->is_shared = $isShared;
                    $existing->save();
                }
                $this->syncWarehouseBranches($existing, $company->id, $isShared ? $sharedBranchIds : []);
                return $existing;
            }
            $attributes = [
                'branch_id' => $data['branch_id'],
                'name' => $data['name'],
                'address' => $data['address'],
                'phone' => $data['phone'] ?? null,
                'email' => $data['email'] ?? null,
                'company_id' => $company->id,
                'is_active' => true,
            ];
            if (Schema::hasColumn('warehouses', 'is_shared')) {
                $attributes['is_shared'] = $isShared;
            }
            $warehouse = Warehouse::forceCreate($attributes);
            $this->syncWarehouseBranches($warehouse, $company->id, $isShared ? $sharedBranchIds : []);
            $this->audit($company->id, $actor, 'warehouse_setup', [], [
                'warehouse_id' => $warehouse->id,
                'branch_id' => $branch->id,
                'name' => $warehouse->name,
                'is_shared' => $isShared,
                'branch_ids' => $sharedBranchIds,
            ]);
            return $warehouse;
        });
    }

    public function updateWarehouse(int $actor, ?int $id, int $warehouseId, array $input): Warehouse
    {
        $company = $this->company($actor, $id);
        $data = Validator::make($input, [
            'branch_id' => 'sometimes|required|integer|min:1',
            'name' => 'sometimes|required|string|max:255',
            'address' => 'sometimes|required|string|max:1000',
            'phone' => 'sometimes|nullable|string|max:50',
            'email' => 'sometimes|nullable|email|max:255',
            'is_shared' => 'sometimes|boolean',
            'branch_ids' => 'nullable|array',
            'branch_ids.*' => 'integer|min:1',
        ])->validate();

        return DB::transaction(function () use ($company, $actor, $warehouseId, $data) {
            Company::whereKey($company->id)->lockForUpdate()->firstOrFail();
            $warehouse = Warehouse::withoutGlobalScope('request_company')
                ->where('company_id', $company->id)
                ->whereKey($warehouseId)
                ->firstOrFail();

            if (!empty($data['branch_id'])) {
                $company->branches()->where('is_active', true)->whereKey($data['branch_id'])->firstOrFail();
            }

            $before = $warehouse->only(['branch_id', 'name', 'phone', 'email', 'address', 'is_shared']);
            $fillable = array_intersect_key($data, array_flip(['branch_id', 'name', 'phone', 'email', 'address']));
            $warehouse->fill($fillable);

            $isShared = array_key_exists('is_shared', $data)
                ? filter_var($data['is_shared'], FILTER_VALIDATE_BOOLEAN)
                : (bool) ($warehouse->is_shared ?? false);

            if (Schema::hasColumn('warehouses', 'is_shared')) {
                $warehouse->is_shared = $isShared;
            }
            $warehouse->save();

            $sharedBranchIds = $isShared
                ? array_values(array_unique(array_map('intval', $data['branch_ids'] ?? [])))
                : [];
            $this->syncWarehouseBranches($warehouse, $company->id, $sharedBranchIds);
            $this->audit($company->id, $actor, 'warehouse_update', $before, [
                'warehouse_id' => $warehouse->id,
                'branch_id' => $warehouse->branch_id,
                'name' => $warehouse->name,
                'is_shared' => $isShared,
                'branch_ids' => $sharedBranchIds,
            ]);

            return $warehouse;
        });
    }

    public function syncWarehouseBranches(Warehouse $warehouse, int $companyId, array $branchIds): void
    {
        if (!Schema::hasTable('branch_warehouse')) {
            return;
        }
        DB::table('branch_warehouse')->where('warehouse_id', $warehouse->id)->delete();
        if (empty($branchIds)) {
            return;
        }
        $validIds = DB::table('company_branches')
            ->where('company_id', $companyId)
            ->whereIn('id', $branchIds)
            ->pluck('id')
            ->map(fn ($id) => (int) $id)
            ->all();

        $rows = [];
        foreach (array_unique($validIds) as $branchId) {
            $rows[] = [
                'company_id' => $companyId,
                'branch_id' => $branchId,
                'warehouse_id' => $warehouse->id,
                'created_at' => now(),
                'updated_at' => now(),
            ];
        }
        if (!empty($rows)) {
            DB::table('branch_warehouse')->insert($rows);
        }
    }

    public function branch(int $actor, ?int $id, array $input): \App\Models\CompanyBranch
    {
        $company = $this->company($actor, $id);
        $rawCode = strtoupper(trim((string) ($input['code'] ?? '')));
        if ($rawCode === '' && !empty($input['name'])) {
            $slug = strtoupper(preg_replace('/[^A-Z0-9]+/', '_', strtoupper(trim((string) $input['name']))) ?? '');
            $rawCode = substr(trim($slug, '_'), 0, 20) ?: ('BR_' . random_int(100, 999));
        }

        $input['code'] = $rawCode;
        $data = Validator::make($input, [
            'code' => 'required|string|max:50|regex:/^[A-Z0-9_-]+$/',
            'name' => 'required|string|max:255',
            'branch_type' => 'nullable|string|in:main,branch,depot,plant,retail_outlet,warehouse',
            'parent_branch_id' => 'nullable|integer|min:1',
            'address' => 'nullable|string|max:1000',
            'phone' => 'nullable|string|max:50',
            'email' => 'nullable|email|max:255',
            'create_warehouse' => 'nullable|boolean',
            'warehouse_name' => 'nullable|string|max:255',
            'warehouse_address' => 'nullable|string|max:1000',
            'warehouse_phone' => 'nullable|string|max:50',
            'warehouse_email' => 'nullable|email|max:255',
            'grant_all_admins' => 'nullable|boolean',
        ])->validate();

        return DB::transaction(function () use ($company, $actor, $data) {
            Company::whereKey($company->id)->lockForUpdate()->firstOrFail();
            $branch = $company->branches()->where('code', $data['code'])->first();
            if ($branch && $branch->name !== $data['name']) {
                throw ValidationException::withMessages(['code' => 'Branch code already has different details.']);
            }
            $branchType = $data['branch_type'] ?? 'branch';
            if (!$branch) {
                $branchCreate = [
                    'code' => $data['code'],
                    'name' => $data['name'],
                    'address' => $data['address'] ?? null,
                    'phone' => $data['phone'] ?? null,
                    'email' => $data['email'] ?? null,
                    'branch_type' => $branchType,
                    'is_active' => true,
                ];
                if (!empty($data['parent_branch_id']) && Schema::hasColumn('company_branches', 'parent_branch_id')) {
                    $branchCreate['parent_branch_id'] = (int) $data['parent_branch_id'];
                }
                $branch = $company->branches()->create($branchCreate);
                $this->audit($company->id, $actor, 'branch_setup', [], [
                    'branch_id' => $branch->id,
                    'code' => $branch->code,
                    'name' => $branch->name,
                    'branch_type' => $branchType,
                    'parent_branch_id' => $data['parent_branch_id'] ?? null,
                ]);
                // A new branch numbers its documents from the start, not through automatic fallback series.
                foreach (DB::table('fiscal_years')->where('company_id', $company->id)->where('is_closed', false)->pluck('id') as $yearId) {
                    \Database\Seeders\OptechMasterSeeder::seedSeries($company->id, $branch->id, (int) $yearId);
                }
            }
            DB::table('company_user_branches')->updateOrInsert(['company_id' => $company->id, 'user_id' => $actor, 'branch_id' => $branch->id]);

            if ($data['grant_all_admins'] ?? true) {
                $adminUserIds = DB::table('company_user')
                    ->join('users', 'company_user.user_id', '=', 'users.id')
                    ->where('company_user.company_id', $company->id)
                    ->where(fn ($q) => $q->whereIn('company_user.role_id_override', [1, 2])->orWhereIn('users.role_id', [1, 2]))
                    ->pluck('users.id');
                foreach ($adminUserIds as $adminId) {
                    DB::table('company_user_branches')->updateOrInsert([
                        'company_id' => $company->id,
                        'user_id' => (int) $adminId,
                        'branch_id' => $branch->id,
                    ]);
                }
            }

            $shouldCreateWarehouse = array_key_exists('create_warehouse', $data)
                ? filter_var($data['create_warehouse'], FILTER_VALIDATE_BOOLEAN)
                : true;

            if ($shouldCreateWarehouse && !Warehouse::where('company_id', $company->id)->where('branch_id', $branch->id)->exists()) {
                $warehouse = Warehouse::createBranchDefault($company->id, $branch->id, [
                    'name' => trim((string) ($data['warehouse_name'] ?? '')),
                    'address' => trim((string) ($data['warehouse_address'] ?? '')) ?: ($data['address'] ?? ''),
                    'phone' => trim((string) ($data['warehouse_phone'] ?? '')) ?: ($data['phone'] ?? ''),
                    'email' => trim((string) ($data['warehouse_email'] ?? '')) ?: ($data['email'] ?? ''),
                    'is_shared' => $data['warehouse_is_shared'] ?? false,
                ]);
                $this->audit($company->id, $actor, 'warehouse_setup', [], ['warehouse_id' => $warehouse->id, 'branch_id' => $branch->id, 'name' => $warehouse->name]);
            }

            return $branch;
        });
    }

    public function updateBranch(int $actor, ?int $id, int $branchId, array $input): \App\Models\CompanyBranch
    {
        $company = $this->company($actor, $id);
        $data = Validator::make($input, [
            'name' => 'sometimes|required|string|max:255',
            'code' => [
                'sometimes',
                'nullable',
                'string',
                'max:50',
                'regex:/^[A-Za-z0-9_-]+$/',
                \Illuminate\Validation\Rule::unique('company_branches', 'code')
                    ->where('company_id', $company->id)
                    ->ignore($branchId),
            ],
            'branch_type' => 'sometimes|nullable|string|in:main,branch,depot,plant,retail_outlet,warehouse',
            'address' => 'sometimes|nullable|string|max:1000',
            'phone' => 'sometimes|nullable|string|max:50',
            'email' => 'sometimes|nullable|email|max:255',
            'is_active' => 'sometimes|boolean',
        ])->validate();

        if (array_key_exists('code', $data)) {
            $normCode = strtoupper(trim((string) $data['code']));
            if ($normCode !== '') {
                $data['code'] = $normCode;
            } else {
                unset($data['code']);
            }
        }

        return DB::transaction(function () use ($company, $actor, $branchId, $data) {
            Company::whereKey($company->id)->lockForUpdate()->firstOrFail();
            $branch = $company->branches()->whereKey($branchId)->firstOrFail();
            $before = $branch->only(['code', 'name', 'branch_type', 'address', 'phone', 'email', 'is_active']);
            $branch->fill($data);
            $branch->save();
            $this->audit($company->id, $actor, 'branch_update', $before, $branch->only(['code', 'name', 'branch_type', 'address', 'phone', 'email', 'is_active']));
            return $branch;
        });
    }

    private function audit(int $company, int $actor, string $action, array $before, array $after): void
    {
        if (!Schema::hasTable('company_setup_audits')) {
            return;
        }
        DB::table('company_setup_audits')->insert(['company_id' => $company, 'actor_id' => $actor,
            'action' => $action, 'before_json' => json_encode($before, JSON_THROW_ON_ERROR),
            'after_json' => json_encode($after, JSON_THROW_ON_ERROR), 'created_at' => now()]);
    }

    public function canCreateCompanies(int $actor): bool
    {
        return (bool) app(CompanyDirectoryService::class)->isInstallationAdmin($actor);
    }

    public function canManageCompany(int $actor, int $companyId): bool
    {
        return app(CompanyContextResolver::class)->canManageFinancialYears($actor, $companyId);
    }

    public function creationOptions(): array
    {
        $timezone = config('app.timezone', 'Asia/Kolkata') ?: 'Asia/Kolkata';
        $fyStart = $this->defaultFyStart($timezone);
        $fyEnd = CarbonImmutable::parse($fyStart)->addYear()->subDay()->toDateString();

        $industryProfiles = [];
        foreach (CapabilityCatalog::PROFILES as $key => $profile) {
            $subtypes = [];
            foreach (IndustryCatalog::SUBTYPES[$key] ?? [] as $subKey => $caps) {
                $subtypes[] = [
                    'key' => $subKey,
                    'value' => $subKey,
                    'label' => IndustryCatalog::subtypeLabel($subKey),
                ];
            }
            $industryProfiles[] = [
                'key' => $key,
                'value' => $key,
                'label' => $profile[0],
                'subtypes' => $subtypes,
            ];
        }

        $states = [];
        foreach (array_diff_key(Gstin::$states, ['97' => 1]) as $code => $name) {
            $states[] = [
                'code' => (string) $code,
                'value' => (string) $code,
                'name' => $name,
                'label' => "{$code} - {$name}",
            ];
        }

        $currencies = [];
        if (Schema::hasTable('currencies')) {
            $cols = ['id', 'code', 'name'];
            if (Schema::hasColumn('currencies', 'symbol')) {
                $cols[] = 'symbol';
            }
            foreach (DB::table('currencies')->orderBy('code')->get($cols) as $cur) {
                $symbol = $cur->symbol ?? ($cur->code === 'INR' ? '₹' : $cur->code);
                $currencies[] = [
                    'id' => (int) $cur->id,
                    'value' => (int) $cur->id,
                    'code' => (string) $cur->code,
                    'name' => (string) $cur->name,
                    'symbol' => (string) $symbol,
                    'label' => "{$cur->code} - {$cur->name}",
                ];
            }
        }

        return [
            'industry_profiles' => $industryProfiles,
            'tax_registration_statuses' => [
                ['key' => 'regular', 'value' => 'regular', 'label' => 'Regular (GST Registered)'],
                ['key' => 'composition', 'value' => 'composition', 'label' => 'Composition Scheme'],
                ['key' => 'unregistered', 'value' => 'unregistered', 'label' => 'Unregistered / Exempt'],
            ],
            'states' => $states,
            'currencies' => $currencies,
            'default_currency_id' => $this->defaultCurrencyId(),
            'defaults' => [
                'timezone' => $timezone,
                'fy_start_date' => $fyStart,
                'fy_end_date' => $fyEnd,
            ],
        ];
    }

    /**
     * Provision a complete new company from mobile or API input via CompanyDirectoryService,
     * ensuring default branch, fiscal year, chart of accounts, document series, capabilities,
     * and creator membership are ready immediately.
     */
    public function createFromInput(int $actor, array $input, ?UploadedFile $logo = null): array
    {
        if (!$this->canCreateCompanies($actor)) {
            throw new AuthorizationException('Owner, SuperAdmin, or Admin privileges are required to create a company.');
        }

        $timezone = trim((string) ($input['timezone'] ?? config('app.timezone', 'Asia/Kolkata') ?: 'Asia/Kolkata'));
        if (!in_array($timezone, timezone_identifiers_list(), true)) {
            $timezone = 'Asia/Kolkata';
        }

        $legalName = trim((string) ($input['legal_name'] ?? $input['name'] ?? ''));
        $tradeName = trim((string) ($input['trade_name'] ?? $input['name'] ?? $legalName));
        $gstinRaw = trim((string) ($input['gstin'] ?? ''));
        $gstin = $gstinRaw !== '' ? strtoupper($gstinRaw) : null;
        $taxStatusInput = $input['tax_registration_status'] ?? $input['registration_type'] ?? null;
        $taxStatus = $this->normalizeTaxRegistrationStatus($taxStatusInput, $gstin);
        $stateCode = $this->resolveStateCode(
            $input['state_code'] ?? null,
            $input['state_name'] ?? null,
            $gstin
        );
        [$industry, $subtype] = $this->resolveIndustryAndSubtype(
            $input['industry_profile'] ?? $input['industry'] ?? null,
            $input['business_type'] ?? null,
            $input['subtype'] ?? null
        );

        $fyStart = trim((string) ($input['fy_start_date'] ?? $input['fy_start'] ?? '')) ?: $this->defaultFyStart($timezone);
        $fyEnd = trim((string) ($input['fy_end_date'] ?? $input['fy_end'] ?? ''));
        if ($fyEnd === '' && preg_match('/^\d{4}-\d{2}-\d{2}$/', $fyStart)) {
            $fyEnd = CarbonImmutable::parse($fyStart)->addYear()->subDay()->toDateString();
        }

        $currencyId = $input['currency_id'] ?? $input['base_currency_id'] ?? $this->defaultCurrencyId();
        $currencyId = ($currencyId !== null && $currencyId !== '') ? (int) $currencyId : null;
        $postalCode = trim((string) ($input['pincode'] ?? $input['postal_code'] ?? ''));
        $address = trim((string) ($input['address'] ?? ''));
        $city = trim((string) ($input['city'] ?? ''));
        $phone = trim((string) ($input['phone'] ?? ''));
        $email = trim((string) ($input['email'] ?? ''));
        $website = trim((string) ($input['website'] ?? ''));
        $pan = trim((string) ($input['pan'] ?? ''));
        $code = strtoupper(trim((string) ($input['code'] ?? '')));

        $validationPayload = [
            'name' => $legalName,
            'legal_name' => $legalName,
            'trade_name' => $tradeName !== '' ? $tradeName : null,
            'code' => $code !== '' ? $code : null,
            'industry' => $industry,
            'subtype' => $subtype,
            'state_code' => $stateCode,
            'postal_code' => $postalCode !== '' ? $postalCode : null,
            'phone' => $phone !== '' ? $phone : null,
            'email' => $email !== '' ? $email : null,
            'address' => $address !== '' ? $address : null,
            'city' => $city !== '' ? $city : null,
            'website' => $website !== '' ? $website : null,
            'pan' => $pan !== '' ? strtoupper($pan) : null,
            'base_currency_id' => $currencyId,
            'fy_start' => $fyStart,
            'fy_end' => $fyEnd,
            'timezone' => $timezone,
            'tax_registration_status' => $taxStatus,
            'gstin' => $gstin,
        ];

        $currencyRules = Schema::hasTable('currencies') ? 'nullable|integer|exists:currencies,id' : 'nullable|integer';
        $validStates = array_map('strval', array_keys(array_diff_key(Gstin::$states, ['97' => 1])));
        Validator::make($validationPayload, [
            'legal_name' => 'required|string|max:255',
            'trade_name' => 'nullable|string|max:255',
            'code' => 'nullable|string|max:50|regex:/^[A-Z0-9_-]+$/|unique:companies,code',
            'industry' => ['required', Rule::in(array_keys(IndustryCatalog::SUBTYPES))],
            'state_code' => ['nullable', Rule::in($validStates)],
            'postal_code' => 'nullable|regex:/^[0-9]{6}$/',
            'phone' => 'nullable|string|max:100',
            'email' => 'nullable|email|max:191',
            'address' => 'nullable|string|max:1000',
            'city' => 'nullable|string|max:100',
            'website' => 'nullable|string|max:191',
            'pan' => 'nullable|regex:/^[A-Za-z]{5}[0-9]{4}[A-Za-z]$/',
            'base_currency_id' => $currencyRules,
            'fy_start' => 'required|date_format:Y-m-d',
            'fy_end' => 'required|date_format:Y-m-d|after:fy_start',
            'tax_registration_status' => 'required|in:regular,composition,unregistered',
            'gstin' => 'nullable|string|max:15',
        ])->validate();

        if ($taxStatus === 'unregistered' && $gstin !== null) {
            throw ValidationException::withMessages(['gstin' => 'Leave GSTIN empty for an unregistered business, or choose Regular / Composition.']);
        }
        if (in_array($taxStatus, ['regular', 'composition'], true) && $gstin === null) {
            throw ValidationException::withMessages(['gstin' => 'Enter a valid 15-character GSTIN for Regular/Composition registration, or choose Unregistered.']);
        }
        if ($gstin !== null) {
            $gstin = Gstin::normalize($gstin);
            $validationPayload['gstin'] = $gstin;
            $validationPayload['state_code'] = substr($gstin, 0, 2);
            if ($validationPayload['pan'] && $validationPayload['pan'] !== substr($gstin, 2, 10)) {
                throw ValidationException::withMessages(['pan' => 'PAN must match characters 3–12 of the GSTIN.']);
            }
            if ($address === '') {
                throw ValidationException::withMessages(['address' => 'Enter the registered address for the GSTIN.']);
            }
        }

        $directoryPayload = [
            'company_group_id' => $input['company_group_id'] ?? null,
            'legal_name' => $validationPayload['legal_name'],
            'trade_name' => $validationPayload['trade_name'],
            'code' => $validationPayload['code'] ?? '',
            'industry' => $validationPayload['industry'],
            'subtype' => $validationPayload['subtype'],
            'state_code' => $validationPayload['state_code'],
            'base_currency_id' => $validationPayload['base_currency_id'],
            'timezone' => $validationPayload['timezone'],
            'fy_start' => $validationPayload['fy_start'],
            'fy_end' => $validationPayload['fy_end'],
            'address' => $validationPayload['address'],
            'city' => $validationPayload['city'],
            'postal_code' => $validationPayload['postal_code'],
            'phone' => $validationPayload['phone'],
            'email' => $validationPayload['email'],
            'website' => $validationPayload['website'],
            'pan' => $validationPayload['pan'],
            'gstin' => $validationPayload['gstin'],
        ];

        // GstSetupService requires a valid state_code to register an unregistered business row.
        if ($validationPayload['gstin'] !== null || ($taxStatus === 'unregistered' && $validationPayload['state_code'] !== null)) {
            $directoryPayload['registration_type'] = $taxStatus;
        }

        // CompanyDirectoryService enforces the installation-admin (Admin/Owner) check itself.
        $company = app(CompanyDirectoryService::class)->createCompany($actor, $directoryPayload, $logo);

        $branch = $company->branches()->orderByRaw("CASE WHEN code = 'MAIN' THEN 0 ELSE 1 END")->orderBy('id')->firstOrFail();
        $year = $company->fiscalYears()->orderByDesc('start_date')->firstOrFail();

        if (Schema::hasTable('document_series')
            && !DB::table('document_series')->where('company_id', $company->id)->where('branch_id', $branch->id)->where('financial_year_id', $year->id)->exists()) {
            \Database\Seeders\OptechMasterSeeder::seedSeries($company->id, (int) $branch->id, (int) $year->id);
        }

        $hasDefault = DB::table('company_user')->where('user_id', $actor)->where('is_default', true)->exists();
        $switchActive = filter_var($input['switch_active'] ?? $input['make_default'] ?? $input['set_default'] ?? false, FILTER_VALIDATE_BOOLEAN);
        if ($switchActive || !$hasDefault) {
            DB::transaction(function () use ($actor, $company) {
                DB::table('company_user')->where('user_id', $actor)->update(['is_default' => false]);
                DB::table('company_user')->where('user_id', $actor)->where('company_id', $company->id)->update(['is_default' => true]);
            });
        }

        return [
            'company' => $company->refresh(),
            'branch_id' => (int) $branch->id,
            'financial_year_id' => (int) $year->id,
        ];
    }

    public function updateFromInput(int $actor, int $companyId, array $input, ?UploadedFile $logo = null): array
    {
        $company = Company::where('status', 'active')->findOrFail($companyId);
        if (!$this->canManageCompany($actor, $company->id)) {
            throw new AuthorizationException('Company administrator required.');
        }

        $gstinRaw = array_key_exists('gstin', $input) ? trim((string) ($input['gstin'] ?? '')) : null;
        $gstin = $gstinRaw !== null ? ($gstinRaw !== '' ? strtoupper($gstinRaw) : null) : null;
        $taxInput = $input['tax_registration_status'] ?? $input['registration_type'] ?? null;
        $registrationType = $taxInput !== null
            ? $this->normalizeTaxRegistrationStatus($taxInput, $gstin)
            : ($gstin !== null && $gstin !== '' ? 'regular' : null);

        $stateCode = $this->resolveStateCode(
            $input['state_code'] ?? $company->state_code,
            $input['state_name'] ?? null,
            $gstin
        );

        $legalName = trim((string) ($input['legal_name'] ?? $input['name'] ?? $company->legal_name));
        $tradeName = array_key_exists('trade_name', $input) || array_key_exists('name', $input)
            ? trim((string) ($input['trade_name'] ?? $input['name'] ?? ''))
            : $company->trade_name;

        $merged = [
            'code' => strtoupper(trim((string) ($input['code'] ?? $company->code))) ?: $company->code,
            'company_group_id' => array_key_exists('company_group_id', $input) ? $input['company_group_id'] : $company->company_group_id,
            'legal_name' => $legalName,
            'trade_name' => $tradeName !== '' ? $tradeName : null,
            'state_code' => $stateCode,
            'base_currency_id' => $input['currency_id'] ?? $input['base_currency_id'] ?? $company->base_currency_id,
            'address' => array_key_exists('address', $input) ? $input['address'] : $company->address,
            'city' => array_key_exists('city', $input) ? $input['city'] : $company->city,
            'postal_code' => array_key_exists('pincode', $input) || array_key_exists('postal_code', $input)
                ? ($input['pincode'] ?? $input['postal_code'])
                : $company->postal_code,
            'phone' => array_key_exists('phone', $input) ? $input['phone'] : $company->phone,
            'email' => array_key_exists('email', $input) ? $input['email'] : $company->email,
            'website' => array_key_exists('website', $input) ? $input['website'] : $company->website,
            'pan' => array_key_exists('pan', $input) ? $input['pan'] : $company->pan,
        ];
        if ($gstinRaw !== null) {
            $merged['gstin'] = $gstin;
        }
        if ($registrationType !== null) {
            $merged['registration_type'] = $registrationType;
        }

        $updated = app(CompanyDirectoryService::class)->updateCompany($actor, $company->id, $merged, $logo);

        $branch = $updated->branches()->orderByRaw("CASE WHEN code = 'MAIN' THEN 0 ELSE 1 END")->orderBy('id')->firstOrFail();
        $year = $updated->fiscalYears()->orderByDesc('start_date')->firstOrFail();
        $context = new CompanyContext($updated->id, (int) $branch->id, (int) $year->id);

        if ((isset($input['industry_profile']) || isset($input['industry']) || isset($input['business_type']))
            && Schema::hasTable('company_industry_settings')) {
            [$industry, $subtype] = $this->resolveIndustryAndSubtype(
                $input['industry_profile'] ?? $input['industry'] ?? null,
                $input['business_type'] ?? null,
                $input['subtype'] ?? null
            );
            $current = app(IndustryProfileService::class)->settings($context);
            if ([$current['profile'], $current['subtype']] !== [$industry, $subtype]) {
                app(IndustryProfileService::class)->apply($industry, $subtype, $context, $actor);
            }
        }

        return [
            'company' => $updated->refresh(),
            'branch_id' => (int) $branch->id,
            'financial_year_id' => (int) $year->id,
        ];
    }

    public function resolveIndustryAndSubtype(?string $industryOrProfile, ?string $businessType, ?string $subtype = null): array
    {
        $aliases = [
            'water_can' => 'packaged_water',
            '20l_water' => 'packaged_water',
            'packaged_drinking_water' => 'packaged_water',
            'can_water' => 'packaged_water',
            'tanker' => 'bulk_water',
            'water_tanker' => 'bulk_water',
            'bulk_tanker' => 'bulk_water',
            'cafe' => 'cafe_bakery',
            'bakery' => 'cafe_bakery',
            'restaurant' => 'cafe_bakery',
            'retail' => 'general_trading',
            'general' => 'general_trading',
            'water' => 'water_logistics',
        ];

        $rawPrimary = strtolower(trim((string) ($industryOrProfile ?: $businessType ?: '')));
        $rawSubtype = strtolower(trim((string) ($subtype ?: '')));

        $profile = null;
        $resolvedSubtype = null;

        if ($rawPrimary !== '' && isset(IndustryCatalog::SUBTYPES[$rawPrimary])) {
            $profile = $rawPrimary;
        } elseif ($rawPrimary !== '' && isset($aliases[$rawPrimary])) {
            $profile = $aliases[$rawPrimary];
        } elseif ($rawPrimary !== '') {
            foreach (IndustryCatalog::SUBTYPES as $profKey => $subMap) {
                if (array_key_exists($rawPrimary, $subMap)) {
                    $profile = $profKey;
                    $resolvedSubtype = $rawPrimary;
                    break;
                }
            }
        }

        $profile ??= 'general_trading';
        $validSubtypes = IndustryCatalog::SUBTYPES[$profile];

        if ($rawSubtype !== '' && array_key_exists($rawSubtype, $validSubtypes)) {
            $resolvedSubtype = $rawSubtype;
        } elseif ($businessType && array_key_exists(strtolower(trim($businessType)), $validSubtypes)) {
            $resolvedSubtype = strtolower(trim($businessType));
        }

        $resolvedSubtype ??= array_key_first($validSubtypes);

        return [$profile, $resolvedSubtype];
    }

    public function resolveStateCode(?string $stateCode, ?string $stateName, ?string $gstin = null): ?string
    {
        if ($gstin !== null && strlen(trim($gstin)) >= 2) {
            $prefix = substr(strtoupper(trim($gstin)), 0, 2);
            if (isset(Gstin::$states[$prefix]) && $prefix !== '97') {
                return $prefix;
            }
        }

        $code = trim((string) ($stateCode ?? ''));
        if ($code !== '') {
            $padded = ctype_digit($code) && strlen($code) === 1 ? '0' . $code : $code;
            if (isset(Gstin::$states[$padded]) && $padded !== '97') {
                return $padded;
            }
            // Allow matching if a state name was accidentally placed in state_code
            foreach (Gstin::$states as $stCode => $stName) {
                if ($stCode !== '97' && strcasecmp($stName, $code) === 0) {
                    return (string) $stCode;
                }
            }
            return $code;
        }

        $name = trim((string) ($stateName ?? ''));
        if ($name !== '') {
            foreach (Gstin::$states as $stCode => $stName) {
                if ($stCode !== '97' && (strcasecmp($stName, $name) === 0 || stripos($stName, $name) !== false)) {
                    return (string) $stCode;
                }
            }
        }

        return null;
    }

    public function normalizeTaxRegistrationStatus(?string $status, ?string $gstin = null): string
    {
        $norm = strtolower(trim((string) ($status ?? '')));
        return match ($norm) {
            'regular', 'registered', 'gst', 'gst_registered' => 'regular',
            'composition', 'comp' => 'composition',
            'unregistered', 'none', 'exempt', 'not_registered' => 'unregistered',
            '' => ($gstin !== null && trim($gstin) !== '') ? 'regular' : 'unregistered',
            default => $norm,
        };
    }

    private function defaultCurrencyId(): ?int
    {
        if (Schema::hasTable('currencies')) {
            $inr = DB::table('currencies')->where('code', 'INR')->value('id')
                ?? DB::table('currencies')->orderBy('id')->value('id');
            if ($inr) {
                return (int) $inr;
            }
        }
        if (Schema::hasTable('general_settings')) {
            $gs = DB::table('general_settings')->latest()->value('currency');
            if ($gs) {
                return (int) $gs;
            }
        }
        return null;
    }

    private function defaultFyStart(string $timezone): string
    {
        $today = CarbonImmutable::now($timezone);
        $fyStart = $today->month >= 4 ? $today->setDate($today->year, 4, 1) : $today->setDate($today->year - 1, 4, 1);

        return $fyStart->toDateString();
    }
}
