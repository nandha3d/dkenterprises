<?php

namespace Tests\Feature;

use App\Models\User;
use App\Support\StaffIdentityResolver;
use Illuminate\Foundation\Testing\DatabaseTransactions;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Tests\TestCase;

class AuthLogoutAndHrmAttendanceTest extends TestCase
{
    use DatabaseTransactions;

    public function test_mobile_login_logout_relogin_across_roles_and_push_token(): void
    {
        if (!Schema::hasTable('users') || !DB::table('companies')->where('status', 'active')->exists()) {
            $this->markTestSkipped('No active companies seeded in database.');
        }

        StaffIdentityResolver::ensureCanonicalMobileUsers();

        $credentials = [
            ['username' => 'admin', 'password' => 'admin', 'expected_role' => 'superAdmin'],
            ['username' => 'driver', 'password' => 'driver123', 'expected_role' => 'deliveryDriver'],
            ['username' => 'tanker_driver', 'password' => 'driver123', 'expected_role' => 'tankerDriver'],
            ['username' => 'cashier', 'password' => 'cashier123', 'expected_role' => 'cashier'],
            ['username' => 'agent', 'password' => 'agent123', 'expected_role' => 'fieldAgent'],
        ];

        foreach ($credentials as $cred) {
            $login = $this->postJson('/api/v1/mobile/login', [
                'username' => $cred['username'],
                'password' => $cred['password'],
            ]);

            $login->assertStatus(200)->assertJsonPath('success', true);
            $token = (string) $login->json('data.token');
            $this->assertNotEmpty($token);
            $this->assertEquals($cred['expected_role'], $login->json('data.role'));
            $this->assertNotEmpty($login->json('data.companies'));

            $me = $this->withHeader('Authorization', "Bearer {$token}")
                ->getJson('/api/v1/me');
            $me->assertStatus(200)->assertJsonPath('success', true);

            $push = $this->withHeader('Authorization', "Bearer {$token}")
                ->postJson('/api/v1/devices/push-token', [
                    'device_token' => 'test-device-token',
                    'platform' => 'android',
                ]);
            $push->assertStatus(200)->assertJsonPath('data.registered', true);

            $logout = $this->withHeader('Authorization', "Bearer {$token}")
                ->postJson('/api/v1/auth/logout');
            $logout->assertStatus(200);

            $this->app['auth']->forgetGuards();
        }
    }

    public function test_attendance_status_checkin_and_checkout_succeed_without_sql_errors(): void
    {
        $companyId = (int) (DB::table('companies')->where('status', 'active')->orderBy('id')->value('id') ?? 0);
        if ($companyId <= 0) {
            $this->markTestSkipped('No active company available.');
        }

        StaffIdentityResolver::ensureCanonicalMobileUsers();
        $user = User::whereRaw('LOWER(name) = ?', ['admin'])->where('is_deleted', false)->firstOrFail();
        $token = $user->createToken('test-att-token')->plainTextToken;

        $status = $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $companyId)
            ->getJson('/api/v1/hrm/attendance/status');
        $status->assertStatus(200)->assertJsonPath('success', true);

        $checkIn = $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $companyId)
            ->postJson('/api/v1/hrm/attendance/check-in', [
                'latitude' => 11.3413,
                'longitude' => 77.7174,
                'note' => 'Automated regression check-in',
            ]);
        $checkIn->assertStatus(201)->assertJsonPath('success', true);

        $checkOut = $this->withHeader('Authorization', "Bearer {$token}")
            ->withHeader('X-Company-ID', (string) $companyId)
            ->postJson('/api/v1/hrm/attendance/check-out', [
                'latitude' => 11.3413,
                'longitude' => 77.7174,
                'note' => 'Automated regression check-out',
            ]);
        $checkOut->assertStatus(200)->assertJsonPath('success', true);
    }
}
