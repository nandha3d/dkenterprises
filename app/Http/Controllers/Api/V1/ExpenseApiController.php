<?php

namespace App\Http\Controllers\Api\V1;

use App\Models\Expense;
use App\Models\ExpenseCategory;
use App\Models\Account;
use App\Services\Accounting\AccountingService;
use App\Services\Platform\CompanyContext;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Facades\Validator;

class ExpenseApiController extends BaseApiController
{
    private const LEDGER_ACCOUNTS = [
        'Kavin Axis',
        'Sasi',
        'Axis OD LOAN',
        'DeekTex',
        'Kavin KVB',
        'Kavin Canara',
        'CASH',
    ];

    private const COMPANY_TAGS = [
        'TM WATER SUPPLY',
        'DRINKAA',
        'ARAN1',
        'ARAN2',
        'ARAN',
        'FAMILY',
        'COMMON',
    ];

    private const DEFAULT_STAFF_VEHICLE_TAGS = [
        'platina',
        'SURESH',
        'TN 47 M 4585',
        'RAJA',
    ];

    protected AccountingService $accountingService;

    public function __construct(AccountingService $accountingService)
    {
        $this->accountingService = $accountingService;
    }

    /**
     * List expenses for active company.
     */
    public function index(Request $request): JsonResponse
    {
        [$context, $companyId, $branchId] = $this->resolveExpenseContext($request);
        $limit = min((int) ($request->input('limit', 50)), 100);
        $branchWarehouseIds = DB::table('warehouses')
            ->where('company_id', $companyId)
            ->where('branch_id', $branchId)
            ->pluck('id')
            ->map(fn ($id) => (int) $id)
            ->all();
        $hasBranchCol = Schema::hasColumn('expenses', 'branch_id');

        $query = Expense::with(['expenseCategory:id,name,code', 'warehouse:id,name'])
            ->where('company_id', $companyId)
            ->when($request->filled('starting_date'), fn ($q) => $q->whereDate('created_at', '>=', $request->starting_date))
            ->when($request->filled('ending_date'), fn ($q) => $q->whereDate('created_at', '<=', $request->ending_date))
            ->when($request->filled('expense_category_id'), fn ($q) => $q->where('expense_category_id', $request->expense_category_id))
            ->when($request->filled('warehouse_id'), fn ($q) => $q->where('warehouse_id', $request->warehouse_id))
            ->when(
                !$request->filled('warehouse_id') && $request->input('branch_scope') !== 'all' && $branchId > 0,
                function ($q) use ($branchId, $branchWarehouseIds, $hasBranchCol) {
                    $q->where(function ($sub) use ($branchId, $branchWarehouseIds, $hasBranchCol) {
                        if ($hasBranchCol) {
                            $sub->where('branch_id', $branchId);
                        }
                        if (!empty($branchWarehouseIds)) {
                            if ($hasBranchCol) {
                                $sub->orWhereIn('warehouse_id', $branchWarehouseIds);
                            } else {
                                $sub->whereIn('warehouse_id', $branchWarehouseIds);
                            }
                        } elseif (!$hasBranchCol) {
                            $sub->whereRaw('1 = 0');
                        }
                    });
                }
            )
            ->orderBy('id', 'desc');

        $expenses = $query->paginate($limit);

        return $this->sendResponse($expenses, 'Expenses retrieved successfully');
    }

    /**
     * Quick expense capture with optional GPS & bill photo.
     */
    public function store(Request $request): JsonResponse
    {
        $validator = Validator::make($request->all(), [
            'expense_category_id' => 'nullable',
            'category' => 'nullable|string',
            'amount' => 'nullable|numeric|min:0.01',
            'qty' => 'nullable|numeric|min:0.001',
            'unit' => 'nullable|string|max:50',
            'unit_id' => 'nullable|integer',
            'unit_price' => 'nullable|numeric|min:0',
            'warehouse_id' => 'nullable',
            'account_id' => 'nullable',
            'note' => 'nullable|string',
            'description' => 'nullable|string',
            'entry_type' => 'nullable|in:IN,OUT,in,out',
            'company_tag' => 'nullable|string|max:100',
            'payment_account' => 'nullable|string|max:120',
            'payment_mode' => 'nullable|string|max:50',
            'vehicle_or_staff_tag' => 'nullable|string|max:120',
            'bill_no' => 'nullable|string|max:100',
            'entry_date' => 'nullable|date',
            'latitude' => 'nullable|numeric',
            'longitude' => 'nullable|numeric',
        ]);

        if ($validator->fails()) {
            return $this->sendError('Validation Error', $validator->errors(), 422);
        }
        $rawAmt = (float) $request->input('amount', 0);
        $rawUnitPrice = (float) $request->input('unit_price', 0);
        if ($rawAmt <= 0 && $rawUnitPrice <= 0) {
            return $this->sendError('Validation Error', ['amount' => ['Amount or unit price is required.']], 422);
        }

        [$context, $companyId, $branchId] = $this->resolveExpenseContext($request);

        $documentName = null;
        if ($request->hasFile('document')) {
            $doc = $request->file('document');
            $dir = public_path('documents/expense');
            if (!file_exists($dir)) {
                mkdir($dir, 0755, true);
            }
            $ext = $doc->getClientOriginalExtension();
            $documentName = 'exp_' . date('Ymd_His') . '_' . strtoupper(bin2hex(random_bytes(3))) . '.' . $ext;
            $doc->move($dir, $documentName);
        }

        $expense = $this->createExpenseEntry($request->all(), $companyId, $branchId, $context, $documentName);

        return $this->sendResponse($expense, 'Expense recorded successfully', 201);
    }

