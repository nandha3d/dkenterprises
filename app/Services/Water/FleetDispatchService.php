<?php

namespace App\Services\Water;

use App\Models\Company;
use App\Models\Delivery;
use App\Models\DeliverySchedule;
use App\Models\Employee;
use App\Models\Product;
use App\Models\Sale;
use App\Models\SalesOrder;
use App\Models\User;
use App\Models\WaterCanDelivery;
use App\Models\WaterTanker;
use App\Models\WaterTankerTrip;
use App\Support\StaffIdentityResolver;
use Carbon\Carbon;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Validation\ValidationException;

class FleetDispatchService
{
    public const VALID_VEHICLE_TYPES = [
        'truck',
        'auto',
        'tanker',
        'can_vehicle',
    ];

    public const DEFAULT_VEHICLE_TYPES = [
        [
            'code' => 'truck',
            'label' => 'Truck (Tata 407/Ace)',
            'default_unit' => 'CANS',
            'is_bulk_water' => false,
            'supports_compartments' => false,
        ],
        [
            'code' => 'auto',
            'label' => 'Auto (Piaggio Ape)',
            'default_unit' => 'CANS',
            'is_bulk_water' => false,
            'supports_compartments' => false,
        ],
        [
            'code' => 'tanker',
            'label' => 'Bulk Water Tanker (KL)',
            'default_unit' => 'KL',
            'is_bulk_water' => true,
            'supports_compartments' => true,
        ],
        [
            'code' => 'can_vehicle',
            'label' => 'Can Delivery Van',
            'default_unit' => 'CANS',
            'is_bulk_water' => false,
            'supports_compartments' => false,
        ],
    ];

    public const STAGE_PENDING_VEHICLE = 'pending_vehicle';
    public const STAGE_VEHICLE_ASSIGNED = 'vehicle_assigned';
    public const STAGE_DRIVER_ASSIGNED = 'driver_assigned';
    public const STAGE_DISPATCHED = 'dispatched';
    public const STAGE_COMPLETED = 'completed';

    /**
     * List customizable vehicle types for a company (stored in companies.settings_json['fleet_vehicle_types']),
     * enriched with live active vehicle counts and safe deletion flags.
     */
    public function getVehicleTypes(?int $companyId = null): array
    {
        $rawTypes = self::DEFAULT_VEHICLE_TYPES;

        if ($companyId && Schema::hasTable('companies')) {
            $company = Company::find($companyId);
            if ($company) {
                $settings = is_array($company->settings_json)
                    ? $company->settings_json
                    : (json_decode((string) $company->settings_json, true) ?: []);
                if (!empty($settings['fleet_vehicle_types']) && is_array($settings['fleet_vehicle_types'])) {
                    $rawTypes = array_values(array_filter(
                        $settings['fleet_vehicle_types'],
                        fn ($item) => is_array($item) && !empty($item['code']) && !empty($item['label'])
                    ));
                }
            }
        }

        if (empty($rawTypes)) {
            $rawTypes = self::DEFAULT_VEHICLE_TYPES;
        }

        $counts = collect();
        if (Schema::hasTable('water_tankers') && Schema::hasColumn('water_tankers', 'vehicle_type')) {
            $counts = DB::table('water_tankers')
                ->where('is_active', true)
                ->when($companyId, fn ($q) => $q->where(function ($sub) use ($companyId) {
                    $sub->where('company_id', $companyId)->orWhereNull('company_id');
                }))
                ->select('vehicle_type', DB::raw('COUNT(*) as cnt'))
                ->groupBy('vehicle_type')
                ->pluck('cnt', 'vehicle_type');
        }

        $totalTypesCount = count($rawTypes);

        return array_values(array_map(function (array $t) use ($counts, $totalTypesCount) {
            $code = strtolower(trim((string) $t['code']));
            $vCount = (int) ($counts[$code] ?? 0);
            return [
                'code' => $code,
                'label' => trim((string) $t['label']),
                'default_unit' => strtoupper(trim((string) ($t['default_unit'] ?? 'KL'))),
                'is_bulk_water' => (bool) ($t['is_bulk_water'] ?? ($code === 'tanker')),
                'supports_compartments' => (bool) ($t['supports_compartments'] ?? ($code === 'tanker')),
                'vehicles_count' => $vCount,
                'can_delete' => ($vCount === 0 && $totalTypesCount > 1),
            ];
        }, $rawTypes));
    }

    /**
     * Add a new customizable vehicle type directly inside the company settings.
     */
    public function addVehicleType(int $companyId, array $input): array
    {
        $label = trim((string) ($input['label'] ?? $input['name'] ?? ''));
        if ($label === '') {
            throw ValidationException::withMessages([
                'label' => 'Vehicle type name is required.',
            ]);
        }

        $rawCode = trim((string) ($input['code'] ?? ''));
        if ($rawCode === '') {
            $rawCode = preg_replace('/[^a-z0-9]+/', '_', strtolower($label)) ?? '';
        }
        $code = trim((string) $rawCode, '_');
        $code = substr($code, 0, 32);

        if ($code === '' || !preg_match('/^[a-z0-9][a-z0-9_-]*$/', $code)) {
            throw ValidationException::withMessages([
                'code' => 'Vehicle type code must contain letters or numbers.',
            ]);
        }

        $unit = strtoupper(trim((string) ($input['default_unit'] ?? 'KL')));
        if (!in_array($unit, ['KL', 'CANS', 'LITERS'], true)) {
            $unit = 'KL';
        }

        $isBulkWater = filter_var($input['is_bulk_water'] ?? ($unit === 'KL'), FILTER_VALIDATE_BOOLEAN);
        $supportsCompartments = filter_var($input['supports_compartments'] ?? $isBulkWater, FILTER_VALIDATE_BOOLEAN);

        $company = Company::findOrFail($companyId);
        $settings = is_array($company->settings_json)
            ? $company->settings_json
            : (json_decode((string) $company->settings_json, true) ?: []);

        $existingList = !empty($settings['fleet_vehicle_types']) && is_array($settings['fleet_vehicle_types'])
            ? array_values($settings['fleet_vehicle_types'])
            : self::DEFAULT_VEHICLE_TYPES;

        foreach ($existingList as $item) {
            $itemCode = strtolower(trim((string) ($item['code'] ?? '')));
            $itemLabel = strtolower(trim((string) ($item['label'] ?? '')));
            if ($itemCode === $code || $itemLabel === strtolower($label)) {
                throw ValidationException::withMessages([
                    'label' => "Vehicle type '{$label}' already exists.",
                ]);
            }
        }

        $newType = [
            'code' => $code,
            'label' => $label,
            'default_unit' => $unit,
            'is_bulk_water' => $isBulkWater,
            'supports_compartments' => $supportsCompartments,
        ];
        $existingList[] = $newType;

        $settings['fleet_vehicle_types'] = array_values($existingList);
        $company->settings_json = $settings;
        $company->save();

        return [
            'type' => $newType,
            'types' => $this->getVehicleTypes($companyId),
        ];
    }

    /**
     * Delete a vehicle type from the company unless active vehicles still use it or it's the last remaining type.
     */
    public function deleteVehicleType(int $companyId, string $code): array
    {
        $code = strtolower(trim($code));
        $company = Company::findOrFail($companyId);
        $settings = is_array($company->settings_json)
            ? $company->settings_json
            : (json_decode((string) $company->settings_json, true) ?: []);

        $existingList = !empty($settings['fleet_vehicle_types']) && is_array($settings['fleet_vehicle_types'])
            ? array_values($settings['fleet_vehicle_types'])
            : self::DEFAULT_VEHICLE_TYPES;

        $matched = null;
        foreach ($existingList as $item) {
            if (strtolower(trim((string) ($item['code'] ?? ''))) === $code) {
                $matched = $item;
                break;
            }
        }

        if (!$matched) {
            throw ValidationException::withMessages([
                'code' => "Vehicle type '{$code}' was not found.",
            ]);
        }

        if (count($existingList) <= 1) {
            throw ValidationException::withMessages([
                'code' => 'At least one vehicle type must remain configured.',
            ]);
        }

        $activeCount = (int) DB::table('water_tankers')
            ->where('is_active', true)
            ->where('vehicle_type', $code)
            ->where(function ($sub) use ($companyId) {
                $sub->where('company_id', $companyId)->orWhereNull('company_id');
            })
            ->count();

        if ($activeCount > 0) {
            throw ValidationException::withMessages([
                'code' => "Cannot delete vehicle type '{$matched['label']}' because {$activeCount} active vehicle(s) use it. Reassign or remove those vehicles first.",
            ]);
        }

        $filtered = array_values(array_filter(
            $existingList,
            fn ($item) => strtolower(trim((string) ($item['code'] ?? ''))) !== $code
        ));

        $settings['fleet_vehicle_types'] = $filtered;
        $company->settings_json = $settings;
        $company->save();

        return [
            'deleted_code' => $code,
            'types' => $this->getVehicleTypes($companyId),
        ];
    }

