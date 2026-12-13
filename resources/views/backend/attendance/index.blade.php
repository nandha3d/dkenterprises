@extends('backend.layout.main')
@section('content')
<x-success-message key="message" />
<x-error-message key="not_permitted" />

<x-hrm-command-bar active="attendance">
    @if(!empty($canMarkTeam))
    <button class="btn btn-success" type="button" data-toggle="collapse" data-target="#teamRosterSection" aria-expanded="true" aria-controls="teamRosterSection">
        <i class="fa fa-users"></i> Take Team Attendance
    </button>
    @endif
    <button class="btn btn-secondary" type="button" data-toggle="collapse" data-target="#filterSection" aria-expanded="false" aria-controls="filterSection">
        <i class="fa fa-filter"></i> {{ __('db.Filter') }}
    </button>
    <button class="btn btn-secondary" type="button" data-toggle="collapse" data-target="#importCsv" aria-expanded="false" aria-controls="importCsv">
        <i class="fa fa-upload"></i> {{ __('db.Import CSV') }}
    </button>
    <a href="{{ route('setting.hrm') }}#geofence-config-card" class="btn btn-info">
        <i class="fa fa-map-marker"></i> Geofence Setup
    </a>
    <button class="btn btn-primary" data-toggle="modal" data-target="#createModal">
        <i class="dripicons-plus"></i> {{ __('db.Add Attendance') }}
    </button>
</x-hrm-command-bar>