    /**
     * Multi-row spreadsheet batch daily cash IN/OUT & expense entry (2026 Accounts parity).
     */
    public function storeBatch(Request $request): JsonResponse
    {
        $validator = Validator::make($request->all(), [
            'rows' => 'required|array|min:1|max:200',
            'rows.*.amount' => 'nullable|numeric|min:0.01',
            'rows.*.qty' => 'nullable|numeric|min:0.001',
            'rows.*.unit' => 'nullable|string|max:50',
            'rows.*.unit_id' => 'nullable|integer',
            'rows.*.unit_price' => 'nullable|numeric|min:0',
            'rows.*.entry_type' => 'nullable|in:IN,OUT,in,out',
            'rows.*.entry_date' => 'nullable|date',
            'rows.*.company_tag' => 'nullable|string|max:100',
            'rows.*.payment_account' => 'nullable|string|max:120',
            'rows.*.payment_mode' => 'nullable|string|max:50',
            'rows.*.vehicle_or_staff_tag' => 'nullable|string|max:120',
            'rows.*.bill_no' => 'nullable|string|max:100',
            'rows.*.category' => 'nullable|string|max:120',
            'rows.*.expense_category_id' => 'nullable',
            'rows.*.warehouse_id' => 'nullable',
            'rows.*.account_id' => 'nullable',
            'rows.*.note' => 'nullable|string|max:500',
            'rows.*.description' => 'nullable|string|max:500',
        ]);

        if ($validator->fails()) {
            return $this->sendError('Validation Error', $validator->errors(), 422);
        }

        [$context, $companyId, $branchId] = $this->resolveExpenseContext($request);

        $created = [];
        $totalIn = 0.0;
        $totalOut = 0.0;

        DB::transaction(function () use ($request, $companyId, $branchId, $context, &$created, &$totalIn, &$totalOut) {
            foreach ($request->input('rows', []) as $row) {
                $expense = $this->createExpenseEntry($row, $companyId, $branchId, $context);
                $type = strtoupper(trim((string) ($row['entry_type'] ?? 'OUT')));
                if ($type === 'IN') {
                    $totalIn += (float) $expense->amount;
                } else {
                    $totalOut += (float) $expense->amount;
                }
                $created[] = $expense;
            }
        });

        return $this->sendResponse([
            'rows' => $created,
            'count' => count($created),
            'total_in' => round($totalIn, 2),
            'total_out' => round($totalOut, 2),
            'net_flow' => round($totalIn - $totalOut, 2),
        ], count($created) . ' ledger rows recorded successfully', 201);
    }