    /**
     * Create or update a fleet vehicle (Truck, Auto, Tanker, Can Vehicle, or custom type),
     * including customizable compartment splits (full-load vs 2/3/N partial unload)
     * and linked ERP water product + pricing.
     */
    public function upsertVehicle(array $data, ?int $id = null, ?int $companyId = null): WaterTanker
    {
        $existingVehicle = $id ? WaterTanker::findOrFail($id) : null;
        $effectiveCompanyId = $companyId ?? ($existingVehicle?->company_id ? (int) $existingVehicle->company_id : 1);

        // If linking an existing configurable bulk-water product on create, inherit its segment/volume specs
        // unless this specific vehicle supplies custom compartments or capacity overrides.
        $linkedProduct = null;
        if (!empty($data['default_product_id']) && Schema::hasTable('products')) {
            $linkedProduct = Product::withoutGlobalScopes()
                ->where('id', (int) $data['default_product_id'])
                ->where(fn ($q) => $q->where('company_id', $effectiveCompanyId)->orWhereNull('company_id'))
                ->first();
        } elseif ($existingVehicle && $existingVehicle->default_product_id && Schema::hasTable('products')) {
            $linkedProduct = Product::withoutGlobalScopes()->find($existingVehicle->default_product_id);
        }

        if ($linkedProduct && !$existingVehicle) {
            $prodSegs = Schema::hasColumn('products', 'segments_json') && is_array($linkedProduct->segments_json)
                ? $linkedProduct->segments_json
                : [];
            $hasExplicitComps = array_key_exists('compartments', $data)
                || array_key_exists('compartments_json', $data)
                || array_key_exists('unload_mode', $data);
            if (!empty($prodSegs) && !$hasExplicitComps) {
                $data['compartments'] = $prodSegs;
                $data['unload_mode'] = ($linkedProduct->unload_mode ?: null) ?: WaterTanker::UNLOAD_COMPARTMENT_PARTIAL;
            } elseif (!$hasExplicitComps && !empty($linkedProduct->unload_mode)) {
                $data['unload_mode'] = $linkedProduct->unload_mode;
            }
            if (!array_key_exists('billing_mode', $data) && !empty($linkedProduct->billing_mode)) {
                $data['billing_mode'] = $linkedProduct->billing_mode;
            }
            if (!array_key_exists('full_load_rate', $data) && $linkedProduct->full_load_price !== null) {
                $data['full_load_rate'] = (float) $linkedProduct->full_load_price;
            }
            if (!array_key_exists('rate_per_kl', $data) && $linkedProduct->rate_per_kl !== null) {
                $data['rate_per_kl'] = (float) $linkedProduct->rate_per_kl;
            }
            if (!array_key_exists('capacity_value', $data) && !array_key_exists('capacity_kl', $data) && (float) ($linkedProduct->total_volume_kl ?? 0) > 0) {
                $data['capacity_value'] = (float) $linkedProduct->total_volume_kl;
            }
        }

        $availableTypes = collect($this->getVehicleTypes($effectiveCompanyId))->keyBy('code');
        $fallbackType = $existingVehicle?->vehicle_type ?: 'tanker';
        $vehicleType = strtolower(trim((string) ($data['vehicle_type'] ?? $fallbackType)));
        if (!$availableTypes->has($vehicleType)) {
            if ($vehicleType !== '' && in_array($vehicleType, self::VALID_VEHICLE_TYPES, true)) {
                // Allowed canonical type
            } elseif ($existingVehicle) {
                $vehicleType = $existingVehicle->vehicle_type ?: 'tanker';
            } else {
                throw ValidationException::withMessages([
                    'vehicle_type' => "Unknown vehicle type '{$vehicleType}'. Please add this vehicle type first.",
                ]);
            }
        }
        $typeMeta = $availableTypes->get($vehicleType);

        $vehicleNumber = strtoupper(trim((string) ($data['vehicle_number'] ?? ($existingVehicle?->vehicle_number ?? ''))));
        if ($vehicleNumber === '') {
            throw ValidationException::withMessages([
                'vehicle_number' => 'Vehicle registration number is required.',
            ]);
        }

        // Validate uniqueness of vehicle number
        $dupQuery = WaterTanker::where('vehicle_number', $vehicleNumber);
        if ($id) {
            $dupQuery->where('id', '!=', $id);
        }
        if ($dupQuery->exists()) {
            throw ValidationException::withMessages([
                'vehicle_number' => "Vehicle number '{$vehicleNumber}' already exists in fleet.",
            ]);
        }

        // Validate driver assignment if provided
        $hasDriverKey = array_key_exists('driver_employee_id', $data) || array_key_exists('driver_user_id', $data);
        $driverEmployeeId = $hasDriverKey
            ? (!empty($data['driver_employee_id']) ? (int) $data['driver_employee_id'] : null)
            : $existingVehicle?->driver_employee_id;
        $driverUserId = $hasDriverKey
            ? (!empty($data['driver_user_id']) ? (int) $data['driver_user_id'] : null)
            : $existingVehicle?->driver_user_id;
        $driverName = trim((string) ($data['driver_name'] ?? ($hasDriverKey ? '' : ($existingVehicle?->driver_name ?? ''))));
        $driverPhone = trim((string) ($data['driver_phone'] ?? ($hasDriverKey ? '' : ($existingVehicle?->driver_phone ?? ''))));

        if ($driverEmployeeId || $driverUserId) {
            $driverEmployee = $driverEmployeeId ? Employee::find($driverEmployeeId) : Employee::where('user_id', $driverUserId)->first();
            $driverUser = $driverUserId ? User::find($driverUserId) : ($driverEmployee?->user_id ? User::find($driverEmployee->user_id) : null);

            $this->validateDriverAssignment($driverEmployee ?? $driverUser, $vehicleType);

            if ($driverEmployee) {
                $driverEmployeeId = $driverEmployee->id;
                $driverUserId = $driverEmployee->user_id ?: $driverUserId;
                if ($driverName === '') {
                    $driverName = $driverEmployee->name;
                }
                if ($driverPhone === '') {
                    $driverPhone = $driverEmployee->phone_number;
                }
            } elseif ($driverUser) {
                $driverUserId = $driverUser->id;
                if ($driverName === '') {
                    $driverName = $driverUser->name;
                }
                if ($driverPhone === '') {
                    $driverPhone = $driverUser->phone;
                }
            }
        }

        $defaultUnit = $typeMeta['default_unit'] ?? ($vehicleType === 'can_vehicle' ? 'CANS' : 'KL');
        $rawCapVal = $data['capacity_value']
            ?? $data['capacity_kl']
            ?? ($existingVehicle?->capacity_value ?: $existingVehicle?->capacity_kl ?: 0);
        $capacityVal = (float) $rawCapVal;
        $capacityUnit = strtoupper(trim((string) ($data['capacity_unit'] ?? ($existingVehicle?->capacity_unit ?: $defaultUnit))));

        $compConfig = $this->normalizeCompartmentConfig($data, $capacityVal, $capacityUnit, $typeMeta, $existingVehicle);
        $productConfig = $this->resolveOrCreateVehicleProduct($data, $effectiveCompanyId, $compConfig, $existingVehicle);

        $rawBillingMode = strtolower(trim((string) ($data['billing_mode'] ?? '')));
        $hasSegmentPrices = collect($compConfig['compartments_json'] ?? [])->contains(
            fn ($row) => is_array($row) && isset($row['price']) && (float) $row['price'] > 0
        );
        if (in_array($rawBillingMode, [WaterTanker::BILLING_SEGMENT, WaterTanker::BILLING_FULL_LOAD, WaterTanker::BILLING_VOLUME_KL], true)) {
            $billingMode = $rawBillingMode;
        } elseif ($hasSegmentPrices) {
            $billingMode = WaterTanker::BILLING_SEGMENT;
        } elseif ($linkedProduct && !empty($linkedProduct->billing_mode)) {
            $billingMode = (string) $linkedProduct->billing_mode;
        } elseif ($existingVehicle && !empty($existingVehicle->billing_mode)) {
            $billingMode = (string) $existingVehicle->billing_mode;
        } else {
            $billingMode = WaterTanker::BILLING_VOLUME_KL;
        }

        if ($compConfig['unload_mode'] === WaterTanker::UNLOAD_COMPARTMENT_PARTIAL && !empty($compConfig['compartments_json'])) {
            $compConfig['compartment_notes'] = trim((string) ($data['compartment_notes'] ?? ''))
                ?: $this->buildSegmentConfigSummary(
                    $compConfig['compartments_json'],
                    $billingMode,
                    $compConfig['unload_mode'],
                    (float) $compConfig['capacity_kl'],
                    $productConfig['full_load_rate']
                );
        }

        $payload = [
            'vehicle_type' => $vehicleType,
            'vehicle_number' => $vehicleNumber,
            'model_type' => $data['model_type'] ?? ($existingVehicle?->model_type ?? ($typeMeta['label'] ?? ($vehicleType === 'auto' ? 'Piaggio Ape Auto' : ($vehicleType === 'truck' ? 'Tata 407 Truck' : 'Water Tanker')))),
            'vehicle_variant' => $data['vehicle_variant'] ?? $existingVehicle?->vehicle_variant,
            'capacity_value' => $compConfig['capacity_value'],
            'capacity_unit' => $capacityUnit,
            'capacity_kl' => $compConfig['capacity_kl'],
            'capacity_liters' => $compConfig['capacity_liters'],
            'unload_mode' => $compConfig['unload_mode'],
            'billing_mode' => $billingMode,
            'has_compartments' => $compConfig['has_compartments'],
            'compartment_count' => $compConfig['compartment_count'],
            'compartments_json' => $compConfig['compartments_json'],
            'supported_capacities_json' => $compConfig['supported_capacities_json'],
            'compartment_notes' => $compConfig['compartment_notes'],
            'allow_custom_qty_override' => $compConfig['allow_custom_qty_override'],
            'default_product_id' => $productConfig['default_product_id'],
            'rate_per_kl' => $productConfig['rate_per_kl'],
            'full_load_rate' => $productConfig['full_load_rate'],
            'driver_employee_id' => $driverEmployeeId,
            'driver_user_id' => $driverUserId,
            'driver_name' => $driverName !== '' ? $driverName : null,
            'driver_phone' => $driverPhone !== '' ? $driverPhone : null,
            'gps_tracker_id' => $data['gps_tracker_id'] ?? $existingVehicle?->gps_tracker_id,
            'fuel_type' => $data['fuel_type'] ?? ($existingVehicle?->fuel_type ?? 'diesel'),
            'availability_status' => $data['availability_status'] ?? ($existingVehicle?->availability_status ?? 'available'),
            'notes' => $data['notes'] ?? $existingVehicle?->notes,
            'is_active' => isset($data['is_active']) ? (bool) $data['is_active'] : ($existingVehicle ? (bool) $existingVehicle->is_active : true),
        ];

        if ($companyId) {
            $payload['company_id'] = $companyId;
        }

        if ($existingVehicle) {
            $existingVehicle->update($payload);
            $vehicle = $existingVehicle;
        } else {
            $vehicle = WaterTanker::create($payload);
        }

        // If a default driver was assigned, also link the default vehicle in HRM Employee
        if ($driverEmployeeId && Schema::hasColumn('employees', 'default_vehicle_id')) {
            Employee::where('id', $driverEmployeeId)->update([
                'default_vehicle_id' => $vehicle->id,
                'assigned_vehicle_type' => $vehicleType,
            ]);
        }

        return $vehicle->fresh(['defaultProduct', 'driverEmployee', 'driverUser']);
    }