<section class="section-workspace-view">
    <div class="container-fluid">

        @if(!empty($canMarkTeam))
        <div class="collapse show mb-4" id="teamRosterSection">
            <div class="card border-success shadow-sm" id="team-roster">
                <div class="card-header bg-white d-flex justify-content-between align-items-center">
                    <strong><i class="fa fa-check-square-o text-success mr-1"></i> Delegated Team Attendance Roster ({{ date('d M Y') }})</strong>
                    <small class="text-muted">Authorized staff/cashier can mark all staff in one submit.</small>
                </div>
                <div class="card-body">
                    <form method="POST" action="{{ route('attendances.bulkMark') }}">
                        @csrf
                        <div class="row mb-2 align-items-end">
                            <div class="col-md-3">
                                <label class="small font-weight-bold mb-1">Attendance Date</label>
                                <input type="date" name="date" class="form-control form-control-sm" value="{{ date('Y-m-d') }}" required>
                            </div>
                        </div>
                        <div class="table-responsive">
                            <table class="table table-sm table-bordered mb-2">
                                <thead class="thead-light">
                                    <tr>
                                        <th>Staff Member</th>
                                        <th>Department</th>
                                        <th style="width:170px;">Status</th>
                                        <th style="width:130px;">Check-In</th>
                                        <th>Note</th>
                                    </tr>
                                </thead>
                                <tbody>
                                    @forelse(($teamRoster ?? []) as $member)
                                    <tr>
                                        <td class="font-weight-bold">{{ $member['name'] }}</td>
                                        <td class="small text-muted">{{ $member['department'] ?: '-' }}</td>
                                        <td>
                                            @php $st = $member['status'] ?? 'present'; @endphp
                                            <select name="statuses[{{ $member['employee_id'] }}]" class="form-control form-control-sm">
                                                <option value="present" {{ $st === 'present' ? 'selected' : '' }}>Present</option>
                                                <option value="late" {{ $st === 'late' ? 'selected' : '' }}>Late</option>
                                                <option value="half_day" {{ $st === 'half_day' ? 'selected' : '' }}>Half Day</option>
                                                <option value="absent" {{ $st === 'absent' || $st === 'on_leave' ? 'selected' : '' }}>Absent</option>
                                            </select>
                                        </td>
                                        <td>
                                            <input type="text" name="checkins[{{ $member['employee_id'] }}]" class="form-control form-control-sm" value="{{ $member['checkin'] ?? date('H:i') }}" placeholder="09:00">
                                        </td>
                                        <td>
                                            <input type="text" name="notes[{{ $member['employee_id'] }}]" class="form-control form-control-sm" placeholder="Optional note">
                                        </td>
                                    </tr>
                                    @empty
                                    <tr><td colspan="5" class="text-center text-muted py-2">No active staff records found.</td></tr>
                                    @endforelse
                                </tbody>
                            </table>
                        </div>
                        <div class="text-right">
                            <button type="submit" class="btn btn-success btn-sm"><i class="dripicons-checkmark"></i> Save Team Attendance</button>
                        </div>
                    </form>
                </div>
            </div>
        </div>
        @endif

        <!-- Filter Collapsible -->
        <div class="collapse mb-4" id="filterSection">
            <div class="card border-warning shadow-sm">
                <div class="card-body">
                    <form id="attendanceFilterForm">
                        <div class="row">

                            <!-- Date -->
                            <div class="col-md-3 mb-3">
                                <label>{{ __('db.date') }}</label>
                                <input type="date" name="date" class="form-control" id="filterDate">
                            </div>

                            <!-- Employee -->
                            <div class="col-md-3 mb-3">
                                <label>{{ __('db.Employee') }}</label>
                                <select name="employee_id" class="form-control selectpicker" id="filterEmployee" data-live-search="true" title="Select Employee...">
                                    @foreach($lims_employee_list as $employee)
                                        <option value="{{ $employee->id }}">{{ $employee->name }}</option>
                                    @endforeach
                                </select>
                            </div>

                            <!-- Status -->
                            <div class="col-md-3 mb-3">
                                <label>{{ __('db.Status') }}</label>
                                <select name="status" class="form-control" id="filterStatus">
                                    <option value="">All</option>
                                    <option value="Present">{{ __('db.Present') }}</option>
                                    <option value="Absent">{{ __('db.Absent') }}</option>
                                    <option value="Leave">{{ __('db.Leave') }}</option>
                                </select>
                            </div>

                            <!-- Warehouse -->
                            <div class="col-md-3 mb-3">
                                <label>{{ __('db.Warehouse') }}</label>
                                <select name="warehouse" class="form-control selectpicker" id="filterWarehouse" data-live-search="true" title="Select Warehouse...">
                                    <option value="">All</option>
                                    @foreach($lims_warehouse_list as $warehouse)
                                        <option value="{{ $warehouse->id }}">{{ $warehouse->name }}</option>
                                    @endforeach
                                </select>
                            </div>

                        </div>
                    </form>
                </div>
            </div>
        </div>

        <!-- Import CSV Collapsible -->
        <div class="collapse mb-4" id="importCsv">
            <div class="card border-success shadow-sm">
                <div class="card-body">
                    <form action="{{ route('attendances.importDeviceCsv') }}" method="post" enctype="multipart/form-data">
                        @csrf
                        <div class="row">
                            <div class="col-md-4 mb-3">
                                <label>{{ __('db.Attendance Device Date Format') }}</label>
                                <select name="Attendance_Device_date_format" class="form-control">
                                    <option value="">Select</option>
                                    <option value="d/m/Y">dd/mm/yyyy(23/05/2022)</option>
                                    <option value="m/d/Y">mm/dd/yyyy(05/23/2022)</option>
                                    <option value="Y/m/d">yyyy/mm/dd(2022/05/23)</option>
                                </select>
                            </div>
                            <div class="col-md-4 mb-3">
                                <label>{{ __('db.Upload File') }}</label>
                                <input type="file" class="form-control-file" name="file" accept=".xlsx, .xls, .csv">
                            </div>
                            <div class="col-md-4 mb-3 d-flex align-items-end">
                                <button type="submit" class="btn btn-primary mr-2">
                                    <i class="fa fa-check-square-o"></i> {{ __('db.Save') }}
                                </button>
                                <button type="reset" class="btn btn-secondary">Reset</button>
                            </div>
                        </div>
                        <small class="text-muted">
                            * CSV file date format must match selected format.<br>
                            * Do not change first line or column order.<br>
                            * Max file size 2MB.
                        </small>
                    </form>
                </div>
            </div>
        </div>

        <!-- Attendance Table -->
        <div class="table-responsive">
            <table id="attendance-table" class="table table-striped table-bordered">
                <thead>
                    <tr>
                        <th class="not-exported"></th>
                        <th>{{ __('db.date') }}</th>
                        <th>{{ __('db.Employee') }}</th>
                        <th>{{ __('db.CheckIn') }} - {{ __('db.CheckOut') }}</th>
                        <th>{{ __('db.status') }}</th>
                        <th>{{ __('db.Created By') }}</th>
                        <th>Geofence / GPS</th>
                        <th class="not-exported">{{ __('db.action') }}</th>
                    </tr>
                </thead>
                <tbody>
                    @foreach ($lims_attendance_all as $key => $attendance)
                    <tr data-date="{{ $attendance['date'] }}"
                        data-employee_id="{{ $attendance['employee_id'] }}"
                        data-warehouse="{{ $attendance['warehouse_id'] ?? '' }}">
                        <td>{{ $key }}</td>
                        <td>{{ date($general_setting->date_format, strtotime($attendance['date'])) }}</td>
                        <td>{{ $attendance['employee_name'] }}</td>
                        <td>{!! $attendance['checkin_checkout'] !!}</td>
                        <td>
                            @if ($attendance['status'])
                                <span class="badge badge-success">{{ __('db.Present') }}</span>
                            @else
                                <span class="badge badge-danger">{{ __('db.Late') }}</span>
                            @endif
                        </td>
                        <td>{{ $attendance['user_name'] }}</td>
                        <td>
                            @if (!empty($attendance['is_mock_gps']))
                                <span class="badge badge-danger">Mock GPS Flagged</span>
                            @elseif (!empty($attendance['latitude']) && !empty($attendance['longitude']))
                                @if ($attendance['within_geofence'])
                                    <span class="badge badge-success">Inside Geo</span>
                                @else
                                    <span class="badge badge-warning">Outside Geo</span>
                                @endif
                                @if ($attendance['distance_meters'] !== null)
                                    <small class="text-muted d-block">{{ (int) round($attendance['distance_meters']) }}m{{ !empty($attendance['geofence_zone_name']) ? ' · ' . $attendance['geofence_zone_name'] : '' }}</small>
                                @elseif (!empty($attendance['geofence_zone_name']))
                                    <small class="text-muted d-block">{{ $attendance['geofence_zone_name'] }}</small>
                                @endif
                                <a href="https://maps.google.com/?q={{ $attendance['latitude'] }},{{ $attendance['longitude'] }}" target="_blank" rel="noopener" class="small text-primary">
                                    <i class="fa fa-map-pin"></i> Map
                                </a>
                            @else
                                <span class="badge badge-light border text-muted">{{ strtoupper((string) ($attendance['source'] ?? 'web')) }}</span>
                            @endif
                        </td>
                        <td>
                            <div class="btn-group">
                                {{ Form::open(['route' => ['attendances.delete', [$attendance['date'], $attendance['employee_id']]], 'method' => 'post']) }}
                                <button type="submit" class="btn btn-sm btn-danger" onclick="return confirmDelete()">
                                    <i class="dripicons-trash"></i>
                                </button>
                                {{ Form::close() }}
                            </div>
                        </td>
                    </tr>
                    @endforeach
                </tbody>
            </table>
        </div>

    </div>
