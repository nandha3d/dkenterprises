<?php

namespace App\Http\Controllers;

use Illuminate\Http\Request;
use App\Models\Expense;
use App\Models\Account;
use App\Models\Warehouse;
use App\Models\CashRegister;
use App\Traits\StaffAccess;
use App\Traits\TenantInfo;
use Spatie\Permission\Models\Role;
use Spatie\Permission\Models\Permission;
use Illuminate\Support\Facades\Validator;
use App\Helpers\DateHelper;
use DateTime;
use Auth;
use DB;

class ExpenseController extends Controller
{
    use StaffAccess;
    use TenantInfo;
    use \App\Http\Controllers\Concerns\NumbersLegacyDocuments;

    public function index(Request $request)
    {
        $role = Role::find(Auth::user()->role_id);
        if($role->hasPermissionTo('expenses-index')){
            $permissions = Role::findByName($role->name)->permissions;
            foreach ($permissions as $permission)
                $all_permission[] = $permission->name;
            if(empty($all_permission))
                $all_permission[] = 'dummy text';

            if($request->starting_date) {
                $starting_date = $request->starting_date;
                $ending_date = $request->ending_date;
            }
            else {
                $starting_date = date('Y-m-01', strtotime('-1 year', strtotime(date('Y-m-d'))));
                $ending_date = date("Y-m-d");
            }

            if($request->input('warehouse_id'))
                $warehouse_id = $request->input('warehouse_id');
            else
                $warehouse_id = 0;

            $lims_warehouse_list = Warehouse::select('name', 'id')->where('is_active', true)->get();
            $lims_account_list = Account::where('is_active', true)->get();
            return view('backend.expense.index', compact('lims_account_list', 'lims_warehouse_list', 'all_permission', 'starting_date', 'ending_date', 'warehouse_id'));
        }
        else
            return redirect()->back()->with('not_permitted', __('db.Sorry! You are not allowed to access this module'));
    }