    /**
     * Normalize compartment structure, unload mode, and valid partial-unload sums.
     */
    private function normalizeCompartmentConfig(
        array $data,
        float $capacityVal,
        string $capacityUnit,
        ?array $typeMeta = null,
        ?WaterTanker $existing = null
    ): array {
        $hasUnloadModeInput = array_key_exists('unload_mode', $data)
            || array_key_exists('has_compartments', $data)
            || array_key_exists('compartments', $data)
            || array_key_exists('compartments_json', $data);

        $rawMode = $data['unload_mode'] ?? ($existing?->unload_mode ?? null);
        if (!$rawMode) {
            $hasCompFlag = filter_var($data['has_compartments'] ?? ($existing?->has_compartments ?? false), FILTER_VALIDATE_BOOLEAN);
            $rawMode = $hasCompFlag ? WaterTanker::UNLOAD_COMPARTMENT_PARTIAL : WaterTanker::UNLOAD_FULL_ONLY;
        }
        $unloadMode = strtolower(trim((string) $rawMode));
        if (!in_array($unloadMode, [
            WaterTanker::UNLOAD_FULL_ONLY,
            WaterTanker::UNLOAD_COMPARTMENT_PARTIAL,
            WaterTanker::UNLOAD_CUSTOM_PARTIAL,
        ], true)) {
            $unloadMode = WaterTanker::UNLOAD_FULL_ONLY;
        }

        if (array_key_exists('allow_custom_qty_override', $data)) {
            $allowCustom = filter_var($data['allow_custom_qty_override'], FILTER_VALIDATE_BOOLEAN);
        } elseif ($existing) {
            $allowCustom = (bool) $existing->allow_custom_qty_override;
        } else {
            $allowCustom = $unloadMode !== WaterTanker::UNLOAD_FULL_ONLY;
        }

        $capacityKl = $capacityUnit === 'KL'
            ? round($capacityVal, 2)
            : ($capacityUnit === 'LITERS' ? round($capacityVal / 1000.0, 2) : round($capacityVal * 0.02, 2));

        if ($unloadMode === WaterTanker::UNLOAD_COMPARTMENT_PARTIAL) {
            $rawComps = $data['compartments'] ?? $data['compartments_json'] ?? ($hasUnloadModeInput ? null : $existing?->compartments_json);
            if (is_string($rawComps)) {
                $rawComps = json_decode($rawComps, true);
            }

            $compartments = [];
            if (is_array($rawComps)) {
                $compartments = $this->normalizeProductSegments($rawComps);
            }

            // If user specified compartment_count >= 2 without individual items, auto-split total capacity cleanly
            $requestedCount = (int) ($data['compartment_count'] ?? 0);
            if (count($compartments) < 2 && $requestedCount >= 2 && $capacityKl > 0) {
                $compartments = [];
                $base = round($capacityKl / $requestedCount, 2);
                $running = 0.0;
                for ($i = 1; $i <= $requestedCount; $i++) {
                    $part = ($i === $requestedCount) ? round($capacityKl - $running, 2) : $base;
                    $running += $part;
                    $compartments[] = [
                        'index' => $i,
                        'code' => "SEG-{$i}",
                        'label' => "Segment {$i}",
                        'volume_kl' => $part,
                        'capacity_kl' => $part,
                        'price' => null,
                        'product_id' => null,
                    ];
                }
            }

            if (count($compartments) < 2) {
                throw ValidationException::withMessages([
                    'compartments' => 'Compartment partial-unload vehicles require at least 2 compartments with positive KL capacities.',
                ]);
            }

            $sumKl = round(array_sum(array_column($compartments, 'capacity_kl')), 2);
            $effectiveValue = $capacityUnit === 'KL' ? $sumKl : ($capacityVal > 0 ? $capacityVal : $sumKl);
            $supported = $this->computeSubsetCapacities(array_column($compartments, 'capacity_kl'));
            $notes = trim((string) ($data['compartment_notes'] ?? ''));
            if ($notes === '') {
                $notes = $this->buildSegmentConfigSummary($compartments, WaterTanker::BILLING_VOLUME_KL, $unloadMode, $sumKl);
            }

            return [
                'unload_mode' => $unloadMode,
                'has_compartments' => true,
                'compartment_count' => count($compartments),
                'compartments_json' => $compartments,
                'supported_capacities_json' => $supported,
                'compartment_notes' => $notes,
                'capacity_value' => $effectiveValue,
                'capacity_kl' => $sumKl,
                'capacity_liters' => round($sumKl * 1000.0, 2),
                'allow_custom_qty_override' => $allowCustom,
            ];
        }

        if ($unloadMode === WaterTanker::UNLOAD_CUSTOM_PARTIAL) {
            $supported = [];
            if (!empty($data['supported_capacities']) && is_array($data['supported_capacities'])) {
                $supported = array_values(array_unique(array_filter(array_map('floatval', $data['supported_capacities']), fn ($v) => $v > 0)));
                sort($supported);
            } elseif ($capacityKl > 0) {
                $supported = [$capacityKl];
            }
            $notes = trim((string) ($data['compartment_notes'] ?? ''));
            if ($notes === '' && $capacityKl > 0) {
                $notes = "Flexible tank up to {$capacityKl}KL (custom partial unload allowed)";
            }

            return [
                'unload_mode' => $unloadMode,
                'has_compartments' => false,
                'compartment_count' => 1,
                'compartments_json' => [],
                'supported_capacities_json' => $supported,
                'compartment_notes' => $notes !== '' ? $notes : null,
                'capacity_value' => $capacityVal,
                'capacity_kl' => $capacityKl,
                'capacity_liters' => $capacityUnit === 'LITERS' ? $capacityVal : round($capacityKl * 1000.0, 2),
                'allow_custom_qty_override' => true,
            ];
        }

        // Default: full_load_only (single chamber — unload everything)
        $supported = $capacityKl > 0 ? [$capacityKl] : [];
        $notes = trim((string) ($data['compartment_notes'] ?? ''));
        if ($notes === '' && $capacityKl > 0 && ($capacityUnit === 'KL' || !empty($typeMeta['is_bulk_water']))) {
            $notes = "Single tank {$capacityKl}KL full load only";
        }

        return [
            'unload_mode' => WaterTanker::UNLOAD_FULL_ONLY,
            'has_compartments' => false,
            'compartment_count' => 1,
            'compartments_json' => [],
            'supported_capacities_json' => $supported,
            'compartment_notes' => $notes !== '' ? $notes : null,
            'capacity_value' => $capacityVal,
            'capacity_kl' => $capacityKl,
            'capacity_liters' => $capacityUnit === 'LITERS' ? $capacityVal : round($capacityKl * 1000.0, 2),
            'allow_custom_qty_override' => $allowCustom,
        ];
    }

    /**
     * Normalize configurable segments / compartments with independent volumes and segment prices.
     */
    public function normalizeProductSegments(array $rawSegments, ?float $fallbackRatePerKl = null): array
    {
        $segments = [];
        $idx = 1;
        foreach ($rawSegments as $row) {
            if (!is_array($row)) {
                continue;
            }
            $volKl = round((float) ($row['volume_kl'] ?? $row['capacity_kl'] ?? $row['kl'] ?? $row['capacity'] ?? 0), 2);
            if ($volKl <= 0) {
                continue;
            }
            $label = trim((string) ($row['label'] ?? $row['name'] ?? "Segment {$idx}"));
            if ($label === '') {
                $label = "Segment {$idx}";
            }
            $code = strtoupper(trim((string) ($row['code'] ?? "SEG-{$idx}"))) ?: "SEG-{$idx}";
            $rawPrice = $row['price'] ?? $row['segment_price'] ?? null;
            $segPrice = null;
            if ($rawPrice !== null && $rawPrice !== '' && is_numeric($rawPrice) && (float) $rawPrice > 0) {
                $segPrice = round((float) $rawPrice, 2);
            } elseif ($fallbackRatePerKl !== null && $fallbackRatePerKl > 0) {
                $segPrice = round($volKl * $fallbackRatePerKl, 2);
            }

            $segments[] = [
                'index' => $idx,
                'code' => $code,
                'label' => $label,
                'volume_kl' => $volKl,
                'capacity_kl' => $volKl,
                'price' => $segPrice,
                'product_id' => !empty($row['product_id']) ? (int) $row['product_id'] : null,
            ];
            $idx++;
        }

        return $segments;
    }

