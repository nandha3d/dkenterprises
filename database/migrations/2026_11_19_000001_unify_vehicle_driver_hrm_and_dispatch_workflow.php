<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // 1. Unified Fleet Vehicles (Truck, Auto, Tanker, Can Vehicle) on water_tankers
        if (Schema::hasTable('water_tankers')) {
            Schema::table('water_tankers', function (Blueprint $table) {
                if (!Schema::hasColumn('water_tankers', 'company_id')) {
                    $table->unsignedBigInteger('company_id')->nullable()->index();
                }
                if (!Schema::hasColumn('water_tankers', 'vehicle_type')) {
                    $table->string('vehicle_type', 32)->default('tanker')->index();
                }
                if (!Schema::hasColumn('water_tankers', 'capacity_value')) {
                    $table->decimal('capacity_value', 12, 2)->nullable();
                }
                if (!Schema::hasColumn('water_tankers', 'capacity_unit')) {
                    $table->string('capacity_unit', 24)->default('KL');
                }
                if (!Schema::hasColumn('water_tankers', 'gps_tracker_id')) {
                    $table->string('gps_tracker_id', 80)->nullable()->index();
                }
                if (!Schema::hasColumn('water_tankers', 'fuel_type')) {
                    $table->string('fuel_type', 32)->default('diesel');
                }
                if (!Schema::hasColumn('water_tankers', 'availability_status')) {
                    $table->string('availability_status', 32)->default('available')->index();
                }
                if (!Schema::hasColumn('water_tankers', 'driver_user_id')) {
                    $table->unsignedBigInteger('driver_user_id')->nullable()->index();
                }
                if (!Schema::hasColumn('water_tankers', 'driver_employee_id')) {
                    $table->unsignedInteger('driver_employee_id')->nullable()->index();
                }
                if (!Schema::hasColumn('water_tankers', 'default_route_id')) {
                    $table->unsignedBigInteger('default_route_id')->nullable()->index();
                }
                if (!Schema::hasColumn('water_tankers', 'notes')) {
                    $table->text('notes')->nullable();
                }
            });

            if (Schema::hasColumn('water_tankers', 'capacity_kl') && Schema::hasColumn('water_tankers', 'capacity_value')) {
                DB::table('water_tankers')
                    ->whereNull('capacity_value')
                    ->update(['capacity_value' => DB::raw('capacity_kl')]);
            }
        }

        // 2. Water Can Routes alignment with Vehicles & HRM Drivers
        if (Schema::hasTable('water_can_routes')) {
            Schema::table('water_can_routes', function (Blueprint $table) {
                if (!Schema::hasColumn('water_can_routes', 'company_id')) {
                    $table->unsignedBigInteger('company_id')->nullable()->index();
                }
                if (!Schema::hasColumn('water_can_routes', 'vehicle_id')) {
                    $table->unsignedBigInteger('vehicle_id')->nullable()->index();
                }
                if (!Schema::hasColumn('water_can_routes', 'vehicle_type')) {
                    $table->string('vehicle_type', 32)->default('can_vehicle');
                }
                if (!Schema::hasColumn('water_can_routes', 'driver_user_id')) {
                    $table->unsignedBigInteger('driver_user_id')->nullable()->index();
                }
                if (!Schema::hasColumn('water_can_routes', 'driver_employee_id')) {
                    $table->unsignedInteger('driver_employee_id')->nullable()->index();
                }
                if (!Schema::hasColumn('water_can_routes', 'gps_tracker_id')) {
                    $table->string('gps_tracker_id', 80)->nullable();
                }
                if (!Schema::hasColumn('water_can_routes', 'fuel_type')) {
                    $table->string('fuel_type', 32)->default('diesel');
                }
                if (!Schema::hasColumn('water_can_routes', 'availability_status')) {
                    $table->string('availability_status', 32)->default('available');
                }
                if (!Schema::hasColumn('water_can_routes', 'latitude')) {
                    $table->decimal('latitude', 10, 7)->nullable();
                }
                if (!Schema::hasColumn('water_can_routes', 'longitude')) {
                    $table->decimal('longitude', 10, 7)->nullable();
                }
                if (!Schema::hasColumn('water_can_routes', 'current_speed')) {
                    $table->integer('current_speed')->default(0);
                }
                if (!Schema::hasColumn('water_can_routes', 'last_ping_at')) {
                    $table->timestamp('last_ping_at')->nullable();
                }
            });
        }

        // 3. Make order foreign references nullable where orders can arrive before vehicle assignment
        if (Schema::hasTable('water_tanker_trips')) {
            if (!Schema::hasColumn('water_tanker_trips', 'company_id')) {
                Schema::table('water_tanker_trips', function (Blueprint $table) {
                    $table->unsignedBigInteger('company_id')->nullable()->index();
                });
            }
            if (Schema::hasColumn('water_tanker_trips', 'tanker_id')) {
                try {
                    Schema::table('water_tanker_trips', function (Blueprint $table) {
                        $table->unsignedBigInteger('tanker_id')->nullable()->change();
                    });
                } catch (\Throwable $e) {
                    // Preserve compatibility when partial SQLite test fixtures lack alter support
                }
            }
        }

        if (Schema::hasTable('water_can_deliveries')) {
            if (!Schema::hasColumn('water_can_deliveries', 'company_id')) {
                Schema::table('water_can_deliveries', function (Blueprint $table) {
                    $table->unsignedBigInteger('company_id')->nullable()->index();
                });
            }
            if (Schema::hasColumn('water_can_deliveries', 'route_id')) {
                try {
                    Schema::table('water_can_deliveries', function (Blueprint $table) {
                        $table->unsignedBigInteger('route_id')->nullable()->change();
                    });
                } catch (\Throwable $e) {
                    // Preserve compatibility when partial SQLite test fixtures lack alter support
                }
            }
        }

        if (Schema::hasTable('deliveries')) {
            Schema::table('deliveries', function (Blueprint $table) {
                if (!Schema::hasColumn('deliveries', 'company_id')) {
                    $table->unsignedBigInteger('company_id')->nullable()->index();
                }
                if (!Schema::hasColumn('deliveries', 'sales_order_id')) {
                    $table->unsignedBigInteger('sales_order_id')->nullable()->index();
                }
            });
        }

        // 4. Two-step dispatch columns across all customer order & delivery tables
        foreach (['water_tanker_trips', 'water_can_deliveries', 'sales_orders', 'deliveries', 'delivery_schedules'] as $orderTable) {
            if (!Schema::hasTable($orderTable)) {
                continue;
            }
            Schema::table($orderTable, function (Blueprint $table) use ($orderTable) {
                if (!Schema::hasColumn($orderTable, 'vehicle_id')) {
                    $table->unsignedBigInteger('vehicle_id')->nullable()->index();
                }
                if (!Schema::hasColumn($orderTable, 'vehicle_type')) {
                    $table->string('vehicle_type', 32)->nullable();
                }
                if (!Schema::hasColumn($orderTable, 'vehicle_number_snapshot')) {
                    $table->string('vehicle_number_snapshot', 80)->nullable();
                }
                if (!Schema::hasColumn($orderTable, 'driver_user_id')) {
                    $table->unsignedBigInteger('driver_user_id')->nullable()->index();
                }
                if (!Schema::hasColumn($orderTable, 'driver_employee_id')) {
                    $table->unsignedInteger('driver_employee_id')->nullable()->index();
                }
                if (!Schema::hasColumn($orderTable, 'driver_name_snapshot')) {
                    $table->string('driver_name_snapshot', 150)->nullable();
                }
                if (!Schema::hasColumn($orderTable, 'driver_phone_snapshot')) {
                    $table->string('driver_phone_snapshot', 40)->nullable();
                }
                if (!Schema::hasColumn($orderTable, 'vehicle_assigned_at')) {
                    $table->timestamp('vehicle_assigned_at')->nullable();
                }
                if (!Schema::hasColumn($orderTable, 'vehicle_assigned_by')) {
                    $table->unsignedBigInteger('vehicle_assigned_by')->nullable();
                }
                if (!Schema::hasColumn($orderTable, 'driver_assigned_at')) {
                    $table->timestamp('driver_assigned_at')->nullable();
                }
                if (!Schema::hasColumn($orderTable, 'driver_assigned_by')) {
                    $table->unsignedBigInteger('driver_assigned_by')->nullable();
                }
                if (!Schema::hasColumn($orderTable, 'dispatch_stage')) {
                    $table->string('dispatch_stage', 32)->default('pending_vehicle')->index();
                }
            });
        }

        // Backfill tanker_id -> vehicle_id on existing trips/schedules when missing
        if (Schema::hasTable('water_tanker_trips') && Schema::hasColumn('water_tanker_trips', 'tanker_id') && Schema::hasColumn('water_tanker_trips', 'vehicle_id')) {
            DB::table('water_tanker_trips')
                ->whereNotNull('tanker_id')
                ->whereNull('vehicle_id')
                ->update([
                    'vehicle_id' => DB::raw('tanker_id'),
                    'dispatch_stage' => 'vehicle_assigned',
                ]);
        }

        // 5. Vehicle & Driver metadata propagation onto Sales & Delivery Challans
        foreach (['sales', 'delivery_challans'] as $docTable) {
            if (!Schema::hasTable($docTable)) {
                continue;
            }
            Schema::table($docTable, function (Blueprint $table) use ($docTable) {
                if (!Schema::hasColumn($docTable, 'vehicle_id')) {
                    $table->unsignedBigInteger('vehicle_id')->nullable()->index();
                }
                if (!Schema::hasColumn($docTable, 'vehicle_type')) {
                    $table->string('vehicle_type', 32)->nullable();
                }
                if (!Schema::hasColumn($docTable, 'vehicle_number')) {
                    $table->string('vehicle_number', 80)->nullable();
                }
                if (!Schema::hasColumn($docTable, 'driver_user_id')) {
                    $table->unsignedBigInteger('driver_user_id')->nullable()->index();
                }
                if (!Schema::hasColumn($docTable, 'driver_employee_id')) {
                    $table->unsignedInteger('driver_employee_id')->nullable()->index();
                }
                if (!Schema::hasColumn($docTable, 'driver_name')) {
                    $table->string('driver_name', 150)->nullable();
                }
                if (!Schema::hasColumn($docTable, 'driver_phone')) {
                    $table->string('driver_phone', 40)->nullable();
                }
            });
        }

        // 6. HRM Employee Driver Configuration columns
        if (Schema::hasTable('designations')) {
            try {
                Schema::table('designations', function (Blueprint $table) {
                    $table->dropUnique('designations_name_unique');
                });
            } catch (\Throwable $e) {
            }
        }
        if (Schema::hasTable('departments')) {
            try {
                Schema::table('departments', function (Blueprint $table) {
                    $table->dropUnique('departments_name_unique');
                });
            } catch (\Throwable $e) {
            }
        }

        if (Schema::hasTable('employees')) {
            Schema::table('employees', function (Blueprint $table) {
                if (!Schema::hasColumn('employees', 'role_id')) {
                    $table->unsignedInteger('role_id')->nullable()->index();
                }
                if (!Schema::hasColumn('employees', 'assigned_vehicle_type')) {
                    $table->string('assigned_vehicle_type', 32)->nullable();
                }
                if (!Schema::hasColumn('employees', 'license_number')) {
                    $table->string('license_number', 64)->nullable();
                }
                if (!Schema::hasColumn('employees', 'license_expiry_date')) {
                    $table->date('license_expiry_date')->nullable();
                }
                if (!Schema::hasColumn('employees', 'default_vehicle_id')) {
                    $table->unsignedBigInteger('default_vehicle_id')->nullable()->index();
                }
                if (!Schema::hasColumn('employees', 'driver_allowance_rate')) {
                    $table->decimal('driver_allowance_rate', 12, 2)->default(0);
                }
                if (!Schema::hasColumn('employees', 'driver_allowance_type')) {
                    $table->string('driver_allowance_type', 24)->default('per_trip');
                }
            });
        }

        // 7. Attendance & Geofence / Status columns for Payroll & Availability
        if (Schema::hasTable('attendances')) {
            Schema::table('attendances', function (Blueprint $table) {
                if (!Schema::hasColumn('attendances', 'company_id')) {
                    $table->unsignedBigInteger('company_id')->nullable()->index();
                }
                if (!Schema::hasColumn('attendances', 'attendance_status')) {
                    $table->string('attendance_status', 24)->nullable();
                }
                if (!Schema::hasColumn('attendances', 'source')) {
                    $table->string('source', 24)->default('web');
                }
                if (!Schema::hasColumn('attendances', 'is_late')) {
                    $table->boolean('is_late')->default(false);
                }
                if (!Schema::hasColumn('attendances', 'is_early_leave')) {
                    $table->boolean('is_early_leave')->default(false);
                }
                if (!Schema::hasColumn('attendances', 'late_minutes')) {
                    $table->integer('late_minutes')->default(0);
                }
                if (!Schema::hasColumn('attendances', 'worked_minutes')) {
                    $table->integer('worked_minutes')->nullable();
                }
                if (!Schema::hasColumn('attendances', 'latitude')) {
                    $table->decimal('latitude', 10, 7)->nullable();
                }
                if (!Schema::hasColumn('attendances', 'longitude')) {
                    $table->decimal('longitude', 10, 7)->nullable();
                }
                if (!Schema::hasColumn('attendances', 'within_geofence')) {
                    $table->boolean('within_geofence')->nullable();
                }
            });
        }

        // 8. Payroll Calculation & Accounting Breakdown columns
        if (Schema::hasTable('payrolls')) {
            try {
                DB::statement('ALTER TABLE payrolls MODIFY account_id INT NULL');
            } catch (\Throwable $e) {
            }
            Schema::table('payrolls', function (Blueprint $table) {
                if (!Schema::hasColumn('payrolls', 'company_id')) {
                    $table->unsignedBigInteger('company_id')->nullable()->index();
                }
                if (!Schema::hasColumn('payrolls', 'status')) {
                    $table->string('status', 50)->default('draft');
                }
                if (!Schema::hasColumn('payrolls', 'month')) {
                    $table->string('month', 32)->nullable();
                }
                if (!Schema::hasColumn('payrolls', 'amount_array')) {
                    $table->json('amount_array')->nullable();
                }
                if (!Schema::hasColumn('payrolls', 'period_start')) {
                    $table->date('period_start')->nullable();
                }
                if (!Schema::hasColumn('payrolls', 'period_end')) {
                    $table->date('period_end')->nullable();
                }
                if (!Schema::hasColumn('payrolls', 'basic_salary')) {
                    $table->decimal('basic_salary', 12, 2)->default(0);
                }
                if (!Schema::hasColumn('payrolls', 'present_days')) {
                    $table->decimal('present_days', 6, 2)->default(0);
                }
                if (!Schema::hasColumn('payrolls', 'half_days')) {
                    $table->decimal('half_days', 6, 2)->default(0);
                }
                if (!Schema::hasColumn('payrolls', 'absent_days')) {
                    $table->decimal('absent_days', 6, 2)->default(0);
                }
                if (!Schema::hasColumn('payrolls', 'paid_leave_days')) {
                    $table->decimal('paid_leave_days', 6, 2)->default(0);
                }
                if (!Schema::hasColumn('payrolls', 'unpaid_leave_days')) {
                    $table->decimal('unpaid_leave_days', 6, 2)->default(0);
                }
                if (!Schema::hasColumn('payrolls', 'holiday_days')) {
                    $table->decimal('holiday_days', 6, 2)->default(0);
                }
                if (!Schema::hasColumn('payrolls', 'late_count')) {
                    $table->integer('late_count')->default(0);
                }
                if (!Schema::hasColumn('payrolls', 'overtime_hours')) {
                    $table->decimal('overtime_hours', 8, 2)->default(0);
                }
                if (!Schema::hasColumn('payrolls', 'overtime_amount')) {
                    $table->decimal('overtime_amount', 12, 2)->default(0);
                }
                if (!Schema::hasColumn('payrolls', 'trip_allowance_amount')) {
                    $table->decimal('trip_allowance_amount', 12, 2)->default(0);
                }
                if (!Schema::hasColumn('payrolls', 'commission_amount')) {
                    $table->decimal('commission_amount', 12, 2)->default(0);
                }
                if (!Schema::hasColumn('payrolls', 'gross_salary')) {
                    $table->decimal('gross_salary', 12, 2)->default(0);
                }
                if (!Schema::hasColumn('payrolls', 'advance_deduction')) {
                    $table->decimal('advance_deduction', 12, 2)->default(0);
                }
                if (!Schema::hasColumn('payrolls', 'shortage_deduction')) {
                    $table->decimal('shortage_deduction', 12, 2)->default(0);
                }
                if (!Schema::hasColumn('payrolls', 'attendance_deduction')) {
                    $table->decimal('attendance_deduction', 12, 2)->default(0);
                }
                if (!Schema::hasColumn('payrolls', 'total_deductions')) {
                    $table->decimal('total_deductions', 12, 2)->default(0);
                }
                if (!Schema::hasColumn('payrolls', 'net_payable')) {
                    $table->decimal('net_payable', 12, 2)->default(0);
                }
                if (!Schema::hasColumn('payrolls', 'journal_entry_id')) {
                    $table->unsignedBigInteger('journal_entry_id')->nullable()->index();
                }
                if (!Schema::hasColumn('payrolls', 'expense_id')) {
                    $table->unsignedBigInteger('expense_id')->nullable()->index();
                }
                if (!Schema::hasColumn('payrolls', 'breakdown_json')) {
                    $table->json('breakdown_json')->nullable();
                }
            });
        }

        // 9. Employee Transactions (Advances, Loans, Cash Shortages, Bonuses)
        if (!Schema::hasTable('employee_transactions')) {
            Schema::create('employee_transactions', function (Blueprint $table) {
                $table->id();
                $table->unsignedBigInteger('company_id')->nullable()->index();
                $table->unsignedInteger('employee_id')->index();
                $table->date('date')->nullable();
                $table->decimal('amount', 15, 2);
                $table->string('type', 32)->default('debit');
                $table->string('category', 40)->nullable();
                $table->string('reference_type', 80)->nullable();
                $table->unsignedBigInteger('reference_id')->nullable();
                $table->unsignedInteger('payroll_id')->nullable()->index();
                $table->boolean('is_settled')->default(false);
                $table->text('description')->nullable();
                $table->unsignedBigInteger('created_by')->nullable();
                $table->timestamps();
            });
        } else {
            Schema::table('employee_transactions', function (Blueprint $table) {
                if (!Schema::hasColumn('employee_transactions', 'company_id')) {
                    $table->unsignedBigInteger('company_id')->nullable()->index();
                }
                if (!Schema::hasColumn('employee_transactions', 'category')) {
                    $table->string('category', 40)->nullable();
                }
                if (!Schema::hasColumn('employee_transactions', 'reference_type')) {
                    $table->string('reference_type', 80)->nullable();
                }
                if (!Schema::hasColumn('employee_transactions', 'reference_id')) {
                    $table->unsignedBigInteger('reference_id')->nullable();
                }
                if (!Schema::hasColumn('employee_transactions', 'payroll_id')) {
                    $table->unsignedInteger('payroll_id')->nullable()->index();
                }
                if (!Schema::hasColumn('employee_transactions', 'is_settled')) {
                    $table->boolean('is_settled')->default(false);
                }
            });
        }

        // 10. Ensure canonical Driver Roles exist
        if (Schema::hasTable('roles') && Schema::hasColumn('roles', 'name')) {
            $hasGuard = Schema::hasColumn('roles', 'guard_name');
            $hasActive = Schema::hasColumn('roles', 'is_active');
            $hasDesc = Schema::hasColumn('roles', 'description');
            $hasTimestamps = Schema::hasColumn('roles', 'created_at') && Schema::hasColumn('roles', 'updated_at');

            foreach ([
                'Driver' => 'Fleet Truck / Auto / General Delivery Driver',
                'Can Driver' => 'Packaged Drinking Water Can Delivery Vehicle Driver',
                'Tanker Driver' => 'Bulk Water Tanker Lorry Driver',
            ] as $roleName => $desc) {
                $exists = DB::table('roles')->whereRaw('LOWER(name) = ?', [strtolower($roleName)])->exists();
                if ($exists) {
                    $update = [];
                    if ($hasActive) {
                        $update['is_active'] = 1;
                    }
                    if ($hasGuard) {
                        $update['guard_name'] = 'web';
                    }
                    if (!empty($update)) {
                        DB::table('roles')->whereRaw('LOWER(name) = ?', [strtolower($roleName)])->update($update);
                    }
                } else {
                    $row = ['name' => $roleName];
                    if ($hasGuard) {
                        $row['guard_name'] = 'web';
                    }
                    if ($hasActive) {
                        $row['is_active'] = 1;
                    }
                    if ($hasDesc) {
                        $row['description'] = $desc;
                    }
                    if ($hasTimestamps) {
                        $row['created_at'] = now();
                        $row['updated_at'] = now();
                    }
                    DB::table('roles')->insert($row);
                }
            }

            if (app()->bound('cache')) {
                try {
                    app('cache')->forget('spatie.permission.cache');
                } catch (\Throwable $e) {
                }
            }
        }
    }

    public function down(): void
    {
        // Forward-compatible unification migration; retain operational dispatch and HRM history.
    }
};
