<?php

namespace App\Http\Controllers;

use App\Exceptions\CompanyFinancialYearSetupRequired;
use App\Models\Company;
use App\Models\Warehouse;
use App\Services\Platform\CapabilityCatalog;
use App\Services\Platform\CapabilityService;
use App\Services\Platform\CompanyContext;
use App\Services\Platform\CompanyContextResolver;
use App\Services\Platform\CompanyDirectoryService;
use App\Services\Platform\CompanySetupService;
use App\Services\Platform\WorkspaceNavigation;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class WorkspaceController extends Controller
{
    public function companies(Request $request)
    {
        return response()->json(['data' => app(CompanySetupService::class)->choices($request->user()->id)]);
    }

    public function index(Request $request)
    {
        $context = $request->attributes->get(CompanyContext::class);
        $actor = $request->user()->id;
        $navigation = app(WorkspaceNavigation::class)->items($context, $actor);
        $directory = app(CompanyDirectoryService::class)->directory($actor);
        $insights = app(\App\Services\Platform\CompanyInsightService::class)->directoryInsights($directory);
        if ($request->is('api/*')) {
            return response()->json(['data' => $navigation, 'context' => $context, 'insights' => $insights]);
        }
        $data = ['context' => $context, 'company' => Company::with('group')->findOrFail($context->companyId),
            'navigation' => $navigation,
            'directory' => $directory,
            'insights' => $insights,
            'branches' => DB::table('company_branches')->where('company_id', $context->companyId)->where('is_active', true)
                ->whereIn('id', DB::table('company_user_branches')->where('company_id', $context->companyId)->where('user_id', $actor)->select('branch_id'))->get(['id', 'name']),
            'years' => DB::table('fiscal_years')->where('company_id', $context->companyId)->orderByDesc('start_date')->get(['id', 'name', 'status'])];
        return view('backend.workspace.home', $data);
    }

    public function select(Request $request)
    {
        $data = $request->validate(['company_id' => 'required|integer|min:1', 'branch_id' => 'nullable|integer|min:1', 'financial_year_id' => 'nullable|integer|min:1']);
        $resolver = app(CompanyContextResolver::class);
        $switching = (int) $request->session()->get('company_id') !== $data['company_id'];
        try {
            $context = $resolver->resolve($request->user()->id, $data['company_id'], $data['branch_id'] ?? null, $data['financial_year_id'] ?? null);
        } catch (CompanyFinancialYearSetupRequired $error) {
            if (!$resolver->canManageFinancialYears($request->user()->id, $error->companyId)) {
                return back()->withErrors(['company_id' => 'This company has no open financial year for today. Ask its administrator to set one up.']);
            }
            $request->session()->forget(['company_id', 'branch_id', 'financial_year_id']);
            $request->session()->put('company_id', $error->companyId);
            return redirect()->route('company.financial-years.setup', ['company_id' => $error->companyId]);
        }
        // Branch and year belong to one company: replace the whole tuple so nothing from the old company survives.
        $request->session()->forget(['company_id', 'branch_id', 'financial_year_id']);
        $request->session()->put(['company_id' => $context->companyId, 'branch_id' => $context->branchId, 'financial_year_id' => $context->financialYearId]);
        $company = Company::find($context->companyId);
        return redirect('/workspace')->with('status', $switching
            ? 'Switched to '.($company->trade_name ?: $company->legal_name).'.' : 'Active branch and financial year updated.');
    }

    public function setup(Request $request)
    {
        $userId = $request->user()->id;
        $setupService = app(CompanySetupService::class);
        $company = $setupService->company($userId, $this->companyId($request));
        $canManage = $setupService->canManageCompany($userId, $company->id);
        $branchesQuery = $company->branches()->where('is_active', true);
        if (!$canManage) {
            $branchesQuery->whereIn('id', DB::table('company_user_branches')
                ->where('company_id', $company->id)->where('user_id', $userId)->select('branch_id'));
        }
        $branches = $branchesQuery
            ->orderByRaw("CASE WHEN branch_type = 'main' OR code = 'MAIN' THEN 0 ELSE 1 END")
            ->orderBy('id')
            ->get(['id', 'code', 'name', 'branch_type', 'address', 'phone', 'email']);

        $userCompanyIds = DB::table('company_user')->where('user_id', $userId)->pluck('company_id');
        $userCompanies = Company::where('status', 'active')->whereIn('id', $userCompanyIds)
            ->orderBy('legal_name')->get(['id', 'code', 'legal_name', 'trade_name', 'industry']);
        $mainBranches = DB::table('company_branches')
            ->whereIn('company_id', $userCompanyIds)
            ->where('is_active', true)
            ->orderByRaw("CASE WHEN branch_type = 'main' OR code = 'MAIN' THEN 0 ELSE 1 END")
            ->orderBy('id')
            ->get(['id', 'company_id', 'code', 'name', 'branch_type'])
            ->groupBy('company_id')
            ->map(fn ($grp) => $grp->first())
            ->values();

        $warehouseCols = ['id', 'branch_id', 'name', 'phone', 'email', 'address'];
        if (\Illuminate\Support\Facades\Schema::hasColumn('warehouses', 'is_shared')) {
            $warehouseCols[] = 'is_shared';
        }
        $warehouses = Warehouse::withoutGlobalScope('request_company')
            ->where('company_id', $company->id)
            ->where('is_active', true)
            ->orderBy('id')
            ->get($warehouseCols);
        $pivotByWarehouse = \Illuminate\Support\Facades\Schema::hasTable('branch_warehouse')
            ? DB::table('branch_warehouse')
                ->where('company_id', $company->id)
                ->get(['warehouse_id', 'branch_id'])
                ->groupBy('warehouse_id')
                ->map(fn ($rows) => $rows->pluck('branch_id')->map(fn ($id) => (int) $id)->all())
                ->all()
            : [];
        foreach ($warehouses as $wh) {
            $wh->setAttribute('is_shared', (bool) ($wh->is_shared ?? false));
            $wh->setAttribute('shared_branch_ids', $pivotByWarehouse[$wh->id] ?? []);
        }

        $data = ['company' => $company->only(['id', 'code', 'legal_name', 'trade_name', 'state_code', 'base_currency_id']),
            'print_format' => $company->settings_json['print_format'] ?? 'a4',
            'branches' => $branches,
            'userCompanies' => $userCompanies,
            'mainBranches' => $mainBranches,
            'years' => $company->fiscalYears()->get(['id', 'name', 'start_date', 'end_date', 'status']),
            'warehouses' => $warehouses,
            'currencies' => DB::table('currencies')->get(['id', 'code', 'name']),
            'capabilities' => app(CapabilityService::class)->snapshot($company->id),
            'activation_ready' => CapabilityCatalog::OPTIONAL_ACTIVATION_READY];
        if ($request->is('api/*')) {
            return response()->json(['data' => $data]);
        }
        $this->shareShellContext($request, $company->id);
        return view('backend.workspace.setup', $data);
    }

    /** Setup must open before a financial year exists, so the shell's company context is best effort, not required. */
    private function shareShellContext(Request $request, int $companyId): void
    {
        $session = (int) $request->session()->get('company_id') === $companyId;
        try {
            $context = app(CompanyContextResolver::class)->resolve($request->user()->id, $companyId,
                $session ? $request->session()->get('branch_id') : null, $session ? $request->session()->get('financial_year_id') : null);
        } catch (CompanyFinancialYearSetupRequired|\Illuminate\Validation\ValidationException|\Illuminate\Auth\Access\AuthorizationException) {
            return;
        }
        $request->attributes->set(CompanyContext::class, $context);
    }

    public function save(Request $request, string $section)
    {
        $service = app(CompanySetupService::class);
        $targetCompanyId = ($section === 'branch' && $request->filled('target_company_id'))
            ? (int) $request->input('target_company_id')
            : $this->companyId($request);
        $record = match ($section) {
            'company' => $service->update($request->user()->id, $targetCompanyId, $request->all()),
            'branch' => $service->branch($request->user()->id, $targetCompanyId, $request->all()),
            'warehouse' => $service->location($request->user()->id, $this->companyId($request), $request->all()),
        };
        return $request->is('api/*') ? response()->json(['data' => ['id' => $record->id]], 200)
            : back()->with('status', 'Setup saved.');
    }

    public function updateBranch(Request $request, int $branch)
    {
        $service = app(CompanySetupService::class);
        $targetCompanyId = $request->filled('target_company_id')
            ? (int) $request->input('target_company_id')
            : $this->companyId($request);
        $updated = $service->updateBranch($request->user()->id, $targetCompanyId, $branch, $request->all());
        return $request->is('api/*')
            ? response()->json(['data' => ['id' => $updated->id, 'branch' => $updated]], 200)
            : back()->with('status', "Branch '{$updated->name}' updated.");
    }

    public function updateWarehouse(Request $request, int $warehouse)
    {
        $service = app(CompanySetupService::class);
        $targetCompanyId = $request->filled('target_company_id')
            ? (int) $request->input('target_company_id')
            : $this->companyId($request);
        $updated = $service->updateWarehouse($request->user()->id, $targetCompanyId, $warehouse, $request->all());
        return $request->is('api/*')
            ? response()->json(['data' => ['id' => $updated->id, 'warehouse' => $updated]], 200)
            : back()->with('status', "Warehouse '{$updated->name}' updated.");
    }

    private function companyId(Request $request): ?int
    {
        $value = $request->header('X-Company-ID') ?? $request->query('company_id') ?? ($request->hasSession() ? $request->session()->get('company_id') : null);
        return $value === null ? null : validator(['company_id' => $value], ['company_id' => 'required|integer|min:1'])->validate()['company_id'];
    }
}
