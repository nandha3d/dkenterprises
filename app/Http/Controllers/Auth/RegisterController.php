<?php

namespace App\Http\Controllers\Auth;

use App\Http\Controllers\Controller;
use App\Models\Biller;
use App\Models\Customer;
use App\Models\CustomerGroup;
use App\Models\Roles;
use App\Models\User;
use App\Models\Warehouse;
use Illuminate\Auth\Events\Registered;
use Illuminate\Foundation\Auth\RegistersUsers;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Validator;
use Illuminate\Validation\Rule;

class RegisterController extends Controller
{
    use RegistersUsers;

    protected $redirectTo = '/login';

    public function __construct()
    {
        $this->middleware('guest');
    }

    private function isSignupDisabled(): bool
    {
        try {
            return (int) (DB::table('general_settings')->latest()->value('disable_signup') ?? 0) === 1;
        } catch (\Throwable) {
            return false;
        }
    }

    /**
     * Show the application registration form when self-signup is enabled.
     */
    public function showRegistrationForm()
    {
        if ($this->isSignupDisabled()) {
            return redirect()->route('login')->with('not_permitted', 'Public registration is disabled by administrator.');
        }

        $lims_role_list = Roles::where('is_active', true)->where('id', '>', 2)->get();
        $lims_customer_group_list = CustomerGroup::where('is_active', true)->get();
        $lims_biller_list = Biller::where('is_active', true)->get();
        $lims_warehouse_list = Warehouse::where('is_active', true)->get();
        $numberOfUserAccount = User::where('is_active', true)->count();

        return view('backend.auth.register', compact(
            'lims_role_list',
            'lims_customer_group_list',
            'lims_biller_list',
            'lims_warehouse_list',
            'numberOfUserAccount'
        ));
    }

    /**
     * Register an inactive user without logging in (admin approval required).
     */
    public function register(Request $request)
    {
        if ($this->isSignupDisabled()) {
            return redirect()->route('login')->with('not_permitted', 'Public registration is disabled by administrator.');
        }

        $this->validator($request->all())->validate();

        $user = $this->create($request->all());
        event(new Registered($user));

        return redirect()->route('login')->with(
            'message',
            'Account registered successfully and is pending administrator approval.'
        );
    }

    protected function validator(array $data)
    {
        return Validator::make($data, [
            'name' => 'required|string|max:255|unique:users',
            'email' => [
                'required',
                'email',
                'max:255',
                Rule::unique('users')->where(function ($query) {
                    return $query->where('is_deleted', false);
                }),
            ],
            'role_id' => 'required|integer|gt:2',
            'password' => 'required|string|min:6|confirmed',
        ]);
    }

    protected function create(array $data)
    {
        $user = User::create([
            'name' => $data['name'],
            'email' => $data['email'],
            'phone' => $data['phone_number'] ?? null,
            'company_name' => $data['company_name'] ?? null,
            'role_id' => (int) $data['role_id'],
            'biller_id' => $data['biller_id'] ?? null,
            'warehouse_id' => $data['warehouse_id'] ?? null,
            'is_active' => false,
            'is_deleted' => false,
            'password' => Hash::make($data['password']),
        ]);

        if ((int) $data['role_id'] === 5) {
            $data['name'] = $data['customer_name'];
            $data['user_id'] = $user->id;
            $data['is_active'] = true;
            Customer::create($data);
        }

        return $user;
    }
}
