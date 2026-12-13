<?php

namespace App\Services\Accounting;

use App\Services\Platform\CompanyContext;
use App\Services\Platform\CompanyContextResolver;
use Illuminate\Support\Facades\DB;

final class AccountingAccess
{
    public static function assert(CompanyContext $context, string $permission = 'accounting.voucher.post'): void
    {
        $resolver = app(CompanyContextResolver::class);
        $resolver->forActor($context);
        $actor = auth()->id();
        if ($resolver->canManageFinancialYears($actor, $context->companyId)) {
            return;
        }
        $user = auth()->user();
        $allowed = $user
            && app(\App\Services\Platform\PermissionResolverService::class)
                ->userHasPermission($user, $permission, $context->companyId);
        if (!$allowed) {
            throw new \Illuminate\Auth\Access\AuthorizationException('Accounting permission required.');
        }
    }
}