    /**
     * Multi-account balances & company/staff tag metadata matching 2026 Accounts Google Sheet.
     */
    public function accountsSummary(Request $request): JsonResponse
    {
        [, $companyId, $branchId] = $this->resolveExpenseContext($request);
        $branchWarehouseIds = DB::table('warehouses')
            ->where('company_id', $companyId)
            ->where('branch_id', $branchId)
            ->pluck('id')
            ->map(fn ($id) => (int) $id)
            ->all();
        $hasBranchCol = Schema::hasColumn('expenses', 'branch_id');

        $hasEntryType = Schema::hasColumn('expenses', 'entry_type');
        $hasPaymentAccount = Schema::hasColumn('expenses', 'payment_account');
        $hasCompanyTag = Schema::hasColumn('expenses', 'company_tag');
        $hasVehicleStaffTag = Schema::hasColumn('expenses', 'vehicle_or_staff_tag');

        $accountsMap = [];
        foreach (self::LEDGER_ACCOUNTS as $accName) {
            $accountsMap[$accName] = [
                'name' => $accName,
                'opening' => 0.0,
                'total_in' => 0.0,
                'total_out' => 0.0,
                'current' => 0.0,
            ];
        }

        $companyAccounts = DB::table('accounts')
            ->where('company_id', $companyId)
            ->where('is_active', 1)
            ->orderBy('id')
            ->get(['id', 'name', 'initial_balance']);
        foreach ($companyAccounts as $ca) {
            $rawName = trim((string) ($ca->name ?? ''));
            if ($rawName === '') {
                continue;
            }
            $norm = $this->normalizeAccountLabel($rawName);
            if (!isset($accountsMap[$norm])) {
                $accountsMap[$norm] = [
                    'id' => (int) $ca->id,
                    'name' => $norm,
                    'opening' => 0.0,
                    'total_in' => 0.0,
                    'total_out' => 0.0,
                    'current' => 0.0,
                ];
            } elseif (empty($accountsMap[$norm]['id'])) {
                $accountsMap[$norm]['id'] = (int) $ca->id;
            }
            $accountsMap[$norm]['opening'] += (float) ($ca->initial_balance ?? 0);
        }

        $selectCols = ['amount'];
        if ($hasEntryType) {
            $selectCols[] = 'entry_type';
        }
        if ($hasPaymentAccount) {
            $selectCols[] = 'payment_account';
        }
        if ($hasCompanyTag) {
            $selectCols[] = 'company_tag';
        }
        if ($hasVehicleStaffTag) {
            $selectCols[] = 'vehicle_or_staff_tag';
        }

        $rows = DB::table('expenses')
            ->where('company_id', $companyId)
            ->when($request->filled('starting_date'), fn ($q) => $q->whereDate('created_at', '>=', $request->input('starting_date')))
            ->when($request->filled('ending_date'), fn ($q) => $q->whereDate('created_at', '<=', $request->input('ending_date')))
            ->when($request->filled('warehouse_id'), fn ($q) => $q->where('warehouse_id', (int) $request->input('warehouse_id')))
            ->when(
                !$request->filled('warehouse_id') && $request->input('branch_scope') !== 'all' && $branchId > 0,
                function ($q) use ($branchId, $branchWarehouseIds, $hasBranchCol) {
                    $q->where(function ($sub) use ($branchId, $branchWarehouseIds, $hasBranchCol) {
                        if ($hasBranchCol) {
                            $sub->where('branch_id', $branchId);
                        }
                        if (!empty($branchWarehouseIds)) {
                            if ($hasBranchCol) {
                                $sub->orWhereIn('warehouse_id', $branchWarehouseIds);
                            } else {
                                $sub->whereIn('warehouse_id', $branchWarehouseIds);
                            }
                        } elseif (!$hasBranchCol) {
                            $sub->whereRaw('1 = 0');
                        }
                    });
                }
            )
            ->get($selectCols);

        $totalIn = 0.0;
        $totalOut = 0.0;
        $byCompanyTag = [];
        $observedTags = [];

        foreach ($rows as $row) {
            $amt = (float) ($row->amount ?? 0);
            $type = $hasEntryType ? strtoupper(trim((string) ($row->entry_type ?? 'OUT'))) : 'OUT';
            $accLabel = $this->normalizeAccountLabel((string) ($hasPaymentAccount ? ($row->payment_account ?? 'CASH') : 'CASH'));
            if (!isset($accountsMap[$accLabel])) {
                $accountsMap[$accLabel] = [
                    'name' => $accLabel,
                    'opening' => 0.0,
                    'total_in' => 0.0,
                    'total_out' => 0.0,
                    'current' => 0.0,
                ];
            }

            if ($type === 'IN') {
                $accountsMap[$accLabel]['total_in'] += $amt;
                $totalIn += $amt;
            } else {
                $accountsMap[$accLabel]['total_out'] += $amt;
                $totalOut += $amt;
            }

            if ($hasCompanyTag && !empty($row->company_tag)) {
                $tag = trim((string) $row->company_tag);
                $byCompanyTag[$tag] = $byCompanyTag[$tag] ?? ['company_tag' => $tag, 'total_in' => 0.0, 'total_out' => 0.0];
                if ($type === 'IN') {
                    $byCompanyTag[$tag]['total_in'] += $amt;
                } else {
                    $byCompanyTag[$tag]['total_out'] += $amt;
                }
            }

            if ($hasVehicleStaffTag && !empty($row->vehicle_or_staff_tag)) {
                $observedTags[] = trim((string) $row->vehicle_or_staff_tag);
            }
        }

        foreach ($accountsMap as &$acc) {
            $acc['opening'] = round($acc['opening'], 2);
            $acc['total_in'] = round($acc['total_in'], 2);
            $acc['total_out'] = round($acc['total_out'], 2);
            $acc['current'] = round($acc['opening'] + $acc['total_in'] - $acc['total_out'], 2);
        }
        unset($acc);

        $liveVehicles = [];
        if (Schema::hasTable('water_tankers')) {
            $liveVehicles = array_merge($liveVehicles, DB::table('water_tankers')->where('is_active', true)->pluck('vehicle_number')->all());
        }
        if (Schema::hasTable('water_can_routes')) {
            $liveVehicles = array_merge($liveVehicles, DB::table('water_can_routes')->where('is_active', true)->whereNotNull('vehicle_no')->pluck('vehicle_no')->all());
        }
        $liveEmployees = Schema::hasTable('employees')
            ? DB::table('employees')->where('is_active', true)->pluck('name')->all()
            : [];

        $vehicleStaffTags = array_values(array_unique(array_filter(array_merge(
            $observedTags,
            $liveVehicles,
            $liveEmployees
        ))));

        $companyTags = DB::table('companies')
            ->where('status', 'active')
            ->orderBy('id')
            ->pluck('trade_name')
            ->map(fn ($n) => strtoupper(trim((string) $n)))
            ->filter()
            ->values()
            ->all();
        if (empty($companyTags)) {
            $companyTags = ['COMMON'];
        }

        $expenseCategories = ExpenseCategory::where('is_active', true)
            ->where('company_id', $companyId)
            ->when(Schema::hasColumn('expense_categories', 'branch_id'), fn ($q) => $q->where('branch_id', $branchId))
            ->select('id', 'code', 'name')
            ->orderBy('name')
            ->get();

        return $this->sendResponse([
            'accounts' => array_values($accountsMap),
            'total_in' => round($totalIn, 2),
            'total_out' => round($totalOut, 2),
            'net_balance' => round($totalIn - $totalOut, 2),
            'company_tags' => $companyTags,
            'vehicle_staff_tags' => $vehicleStaffTags,
            'expense_categories' => $expenseCategories,
            'units' => $this->resolveExpenseUnitsList($companyId),
            'by_company_tag' => array_values($byCompanyTag),
        ], 'Expense accounts summary retrieved successfully');
    }

