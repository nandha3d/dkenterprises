@extends('backend.layout.main')
@section('content')

@if(session()->has('message'))
    <div class="alert alert-success alert-dismissible text-center">
        <button type="button" class="close" data-dismiss="alert" aria-label="Close"><span aria-hidden="true">&times;</span></button>
        {{ session()->get('message') }}
    </div>
@endif

<section class="forms">
    <div class="container-fluid">
        @if($industry === 'packaged_water')
            {{-- ========================================================================= --}}
            {{-- VERTICAL: PACKAGED DRINKING WATER DISTRIBUTION (DK WATERS)                --}}
            {{-- ========================================================================= --}}
            <!-- Header -->
            <div class="row align-items-center mb-4">
                <div class="col-md-6 d-flex align-items-center">
                    <img src="{{ asset('images/drinka_logo.png') }}" class="mr-3 rounded u-maxh-48px u-maxw-140px u-of-contain" alt="Drinkaa Mineral Water">
                    <div>
                        <div class="d-flex align-items-center gap-2 mb-1">
                            <h3 class="font-weight-bold text-dark m-0">Packaged Drinking Water Distribution &amp; Logistics</h3>
                            <span class="badge px-2 py-1 ml-2 text-white" style="background-color: #0090D8;"><i class="dripicons-drop"></i> Packaged Water (20L) Vertical</span>
                        </div>
                        <p class="text-muted small m-0">Daily beat route distribution, loaded stock, packaged deliveries, empty container return ledger &amp; security deposits.</p>
                    </div>
                </div>
                <div class="col-md-6 text-right">
                    <a href="{{ route('water-logistics.schedules.index', ['vertical' => 'can']) }}" class="btn btn-outline-info btn-sm mr-1 mb-1">
                        <i class="fa fa-calendar"></i> Schedules
                    </a>
                    <a href="{{ route('fleet.tracking') }}" class="btn btn-outline-primary btn-sm mr-1 mb-1">
                        <i class="fa fa-map-marker"></i> Live Route GPS
                    </a>
                    <a href="{{ route('water-logistics.credit-aging') }}" class="btn btn-outline-danger btn-sm mr-1 mb-1">
                        <i class="dripicons-time-reverse"></i> Credit Aging
                    </a>
                    <button type="button" class="btn btn-outline-dark btn-sm mr-1 mb-1" onclick="openVehicleModal(null, 'can_vehicle')">
                        <i class="fa fa-truck"></i> + Vehicle
                    </button>
                    <button type="button" class="btn btn-primary btn-sm mr-1 mb-1" data-toggle="modal" data-target="#canOrderModal">
                        <i class="dripicons-plus"></i> Create Order
                    </button>
                    <button type="button" class="btn btn-success btn-sm mb-1" data-toggle="modal" data-target="#canDeliveryModal">
                        <i class="dripicons-plus"></i> Can Delivery
                    </button>
                </div>
            </div>

            <!-- KPI Metrics (Packaged Water Specific) -->
            <div class="row mb-4">
                <div class="col-md-3">
                    <div class="card border-0 shadow-sm rounded-lg p-3 bg-white">
                        <span class="small text-muted font-weight-600">Packaged Drinking Water Distributed</span>
                        <h3 class="font-weight-bold text-success m-0 mt-1">{{ number_format($totalCanDeliveries) }} Units</h3>
                        <small class="text-muted">Tata Ace daily beat deliveries</small>
                    </div>
                </div>
                <div class="col-md-3">
                    <div class="card border-0 shadow-sm rounded-lg p-3 bg-white">
                        <span class="small text-muted font-weight-600">Customer Cans in Custody</span>
                        <h3 class="font-weight-bold text-dark m-0 mt-1">{{ number_format($totalCansHeld) }} Cans</h3>
                        <small class="text-info">In active market circulation</small>
                    </div>
                </div>
                <div class="col-md-3">
                    <div class="card border-0 shadow-sm rounded-lg p-3 bg-white">
                        <span class="small text-muted font-weight-600">Anti-Theft Deposit Balance</span>
                        <h3 class="font-weight-bold text-primary m-0 mt-1">₹ {{ number_format($totalDepositHeld, 2) }}</h3>
                        <small class="text-muted">Container anti-loss security fund</small>
                    </div>
                </div>
                <div class="col-md-3">
                    <div class="card border-0 shadow-sm rounded-lg p-3 bg-white">
                        <span class="small text-muted font-weight-600">Can Route Revenue Billed</span>
                        <h3 class="font-weight-bold text-dark m-0 mt-1">₹ {{ number_format($totalCanRevenue, 2) }}</h3>
                        <small class="text-success">Synchronized with GL 4010</small>
                    </div>
                </div>
            </div>

            <!-- Tabs: Packaged Drinking Water Specific Workspaces -->
            <div class="card border-0 shadow-sm rounded-lg">
                <div class="card-header bg-white border-0 py-3">
                    <ul class="nav nav-tabs card-header-tabs" role="tablist">
                        <li class="nav-item">
                            <a class="nav-link active font-weight-bold" data-toggle="tab" href="#tab-can-deliveries" role="tab">
                                <i class="dripicons-drop text-success mr-1"></i> Daily Packaged Water Deliveries &amp; Manifests
                            </a>
                        </li>
                        <li class="nav-item">
                            <a class="nav-link font-weight-bold" data-toggle="tab" href="#tab-can-inventory" role="tab">
                                <i class="dripicons-stack text-primary mr-1"></i> Customer Container Balances &amp; Deposit Ledger
                            </a>
                        </li>
                        <li class="nav-item">
                            <a class="nav-link font-weight-bold" data-toggle="tab" href="#tab-can-routes" role="tab">
                                <i class="dripicons-direction text-info mr-1"></i> Active Beat Routes &amp; Vehicles (Tata Ace)
                            </a>
                        </li>
                    </ul>
                </div>
                <div class="card-body p-4">
                    <div class="tab-content">
                        <!-- Tab 1: Daily Can Deliveries -->
                        <div class="tab-pane fade show active" id="tab-can-deliveries" role="tabpanel">
                            <div class="table-responsive">
                                <table class="table table-hover align-middle mb-0">
                                    <thead class="bg-light small uppercase">
                                        <tr>
                                            <th>Order / Delivery No</th>
                                            <th>Date</th>
                                            <th>Beat Route</th>
                                            <th>Customer</th>
                                            <th>Ordered</th>
                                            <th>Delivered</th>
                                            <th>Empty Returned</th>
                                            <th>Rate</th>
                                            <th>Total</th>
                                            <th>Paid / Mode</th>
                                            <th>Live Cans Held</th>
                                            <th>Status &amp; Actions</th>
                                        </tr>
                                    </thead>
                                    <tbody>
                                        @forelse($deliveries as $del)
                                            @php $delStatus = strtolower($del->status ?? 'completed'); @endphp
                                            <tr>
                                                <td><span class="badge badge-secondary px-2 py-1 font-mono">{{ $del->delivery_no }}</span></td>
                                                <td>{{ $del->delivery_date }}</td>
                                                <td><strong>{{ $del->route->route_name ?? 'Route Beat' }}</strong></td>
                                                <td>{{ $del->customer->name ?? 'Customer' }}</td>
                                                <td class="font-weight-bold text-primary">{{ ($del->ordered_cans ?? 0) > 0 ? $del->ordered_cans : $del->cans_delivered }} Cans</td>
                                                <td class="font-weight-bold text-success">+{{ $del->cans_delivered }}</td>
                                                <td class="font-weight-bold text-info">-{{ $del->empty_cans_returned }}</td>
                                                <td>₹ {{ number_format($del->can_rate, 2) }}</td>
                                                <td class="font-weight-bold">₹ {{ number_format($del->total_amount, 2) }}</td>
                                                <td>
                                                    <span class="text-success font-weight-bold">₹ {{ number_format($del->paid_amount, 2) }}</span>
                                                    <small class="badge badge-light border ml-1">{{ $del->payment_mode }}</small>
                                                </td>
                                                <td><span class="badge badge-dark px-2 py-1">{{ $del->balance_cans_held }} Cans</span></td>
                                                <td>
                                                    @if(in_array($delStatus, ['ordered', 'pending', 'assigned', 'dispatched', 'in_transit'], true))
                                                        <span class="badge {{ $delStatus === 'in_transit' ? 'badge-primary' : 'badge-warning' }} px-2 py-1 text-uppercase">{{ str_replace('_', ' ', $delStatus) }}</span>
                                                        @if($delStatus !== 'in_transit')
                                                            <form action="{{ route('water-logistics.can-orders.start', $del->id) }}" method="POST" class="d-inline ml-1">
                                                                @csrf
                                                                <button type="submit" class="btn btn-outline-primary btn-xs">Start Moving</button>
                                                            </form>
                                                        @endif
                                                        <button type="button" class="btn btn-success btn-xs ml-1" data-toggle="modal" data-target="#closeCanOrderModal{{ $del->id }}">Close</button>
                                                    @else
                                                        <span class="badge badge-success px-2 py-1">{{ ucfirst($delStatus) }}</span>
                                                    @endif
                                                </td>
                                            </tr>
                                        @empty
                                            <tr>
                                                <td colspan="12" class="text-center text-muted py-4">No packaged water deliveries recorded yet. Click "Book Can Order" or "Packaged Water Delivery" to log a beat order.</td>
                                            </tr>
                                        @endforelse
                                    </tbody>
                                </table>
                            </div>
                        </div>

                        <!-- Tab 2: Customer Can Inventory & Anti-Theft Ledger -->
                        <div class="tab-pane fade" id="tab-can-inventory" role="tabpanel">
                            <div class="table-responsive">
                                <table class="table table-hover align-middle mb-0">
                                    <thead class="bg-light small uppercase">
                                        <tr>
                                            <th>Customer Name</th>
                                            <th>Contact Phone</th>
                                            <th>Total Cans Held (Custody)</th>
                                            <th>Deposit Held (₹)</th>
                                            <th>Last Delivery Date</th>
                                            <th>Anti-Theft Variance</th>
                                            <th>Audit Status</th>
                                        </tr>
                                    </thead>
                                    <tbody>
                                        @forelse($canInventories as $inv)
                                            <tr>
                                                <td><strong>{{ $inv->customer_name ?? 'Customer #' . $inv->customer_id }}</strong></td>
                                                <td>{{ $inv->phone_number ?? 'N/A' }}</td>
                                                <td><span class="badge badge-primary px-2 py-1">{{ $inv->total_cans_held }} Cans in Hand</span></td>
                                                <td class="font-weight-bold">₹ {{ number_format($inv->deposit_held, 2) }}</td>
                                                <td>{{ $inv->last_delivery_date ? \Carbon\Carbon::parse($inv->last_delivery_date)->format('Y-m-d') : 'No deliveries' }}</td>
                                                <td>
                                                    @if($inv->can_variance_detected > 0)
                                                        <span class="badge badge-danger px-2 py-1"><i class="fa fa-exclamation-triangle"></i> {{ $inv->can_variance_detected }} Missing Cans</span>
                                                    @else
                                                        <span class="badge badge-light border text-success"><i class="fa fa-check"></i> Balanced (0)</span>
                                                    @endif
                                                </td>
                                                <td>
                                                    @if($inv->total_cans_held > 0 && $inv->deposit_held < ($inv->total_cans_held * 150))
                                                        <span class="badge badge-warning px-2 py-1">Partial Deposit Risk</span>
                                                    @else
                                                        <span class="badge badge-success px-2 py-1">Fully Collateralized</span>
                                                    @endif
                                                </td>
                                            </tr>
                                        @empty
                                            <tr>
                                                <td colspan="7" class="text-center text-muted py-4">No customer container balances recorded yet.</td>
                                            </tr>
                                        @endforelse
                                    </tbody>
                                </table>
                            </div>
                        </div>

                        <!-- Tab 3: Beat Routes & Vehicles -->
                        <div class="tab-pane fade" id="tab-can-routes" role="tabpanel">
                            <div class="table-responsive mb-4">
                                <table class="table table-hover align-middle mb-0">
                                    <thead class="bg-light small uppercase">
                                        <tr>
                                            <th>Route Name</th>
                                            <th>Assigned Vehicle</th>
                                            <th>Driver Name</th>
                                            <th>Driver Contact</th>
                                            <th>Daily Avg Cans</th>
                                            <th>Status</th>
                                        </tr>
                                    </thead>
                                    <tbody>
                                        @forelse($routes as $rt)
                                            <tr>
                                                <td><strong>{{ $rt->route_name }}</strong></td>
                                                <td><span class="badge badge-dark px-2 py-1 font-mono">{{ $rt->vehicle_no ?? 'Can Van' }}</span></td>
                                                <td>{{ $rt->driver_name ?? 'Assigned Beat Driver' }}</td>
                                                <td>{{ $rt->driver_phone ?? 'N/A' }}</td>
                                                <td class="font-weight-bold text-info">{{ $rt->daily_avg_cans }} Cans/Day</td>
                                                <td>
                                                    @if($rt->is_active)
                                                        <span class="badge badge-success px-2 py-1">Active Beat</span>
                                                    @else
                                                        <span class="badge badge-secondary px-2 py-1">Inactive</span>
                                                    @endif
                                                </td>
                                            </tr>
                                        @empty
                                            <tr>
                                                <td colspan="6" class="text-center text-muted py-4">No distribution routes registered yet.</td>
                                            </tr>
                                        @endforelse
                                    </tbody>
                                </table>
                            </div>

                            <div class="d-flex align-items-center justify-content-between mb-2">
                                <h6 class="font-weight-bold m-0 text-dark"><i class="fa fa-truck text-primary mr-1"></i> Registered Delivery Vehicles &amp; Types</h6>
                                <button type="button" class="btn btn-sm btn-outline-primary" onclick="openVehicleModal(null, 'can_vehicle')">
                                    <i class="fa fa-plus"></i> Add Vehicle / Manage Types
                                </button>
                            </div>
                            <div class="table-responsive">
                                <table class="table table-hover align-middle mb-0">
                                    <thead class="bg-light small uppercase">
                                        <tr>
                                            <th>Vehicle No &amp; Type</th>
                                            <th>Capacity</th>
                                            <th>Assigned Driver</th>
                                            <th>Linked Product</th>
                                            <th>Status</th>
                                            <th class="text-right">Actions</th>
                                        </tr>
                                    </thead>
                                    <tbody>
                                        @forelse($fleetVehicles ?? [] as $veh)
                                            @php
                                                $vehPayload = [
                                                    'id' => $veh->id,
                                                    'vehicle_type' => $veh->vehicle_type,
                                                    'vehicle_number' => $veh->vehicle_number,
                                                    'model_type' => $veh->model_type,
                                                    'capacity_value' => $veh->capacity_value ?: $veh->capacity_kl,
                                                    'capacity_unit' => $veh->capacity_unit ?: 'CANS',
                                                    'unload_mode' => $veh->unload_mode ?: 'full_load_only',
                                                    'billing_mode' => $veh->billing_mode ?: 'volume_kl',
                                                    'default_product_id' => $veh->default_product_id,
                                                    'full_load_rate' => $veh->full_load_rate,
                                                    'rate_per_kl' => $veh->rate_per_kl,
                                                    'driver_employee_id' => $veh->driver_employee_id,
                                                    'driver_name' => $veh->driver_name,
                                                    'driver_phone' => $veh->driver_phone,
                                                    'compartments_json' => $veh->compartments_json ?: [],
                                                ];
                                            @endphp
                                            <tr>
                                                <td>
                                                    <span class="badge badge-dark px-2 py-1 font-mono">{{ $veh->vehicle_number }}</span>
                                                    <span class="badge badge-light border ml-1">{{ strtoupper(str_replace('_', ' ', $veh->vehicle_type ?? 'VEHICLE')) }}</span>
                                                    <div class="small text-muted">{{ $veh->model_type }}</div>
                                                </td>
                                                <td class="font-weight-bold">{{ $veh->capacity_value ?: $veh->capacity_kl }} {{ $veh->capacity_unit ?: 'CANS' }}</td>
                                                <td>{{ $veh->driver_name ?? 'Unassigned' }} <div class="small text-muted">{{ $veh->driver_phone }}</div></td>
                                                <td>{{ $veh->defaultProduct->name ?? 'Standard 20L Can' }}</td>
                                                <td><span class="badge badge-success">Active</span></td>
                                                <td class="text-right">
                                                    <button type="button" class="btn btn-xs btn-outline-primary mr-1" onclick='openVehicleModal(@json($vehPayload))'>Edit</button>
                                                    <form method="POST" action="{{ route('water-logistics.vehicles.destroy', ['id' => $veh->id]) }}" class="d-inline" onsubmit="return confirm('Remove vehicle {{ $veh->vehicle_number }}?');">
                                                        @csrf
                                                        <button type="submit" class="btn btn-xs btn-outline-danger">Delete</button>
                                                    </form>
                                                </td>
                                            </tr>
                                        @empty
                                            <tr><td colspan="6" class="text-center text-muted py-3">No delivery vehicles registered. Click "Add Vehicle / Manage Types" above.</td></tr>
                                        @endforelse
                                    </tbody>
                                </table>
                            </div>
                        </div>
                    </div>
                </div>
            </div>

            <!-- Modal: Packaged Water Delivery Modal -->
            <div id="canDeliveryModal" tabindex="-1" role="dialog" aria-hidden="true" class="modal fade text-left">
                <div role="document" class="modal-dialog modal-dialog-centered">
                    <div class="modal-content border-0 shadow-lg">
                        <form action="{{ route('water-logistics.can.store') }}" method="POST">
                            @csrf
                            <div class="modal-header bg-dark text-white border-0 py-3">
                                <h5 class="modal-title font-weight-bold">Log Packaged Drinking Water Delivery</h5>
                                <button type="button" data-dismiss="modal" class="close text-white opacity-75"><span>&times;</span></button>
                            </div>
                            <div class="modal-body p-4">
                                <div class="row">
                                    <div class="col-md-6 form-group mb-3">
                                        <label class="font-weight-600 small">Delivery Route (Tata Ace) *</label>
                                        <select name="route_id" class="form-control" required>
                                            @foreach($routes as $rt)
                                                <option value="{{ $rt->id }}">{{ $rt->route_name }}</option>
                                            @endforeach
                                        </select>
                                    </div>
                                    <div class="col-md-6 form-group mb-3">
                                        <label class="font-weight-600 small">Customer *</label>
                                        <select name="customer_id" class="form-control selectpicker" data-live-search="true" required>
                                            @foreach($customers as $c)
                                                <option value="{{ $c->id }}">{{ $c->name }}</option>
                                            @endforeach
                                        </select>
                                    </div>
                                </div>

                                <div class="row">
                                    <div class="col-md-6 form-group mb-3">
                                        <label class="font-weight-600 small">Cans Delivered *</label>
                                        <input type="number" min="1" name="cans_delivered" class="form-control" placeholder="Enter cans delivered" required>
                                    </div>
                                    <div class="col-md-6 form-group mb-3">
                                        <label class="font-weight-600 small">Empty Cans Returned *</label>
                                        <input type="number" min="0" name="empty_cans_returned" class="form-control" placeholder="Enter empties returned" required>
                                    </div>
                                </div>

                                <div class="row">
                                    <div class="col-md-4 form-group mb-3">
                                        <label class="font-weight-600 small">Rate per Can (₹)</label>
                                        <input type="number" step="any" min="0" name="can_rate" class="form-control" placeholder="Rate per can" required>
                                    </div>
                                    <div class="col-md-4 form-group mb-3">
                                        <label class="font-weight-600 small">Paid Amount (₹)</label>
                                        <input type="number" step="any" min="0" name="paid_amount" class="form-control" placeholder="Paid amount" required>
                                    </div>
                                    <div class="col-md-4 form-group mb-3">
                                        <label class="font-weight-600 small">Payment Mode</label>
                                        <select name="payment_mode" class="form-control">
                                            <option value="Cash">Cash</option>
                                            <option value="UPI">UPI / QR</option>
                                            <option value="Credit">Corporate Credit</option>
                                        </select>
                                    </div>
                                </div>
                            </div>
                            <div class="modal-footer border-0 p-3 bg-light">
                                <button type="button" class="btn btn-secondary px-4" data-dismiss="modal">Cancel</button>
                                <button type="submit" class="btn btn-success px-4 font-weight-bold">Confirm Packaged Water Delivery</button>
                            </div>
                        </form>
                    </div>
                </div>
            </div>

            <!-- Modal: Book 20L Can Order -->
            <div id="canOrderModal" tabindex="-1" role="dialog" aria-hidden="true" class="modal fade text-left">
                <div role="document" class="modal-dialog modal-dialog-centered">
                    <div class="modal-content border-0 shadow-lg">
                        <form action="{{ route('water-logistics.can-orders.store') }}" method="POST">
                            @csrf
                            <div class="modal-header bg-primary text-white border-0 py-3">
                                <h5 class="modal-title font-weight-bold">Book Customer 20L Can Order</h5>
                                <button type="button" data-dismiss="modal" class="close text-white opacity-75"><span>&times;</span></button>
                            </div>
                            <div class="modal-body p-4">
                                <div class="row">
                                    <div class="col-md-6 form-group mb-3">
                                        <label class="font-weight-600 small">Delivery Route *</label>
                                        <select name="route_id" class="form-control" required>
                                            @foreach($routes as $rt)
                                                <option value="{{ $rt->id }}">{{ $rt->route_name }}</option>
                                            @endforeach
                                        </select>
                                    </div>
                                    <div class="col-md-6 form-group mb-3">
                                        <label class="font-weight-600 small">Customer *</label>
                                        <select name="customer_id" class="form-control selectpicker" data-live-search="true" required>
                                            @foreach($customers as $c)
                                                <option value="{{ $c->id }}">{{ $c->name }}</option>
                                            @endforeach
                                        </select>
                                    </div>
                                </div>
                                <div class="row">
                                    <div class="col-md-6 form-group mb-3">
                                        <label class="font-weight-600 small">Cans Requested *</label>
                                        <input type="number" min="1" max="1000" name="ordered_cans" class="form-control" value="7" required>
                                    </div>
                                    <div class="col-md-6 form-group mb-3">
                                        <label class="font-weight-600 small">Expected Payment Mode</label>
                                        <select name="payment_mode" class="form-control">
                                            <option value="Cash">Cash</option>
                                            <option value="UPI">UPI / QR</option>
                                            <option value="Credit">Corporate Credit</option>
                                        </select>
                                    </div>
                                </div>
                                <div class="form-group mb-0">
                                    <label class="font-weight-600 small">Order Notes</label>
                                    <input type="text" name="order_notes" class="form-control" placeholder="Customer request notes">
                                </div>
                            </div>
                            <div class="modal-footer border-0 p-3 bg-light">
                                <button type="button" class="btn btn-secondary px-4" data-dismiss="modal">Cancel</button>
                                <button type="submit" class="btn btn-primary px-4 font-weight-bold">Create Order &amp; Notify Owner</button>
                            </div>
                        </form>
                    </div>
                </div>
            </div>

            @foreach($deliveries as $del)
                @if(in_array(strtolower($del->status ?? 'completed'), ['ordered', 'pending', 'assigned', 'dispatched', 'in_transit'], true))
                    <div id="closeCanOrderModal{{ $del->id }}" tabindex="-1" role="dialog" aria-hidden="true" class="modal fade text-left">
                        <div role="document" class="modal-dialog modal-dialog-centered">
                            <div class="modal-content border-0 shadow-lg">
                                <form action="{{ route('water-logistics.can-orders.close', $del->id) }}" method="POST">
                                    @csrf
                                    <div class="modal-header bg-dark text-white border-0 py-3">
                                        <h5 class="modal-title font-weight-bold">Close Order {{ $del->delivery_no }}</h5>
                                        <button type="button" data-dismiss="modal" class="close text-white opacity-75"><span>&times;</span></button>
                                    </div>
                                    <div class="modal-body p-4">
                                        <input type="hidden" name="route_id" value="{{ $del->route_id }}">
                                        <div class="row">
                                            <div class="col-md-6 form-group mb-3">
                                                <label class="font-weight-600 small">Delivered Cans *</label>
                                                <input type="number" min="1" name="cans_delivered" class="form-control" value="{{ ($del->ordered_cans ?? 0) > 0 ? $del->ordered_cans : 1 }}" required>
                                            </div>
                                            <div class="col-md-6 form-group mb-3">
                                                <label class="font-weight-600 small">Empty Cans Returned *</label>
                                                <input type="number" min="0" name="empty_cans_returned" class="form-control" value="{{ ($del->ordered_cans ?? 0) > 0 ? $del->ordered_cans : 0 }}" required>
                                            </div>
                                        </div>
                                        <div class="row">
                                            <div class="col-md-6 form-group mb-3">
                                                <label class="font-weight-600 small">Rate per Can (₹)</label>
                                                <input type="number" step="any" min="1" name="can_rate" class="form-control" value="{{ $del->can_rate > 0 ? $del->can_rate : 35 }}" required>
                                            </div>
                                            <div class="col-md-6 form-group mb-3">
                                                <label class="font-weight-600 small">Payment Mode</label>
                                                <select name="payment_mode" class="form-control">
                                                    <option value="Cash" {{ strtolower($del->payment_mode ?? '') === 'cash' ? 'selected' : '' }}>Cash</option>
                                                    <option value="UPI" {{ strtolower($del->payment_mode ?? '') === 'upi' ? 'selected' : '' }}>UPI / QR</option>
                                                    <option value="Credit" {{ strtolower($del->payment_mode ?? '') === 'credit' ? 'selected' : '' }}>Corporate Credit</option>
                                                </select>
                                            </div>
                                        </div>
                                    </div>
                                    <div class="modal-footer border-0 p-3 bg-light">
                                        <button type="button" class="btn btn-secondary px-4" data-dismiss="modal">Cancel</button>
                                        <button type="submit" class="btn btn-success px-4 font-weight-bold">Confirm Delivery &amp; Close Order</button>
                                    </div>
                                </form>
                            </div>
                        </div>
                    </div>
                @endif
            @endforeach

        @elseif($industry === 'bulk_water')
            {{-- ========================================================================= --}}
            {{-- VERTICAL: COMMERCIAL BULK WATER & TANKER FLEET (TMWS)                      --}}
            {{-- ========================================================================= --}}
            <!-- Header -->
            <div class="row align-items-center mb-4">
                <div class="col-md-6 d-flex align-items-center">
                    <img src="{{ asset('images/dk_logo.png') }}" class="mr-3 rounded u-maxh-48px u-maxw-140px u-of-contain" alt="DK Enterprises">
                    <div>
                        <div class="d-flex align-items-center gap-2 mb-1">
                            <h3 class="font-weight-bold text-dark m-0">Commercial Bulk Water &amp; Fleet Logistics</h3>
                            <span class="badge px-2 py-1 ml-2 text-white" style="background-color: #7AB443;"><i class="dripicons-truck"></i> Bulk Water Vertical</span>
                        </div>
                        <p class="text-muted small m-0">Bulk tanker fleet dispatch, multi-compartment chamber decanting, segment-wise billing, diesel &amp; batta expenses &amp; GPS.</p>
                    </div>
                </div>
                <div class="col-md-6 text-right">
                    <a href="{{ route('water-logistics.schedules.index', ['vertical' => 'tanker']) }}" class="btn btn-outline-info btn-sm mr-1 mb-1">
                        <i class="fa fa-calendar"></i> Schedules
                    </a>
                    <a href="{{ route('fleet.tracking') }}" class="btn btn-outline-primary btn-sm mr-1 mb-1">
                        <i class="fa fa-map-marker"></i> Live Fleet GPS
                    </a>
                    <a href="{{ route('water-logistics.credit-aging') }}" class="btn btn-outline-danger btn-sm mr-1 mb-1">
                        <i class="dripicons-time-reverse"></i> Credit Aging
                    </a>
                    <button type="button" class="btn btn-outline-dark btn-sm mr-1 mb-1" onclick="openVehicleModal(null, 'tanker')">
                        <i class="fa fa-truck"></i> + Vehicle / Types
                    </button>
                    <button type="button" class="btn btn-primary btn-sm mb-1" data-toggle="modal" data-target="#tankerTripModal">
                        <i class="dripicons-plus"></i> Create Order / Trip
                    </button>
                </div>
            </div>

            <!-- KPI Metrics (Bulk Water Specific) -->
            <div class="row mb-4">
                <div class="col-md-3">
                    <div class="card border-0 shadow-sm rounded-lg p-3 bg-white">
                        <span class="small text-muted font-weight-600">Total Tanker Trips</span>
                        <h3 class="font-weight-bold text-dark m-0 mt-1">{{ number_format($totalTankerTrips) }}</h3>
                        <small class="text-info">Dispatched fleet trips</small>
                    </div>
                </div>
                <div class="col-md-3">
                    <div class="card border-0 shadow-sm rounded-lg p-3 bg-white">
                        <span class="small text-muted font-weight-600">Total Water Delivered</span>
                        <h3 class="font-weight-bold text-primary m-0 mt-1">{{ number_format($totalWaterDispatchedKl, 1) }} KL</h3>
                        <small class="text-muted">{{ number_format($totalWaterDispatchedKl * 1000) }} Liters decanted</small>
                    </div>
                </div>
                <div class="col-md-3">
                    <div class="card border-0 shadow-sm rounded-lg p-3 bg-white">
                        <span class="small text-muted font-weight-600">Fleet Revenue Billed</span>
                        <h3 class="font-weight-bold text-dark m-0 mt-1">₹ {{ number_format($totalTankerRevenue, 2) }}</h3>
                        <small class="text-success">Synchronized with GL 4010</small>
                    </div>
                </div>
                <div class="col-md-3">
                    <div class="card border-0 shadow-sm rounded-lg p-3 bg-white">
                        <span class="small text-muted font-weight-600">Diesel &amp; Driver Batta</span>
                        <h3 class="font-weight-bold text-danger m-0 mt-1">₹ {{ number_format($totalTankerExpenses, 2) }}</h3>
                        <small class="text-muted">Trip disbursements (GL 5020)</small>
                    </div>
                </div>
            </div>

            <!-- Tabs: Bulk Tanker Specific Workspaces -->
            <div class="card border-0 shadow-sm rounded-lg">
                <div class="card-header bg-white border-0 py-3">
                    <ul class="nav nav-tabs card-header-tabs" role="tablist">
                        <li class="nav-item">
                            <a class="nav-link active font-weight-bold" data-toggle="tab" href="#tab-tankers" role="tab">
                                <i class="dripicons-truck text-primary mr-1"></i> Dispatched Tanker Trip Sheets &amp; Registry
                            </a>
                        </li>
                        <li class="nav-item">
                            <a class="nav-link font-weight-bold" data-toggle="tab" href="#tab-tanker-fleet" role="tab">
                                <i class="dripicons-view-thumb text-info mr-1"></i> Heavy Tanker Fleet &amp; Chamber Config
                            </a>
                        </li>
                        <li class="nav-item">
                            <a class="nav-link font-weight-bold" data-toggle="tab" href="#tab-trip-reconciliation" role="tab">
                                <i class="dripicons-wallet text-warning mr-1"></i> Fuel &amp; Trip Expense Reconciliation
                            </a>
                        </li>
                    </ul>
                </div>
                <div class="card-body p-4">
                    <div class="tab-content">
                        <!-- Tab 1: Tanker Trips -->
                        <div class="tab-pane fade show active" id="tab-tankers" role="tabpanel">
                            <div class="table-responsive">
                                <table class="table table-hover align-middle mb-0">
                                    <thead class="bg-light small uppercase">
                                        <tr>
                                            <th>Trip No</th>
                                            <th>Date</th>
                                            <th>Tanker Vehicle</th>
                                            <th>Customer / Destination Site</th>
                                            <th>Water Qty (KL)</th>
                                            <th>Billed Rate</th>
                                            <th>Diesel</th>
                                            <th>Driver Batta</th>
                                            <th>Site Receiver</th>
                                            <th>Status</th>
                                        </tr>
                                    </thead>
                                    <tbody>
                                        @forelse($trips as $trip)
                                            <tr>
                                                <td><span class="badge badge-secondary px-2 py-1 font-mono">{{ $trip->trip_number }}</span></td>
                                                <td>{{ $trip->trip_date }}</td>
                                                <td><strong>{{ $trip->tanker->vehicle_number ?? 'N/A' }}</strong> ({{ $trip->tanker->capacity_kl }} KL)</td>
                                                <td>{{ $trip->customer->name ?? 'N/A' }} <div class="small text-muted">{{ $trip->destination_site }}</div></td>
                                                <td class="font-weight-bold text-primary">{{ $trip->water_quantity_kl }} KL</td>
                                                <td class="font-weight-bold">₹ {{ number_format($trip->trip_rate, 2) }}</td>
                                                <td class="text-danger">₹ {{ number_format($trip->diesel_expense, 2) }}</td>
                                                <td class="text-warning">₹ {{ number_format($trip->driver_batta, 2) }}</td>
                                                <td>{{ $trip->site_receiver_name ?: 'Pending Sign-off' }}</td>
                                                <td>
                                                    <span class="badge badge-{{ in_array(strtolower((string) $trip->status), ['completed', 'delivered'], true) ? 'success' : 'warning' }} px-2 py-1">{{ ucfirst(str_replace('_', ' ', $trip->status)) }}</span>
                                                    @if(!in_array(strtolower((string) $trip->status), ['completed', 'delivered'], true))
                                                        <form method="POST" action="{{ route('water-logistics.trip.process', ['id' => $trip->id]) }}" class="d-inline ml-1">
                                                            @csrf
                                                            <input type="hidden" name="status" value="completed">
                                                            <button type="submit" class="btn btn-outline-success btn-xs py-0 px-2">Complete</button>
                                                        </form>
                                                    @endif
                                                </td>
                                            </tr>
                                        @empty
                                            <tr>
                                                <td colspan="10" class="text-center text-muted py-4">No tanker trips logged. Click "+ Log Tanker Trip" to record a delivery trip.</td>
                                            </tr>
                                        @endforelse
                                    </tbody>
                                </table>
                            </div>
                        </div>

                        <!-- Tab 2: Tanker Fleet Config -->
                        <div class="tab-pane fade" id="tab-tanker-fleet" role="tabpanel">
                            <div class="d-flex align-items-center justify-content-between mb-3">
                                <div>
                                    <h6 class="font-weight-bold m-0 text-dark">Heavy Tanker Fleet, Compartments &amp; Connected Water Products</h6>
                                    <small class="text-muted">Configure full-load vs 2/3/N-compartment vehicles, connected products, and add/delete vehicle types inline.</small>
                                </div>
                                <button type="button" class="btn btn-sm btn-primary" onclick="openVehicleModal(null, 'tanker')">
                                    <i class="fa fa-plus"></i> Add / Configure Vehicle &amp; Types
                                </button>
                            </div>
                            <div class="table-responsive">
                                <table class="table table-hover align-middle mb-0">
                                    <thead class="bg-light small uppercase">
                                        <tr>
                                            <th>Vehicle Reg &amp; Type</th>
                                            <th>Capacity</th>
                                            <th>Compartments / Unload Mode</th>
                                            <th>Connected Water Product &amp; Billing</th>
                                            <th>Assigned Driver</th>
                                            <th>Telematics / Status</th>
                                            <th class="text-right">Actions</th>
                                        </tr>
                                    </thead>
                                    <tbody>
                                        @forelse($tankers as $tnk)
                                            @php
                                                $segs = is_array($tnk->compartments_json) ? $tnk->compartments_json : [];
                                                $tnkPayload = [
                                                    'id' => $tnk->id,
                                                    'vehicle_type' => $tnk->vehicle_type ?: 'tanker',
                                                    'vehicle_number' => $tnk->vehicle_number,
                                                    'model_type' => $tnk->model_type,
                                                    'capacity_value' => $tnk->capacity_value ?: $tnk->capacity_kl,
                                                    'capacity_unit' => $tnk->capacity_unit ?: 'KL',
                                                    'unload_mode' => $tnk->unload_mode ?: ($tnk->has_compartments ? 'compartment_partial' : 'full_load_only'),
                                                    'billing_mode' => $tnk->billing_mode ?: 'volume_kl',
                                                    'default_product_id' => $tnk->default_product_id,
                                                    'full_load_rate' => $tnk->full_load_rate,
                                                    'rate_per_kl' => $tnk->rate_per_kl,
                                                    'driver_employee_id' => $tnk->driver_employee_id,
                                                    'driver_name' => $tnk->driver_name,
                                                    'driver_phone' => $tnk->driver_phone,
                                                    'compartments_json' => $segs,
                                                ];
                                            @endphp
                                            <tr>
                                                <td>
                                                    <span class="badge badge-dark px-2 py-1 font-mono">{{ $tnk->vehicle_number }}</span>
                                                    <span class="badge badge-light border ml-1">{{ strtoupper(str_replace('_', ' ', $tnk->vehicle_type ?? 'tanker')) }}</span>
                                                    <div class="small text-muted">{{ $tnk->model_type ?? 'Heavy Commercial Tanker' }}</div>
                                                </td>
                                                <td>
                                                    <span class="font-weight-bold text-primary">{{ $tnk->capacity_kl }} KL</span>
                                                    <div class="small text-muted">{{ number_format($tnk->capacity_liters ?? ($tnk->capacity_kl * 1000)) }} L</div>
                                                </td>
                                                <td>
                                                    @if(($tnk->unload_mode === 'compartment_partial' || $tnk->has_compartments) && count($segs) > 0)
                                                        <span class="badge badge-info mb-1">{{ count($segs) }} Compartments (Partial Unload)</span>
                                                        <div class="small text-muted">
                                                            @foreach($segs as $seg)
                                                                <span class="badge badge-light border mr-1">{{ $seg['label'] ?? ('Seg ' . ($loop->iteration)) }}: {{ $seg['volume_kl'] ?? $seg['capacity_kl'] ?? 0 }}KL @if(!empty($seg['price'])) · ₹{{ number_format((float)$seg['price'], 0) }} @endif</span>
                                                            @endforeach
                                                        </div>
                                                    @else
                                                        <span class="badge badge-secondary">Full Load Only (No Compartments)</span>
                                                        <div class="small text-muted">{{ $tnk->compartment_notes ?: 'Single chamber full unload' }}</div>
                                                    @endif
                                                </td>
                                                <td>
                                                    <strong>{{ $tnk->defaultProduct->name ?? 'Standard Bulk Water' }}</strong>
                                                    <div class="small text-muted">
                                                        Mode: <span class="badge badge-light border">{{ strtoupper(str_replace('_', ' ', $tnk->billing_mode ?? 'volume_kl')) }}</span>
                                                        @if($tnk->full_load_rate) · Full: ₹{{ number_format((float)$tnk->full_load_rate, 0) }} @endif
                                                        @if($tnk->rate_per_kl) · ₹{{ number_format((float)$tnk->rate_per_kl, 0) }}/KL @endif
                                                    </div>
                                                </td>
                                                <td>
                                                    {{ $tnk->driver_name ?? 'Fleet Driver' }}
                                                    <div class="small text-muted">{{ $tnk->driver_phone ?? 'N/A' }}</div>
                                                </td>
                                                <td>
                                                    @if(!empty($tnk->latitude) && !empty($tnk->longitude))
                                                        <span class="badge badge-success px-2 py-1"><i class="fa fa-wifi"></i> GPS Online</span>
                                                    @else
                                                        <span class="badge badge-secondary px-2 py-1">Standby</span>
                                                    @endif
                                                    <div class="mt-1">
                                                        <span class="badge badge-{{ $tnk->is_active ? 'success' : 'danger' }} px-2 py-1">{{ $tnk->is_active ? 'Active' : 'Maintenance' }}</span>
                                                    </div>
                                                </td>
                                                <td class="text-right">
                                                    <button type="button" class="btn btn-xs btn-outline-primary mb-1" onclick='openVehicleModal(@json($tnkPayload))'>
                                                        <i class="fa fa-sliders"></i> Configure
                                                    </button>
                                                    <form method="POST" action="{{ route('water-logistics.vehicles.destroy', ['id' => $tnk->id]) }}" class="d-inline" onsubmit="return confirm('Remove vehicle {{ $tnk->vehicle_number }}?');">
                                                        @csrf
                                                        <button type="submit" class="btn btn-xs btn-outline-danger mb-1"><i class="fa fa-trash"></i></button>
                                                    </form>
                                                </td>
                                            </tr>
                                        @empty
                                            <tr>
                                                <td colspan="7" class="text-center text-muted py-4">No tanker vehicles registered in fleet yet. Click "+ Vehicle / Types" above to configure your first vehicle.</td>
                                            </tr>
                                        @endforelse
                                    </tbody>
                                </table>
                            </div>
                        </div>

                        <!-- Tab 3: Fuel & Expense Reconciliation -->
                        <div class="tab-pane fade" id="tab-trip-reconciliation" role="tabpanel">
                            <div class="table-responsive">
                                <table class="table table-hover align-middle mb-0">
                                    <thead class="bg-light small uppercase">
                                        <tr>
                                            <th>Trip Number</th>
                                            <th>Trip Date</th>
                                            <th>Vehicle Number</th>
                                            <th>Gross Revenue</th>
                                            <th>Diesel Disbursed</th>
                                            <th>Driver Batta</th>
                                            <th>Toll Expense</th>
                                            <th>Net Trip Contribution</th>
                                        </tr>
                                    </thead>
                                    <tbody>
                                        @forelse($trips as $trip)
                                            @php
                                                $exp = ($trip->diesel_expense ?? 0) + ($trip->driver_batta ?? 0) + ($trip->toll_expense ?? 0);
                                                $margin = ($trip->trip_rate ?? 0) - $exp;
                                            @endphp
                                            <tr>
                                                <td><span class="badge badge-secondary px-2 py-1 font-mono">{{ $trip->trip_number }}</span></td>
                                                <td>{{ $trip->trip_date }}</td>
                                                <td>{{ $trip->tanker->vehicle_number ?? 'N/A' }}</td>
                                                <td class="font-weight-bold text-success">₹ {{ number_format($trip->trip_rate, 2) }}</td>
                                                <td class="text-danger">₹ {{ number_format($trip->diesel_expense, 2) }}</td>
                                                <td class="text-warning">₹ {{ number_format($trip->driver_batta, 2) }}</td>
                                                <td>₹ {{ number_format($trip->toll_expense, 2) }}</td>
                                                <td class="font-weight-bold {{ $margin >= 0 ? 'text-primary' : 'text-danger' }}">
                                                    ₹ {{ number_format($margin, 2) }}
                                                </td>
                                            </tr>
                                        @empty
                                            <tr>
                                                <td colspan="8" class="text-center text-muted py-4">No trip expense data available for reconciliation.</td>
                                            </tr>
                                        @endforelse
                                    </tbody>
                                </table>
                            </div>
                        </div>
                    </div>
                </div>
            </div>

            <!-- Modal: Tanker Trip Modal -->
            <div id="tankerTripModal" tabindex="-1" role="dialog" aria-hidden="true" class="modal fade text-left">
                <div role="document" class="modal-dialog modal-dialog-centered">
                    <div class="modal-content border-0 shadow-lg">
                        <form action="{{ route('water-logistics.trip.store') }}" method="POST">
                            @csrf
                            <input type="hidden" name="unload_type" id="trip_unload_type" value="full_load">
                            <input type="hidden" name="billing_mode" id="trip_billing_mode" value="volume_kl">
                            <input type="hidden" name="unloaded_compartments_json" id="trip_unloaded_compartments_json" value="">
                            <div class="modal-header bg-dark text-white border-0 py-3">
                                <h5 class="modal-title font-weight-bold">Log Water Tanker Trip Sheet</h5>
                                <button type="button" data-dismiss="modal" class="close text-white opacity-75"><span>&times;</span></button>
                            </div>
                            <div class="modal-body p-4">
                                <div class="row">
                                    <div class="col-md-6 form-group mb-3">
                                        <label class="font-weight-600 small">Select Tanker Vehicle *</label>
                                        <select name="tanker_id" id="trip_tanker_id" class="form-control" required onchange="onTripTankerChanged()">
                                            @foreach($tankers as $tnk)
                                                <option value="{{ $tnk->id }}"
                                                    data-capacity="{{ $tnk->capacity_kl }}"
                                                    data-unload-mode="{{ $tnk->unload_mode ?: ($tnk->has_compartments ? 'compartment_partial' : 'full_load_only') }}"
                                                    data-billing-mode="{{ $tnk->billing_mode ?: 'volume_kl' }}"
                                                    data-full-rate="{{ $tnk->full_load_rate ?? '' }}"
                                                    data-kl-rate="{{ $tnk->rate_per_kl ?? '' }}"
                                                    data-compartments='@json($tnk->compartments_json ?? [])'>
                                                    {{ $tnk->vehicle_number }} ({{ $tnk->capacity_kl }} KL){{ ($tnk->unload_mode === 'compartment_partial' || $tnk->has_compartments) ? ' · Compartmented' : ' · Full Load' }}
                                                </option>
                                            @endforeach
                                        </select>
                                    </div>
                                    <div class="col-md-6 form-group mb-3">
                                        <label class="font-weight-600 small">Select Customer / Client *</label>
                                        <select name="customer_id" class="form-control selectpicker" data-live-search="true" required>
                                            @foreach($customers as $c)
                                                <option value="{{ $c->id }}">{{ $c->name }}</option>
                                            @endforeach
                                        </select>
                                    </div>
                                </div>

                                <div id="trip_compartments_box" class="alert alert-light border p-2 mb-3" style="display:none;">
                                    <div class="d-flex align-items-center justify-content-between mb-1">
                                        <strong class="small text-dark"><i class="fa fa-th-large text-primary mr-1"></i> Select Compartments / Segments to Unload</strong>
                                        <button type="button" class="btn btn-xs btn-outline-primary" onclick="selectAllTripCompartments(true)">Select All (Full Load)</button>
                                    </div>
                                    <div id="trip_compartments_list" class="d-flex flex-wrap"></div>
                                </div>

                                <div class="row">
                                    <div class="col-md-6 form-group mb-3">
                                        <label class="font-weight-600 small">Workflow Mode *</label>
                                        <select name="status" class="form-control" required>
                                            <option value="dispatched">Dispatch Order (Send to Driver Queue)</option>
                                            <option value="completed">Log Already Completed Trip &amp; Post GL</option>
                                        </select>
                                    </div>
                                    <div class="col-md-6 form-group mb-3">
                                        <label class="font-weight-600 small">Destination Site *</label>
                                        <input type="text" name="destination_site" class="form-control" placeholder="Factory / Site location" required>
                                    </div>
                                </div>

                                <div class="row">
                                    <div class="col-md-6 form-group mb-3">
                                        <label class="font-weight-600 small">Delivered / Ordered Qty (KL) *</label>
                                        <input type="number" step="0.1" min="0.1" name="water_quantity_kl" id="tanker_delivered_qty_kl" class="form-control" placeholder="Quantity in KL" required>
                                    </div>
                                    <div class="col-md-6 form-group mb-3">
                                        <label class="font-weight-600 small">Trip Rate (₹) *</label>
                                        <input type="number" step="any" min="0" name="trip_rate" id="tanker_trip_rate_input" class="form-control" placeholder="Trip rate (INR)" required>
                                    </div>
                                </div>

                                <div class="row">
                                    <div class="col-md-6 form-group mb-3">
                                        <label class="font-weight-600 small">Diesel (₹)</label>
                                        <input type="number" step="any" min="0" name="diesel_expense" class="form-control" placeholder="0.00">
                                    </div>
                                    <div class="col-md-6 form-group mb-3">
                                        <label class="font-weight-600 small">Driver Batta (₹)</label>
                                        <input type="number" step="any" min="0" name="driver_batta" class="form-control" placeholder="0.00">
                                    </div>
                                </div>

                                <div class="form-group mb-0">
                                    <label class="font-weight-600 small">Site Receiver Name / Contact</label>
                                    <input type="text" name="site_receiver_name" class="form-control" placeholder="Name of site engineer or incharge">
                                </div>
                            </div>
                            <div class="modal-footer border-0 p-3 bg-light">
                                <button type="button" class="btn btn-secondary px-4" data-dismiss="modal">Cancel</button>
                                <button type="submit" class="btn btn-primary px-4 font-weight-bold">Submit Trip Sheet</button>
                            </div>
                        </form>
                    </div>
                </div>
            </div>

        @else
            {{-- ========================================================================= --}}
            {{-- DEDICATED VERTICAL SELECTOR: PREVENT PROCESS FLOW CONFLICTS               --}}
            {{-- ========================================================================= --}}
            <div class="row align-items-center mb-4">
                <div class="col-md-8">
                    <h3 class="font-weight-bold text-dark m-0">Water Supply &amp; Logistics Enterprise Gate</h3>
                    <p class="text-muted small m-0">Each company operates an independent process flow. Please select your target operational vertical.</p>
                </div>
            </div>

            <div class="row">
                <!-- Vertical 1: Commercial Bulk Water & Fleet Logistics -->
                <div class="col-md-6 mb-4">
                    <div class="card border-0 shadow-sm rounded-lg p-4 bg-white h-100 d-flex flex-column justify-content-between">
                        <div>
                            <div class="d-flex align-items-center mb-3">
                                <span class="badge badge-primary px-3 py-2 mr-2"><i class="dripicons-truck"></i> Heavy Tankers</span>
                                <h4 class="font-weight-bold m-0 text-dark">Commercial Bulk Water Logistics</h4>
                            </div>
                            <p class="text-muted small">Process flow tailored for <strong>Bulk Commercial Water Tanker Operations</strong>:</p>
                            <ul class="text-muted small pl-3 mb-4">
                                <li>Heavy commercial bulk water tanker fleet dispatch</li>
                                <li>Multi-compartment chamber split &amp; segment-wise decanting</li>
                                <li>Fuel (diesel) &amp; driver batta trip disbursement reconciliation</li>
                                <li>Site waiting delay and motor pumping surcharges</li>
                                <li>Live GPS fleet telematics tracking</li>
                            </ul>
                        </div>
                        <a href="{{ route('water-logistics.index', ['vertical' => 'bulk_water']) }}" class="btn btn-primary btn-block font-weight-bold py-2">
                            <i class="dripicons-arrow-right mr-1"></i> Open Bulk Tanker Operations
                        </a>
                    </div>
                </div>

                <!-- Vertical 2: Packaged Drinking Water Distribution & Logistics -->
                <div class="col-md-6 mb-4">
                    <div class="card border-0 shadow-sm rounded-lg p-4 bg-white h-100 d-flex flex-column justify-content-between">
                        <div>
                            <div class="d-flex align-items-center mb-3">
                                <span class="badge badge-success px-3 py-2 mr-2"><i class="dripicons-drop"></i> Packaged Water</span>
                                <h4 class="font-weight-bold m-0 text-dark">Packaged Drinking Water Distribution</h4>
                            </div>
                            <p class="text-muted small">Process flow tailored for <strong>Packaged 20L Water Can Distribution</strong>:</p>
                            <ul class="text-muted small pl-3 mb-4">
                                <li>Daily beat route manifests &amp; morning loaded stock</li>
                                <li>Bottled &amp; 20L jar water deliveries and empty container collection</li>
                                <li>Customer empty container custody ledger &amp; anti-theft variance audit</li>
                                <li>Refundable security deposit balance management</li>
                                <li>Beat route van GPS tracking</li>
                            </ul>
                        </div>
                        <a href="{{ route('water-logistics.index', ['vertical' => 'packaged_water']) }}" class="btn btn-success btn-block font-weight-bold py-2">
                            <i class="dripicons-arrow-right mr-1"></i> Open Packaged Drinking Water Operations
                        </a>
                    </div>
                </div>
            </div>
        @endif

        <!-- Shared Modal: Vehicle, Compartment, Connected Product & In-Place Vehicle Type Manager -->
        <div id="vehicleConfigModal" tabindex="-1" role="dialog" aria-hidden="true" class="modal fade text-left">
            <div role="document" class="modal-dialog modal-lg modal-dialog-centered">
                <div class="modal-content border-0 shadow-lg">
                    <form id="vehicleConfigForm" action="{{ route('water-logistics.vehicles.store') }}" method="POST">
                        @csrf
                        <div class="modal-header bg-dark text-white border-0 py-3">
                            <h5 class="modal-title font-weight-bold" id="vehicleConfigModalTitle">Add / Configure Fleet Vehicle &amp; Types</h5>
                            <button type="button" data-dismiss="modal" class="close text-white opacity-75"><span>&times;</span></button>
                        </div>
                        <div class="modal-body p-4">
                            <!-- Vehicle Type + Inline Add/Delete Section -->
                            <div class="card border bg-light mb-3 p-3">
                                <div class="d-flex align-items-center justify-content-between mb-2">
                                    <label class="font-weight-bold small m-0">Vehicle Type * <span class="text-muted font-weight-normal">(Add or delete vehicle types right here)</span></label>
                                    <button type="button" class="btn btn-xs btn-outline-primary" onclick="toggleVehicleTypePanel()">
                                        <i class="fa fa-cog"></i> Add / Delete Types Here
                                    </button>
                                </div>
                                <div class="row">
                                    <div class="col-md-6">
                                        <select name="vehicle_type" id="veh_type_select" class="form-control" required onchange="onVehicleTypeSelected()">
                                            @foreach($vehicleTypes ?? [] as $vt)
                                                <option value="{{ $vt['code'] }}"
                                                    data-unit="{{ $vt['default_unit'] }}"
                                                    data-bulk="{{ !empty($vt['is_bulk_water']) ? '1' : '0' }}"
                                                    data-comp="{{ !empty($vt['supports_compartments']) ? '1' : '0' }}">
                                                    {{ $vt['label'] }} ({{ $vt['default_unit'] }})
                                                </option>
                                            @endforeach
                                        </select>
                                    </div>
                                    <div class="col-md-6">
                                        <input type="text" name="model_type" id="veh_model_type" class="form-control" placeholder="Chassis / Model (e.g. Ashok Leyland 20KL)">
                                    </div>
                                </div>

                                <!-- Inline Add / Delete Panel -->
                                <div id="inlineVehicleTypePanel" class="mt-3 pt-3 border-top" style="display:none;">
                                    <div class="row align-items-end mb-2">
                                        <div class="col-md-5 form-group mb-1">
                                            <label class="small font-weight-600 mb-1">New Vehicle Type Name *</label>
                                            <input type="text" id="new_vt_label" class="form-control form-control-sm" placeholder="e.g. 12KL Trailer Tanker">
                                        </div>
                                        <div class="col-md-3 form-group mb-1">
                                            <label class="small font-weight-600 mb-1">Unit</label>
                                            <select id="new_vt_unit" class="form-control form-control-sm">
                                                <option value="KL">KL (Kiloliters)</option>
                                                <option value="CANS">CANS (20L Cans)</option>
                                                <option value="LITERS">LITERS</option>
                                            </select>
                                        </div>
                                        <div class="col-md-2 form-group mb-1">
                                            <label class="small d-block mb-1">&nbsp;</label>
                                            <div class="custom-control custom-checkbox">
                                                <input type="checkbox" class="custom-control-input" id="new_vt_comp" checked>
                                                <label class="custom-control-label small" for="new_vt_comp">Multi-Chamber</label>
                                            </div>
                                        </div>
                                        <div class="col-md-2 form-group mb-1">
                                            <button type="button" class="btn btn-sm btn-success btn-block" onclick="addInlineVehicleType()">
                                                <i class="fa fa-plus"></i> Add
                                            </button>
                                        </div>
                                    </div>
                                    <div id="vt_status_msg" class="small mb-2" style="display:none;"></div>
                                    <div id="vt_chips_list" class="d-flex flex-wrap"></div>
                                </div>
                            </div>

                            <!-- Core Vehicle Specs -->
                            <div class="row">
                                <div class="col-md-4 form-group mb-3">
                                    <label class="font-weight-600 small">Vehicle Registration No *</label>
                                    <input type="text" name="vehicle_number" id="veh_number" class="form-control text-uppercase" placeholder="TN-38-AB-1234" required>
                                </div>
                                <div class="col-md-4 form-group mb-3">
                                    <label class="font-weight-600 small">Total Capacity *</label>
                                    <div class="input-group">
                                        <input type="number" step="0.1" min="0.1" name="capacity_value" id="veh_capacity_val" class="form-control" placeholder="20" required>
                                        <select name="capacity_unit" id="veh_capacity_unit" class="form-control" style="max-width: 95px;">
                                            <option value="KL">KL</option>
                                            <option value="CANS">CANS</option>
                                            <option value="LITERS">L</option>
                                        </select>
                                    </div>
                                </div>
                                <div class="col-md-4 form-group mb-3">
                                    <label class="font-weight-600 small">Assigned Driver</label>
                                    <select name="driver_employee_id" id="veh_driver_emp_id" class="form-control" onchange="onDriverEmpSelected()">
                                        <option value="">-- Optional / Manual --</option>
                                        @foreach($employees ?? [] as $emp)
                                            <option value="{{ $emp->id }}" data-name="{{ $emp->name }}" data-phone="{{ $emp->phone_number }}">
                                                {{ $emp->name }} {{ $emp->phone_number ? '(' . $emp->phone_number . ')' : '' }}
                                            </option>
                                        @endforeach
                                    </select>
                                </div>
                            </div>
                            <div class="row">
                                <div class="col-md-6 form-group mb-3">
                                    <label class="font-weight-600 small">Driver Name (if manual)</label>
                                    <input type="text" name="driver_name" id="veh_driver_name" class="form-control" placeholder="Driver full name">
                                </div>
                                <div class="col-md-6 form-group mb-3">
                                    <label class="font-weight-600 small">Driver Phone</label>
                                    <input type="text" name="driver_phone" id="veh_driver_phone" class="form-control" placeholder="Mobile number">
                                </div>
                            </div>

                            <!-- Connected Water Product & Segment/Full Load Pricing -->
                            <div class="card border p-3 mb-3">
                                <h6 class="font-weight-bold text-primary mb-2"><i class="fa fa-cubes mr-1"></i> Connected Product &amp; Pricing Rules</h6>
                                <div class="row">
                                    <div class="col-md-6 form-group mb-2">
                                        <label class="small font-weight-600">Link Existing ERP Product</label>
                                        <select name="default_product_id" id="veh_product_id" class="form-control form-control-sm" onchange="toggleCustomProductName()">
                                            <option value="">+ Auto-Create / Custom Water Product for this Vehicle</option>
                                            @foreach($waterProducts ?? [] as $wp)
                                                <option value="{{ $wp->id }}">{{ $wp->name }} ({{ $wp->code }} · ₹{{ number_format((float)$wp->price, 2) }})</option>
                                            @endforeach
                                        </select>
                                    </div>
                                    <div class="col-md-6 form-group mb-2" id="veh_custom_prod_wrap">
                                        <label class="small font-weight-600">New Product Name (optional)</label>
                                        <input type="text" name="product_name" id="veh_product_name" class="form-control form-control-sm" placeholder="e.g. Bulk RO Water - 20KL Tanker">
                                    </div>
                                </div>
                                <div class="row">
                                    <div class="col-md-4 form-group mb-0">
                                        <label class="small font-weight-600">Billing Mode</label>
                                        <select name="billing_mode" id="veh_billing_mode" class="form-control form-control-sm">
                                            <option value="volume_kl">Per KL / Unit Rate</option>
                                            <option value="segment">Segment / Compartment-Wise</option>
                                            <option value="full_load">Full Truck Load Flat Rate</option>
                                        </select>
                                    </div>
                                    <div class="col-md-4 form-group mb-0">
                                        <label class="small font-weight-600">Full Load Rate (₹)</label>
                                        <input type="number" step="any" min="0" name="full_load_rate" id="veh_full_rate" class="form-control form-control-sm" placeholder="e.g. 4000">
                                    </div>
                                    <div class="col-md-4 form-group mb-0">
                                        <label class="small font-weight-600">Rate per KL / Unit (₹)</label>
                                        <input type="number" step="any" min="0" name="rate_per_kl" id="veh_kl_rate" class="form-control form-control-sm" placeholder="e.g. 200">
                                    </div>
                                </div>
                            </div>

                            <!-- Compartment / Unload Configuration -->
                            <div class="card border p-3 mb-0">
                                <div class="row align-items-center mb-2">
                                    <div class="col-md-6">
                                        <h6 class="font-weight-bold text-dark m-0"><i class="fa fa-columns mr-1"></i> Compartment &amp; Unload Behavior</h6>
                                    </div>
                                    <div class="col-md-6">
                                        <select name="unload_mode" id="veh_unload_mode" class="form-control form-control-sm" onchange="onUnloadModeChanged()">
                                            <option value="full_load_only">No Compartments (Full Unload Everything)</option>
                                            <option value="compartment_partial">Multi-Compartment (2, 3+ Chambers — Partial / Segment Unload)</option>
                                        </select>
                                    </div>
                                </div>

                                <div id="veh_compartments_section" style="display:none;">
                                    <div class="d-flex justify-content-between align-items-center mb-2">
                                        <small class="text-muted">Define each compartment's volume (KL) and segment rate (₹). Total KL auto-syncs.</small>
                                        <button type="button" class="btn btn-xs btn-outline-primary" onclick="addCompartmentRow()">
                                            <i class="fa fa-plus"></i> Add Compartment
                                        </button>
                                    </div>
                                    <div id="veh_compartments_rows"></div>
                                </div>
                            </div>
                        </div>
                        <div class="modal-footer border-0 p-3 bg-light">
                            <button type="button" class="btn btn-secondary px-4" data-dismiss="modal">Cancel</button>
                            <button type="submit" class="btn btn-primary px-4 font-weight-bold">Save Vehicle &amp; Configuration</button>
                        </div>
                    </form>
                </div>
            </div>
        </div>
    </div>
