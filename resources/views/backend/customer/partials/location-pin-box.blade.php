@php
    $latVal = old('latitude', $customer->latitude ?? '');
    $lngVal = old('longitude', $customer->longitude ?? '');
    $radiusVal = old('geofence_radius', $customer->geofence_radius ?? 100);
@endphp
<div class="party-section-box party-sec-address party-field-col-full">
    <div class="party-section-header">
        <i class="dripicons-map"></i> Delivery Location &amp; GPS Map Pin (Owner &amp; Delivery Boy)
    </div>
    <div class="party-section-content">
        <div class="party-fields-row">
            <div class="party-form-group party-field-col-full">
                <label for="location_link_paste">Paste Google Maps / WhatsApp Shared Location Link</label>
                <div class="input-group">
                    <input type="text" id="location_link_paste" class="form-control" placeholder="https://maps.google.com/?q=11.3410,77.7172 or 11.3410, 77.7172">
                    <div class="input-group-append">
                        <button type="button" class="btn btn-outline-primary" id="btn-parse-map-link">Drop Pin</button>
                        <button type="button" class="btn btn-success" id="btn-use-current-gps"><i class="dripicons-location"></i> Pin Current GPS</button>
                    </div>
                </div>
                <small class="text-muted">Owner or delivery boy can click/drag the map pin, paste a WhatsApp link, or lock current GPS.</small>
            </div>
            <div class="party-form-group">
                <label for="customer-latitude">Latitude</label>
                <input type="number" step="0.000001" id="customer-latitude" name="latitude" value="{{ $latVal }}" class="form-control" placeholder="e.g. 11.341036">
            </div>
            <div class="party-form-group">
                <label for="customer-longitude">Longitude</label>
                <input type="number" step="0.000001" id="customer-longitude" name="longitude" value="{{ $lngVal }}" class="form-control" placeholder="e.g. 77.717164">
            </div>
            <div class="party-form-group">
                <label for="customer-geofence">Delivery Pin Radius (meters)</label>
                <input type="number" min="10" max="5000" id="customer-geofence" name="geofence_radius" value="{{ $radiusVal }}" class="form-control">
            </div>
            <div class="party-form-group party-field-col-full">
                <div id="customer-pin-map" style="height:260px;width:100%;border-radius:10px;border:1px solid #cbd5e1;background:#f1f5f9;"></div>
            </div>
        </div>
    </div>
</div>

@once
@push('css')
<link rel="stylesheet" href="https://unpkg.com/leaflet@1.9.4/dist/leaflet.css" crossorigin="">
@endpush
@push('scripts')
<script src="https://unpkg.com/leaflet@1.9.4/dist/leaflet.js" crossorigin=""></script>
<script>
document.addEventListener('DOMContentLoaded', function () {
    var latInput = document.getElementById('customer-latitude');
    var lngInput = document.getElementById('customer-longitude');
    var mapEl = document.getElementById('customer-pin-map');
    if (!latInput || !lngInput || !mapEl) return;

    var startLat = parseFloat(latInput.value) || 11.341036;
    var startLng = parseFloat(lngInput.value) || 77.717164;
    var map = null;
    var marker = null;

    function setCoords(lat, lng, centerMap) {
        latInput.value = Number(lat).toFixed(6);
        lngInput.value = Number(lng).toFixed(6);
        if (marker) {
            marker.setLatLng([lat, lng]);
        } else if (map && window.L) {
            marker = window.L.marker([lat, lng], { draggable: true }).addTo(map);
            marker.on('dragend', function (e) {
                var pos = e.target.getLatLng();
                latInput.value = pos.lat.toFixed(6);
                lngInput.value = pos.lng.toFixed(6);
            });
        }
        if (centerMap && map) {
            map.setView([lat, lng], 16);
        }
    }

    if (window.L) {
        map = window.L.map(mapEl).setView([startLat, startLng], latInput.value ? 16 : 12);
        window.L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', {
            maxZoom: 19,
            attribution: '&copy; OpenStreetMap'
        }).addTo(map);
        if (latInput.value && lngInput.value) {
            setCoords(startLat, startLng, false);
        }
        map.on('click', function (e) {
            setCoords(e.latlng.lat, e.latlng.lng, false);
        });
    } else {
        mapEl.innerHTML = '<div style="padding:20px;text-align:center;color:#64748b;">Interactive map tiles offline — enter Latitude &amp; Longitude or click Pin Current GPS above.</div>';
    }

    document.getElementById('btn-parse-map-link')?.addEventListener('click', function () {
        var raw = (document.getElementById('location_link_paste')?.value || '').trim();
        var m = raw.match(/(?:q=|@|loc:)?(-?\d{1,2}\.\d{3,8})[\s,]+(-?\d{1,3}\.\d{3,8})/);
        if (m) {
            setCoords(parseFloat(m[1]), parseFloat(m[2]), true);
        }
    });

    document.getElementById('btn-use-current-gps')?.addEventListener('click', function () {
        if (!navigator.geolocation) {
            alert('GPS geolocation is not supported on this browser.');
            return;
        }
        navigator.geolocation.getCurrentPosition(function (pos) {
            setCoords(pos.coords.latitude, pos.coords.longitude, true);
        }, function (err) {
            alert('Unable to read GPS: ' + err.message);
        }, { enableHighAccuracy: true, timeout: 10000 });
    });

    [latInput, lngInput].forEach(function (inp) {
        inp.addEventListener('change', function () {
            var la = parseFloat(latInput.value);
            var ln = parseFloat(lngInput.value);
            if (!isNaN(la) && !isNaN(ln)) {
                setCoords(la, ln, true);
            }
        });
    });
});
</script>
@endpush
@endonce