    public function expenseData(Request $request)
    {
        // dd($request->all());
        $columns = array(
            1 => 'created_at',
            2 => 'reference_no',
        );

        $warehouse_id = (Auth::user()?->role_id > 2 && Auth::user()?->warehouse_id)
            ? Auth::user()->warehouse_id
            : $request->input('warehouse_id');
        $companyContext = $request->attributes->get(\App\Services\Platform\CompanyContext::class);
        $branchWarehouseIds = null;
        $isMainBranch = true;
        if ($companyContext && !$warehouse_id && $request->input('branch_scope') !== 'all') {
            $branchWarehouseIds = DB::table('warehouses')
                ->where('company_id', $companyContext->companyId)
                ->where('branch_id', $companyContext->branchId)
                ->pluck('id')
                ->map(fn ($id) => (int) $id)
                ->all();
            $isMainBranch = DB::table('company_branches')->where('id', $companyContext->branchId)->value('branch_type') === 'main';
        }
        $q = Expense::whereDate('created_at', '>=' ,$request->input('starting_date'))
                     ->whereDate('created_at', '<=' ,$request->input('ending_date'));
        //check staff access
        $this->staffAccessCheck($q);
        if($warehouse_id)
            $q = $q->where('warehouse_id', $warehouse_id);
        elseif ($branchWarehouseIds !== null && !\Illuminate\Support\Facades\Schema::hasColumn('expenses', 'branch_id')) {
            if (!empty($branchWarehouseIds)) {
                $q = $q->where(fn ($sub) => $sub->whereIn('warehouse_id', $branchWarehouseIds)->when($isMainBranch, fn ($s) => $s->orWhereNull('warehouse_id')));
            } elseif (!$isMainBranch) {
                $q = $q->whereRaw('1 = 0');
            }
        }

        $totalData = $q->count();
        $totalFiltered = $totalData;

        if($request->input('length') != -1)
            $limit = $request->input('length');
        else
            $limit = $totalData;
        $start = $request->input('start');
        $order = 'expenses.'.$columns[$request->input('order.0.column')];
        $dir = $request->input('order.0.dir');
        if(empty($request->input('search.value'))) {
            $q = Expense::with('warehouse', 'expenseCategory')
                ->whereDate('created_at', '>=' ,$request->input('starting_date'))
                ->whereDate('created_at', '<=' ,$request->input('ending_date'))
                ->offset($start)
                ->limit($limit)
                ->orderBy($order, $dir);
            //check staff access
            $this->staffAccessCheck($q);
            if($warehouse_id)
                $q = $q->where('warehouse_id', $warehouse_id);
            elseif ($branchWarehouseIds !== null && !\Illuminate\Support\Facades\Schema::hasColumn('expenses', 'branch_id')) {
                if (!empty($branchWarehouseIds)) {
                    $q = $q->where(fn ($sub) => $sub->whereIn('warehouse_id', $branchWarehouseIds)->when($isMainBranch, fn ($s) => $s->orWhereNull('warehouse_id')));
                } elseif (!$isMainBranch) {
                    $q = $q->whereRaw('1 = 0');
                }
            }
            $expenses = $q->get();
        }
        else
        {
            $search = $request->input('search.value');
            $q = Expense::with(['warehouse', 'expenseCategory'])
                ->whereDate('expenses.created_at', '=', date('Y-m-d', strtotime(str_replace('/', '-', $search))))
                ->orWhereHas('expenseCategory', function($q) use ($search) {
                    $q->where('name', 'LIKE', "%{$search}%");
                })
                ->offset($start)
                ->limit($limit)
                ->orderBy($order, $dir);
            if(Auth::user()->role_id > 2 && config('staff_access') == 'own') {
                $expenses =  $q->select('expenses.*')
                                ->where('expenses.user_id', Auth::id())
                                ->orwhere([
                                    ['reference_no', 'LIKE', "%{$search}%"],
                                    ['user_id', Auth::id()]
                                ])
                                ->get();
                $totalFiltered = $q->where('expenses.user_id', Auth::id())->count();
            }
            elseif(Auth::user()->role_id > 2 && config('staff_access') == 'warehouse') {
                $expenses =  $q->select('expenses.*')
                                ->where('expenses.user_id', Auth::id())
                                ->orwhere([
                                    ['reference_no', 'LIKE', "%{$search}%"],
                                    ['warehouse_id', Auth::user()->warehouse_id]
                                ])
                                ->get();
                $totalFiltered = $q->where('expenses.user_id', Auth::id())->count();
            }
            else {
                $expenses =  $q->select('expenses.*')
                                ->with('warehouse', 'expenseCategory')
                                ->orwhere('reference_no', 'LIKE', "%{$search}%")
                                ->get();

                $totalFiltered = $q->orwhere('expenses.reference_no', 'LIKE', "%{$search}%")->count();
            }
        }
        $data = array();
        if(!empty($expenses))
        {
            foreach ($expenses as $key=>$expense)
            {
                $nestedData['id'] = $expense->id;
                $nestedData['key'] = $key;
                $nestedData['date'] = date(config('date_format'), strtotime($expense->created_at->toDateString()));
                $nestedData['reference_no'] = $expense->reference_no;
                $nestedData['warehouse'] = $expense->warehouse?->name ?? 'N/A';
                $nestedData['expenseCategory'] = $expense->expense_category_id == 0 ? 'Employee Expense' : ($expense->expenseCategory?->name ?? 'General');
                $qtyVal = (float) ($expense->qty ?? 1);
                $qtyFormatted = rtrim(rtrim(number_format($qtyVal, 3, '.', ''), '0'), '.');
                $unitStr = trim((string) ($expense->unit ?? ''));
                $nestedData['qty'] = $qtyVal;
                $nestedData['unit'] = $unitStr;
                $nestedData['qty_unit'] = $unitStr !== '' ? "{$qtyFormatted} {$unitStr}" : $qtyFormatted;
                $nestedData['amount'] = number_format($expense->amount, config('decimal'));
                $nestedData['note'] = $expense->note;
                $nestedData['options'] = '<div class="btn-group">
                            <button type="button" class="btn btn-default btn-sm dropdown-toggle" data-toggle="dropdown" aria-haspopup="true" aria-expanded="false">'.__("db.action").'
                              <span class="caret"></span>
                              <span class="sr-only">Toggle Dropdown</span>
                            </button>
                            <ul class="dropdown-menu edit-options dropdown-menu-right dropdown-default" user="menu">';
                if (in_array("expenses-edit", $request['all_permission'])) {
                    if($expense->document){
                        $nestedData['options'] .= '<li>
                            <a href="'.route('documents.file', ['expense', $expense->document]).'" target="_blank" class="btn btn-link">
                                <i class="dripicons-document"></i> '.__('db.View Document').'
                            </a>
                        </li>';
                    }

                    $nestedData['options'] .= '<li>
                        <button type="button" data-id="'.$expense->id.'" class="open-Editexpense_categoryDialog btn btn-link" data-toggle="modal" data-target="#editModal">
                            <i class="dripicons-document-edit"></i>'.__('db.edit').'
                        </button>
                    </li>';
                }


                if(in_array("expenses-delete", $request['all_permission']))
                    $nestedData['options'] .= \Form::open(["route" => ["expenses.destroy", $expense->id], "method" => "DELETE"] ).'
                            <li>
                              <button type="submit" class="btn btn-link" onclick="return confirmDelete()"><i class="dripicons-trash"></i> '.__("db.delete").'</button>
                            </li>'.\Form::close().'
                        </ul>
                    </div>';


                $data[] = $nestedData;
            }
        }
        $json_data = array(
            "draw"            => intval($request->input('draw')),
            "recordsTotal"    => intval($totalData),
            "recordsFiltered" => intval($totalFiltered),
            "data"            => $data
        );
        echo json_encode($json_data);
    }

