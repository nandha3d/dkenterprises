<?php

namespace App\Services\Water;

use App\Models\User;
use App\Models\VehicleGpsTrack;
use App\Support\StaffIdentityResolver;
use Carbon\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

class VehicleTrackAuditService
{
    public function haversineMeters(float $lat1, float $lng1, float $lat2, float $lng2): float
    {
        $earthRadius = 6371000.0;
        $dLat = deg2rad($lat2 - $lat1);
        $dLng = deg2rad($lng2 - $lng1);

        $a = sin($dLat / 2) * sin($dLat / 2)
            + cos(deg2rad($lat1)) * cos(deg2rad($lat2)) * sin($dLng / 2) * sin($dLng / 2);
        $c = 2 * atan2(sqrt($a), sqrt(max(0.0, 1.0 - $a)));

        return round($earthRadius * $c, 2);
    }

    /**
     * Record a single vehicle movement, stop, or GPS compliance event into vehicle_gps_tracks.
     */
    public function recordPoint(
        array $payload,
        ?User $user = null,
        ?int $explicitCompanyId = null,
        string $source = 'mobile'
    ): VehicleGpsTrack {
        $rawType = strtolower(trim((string) ($payload['vehicle_type'] ?? 'route')));
        $vehicleType = $rawType === 'tanker' ? 'tanker' : 'route';
        $vehicleId = max(1, (int) ($payload['vehicle_id'] ?? 1));

        $vehicleRow = $vehicleType === 'tanker'
            ? DB::table('water_tankers')->where('id', $vehicleId)->first()
            : DB::table('water_can_routes')->where('id', $vehicleId)->first();

        $companyId = $explicitCompanyId && $explicitCompanyId > 0
            ? $explicitCompanyId
            : (int) ($vehicleRow->company_id ?? ($user ? StaffIdentityResolver::resolveLockedCompanyId($user) : 1));
        if ($companyId <= 0) {
            $companyId = 1;
        }

        $recordedAt = now();
        if (! empty($payload['recorded_at'])) {
            try {
                $recordedAt = Carbon::parse((string) $payload['recorded_at'])->setTimezone(config('app.timezone', 'UTC'));
            } catch (\Throwable $e) {
                $recordedAt = now();
            }
        }
        $trackDate = $recordedAt->toDateString();

        $gpsEnabled = array_key_exists('gps_enabled', $payload)
            ? filter_var($payload['gps_enabled'], FILTER_VALIDATE_BOOLEAN)
            : true;
        $backgroundGpsEnabled = array_key_exists('background_gps_enabled', $payload)
            ? filter_var($payload['background_gps_enabled'], FILTER_VALIDATE_BOOLEAN)
            : true;
        $isMocked = array_key_exists('is_mocked', $payload)
            ? filter_var($payload['is_mocked'], FILTER_VALIDATE_BOOLEAN)
            : false;

        $lat = isset($payload['latitude']) && is_numeric($payload['latitude']) ? round((float) $payload['latitude'], 7) : null;
        $lng = isset($payload['longitude']) && is_numeric($payload['longitude']) ? round((float) $payload['longitude'], 7) : null;
        $hasValidCoords = $gpsEnabled && ! $isMocked && $lat !== null && $lng !== null && (abs($lat) > 0.0001 || abs($lng) > 0.0001);

        $speedKmh = isset($payload['speed']) && is_numeric($payload['speed'])
            ? round(max(0.0, (float) $payload['speed']), 2)
            : (isset($payload['speed_kmh']) && is_numeric($payload['speed_kmh']) ? round(max(0.0, (float) $payload['speed_kmh']), 2) : 0.0);

        $headingDeg = isset($payload['heading']) && is_numeric($payload['heading'])
            ? round((float) $payload['heading'], 2)
            : (isset($payload['heading_deg']) && is_numeric($payload['heading_deg']) ? round((float) $payload['heading_deg'], 2) : null);

        $accuracyMeters = isset($payload['accuracy']) && is_numeric($payload['accuracy'])
            ? round((float) $payload['accuracy'], 2)
            : (isset($payload['accuracy_meters']) && is_numeric($payload['accuracy_meters']) ? round((float) $payload['accuracy_meters'], 2) : null);

        $odometerKm = isset($payload['odometer']) && is_numeric($payload['odometer'])
            ? round((float) $payload['odometer'], 2)
            : (isset($payload['odometer_km']) && is_numeric($payload['odometer_km']) ? round((float) $payload['odometer_km'], 2) : null);

        $batteryLevel = isset($payload['battery_level']) && is_numeric($payload['battery_level'])
            ? max(0, min(100, (int) round((float) $payload['battery_level'])))
            : null;

        $tripId = isset($payload['trip_id']) && is_numeric($payload['trip_id']) && (int) $payload['trip_id'] > 0
            ? (int) $payload['trip_id']
            : null;

        // Idempotency guard for offline batch retries at identical second & coordinates
        $existing = VehicleGpsTrack::query()
            ->where('vehicle_type', $vehicleType)
            ->where('vehicle_id', $vehicleId)
            ->where('recorded_at', $recordedAt->format('Y-m-d H:i:s'))
            ->when($hasValidCoords, function ($q) use ($lat, $lng) {
                $q->whereBetween('latitude', [round($lat - 0.00001, 7), round($lat + 0.00001, 7)])
                    ->whereBetween('longitude', [round($lng - 0.00001, 7), round($lng + 0.00001, 7)]);
            })
            ->when(! $hasValidCoords, fn ($q) => $q->where('gps_enabled', $gpsEnabled)->where('is_mocked', $isMocked))
            ->first();

        if ($existing) {
            return $existing;
        }

        $distanceFromPrev = 0.0;
        if ($hasValidCoords) {
            $prev = VehicleGpsTrack::query()
                ->where('vehicle_type', $vehicleType)
                ->where('vehicle_id', $vehicleId)
                ->where('track_date', $trackDate)
                ->where('gps_enabled', true)
                ->where('is_mocked', false)
                ->whereNotNull('latitude')
                ->whereNotNull('longitude')
                ->where('recorded_at', '<=', $recordedAt)
                ->orderByDesc('recorded_at')
                ->orderByDesc('id')
                ->first();

            if ($prev && $prev->latitude !== null && $prev->longitude !== null) {
                $rawDist = $this->haversineMeters((float) $prev->latitude, (float) $prev->longitude, $lat, $lng);
                $elapsedSec = $prev->recorded_at ? max(1, $prev->recorded_at->diffInSeconds($recordedAt)) : 60;
                if ($rawDist < 3.0) {
                    $distanceFromPrev = 0.0;
                } elseif ($rawDist > 15000.0 && $elapsedSec < 60) {
                    $distanceFromPrev = 0.0;
                } else {
                    $distanceFromPrev = round($rawDist, 2);
                }
            }
        }

        if (! $gpsEnabled) {
            $movementState = 'gps_off';
        } elseif ($isMocked) {
            $movementState = 'mock_gps';
        } elseif ($speedKmh >= 3.0 || $distanceFromPrev >= 20.0) {
            $movementState = 'moving';
        } else {
            $movementState = 'idle';
        }

        $matchedCustomerId = null;
        $matchedCustomerName = null;
        if ($hasValidCoords && Schema::hasTable('customers')) {
            $custHasCompany = Schema::hasColumn('customers', 'company_id');
            $customers = DB::table('customers')
                ->where('is_active', true)
                ->when($custHasCompany, fn ($q) => $q->where('company_id', $companyId))
                ->whereNotNull('latitude')
                ->whereNotNull('longitude')
                ->get(['id', 'name', 'latitude', 'longitude', 'geofence_radius']);

            if ($customers->isEmpty() && $custHasCompany) {
                $customers = DB::table('customers')
                    ->where('is_active', true)
                    ->whereNotNull('latitude')
                    ->whereNotNull('longitude')
                    ->get(['id', 'name', 'latitude', 'longitude', 'geofence_radius']);
            }

            $bestDist = null;
            foreach ($customers as $c) {
                $dist = $this->haversineMeters($lat, $lng, (float) $c->latitude, (float) $c->longitude);
                $radius = max(25, (int) ($c->geofence_radius ?: 150));
                if ($dist <= $radius && ($bestDist === null || $dist < $bestDist)) {
                    $bestDist = $dist;
                    $matchedCustomerId = (int) $c->id;
                    $matchedCustomerName = (string) $c->name;
                }
            }
        }

        $vehicleNumber = $vehicleType === 'tanker'
            ? ($vehicleRow->vehicle_number ?? null)
            : ($vehicleRow->vehicle_no ?? null);
        $routeName = $vehicleType === 'route'
            ? ($vehicleRow->route_name ?? null)
            : null;
        $driverName = $user
            ? StaffIdentityResolver::resolveDisplayName($user, null, $companyId)
            : ($vehicleRow->driver_name ?? null);
        $driverUserId = $user?->id ?? ($vehicleRow->driver_user_id ?? null);

        $track = VehicleGpsTrack::create([
            'company_id' => $companyId,
            'vehicle_type' => $vehicleType,
            'vehicle_id' => $vehicleId,
            'vehicle_number' => $vehicleNumber,
            'route_name' => $routeName,
            'driver_user_id' => $driverUserId ? (int) $driverUserId : null,
            'driver_name' => $driverName,
            'trip_id' => $tripId,
            'recorded_at' => $recordedAt,
            'track_date' => $trackDate,
            'latitude' => $lat,
            'longitude' => $lng,
            'speed_kmh' => $speedKmh,
            'heading_deg' => $headingDeg,
            'accuracy_meters' => $accuracyMeters,
            'odometer_km' => $odometerKm,
            'distance_from_prev_meters' => $distanceFromPrev,
            'movement_state' => $movementState,
            'gps_enabled' => $gpsEnabled,
            'background_gps_enabled' => $backgroundGpsEnabled,
            'is_mocked' => $isMocked,
            'battery_level' => $batteryLevel,
            'customer_id' => $matchedCustomerId,
            'customer_name' => $matchedCustomerName,
            'source' => substr($source, 0, 24),
        ]);

        // Keep vehicle's latest live position synced if this point is newest
        if ($hasValidCoords && $vehicleRow) {
            $isNewest = empty($vehicleRow->last_ping_at);
            if (! $isNewest) {
                try {
                    $isNewest = $recordedAt->greaterThanOrEqualTo(Carbon::parse((string) $vehicleRow->last_ping_at));
                } catch (\Throwable $e) {
                    $isNewest = true;
                }
            }
            if ($isNewest) {
                if ($vehicleType === 'tanker') {
                    $update = [
                        'latitude' => $lat,
                        'longitude' => $lng,
                        'current_speed' => $speedKmh,
                        'last_ping_at' => $recordedAt,
                    ];
                    if ($odometerKm !== null) {
                        $update['current_odometer_km'] = $odometerKm;
                    }
                    DB::table('water_tankers')->where('id', $vehicleId)->update($update);
                } else {
                    DB::table('water_can_routes')->where('id', $vehicleId)->update([
                        'latitude' => $lat,
                        'longitude' => $lng,
                        'current_speed' => $speedKmh,
                        'last_ping_at' => $recordedAt,
                    ]);
                }
            }
        }

        return $track;
    }

