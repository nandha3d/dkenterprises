<?php

namespace App\Http\Controllers\Api\V1;

use App\Services\Platform\CompanyContext;
use App\Services\Platform\OnboardingTourService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Validator;

class OnboardingTourApiController extends BaseApiController
{
    public function show(Request $request, OnboardingTourService $tour): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            return $this->sendError('Unauthenticated', ['auth' => 'Valid Sanctum token required.'], 401);
        }

        $companyId = $this->resolveCompanyId($request, $user, $tour);
        $data = $tour->buildForCompany($companyId, (int) $user->id);

        return $this->sendResponse($data, 'Guided setup tour retrieved');
    }

    public function updateProgress(Request $request, OnboardingTourService $tour): JsonResponse
    {
        $user = $request->user();
        if (!$user) {
            return $this->sendError('Unauthenticated', ['auth' => 'Valid Sanctum token required.'], 401);
        }

        $validator = Validator::make($request->all(), [
            'dismissed_auto_show' => 'nullable|boolean',
            'last_step' => 'nullable|integer|min:1|max:' . OnboardingTourService::TOTAL_STEPS,
            'acknowledge_step' => 'nullable|string|max:64',
            'unacknowledge_step' => 'nullable|string|max:64',
            'mark_completed' => 'nullable|boolean',
            'reset' => 'nullable|boolean',
        ]);

        if ($validator->fails()) {
            return $this->sendError('Validation failed', $validator->errors(), 422);
        }

        $companyId = $this->resolveCompanyId($request, $user, $tour);
        $data = $tour->updateProgress($companyId, (int) $user->id, $validator->validated());

        return $this->sendResponse($data, 'Guided tour progress saved');
    }

    private function resolveCompanyId(Request $request, object $user, OnboardingTourService $tour): int
    {
        $context = $request->attributes->get(CompanyContext::class);
        $requestedId = $context instanceof CompanyContext
            ? $context->companyId
            : ($request->header('X-Company-ID') ? (int) $request->header('X-Company-ID') : null);

        return $tour->resolveCompanyIdForUser($user, $requestedId);
    }
}
