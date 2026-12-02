<?php

namespace App\Http\Controllers;

use App\Models\Area;
use App\Models\Employee;
use App\Services\Platform\CompanyContext;
use App\Http\Controllers\Concerns\BlocksDeleteOfUsedMaster;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Schema;
use Illuminate\Validation\Rule;

class AreaController extends Controller
{
    use BlocksDeleteOfUsedMaster;

    private function context(Request $request): ?CompanyContext
    {
        return $request->attributes->get(CompanyContext::class);
    }

    public function index(Request $request)
    {
        $context = $this->context($request);
        $hasAssignedEmp = Schema::hasColumn('areas', 'assigned_employee_id');
        $areas = Area::when($context, fn($q) => $q->where('company_id', $context->companyId))
            ->when($hasAssignedEmp, fn($q) => $q->with('assignedEmployee:id,name,phone_number'))
            ->withCount(['customers', 'suppliers'])
            ->orderBy('name')
            ->get();

        $employees = Employee::withoutGlobalScopes()
            ->where('is_active', true)
            ->when($context && Schema::hasColumn('employees', 'company_id'), fn($q) => $q->where(fn($s) => $s->where('company_id', $context->companyId)->orWhereNull('company_id')))
            ->orderBy('name')
            ->get(['id', 'name', 'phone_number']);

        if ($request->ajax() || $request->wantsJson()) {
            return response()->json(['data' => $areas]);
        }

        return view('backend.master.area', compact('areas', 'employees'));
    }

    public function store(Request $request)
    {
        $context = $this->context($request);
        $companyId = $context ? $context->companyId : $request->company_id;

        $validated = $request->validate([
            'name' => [
                'required', 'string', 'max:100',
                Rule::unique('areas')->where('company_id', $companyId),
            ],
            'code' => 'nullable|string|max:50',
            'city' => 'nullable|string|max:100',
            'state' => 'nullable|string|max:100',
            'pincode' => 'nullable|string|max:20',
            'assigned_for' => 'nullable|string|max:120',
            'assigned_employee_id' => 'nullable|integer',
            'description' => 'nullable|string|max:500',
        ]);

        $payload = [
            'company_id' => $companyId,
            'name' => $validated['name'],
            'code' => $validated['code'] ?? null,
            'city' => $validated['city'] ?? null,
            'state' => $validated['state'] ?? null,
            'pincode' => $validated['pincode'] ?? null,
            'is_active' => true,
        ];
        if (Schema::hasColumn('areas', 'assigned_for')) {
            $payload['assigned_for'] = $validated['assigned_for'] ?? null;
        }
        if (Schema::hasColumn('areas', 'assigned_employee_id')) {
            $payload['assigned_employee_id'] = !empty($validated['assigned_employee_id']) ? (int) $validated['assigned_employee_id'] : null;
        }
        if (Schema::hasColumn('areas', 'description')) {
            $payload['description'] = $validated['description'] ?? null;
        }

        $area = Area::create($payload);

        if ($request->ajax() || $request->wantsJson()) {
            return response()->json(['success' => true, 'data' => $area, 'message' => 'Area created successfully.'], 201);
        }

        return redirect()->back()->with('message', 'Area created successfully.');
    }

    public function update(Request $request, $id)
    {
        $context = $this->context($request);
        $area = Area::when($context, fn($q) => $q->where('company_id', $context->companyId))->findOrFail($id);

        $validated = $request->validate([
            'name' => [
                'required', 'string', 'max:100',
                Rule::unique('areas')->where('company_id', $area->company_id)->ignore($id),
            ],
            'code' => 'nullable|string|max:50',
            'city' => 'nullable|string|max:100',
            'state' => 'nullable|string|max:100',
            'pincode' => 'nullable|string|max:20',
            'assigned_for' => 'nullable|string|max:120',
            'assigned_employee_id' => 'nullable|integer',
            'description' => 'nullable|string|max:500',
            'is_active' => 'nullable|boolean',
        ]);

        if (!Schema::hasColumn('areas', 'assigned_for')) {
            unset($validated['assigned_for']);
        }
        if (!Schema::hasColumn('areas', 'assigned_employee_id')) {
            unset($validated['assigned_employee_id']);
        } elseif (empty($validated['assigned_employee_id'])) {
            $validated['assigned_employee_id'] = null;
        }
        if (!Schema::hasColumn('areas', 'description')) {
            unset($validated['description']);
        }

        $area->update($validated);

        if ($request->ajax() || $request->wantsJson()) {
            return response()->json(['success' => true, 'data' => $area, 'message' => 'Area updated successfully.']);
        }

        return redirect()->back()->with('message', 'Area updated successfully.');
    }

    public function destroy(Request $request, $id)
    {
        $context = $this->context($request);
        $area = Area::when($context, fn($q) => $q->where('company_id', $context->companyId))->findOrFail($id);
        if ($refusal = $this->refuseDeleteIfUsed($request, $area->id, ['delivery_challans' => 'area_id', 'customers' => 'area_id', 'suppliers' => 'area_id'], 'This area')) {
            return $refusal;
        }
        $area->delete();

        if ($request->ajax() || $request->wantsJson()) {
            return response()->json(['success' => true, 'message' => 'Area deleted successfully.']);
        }

        return redirect()->back()->with('message', 'Area deleted successfully.');
    }
}
