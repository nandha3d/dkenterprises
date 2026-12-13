@extends('backend.layout.main')
@section('content')
@php
    $summary = $ledger['summary'] ?? [];
    $range = $ledger['range'] ?? ['period' => 'today', 'start' => date('Y-m-d'), 'end' => date('Y-m-d')];
    $items = $ledger['item_breakdown'] ?? [];
    $entries = $ledger['entries'] ?? [];
    $settlements = $ledger['settlements'] ?? [];
    $drivers = $ledger['drivers'] ?? [];
    $selectedDriver = $ledger['driver'] ?? ['id' => auth()->id(), 'name' => auth()->user()->name ?? 'Driver'];
@endphp
<section class="forms">
    <div class="container-fluid">
        <div class="card border-0 shadow-sm rounded-lg p-4 mb-4 bg-white">
            <div class="d-flex flex-wrap justify-content-between align-items-center gap-3 mb-3">
                <div>
                    <h3 class="font-weight-bold m-0"><i class="fa fa-book text-primary mr-2"></i>Driver Sales &amp; Settlement Ledger</h3>
                    <small class="text-muted">Driver: <strong>{{ $selectedDriver['name'] ?? 'Driver' }}</strong> &bull; Range: {{ $range['start'] ?? '' }} to {{ $range['end'] ?? '' }}</small>
                </div>
                <form method="GET" action="{{ route('water-logistics.driver-ledger') }}" class="form-inline" style="gap: 8px;">
                    @if(!empty($drivers))
                        <select name="driver_id" class="form-control form-control-sm">
                            @foreach($drivers as $drv)
                                <option value="{{ $drv->id }}" @selected((int) ($selectedDriver['id'] ?? 0) === (int) $drv->id)>{{ $drv->name }}</option>
                            @endforeach
                        </select>
                    @endif
                    <select name="period" id="ledgerPeriodSelect" class="form-control form-control-sm">
                        <option value="today" @selected(($range['period'] ?? '') === 'today')>Today</option>
                        <option value="yesterday" @selected(($range['period'] ?? '') === 'yesterday')>Yesterday</option>
                        <option value="7d" @selected(($range['period'] ?? '') === '7d')>Last 7 Days</option>
                        <option value="this_month" @selected(($range['period'] ?? '') === 'this_month')>This Month</option>
                        <option value="custom" @selected(($range['period'] ?? '') === 'custom')>Custom Range</option>
                    </select>
                    <input type="date" name="start_date" value="{{ $range['start'] ?? date('Y-m-d') }}" class="form-control form-control-sm">
                    <input type="date" name="end_date" value="{{ $range['end'] ?? date('Y-m-d') }}" class="form-control form-control-sm">
                    <button type="submit" class="btn btn-primary btn-sm"><i class="fa fa-filter mr-1"></i>Apply</button>
                </form>
            </div>

            <div class="row text-center border-top pt-3">
                <div class="col-md-2 col-6 border-right">
                    <small class="text-muted text-uppercase">Items Sold</small>
                    <h4 class="font-weight-bold text-dark mt-1">{{ number_format((float) ($summary['total_items_sold'] ?? 0), 0) }}</h4>
                </div>
                <div class="col-md-2 col-6 border-right">
                    <small class="text-muted text-uppercase">Total Billed</small>
                    <h4 class="font-weight-bold text-primary mt-1">₹ {{ number_format((float) ($summary['total_billed'] ?? 0), 2) }}</h4>
                </div>
                <div class="col-md-2 col-6 border-right">
                    <small class="text-muted text-uppercase">Cash Collected</small>
                    <h4 class="font-weight-bold text-success mt-1">₹ {{ number_format((float) ($summary['cash_collected'] ?? 0), 2) }}</h4>
                </div>
                <div class="col-md-2 col-6 border-right">
                    <small class="text-muted text-uppercase">UPI / Bank</small>
                    <h4 class="font-weight-bold text-info mt-1">₹ {{ number_format((float) ($summary['upi_collected'] ?? 0), 2) }}</h4>
                </div>
                <div class="col-md-2 col-6 border-right">
                    <small class="text-muted text-uppercase">Surrendered</small>
                    <h4 class="font-weight-bold text-secondary mt-1">₹ {{ number_format((float) ($summary['cash_surrendered'] ?? 0), 2) }}</h4>
                </div>
                <div class="col-md-2 col-6">
                    <small class="text-muted text-uppercase">Pending In Hand</small>
                    <h4 class="font-weight-bold text-warning mt-1">₹ {{ number_format((float) ($summary['cash_in_hand'] ?? 0), 2) }}</h4>
                </div>
            </div>
        </div>

        <div class="row">
            <div class="col-md-5 mb-4">
                <div class="card border-0 shadow-sm rounded-lg p-4 bg-white h-100">
                    <h5 class="font-weight-bold mb-3"><i class="fa fa-cubes text-info mr-2"></i>Items Sold Summary</h5>
                    <div class="table-responsive">
                        <table class="table table-sm table-hover mb-0">
                            <thead class="thead-light">
                                <tr>
                                    <th>Item</th>
                                    <th class="text-right">Qty</th>
                                    <th class="text-right">Amount</th>
                                </tr>
                            </thead>
                            <tbody>
                                @forelse($items as $it)
                                    <tr>
                                        <td><strong>{{ $it['name'] }}</strong><br><small class="text-muted">{{ $it['unit'] }}</small></td>
                                        <td class="text-right font-weight-bold">{{ number_format((float) $it['qty_sold'], 2) }}</td>
                                        <td class="text-right">₹ {{ number_format((float) $it['billed_amount'], 2) }}</td>
                                    </tr>
                                @empty
                                    <tr><td colspan="3" class="text-center text-muted py-3">No items sold in this period.</td></tr>
                                @endforelse
                            </tbody>
                        </table>
                    </div>
                </div>
            </div>

            <div class="col-md-7 mb-4">
                <div class="card border-0 shadow-sm rounded-lg p-4 bg-white h-100">
                    <h5 class="font-weight-bold mb-3"><i class="fa fa-list-alt text-success mr-2"></i>Chronological Ledger</h5>
                    <div class="table-responsive">
                        <table class="table table-sm table-hover mb-0">
                            <thead class="thead-light">
                                <tr>
                                    <th>Ref</th>
                                    <th>Date</th>
                                    <th>Activity / Items</th>
                                    <th class="text-right">Cash In</th>
                                    <th class="text-right">Settled</th>
                                    <th class="text-right">Balance</th>
                                </tr>
                            </thead>
                            <tbody>
                                @forelse($entries as $en)
                                    <tr>
                                        <td><span class="badge badge-light border">{{ $en['reference'] }}</span></td>
                                        <td><small>{{ $en['date'] }}</small></td>
                                        <td>
                                            <strong>{{ $en['title'] }}</strong>
                                            @if(!empty($en['subtitle']))<br><small class="text-muted">{{ $en['subtitle'] }}</small>@endif
                                        </td>
                                        <td class="text-right text-success">{{ $en['cash_in'] > 0 ? '₹ ' . number_format((float) $en['cash_in'], 2) : '-' }}</td>
                                        <td class="text-right text-danger">{{ $en['cash_out'] > 0 ? '₹ ' . number_format((float) $en['cash_out'], 2) : '-' }}</td>
                                        <td class="text-right font-weight-bold">₹ {{ number_format((float) ($en['running_cash_balance'] ?? 0), 2) }}</td>
                                    </tr>
                                @empty
                                    <tr><td colspan="6" class="text-center text-muted py-3">No ledger entries found.</td></tr>
                                @endforelse
                            </tbody>
                        </table>
                    </div>
                </div>
            </div>
        </div>
    </div>
</section>
@endsection
