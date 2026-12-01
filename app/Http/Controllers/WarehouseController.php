<?php

namespace App\Http\Controllers;

use Auth;
use App\Models\Product;
use App\Models\Warehouse;
use App\Traits\CacheForget;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;
use App\Models\Product_Warehouse;
use Illuminate\Support\Facades\DB;

class WarehouseController extends Controller
{
    use CacheForget;
    public function index(Request $request)
    {
        $context = $request->attributes->get(\App\Services\Platform\CompanyContext::class);
        $lims_warehouse_all = Warehouse::where('is_active', true)->get();
        $numberOfWarehouse = Warehouse::where('is_active', true)->count();
        $branches = $context
            ? DB::table('company_branches')
                ->where('company_id', $context->companyId)
                ->where('is_active', true)
                ->orderBy('id')
                ->get(['id', 'code', 'name'])
            : collect();
        return view('backend.warehouse.create', compact('lims_warehouse_all', 'numberOfWarehouse', 'branches', 'context'));
    }

    public function store(Request $request)
    {
        $context = $request->attributes->get(\App\Services\Platform\CompanyContext::class);
        $this->validate($request, [
            'name' => [
                'max:255',
                    Rule::unique('warehouses')->where(function ($query) use ($context) {
                    $query->where('is_active', 1);
                    if ($context) {
                        $query->where('company_id', $context->companyId);
                    }
                    return $query;
                }),
            ],
        ]);
        $input = $request->all();
        $input['is_active'] = true;
        if ($context) {
            $input['company_id'] = $context->companyId;
            $input['branch_id'] = (int) ($input['branch_id'] ?? $context->branchId);
        }
        $isShared = filter_var($input['is_shared'] ?? false, FILTER_VALIDATE_BOOLEAN);
        if (\Illuminate\Support\Facades\Schema::hasColumn('warehouses', 'is_shared')) {
            $input['is_shared'] = $isShared;
        } else {
            unset($input['is_shared']);
        }
        $sharedBranchIds = $isShared
            ? array_values(array_unique(array_map('intval', $request->input('branch_ids', []))))
            : [];

        DB::transaction(function () use ($input, $request, $context, $sharedBranchIds) {
            $warehouse = Warehouse::create($input);
            if ($context) {
                app(\App\Services\Platform\CompanySetupService::class)
                    ->syncWarehouseBranches($warehouse, $context->companyId, $sharedBranchIds);
            }
            app(\App\Services\Inventory\InventoryMovementService::class)->initializeWarehouse(
                $warehouse->id, $context,
            );
        });

        $this->cacheForget('warehouse_list');
        return redirect('warehouse')->with('message', __('db.Data inserted successfully'));
    }

    public function edit($id)
    {
        $lims_warehouse_data = Warehouse::findOrFail($id);
        $lims_warehouse_data->setAttribute('shared_branch_ids', $lims_warehouse_data->sharedBranchIds());
        return $lims_warehouse_data;
    }

    public function update(Request $request, $id)
    {
        $context = $request->attributes->get(\App\Services\Platform\CompanyContext::class);
        $this->validate($request, [
            'name' => [
                'max:255',
                    Rule::unique('warehouses')->ignore($request->warehouse_id)->where(function ($query) use ($context) {
                    $query->where('is_active', 1);
                    if ($context) {
                        $query->where('company_id', $context->companyId);
                    }
                    return $query;
                }),
            ],
        ]);
        $input = $request->all();
        $lims_warehouse_data = Warehouse::findOrFail($input['warehouse_id']);
        $isShared = filter_var($input['is_shared'] ?? false, FILTER_VALIDATE_BOOLEAN);
        if (\Illuminate\Support\Facades\Schema::hasColumn('warehouses', 'is_shared')) {
            $input['is_shared'] = $isShared;
        } else {
            unset($input['is_shared']);
        }
        $sharedBranchIds = $isShared
            ? array_values(array_unique(array_map('intval', $request->input('branch_ids', []))))
            : [];

        DB::transaction(function () use ($lims_warehouse_data, $input, $context, $sharedBranchIds) {
            $lims_warehouse_data->update($input);
            if ($context) {
                app(\App\Services\Platform\CompanySetupService::class)
                    ->syncWarehouseBranches($lims_warehouse_data, $context->companyId, $sharedBranchIds);
            }
        });
        $this->cacheForget('warehouse_list');
        return redirect('warehouse')->with('message', __('db.Data updated successfully'));
    }

    public function importWarehouse(Request $request)
    {
        //get file
        $upload=$request->file('file');
        $ext = pathinfo($upload->getClientOriginalName(), PATHINFO_EXTENSION);
        if($ext != 'csv')
            return redirect()->back()->with('not_permitted', __('db.Please upload a CSV file'));
        $filename =  $upload->getClientOriginalName();
        $upload=$request->file('file');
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

           $warehouse = Warehouse::firstOrNew([ 'name'=>$data['name'], 'is_active'=>true ]);
           $warehouse->name = $data['name'];
           $warehouse->phone = $data['phone'];
           $warehouse->email = $data['email'];
           $warehouse->address = $data['address'];
           $warehouse->is_active = true;
           $warehouse->save();
        }
        $this->cacheForget('warehouse_list');
        return redirect('warehouse')->with('message', __('db.Warehouse imported successfully'));
    }

    public function deleteBySelection(Request $request)
    {
        $warehouse_id = $request['warehouseIdArray'];
        foreach ($warehouse_id as $id) {
            $lims_warehouse_data = Warehouse::find($id);
            $lims_warehouse_data->deactivate();
        }
        $this->cacheForget('warehouse_list');
        return __('db.Data deleted successfully');
    }

    public function destroy($id)
    {
        $lims_warehouse_data = Warehouse::findOrFail($id);
        $lims_warehouse_data->deactivate();
        $this->cacheForget('warehouse_list');
        return redirect('warehouse')->with('not_permitted', __('db.Data deleted successfully'));
    }

    public function warehouseAll()
    {
        if(Auth::user()->role_id > 2)
            $lims_warehouse_list = DB::table('warehouses')->where([
            ['is_active', true],
            ['id', Auth::user()->warehouse_id]
        ])->get();
        else
            $lims_warehouse_list = DB::table('warehouses')->where('is_active', true)->get();

        $html = '';
        foreach($lims_warehouse_list as $warehouse){
            $html .='<option value="'.$warehouse->id.'">'.$warehouse->name.'</option>';
        }

        return response()->json($html);
    }
}