    public function create()
    {
        //
    }

    public function store(Request $request)
    {
        $data = $request->except('document');
        $data = $request->all();
        $document = $request->document;
        if ($document) {
            $v = Validator::make(
                [
                    'extension' => strtolower($request->document->getClientOriginalExtension()),
                ],
                [
                    'extension' => 'in:jpg,jpeg,png,gif,pdf,csv,docx,xlsx,txt',
                ]
            );
            if ($v->fails())
                return redirect()->back()->withErrors($v->errors());

            if (!file_exists(public_path("documents/expense")) && !is_dir(public_path("documents/expense"))) {
                mkdir(public_path("documents/expense"), 0755, true);
            }

            $ext = pathinfo($document->getClientOriginalName(), PATHINFO_EXTENSION);
            $documentName = date("Ymdhis");
            if(!config('database.connections.zoloerp_landlord')) {
                $documentName = $documentName . '.' . $ext;
                $document->move(public_path('documents/expense'), $documentName);
            }
            else {
                $documentName = $this->getTenantId() . '_' . $documentName . '.' . $ext;
                $document->move(public_path('documents/expense'), $documentName);
            }
            $data['document'] = $documentName;
        }
        if (isset($data['created_at'])) {
            $data['created_at'] = normalize_to_sql_datetime($data['created_at']);
        } else {
            $data['created_at'] = date('Y-m-d H:i:s');
        }
        $data['reference_no'] = 'pending';
        $data['user_id'] = Auth::id();
        $data['employee_id'] = $request->employee_id ?? null;
        $data['type'] = $request->type ?? $request->expense_type ?? null;
        $context = $request->attributes->get(\App\Services\Platform\CompanyContext::class);
        $data['company_id'] = $data['company_id']
            ?? $context?->companyId
            ?? (request()->hasSession() ? session('company_id') : null)
            ?? (Auth::check() ? DB::table('company_user')->where('user_id', Auth::id())->where('is_default', 1)->value('company_id') : null)
            ?? 1;
        if (\Illuminate\Support\Facades\Schema::hasColumn('expenses', 'branch_id')) {
            $data['branch_id'] = $data['branch_id']
                ?? $context?->branchId
                ?? (request()->hasSession() && session('branch_id') ? (int) session('branch_id') : null);
        }

        $qty = max(0.001, (float) ($request->input('qty', 1) ?: 1));
        $unit = $request->filled('unit') ? trim((string) $request->input('unit')) : null;
        $unitId = $request->filled('unit_id') ? (int) $request->input('unit_id') : null;
        $unitPrice = $request->filled('unit_price') ? (float) $request->input('unit_price') : null;
        $amount = (float) ($data['amount'] ?? 0);
        if ($amount <= 0 && $unitPrice !== null && $unitPrice > 0) {
            $amount = round($qty * $unitPrice, 2);
        } elseif ($amount > 0 && ($unitPrice === null || $unitPrice <= 0) && $qty > 0) {
            $unitPrice = round($amount / $qty, 4);
        }
        $data['qty'] = $qty;
        $data['unit'] = $unit;
        $data['unit_id'] = $unitId;
        $data['unit_price'] = $unitPrice;
        $data['amount'] = $amount;

        // record pos page expense in cash register
        if(isset($data['cash_register'])){
            $data['cash_register_id'] = $data['cash_register'];
        }

        DB::transaction(function () use ($data) {
            $numberReservation = $this->reserveNumber('expense', $data['created_at']);
            $expense = Expense::create(array_merge($data, ['reference_no' => $numberReservation->formatted_number]));
            $this->assignNumber($numberReservation, $expense);
        });
        return redirect('expenses')->with('message', __('db.Data inserted successfully'));
    }