    private function resolveExpenseContext(Request $request): array
    {
        $context = $request->attributes->get(CompanyContext::class);
        $requestedCompanyId = $request->header('X-Company-ID')
            ? (int) $request->header('X-Company-ID')
            : ($request->filled('company_id') ? (int) $request->input('company_id') : null);
        $companyId = $context?->companyId ?? $requestedCompanyId;
        if (Auth::check()) {
            $user = Auth::user();
            if (!\App\Support\StaffIdentityResolver::isSuperAdmin($user)) {
                $companyId = \App\Support\StaffIdentityResolver::resolveLockedCompanyId($user, $companyId) ?? $companyId;
            } elseif (!$companyId) {
                $companyId = DB::table('company_user')->where('user_id', Auth::id())->where('is_default', 1)->value('company_id')
                    ?? DB::table('company_user')->where('user_id', Auth::id())->value('company_id')
                    ?? 1;
            }
        }
        $companyId = (int) ($companyId ?: 1);
        $branchId = $request->header('X-Branch-ID')
            ? (int) $request->header('X-Branch-ID')
            : ($request->filled('branch_id') ? (int) $request->input('branch_id') : $context?->branchId);
        if ($branchId === null && Auth::check()) {
            $branchId = DB::table('company_user_branches as cub')
                ->join('company_branches as cb', 'cb.id', '=', 'cub.branch_id')
                ->where('cub.company_id', $companyId)
                ->where('cub.user_id', Auth::id())
                ->where('cb.company_id', $companyId)
                ->where('cb.is_active', 1)
                ->orderByRaw("CASE WHEN cb.branch_type = 'main' THEN 0 ELSE 1 END")
                ->orderBy('cb.id')
                ->value('cb.id');
            $branchId = $branchId ? (int) $branchId : null;
        }
        $branchId = (int) ($branchId
            ?? DB::table('company_branches')->where('company_id', $companyId)->where('is_active', 1)->orderBy('id')->value('id')
            ?? 1);

        if ((!$context || $context->companyId !== $companyId || $context->branchId !== $branchId) && Auth::check()) {
            try {
                $context = app(\App\Services\Platform\CompanyContextResolver::class)->resolve((int) Auth::id(), $companyId, $branchId);
            } catch (\Illuminate\Auth\Access\AuthorizationException $e) {
                throw $e;
            } catch (\Throwable $e) {
                $context = null;
            }
        }
        if ($context) {
            $companyId = $context->companyId;
            $branchId = $context->branchId;
        }

        return [$context, $companyId, $branchId];
    }

