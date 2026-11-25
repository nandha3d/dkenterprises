@php
    $activeVertical = strtolower(trim((string) ($companyIndustry ?? '')));
    $isBulkWater = $activeVertical === 'bulk_water';
    $isPackagedWater = $activeVertical === 'packaged_water';
    $prodSegments = [];
    if (!empty($product?->segments_json)) {
        $prodSegments = is_array($product->segments_json)
            ? $product->segments_json
            : (json_decode((string) $product->segments_json, true) ?: []);
    }
@endphp

@if($isBulkWater)
<div class="mb-3" id="bulk-water-vertical-box">
    <x-ui.section-box variant="blue" title="Bulk Water Tanker & Segment-Wise Configuration" icon="truck">
        <input type="hidden" name="is_water_logistics" value="1">
        <input type="hidden" name="water_vertical_type" value="bulk_water">
        <div class="alert alert-info py-2 px-3 small mb-3">
            <i class="fa fa-tint mr-1"></i>
            <strong>Bulk Water Vertical Mode:</strong> Configure tanker volume (KL), compartment segments, and per-segment or full-load rates directly for fleet trips.
        </div>

        <div class="row">
            <div class="col-md-4 form-group mb-2">
                <label class="font-weight-bold small">Billing Mode</label>
                <select name="billing_mode" id="prod_bw_billing_mode" class="form-control form-control-sm">
                    <option value="segment" @selected(($product->billing_mode ?? '') === 'segment')>Segment-Wise Billing (Recommended)</option>
                    <option value="full_load" @selected(($product->billing_mode ?? '') === 'full_load')>Full Tanker Load Rate</option>
                    <option value="volume_kl" @selected(($product->billing_mode ?? 'volume_kl') === 'volume_kl')>Per KL Volume Rate</option>
                </select>
            </div>
            <div class="col-md-4 form-group mb-2">
                <label class="font-weight-bold small">Default Unload Behavior</label>
                <select name="unload_mode" id="prod_bw_unload_mode" class="form-control form-control-sm">
                    <option value="compartment_partial" @selected(($product->unload_mode ?? '') === 'compartment_partial')>Compartment / Partial Segment Unload</option>
                    <option value="full_load_only" @selected(($product->unload_mode ?? 'full_load_only') === 'full_load_only')>Full Tanker Unload Only</option>
                    <option value="custom_partial" @selected(($product->unload_mode ?? '') === 'custom_partial')>Custom Volume Partial Unload</option>
                </select>
            </div>
            <div class="col-md-4 form-group mb-2">
                <label class="font-weight-bold small">Total Volume Capacity (KL)</label>
                <input type="number" step="0.1" min="0" name="total_volume_kl" id="prod_bw_total_kl" class="form-control form-control-sm" value="{{ $product->total_volume_kl ?? '' }}" placeholder="e.g. 20">
            </div>
        </div>

        <div class="row">
            <div class="col-md-6 form-group mb-2">
                <label class="font-weight-bold small">Full Load Price (₹)</label>
                <input type="number" step="any" min="0" name="full_load_price" id="prod_bw_full_price" class="form-control form-control-sm" value="{{ $product->full_load_price ?? '' }}" placeholder="Flat full tanker load rate">
            </div>
            <div class="col-md-6 form-group mb-2">
                <label class="font-weight-bold small">Per KL Rate (₹ / KL)</label>
                <input type="number" step="any" min="0" name="rate_per_kl" id="prod_bw_rate_kl" class="form-control form-control-sm" value="{{ $product->rate_per_kl ?? '' }}" placeholder="Fallback per-KL rate">
            </div>
        </div>

        <div class="border rounded p-2 bg-light mb-3">
            <div class="d-flex justify-content-between align-items-center mb-2">
                <strong class="small text-dark"><i class="fa fa-th-large text-primary mr-1"></i> Custom Tanker Segments / Compartments</strong>
                <button type="button" class="btn btn-xs btn-primary" onclick="addProductSegmentRow()">
                    <i class="fa fa-plus"></i> Add Segment
                </button>
            </div>
            <div id="prod_bw_segments_list">
                @foreach($prodSegments as $sIdx => $seg)
                    <div class="row align-items-center mb-2 prod-bw-seg-row">
                        <div class="col-5">
                            <input type="text" name="segments[{{ $sIdx }}][label]" class="form-control form-control-sm" value="{{ $seg['label'] ?? ('Segment ' . ($sIdx + 1)) }}" placeholder="Segment Name">
                        </div>
                        <div class="col-3">
                            <input type="number" step="0.1" min="0.1" name="segments[{{ $sIdx }}][volume_kl]" class="form-control form-control-sm prod-bw-seg-vol" value="{{ $seg['volume_kl'] ?? $seg['capacity_kl'] ?? '' }}" placeholder="Vol KL" oninput="syncBulkProductTotals()">
                        </div>
                        <div class="col-3">
                            <input type="number" step="any" min="0" name="segments[{{ $sIdx }}][price]" class="form-control form-control-sm prod-bw-seg-price" value="{{ $seg['price'] ?? '' }}" placeholder="Price ₹" oninput="syncBulkProductTotals()">
                        </div>
                        <div class="col-1 text-right">
                            <button type="button" class="btn btn-xs btn-outline-danger" onclick="this.closest('.prod-bw-seg-row').remove(); syncBulkProductTotals();">&times;</button>
                        </div>
                    </div>
                @endforeach
            </div>
            <small class="text-muted">Adding segments calculates total capacity and suggested price automatically across mobile &amp; web trip sheets.</small>
        </div>

        <div class="row">
            <div class="col-md-3 form-group mb-0">
                <label class="small font-weight-bold">Base KM Limit</label>
                <input type="number" step="0.5" min="0" name="base_km_limit" class="form-control form-control-sm" value="{{ $product->base_km_limit ?? 10 }}">
            </div>
            <div class="col-md-3 form-group mb-0">
                <label class="small font-weight-bold">Excess ₹/KM</label>
                <input type="number" step="any" min="0" name="excess_km_rate" class="form-control form-control-sm" value="{{ $product->excess_km_rate ?? 45 }}">
            </div>
            <div class="col-md-3 form-group mb-0">
                <label class="small font-weight-bold">Motor Pump ₹/Min</label>
                <input type="number" step="any" min="0" name="motor_pump_rate" class="form-control form-control-sm" value="{{ $product->motor_pump_rate ?? 10 }}">
            </div>
            <div class="col-md-3 form-group mb-0">
                <label class="small font-weight-bold">Waiting ₹/Min</label>
                <input type="number" step="any" min="0" name="waiting_charge_rate" class="form-control form-control-sm" value="{{ $product->waiting_charge_rate ?? 15 }}">
            </div>
        </div>
    </x-ui.section-box>