    /**
     * Human-readable summary of a configurable bulk water product or vehicle tank.
     */
    public function buildSegmentConfigSummary(
        array $segments,
        string $billingMode,
        string $unloadMode,
        float $totalKl,
        ?float $fullLoadPrice = null
    ): string {
        $modeLabel = match ($billingMode) {
            Product::BILLING_SEGMENT => 'Segment-Wise',
            Product::BILLING_FULL_LOAD => 'Full Load',
            default => 'Per KL',
        };

        if (!empty($segments)) {
            $parts = array_map(function (array $s) {
                $vol = rtrim(rtrim(number_format((float) ($s['volume_kl'] ?? $s['capacity_kl'] ?? 0), 2, '.', ''), '0'), '.');
                $pricePart = (isset($s['price']) && (float) $s['price'] > 0)
                    ? ' ₹' . rtrim(rtrim(number_format((float) $s['price'], 2, '.', ''), '0'), '.')
                    : '';
                return ($s['label'] ?? 'Seg') . " {$vol}KL{$pricePart}";
            }, $segments);
            $count = count($segments);
            $suffix = $fullLoadPrice && $fullLoadPrice > 0
                ? " · Full Load ₹" . rtrim(rtrim(number_format($fullLoadPrice, 2, '.', ''), '0'), '.')
                : '';
            return "{$count} Segments (" . implode(' + ', $parts) . ") · {$modeLabel}{$suffix}";
        }

        $vol = rtrim(rtrim(number_format($totalKl, 2, '.', ''), '0'), '.');
        $prefix = $unloadMode === WaterTanker::UNLOAD_FULL_ONLY ? "Single Tank {$vol}KL" : "Flexible {$vol}KL";
        $suffix = $fullLoadPrice && $fullLoadPrice > 0
            ? " · ₹" . rtrim(rtrim(number_format($fullLoadPrice, 2, '.', ''), '0'), '.')
            : '';
        return "{$prefix} · {$modeLabel}{$suffix}";
    }

    /**
     * Ensure SEG (Segment), LOAD (Full Tanker Load), and KL (Kiloliter) UOMs + Bulk Water category exist for a company.
     */
    public function ensureBulkWaterCatalogDefaults(int $companyId): array
    {
        $categoryId = null;
        if (Schema::hasTable('categories')) {
            $categoryId = DB::table('categories')
                ->where('company_id', $companyId)
                ->where('is_active', true)
                ->orderByRaw("CASE WHEN LOWER(name) LIKE '%water%' THEN 0 ELSE 1 END")
                ->value('id');
            if (!$categoryId) {
                $catCols = array_flip(Schema::getColumnListing('categories'));
                $catData = array_intersect_key([
                    'name' => 'Bulk Water Supply',
                    'company_id' => $companyId,
                    'default_hsn_code' => '22019090',
                    'is_active' => 1,
                    'created_at' => now(),
                    'updated_at' => now(),
                ], $catCols);
                $categoryId = (int) DB::table('categories')->insertGetId($catData);
            }
        }

        $unitIds = [];
        if (Schema::hasTable('units')) {
            $unitCols = array_flip(Schema::getColumnListing('units'));
            $desired = [
                'SEG' => 'Tank Segment',
                'LOAD' => 'Full Tanker Load',
                'KL' => 'Kiloliter (1000L)',
            ];
            foreach ($desired as $uCode => $uName) {
                $foundId = DB::table('units')
                    ->where('company_id', $companyId)
                    ->whereRaw('UPPER(unit_code) = ?', [$uCode])
                    ->value('id');
                if (!$foundId) {
                    $uData = array_intersect_key([
                        'unit_code' => $uCode,
                        'unit_name' => $uName,
                        'base_unit' => null,
                        'operator' => '*',
                        'operation_value' => 1,
                        'is_active' => 1,
                        'company_id' => $companyId,
                        'created_at' => now(),
                        'updated_at' => now(),
                    ], $unitCols);
                    $foundId = (int) DB::table('units')->insertGetId($uData);
                }
                $unitIds[$uCode] = (int) $foundId;
            }
        }

        return [
            'category_id' => (int) ($categoryId ?: 1),
            'unit_ids' => $unitIds,
        ];
    }

    /**
     * Resolve selected compartment/segment objects from IDs, codes, or explicit segment maps.
     */
    public function resolveSelectedSegments(?WaterTanker $tanker, mixed $selectedInput): array
    {
        if (is_string($selectedInput)) {
            $decoded = json_decode($selectedInput, true);
            $selectedInput = is_array($decoded) ? $decoded : null;
        }
        if (!is_array($selectedInput) || empty($selectedInput)) {
            return [];
        }

        $sourceList = is_array($tanker?->compartments_json) && !empty($tanker->compartments_json)
            ? $tanker->compartments_json
            : (is_array($tanker?->defaultProduct?->segments_json) ? $tanker->defaultProduct->segments_json : []);

        $byIndex = [];
        $byCode = [];
        $byLabel = [];
        foreach ($sourceList as $pos => $seg) {
            if (!is_array($seg)) {
                continue;
            }
            $sIdx = (int) ($seg['index'] ?? ($pos + 1));
            $byIndex[$sIdx] = $seg + ['index' => $sIdx];
            if (!empty($seg['code'])) {
                $byCode[strtoupper(trim((string) $seg['code']))] = $byIndex[$sIdx];
            }
            if (!empty($seg['label'])) {
                $byLabel[strtolower(trim((string) $seg['label']))] = $byIndex[$sIdx];
            }
        }

        $resolved = [];
        $fallbackIdx = 1;
        foreach ($selectedInput as $item) {
            if (is_numeric($item)) {
                $sIdx = (int) $item;
                if (isset($byIndex[$sIdx])) {
                    $matched = $byIndex[$sIdx];
                    $vol = round((float) ($matched['volume_kl'] ?? $matched['capacity_kl'] ?? 0), 2);
                    if ($vol > 0) {
                        $resolved[] = [
                            'index' => $sIdx,
                            'code' => (string) ($matched['code'] ?? "SEG-{$sIdx}"),
                            'label' => (string) ($matched['label'] ?? "Segment {$sIdx}"),
                            'volume_kl' => $vol,
                            'capacity_kl' => $vol,
                            'price' => isset($matched['price']) && (float) $matched['price'] > 0 ? round((float) $matched['price'], 2) : null,
                        ];
                    }
                }
                continue;
            }

            if (is_string($item)) {
                $key = trim($item);
                $matched = $byCode[strtoupper($key)] ?? $byLabel[strtolower($key)] ?? null;
                if ($matched) {
                    $sIdx = (int) ($matched['index'] ?? $fallbackIdx);
                    $vol = round((float) ($matched['volume_kl'] ?? $matched['capacity_kl'] ?? 0), 2);
                    if ($vol > 0) {
                        $resolved[] = [
                            'index' => $sIdx,
                            'code' => (string) ($matched['code'] ?? "SEG-{$sIdx}"),
                            'label' => (string) ($matched['label'] ?? "Segment {$sIdx}"),
                            'volume_kl' => $vol,
                            'capacity_kl' => $vol,
                            'price' => isset($matched['price']) && (float) $matched['price'] > 0 ? round((float) $matched['price'], 2) : null,
                        ];
                    }
                }
                $fallbackIdx++;
                continue;
            }

            if (is_array($item)) {
                $sIdx = isset($item['index']) ? (int) $item['index'] : null;
                $sCode = strtoupper(trim((string) ($item['code'] ?? '')));
                $sLabel = strtolower(trim((string) ($item['label'] ?? '')));
                $matched = ($sIdx && isset($byIndex[$sIdx]))
                    ? $byIndex[$sIdx]
                    : ($sCode !== '' && isset($byCode[$sCode])
                        ? $byCode[$sCode]
                        : ($sLabel !== '' && isset($byLabel[$sLabel]) ? $byLabel[$sLabel] : []));

                $effectiveIdx = (int) ($item['index'] ?? ($matched['index'] ?? $fallbackIdx));
                $vol = round((float) ($item['volume_kl'] ?? $item['capacity_kl'] ?? $item['kl'] ?? ($matched['volume_kl'] ?? $matched['capacity_kl'] ?? 0)), 2);
                $rawPrice = $item['price'] ?? $item['segment_price'] ?? ($matched['price'] ?? null);
                $segPrice = ($rawPrice !== null && $rawPrice !== '' && (float) $rawPrice > 0) ? round((float) $rawPrice, 2) : null;

                if ($vol > 0) {
                    $resolved[] = [
                        'index' => $effectiveIdx,
                        'code' => (string) ($item['code'] ?? ($matched['code'] ?? "SEG-{$effectiveIdx}")),
                        'label' => trim((string) ($item['label'] ?? ($matched['label'] ?? "Segment {$effectiveIdx}"))),
                        'volume_kl' => $vol,
                        'capacity_kl' => $vol,
                        'price' => $segPrice,
                    ];
                }
                $fallbackIdx++;
            }
        }

        return array_values($resolved);
    }