    private function createExpenseEntry(
        array $row,
        int $companyId,
        int $branchId,
        ?CompanyContext $context,
        ?string $documentName = null
    ): Expense {
        $expenseCategoryId = $row['expense_category_id'] ?? null;
        if (!$expenseCategoryId && !empty($row['category'])) {
            $expenseCategoryId = DB::table('expense_categories')
                ->where('name', 'like', '%' . $row['category'] . '%')
                ->value('id');
        }
        $expenseCategoryId = $expenseCategoryId ?? (DB::table('expense_categories')->where('is_active', true)->value('id') ?? 1);

        $refNo = 'EXP-' . date('Ymd') . '-' . strtoupper(bin2hex(random_bytes(3)));
        $qty = max(0.001, (float) ($row['qty'] ?? 1));
        $unit = isset($row['unit']) && trim((string) $row['unit']) !== '' ? trim((string) $row['unit']) : null;
        $unitId = !empty($row['unit_id']) ? (int) $row['unit_id'] : null;
        $unitPrice = isset($row['unit_price']) ? (float) $row['unit_price'] : null;
        $amount = (float) ($row['amount'] ?? 0);
        if ($amount <= 0 && $unitPrice !== null && $unitPrice > 0) {
            $amount = round($qty * $unitPrice, 2);
        } elseif ($amount > 0 && ($unitPrice === null || $unitPrice <= 0) && $qty > 0) {
            $unitPrice = round($amount / $qty, 4);
        }
        $entryType = strtoupper(trim((string) ($row['entry_type'] ?? 'OUT')));
        if (!in_array($entryType, ['IN', 'OUT'], true)) {
            $entryType = 'OUT';
        }
        $paymentAccount = trim((string) ($row['payment_account'] ?? 'CASH'));
        if ($paymentAccount === '') {
            $paymentAccount = 'CASH';
        }
        $paymentMode = trim((string) ($row['payment_mode'] ?? ''));
        $entryDate = !empty($row['entry_date']) ? substr((string) $row['entry_date'], 0, 10) : date('Y-m-d');

        $warehouseId = $this->resolveCompanyWarehouseId(
            $companyId,
            $branchId,
            !empty($row['warehouse_id']) ? (int) $row['warehouse_id'] : null
        );
        $accountId = $row['account_id'] ?? $this->resolveLedgerAccountId($companyId, $paymentAccount);

        $rawDesc = $row['note'] ?? $row['description'] ?? 'Mobile Field Expense';
        $modePrefix = ($paymentMode !== '' && stripos($rawDesc, $paymentMode) === false) ? "[{$paymentMode}] " : '';
        $catPrefix = !empty($row['category']) ? "[{$row['category']}] " : '';
        $noteText = trim($catPrefix . $modePrefix . $rawDesc);
        if (!empty($row['latitude'])) {
            $noteText .= " [GPS: {$row['latitude']}, {$row['longitude']}]";
        }

        $attributes = [
            'reference_no' => $refNo,
            'expense_category_id' => $expenseCategoryId,
            'warehouse_id' => $warehouseId,
            'account_id' => $accountId,
            'amount' => $amount,
            'user_id' => Auth::id() ?? 1,
            'note' => $noteText,
            'document' => $documentName,
            'company_id' => $companyId,
        ];
        if (Schema::hasColumn('expenses', 'branch_id') && $branchId > 0) {
            $attributes['branch_id'] = $branchId;
        }

        $guardedCols = [
            'entry_type' => $entryType,
            'qty' => $qty,
            'unit' => $unit,
            'unit_id' => $unitId,
            'unit_price' => $unitPrice,
            'company_tag' => !empty($row['company_tag']) ? trim((string) $row['company_tag']) : null,
            'payment_account' => $paymentAccount,
            'payment_mode' => $paymentMode !== '' ? $paymentMode : null,
            'vehicle_or_staff_tag' => !empty($row['vehicle_or_staff_tag']) ? trim((string) $row['vehicle_or_staff_tag']) : null,
            'bill_no' => !empty($row['bill_no']) ? trim((string) $row['bill_no']) : null,
            'entry_date' => $entryDate,
        ];
        foreach ($guardedCols as $col => $val) {
            if (Schema::hasColumn('expenses', $col)) {
                $attributes[$col] = $val;
            }
        }

        $expense = new Expense();
        $expense->forceFill($attributes);
        $expense->save();

        if ($context) {
            try {
                if ($paymentMode !== '') {
                    $isBank = stripos($paymentMode, 'cash') === false;
                } else {
                    $isBank = stripos($paymentAccount, 'cash') === false;
                }
                $cashOrBankAcc = $this->accountingService->getAccount($isBank ? 'bank' : 'cash', $context)?->id
                    ?? \App\Models\Accounting\ChartOfAccount::forCompany($context)->where('is_active', true)->whereDoesntHave('children')
                        ->where(fn ($q) => $isBank
                            ? $q->where('code', '1020')->orWhere('control_type', 'bank')
                            : $q->where('code', '1010')->orWhere('control_type', 'cash'))
                        ->value('id')
                    ?? $this->accountingService->getAccount('cash', $context)?->id;

                $expAcc = $this->accountingService->getAccount('expense', $context)?->id
                    ?? \App\Models\Accounting\ChartOfAccount::forCompany($context)->where('is_active', true)->whereDoesntHave('children')
                        ->where('type', 'expense')->orderBy('code')->value('id');

                if ($entryType === 'IN') {
                    $revAcc = $this->accountingService->getAccount('sales', $context)?->id
                        ?? \App\Models\Accounting\ChartOfAccount::forCompany($context)->where('is_active', true)->whereDoesntHave('children')
                            ->where('type', 'revenue')->orderBy('code')->value('id')
                        ?? $expAcc;
                    if ($cashOrBankAcc && $revAcc) {
                        $this->accountingService->postJournalEntry([
                            'entry_date' => $entryDate,
                            'reference_type' => 'expense',
                            'reference_id' => $expense->id,
                            'reference_no' => $refNo,
                            'description' => "Cash/Bank Inflow [{$refNo}] - {$noteText}",
                            'created_by' => Auth::id() ?? 1,
                        ], [
                            ['chart_of_account_id' => (int) $cashOrBankAcc, 'debit' => $amount, 'credit' => 0, 'memo' => "Inflow to {$paymentAccount}"],
                            ['chart_of_account_id' => (int) $revAcc, 'debit' => 0, 'credit' => $amount, 'memo' => 'Ledger Inflow'],
                        ], $context);
                    }
                } elseif ($expAcc && $cashOrBankAcc) {
                    $this->accountingService->postJournalEntry([
                        'entry_date' => $entryDate,
                        'reference_type' => 'expense',
                        'reference_id' => $expense->id,
                        'reference_no' => $refNo,
                        'description' => "Operational Expense [{$refNo}] - {$noteText}",
                        'created_by' => Auth::id() ?? 1,
                    ], [
                        ['chart_of_account_id' => (int) $expAcc, 'debit' => $amount, 'credit' => 0, 'memo' => 'Operating Expense'],
                        ['chart_of_account_id' => (int) $cashOrBankAcc, 'debit' => 0, 'credit' => $amount, 'memo' => "Disbursed from {$paymentAccount}"],
                    ], $context);
                }
            } catch (\Throwable $e) {
                \Illuminate\Support\Facades\Log::warning('Mobile expense journal post warning: ' . $e->getMessage());
            }
        }

        return $expense;
    }