    public function show($id)
    {
        //
    }

    public function edit($id)
    {
        $role = Role::firstOrCreate(['id' => Auth::user()->role_id]);
        if ($role->hasPermissionTo('expenses-edit')) {
            $lims_expense_data = Expense::findOrFail($id);
            $lims_expense_data->date = date('d-m-Y', strtotime($lims_expense_data->created_at->toDateString()));
            return $lims_expense_data;
        }
        else
            return redirect()->back()->with('not_permitted', __('db.Sorry! You are not allowed to access this module'));
    }

    public function update(Request $request, $id)
    {
        $data = $request->except('document');
        $data = $request->all();
        $lims_expense_data = Expense::find($data['expense_id']);
        $document = $request->document;
        if ($document) {
            $v = Validator::make(
                [
                    'extension' => strtolower($request->document->getClientOriginalExtension()),
                ],
                [
                    'extension' => 'in:jpg,jpeg,png,gif,pdf,csv,docx,xlsx,txt',
                ]
            );
            if ($v->fails())
                return redirect()->back()->withErrors($v->errors());

            if (!file_exists(public_path("documents/expense")) && !is_dir(public_path("documents/expense"))) {
                mkdir(public_path("documents/expense"), 0755, true);
            }

            if (!file_exists(public_path("documents/expense/$lims_expense_data->document"))) {

                $this->fileDelete(public_path('documents/expense/'), $lims_expense_data->document);
            }

            $ext = pathinfo($document->getClientOriginalName(), PATHINFO_EXTENSION);
            $documentName = date("Ymdhis");
            if(!config('database.connections.zoloerp_landlord')) {
                $documentName = $documentName . '.' . $ext;
                $document->move(public_path('documents/expense'), $documentName);
            }
            else {
                $documentName = $this->getTenantId() . '_' . $documentName . '.' . $ext;
                $document->move(public_path('documents/expense'), $documentName);
            }
            $data['document'] = $documentName;
        }
        if (isset($data['created_at'])) {
            $data['created_at'] = normalize_to_sql_datetime($data['created_at']);
        } else {
            $data['created_at'] = date('Y-m-d H:i:s');
        }
        $data['type'] = $request->type ?? $request->expense_type ?? $lims_expense_data->type;
        $qty = max(0.001, (float) ($request->input('qty', $lims_expense_data->qty ?? 1) ?: 1));
        $unit = $request->has('unit') ? (trim((string) $request->input('unit')) ?: null) : $lims_expense_data->unit;
        $unitId = $request->filled('unit_id') ? (int) $request->input('unit_id') : $lims_expense_data->unit_id;
        $unitPrice = $request->filled('unit_price') ? (float) $request->input('unit_price') : $lims_expense_data->unit_price;
        $amount = (float) ($data['amount'] ?? $lims_expense_data->amount ?? 0);
        if ($amount <= 0 && $unitPrice !== null && $unitPrice > 0) {
            $amount = round($qty * $unitPrice, 2);
        } elseif ($amount > 0 && $qty > 0) {
            $unitPrice = round($amount / $qty, 4);
        }
        $data['qty'] = $qty;
        $data['unit'] = $unit;
        $data['unit_id'] = $unitId;
        $data['unit_price'] = $unitPrice;
        $data['amount'] = $amount;
        $lims_expense_data->update($data);
        return redirect('expenses')->with('message', __('db.Data updated successfully'));
    }