</div>

<script>
    function addProductSegmentRow() {
        var container = document.getElementById('prod_bw_segments_list');
        if (!container) return;
        var idx = container.children.length;
        var row = document.createElement('div');
        row.className = 'row align-items-center mb-2 prod-bw-seg-row';
        row.innerHTML =
            '<div class="col-5"><input type="text" name="segments[' + idx + '][label]" class="form-control form-control-sm" value="Segment ' + (idx + 1) + '" placeholder="Segment Name"></div>' +
            '<div class="col-3"><input type="number" step="0.1" min="0.1" name="segments[' + idx + '][volume_kl]" class="form-control form-control-sm prod-bw-seg-vol" placeholder="Vol KL" oninput="syncBulkProductTotals()"></div>' +
            '<div class="col-3"><input type="number" step="any" min="0" name="segments[' + idx + '][price]" class="form-control form-control-sm prod-bw-seg-price" placeholder="Price ₹" oninput="syncBulkProductTotals()"></div>' +
            '<div class="col-1 text-right"><button type="button" class="btn btn-xs btn-outline-danger" onclick="this.closest(\'.prod-bw-seg-row\').remove(); syncBulkProductTotals();">&times;</button></div>';
        container.appendChild(row);
    }

    function syncBulkProductTotals() {
        var sumVol = 0, sumPrice = 0;
        document.querySelectorAll('#prod_bw_segments_list .prod-bw-seg-vol').forEach(function (el) {
            sumVol += parseFloat(el.value) || 0;
        });
        document.querySelectorAll('#prod_bw_segments_list .prod-bw-seg-price').forEach(function (el) {
            sumPrice += parseFloat(el.value) || 0;
        });
        if (sumVol > 0) {
            var klInput = document.getElementById('prod_bw_total_kl');
            if (klInput) klInput.value = Math.round(sumVol * 100) / 100;
        }
        if (sumPrice > 0) {
            var priceInput = document.querySelector('input[name="price"]');
            if (priceInput && (!priceInput.value || parseFloat(priceInput.value) === 0 || document.querySelectorAll('#prod_bw_segments_list .prod-bw-seg-row').length > 0)) {
                priceInput.value = Math.round(sumPrice * 100) / 100;
            }
        }
    }
</script>
@elseif($isPackagedWater)
<div class="mb-3" id="packaged-water-vertical-box">
    <x-ui.section-box variant="blue" title="20L Packaged Water Can Specification" icon="box">
        <input type="hidden" name="is_water_logistics" value="1">
        <input type="hidden" name="water_vertical_type" value="packaged_water">
        <div class="alert alert-info py-2 px-3 small mb-2">
            <i class="fa fa-check-circle mr-1"></i>
            <strong>Packaged Water Vertical:</strong> Strict 20L / Bottled Drinking Water item mode (Bulk Tanker segment options are hidden for this company).
        </div>
        <div class="form-group mb-0">
            <label class="font-weight-bold small">Container / Pack Specification</label>
            <input type="text" name="water_capacity_spec" class="form-control form-control-sm" value="{{ $product->water_capacity_spec ?? '20L Can' }}" placeholder="e.g. 20L Polycarbonate Can">
        </div>
    </x-ui.section-box>
</div>
@endif
