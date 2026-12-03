<?php

namespace App\Http\Controllers\Auth;

use App\Http\Controllers\Controller;
use App\Traits\MailInfo;
use Illuminate\Foundation\Auth\SendsPasswordResetEmails;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Password;

class ForgotPasswordController extends Controller
{
    use SendsPasswordResetEmails;
    use MailInfo;

    public function __construct()
    {
        $this->middleware('guest');
    }

    /**
     * Load general setting safely without caching null.
     */
    private function resolveGeneralSetting(): object
    {
        $general_setting = Cache::get('general_setting');
        if (!$general_setting) {
            try {
                $general_setting = DB::table('general_settings')->latest()->first();
                if ($general_setting) {
                    Cache::put('general_setting', $general_setting, 60 * 60 * 24 * 365);
                }
            } catch (\Throwable) {
                $general_setting = null;
            }
        }

        return $general_setting ?? (object) [
            'site_title' => 'DK Enterprises',
            'site_logo' => '',
            'developed_by' => 'DK Enterprises',
            'font_css' => null,
            'auth_css' => null,
            'disable_forgot_password' => 0,
            'disable_signup' => 1,
        ];
    }

    /**
     * Show the forgot password request form.
     */
    public function showLinkRequestForm()
    {
        $general_setting = $this->resolveGeneralSetting();
        return view('backend.auth.passwords.email', compact('general_setting'));
    }

    /**
     * Send password reset link using DB Mail Settings or .env fallback.
     */
    public function sendResetLinkEmail(Request $request)
    {
        $this->validateEmail($request);

        if (!$this->configureActiveMailTransport()) {
            return back()
                ->withInput($request->only('email'))
                ->withErrors(['email' => __('db.Mail settings are not configured. Please contact the administrator.')]);
        }

        try {
            $response = $this->broker()->sendResetLink(
                $this->credentials($request)
            );

            return $response === Password::RESET_LINK_SENT
                ? $this->sendResetLinkResponse($request, $response)
                : $this->sendResetLinkFailedResponse($request, $response);
        } catch (\Throwable $e) {
            Log::error('Password reset email dispatch failed', [
                'email' => $request->input('email'),
                'error' => $e->getMessage(),
            ]);

            return back()
                ->withInput($request->only('email'))
                ->withErrors([
                    'email' => 'Unable to send password reset email right now. Please contact your administrator to verify Mail Settings.',
                ]);
        }
    }
}
