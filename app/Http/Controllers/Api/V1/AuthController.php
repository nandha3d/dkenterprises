<?php

namespace App\Http\Controllers\Api\V1;

use App\Models\User;
use App\Traits\MailInfo;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Password;
use Illuminate\Support\Facades\Validator;

class AuthController extends BaseApiController
{
    use MailInfo;

    /**
     * Authenticate user and issue Sanctum token.
     */
    public function login(Request $request): JsonResponse
    {
        $validator = Validator::make($request->all(), [
            'name' => 'required_without_all:email,username|string',
            'username' => 'required_without_all:email,name|string',
            'email' => 'required_without_all:name,username|string',
            'password' => 'required|string',
        ]);

        if ($validator->fails()) {
            return $this->sendError('Validation Error', $validator->errors(), 422);
        }

        $identifier = trim((string) ($request->input('username') ?? $request->input('name') ?? $request->input('email') ?? ''));
        $lowerIdentifier = strtolower($identifier);
        $user = User::where(function ($q) use ($identifier, $lowerIdentifier) {
            $q->whereRaw('LOWER(name) = ?', [$lowerIdentifier])
                ->orWhereRaw('LOWER(email) = ?', [$lowerIdentifier])
                ->orWhere('phone', $identifier);
        })->where('is_active', true)->where('is_deleted', false)->first();

        if (!$user || !Hash::check($request->password, $user->password)) {
            return $this->sendError('Unauthorized', ['credentials' => 'Invalid username/email or password.'], 401);
        }

        $tokenName = $request->input('device_name', 'ERP-API-Client');
        $token = $user->createToken($tokenName)->plainTextToken;

        return $this->sendResponse([
            'token' => $token,
            'token_type' => 'Bearer',
            'user' => [
                'id' => $user->id,
                'name' => $user->name,
                'email' => $user->email,
                'phone' => $user->phone,
                'role_id' => $user->role_id,
                'warehouse_id' => $user->warehouse_id,
                'biller_id' => $user->biller_id,
            ]
        ], 'Authenticated successfully');
    }

    /**
     * Request a password reset link by email, username, or phone.
     */
    public function forgotPassword(Request $request): JsonResponse
    {
        $validator = Validator::make($request->all(), [
            'email' => 'required_without:identifier|string|max:255',
            'identifier' => 'required_without:email|string|max:255',
        ]);

        if ($validator->fails()) {
            return $this->sendError('Validation Error', $validator->errors(), 422);
        }

        $raw = trim((string) ($request->input('identifier') ?? $request->input('email') ?? ''));
        $lower = strtolower($raw);

        $user = User::where(function ($q) use ($raw, $lower) {
            $q->whereRaw('LOWER(email) = ?', [$lower])
                ->orWhereRaw('LOWER(name) = ?', [$lower])
                ->orWhere('phone', $raw);
        })->where('is_active', true)->where('is_deleted', false)->first();

        if (!$user || !filter_var((string) $user->email, FILTER_VALIDATE_EMAIL)) {
            return $this->sendError(
                'No active account with a valid recovery email was found. Contact your ERP Administrator to reset your password.',
                ['email' => ['No valid account email found for this user.']],
                422
            );
        }

        if (!$this->configureActiveMailTransport()) {
            return $this->sendError(
                'Mail server is not configured yet. Please ask your ERP Administrator to reset your password from Settings -> Users or configure Mail Settings.',
                ['mail' => ['Mail transport is not configured.']],
                503
            );
        }

        try {
            $status = Password::broker()->sendResetLink(['email' => $user->email]);
            if ($status === Password::RESET_LINK_SENT) {
                return $this->sendResponse([
                    'email_hint' => $this->maskEmail((string) $user->email),
                ], 'Password reset link has been sent to your registered email address.');
            }

            return $this->sendError(__($status), ['email' => [__($status)]], 422);
        } catch (\Throwable $e) {
            Log::error('Mobile API forgotPassword failed', [
                'user_id' => $user->id,
                'error' => $e->getMessage(),
            ]);

            return $this->sendError(
                'Unable to send password reset email right now. Please contact your ERP Administrator.',
                ['mail' => ['SMTP delivery error.']],
                503
            );
        }
    }

    /**
     * Change the authenticated user's password and revoke other Sanctum tokens.
     */
    public function changePassword(Request $request): JsonResponse
    {
        $validator = Validator::make($request->all(), [
            'current_password' => 'required|string',
            'password' => 'required|string|min:6|confirmed',
        ]);

        if ($validator->fails()) {
            return $this->sendError('Validation Error', $validator->errors(), 422);
        }

        $user = $request->user();
        if (!$user || !Hash::check((string) $request->input('current_password'), (string) $user->password)) {
            return $this->sendError('Current password is incorrect.', ['current_password' => ['Current password does not match.']], 422);
        }

        $user->password = Hash::make((string) $request->input('password'));
        $user->save();

        $currentTokenId = $user->currentAccessToken()?->id;
        $user->tokens()
            ->when($currentTokenId, fn ($q) => $q->where('id', '!=', $currentTokenId))
            ->delete();

        return $this->sendResponse([], 'Password changed successfully.');
    }

    /**
     * Get profile of authenticated API user.
     */
    public function me(Request $request): JsonResponse
    {
        $user = $request->user();
        return $this->sendResponse([
            'id' => $user->id,
            'name' => $user->name,
            'email' => $user->email,
            'phone' => $user->phone,
            'company_name' => $user->company_name,
            'role_id' => $user->role_id,
            'warehouse_id' => $user->warehouse_id,
            'biller_id' => $user->biller_id,
        ], 'User profile retrieved');
    }

    /**
     * Revoke current token.
     */
    public function logout(Request $request): JsonResponse
    {
        $request->user()?->currentAccessToken()?->delete();
        return $this->sendResponse([], 'Logged out successfully');
    }

    private function maskEmail(string $email): string
    {
        if (!str_contains($email, '@')) {
            return '***';
        }
        [$local, $domain] = explode('@', $email, 2);
        $prefix = substr($local, 0, min(2, strlen($local)));
        return $prefix . '***@' . $domain;
    }
}
