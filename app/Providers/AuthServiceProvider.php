<?php

namespace App\Providers;

use Illuminate\Support\Facades\Gate;
use Illuminate\Foundation\Support\Providers\AuthServiceProvider as ServiceProvider;

class AuthServiceProvider extends ServiceProvider
{
    /**
     * The policy mappings for the application.
     *
     * @var array
     */
    protected $policies = [
        'App\Model' => 'App\Policies\ModelPolicy',
    ];

    /**
     * Register any authentication / authorization services.
     *
     * @return void
     */
    public function boot()
    {
        $this->registerPolicies();

        // Super-admin, role & staff override permission resolution for zoloERP Pro
        Gate::before(function ($user, $ability) {
            try {
                if (app(\App\Services\Platform\PermissionResolverService::class)->userHasPermission($user, (string) $ability)) {
                    return true;
                }
            } catch (\Throwable $e) {
                return null;
            }
            return null;
        });
    }
}