    public function deleteBySelection(Request $request)
    {
        if (!$this->userCanDeleteExpense()) {
            return response()->json(['message' => __('db.Sorry! You are not allowed to access this module')], 403);
        }
        $expenseIds = (array) ($request['expenseIdArray'] ?? []);
        foreach ($expenseIds as $id) {
            $expense = Expense::find($id);
            if ($expense) {
                $this->deleteExpenseSafely($expense, 'Bulk delete from expense register');
            }
        }
        return 'Expense deleted successfully!';
    }

    public function destroy($id)
    {
        if (!$this->userCanDeleteExpense()) {
            return redirect()->back()->with('not_permitted', __('db.Sorry! You are not allowed to access this module'));
        }
        $lims_expense_data = Expense::findOrFail($id);
        $this->deleteExpenseSafely($lims_expense_data, 'Deleted from expense register');
        return redirect('expenses')->with('message', __('db.Data deleted successfully'));
    }

    private function userCanDeleteExpense(): bool
    {
        $user = Auth::user();
        if (!$user) {
            return false;
        }
        if ((int) ($user->role_id ?? 99) <= 2) {
            return true;
        }
        if (class_exists(\App\Services\Platform\PermissionResolverService::class)) {
            return app(\App\Services\Platform\PermissionResolverService::class)->userHasPermission($user, 'expenses-delete');
        }
        $role = Role::find($user->role_id);
        return $role ? $role->hasPermissionTo('expenses-delete') : false;
    }

    private function deleteExpenseSafely(Expense $expense, string $reason): void
    {
        DB::transaction(function () use ($expense, $reason) {
            $locked = Expense::whereKey($expense->id)->lockForUpdate()->firstOrFail();
            $companyId = (int) ($locked->company_id
                ?: (request()->attributes->get(\App\Services\Platform\CompanyContext::class)?->companyId
                    ?? (request()->hasSession() ? session('company_id') : null)
                    ?? 1));
            $branchId = $locked->branch_id
                ?: (request()->attributes->get(\App\Services\Platform\CompanyContext::class)?->branchId
                    ?? (request()->hasSession() ? session('branch_id') : null));

            try {
                $context = app(\App\Services\Platform\CompanyContextResolver::class)->resolve(Auth::id(), $companyId, $branchId ? (int) $branchId : null);
                $journals = \App\Models\Accounting\JournalEntry::withOwnedItems($context)
                    ->where('reference_type', 'expense')
                    ->where('reference_id', $locked->id)
                    ->whereNull('reversal_of_id')
                    ->get();

                $accService = app(\App\Services\Accounting\AccountingService::class);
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
                    $accService->postJournalEntry([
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
                \Illuminate\Support\Facades\Log::warning('Expense delete GL reversal warning: ' . $e->getMessage());
            }

            if ($locked->document) {
                $docPath = public_path('documents/expense/' . $locked->document);
                if (is_file($docPath)) {
                    @unlink($docPath);
                }
            }

            $locked->deleted_by = Auth::id();
            $locked->save();
            $locked->delete();
        });
    }
}