    /**
     * Compute every distinct positive subset sum from compartment capacities.
     */
    public function computeSubsetCapacities(array $quantities): array
    {
        $sums = [0.0];
        foreach ($quantities as $q) {
            $val = round((float) $q, 2);
            if ($val <= 0) {
                continue;
            }
            $current = $sums;
            foreach ($current as $s) {
                $sums[] = round($s + $val, 2);
            }
            $sums = array_values(array_unique($sums));
        }

        $positive = array_values(array_filter($sums, fn ($s) => $s > 0));
        sort($positive);
        return $positive;
    }

    /**
     * Attach an existing ERP product or create a new bulk water product connected directly to this vehicle.
     */
    private function resolveOrCreateVehicleProduct(
        array $data,
        int $companyId,
        array $compConfig,
        ?WaterTanker $existingVehicle = null
    ): array {
        $productId = array_key_exists('default_product_id', $data)
            ? (!empty($data['default_product_id']) ? (int) $data['default_product_id'] : null)
            : $existingVehicle?->default_product_id;

        $ratePerKl = array_key_exists('rate_per_kl', $data)
            ? ($data['rate_per_kl'] !== null && $data['rate_per_kl'] !== '' ? (float) $data['rate_per_kl'] : null)
            : $existingVehicle?->rate_per_kl;

        $fullLoadRate = array_key_exists('full_load_rate', $data)
            ? ($data['full_load_rate'] !== null && $data['full_load_rate'] !== '' ? (float) $data['full_load_rate'] : null)
            : $existingVehicle?->full_load_rate;

        $newProductInput = $data['new_product'] ?? $data['create_product'] ?? null;
        if (is_array($newProductInput) && !empty(trim((string) ($newProductInput['name'] ?? '')))) {
            $newProductInput['billing_mode'] = $newProductInput['billing_mode'] ?? ($data['billing_mode'] ?? null);
            $newProductInput['unload_mode'] = $newProductInput['unload_mode'] ?? ($compConfig['unload_mode'] ?? null);
            $newProductInput['full_load_price'] = $newProductInput['full_load_price'] ?? $fullLoadRate;
            $newProductInput['rate_per_kl'] = $newProductInput['rate_per_kl'] ?? $ratePerKl;
            $createdProduct = $this->createInlineWaterProduct($newProductInput, $companyId, $compConfig, $ratePerKl);
            $productId = (int) $createdProduct->id;
            if ($ratePerKl === null && (float) ($createdProduct->rate_per_kl ?? 0) > 0) {
                $ratePerKl = (float) $createdProduct->rate_per_kl;
            } elseif ($ratePerKl === null && (float) $createdProduct->price > 0 && ($createdProduct->billing_mode ?? 'volume_kl') === Product::BILLING_VOLUME_KL) {
                $ratePerKl = (float) $createdProduct->price;
            }
        } elseif ($productId) {
            $product = Product::withoutGlobalScopes()
                ->where('id', $productId)
                ->where(fn ($q) => $q->where('company_id', $companyId)->orWhereNull('company_id'))
                ->first();
            if (!$product) {
                throw ValidationException::withMessages([
                    'default_product_id' => 'Selected linked water product does not exist for this company.',
                ]);
            }
            if ($ratePerKl === null && (float) $product->price > 0) {
                $ratePerKl = (float) $product->price;
            }
            if (!empty($product->is_water_logistics)) {
                $updates = [];
                if (Schema::hasColumn('products', 'water_capacity_spec') && $compConfig['capacity_kl'] > 0) {
                    $updates['water_capacity_spec'] = $compConfig['capacity_kl'] . 'KL';
                }
                if (Schema::hasColumn('products', 'water_compartment_config') && !empty($compConfig['compartment_notes'])) {
                    $updates['water_compartment_config'] = $compConfig['compartment_notes'];
                }
                if (!empty($updates)) {
                    DB::table('products')->where('id', $product->id)->update($updates + ['updated_at' => now()]);
                }
            }
        }

        return [
            'default_product_id' => $productId,
            'rate_per_kl' => $ratePerKl,
            'full_load_rate' => $fullLoadRate,
        ];
    }

    private function createInlineWaterProduct(array $input, int $companyId, array $compConfig, ?float $fallbackRatePerKl): Product
    {
        $name = trim((string) $input['name']);
        $billingMode = strtolower(trim((string) ($input['billing_mode'] ?? '')));
        if (!in_array($billingMode, [Product::BILLING_SEGMENT, Product::BILLING_FULL_LOAD, Product::BILLING_VOLUME_KL], true)) {
            $hasPrices = collect($compConfig['compartments_json'] ?? [])->contains(
                fn ($c) => is_array($c) && isset($c['price']) && (float) $c['price'] > 0
            );
            $billingMode = $hasPrices ? Product::BILLING_SEGMENT : Product::BILLING_VOLUME_KL;
        }
        $unloadMode = (string) ($input['unload_mode'] ?? ($compConfig['unload_mode'] ?? WaterTanker::UNLOAD_FULL_ONLY));
        $segments = !empty($input['segments']) && is_array($input['segments'])
            ? $this->normalizeProductSegments($input['segments'], $fallbackRatePerKl)
            : ($compConfig['compartments_json'] ?? []);

        $fullLoadPrice = isset($input['full_load_price']) && $input['full_load_price'] !== ''
            ? round((float) $input['full_load_price'], 2)
            : null;
        $ratePerKl = isset($input['rate_per_kl']) && $input['rate_per_kl'] !== ''
            ? round((float) $input['rate_per_kl'], 2)
            : $fallbackRatePerKl;

        $segPriceSum = round(array_sum(array_map(fn ($s) => (float) ($s['price'] ?? 0), $segments)), 2);
        $rawPrice = isset($input['price']) && $input['price'] !== '' ? (float) $input['price'] : 0.0;
        if ($rawPrice > 0) {
            $price = round($rawPrice, 2);
        } elseif ($billingMode === Product::BILLING_FULL_LOAD && $fullLoadPrice > 0) {
            $price = $fullLoadPrice;
        } elseif ($billingMode === Product::BILLING_SEGMENT && ($fullLoadPrice > 0 || $segPriceSum > 0)) {
            $price = $fullLoadPrice ?: $segPriceSum;
        } else {
            $price = round((float) ($ratePerKl ?? 180.0), 2);
        }

        $cost = round((float) ($input['cost'] ?? round($price * 0.65, 2)), 2);
        $hsn = trim((string) ($input['hsn_code'] ?? '22019090')) ?: '22019090';

        $defaults = $this->ensureBulkWaterCatalogDefaults($companyId);
        $categoryId = !empty($input['category_id']) ? (int) $input['category_id'] : $defaults['category_id'];

        $unitId = !empty($input['unit_id']) ? (int) $input['unit_id'] : null;
        if (!$unitId) {
            $preferredUnitCode = match ($billingMode) {
                Product::BILLING_SEGMENT => 'SEG',
                Product::BILLING_FULL_LOAD => 'LOAD',
                default => 'KL',
            };
            $unitId = $defaults['unit_ids'][$preferredUnitCode] ?? ($defaults['unit_ids']['KL'] ?? 1);
        }

        $code = trim((string) ($input['code'] ?? ''));
        if ($code === '') {
            $prefix = strtoupper(substr(preg_replace('/[^A-Za-z0-9]/', '', $name) ?: 'BW', 0, 5));
            $code = $prefix . '-' . random_int(1000, 9999);
        }
        while (DB::table('products')->where('code', $code)->exists()) {
            $code .= '-' . random_int(10, 99);
        }

        $totalVolKl = round((float) ($compConfig['capacity_kl'] ?? 0), 2);
        if ($totalVolKl <= 0 && !empty($segments)) {
            $totalVolKl = round(array_sum(array_map(fn ($s) => (float) ($s['volume_kl'] ?? 0), $segments)), 2);
        }
        $configNotes = $this->buildSegmentConfigSummary($segments, $billingMode, $unloadMode, $totalVolKl, $fullLoadPrice);

        $productCols = array_flip(Schema::getColumnListing('products'));
        $insertData = array_intersect_key([
            'company_id' => $companyId,
            'name' => $name,
            'print_name' => $name,
            'code' => $code,
            'type' => in_array((string) ($input['type'] ?? 'service'), ['standard', 'combo', 'digital', 'service'], true)
                ? (string) ($input['type'] ?? 'service')
                : 'service',
            'barcode_symbology' => 'C128',
            'category_id' => $categoryId,
            'unit_id' => $unitId,
            'purchase_unit_id' => $unitId,
            'sale_unit_id' => $unitId,
            'cost' => $cost,
            'price' => $price,
            'qty' => 0,
            'hsn_code' => $hsn,
            'tax_id' => !empty($input['tax_id']) ? (int) $input['tax_id'] : null,
            'tax_method' => 1,
            'is_active' => true,
            'featured' => false,
            'is_water_logistics' => true,
            'water_vertical_type' => 'bulk_water',
            'water_capacity_spec' => ($totalVolKl > 0 ? ($totalVolKl . 'KL') : 'Bulk KL'),
            'water_compartment_config' => $configNotes,
            'billing_mode' => $billingMode,
            'unload_mode' => $unloadMode,
            'total_volume_kl' => $totalVolKl > 0 ? $totalVolKl : null,
            'segments_json' => !empty($segments) ? json_encode(array_values($segments), JSON_THROW_ON_ERROR) : null,
            'full_load_price' => $fullLoadPrice,
            'rate_per_kl' => $ratePerKl,
            'product_usage' => 'sale',
            'created_at' => now(),
            'updated_at' => now(),
        ], $productCols);

        $newId = (int) DB::table('products')->insertGetId($insertData);
        return Product::withoutGlobalScopes()->findOrFail($newId);
    }

