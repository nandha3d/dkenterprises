<?php

namespace App\Http\Controllers;

use App\Services\Platform\CompanyContext;
use App\Services\Platform\OnboardingTourService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class OnboardingTourController extends Controller
{
    public function show(Request $request, OnboardingTourService $tour): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Unauthenticated'], 401);
        }

        $companyId = $this->resolveCompanyId($request, $user, $tour);
        $data = $tour->buildForCompany($companyId, (int) $user->id);

        return response()->json([
            'success' => true,
            'message' => 'Guided setup tour retrieved',
            'data' => $data,
        ]);
    }

    public function updateProgress(Request $request, OnboardingTourService $tour): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            return response()->json(['success' => false, 'message' => 'Unauthenticated'], 401);
        }

        $validated = $request->validate([
            'dismissed_auto_show' => 'nullable|boolean',
            'last_step' => 'nullable|integer|min:1|max:' . OnboardingTourService::TOTAL_STEPS,
            'acknowledge_step' => 'nullable|string|max:64',
            'unacknowledge_step' => 'nullable|string|max:64',
            'mark_completed' => 'nullable|boolean',
            'reset' => 'nullable|boolean',
        ]);

        $companyId = $this->resolveCompanyId($request, $user, $tour);
        $data = $tour->updateProgress($companyId, (int) $user->id, $validated);

        return response()->json([
            'success' => true,
            'message' => 'Guided tour progress saved',
            'data' => $data,
        ]);
    }

    private function resolveCompanyId(Request $request, object $user, OnboardingTourService $tour): int
    {
        $context = $request->attributes->get(CompanyContext::class);
        if ($context instanceof CompanyContext) {
            return $context->companyId;
        }

        $sessionCompanyId = $request->hasSession()
            ? ($request->session()->get('company_id') ?? $request->session()->get('active_company_id'))
            : null;
        $requestedId = $sessionCompanyId
            ? (int) $sessionCompanyId
            : ($request->input('company_id') ? (int) $request->input('company_id') : null);

        return $tour->resolveCompanyIdForUser($user, $requestedId);
    }
}
