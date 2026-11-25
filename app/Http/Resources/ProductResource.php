<?php

namespace App\Http\Resources;

use Illuminate\Http\Resources\Json\JsonResource;

class ProductResource extends JsonResource
{
    public function toArray($request): array
    {
        $data = $this->resource->only([
            'id', 'name', 'print_name', 'code', 'type', 'barcode_symbology',
            'brand_id', 'category_id', 'unit_id', 'purchase_unit_id', 'sale_unit_id',
            'cost', 'profit_margin', 'profit_margin_type', 'price', 'wholesale_price',
            'qty', 'alert_quantity', 'daily_sale_objective', 'promotion', 'promotion_price',
            'starting_date', 'last_date', 'tax_id', 'tax_method', 'hsn_code', 'image',
            'is_batch', 'is_imei', 'is_variant', 'is_diffPrice', 'featured', 'product_details',
            'short_description', 'tags', 'meta_title', 'meta_description',
            'warranty', 'guarantee', 'warranty_type', 'guarantee_type',
            'in_stock', 'track_inventory', 'is_active', 'is_online',
            'kitchen_id', 'menu_type', 'extras', 'is_addon', 'variant_option', 'variant_value',
            'is_water_logistics', 'water_vertical_type', 'water_capacity_spec', 'water_compartment_config',
            'billing_mode', 'unload_mode', 'total_volume_kl', 'segments_json', 'full_load_price', 'rate_per_kl',
            'base_km_limit', 'excess_km_rate', 'motor_pump_rate', 'waiting_charge_rate',
        ]);
        $segments = is_array($this->resource->segments_json) ? array_values($this->resource->segments_json) : [];
        $data['segments'] = $segments;
        if (!empty($segments)) {
            $sums = [0.0];
            foreach ($segments as $seg) {
                $vol = round((float) (is_array($seg) ? ($seg['volume_kl'] ?? $seg['capacity_kl'] ?? 0) : 0), 2);
                if ($vol <= 0) {
                    continue;
                }
                foreach ($sums as $s) {
                    $sums[] = round($s + $vol, 2);
                }
                $sums = array_values(array_unique($sums));
            }
            $supported = array_values(array_filter($sums, fn ($v) => $v > 0));
            sort($supported);
            $data['supported_capacities'] = $supported;
        } elseif ((float) ($this->resource->total_volume_kl ?? 0) > 0) {
            $data['supported_capacities'] = [(float) $this->resource->total_volume_kl];
        } else {
            $data['supported_capacities'] = [];
        }
        foreach (['category', 'brand', 'unit'] as $relation) {
            if ($this->resource->relationLoaded($relation)) $data[$relation] = $this->resource->$relation?->only(['id', 'name', 'unit_name', 'code']);
        }
        if ($this->resource->relationLoaded('productWarehouse')) {
            $data['product_warehouse'] = $this->resource->productWarehouse->map(fn ($stock) => $stock->only(['id', 'product_id', 'warehouse_id', 'variant_id', 'product_batch_id', 'qty'])
                + ['warehouse' => $stock->warehouse?->only(['id', 'name'])])->all();
        }
        return $data;
    }
}