    /**
     * Ingest offline buffered GPS track points chronologically.
     */
    public function recordBatch(
        array $points,
        ?User $user = null,
        ?int $explicitCompanyId = null
    ): array {
        usort($points, function ($a, $b) {
            $ta = is_array($a) ? (string) ($a['recorded_at'] ?? '') : '';
            $tb = is_array($b) ? (string) ($b['recorded_at'] ?? '') : '';
            return strcmp($ta, $tb);
        });

        $recordedCount = 0;
        $latest = null;
        foreach ($points as $pt) {
            if (! is_array($pt)) {
                continue;
            }
            $latest = $this->recordPoint($pt, $user, $explicitCompanyId, 'mobile_batch');
            $recordedCount++;
        }

        return [
            'recorded_count' => $recordedCount,
            'latest' => $latest?->toArray(),
        ];
    }

    /**
     * Retrieve full recorded route trail, detected stops, polyline, and summary metrics for a vehicle.
     */
    public function getVehicleAuditTrack(
        int $companyId,
        string $vehicleType,
        int $vehicleId,
        ?string $date = null,
        ?string $from = null,
        ?string $to = null,
        ?int $tripId = null
    ): array {
        $type = strtolower(trim($vehicleType)) === 'tanker' ? 'tanker' : 'route';
        $targetDate = $date ?: now()->toDateString();

        $query = VehicleGpsTrack::query()
            ->where('vehicle_type', $type)
            ->where('vehicle_id', $vehicleId)
            ->when($companyId > 0, fn ($q) => $q->where('company_id', $companyId))
            ->when($tripId !== null && $tripId > 0, fn ($q) => $q->where('trip_id', $tripId));

        if ($from !== null || $to !== null) {
            if ($from !== null) {
                $query->where('recorded_at', '>=', Carbon::parse($from));
            }
            if ($to !== null) {
                $query->where('recorded_at', '<=', Carbon::parse($to));
            }
        } else {
            $query->where('track_date', $targetDate);
        }

        $rows = $query->orderBy('recorded_at')->orderBy('id')->get();

        $totalDistanceMeters = 0.0;
        $speeds = [];
        $gpsOffEvents = 0;
        $mockEvents = 0;
        $movingMinutes = 0;
        $idleMinutes = 0;
        $polyline = [];
        $stops = [];
        $currentStop = null;

        $flushStop = function () use (&$currentStop, &$stops): void {
            if (! $currentStop) {
                return;
            }
            $durationMin = max(0, (int) round(
                Carbon::parse($currentStop['started_at'])->diffInSeconds(Carbon::parse($currentStop['ended_at'])) / 60
            ));
            if ($currentStop['customer_id'] !== null || $durationMin >= 2) {
                $currentStop['duration_minutes'] = $durationMin;
                $stops[] = $currentStop;
            }
            $currentStop = null;
        };

        $prevTime = null;
        foreach ($rows as $row) {
            $totalDistanceMeters += (float) $row->distance_from_prev_meters;
            if ($row->movement_state === 'gps_off') {
                $gpsOffEvents++;
            } elseif ($row->movement_state === 'mock_gps') {
                $mockEvents++;
            }

            if ($row->gps_enabled && ! $row->is_mocked && $row->latitude !== null && $row->longitude !== null) {
                $lat = (float) $row->latitude;
                $lng = (float) $row->longitude;
                if (abs($lat) > 0.0001 || abs($lng) > 0.0001) {
                    $polyline[] = [
                        'lat' => $lat,
                        'lng' => $lng,
                        'speed_kmh' => (float) $row->speed_kmh,
                        'recorded_at' => $row->recorded_at?->toIso8601String(),
                    ];
                }
                if ((float) $row->speed_kmh > 0) {
                    $speeds[] = (float) $row->speed_kmh;
                }
            }

            if ($prevTime && $row->recorded_at) {
                $deltaMin = min(30, max(0, $prevTime->diffInSeconds($row->recorded_at) / 60.0));
                if ($row->movement_state === 'moving') {
                    $movingMinutes += $deltaMin;
                } elseif ($row->movement_state === 'idle' || $row->movement_state === 'stop') {
                    $idleMinutes += $deltaMin;
                }
            }
            $prevTime = $row->recorded_at;

            $isStopCandidate = $row->gps_enabled
                && ! $row->is_mocked
                && $row->latitude !== null
                && $row->longitude !== null
                && ($row->movement_state === 'idle' || $row->movement_state === 'stop' || $row->customer_id !== null);

            if ($isStopCandidate) {
                $lat = (float) $row->latitude;
                $lng = (float) $row->longitude;
                $tsIso = $row->recorded_at?->toIso8601String() ?? now()->toIso8601String();
                if ($currentStop === null) {
                    $currentStop = [
                        'started_at' => $tsIso,
                        'ended_at' => $tsIso,
                        'latitude' => $lat,
                        'longitude' => $lng,
                        'customer_id' => $row->customer_id,
                        'customer_name' => $row->customer_name,
                        'duration_minutes' => 0,
                    ];
                } else {
                    $dist = $this->haversineMeters($currentStop['latitude'], $currentStop['longitude'], $lat, $lng);
                    if ($dist <= 60.0 && ($currentStop['customer_id'] === $row->customer_id || $currentStop['customer_id'] === null || $row->customer_id === null)) {
                        $currentStop['ended_at'] = $tsIso;
                        if ($currentStop['customer_id'] === null && $row->customer_id !== null) {
                            $currentStop['customer_id'] = $row->customer_id;
                            $currentStop['customer_name'] = $row->customer_name;
                        }
                    } else {
                        $flushStop();
                        $currentStop = [
                            'started_at' => $tsIso,
                            'ended_at' => $tsIso,
                            'latitude' => $lat,
                            'longitude' => $lng,
                            'customer_id' => $row->customer_id,
                            'customer_name' => $row->customer_name,
                            'duration_minutes' => 0,
                        ];
                    }
                }
            } else {
                $flushStop();
            }
        }
        $flushStop();

        $points = $rows->map(fn (VehicleGpsTrack $r) => [
            'id' => $r->id,
            'recorded_at' => $r->recorded_at?->toIso8601String(),
            'latitude' => $r->latitude,
            'longitude' => $r->longitude,
            'speed_kmh' => $r->speed_kmh,
            'heading_deg' => $r->heading_deg,
            'accuracy_meters' => $r->accuracy_meters,
            'odometer_km' => $r->odometer_km,
            'distance_from_prev_meters' => $r->distance_from_prev_meters,
            'movement_state' => $r->movement_state,
            'gps_enabled' => $r->gps_enabled,
            'background_gps_enabled' => $r->background_gps_enabled,
            'is_mocked' => $r->is_mocked,
            'customer_id' => $r->customer_id,
            'customer_name' => $r->customer_name,
            'driver_name' => $r->driver_name,
            'source' => $r->source,
        ])->values()->all();

        $vehicleMeta = $type === 'tanker'
            ? DB::table('water_tankers')->where('id', $vehicleId)->first()
            : DB::table('water_can_routes')->where('id', $vehicleId)->first();

        return [
            'vehicle' => [
                'vehicle_type' => $type,
                'vehicle_id' => $vehicleId,
                'vehicle_number' => $type === 'tanker'
                    ? ($vehicleMeta->vehicle_number ?? ($rows->first()?->vehicle_number ?? "Tanker #{$vehicleId}"))
                    : ($vehicleMeta->vehicle_no ?? ($rows->first()?->vehicle_number ?? "Route #{$vehicleId}")),
                'route_name' => $type === 'route'
                    ? ($vehicleMeta->route_name ?? ($rows->first()?->route_name ?? null))
                    : null,
                'driver_name' => $rows->last()?->driver_name ?? ($vehicleMeta->driver_name ?? null),
            ],
            'date' => $targetDate,
            'summary' => [
                'total_points' => $rows->count(),
                'total_distance_km' => round($totalDistanceMeters / 1000.0, 2),
                'max_speed_kmh' => $speeds !== [] ? round(max($speeds), 1) : 0.0,
                'avg_speed_kmh' => $speeds !== [] ? round(array_sum($speeds) / count($speeds), 1) : 0.0,
                'moving_minutes' => (int) round($movingMinutes),
                'idle_minutes' => (int) round($idleMinutes),
                'stop_count' => count($stops),
                'gps_off_events' => $gpsOffEvents,
                'mock_gps_events' => $mockEvents,
                'first_recorded_at' => $rows->first()?->recorded_at?->toIso8601String(),
                'last_recorded_at' => $rows->last()?->recorded_at?->toIso8601String(),
            ],
            'stops' => $stops,
            'polyline' => $polyline,
            'points' => $points,
        ];
    }

