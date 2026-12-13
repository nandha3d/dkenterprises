<?php

namespace App\Services\Hrm;

use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

class DailyAttendanceSummaryService
{
    /**
     * Summarize company (and optional branch) attendance for a single calendar date (YYYY-MM-DD),
     * normalizing both legacy Web rows (int status 1/0, string leaves 'Approved') and Mobile rows.
     */
    public function summaryForDate(int $companyId, ?int $branchId, string $dateYmd): array
    {
        $empQuery = DB::table('employees as e')
            ->leftJoin('departments as d', 'd.id', '=', 'e.department_id')
            ->leftJoin('designations as g', 'g.id', '=', 'e.designation_id')
            ->where('e.company_id', $companyId)
            ->where('e.is_active', true);

        if ($branchId !== null && Schema::hasColumn('employees', 'branch_id')) {
            $empQuery->where(function ($q) use ($branchId) {
                $q->where('e.branch_id', $branchId)->orWhereNull('e.branch_id');
            });
        }

        $employees = $empQuery
            ->select(
                'e.id',
                'e.user_id',
                'e.name',
                'e.staff_id as employee_code',
                'd.name as department_name',
                'g.name as designation_name'
            )
            ->orderBy('e.name')
            ->get();

        $empIds = $employees->pluck('id')->all();
        if (empty($empIds)) {
            return [
                'date' => $dateYmd,
                'branch_id' => $branchId,
                'counts' => [
                    'total_staff' => 0,
                    'present_count' => 0,
                    'on_time_count' => 0,
                    'late_count' => 0,
                    'on_leave_count' => 0,
                    'absent_count' => 0,
                ],
                'present' => [],
                'late' => [],
                'on_leave' => [],
                'absent' => [],
            ];
        }

        $attendanceRows = Schema::hasTable('attendances')
            ? DB::table('attendances')
                ->whereDate('date', $dateYmd)
                ->whereIn('employee_id', $empIds)
                ->orderBy('id')
                ->get()
                ->keyBy('employee_id')
            : collect();

        $leaveRows = collect();
        if (Schema::hasTable('leaves')) {
            $hasLeaveTypeId = Schema::hasColumn('leaves', 'leave_type_id') && Schema::hasTable('leave_types');
            $hasLeaveTypesCol = Schema::hasColumn('leaves', 'leave_types');
            $leaveQuery = DB::table('leaves as l')
                ->whereIn('l.employee_id', $empIds)
                ->whereIn('l.status', ['1', 1, 'Approved', 'approved'])
                ->whereDate('l.start_date', '<=', $dateYmd)
                ->whereDate('l.end_date', '>=', $dateYmd);

            if ($hasLeaveTypeId) {
                $leaveQuery->leftJoin('leave_types as lt', 'lt.id', '=', 'l.leave_type_id')
                    ->select('l.employee_id', 'lt.name as leave_type_name');
            } elseif ($hasLeaveTypesCol) {
                $leaveQuery->select('l.employee_id', 'l.leave_types as leave_type_name');
            } else {
                $leaveQuery->select('l.employee_id', DB::raw("'Approved Leave' as leave_type_name"));
            }
            $leaveRows = $leaveQuery->get()->keyBy('employee_id');
        }

        $present = [];
        $late = [];
        $onLeave = [];
        $absent = [];
        $onTimeCount = 0;

        foreach ($employees as $emp) {
            $att = $attendanceRows->get($emp->id);
            $leave = $leaveRows->get($emp->id);

            $attStatusRaw = $att ? strtolower(trim((string) ($att->attendance_status ?? ''))) : '';
            $hasCheckin = $att && !empty($att->checkin) && $att->checkin !== '00:00:00';
            $isMarkedPresent = $att && (
                in_array($attStatusRaw, ['present', 'late', 'half_day'], true)
                || ($attStatusRaw === '' && $hasCheckin)
            );

            $basePerson = [
                'employee_id' => (int) $emp->id,
                'user_id' => $emp->user_id ? (int) $emp->user_id : null,
                'employee_code' => $emp->employee_code ?? '',
                'name' => (string) $emp->name,
                'department' => $emp->department_name ?? '',
                'designation' => $emp->designation_name ?? '',
            ];

            if ($isMarkedPresent) {
                $isLate = (bool) ($att->is_late ?? false)
                    || $attStatusRaw === 'late'
                    || ($attStatusRaw === '' && (int) ($att->status ?? 1) === 0);

                $row = array_merge($basePerson, [
                    'checkin' => $att->checkin ?? null,
                    'checkout' => ($att->checkout && $att->checkout !== '00:00:00') ? $att->checkout : null,
                    'status' => $attStatusRaw !== '' ? $attStatusRaw : ($isLate ? 'late' : 'present'),
                    'source' => $att->source ?? 'web',
                    'is_late' => $isLate,
                    'late_minutes' => (int) ($att->late_minutes ?? 0),
                    'auto_geofence_checkin' => (bool) ($att->auto_geofence_checkin ?? false),
                    'auto_geofence_checkout' => (bool) ($att->auto_geofence_checkout ?? false),
                    'leave_type' => null,
                ]);

                $present[] = $row;
                if ($isLate) {
                    $late[] = $row;
                } else {
                    $onTimeCount++;
                }
            } elseif ($leave && $attStatusRaw !== 'absent') {
                $onLeave[] = array_merge($basePerson, [
                    'checkin' => null,
                    'checkout' => null,
                    'status' => 'on_leave',
                    'source' => 'leave',
                    'is_late' => false,
                    'late_minutes' => 0,
                    'auto_geofence_checkin' => false,
                    'auto_geofence_checkout' => false,
                    'leave_type' => $leave->leave_type_name ?? 'Approved Leave',
                ]);
            } else {
                $absent[] = array_merge($basePerson, [
                    'checkin' => null,
                    'checkout' => null,
                    'status' => 'absent',
                    'source' => $att->source ?? 'system',
                    'is_late' => false,
                    'late_minutes' => 0,
                    'auto_geofence_checkin' => false,
                    'auto_geofence_checkout' => false,
                    'leave_type' => null,
                ]);
            }
        }

        return [
            'date' => $dateYmd,
            'branch_id' => $branchId,
            'counts' => [
                'total_staff' => count($employees),
                'present_count' => count($present),
                'on_time_count' => $onTimeCount,
                'late_count' => count($late),
                'on_leave_count' => count($onLeave),
                'absent_count' => count($absent),
            ],
            'present' => $present,
            'late' => $late,
            'on_leave' => $onLeave,
            'absent' => $absent,
        ];
    }
}