    /**
     * Resolve effective water product, billing mode, and segment-wise / full-load / volume pricing
     * for a bulk tanker order or completed trip.
     */
    public function resolveVehicleProductForTrip(
        ?WaterTanker $tanker,
        int $companyId,
        float $waterKl,
        array $resolvedSegments = [],
        ?string $requestedBillingMode = null
    ): array {
        $product = $tanker?->defaultProduct;
        if (!$product && $tanker?->default_product_id) {
            $product = Product::withoutGlobalScopes()->find($tanker->default_product_id);
        }
        if (!$product) {
            $product = Product::withoutGlobalScopes()
                ->where('company_id', $companyId)
                ->where('is_active', true)
                ->where(fn ($q) => $q->where('code', 'BW-10KL')->orWhere('water_vertical_type', 'bulk_water'))
                ->orderBy('id')
                ->first();
        }

        $reqMode = $requestedBillingMode ? strtolower(trim($requestedBillingMode)) : '';
        $validModes = [Product::BILLING_SEGMENT, Product::BILLING_FULL_LOAD, Product::BILLING_VOLUME_KL];
        if (in_array($reqMode, $validModes, true)) {
            $billingMode = $reqMode;
        } elseif ($tanker && in_array((string) ($tanker->billing_mode ?? ''), $validModes, true)) {
            $billingMode = (string) $tanker->billing_mode;
        } elseif ($product && in_array((string) ($product->billing_mode ?? ''), $validModes, true)) {
            $billingMode = (string) $product->billing_mode;
        } else {
            $billingMode = Product::BILLING_VOLUME_KL;
        }

        $fullLoadRate = (float) ($tanker?->full_load_rate ?: ($product?->full_load_price ?: 0.0));
        $ratePerKl = (float) ($tanker?->rate_per_kl ?: ($product?->rate_per_kl ?: ($product?->price ?: 180.0)));
        $baseProductName = (string) ($product?->name ?: 'Bulk RO/Industrial Tanker Water');
        $productCode = (string) ($product?->code ?: 'BW-10KL');
        $hsnSac = (string) ($product?->hsn_code ?: '22019090');

        if ($billingMode === Product::BILLING_SEGMENT && !empty($resolvedSegments)) {
            $segCount = count($resolvedSegments);
            $derivedKl = round(array_sum(array_map(
                fn ($s) => (float) ($s['volume_kl'] ?? $s['capacity_kl'] ?? 0),
                $resolvedSegments
            )), 2);
            $effectiveKl = $derivedKl > 0 ? $derivedKl : max(0.5, $waterKl);

            $tankTotalSegs = is_array($tanker?->compartments_json) && !empty($tanker->compartments_json)
                ? count($tanker->compartments_json)
                : (is_array($product?->segments_json) ? count($product->segments_json) : 0);
            $isAllSegments = $tankTotalSegs > 0 && $segCount >= $tankTotalSegs;

            $enrichedSegs = [];
            $sumSegPrices = 0.0;
            foreach ($resolvedSegments as $seg) {
                $segVol = round((float) ($seg['volume_kl'] ?? $seg['capacity_kl'] ?? 0), 2);
                $segPrice = (isset($seg['price']) && (float) $seg['price'] > 0)
                    ? round((float) $seg['price'], 2)
                    : round($segVol * $ratePerKl, 2);
                $sumSegPrices += $segPrice;
                $enrichedSegs[] = $seg + ['effective_price' => $segPrice];
            }
            $sumSegPrices = round($sumSegPrices, 2);

            $suggestedTotal = ($isAllSegments && $fullLoadRate > 0)
                ? round($fullLoadRate, 2)
                : $sumSegPrices;

            $summaryParts = array_map(function (array $s) {
                $v = rtrim(rtrim(number_format((float) ($s['volume_kl'] ?? $s['capacity_kl'] ?? 0), 2, '.', ''), '0'), '.');
                return ($s['label'] ?? 'Segment') . " ({$v} KL)";
            }, $enrichedSegs);
            $billingSummary = "{$segCount} " . ($segCount === 1 ? 'Segment' : 'Segments') . ': ' . implode(' + ', $summaryParts);

            return [
                'product_id' => $product ? (int) $product->id : null,
                'product_code' => $productCode,
                'product_name' => $baseProductName . ' (' . $billingSummary . ')',
                'base_product_name' => $baseProductName,
                'hsn_sac' => $hsnSac,
                'unit_rate' => round($suggestedTotal / max(1, $segCount), 4),
                'suggested_total' => $suggestedTotal,
                'billing_mode' => Product::BILLING_SEGMENT,
                'segments_count' => $segCount,
                'billing_summary' => $billingSummary,
                'derived_kl' => $effectiveKl,
                'resolved_segments' => $enrichedSegs,
            ];
        }

        if ($billingMode === Product::BILLING_FULL_LOAD) {
            $effectiveKl = $waterKl > 0
                ? $waterKl
                : (float) ($tanker?->capacity_kl ?: ($product?->total_volume_kl ?: 10.0));
            $suggestedTotal = $fullLoadRate > 0
                ? round($fullLoadRate, 2)
                : round($ratePerKl * max(0.5, $effectiveKl), 2);
            $volText = rtrim(rtrim(number_format($effectiveKl, 2, '.', ''), '0'), '.');
            $billingSummary = "Full Tanker Load ({$volText} KL)";

            return [
                'product_id' => $product ? (int) $product->id : null,
                'product_code' => $productCode,
                'product_name' => "{$baseProductName} — {$billingSummary}",
                'base_product_name' => $baseProductName,
                'hsn_sac' => $hsnSac,
                'unit_rate' => $suggestedTotal,
                'suggested_total' => $suggestedTotal,
                'billing_mode' => Product::BILLING_FULL_LOAD,
                'segments_count' => null,
                'billing_summary' => $billingSummary,
                'derived_kl' => $effectiveKl,
                'resolved_segments' => [],
            ];
        }

        $isFullLoad = $tanker && $tanker->capacity_kl > 0 && abs($waterKl - (float) $tanker->capacity_kl) < 0.05;
        if ($isFullLoad && $fullLoadRate > 0) {
            $unitRate = round($fullLoadRate / max(0.5, $waterKl), 4);
            $suggestedTotal = round($fullLoadRate, 2);
        } else {
            $unitRate = $ratePerKl;
            $suggestedTotal = round($unitRate * max(0.5, $waterKl), 2);
        }

        $volText = rtrim(rtrim(number_format($waterKl, 2, '.', ''), '0'), '.');
        $productName = $product?->name
            ? ($product->name . ' (' . $volText . ' KL)')
            : ('Bulk RO/Industrial Tanker Water (' . $volText . ' KL)');

        return [
            'product_id' => $product ? (int) $product->id : null,
            'product_code' => $productCode,
            'product_name' => $productName,
            'base_product_name' => $baseProductName,
            'hsn_sac' => $hsnSac,
            'unit_rate' => $unitRate,
            'suggested_total' => $suggestedTotal,
            'billing_mode' => Product::BILLING_VOLUME_KL,
            'segments_count' => !empty($resolvedSegments) ? count($resolvedSegments) : null,
            'billing_summary' => null,
            'derived_kl' => $waterKl,
            'resolved_segments' => $resolvedSegments,
        ];
    }

