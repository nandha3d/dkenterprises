<?php

namespace App\Http\Middleware;

use Illuminate\Auth\Middleware\Authenticate as Middleware;

class Authenticate extends Middleware
{
    /**
     * Get the path the user should be redirected to when they are not authenticated.
     *
     * @param  \Illuminate\Http\Request  $request
     * @return string|null
     */
    protected function redirectTo($request)
    {
        $configuredDb = config('database.connections.' . config('database.default', 'mysql') . '.database');
        if (!config('database.connections.zoloerp_landlord')
            && empty($configuredDb)
            && \Illuminate\Support\Facades\Route::has('install-step-1')) {
            return route('install-step-1');
        }
        if (!$request->expectsJson()) {
            return route('login');
        }
    }
}