    private function resolveLedgerAccountId(int $companyId, string $paymentAccount): int
    {
        $norm = $this->normalizeAccountLabel($paymentAccount);
        $matched = DB::table('accounts')
            ->where('company_id', $companyId)
            ->where('is_active', true)
            ->where('name', 'like', '%' . $norm . '%')
            ->orderBy('id')
            ->value('id');
        if ($matched) {
            return (int) $matched;
        }
        return (int) (DB::table('accounts')->where('company_id', $companyId)->where('is_active', true)->orderBy('id')->value('id') ?? 1);
    }

    private function normalizeAccountLabel(string $raw): string
    {
        $upper = strtoupper(trim($raw));
        if ($upper === '' || $upper === 'CASH') {
            return 'CASH';
        }
        if (str_contains($upper, 'AXIS') && str_contains($upper, 'OD')) {
            return 'Axis OD LOAN';
        }
        if (str_contains($upper, 'KAVIN') && str_contains($upper, 'AXIS')) {
            return 'Kavin Axis';
        }
        if (str_contains($upper, 'KVB')) {
            return 'Kavin KVB';
        }
        if (str_contains($upper, 'CANARA')) {
            return 'Kavin Canara';
        }
        if (str_contains($upper, 'DEEKTEX')) {
            return 'DeekTex';
        }
        if (str_contains($upper, 'SASI')) {
            return 'Sasi';
        }
        return trim($raw);
    }