    /**
     * Aggregate daily movement statistics across vehicles for a company.
     */
    public function getFleetAuditSummary(int $companyId, ?string $date = null, ?string $industry = null): array
    {
        $targetDate = $date ?: now()->toDateString();

        $rows = VehicleGpsTrack::query()
            ->when($companyId > 0, fn ($q) => $q->where('company_id', $companyId))
            ->where('track_date', $targetDate)
            ->when($industry === 'bulk_water', fn ($q) => $q->where('vehicle_type', 'tanker'))
            ->when($industry === 'packaged_water', fn ($q) => $q->where('vehicle_type', 'route'))
            ->orderBy('recorded_at')
            ->get();

        $grouped = $rows->groupBy(fn (VehicleGpsTrack $r) => $r->vehicle_type . ':' . $r->vehicle_id);
        $vehicles = [];

        foreach ($grouped as $key => $items) {
            $first = $items->first();
            $last = $items->last();
            $vehicles[] = [
                'key' => $key,
                'vehicle_type' => $first->vehicle_type,
                'vehicle_id' => $first->vehicle_id,
                'vehicle_number' => $last->vehicle_number ?: ($first->vehicle_type === 'tanker' ? "Tanker #{$first->vehicle_id}" : "Route #{$first->vehicle_id}"),
                'route_name' => $last->route_name,
                'driver_name' => $last->driver_name,
                'total_points' => $items->count(),
                'total_distance_km' => round((float) $items->sum('distance_from_prev_meters') / 1000.0, 2),
                'max_speed_kmh' => round((float) $items->max('speed_kmh'), 1),
                'gps_off_events' => $items->where('movement_state', 'gps_off')->count(),
                'mock_gps_events' => $items->where('movement_state', 'mock_gps')->count(),
                'first_recorded_at' => $first->recorded_at?->toIso8601String(),
                'last_recorded_at' => $last->recorded_at?->toIso8601String(),
            ];
        }

        return [
            'date' => $targetDate,
            'vehicles' => $vehicles,
        ];
    }
}