    /**
     * Format a WaterTanker model consistently for API v1 list/detail responses.
     */
    public function formatVehicle(WaterTanker $v): array
    {
        $v->loadMissing([
            'defaultProduct:id,name,code,price,cost,hsn_code,tax_id,is_water_logistics,water_capacity_spec,water_compartment_config,billing_mode,unload_mode,total_volume_kl,segments_json,full_load_price,rate_per_kl',
            'driverUser:id,name,phone',
            'driverEmployee:id,name,phone_number,license_number,license_expiry_date',
        ]);

        $compartments = is_array($v->compartments_json) ? $v->compartments_json : [];
        $supported = is_array($v->supported_capacities_json) ? $v->supported_capacities_json : [];
        $capKl = (float) ($v->capacity_kl ?: 0);
        if (empty($supported) && $capKl > 0) {
            $supported = [$capKl];
        }

        $ratePerKl = $v->rate_per_kl !== null
            ? (float) $v->rate_per_kl
            : ($v->defaultProduct?->rate_per_kl !== null
                ? (float) $v->defaultProduct->rate_per_kl
                : ($v->defaultProduct ? (float) $v->defaultProduct->price : null));
        $fullLoadRate = $v->full_load_rate !== null
            ? (float) $v->full_load_rate
            : ($v->defaultProduct?->full_load_price !== null ? (float) $v->defaultProduct->full_load_price : null);
        $segmentsTotalPrice = round(array_sum(array_map(
            fn ($c) => is_array($c) ? (float) ($c['price'] ?? 0) : 0.0,
            $compartments
        )), 2);
        $effectiveFullLoadPrice = $fullLoadRate
            ?? ($segmentsTotalPrice > 0 ? $segmentsTotalPrice : ($ratePerKl !== null && $capKl > 0 ? round($ratePerKl * $capKl, 2) : null));
        $billingMode = (string) ($v->billing_mode ?: ($v->defaultProduct?->billing_mode ?: WaterTanker::BILLING_VOLUME_KL));

        return [
            'id' => (int) $v->id,
            'company_id' => $v->company_id ? (int) $v->company_id : null,
            'vehicle_type' => $v->vehicle_type ?: 'tanker',
            'vehicle_number' => $v->vehicle_number,
            'model_type' => $v->model_type,
            'vehicle_variant' => $v->vehicle_variant ?: $v->model_type,
            'capacity_value' => (float) ($v->capacity_value ?: $v->capacity_kl),
            'capacity_unit' => $v->capacity_unit ?: 'KL',
            'capacity_kl' => $capKl,
            'capacity_liters' => (float) ($v->capacity_liters ?: ($capKl * 1000)),
            'unload_mode' => $v->unload_mode ?: ($v->has_compartments ? WaterTanker::UNLOAD_COMPARTMENT_PARTIAL : WaterTanker::UNLOAD_FULL_ONLY),
            'billing_mode' => $billingMode,
            'has_compartments' => (bool) $v->has_compartments,
            'compartment_count' => (int) ($v->compartment_count ?: (count($compartments) ?: 1)),
            'compartments' => array_values($compartments),
            'supported_capacities' => array_values(array_map('floatval', $supported)),
            'segments_total_price' => $segmentsTotalPrice > 0 ? $segmentsTotalPrice : null,
            'compartment_notes' => $v->compartment_notes,
            'allow_custom_qty_override' => $v->allow_custom_qty_override !== null ? (bool) $v->allow_custom_qty_override : true,
            'default_product_id' => $v->default_product_id ? (int) $v->default_product_id : null,
            'default_product_name' => $v->defaultProduct?->name,
            'default_product_code' => $v->defaultProduct?->code,
            'default_product_price' => $v->defaultProduct ? (float) $v->defaultProduct->price : null,
            'default_product_hsn' => $v->defaultProduct?->hsn_code,
            'default_product_billing_mode' => $v->defaultProduct?->billing_mode,
            'default_product_segments' => is_array($v->defaultProduct?->segments_json) ? array_values($v->defaultProduct->segments_json) : [],
            'rate_per_kl' => $ratePerKl,
            'full_load_rate' => $fullLoadRate,
            'effective_full_load_price' => $effectiveFullLoadPrice,
            'gps_tracker_id' => $v->gps_tracker_id,
            'fuel_type' => $v->fuel_type ?: 'diesel',
            'availability_status' => $v->availability_status ?: 'available',
            'is_active' => (bool) $v->is_active,
            'driver_employee_id' => $v->driver_employee_id ? (int) $v->driver_employee_id : null,
            'driver_user_id' => $v->driver_user_id ? (int) $v->driver_user_id : null,
            'driver_name' => $v->driverEmployee?->name ?: $v->driverUser?->name ?: $v->driver_name,
            'driver_phone' => $v->driverEmployee?->phone_number ?: $v->driverUser?->phone ?: $v->driver_phone,
            'notes' => $v->notes,
        ];
    }

    /**
     * Strictly validate that an assigned person has a valid Driver role in Staff/HRM.
     * Rejects anyone who is not configured with Driver role (e.g. Sales, Cashier, Manager).
     */
    public function validateDriverAssignment(Employee|User|null $person, ?string $vehicleType = null): void
    {
        if (!$person) {
            throw ValidationException::withMessages([
                'driver' => 'A valid driver staff member must be specified.',
            ]);
        }

        $user = $person instanceof User ? $person : $person->user;
        $employee = $person instanceof Employee ? $person : Employee::where('user_id', $person->id)->first();

        // 1. Check if person is active
        if ($employee && !$employee->is_active) {
            throw ValidationException::withMessages([
                'driver' => "Staff member '{$employee->name}' is marked inactive in HRM.",
            ]);
        }
        if ($user && !$user->is_active) {
            throw ValidationException::withMessages([
                'driver' => "User account '{$user->name}' is inactive.",
            ]);
        }

        // 2. Enforce Driver Role strictly!
        $isDriver = StaffIdentityResolver::isDriverUserOrEmployee($user, $employee);
        if (!$isDriver) {
            $name = $employee?->name ?: $user?->name ?: 'The selected staff member';
            $vLabel = $vehicleType ? ucfirst(str_replace('_', ' ', $vehicleType)) : 'vehicle';
            throw ValidationException::withMessages([
                'driver' => "{$name} cannot be assigned as a driver for this {$vLabel}. Staff must hold a Driver role (Driver, Can Driver, or Tanker Driver) in HRM.",
            ]);
        }

        // 3. Check license expiry if recorded
        if ($employee && $employee->license_expiry_date) {
            $expiry = Carbon::parse($employee->license_expiry_date);
            if ($expiry->isPast()) {
                throw ValidationException::withMessages([
                    'driver' => "Driver '{$employee->name}' has an expired driving license (Expired on {$expiry->toDateString()}). Please renew license before assigning.",
                ]);
            }
        }
    }

    /**
     * Get list of available drivers for assignment:
     * - Must hold Driver role in HRM
     * - Must be active
     * - Must not be on approved leave today
     * - Must not currently be driving an active/in-transit trip
     * - Must match vehicle type capability if restricted
     */
    public function getAvailableDrivers(?string $vehicleType = null, ?int $companyId = null, ?string $date = null): Collection
    {
        StaffIdentityResolver::ensureDriverRoles();

        $targetDate = $date ? Carbon::parse($date)->toDateString() : Carbon::today()->toDateString();

        $query = Employee::withoutGlobalScopes()
            ->with(['user', 'defaultVehicle', 'designation'])
            ->where('is_active', true);

        if ($companyId) {
            $query->where('company_id', $companyId);
        }

        $employees = $query->get()->filter(function (Employee $emp) use ($vehicleType) {
            // Must have driver role
            if (!StaffIdentityResolver::isDriverUserOrEmployee($emp->user, $emp)) {
                return false;
            }

            // Check vehicle type capability match
            if ($vehicleType && !empty($emp->assigned_vehicle_type)) {
                $assignedType = strtolower(trim((string) $emp->assigned_vehicle_type));
                if ($assignedType !== 'both' && $assignedType !== $vehicleType) {
                    return false;
                }
            }

            return true;
        });

        // Collect busy driver IDs from active tanker trips and active can deliveries
        $busyDriverUserIds = collect();
        $busyDriverEmployeeIds = collect();

        if (Schema::hasTable('water_tanker_trips')) {
            $activeTankerTrips = DB::table('water_tanker_trips')
                ->whereIn('status', ['in_transit', 'filling', 'dispatched', 'active'])
                ->get(['driver_user_id', 'driver_employee_id']);

            $busyDriverUserIds = $busyDriverUserIds->merge($activeTankerTrips->pluck('driver_user_id')->filter());
            $busyDriverEmployeeIds = $busyDriverEmployeeIds->merge($activeTankerTrips->pluck('driver_employee_id')->filter());
        }

        if (Schema::hasTable('water_can_deliveries')) {
            $activeCanTrips = DB::table('water_can_deliveries')
                ->whereIn('status', ['in_transit', 'dispatched', 'assigned'])
                ->get(['driver_user_id', 'driver_employee_id']);

            $busyDriverUserIds = $busyDriverUserIds->merge($activeCanTrips->pluck('driver_user_id')->filter());
            $busyDriverEmployeeIds = $busyDriverEmployeeIds->merge($activeCanTrips->pluck('driver_employee_id')->filter());
        }

        // Collect drivers on approved leave today
        $leaveEmployeeIds = collect();
        if (Schema::hasTable('leaves')) {
            $leaveEmployeeIds = DB::table('leaves')
                ->where('status', 1) // Approved
                ->whereDate('start_date', '<=', $targetDate)
                ->whereDate('end_date', '>=', $targetDate)
                ->pluck('employee_id');
        }

        // Collect today's attendance for these employees
        $attendanceMap = collect();
        if (Schema::hasTable('attendances')) {
            $attendanceMap = DB::table('attendances')
                ->whereDate('date', $targetDate)
                ->whereIn('employee_id', $employees->pluck('id'))
                ->get()
                ->keyBy('employee_id');
        }

        return $employees->map(function (Employee $emp) use ($busyDriverUserIds, $busyDriverEmployeeIds, $leaveEmployeeIds, $attendanceMap) {
            $isOnLeave = $leaveEmployeeIds->contains($emp->id);
            $isBusy = $busyDriverEmployeeIds->contains($emp->id)
                || ($emp->user_id && $busyDriverUserIds->contains($emp->user_id));

            $att = $attendanceMap->get($emp->id);
            $isPresent = $att ? ($att->attendance_status === 'present' || (!empty($att->checkin) && empty($att->checkout))) : true;
            $isLate = (bool) ($att->is_late ?? false);

            $isAvailable = !$isOnLeave && !$isBusy;

            return [
                'id' => (int) $emp->id,
                'employee_id' => (int) $emp->id,
                'user_id' => $emp->user_id ? (int) $emp->user_id : null,
                'name' => $emp->name,
                'phone' => $emp->phone_number,
                'license_number' => $emp->license_number,
                'license_expiry_date' => $emp->license_expiry_date,
                'assigned_vehicle_type' => $emp->assigned_vehicle_type ?: 'both',
                'driver_allowance_rate' => (float) ($emp->driver_allowance_rate ?? 0),
                'default_vehicle_id' => $emp->default_vehicle_id,
                'default_vehicle_number' => $emp->defaultVehicle?->vehicle_number,
                'is_present' => $isPresent,
                'is_late' => $isLate,
                'is_on_leave' => $isOnLeave,
                'is_busy' => $isBusy,
                'is_available' => $isAvailable,
                'status_label' => $isOnLeave ? 'On Leave' : ($isBusy ? 'On Active Trip' : ($isPresent ? 'Available' : 'Not Checked In')),
            ];
        })->values();
    }