</section>

@push('scripts')
<script>
    var vehicleTypesData = @json($vehicleTypes ?? []);
    var storeVehicleUrl = "{{ route('water-logistics.vehicles.store') }}";
    var updateVehicleBaseUrl = "{{ url('water-logistics/vehicles') }}";
    var storeVehicleTypeUrl = "{{ route('water-logistics.vehicle-types.store') }}";
    var destroyVehicleTypeBaseUrl = "{{ url('water-logistics/vehicle-types') }}";
    var csrfToken = "{{ csrf_token() }}";

    function renderVehicleTypesUI(selectedCode) {
        var sel = document.getElementById('veh_type_select');
        var chips = document.getElementById('vt_chips_list');
        if (!sel || !chips) return;

        var cur = selectedCode || sel.value;
        sel.innerHTML = '';
        chips.innerHTML = '';

        vehicleTypesData.forEach(function (vt) {
            var opt = document.createElement('option');
            opt.value = vt.code;
            opt.setAttribute('data-unit', vt.default_unit || 'KL');
            opt.setAttribute('data-bulk', vt.is_bulk_water ? '1' : '0');
            opt.setAttribute('data-comp', vt.supports_compartments ? '1' : '0');
            opt.textContent = vt.label + ' (' + (vt.default_unit || 'KL') + ')';
            if (vt.code === cur) opt.selected = true;
            sel.appendChild(opt);

            var chip = document.createElement('span');
            chip.className = 'badge badge-white border px-2 py-1 mr-2 mb-1 d-inline-flex align-items-center';
            chip.innerHTML = '<span class="mr-2 text-dark">' + vt.label + ' <small class="text-muted">(' + (vt.vehicles_count || 0) + ')</small></span>';
            if (vt.can_delete) {
                var delBtn = document.createElement('button');
                delBtn.type = 'button';
                delBtn.className = 'btn btn-link btn-xs text-danger p-0 ml-1';
                delBtn.innerHTML = '&times;';
                delBtn.title = 'Delete type';
                delBtn.onclick = function () { deleteInlineVehicleType(vt.code); };
                chip.appendChild(delBtn);
            }
            chips.appendChild(chip);
        });
    }

    function toggleVehicleTypePanel() {
        var p = document.getElementById('inlineVehicleTypePanel');
        if (!p) return;
        p.style.display = (p.style.display === 'none' || !p.style.display) ? 'block' : 'none';
        renderVehicleTypesUI();
    }

    function addInlineVehicleType() {
        var label = document.getElementById('new_vt_label').value.trim();
        var unit = document.getElementById('new_vt_unit').value;
        var comp = document.getElementById('new_vt_comp').checked;
        var msg = document.getElementById('vt_status_msg');
        if (!label) { alert('Please enter a vehicle type name.'); return; }

        fetch(storeVehicleTypeUrl, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json', 'Accept': 'application/json', 'X-CSRF-TOKEN': csrfToken },
            body: JSON.stringify({
                label: label,
                default_unit: unit,
                is_bulk_water: unit === 'KL',
                supports_compartments: comp
            })
        })
        .then(function (r) { return r.json(); })
        .then(function (json) {
            if (!json.success) {
                msg.className = 'small text-danger mb-2';
                msg.textContent = json.message || 'Could not add vehicle type.';
                msg.style.display = 'block';
                return;
            }
            vehicleTypesData = json.data.types || [];
            var createdCode = json.data.type ? json.data.type.code : null;
            document.getElementById('new_vt_label').value = '';
            msg.className = 'small text-success mb-2';
            msg.textContent = 'Vehicle type added cleanly.';
            msg.style.display = 'block';
            renderVehicleTypesUI(createdCode);
            onVehicleTypeSelected();
        })
        .catch(function () { alert('Request failed adding vehicle type.'); });
    }

    function deleteInlineVehicleType(code) {
        var msg = document.getElementById('vt_status_msg');
        fetch(destroyVehicleTypeBaseUrl + '/' + encodeURIComponent(code) + '/delete', {
            method: 'POST',
            headers: { 'Accept': 'application/json', 'X-CSRF-TOKEN': csrfToken }
        })
        .then(function (r) { return r.json(); })
        .then(function (json) {
            if (!json.success) {
                msg.className = 'small text-danger mb-2';
                msg.textContent = json.message || 'Cannot delete vehicle type.';
                msg.style.display = 'block';
                return;
            }
            vehicleTypesData = json.data.types || [];
            msg.className = 'small text-info mb-2';
            msg.textContent = 'Vehicle type removed.';
            msg.style.display = 'block';
            renderVehicleTypesUI();
        })
        .catch(function () { alert('Request failed deleting vehicle type.'); });
    }

    function onVehicleTypeSelected() {
        var sel = document.getElementById('veh_type_select');
        var opt = sel ? sel.options[sel.selectedIndex] : null;
        if (!opt) return;
        var unit = opt.getAttribute('data-unit') || 'KL';
        var unitSel = document.getElementById('veh_capacity_unit');
        if (unitSel) unitSel.value = unit;
    }

    function onDriverEmpSelected() {
        var sel = document.getElementById('veh_driver_emp_id');
        var opt = sel ? sel.options[sel.selectedIndex] : null;
        if (opt && opt.value) {
            document.getElementById('veh_driver_name').value = opt.getAttribute('data-name') || '';
            document.getElementById('veh_driver_phone').value = opt.getAttribute('data-phone') || '';
        }
    }

    function toggleCustomProductName() {
        var sel = document.getElementById('veh_product_id');
        var wrap = document.getElementById('veh_custom_prod_wrap');
        if (wrap) wrap.style.display = (sel && sel.value) ? 'none' : 'block';
    }

    function onUnloadModeChanged() {
        var mode = document.getElementById('veh_unload_mode').value;
        var sec = document.getElementById('veh_compartments_section');
        if (!sec) return;
        if (mode === 'compartment_partial') {
            sec.style.display = 'block';
            var rows = document.getElementById('veh_compartments_rows');
            if (rows && rows.children.length === 0) {
                addCompartmentRow('Segment 1', 10, '');
                addCompartmentRow('Segment 2', 10, '');
            }
        } else {
            sec.style.display = 'none';
        }
    }

    function addCompartmentRow(labelVal, volVal, priceVal) {
        var container = document.getElementById('veh_compartments_rows');
        var idx = container.children.length;
        var row = document.createElement('div');
        row.className = 'row align-items-center mb-2 veh-comp-row';
        row.innerHTML =
            '<div class="col-5"><input type="text" name="compartments[' + idx + '][label]" class="form-control form-control-sm" value="' + (labelVal || ('Segment ' + (idx + 1))) + '" placeholder="Segment Name"></div>' +
            '<div class="col-3"><input type="number" step="0.1" min="0.1" name="compartments[' + idx + '][volume_kl]" class="form-control form-control-sm veh-comp-vol" value="' + (volVal || '') + '" placeholder="Vol (KL)" oninput="recalcCompartmentTotals()"></div>' +
            '<div class="col-3"><input type="number" step="any" min="0" name="compartments[' + idx + '][price]" class="form-control form-control-sm veh-comp-price" value="' + (priceVal || '') + '" placeholder="Price ₹"></div>' +
            '<div class="col-1 text-right"><button type="button" class="btn btn-xs btn-outline-danger" onclick="this.closest(\'.veh-comp-row\').remove(); recalcCompartmentTotals();">&times;</button></div>';
        container.appendChild(row);
        recalcCompartmentTotals();
    }

    function recalcCompartmentTotals() {
        var sum = 0;
        document.querySelectorAll('#veh_compartments_rows .veh-comp-vol').forEach(function (inp) {
            sum += parseFloat(inp.value) || 0;
        });
        if (sum > 0 && document.getElementById('veh_unload_mode').value === 'compartment_partial') {
            document.getElementById('veh_capacity_val').value = Math.round(sum * 100) / 100;
        }
    }

    function openVehicleModal(vehicle, defaultType) {
        var form = document.getElementById('vehicleConfigForm');
        var title = document.getElementById('vehicleConfigModalTitle');
        document.getElementById('veh_compartments_rows').innerHTML = '';

        if (vehicle && vehicle.id) {
            form.action = updateVehicleBaseUrl + '/' + vehicle.id;
            title.textContent = 'Configure Vehicle: ' + vehicle.vehicle_number;
            renderVehicleTypesUI(vehicle.vehicle_type || 'tanker');
            document.getElementById('veh_number').value = vehicle.vehicle_number || '';
            document.getElementById('veh_model_type').value = vehicle.model_type || '';
            document.getElementById('veh_capacity_val').value = vehicle.capacity_value || '';
            document.getElementById('veh_capacity_unit').value = vehicle.capacity_unit || 'KL';
            document.getElementById('veh_driver_emp_id').value = vehicle.driver_employee_id || '';
            document.getElementById('veh_driver_name').value = vehicle.driver_name || '';
            document.getElementById('veh_driver_phone').value = vehicle.driver_phone || '';
            document.getElementById('veh_product_id').value = vehicle.default_product_id || '';
            document.getElementById('veh_billing_mode').value = vehicle.billing_mode || 'volume_kl';
            document.getElementById('veh_full_rate').value = vehicle.full_load_rate || '';
            document.getElementById('veh_kl_rate').value = vehicle.rate_per_kl || '';
            document.getElementById('veh_unload_mode').value = vehicle.unload_mode || 'full_load_only';

            if (Array.isArray(vehicle.compartments_json)) {
                vehicle.compartments_json.forEach(function (c) {
                    addCompartmentRow(c.label || '', c.volume_kl || c.capacity_kl || '', c.price || '');
                });
            }
        } else {
            form.action = storeVehicleUrl;
            title.textContent = 'Add New Fleet Vehicle & Types';
            renderVehicleTypesUI(defaultType || 'tanker');
            onVehicleTypeSelected();
            document.getElementById('veh_number').value = '';
            document.getElementById('veh_model_type').value = '';
            document.getElementById('veh_capacity_val').value = (defaultType === 'can_vehicle' ? '60' : '20');
            document.getElementById('veh_driver_emp_id').value = '';
            document.getElementById('veh_driver_name').value = '';
            document.getElementById('veh_driver_phone').value = '';
            document.getElementById('veh_product_id').value = '';
            document.getElementById('veh_product_name').value = '';
            document.getElementById('veh_billing_mode').value = 'volume_kl';
            document.getElementById('veh_full_rate').value = '';
            document.getElementById('veh_kl_rate').value = '';
            document.getElementById('veh_unload_mode').value = 'full_load_only';
        }

        toggleCustomProductName();
        onUnloadModeChanged();
        $('#vehicleConfigModal').modal('show');
    }

    function onTripTankerChanged() {
        var sel = document.getElementById('trip_tanker_id');
        if (!sel || sel.selectedIndex < 0) return;
        var opt = sel.options[sel.selectedIndex];
        var cap = parseFloat(opt.getAttribute('data-capacity') || '0');
        var unloadMode = opt.getAttribute('data-unload-mode') || 'full_load_only';
        var billingMode = opt.getAttribute('data-billing-mode') || 'volume_kl';
        var fullRate = parseFloat(opt.getAttribute('data-full-rate') || '0');
        var klRate = parseFloat(opt.getAttribute('data-kl-rate') || '0');
        var comps = [];
        try { comps = JSON.parse(opt.getAttribute('data-compartments') || '[]'); } catch (e) {}

        document.getElementById('trip_billing_mode').value = billingMode;
        var box = document.getElementById('trip_compartments_box');
        var list = document.getElementById('trip_compartments_list');
        list.innerHTML = '';

        if (unloadMode === 'compartment_partial' && Array.isArray(comps) && comps.length > 0) {
            box.style.display = 'block';
            comps.forEach(function (c, i) {
                var vol = parseFloat(c.volume_kl || c.capacity_kl || 0);
                var price = parseFloat(c.price || (klRate > 0 ? vol * klRate : 0));
                var wrap = document.createElement('label');
                wrap.className = 'badge badge-white border p-2 mr-2 mb-1 d-inline-flex align-items-center cursor-pointer';
                wrap.innerHTML = '<input type="checkbox" class="mr-1 trip-seg-chk" checked data-index="' + i + '" data-label="' + (c.label || ('Seg ' + (i+1))) + '" data-vol="' + vol + '" data-price="' + price + '" onchange="recalcTripFromSegments()"> ' +
                    '<span>' + (c.label || ('Seg ' + (i+1))) + ': <strong>' + vol + ' KL</strong>' + (price > 0 ? ' (₹' + price + ')' : '') + '</span>';
                list.appendChild(wrap);
            });
            recalcTripFromSegments(fullRate);
        } else {
            box.style.display = 'none';
            document.getElementById('trip_unload_type').value = 'full_load';
            document.getElementById('trip_unloaded_compartments_json').value = '';
            if (cap > 0) document.getElementById('tanker_delivered_qty_kl').value = cap;
            if (fullRate > 0) document.getElementById('tanker_trip_rate_input').value = fullRate;
            else if (klRate > 0 && cap > 0) document.getElementById('tanker_trip_rate_input').value = Math.round(klRate * cap);
        }
    }

    function selectAllTripCompartments(state) {
        document.querySelectorAll('.trip-seg-chk').forEach(function (c) { c.checked = state; });
        recalcTripFromSegments();
    }

    function recalcTripFromSegments(fullRateOverride) {
        var chks = document.querySelectorAll('.trip-seg-chk');
        var selected = [];
        var sumKl = 0;
        var sumPrice = 0;
        chks.forEach(function (c) {
            if (c.checked) {
                var v = parseFloat(c.getAttribute('data-vol') || '0');
                var p = parseFloat(c.getAttribute('data-price') || '0');
                sumKl += v;
                sumPrice += p;
                selected.push({ label: c.getAttribute('data-label'), volume_kl: v, price: p });
            }
        });
        document.getElementById('trip_unload_type').value = (selected.length === chks.length) ? 'full_load' : 'partial_compartment';
        document.getElementById('trip_unloaded_compartments_json').value = JSON.stringify(selected);
        if (sumKl > 0) document.getElementById('tanker_delivered_qty_kl').value = Math.round(sumKl * 100) / 100;
        if (sumPrice > 0) document.getElementById('tanker_trip_rate_input').value = Math.round(sumPrice * 100) / 100;
        else if (fullRateOverride && selected.length === chks.length) document.getElementById('tanker_trip_rate_input').value = fullRateOverride;
    }

    $(document).ready(function () {
        if (document.getElementById('trip_tanker_id')) {
            onTripTankerChanged();
        }
    });
</script>
@endpush
@endsection
