<?php

namespace App\Http\Controllers\Api\V1;

use Illuminate\Http\JsonResponse;
use Illuminate\Support\Facades\DB;
use Illuminate\Http\Request;
use App\Services\Platform\CapabilityService;
use App\Services\Platform\LegacyModuleAdapter;

class AddonApiController extends BaseApiController
{
    /**
     * Get active addons and enabled features for current tenant / instance
     */
    public function status(Request $request, CapabilityService $capabilities): JsonResponse
    {
        $context = $request->attributes->get(\App\Services\Platform\CompanyContext::class);
        $companyId = $context instanceof \App\Services\Platform\CompanyContext
            ? $context->companyId
            : ($request->header('X-Company-ID') ? (int) $request->header('X-Company-ID') : null);

        $company = null;
        if ($companyId && $companyId > 0) {
            $company = DB::table('companies')->where('id', $companyId)->first();
        }
        if (!$company) {
            $company = DB::table('companies')->where('status', 'active')->orderBy('id')->first()
                ?? DB::table('companies')->orderBy('id')->first();
        }

        if (!$company) {
            return $this->sendResponse([
                'system' => 'zoloERP SaaS Engine',
                'company_name' => null,
                'currency' => null,
                'needs_company_setup' => true,
                'active_modules' => [],
                'features' => [
                    'water_logistics' => false,
                    'cafe_bakery' => false,
                    'repair' => false,
                    'project_management' => false,
                    'manufacturing' => false,
                    'installment_plans' => false,
                    'catalogue_qr' => false,
                    'damage_stock' => false,
                    'exchange' => false,
                    'ecommerce' => false,
                    'woocommerce' => false,
                    'api' => true,
                ],
                'capabilities' => [],
            ], 'Fresh instance ready for company setup');
        }

        if (!$context instanceof \App\Services\Platform\CompanyContext) {
            $branchId = (int) (DB::table('company_branches')->where('company_id', $company->id)->where('is_active', true)->orderBy('id')->value('id') ?: 1);
            $fyId = (int) (DB::table('fiscal_years')->where('company_id', $company->id)->orderByDesc('start_date')->value('id') ?: 1);
            $context = new \App\Services\Platform\CompanyContext((int) $company->id, $branchId, $fyId);
        }

        $activeModules = array_keys(array_filter(LegacyModuleAdapter::MODULES,
            fn ($key) => $capabilities->enabled($key, $context)));

        $features = [
            'water_logistics' => in_array('water_logistics', $activeModules),
            'cafe_bakery' => in_array('cafe_bakery', $activeModules),
            'repair' => in_array('repair', $activeModules),
            'project_management' => in_array('project_management', $activeModules),
            'manufacturing' => in_array('manufacturing', $activeModules),
            'installment_plans' => in_array('installment_plans', $activeModules),
            'catalogue_qr' => in_array('catalogue_qr', $activeModules),
            'damage_stock' => in_array('damage_stock', $activeModules),
            'exchange' => in_array('exchange', $activeModules),
            'ecommerce' => in_array('ecommerce', $activeModules),
            'woocommerce' => in_array('woocommerce', $activeModules),
            'api' => in_array('api', $activeModules),
        ];

        return $this->sendResponse([
            'system' => 'zoloERP SaaS Engine',
            'company_name' => $company->trade_name ?: $company->legal_name,
            'currency' => $company->base_currency_id ?? 'INR',
            'needs_company_setup' => false,
            'active_modules' => array_values($activeModules),
            'features' => $features,
            'capabilities' => $capabilities->forNavigation($context),
        ], 'Active addons and tenant features retrieved successfully');
    }
}
