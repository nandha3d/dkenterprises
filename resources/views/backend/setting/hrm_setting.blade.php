@extends('backend.layout.main')
@section('content')
<x-success-message key="message" />
<x-error-message key="not_permitted" />

<x-hrm-command-bar active="settings" />

<section class="settings-workspace-view forms">
    <div class="settings-form-card card mb-4">
        <div class="card-header d-flex align-items-center">
            <h4>{{__('db.HRM Setting')}}</h4>
        </div>
        <div class="card-body">
            <p class="italic"><small>{{__('db.The field labels marked with * are required input fields')}}.</small></p>
            {!! Form::open(['route' => 'setting.hrmStore', 'files' => true, 'method' => 'post']) !!}
                <div class="row">
                    <div class="col-md-6">
                        <div class="form-group">
                            <label>{{__('db.Default CheckIn')}} *</label>
                            <input type="text" name="checkin" id="checkin" class="form-control" value="@if($lims_hrm_setting_data){{$lims_hrm_setting_data->checkin}}@endif" required />
                        </div>
                    </div>
                    <div class="col-md-6">
                        <div class="form-group">
                            <label>{{__('db.Default CheckOut')}}</label>
                            <input type="text" name="checkout" id="checkout" class="form-control" value="@if($lims_hrm_setting_data){{$lims_hrm_setting_data->checkout}}@endif" required />
                        </div>
                    </div>
                    <div class="col-md-6 form-group">
                        <button type="submit" class="btn btn-primary">{{__('db.submit')}}</button>
                    </div>
                </div>
            {!! Form::close() !!}
        </div>
    </div>

    @php
        $geo = $geofenceConfig ?? [
            'is_configured' => false,
            'scope' => 'company',
            'branch_id' => null,
            'depot_name' => 'Headquarters Depot',
            'latitude' => 11.3410,
            'longitude' => 77.7172,
            'radius_meters' => 150,
            'geofence_enabled' => true,
            'strict_mode' => false,
            'block_mock_gps' => true,
            'branches' => [],
            'extra_zones' => [],
        ];
    @endphp

    <div class="settings-form-card card" id="geofence-config-card">
        <div class="card-header d-flex flex-wrap justify-content-between align-items-center gap-2">
            <div>
                <h4 class="mb-0"><i class="fa fa-map-marker text-primary mr-1"></i> Attendance Geofence &amp; GPS Enforcement</h4>
                <small class="text-muted">Set office/plant/branch fence pins, allowed radius, strict blocking, and extra approved zones.</small>
            </div>
            <div>
                @if(!empty($geo['is_configured']))
                    <span class="badge badge-success px-3 py-2">Configured: {{ $geo['depot_name'] }} ({{ $geo['radius_meters'] }}m)</span>
                @else
                    <span class="badge badge-warning px-3 py-2">Default Fallback Active (Soft Warning)</span>
                @endif
            </div>
        </div>
        <div class="card-body">
            @if ($errors->any())
                <div class="alert alert-danger">
                    <ul class="mb-0 pl-3">
                        @foreach ($errors->all() as $error)
                            <li>{{ $error }}</li>
                        @endforeach
                    </ul>
                </div>
            @endif

            <form action="{{ route('setting.hrmGeofenceStore') }}" method="POST" id="hrm-geofence-form">
                @csrf
                <input type="hidden" name="scope" id="geo-scope" value="{{ ($geo['scope'] === 'branch' && !empty($geo['branch_id'])) ? 'branch' : 'company' }}">
                <input type="hidden" name="branch_id" id="geo-branch-id" value="{{ $geo['branch_id'] ?? '' }}">
                <input type="hidden" name="extra_zones_json" id="extra_zones_json" value="{{ json_encode($geo['extra_zones'] ?? []) }}">

                <div class="row">
                    <div class="col-md-5 form-group">
                        <label for="geo-target-selector"><strong>Target Scope (Company or Branch)</strong></label>
                        <select id="geo-target-selector" class="form-control">
                            <option value="company"
                                data-lat="{{ $geo['latitude'] }}"
                                data-lng="{{ $geo['longitude'] }}"
                                data-radius="{{ $geo['radius_meters'] }}"
                                data-name="{{ $geo['depot_name'] }}"
                                data-enabled="{{ $geo['geofence_enabled'] ? '1' : '0' }}"
                                data-strict="{{ $geo['strict_mode'] ? '1' : '0' }}"
                                {{ ($geo['scope'] !== 'branch' || empty($geo['branch_id'])) ? 'selected' : '' }}>
                                Company HQ / Default Fence
                            </option>
                            @foreach(($geo['branches'] ?? []) as $br)
                                <option value="branch:{{ $br['id'] }}"
                                    data-branch-id="{{ $br['id'] }}"
                                    data-lat="{{ $br['latitude'] ?? $geo['latitude'] }}"
                                    data-lng="{{ $br['longitude'] ?? $geo['longitude'] }}"
                                    data-radius="{{ $br['radius_meters'] ?? 150 }}"
                                    data-name="{{ $br['name'] }}"
                                    data-enabled="{{ !empty($br['geofence_enabled']) ? '1' : '0' }}"
                                    data-strict="{{ !empty($br['strict_mode']) ? '1' : '0' }}"
                                    {{ ($geo['scope'] === 'branch' && (int) ($geo['branch_id'] ?? 0) === (int) $br['id']) ? 'selected' : '' }}>
                                    Branch: {{ $br['name'] }} {{ !empty($br['is_configured']) ? '(Pinned)' : '(Unpinned)' }}
                                </option>
                            @endforeach
                        </select>
                    </div>
                    <div class="col-md-7 form-group">
                        <label for="geo-depot-name"><strong>Fence Zone Label</strong></label>
                        <input type="text" id="geo-depot-name" name="depot_name" class="form-control" value="{{ old('depot_name', $geo['depot_name']) }}" placeholder="e.g. Main RO Plant & Gate">
                    </div>

                    <div class="col-md-12 form-group">
                        <label for="geo-map-link"><strong>Paste Google Maps / WhatsApp Shared Link or Coordinates</strong></label>
                        <div class="input-group">
                            <input type="text" id="geo-map-link" class="form-control" placeholder="https://maps.google.com/?q=11.3410,77.7172 or 11.3410, 77.7172">
                            <div class="input-group-append">
                                <button type="button" class="btn btn-outline-primary" id="geo-btn-parse-link"><i class="fa fa-crosshairs"></i> Drop Pin</button>
                                <button type="button" class="btn btn-success" id="geo-btn-current-gps"><i class="fa fa-location-arrow"></i> Use My Current GPS</button>
                            </div>
                        </div>
                        <small class="text-muted" id="geo-gps-status">Click anywhere on the map, drag the marker, paste a link, or capture browser GPS.</small>
                    </div>

                    <div class="col-md-4 form-group">
                        <label for="geo-latitude"><strong>Latitude *</strong></label>
                        <input type="number" step="0.0000001" id="geo-latitude" name="latitude" class="form-control" value="{{ old('latitude', $geo['latitude']) }}" required>
                    </div>
                    <div class="col-md-4 form-group">
                        <label for="geo-longitude"><strong>Longitude *</strong></label>
                        <input type="number" step="0.0000001" id="geo-longitude" name="longitude" class="form-control" value="{{ old('longitude', $geo['longitude']) }}" required>
                    </div>
                    <div class="col-md-4 form-group">
                        <label for="geo-radius-meters"><strong>Allowed Radius (meters) *</strong> <span class="badge badge-info" id="geo-radius-badge">{{ old('radius_meters', $geo['radius_meters']) }}m</span></label>
                        <input type="number" min="25" max="10000" id="geo-radius-meters" name="radius_meters" class="form-control" value="{{ old('radius_meters', $geo['radius_meters']) }}" required>
                    </div>

                    <div class="col-md-12 form-group">
                        <div class="d-flex flex-wrap align-items-center justify-content-between mb-2">
                            <input type="range" id="geo-radius-slider" min="25" max="2000" step="25" value="{{ min(2000, max(25, (int) old('radius_meters', $geo['radius_meters']))) }}" class="form-control-range" style="flex:1;min-width:220px;margin-right:16px;">
                            <div class="btn-group btn-group-sm" role="group" aria-label="Quick radius presets">
                                @foreach([50, 100, 150, 300, 500, 1000] as $preset)
                                    <button type="button" class="btn btn-outline-secondary geo-radius-chip" data-radius="{{ $preset }}">{{ $preset }}m</button>
                                @endforeach
                            </div>
                        </div>
                    </div>

                    <div class="col-md-12 form-group">
                        <div id="hrm-geofence-map" style="height:320px;width:100%;border-radius:10px;border:1px solid #cbd5e1;background:#f8fafc;"></div>
                    </div>

                    <div class="col-md-4 form-group">
                        <div class="custom-control custom-switch">
                            <input type="checkbox" class="custom-control-input" id="geo-enabled" name="geofence_enabled" value="1" {{ old('geofence_enabled', $geo['geofence_enabled']) ? 'checked' : '' }}>
                            <label class="custom-control-label font-weight-bold" for="geo-enabled">Enable Geofencing</label>
                        </div>
                        <small class="text-muted d-block">Track and evaluate staff GPS distance against configured fence centers.</small>
                    </div>
                    <div class="col-md-4 form-group">
                        <div class="custom-control custom-switch">
                            <input type="checkbox" class="custom-control-input" id="geo-strict-mode" name="strict_mode" value="1" {{ old('strict_mode', $geo['strict_mode']) ? 'checked' : '' }}>
                            <label class="custom-control-label font-weight-bold text-danger" for="geo-strict-mode">Strict Blocking Mode</label>
                        </div>
                        <small class="text-muted d-block">Block mobile check-in &amp; check-out when employee is outside the allowed radius.</small>
                    </div>
                    <div class="col-md-4 form-group">
                        <div class="custom-control custom-switch">
                            <input type="checkbox" class="custom-control-input" id="geo-block-mock" name="block_mock_gps" value="1" {{ old('block_mock_gps', $geo['block_mock_gps'] ?? true) ? 'checked' : '' }}>
                            <label class="custom-control-label font-weight-bold text-warning" for="geo-block-mock">Block Mock / Fake GPS</label>
                        </div>
                        <small class="text-muted d-block">Reject attendance punches reported with mock location apps.</small>
                    </div>

                    <div class="col-md-4 form-group">
                        <div class="custom-control custom-switch">
                            <input type="checkbox" class="custom-control-input" id="geo-auto-checkin" name="auto_geofence_checkin" value="1" {{ old('auto_geofence_checkin', $geo['auto_geofence_checkin'] ?? false) ? 'checked' : '' }}>
                            <label class="custom-control-label font-weight-bold text-success" for="geo-auto-checkin">Auto Geofence Check-In</label>
                        </div>
                        <small class="text-muted d-block">Automatically punch staff IN when entering office/plant fence.</small>
                    </div>
                    <div class="col-md-4 form-group">
                        <div class="custom-control custom-switch">
                            <input type="checkbox" class="custom-control-input" id="geo-auto-checkout" name="auto_geofence_checkout" value="1" {{ old('auto_geofence_checkout', $geo['auto_geofence_checkout'] ?? false) ? 'checked' : '' }}>
                            <label class="custom-control-label font-weight-bold text-info" for="geo-auto-checkout">Auto Geofence Check-Out</label>
                        </div>
                        <small class="text-muted d-block">Automatically punch staff OUT after exit dwell time outside fence.</small>
                    </div>
                    <div class="col-md-4 form-group">
                        <label class="font-weight-bold small mb-1" for="geo-exit-dwell">Exit Dwell Buffer (minutes)</label>
                        <input type="number" min="1" max="120" class="form-control form-control-sm" id="geo-exit-dwell" name="geofence_exit_dwell_minutes" value="{{ old('geofence_exit_dwell_minutes', $geo['geofence_exit_dwell_minutes'] ?? 10) }}">
                        <small class="text-muted d-block">Wait duration outside fence before auto check-out triggers (default 10 min).</small>
                    </div>

                    <div class="col-md-12 mt-2 mb-3">
                        <div class="card border bg-light">
                            <div class="card-body py-3">
                                <input type="hidden" name="delegates_form_submitted" value="1">
                                <strong class="d-block mb-1"><i class="fa fa-users text-primary mr-1"></i> Delegated Attendance Takers (Cashiers / Supervisors)</strong>
                                <small class="text-muted d-block mb-2">Selected staff can mark attendance for all company staff from Web Attendance, Cashier Desk, or Mobile App.</small>
                                <div class="row">
                                    @foreach(($companyStaffUsers ?? []) as $staffUser)
                                    <div class="col-md-3 col-sm-6 mb-1">
                                        <label class="font-weight-normal small d-flex align-items-center mb-0" style="cursor:pointer;">
                                            <input type="checkbox" name="delegate_user_ids[]" value="{{ $staffUser->id }}" class="mr-2" {{ in_array((int)$staffUser->id, $delegateUserIds ?? [], true) ? 'checked' : '' }}>
                                            <span>{{ $staffUser->name }}</span>
                                        </label>
                                    </div>
                                    @endforeach
                                </div>
                            </div>
                        </div>
                    </div>

                    <div class="col-md-12 mt-2 mb-3">
                        <div class="card border bg-light">
                            <div class="card-body py-3">
                                <div class="d-flex justify-content-between align-items-center mb-2">
                                    <div>
                                        <strong>Additional Multi-Site / Gate Fence Zones</strong>
                                        <small class="text-muted d-block">Staff can punch in inside any enabled branch or extra zone below.</small>
                                    </div>
                                    <button type="button" class="btn btn-sm btn-outline-primary" id="geo-add-extra-zone">
                                        <i class="fa fa-plus"></i> Add Extra Zone
                                    </button>
                                </div>
                                <div id="geo-extra-zones-list"></div>
                            </div>
                        </div>
                    </div>

                    <div class="col-md-12 form-group mb-0">
                        <button type="submit" class="btn btn-primary btn-lg">
                            <i class="fa fa-save"></i> Save Geofence Configuration
                        </button>
                        <a href="{{ route('attendance.index') }}" class="btn btn-outline-secondary btn-lg ml-2">
                            <i class="fa fa-list"></i> View Attendance Logs
                        </a>
                    </div>
                </div>
            </form>
        </div>
    </div>
