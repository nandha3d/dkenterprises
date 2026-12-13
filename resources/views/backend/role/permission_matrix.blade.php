@extends('backend.layout.main')
@section('content')

<x-success-message key="message" />
<x-error-message key="not_permitted" />

<section class="settings-workspace-view">
    <div class="d-flex flex-wrap justify-content-between align-items-center mb-3 gap-2">
        <div>
            <h4 class="mb-0 font-weight-bold"><i class="dripicons-lock text-primary mr-1"></i> Role &amp; Staff Permission Matrix</h4>
            <small class="text-muted">Assign Read &amp; Write permissions per Role or set individual Staff Allow / Deny overrides.</small>
        </div>
        <div class="d-flex gap-2">
            <a href="{{ route('role.index') }}" class="btn btn-sm btn-outline-secondary"><i class="dripicons-arrow-thin-left"></i> Roles</a>
            <a href="{{ route('user.index') }}" class="btn btn-sm btn-outline-primary"><i class="dripicons-user-group"></i> Staff Users</a>
        </div>
    </div>

    <ul class="nav nav-tabs mb-3" role="tablist">
        <li class="nav-item">
            <a class="nav-link {{ $activeTab === 'role' ? 'active font-weight-bold' : '' }}" href="{{ route('permissions.matrix', ['tab' => 'role', 'role_id' => $selectedRoleId]) }}">
                <i class="dripicons-checklist mr-1"></i> Role Matrix (Read / Write)
            </a>
        </li>
        <li class="nav-item">
            <a class="nav-link {{ $activeTab === 'user' ? 'active font-weight-bold' : '' }}" href="{{ route('permissions.matrix', ['tab' => 'user', 'user_id' => $selectedUserId]) }}">
                <i class="dripicons-user mr-1"></i> Individual Staff Overrides
            </a>
        </li>
    </ul>

    @if($activeTab === 'role')
    <div class="settings-card-wrapper p-3">
        <form method="GET" action="{{ route('permissions.matrix') }}" class="form-inline mb-3">
            <input type="hidden" name="tab" value="role">
            <label class="mr-2 font-weight-bold">Select Role:</label>
            <select name="role_id" class="form-control form-control-sm mr-2" onchange="this.form.submit()">
                @foreach($roles as $r)
                <option value="{{ $r->id }}" {{ (int)$r->id === (int)$selectedRoleId ? 'selected' : '' }}>
                    {{ $r->name }} @if($r->id <= 2) (Full Access Admin) @endif
                </option>
                @endforeach
            </select>
        </form>

        <form method="POST" action="{{ route('permissions.matrix.role', $selectedRoleId) }}">
            @csrf
            <div class="table-responsive">
                <table class="table table-bordered table-sm align-middle">
                    <thead class="thead-light">
                        <tr>
                            <th>Module</th>
                            <th class="text-center" style="width:160px;">
                                Read <br>
                                <button type="button" class="btn btn-xs btn-link p-0 js-toggle-col" data-col="read">Toggle All</button>
                            </th>
                            <th class="text-center" style="width:160px;">
                                Write <br>
                                <button type="button" class="btn btn-xs btn-link p-0 js-toggle-col" data-col="write">Toggle All</button>
                            </th>
                            <th>Granular Permissions</th>
                        </tr>
                    </thead>
                    <tbody>
                        @foreach($modules as $mod)
                        @php
                            $readAllChecked = count(array_intersect($mod['read'], $selectedRolePerms)) === count($mod['read']);
                            $writeAllChecked = count(array_intersect($mod['write'], $selectedRolePerms)) === count($mod['write']);
                        @endphp
                        <tr>
                            <td class="font-weight-bold">{{ $mod['label'] }}</td>
                            <td class="text-center">
                                <input type="checkbox" class="js-mod-group" data-col="read" data-perms='@json($mod["read"])' {{ $readAllChecked ? 'checked' : '' }}>
                                <small class="text-muted">All Read</small>
                            </td>
                            <td class="text-center">
                                <input type="checkbox" class="js-mod-group" data-col="write" data-perms='@json($mod["write"])' {{ $writeAllChecked ? 'checked' : '' }}>
                                <small class="text-muted">All Write</small>
                            </td>
                            <td>
                                <div class="d-flex flex-wrap gap-2">
                                    @foreach(array_values(array_unique(array_merge($mod['read'], $mod['write']))) as $permName)
                                    @php $checked = in_array($permName, $selectedRolePerms, true); @endphp
                                    <label class="badge badge-light border px-2 py-1 mr-1 mb-1 font-weight-normal" style="cursor:pointer;">
                                        <input type="checkbox" name="permissions[]" value="{{ $permName }}" class="js-perm-cb mr-1" data-perm="{{ $permName }}" {{ $checked ? 'checked' : '' }}>
                                        {{ $permName }}
                                    </label>
                                    @endforeach
                                </div>
                            </td>
                        </tr>
                        @endforeach
                    </tbody>
                </table>
            </div>
            <div class="text-right mt-3">
                <button type="submit" class="btn btn-primary"><i class="dripicons-checkmark"></i> Save Role Permissions</button>
            </div>
        </form>
    </div>
    @else
    <div class="settings-card-wrapper p-3">
        <form method="GET" action="{{ route('permissions.matrix') }}" class="form-inline mb-3">
            <input type="hidden" name="tab" value="user">
            <label class="mr-2 font-weight-bold">Select Staff Member:</label>
            <select name="user_id" class="form-control form-control-sm mr-2" onchange="this.form.submit()">
                @foreach($staff as $u)
                <option value="{{ $u->id }}" {{ (int)$u->id === (int)$selectedUserId ? 'selected' : '' }}>
                    {{ $u->name }} ({{ $u->email ?: 'Role #' . $u->role_id }})
                </option>
                @endforeach
            </select>
        </form>

        @if($selectedUser)
        <form method="POST" action="{{ route('permissions.matrix.user', $selectedUser->id) }}">
            @csrf
            <div class="alert alert-info py-2 small">
                Effective permissions combine the staff member's Role plus explicit <strong>Allow</strong> / <strong>Deny</strong> overrides below.
            </div>
            <div class="table-responsive">
                <table class="table table-bordered table-sm align-middle">
                    <thead class="thead-light">
                        <tr>
                            <th>Module</th>
                            <th>Permission</th>
                            <th style="width:140px;">Effective State</th>
                            <th style="width:260px;">Override Policy</th>
                        </tr>
                    </thead>
                    <tbody>
                        @foreach($modules as $mod)
                        @foreach(array_values(array_unique(array_merge($mod['read'], $mod['write']))) as $permName)
                        @php
                            $ov = $userOverrides[$permName] ?? 'inherit';
                            $isEff = in_array($permName, $userEffective, true);
                        @endphp
                        <tr>
                            <td class="small text-muted">{{ $mod['label'] }}</td>
                            <td class="font-weight-bold small">{{ $permName }}</td>
                            <td>
                                <span class="badge {{ $isEff ? 'badge-success' : 'badge-secondary' }}">
                                    {{ $isEff ? 'ALLOWED' : 'BLOCKED' }}
                                </span>
                            </td>
                            <td>
                                <select name="overrides[{{ $permName }}]" class="form-control form-control-sm">
                                    <option value="inherit" {{ $ov === 'inherit' ? 'selected' : '' }}>Inherit from Role</option>
                                    <option value="allow" {{ $ov === 'allow' ? 'selected' : '' }}>Explicit Allow</option>
                                    <option value="deny" {{ $ov === 'deny' ? 'selected' : '' }}>Explicit Deny</option>
                                </select>
                            </td>
                        </tr>
                        @endforeach
                        @endforeach
                    </tbody>
                </table>
            </div>
            <div class="text-right mt-3">
                <button type="submit" class="btn btn-primary"><i class="dripicons-checkmark"></i> Save Staff Overrides</button>
            </div>
        </form>
        @endif
    </div>
    @endif
</section>
@endsection

@push('scripts')
<script>
$(document).on('change', '.js-mod-group', function() {
    var perms = $(this).data('perms') || [];
    var checked = $(this).is(':checked');
    var $row = $(this).closest('tr');
    perms.forEach(function(p) {
        $row.find('.js-perm-cb[data-perm="' + p + '"]').prop('checked', checked);
    });
});
$(document).on('click', '.js-toggle-col', function() {
    var col = $(this).data('col');
    var $groups = $('.js-mod-group[data-col="' + col + '"]');
    var anyUnchecked = $groups.filter(':not(:checked)').length > 0;
    $groups.prop('checked', anyUnchecked).trigger('change');
});
</script>
@endpush