</section>

<div id="createModal" tabindex="-1" role="dialog" aria-labelledby="exampleModalLabel" aria-hidden="true" class="modal fade text-left">
    <div role="document" class="modal-dialog">
        <div class="modal-content">
            <div class="modal-header">
                <h5 id="exampleModalLabel" class="modal-title">{{__('db.Add Attendance')}}</h5>
                <button type="button" data-dismiss="modal" aria-label="Close" class="close"><span aria-hidden="true"><i class="dripicons-cross"></i></span></button>
            </div>
            <div class="modal-body">
              <p class="italic"><small>{{__('db.The field labels marked with * are required input fields')}}.</small></p>
                {!! Form::open(['route' => 'attendance.store', 'method' => 'post', 'files' => true]) !!}
                <div class="row">
                    <div class="col-md-6 form-group">
                        <label>{{__('db.Employee')}} *</label>
                        <select class="form-control selectpicker" name="employee_id[]" required data-live-search="true" data-live-search-style="begins" title="Select Employee..." multiple>
                            @foreach($lims_employee_list as $employee)
                            <option value="{{$employee->id}}">{{$employee->name}}</option>
                            @endforeach
                        </select>
                    </div>
                    <div class="col-md-6 form-group">
                        <label>{{__('db.date')}} *</label>
                        <input type="text" name="date" class="form-control date" value="{{date($general_setting->date_format)}}" required>
                    </div>
                    <div class="col-md-6 form-group">
                        <label>{{__('db.CheckIn')}} *</label>
                        <input type="text" id="checkin" name="checkin" class="form-control" value="{{ $lims_hrm_setting_data->checkin ?? '09:00' }}" required>
                    </div>
                    <div class="col-md-6 form-group">
                        <label>{{__('db.CheckOut')}} *</label>
                        <input type="text" id="checkout" name="checkout" class="form-control" value="{{ $lims_hrm_setting_data->checkout ?? '18:00' }}" required>
                    </div>
                    <div class="col-md-12 form-group">
                        <label>{{__('db.Note')}}</label>
                        <textarea name="note" rows="3" class="form-control"></textarea>
                    </div>
                </div>
                <div class="form-group">
                    <button type="submit" class="btn btn-primary">{{__('db.submit')}}</button>
                </div>
                {{ Form::close() }}
            </div>
        </div>
    </div>
</div>

@endsection

