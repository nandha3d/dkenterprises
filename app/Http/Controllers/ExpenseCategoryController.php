<?php

namespace App\Http\Controllers;

use Illuminate\Http\Request;
use App\Models\ExpenseCategory;
use Keygen;
use DB;
use Illuminate\Validation\Rule;

class ExpenseCategoryController extends Controller
{
    public function index()
    {
        $lims_expense_category_all = ExpenseCategory::where('is_active', true)->get();
        return view('backend.expense_category.index', compact('lims_expense_category_all'));
    }

    public function create()
    {
        //
    }

    public function generateCode()
    {
        $id = Keygen::numeric(8)->generate();
        return $id;
    }

    public function store(Request $request)
    {
        $context = $request->attributes->get(\App\Services\Platform\CompanyContext::class);
        $companyId = (int) ($context?->companyId
            ?? $request->input('company_id')
            ?? (request()->hasSession() ? session('company_id') : null)
            ?? (\Illuminate\Support\Facades\Auth::check()
                ? DB::table('company_user')->where('user_id', \Illuminate\Support\Facades\Auth::id())->where('is_default', 1)->value('company_id')
                : null)
            ?? 1);
        $branchId = $context?->branchId ?? (request()->hasSession() ? (session('branch_id') ? (int) session('branch_id') : null) : null);
        $hasBranchCol = \Illuminate\Support\Facades\Schema::hasColumn('expense_categories', 'branch_id');

        $request->validate([
            'name' => ['required', 'string', 'max:191'],
            'code' => [
                'nullable',
                'max:255',
                Rule::unique('expense_categories')->where(function ($query) use ($companyId, $branchId, $hasBranchCol) {
                    $query->where('is_active', 1)->where('company_id', $companyId);
                    if ($hasBranchCol && $branchId !== null) {
                        $query->where('branch_id', $branchId);
                    }
                    return $query;
                }),
            ],
        ]);

        $data = $request->only(['name', 'code', 'company_id', 'branch_id', 'is_active']);
        if (empty($data['code'])) {
            $data['code'] = 'EXP-' . strtoupper(substr(bin2hex(random_bytes(3)), 0, 6));
        }
        $data['is_active'] = true;
        $data['company_id'] = (int) ($data['company_id'] ?: $companyId);
        if ($hasBranchCol && empty($data['branch_id']) && $branchId !== null) {
            $data['branch_id'] = (int) $branchId;
        }

        $category = ExpenseCategory::create($data);

        if ($request->expectsJson() || $request->ajax()) {
            return response()->json([
                'id' => $category->id,
                'code' => $category->code,
                'name' => $category->name,
            ], 201);
        }

        return redirect('expense_categories')->with('message', __('db.Data inserted successfully'));
    }

    public function show($id)
    {
        //
    }

    public function edit($id)
    {
        return ExpenseCategory::findOrFail($id);
    }

    public function update(Request $request, $id)
    {
        $lims_expense_category_data = ExpenseCategory::findOrFail($request->expense_category_id ?: $id);
        $hasBranchCol = \Illuminate\Support\Facades\Schema::hasColumn('expense_categories', 'branch_id');
        $this->validate($request, [
            'code' => [
                'max:255',
                Rule::unique('expense_categories')->ignore($lims_expense_category_data->id)->where(function ($query) use ($lims_expense_category_data, $hasBranchCol) {
                    $query->where('is_active', 1)->where('company_id', $lims_expense_category_data->company_id);
                    if ($hasBranchCol && $lims_expense_category_data->branch_id !== null) {
                        $query->where('branch_id', $lims_expense_category_data->branch_id);
                    }
                    return $query;
                }),
            ]
        ]);

        $data = $request->only(['code', 'name', 'is_active']);
        $lims_expense_category_data->update($data);
        return redirect('expense_categories')->with('message', __('db.Data updated successfully'));
    }

    public function import(Request $request)
    {
        //get file
        $upload=$request->file('file');
        $ext = pathinfo($upload->getClientOriginalName(), PATHINFO_EXTENSION);
        if($ext != 'csv')
            return redirect()->back()->with('not_permitted', __('db.Please upload a CSV file'));
        $filename =  $upload->getClientOriginalName();
        $filePath=$upload->getRealPath();
        //open and read
        $file=fopen($filePath, 'r');
        $header= fgetcsv($file);
        $escapedHeader=[];
        //validate
        foreach ($header as $key => $value) {
            $lheader=strtolower($value);
            $escapedItem=preg_replace('/[^a-z]/', '', $lheader);
            array_push($escapedHeader, $escapedItem);
        }
        //looping through othe columns
        while($columns=fgetcsv($file))
        {
            if($columns[0]=="")
                continue;
            foreach ($columns as $key => $value) {
                $value=preg_replace('/\D/','',$value);
            }
           $data= array_combine($escapedHeader, $columns);
           $expense_category = ExpenseCategory::firstOrNew(['code' => $data['code'], 'is_active' => true ]);
           $expense_category->code = $data['code'];
           $expense_category->name = $data['name'];
           $expense_category->is_active = true;
           $expense_category->save();
        }
        return redirect('expense_categories')->with('message', __('db.Expense Category imported successfully'));
    }

    public function deleteBySelection(Request $request)
    {
        $expense_category_id = $request['expense_categoryIdArray'];
        foreach ($expense_category_id as $id) {
            $lims_expense_category_data = ExpenseCategory::find($id);
            $lims_expense_category_data->is_active = false;
            $lims_expense_category_data->save();
        }
        return 'Expense Category deleted successfully!';
    }

    public function destroy($id)
    {
        $lims_expense_category_data = ExpenseCategory::findOrFail($id);
        $lims_expense_category_data->is_active = false;
        $lims_expense_category_data->save();
        return redirect('expense_categories')->with('not_permitted', __('db.Data deleted successfully'));
    }

    public function expenseCategoriesAll()
    {
        $lims_expense_category_list = DB::table('expense_categories')->where('is_active', true)->get();
        $html = '';
        foreach($lims_expense_category_list as $expense_category){
            $html .='<option value="'.$expense_category->id.'">'.$expense_category->name . ' (' . $expense_category->code. ')'.'</option>';
        }

        return response()->json($html);
    }
}