</section>

@endsection

@push('css')
<link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css" crossorigin="">
@endpush

@push('scripts')
<script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js" crossorigin=""></script>
<script type="text/javascript">
    $("ul#setting").siblings('a').attr('aria-expanded','true');
    $("ul#setting").addClass("show");
    $("ul#setting #hrm-setting-menu").addClass("active");

    $('#checkin, #checkout').timepicker({
        'step': 15,
    });

    document.addEventListener('DOMContentLoaded', function () {
        var latEl = document.getElementById('geo-latitude');
        var lngEl = document.getElementById('geo-longitude');
        var radEl = document.getElementById('geo-radius-meters');
        var sliderEl = document.getElementById('geo-radius-slider');
        var badgeEl = document.getElementById('geo-radius-badge');
        var nameEl = document.getElementById('geo-depot-name');
        var scopeSelect = document.getElementById('geo-target-selector');
        var scopeInput = document.getElementById('geo-scope');
        var branchIdInput = document.getElementById('geo-branch-id');
        var enabledEl = document.getElementById('geo-enabled');
        var strictEl = document.getElementById('geo-strict-mode');
        var statusEl = document.getElementById('geo-gps-status');
        var extraJsonEl = document.getElementById('extra_zones_json');
        var extraListEl = document.getElementById('geo-extra-zones-list');
        var mapEl = document.getElementById('hrm-geofence-map');

        var extraZones = [];
        try {
            extraZones = JSON.parse(extraJsonEl.value || '[]') || [];
        } catch (e) {
            extraZones = [];
        }

        var map = null;
        var primaryMarker = null;
        var primaryCircle = null;
        var extraCircles = [];

        function syncExtraJson() {
            extraJsonEl.value = JSON.stringify(extraZones);
        }

        function renderExtraZonesList() {
            if (!extraListEl) return;
            extraListEl.innerHTML = '';
            if (!extraZones.length) {
                extraListEl.innerHTML = '<small class="text-muted">No extra satellite zones configured yet.</small>';
                return;
            }
            extraZones.forEach(function (z, idx) {
                var row = document.createElement('div');
                row.className = 'form-row align-items-center mb-2 p-2 bg-white border rounded';
                row.innerHTML =
                    '<div class="col-md-3 mb-1"><input type="text" class="form-control form-control-sm ez-name" placeholder="Zone Name" value="' + (z.name || '').replace(/"/g, '&quot;') + '"></div>' +
                    '<div class="col-md-3 mb-1"><input type="number" step="0.0000001" class="form-control form-control-sm ez-lat" placeholder="Latitude" value="' + (z.latitude || '') + '"></div>' +
                    '<div class="col-md-3 mb-1"><input type="number" step="0.0000001" class="form-control form-control-sm ez-lng" placeholder="Longitude" value="' + (z.longitude || '') + '"></div>' +
                    '<div class="col-md-2 mb-1"><input type="number" min="25" max="10000" class="form-control form-control-sm ez-rad" placeholder="Radius (m)" value="' + (z.radius_meters || 150) + '"></div>' +
                    '<div class="col-md-1 mb-1 text-right"><button type="button" class="btn btn-sm btn-outline-danger ez-remove"><i class="fa fa-trash"></i></button></div>';

                row.querySelector('.ez-name').addEventListener('input', function (e) {
                    extraZones[idx].name = e.target.value;
                    syncExtraJson();
                });
                row.querySelector('.ez-lat').addEventListener('input', function (e) {
                    extraZones[idx].latitude = parseFloat(e.target.value) || 0;
                    syncExtraJson();
                    renderExtraMapCircles();
                });
                row.querySelector('.ez-lng').addEventListener('input', function (e) {
                    extraZones[idx].longitude = parseFloat(e.target.value) || 0;
                    syncExtraJson();
                    renderExtraMapCircles();
                });
                row.querySelector('.ez-rad').addEventListener('input', function (e) {
                    extraZones[idx].radius_meters = parseInt(e.target.value, 10) || 150;
                    syncExtraJson();
                    renderExtraMapCircles();
                });
                row.querySelector('.ez-remove').addEventListener('click', function () {
                    extraZones.splice(idx, 1);
                    syncExtraJson();
                    renderExtraZonesList();
                    renderExtraMapCircles();
                });
                extraListEl.appendChild(row);
            });
        }

        function renderExtraMapCircles() {
            if (!map || !window.L) return;
            extraCircles.forEach(function (c) { map.removeLayer(c); });
            extraCircles = [];
            extraZones.forEach(function (z) {
                if (z.latitude && z.longitude) {
                    var c = window.L.circle([z.latitude, z.longitude], {
                        radius: Number(z.radius_meters) || 150,
                        color: '#0284c7',
                        fillColor: '#38bdf8',
                        fillOpacity: 0.15,
                        weight: 2,
                    }).addTo(map);
                    extraCircles.push(c);
                }
            });
        }

        function updateMapPin(lat, lng, radius, recenter) {
            lat = Number(lat);
            lng = Number(lng);
            radius = Math.max(25, Math.min(10000, parseInt(radius, 10) || 150));
            latEl.value = lat.toFixed(6);
            lngEl.value = lng.toFixed(6);
            radEl.value = radius;
            sliderEl.value = Math.min(2000, radius);
            badgeEl.textContent = radius + 'm';

            if (!map || !window.L) return;
            if (primaryMarker) {
                primaryMarker.setLatLng([lat, lng]);
            } else {
                primaryMarker = window.L.marker([lat, lng], { draggable: true }).addTo(map);
                primaryMarker.on('dragend', function (e) {
                    var pos = e.target.getLatLng();
                    updateMapPin(pos.lat, pos.lng, radEl.value, false);
                });
            }
            if (primaryCircle) {
                primaryCircle.setLatLng([lat, lng]);
                primaryCircle.setRadius(radius);
            } else {
                primaryCircle = window.L.circle([lat, lng], {
                    radius: radius,
                    color: '#16a34a',
                    fillColor: '#22c55e',
                    fillOpacity: 0.18,
                    weight: 2,
                }).addTo(map);
            }
            if (recenter) {
                map.setView([lat, lng], 16);
            }
        }

        if (mapEl && window.L) {
            var initLat = parseFloat(latEl.value) || 11.3410;
            var initLng = parseFloat(lngEl.value) || 77.7172;
            var initRad = parseInt(radEl.value, 10) || 150;
            map = window.L.map(mapEl).setView([initLat, initLng], 16);
            window.L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', {
                maxZoom: 19,
                attribution: '&copy; OpenStreetMap'
            }).addTo(map);
            updateMapPin(initLat, initLng, initRad, false);
            renderExtraMapCircles();
            map.on('click', function (e) {
                updateMapPin(e.latlng.lat, e.latlng.lng, radEl.value, false);
            });
        }

        sliderEl.addEventListener('input', function () {
            radEl.value = sliderEl.value;
            updateMapPin(parseFloat(latEl.value) || 11.3410, parseFloat(lngEl.value) || 77.7172, sliderEl.value, false);
        });

        radEl.addEventListener('input', function () {
            updateMapPin(parseFloat(latEl.value) || 11.3410, parseFloat(lngEl.value) || 77.7172, radEl.value, false);
        });

        latEl.addEventListener('change', function () {
            updateMapPin(parseFloat(latEl.value) || 11.3410, parseFloat(lngEl.value) || 77.7172, radEl.value, true);
        });
        lngEl.addEventListener('change', function () {
            updateMapPin(parseFloat(latEl.value) || 11.3410, parseFloat(lngEl.value) || 77.7172, radEl.value, true);
        });

        document.querySelectorAll('.geo-radius-chip').forEach(function (btn) {
            btn.addEventListener('click', function () {
                updateMapPin(parseFloat(latEl.value) || 11.3410, parseFloat(lngEl.value) || 77.7172, btn.dataset.radius, false);
            });
        });

        scopeSelect.addEventListener('change', function () {
            var opt = scopeSelect.options[scopeSelect.selectedIndex];
            if (opt.value === 'company') {
                scopeInput.value = 'company';
                branchIdInput.value = '';
            } else {
                scopeInput.value = 'branch';
                branchIdInput.value = opt.dataset.branchId || '';
            }
            nameEl.value = opt.dataset.name || nameEl.value;
            enabledEl.checked = opt.dataset.enabled === '1';
            strictEl.checked = opt.dataset.strict === '1';
            updateMapPin(opt.dataset.lat || 11.3410, opt.dataset.lng || 77.7172, opt.dataset.radius || 150, true);
        });

        document.getElementById('geo-btn-parse-link').addEventListener('click', function () {
            var raw = (document.getElementById('geo-map-link').value || '').trim();
            var match = raw.match(/@(-?\d+\.\d+),\s*(-?\d+\.\d+)/)
                || raw.match(/[?&](?:q|ll|destination)=(-?\d+\.\d+),\s*(-?\d+\.\d+)/)
                || raw.match(/!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)/)
                || raw.match(/(-?\d{1,2}\.\d{3,}),\s*(-?\d{1,3}\.\d{3,})/);
            if (match) {
                updateMapPin(parseFloat(match[1]), parseFloat(match[2]), radEl.value, true);
                statusEl.textContent = 'Pinned coordinates from map link: ' + match[1] + ', ' + match[2];
            } else {
                statusEl.textContent = 'Could not extract coordinates. Try pasting ?q=lat,lng or lat,lng.';
            }
        });

        document.getElementById('geo-btn-current-gps').addEventListener('click', function () {
            if (!navigator.geolocation) {
                statusEl.textContent = 'Browser geolocation is not supported.';
                return;
            }
            statusEl.textContent = 'Acquiring high-accuracy GPS fix...';
            navigator.geolocation.getCurrentPosition(function (pos) {
                updateMapPin(pos.coords.latitude, pos.coords.longitude, radEl.value, true);
                statusEl.textContent = 'Captured live GPS (' + pos.coords.latitude.toFixed(6) + ', ' + pos.coords.longitude.toFixed(6) + ', ±' + Math.round(pos.coords.accuracy) + 'm). Click Save Geofence Configuration to apply.';
            }, function (err) {
                statusEl.textContent = 'Unable to get GPS: ' + err.message;
            }, { enableHighAccuracy: true, timeout: 12000 });
        });

        document.getElementById('geo-add-extra-zone').addEventListener('click', function () {
            extraZones.push({
                id: 'extra:' + (extraZones.length + 1),
                name: 'Gate / Site ' + (extraZones.length + 1),
                latitude: parseFloat(latEl.value) || 11.3410,
                longitude: parseFloat(lngEl.value) || 77.7172,
                radius_meters: parseInt(radEl.value, 10) || 150,
                geofence_enabled: true,
                strict_mode: strictEl.checked,
            });
            syncExtraJson();
            renderExtraZonesList();
            renderExtraMapCircles();
        });

        renderExtraZonesList();
    });
</script>
@endpush