@push('scripts')
<script type="text/javascript">

	$("ul#hrm").siblings('a').attr('aria-expanded','true');
    $("ul#hrm").addClass("show");
    $("ul#hrm #attendance-menu").addClass("active");

    function confirmDelete() {
        return confirm("Are you sure want to delete?");
    }

    var date = $('.date');
    date.datepicker({
     format: "dd-mm-yyyy",
     autoclose: true,
     todayHighlight: true
    });

    $('#checkin, #checkout').timepicker({
    	'step': 15,
    });

    var table = $('#attendance-table').DataTable({
        "order": [],
        'language': {
            'lengthMenu': '_MENU_ {{__("db.records per page")}}',
            "info": '<small>{{__("db.Showing")}} _START_ - _END_ (_TOTAL_)</small>',
            "search": '{{__("db.Search")}}',
            'paginate': {
                'previous': '<i class="dripicons-chevron-left"></i>',
                'next': '<i class="dripicons-chevron-right"></i>'
            }
        },
        'columnDefs': [
            {
                "orderable": false,
                'targets': [0, 7]
            },
            {
                'render': function(data, type, row, meta){
                    if(type === 'display'){
                        data = '<div class="checkbox"><input type="checkbox" class="dt-checkboxes"><label></label></div>';
                    }
                   return data;
                },
                'checkboxes': {
                   'selectRow': true,
                   'selectAllRender': '<div class="checkbox"><input type="checkbox" class="dt-checkboxes"><label></label></div>'
                },
                'targets': [0]
            }
        ],
        'select': { style: 'multi',  selector: 'td:first-child'},
        'lengthMenu': [[10, 25, 50, -1], [10, 25, 50, "All"]],
        dom: '<"row"lfB>rtip',
        buttons: [
            {
                extend: 'pdf',
                text: '<i title="export to pdf" class="fa fa-file-pdf-o"></i>',
                exportOptions: {
                    columns: ':visible:Not(.not-exported)',
                    rows: ':visible',
                }
            },
            {
                extend: 'excel',
                text: '<i title="export to excel" class="dripicons-document-new"></i>',
                exportOptions: {
                    columns: ':visible:Not(.not-exported)',
                    rows: ':visible',
                },
            },
            {
                extend: 'csv',
                text: '<i title="export to csv" class="fa fa-file-text-o"></i>',
                exportOptions: {
                    columns: ':visible:Not(.not-exported)',
                    rows: ':visible',
                },
            },
            {
                extend: 'print',
                text: '<i title="print" class="fa fa-print"></i>',
                exportOptions: {
                    columns: ':visible:Not(.not-exported)',
                    rows: ':visible',
                },
            },
            {
                text: '<i title="delete" class="dripicons-cross"></i>',
                className: 'buttons-delete',
                action: function ( e, dt, node, config ) {
                    var attendance_selected = [];
                    var user_verified = <?php echo json_encode(config('app.user_verified')) ?>;
                    if(user_verified == '1') {
                        var rows_selected = dt.column(0).checkboxes.selected();
                        $.each(rows_selected, function(index, rowId){
                            var row_single = dt.row( rowId ).nodes()[0];
                            attendance_selected[index] = [$(row_single).data('date'),
                                                    $(row_single).data('employee_id')];
                        });

                        if(attendance_selected.length && confirm("Are you sure want to delete?")) {
                            $.ajax({
                                type:'POST',
                                url:'attendance/deletebyselection',
                                data:{ attendanceSelectedArray: attendance_selected },
                                success:function(data){
                                    alert(data);
                                    dt.rows(rows_selected).remove().draw();
                                }
                            });
                        } else if(!attendance_selected.length)
                            alert('Nothing is selected!');
                    } else {
                        alert('This feature is disable for demo!');
                    }
                }
            },
            {
                extend: 'colvis',
                text: '<i title="column visibility" class="fa fa-eye"></i>',
                columns: ':gt(0)'
            },
        ],
    });

    // Attendance Filter
    $('#filterDate, #filterEmployee, #filterStatus, #filterWarehouse').on('change', function() {
        var date = $('#filterDate').val();
        var employee_id = $('#filterEmployee').val();
        var status = $('#filterStatus').val();
        var warehouse = $('#filterWarehouse').val();

        table.rows().every(function(){
            var data = this.node();
            var show = true;

            if(date) show = show && ($(data).data('date') === date);
            if(employee_id && employee_id.length > 0) show = show && (employee_id.includes($(data).data('employee_id').toString()));

            if(status) {
                var statusText = $(data).find('td:eq(4)').text().trim();
                show = show && ((status === 'Present' && statusText === '{{ __("db.Present") }}') ||
                                (status === 'Absent' && statusText === '{{ __("db.Absent") }}') ||
                                (status === 'Leave' && statusText === '{{ __("db.Leave") }}'));
            }

            if(warehouse) show = show && ($(data).data('warehouse').toString() === warehouse);

            if(show) $(data).show();
            else $(data).hide();
        });
    });

</script>
@endpush