    /**
     * List active expense categories.
     */
    public function categories(Request $request): JsonResponse
    {
        [, $companyId, $branchId] = $this->resolveExpenseContext($request);
        $hasBranchCol = Schema::hasColumn('expense_categories', 'branch_id');
        $categories = ExpenseCategory::where('is_active', true)
            ->when(Schema::hasColumn('expense_categories', 'company_id'), fn ($q) => $q->where('company_id', $companyId))
            ->when($hasBranchCol && $branchId > 0, fn ($q) => $q->where('branch_id', $branchId))
            ->select('id', 'code', 'name')
            ->orderBy('name')
            ->get();

        return $this->sendResponse($categories, 'Expense categories retrieved', 200, [
            'units' => $this->resolveExpenseUnitsList($companyId),
        ]);
    }

    /**
     * Instant expense category creation for Web & Mobile POS/Expenses.
     */
    public function storeCategory(Request $request): JsonResponse
    {
        $validator = Validator::make($request->all(), [
            'name' => 'required|string|max:191',
            'code' => 'nullable|string|max:100',
        ]);
        if ($validator->fails()) {
            return $this->sendError('Validation Error', $validator->errors(), 422);
        }

        [, $companyId, $branchId] = $this->resolveExpenseContext($request);
        $name = trim((string) $request->input('name'));
        $hasBranchCol = Schema::hasColumn('expense_categories', 'branch_id');

        $existing = ExpenseCategory::where('is_active', true)
            ->whereRaw('LOWER(name) = ?', [strtolower($name)])
            ->when(Schema::hasColumn('expense_categories', 'company_id'), fn ($q) => $q->where('company_id', $companyId))
            ->when($hasBranchCol && $branchId > 0, fn ($q) => $q->where('branch_id', $branchId))
            ->first();
        if ($existing) {
            return $this->sendResponse($existing, 'Expense category already exists', 200);
        }

        $code = trim((string) ($request->input('code') ?: 'EXP-' . strtoupper(substr(bin2hex(random_bytes(3)), 0, 6))));
        $payload = [
            'company_id' => $companyId,
            'code' => $code,
            'name' => $name,
            'is_active' => true,
        ];
        if ($hasBranchCol && $branchId > 0) {
            $payload['branch_id'] = $branchId;
        }
        $category = ExpenseCategory::create($payload);

        return $this->sendResponse($category, 'Expense category created successfully', 201);
    }

