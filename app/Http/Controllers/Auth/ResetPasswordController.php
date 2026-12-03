<?php

namespace App\Http\Controllers\Auth;

use App\Http\Controllers\Controller;
use Illuminate\Auth\Events\PasswordReset;
use Illuminate\Foundation\Auth\ResetsPasswords;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Str;

class ResetPasswordController extends Controller
{
    use ResetsPasswords;

    /**
     * Where to redirect users after resetting their password.
     *
     * @var string
     */
    protected $redirectTo = '/company/select';

    public function __construct()
    {
        $this->middleware('guest');
    }

    protected function rules(): array
    {
        return [
            'token' => 'required',
            'email' => 'required|email',
            'password' => 'required|confirmed|min:6',
        ];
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

    public function showResetForm(Request $request, $token = null)
    {
        return view('backend.auth.passwords.reset', [
            'token' => $token,
            'email' => $request->email,
            'general_setting' => $this->resolveGeneralSetting(),
        ]);
    }

    /**
     * Reset the user's password, revoke prior API tokens, and clear stale company context.
     */
    protected function resetPassword($user, $password): void
    {
        $user->password = Hash::make($password);
        $user->setRememberToken(Str::random(60));
        $user->save();

        if (method_exists($user, 'tokens')) {
            $user->tokens()->delete();
        }

        event(new PasswordReset($user));

        $this->guard()->login($user);
        session()->forget(['company_id', 'branch_id', 'financial_year_id']);
    }
}