    /**
     * STEP 1: Assign Vehicle to Customer Order.
     * Truck/Auto/Tanker/Can vehicle is assigned first by Owner or Manager.
     */
    public function assignVehicleToOrder(string $orderType, int $orderId, int $vehicleId, ?int $actorId = null): array
    {
        $vehicle = WaterTanker::findOrFail($vehicleId);
        if (!$vehicle->is_active) {
            throw ValidationException::withMessages([
                'vehicle_id' => "Vehicle '{$vehicle->vehicle_number}' is marked inactive.",
            ]);
        }

        $now = now();
        $updates = [
            'vehicle_id' => $vehicle->id,
            'vehicle_type' => $vehicle->vehicle_type,
            'vehicle_number_snapshot' => $vehicle->vehicle_number,
            'vehicle_assigned_at' => $now,
            'vehicle_assigned_by' => $actorId,
            'dispatch_stage' => self::STAGE_VEHICLE_ASSIGNED,
            'updated_at' => $now,
        ];

        // Also sync legacy specific keys
        if ($orderType === 'tanker' || $orderType === 'water_tanker_trips') {
            $updates['tanker_id'] = $vehicle->id;
            DB::table('water_tanker_trips')->where('id', $orderId)->update($updates);
            $order = DB::table('water_tanker_trips')->where('id', $orderId)->first();
        } elseif ($orderType === 'can' || $orderType === 'water_can_deliveries') {
            DB::table('water_can_deliveries')->where('id', $orderId)->update($updates);
            $order = DB::table('water_can_deliveries')->where('id', $orderId)->first();
        } elseif ($orderType === 'sales_orders') {
            DB::table('sales_orders')->where('id', $orderId)->update($updates);
            $order = DB::table('sales_orders')->where('id', $orderId)->first();
        } elseif ($orderType === 'deliveries') {
            DB::table('deliveries')->where('id', $orderId)->update($updates);
            $order = DB::table('deliveries')->where('id', $orderId)->first();
        } elseif ($orderType === 'delivery_schedules') {
            DB::table('delivery_schedules')->where('id', $orderId)->update($updates);
            $order = DB::table('delivery_schedules')->where('id', $orderId)->first();
        } else {
            throw new \InvalidArgumentException("Unsupported order type '{$orderType}'.");
        }

        if (!$order) {
            throw new \RuntimeException("Order #{$orderId} not found in {$orderType}.");
        }

        return [
            'order_id' => $orderId,
            'order_type' => $orderType,
            'dispatch_stage' => self::STAGE_VEHICLE_ASSIGNED,
            'vehicle_id' => (int) $vehicle->id,
            'vehicle_type' => $vehicle->vehicle_type,
            'vehicle_number' => $vehicle->vehicle_number,
            'driver_assigned' => !empty($order->driver_employee_id) || !empty($order->driver_user_id),
            'message' => "Vehicle '{$vehicle->vehicle_number}' ({$vehicle->vehicle_type}) successfully assigned. Proceed to Step 2: Assign available driver.",
        ];
    }

    /**
     * STEP 2: Assign Available Driver to Customer Order.
     * STRICT PROCESS ENFORCEMENT:
     * 1. Requires vehicle to be assigned FIRST! Reject if vehicle is not assigned.
     * 2. Requires driver to have a Driver role in Staff/HRM. Reject non-driver staff.
     * 3. Requires driver to be available (not on another active trip, not on leave).
     * 4. Propagates driver and vehicle metadata to Sales and Delivery Challan records.
     */
    public function assignDriverToOrder(string $orderType, int $orderId, int $driverEmployeeOrUserId, ?int $actorId = null): array
    {
        $table = match ($orderType) {
            'tanker', 'water_tanker_trips' => 'water_tanker_trips',
            'can', 'water_can_deliveries' => 'water_can_deliveries',
            'sales_orders' => 'sales_orders',
            'deliveries' => 'deliveries',
            'delivery_schedules' => 'delivery_schedules',
            default => throw new \InvalidArgumentException("Unsupported order type '{$orderType}'."),
        };

        $order = DB::table($table)->where('id', $orderId)->first();
        if (!$order) {
            throw new \RuntimeException("Order #{$orderId} not found in {$table}.");
        }

        // 1. STRICT CHECK: Must have vehicle assigned FIRST!
        if (empty($order->vehicle_id) && empty($order->vehicle_number_snapshot)) {
            throw ValidationException::withMessages([
                'driver' => 'Order dispatch sequence violation: A vehicle (Truck/Auto/Tanker) must be assigned to the order BEFORE assigning a driver.',
            ]);
        }

        // 2. Resolve Driver from Staff/HRM
        $driverEmployee = Employee::find($driverEmployeeOrUserId)
            ?? Employee::where('user_id', $driverEmployeeOrUserId)->first();
        $driverUser = $driverEmployee?->user_id
            ? User::find($driverEmployee->user_id)
            : User::find($driverEmployeeOrUserId);

        if (!$driverEmployee && !$driverUser) {
            throw ValidationException::withMessages([
                'driver' => 'Driver staff record not found.',
            ]);
        }

        // 3. STRICT CHECK: Must hold Driver role in HRM!
        $this->validateDriverAssignment($driverEmployee ?? $driverUser, $order->vehicle_type ?? null);

        $driverEmployeeId = $driverEmployee?->id;
        $driverUserId = $driverUser?->id ?? $driverEmployee?->user_id;
        $driverName = $driverEmployee?->name ?: $driverUser?->name;
        $driverPhone = $driverEmployee?->phone_number ?: $driverUser?->phone;

        $now = now();
        $updates = [
            'driver_employee_id' => $driverEmployeeId,
            'driver_user_id' => $driverUserId,
            'driver_name_snapshot' => $driverName,
            'driver_phone_snapshot' => $driverPhone,
            'driver_assigned_at' => $now,
            'driver_assigned_by' => $actorId,
            'dispatch_stage' => self::STAGE_DRIVER_ASSIGNED,
            'updated_at' => $now,
        ];

        // Transition order status if pending
        if (isset($order->status) && in_array(strtolower((string) $order->status), ['pending', 'ordered', 'created'], true)) {
            $updates['status'] = 'dispatched';
        }

        DB::table($table)->where('id', $orderId)->update($updates);

        // 4. Propagate vehicle & driver metadata to linked Sales & Delivery Challans
        $saleId = $order->sale_id ?? null;
        if ($saleId && Schema::hasTable('sales')) {
            $saleUpdates = [
                'vehicle_id' => $order->vehicle_id,
                'vehicle_type' => $order->vehicle_type,
                'vehicle_number' => $order->vehicle_number_snapshot,
                'driver_employee_id' => $driverEmployeeId,
                'driver_user_id' => $driverUserId,
                'driver_name' => $driverName,
                'driver_phone' => $driverPhone,
            ];
            $saleCols = array_flip(Schema::getColumnListing('sales'));
            DB::table('sales')->where('id', $saleId)->update(array_intersect_key($saleUpdates, $saleCols));
        }

        if ($saleId && Schema::hasTable('delivery_challans')) {
            $dcUpdates = [
                'vehicle_id' => $order->vehicle_id,
                'vehicle_type' => $order->vehicle_type,
                'vehicle_number' => $order->vehicle_number_snapshot,
                'driver_employee_id' => $driverEmployeeId,
                'driver_user_id' => $driverUserId,
                'driver_name' => $driverName,
                'driver_phone' => $driverPhone,
            ];
            $dcCols = array_flip(Schema::getColumnListing('delivery_challans'));
            DB::table('delivery_challans')->where('sale_id', $saleId)->update(array_intersect_key($dcUpdates, $dcCols));
        }

        return [
            'order_id' => $orderId,
            'order_type' => $orderType,
            'dispatch_stage' => self::STAGE_DRIVER_ASSIGNED,
            'vehicle_id' => (int) $order->vehicle_id,
            'vehicle_type' => $order->vehicle_type,
            'vehicle_number' => $order->vehicle_number_snapshot,
            'driver_employee_id' => $driverEmployeeId ? (int) $driverEmployeeId : null,
            'driver_user_id' => $driverUserId ? (int) $driverUserId : null,
            'driver_name' => $driverName,
            'driver_phone' => $driverPhone,
            'message' => "Driver '{$driverName}' successfully assigned to Vehicle '{$order->vehicle_number_snapshot}'. Order is ready for dispatch.",
        ];
    }
}