    /**
     * Safely delete an expense entry with permission gate, GL reversal, file cleanup & soft delete.
     */
    public function destroy(Request $request, int $id): JsonResponse
    {
        $user = Auth::user();
        if (!$user) {
            return $this->sendError('Unauthenticated', [], 401);
        }
        $allowed = ((int) ($user->role_id ?? 99) <= 2);
        if (!$allowed && class_exists(\App\Services\Platform\PermissionResolverService::class)) {
            $allowed = app(\App\Services\Platform\PermissionResolverService::class)->userHasPermission($user, 'expenses-delete');
        } elseif (!$allowed) {
            $role = \Spatie\Permission\Models\Role::find($user->role_id);
            $allowed = $role ? $role->hasPermissionTo('expenses-delete') : false;
        }
        if (!$allowed) {
            return $this->sendError('Forbidden: you do not have permission to delete expenses.', [], 403);
        }

        [$context, $companyId] = $this->resolveExpenseContext($request);
        $expense = Expense::where('company_id', $companyId)->find($id);
        if (!$expense) {
            return $this->sendError('Expense not found', [], 404);
        }

        $reason = trim((string) ($request->input('reason') ?: 'Deleted via API'));

        DB::transaction(function () use ($expense, $context, $user, $reason) {
            $locked = Expense::whereKey($expense->id)->lockForUpdate()->firstOrFail();

            if ($context) {
                try {
                    $journals = \App\Models\Accounting\JournalEntry::withOwnedItems($context)
                        ->where('reference_type', 'expense')
                        ->where('reference_id', $locked->id)
                        ->whereNull('reversal_of_id')
                        ->get();
                    foreach ($journals as $je) {
                        $alreadyReversed = \App\Models\Accounting\JournalEntry::forCompany($context)
                            ->where('reversal_of_id', $je->id)
                            ->exists();
                        if ($alreadyReversed || $je->status !== 'posted') {
                            continue;
                        }
                        $revDate = max(now()->toDateString(), $je->entry_date ? $je->entry_date->toDateString() : now()->toDateString());
                        $lines = $je->items->map(fn ($line) => [
                            'chart_of_account_id' => $line->chart_of_account_id,
                            'debit' => (float) $line->credit,
                            'credit' => (float) $line->debit,
                            'memo' => $line->memo,
                            'partner_type' => $line->partner_type,
                            'partner_id' => $line->partner_id,
                        ])->all();
                        $this->accountingService->postJournalEntry([
                            'entry_date' => $revDate,
                            'reference_type' => 'reversal',
                            'reference_id' => $je->id,
                            'reference_no' => $je->entry_number,
                            'description' => 'Expense Reversal: ' . $reason,
                            'posting_key' => 'reversal:' . $je->id . ':v1',
                            'reversal_of_id' => $je->id,
                            'void_reason' => $reason,
                        ], $lines, $context);
                    }
                } catch (\Throwable $e) {
                    \Illuminate\Support\Facades\Log::warning('API expense delete GL reversal warning: ' . $e->getMessage());
                }
            }

            if ($locked->document) {
                $docPath = public_path('documents/expense/' . $locked->document);
                if (is_file($docPath)) {
                    @unlink($docPath);
                }
            }

            if (Schema::hasColumn('expenses', 'deleted_by')) {
                $locked->deleted_by = $user->id;
            }
            $locked->save();
            $locked->delete();
        });

        return $this->sendResponse([
            'id' => $id,
            'deleted' => true,
        ], 'Expense deleted and ledger reversed successfully');
    }

    private function resolveExpenseUnitsList(int $companyId): array
    {
        $dbUnits = [];
        if (Schema::hasTable('units')) {
            $dbUnits = DB::table('units')
                ->where('is_active', 1)
                ->when(Schema::hasColumn('units', 'company_id'), fn ($q) => $q->where(fn ($sub) => $sub->where('company_id', $companyId)->orWhereNull('company_id')))
                ->orderBy('unit_name')
                ->pluck('unit_name')
                ->filter()
                ->all();
        }
        $defaults = ['Nos', 'Kg', 'Litre', 'Box', 'Case', 'Packet', 'Trip', 'Hour', 'Day'];
        return array_values(array_unique(array_merge($dbUnits, $defaults)));
    }

    private function resolveCompanyWarehouseId(int $companyId, int $branchId, ?int $requestedId = null): int
    {
        if ($requestedId) {
            $owned = DB::table('warehouses')->where('company_id', $companyId)->where('branch_id', $branchId)->where('id', $requestedId)->value('id')
                ?? DB::table('warehouses')->where('company_id', $companyId)->where('id', $requestedId)->value('id');
            if ($owned) {
                return (int) $owned;
            }
            $foreignQuery = DB::table('warehouses');
            if ($foreignQuery instanceof \App\Support\Database\CompanyScopedBuilder) {
                $foreignQuery->withoutCompanyScope();
            }
            if ($foreignQuery->where('id', $requestedId)->whereNotNull('company_id')->where('company_id', '!=', $companyId)->exists()) {
                throw \Illuminate\Validation\ValidationException::withMessages(['warehouse_id' => 'Select a company-owned warehouse.']);
            }
        }
        $existing = DB::table('warehouses')->where('company_id', $companyId)->where('branch_id', $branchId)->where('is_active', 1)->orderBy('id')->value('id')
            ?? DB::table('warehouses')->where('company_id', $companyId)->where('branch_id', $branchId)->orderBy('id')->value('id')
            ?? DB::table('warehouses')->where('company_id', $companyId)->where('is_active', 1)->orderBy('id')->value('id');
        if ($existing) {
            return (int) $existing;
        }
        return (int) DB::table('warehouses')->insertGetId([
            'name' => "Branch {$branchId} Warehouse",
            'phone' => '0000000000',
            'address' => 'Main Branch',
            'is_active' => 1,
            'company_id' => $companyId,
            'branch_id' => $branchId,
            'created_at' => now(),
            'updated_at' => now(),
        ]);
    }
}

