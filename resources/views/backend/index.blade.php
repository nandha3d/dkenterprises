@extends('backend.layout.main')
@section('charts', '1')
@section('content')

@push('css')
<link rel="stylesheet" href="{{ versioned_asset('css/pages/index.css') }}">
@endpush

<x-success-message key="message" />
<x-error-message key="not_permitted" />

@php
    $general_setting = $general_setting ?? \App\Models\GeneralSetting::latest()->first();
    $navigation = new \App\Services\Platform\NavigationAccess($role_has_permissions_list ?? null);
    $menu = app(\App\Services\Platform\MenuSwitches::class);
    $stockUrl = app(\App\Services\Platform\InventoryNavigation::class)->sections($navigation)['stock']['url'] ?? null;
    $stockUrl = $stockUrl && $menu->allowsUrl($stockUrl) ? $stockUrl : null;
    $newSale = route('sales.index', ['new' => 1]);
    $newPurchase = route('purchases.index', ['new' => 1]);
    $newExpense = route('expenses.index', ['new' => 1]);
    $showMetrics = $navigation->allows('revenue_profit_summary');
    $showCashFlow = $navigation->allows('cash_flow');
    $showMonthly = $navigation->allows('monthly_summary');
    $showYearly = $navigation->allows('yearly_report');
    $breakdownTitle = $period === 'month' ? 'Monthly breakdown' : 'Period breakdown';
    $dateRange = $start === $end ? $reportDate->format('d M Y') : \Carbon\CarbonImmutable::parse($start)->format('d M Y') . ' – ' . $reportDate->format('d M Y');
    $warehouseQuery = $warehouseId ? '?' . http_build_query(['warehouse_id' => $warehouseId]) : '';
    $pnlUrl = $ledger && $navigation->allows('accounting.reports.view') && $menu->routeAllowed('accounting.profit-loss')
        ? route('accounting.profit-loss', ['start_date' => $start, 'end_date' => $end]) : null;
    $decimals = (int) $general_setting->decimal;
    $money = fn ($value) => $currency_symbol . number_format((float) $value, $decimals);
    $metrics = [
        ['Revenue', 'graph-bar', 'primary', $revenue, 'revenue', 'Sales returns', $return, 'return', $ledger ? 'Posted revenue for the selected branch and period.' : 'Sales less shipping and returns, plus other income.'],
        ['Profit', 'trophy', 'success', $profit, 'profit', 'Purchase returns', $purchase_return, 'purchase_return', $ledger ? 'Net income from the Profit and Loss report for the selected branch and period.' : 'Estimated profit after product costs and expenses.'],
        ['Sales', 'cart', 'info', $total_sale, 'total_sale', 'Active customers', $total_customers, null, 'Sales total excluding shipping.'],
        ['Purchases', 'archive', 'info', $purchase, 'total_purchase', 'Active suppliers', $total_suppliers, null, 'Purchase total after purchase returns.'],
        ['Expenses', 'wallet', 'warning', $expense, 'expense', 'Operating expenses', null, null, $ledger ? 'Posted operating expenses for the selected branch and period.' : 'Direct business expenses and overhead.'],
        ['Receivables', 'clock', 'warning', $invoice_due, 'invoice-due', 'Due from customers', null, null, 'Current outstanding customer balances.'],
        ['Payables', 'calendar', 'warning', $purchase_due, 'purchase_due', 'Due to suppliers', null, null, 'Current outstanding supplier balances.'],
        ['Cash & Bank', 'briefcase', 'success', $liquid_balance, 'liquid-balance', 'Inventory value', $stock_valuation, 'stock-value', 'Current cash and bank balance. Inventory value follows the warehouse filter.'],
    ];
    $hasBreakdown = min($revenue, $purchase, $expense) >= 0 && max($revenue, $purchase, $expense) > 0;
@endphp

<div class="erp-dashboard" data-dashboard data-currency="{{ $currency_symbol }}" data-decimals="{{ $decimals }}"
    data-date-format="{{ $general_setting->date_format }}"
    @if ($navigation->allows('sales-index') && $menu->routeAllowed('sales.index')) data-sale-url="{{ route('sales.index') }}" @endif
    @if ($navigation->allows('purchases-index') && $menu->routeAllowed('purchases.index')) data-purchase-url="{{ route('purchases.index') }}" @endif>
    @if (!config('database.connections.zoloerp_landlord') && Auth::user()->role_id <= 2 && !empty($versionUpgradeData['alert_version_upgrade_enable']))
        <div id="alertSection" class="zolo-banner-card alert alert-dismissible fade show" role="alert">
            <div class="zolo-banner-content">
                <span class="zolo-badge-pill">zoloERP System</span>
                <span class="zolo-banner-text">Version <strong>{{ $versionUpgradeData['demo_version'] }}</strong> is ready for your deployment.</span>
                <a href="{{ route('new-release') }}" class="zolo-banner-action">View Release Notes &rarr;</a>
            </div>
            <button type="button" id="closeButtonUpgrade" class="close" data-dismiss="alert" aria-label="Close">
                <span aria-hidden="true">&times;</span>
            </button>
        </div>
    @endif

    <header class="dash-card dash-command">
        <div class="dash-heading">
            <span class="dash-icon"><i class="dripicons-meter" aria-hidden="true"></i></span>
            <div>
                <h1>Dashboard</h1>
                <p>Welcome back, {{ Auth::user()->name }}</p>
            </div>
        </div>
        <nav class="dash-actions" aria-label="Quick actions">
            @if ($navigation->has('sales.pos') && $menu->routeAllowed('sale.pos'))
                <a href="{{ route('sale.pos') }}" class="btn btn-outline-secondary"><i class="dripicons-shopping-bag" aria-hidden="true"></i> POS Terminal</a>
            @endif
            @if ($navigation->allows('sales-add') && $menu->allowsUrl($newSale))
                <a href="{{ $newSale }}" class="btn btn-primary"><i class="dripicons-plus" aria-hidden="true"></i> New Sale</a>
            @endif
            @if ($navigation->allows('purchases-add') && $menu->allowsUrl($newPurchase))
                <a href="{{ $newPurchase }}" class="btn btn-outline-secondary"><i class="dripicons-cart" aria-hidden="true"></i> New Purchase</a>
            @endif
            @if ($navigation->allows('expenses-add') && $menu->allowsUrl($newExpense))
                <a href="{{ $newExpense }}" class="btn btn-outline-secondary"><i class="dripicons-wallet" aria-hidden="true"></i> Add Expense</a>
            @endif
            @if (Route::has('accounting.coa') && $navigation->allows('accounting.reports.view') && $menu->routeAllowed('accounting.coa'))
                <a href="{{ route('accounting.coa') }}" class="btn btn-outline-secondary">Chart of Accounts</a>
            @endif
            @if (Route::has('accounting.general-ledger') && $navigation->allows('accounting.reports.view') && $menu->routeAllowed('accounting.general-ledger'))
                <a href="{{ route('accounting.general-ledger') }}" class="btn btn-outline-secondary">General Ledger</a>
            @endif
            @if ($stockUrl)
                <a href="{{ $stockUrl }}" class="btn btn-outline-secondary"><i class="dripicons-stack" aria-hidden="true"></i> Stock</a>
            @endif
        </nav>
    </header>

    @if (in_array('restaurant', explode(',', (string) ($general_setting->modules ?? ''))))
        @if (Auth::user()->role_id > 2 && isset(Auth::user()->service_staff))
            @php
                $cooked = DB::table('sales')
                    ->where('waiter_id', Auth::user()->id)
                    ->where(function ($q) {
                        $q->where('sale_status', 5)->orWhere('sale_status', 6);
                    })
                    ->where('sales.created_at', '>=', now()->subDay())
                    ->count();
            @endphp
        @elseif (Auth::user()->role_id <= 2)
            @php
                $cooked = DB::table('sales')
                    ->where('sale_status', 6)
                    ->where('sales.created_at', '>=', now()->subDay())
                    ->count();
            @endphp
        @endif
        @isset($cooked)
            @if (Route::has('kitchen.dashboard'))
                <a href="{{ route('kitchen.dashboard') }}" class="alert alert-warning mb-0">{{ $cooked }} {{ __('db.Orders to serve') }}</a>
            @elseif (Route::has('cafe.kitchen'))
                <a href="{{ route('cafe.kitchen') }}" class="alert alert-warning mb-0">{{ $cooked }} {{ __('db.Orders to serve') }}</a>
            @endif
        @endisset
    @endif

    @if ($showMetrics)
        <section class="dashboard-counts dash-overview" aria-labelledby="dash-overview-title">
            <div class="dash-overview-head">
                <div class="d-flex align-items-center flex-wrap gap-2">
                    <h2 id="dash-overview-title" class="mb-0">Financial overview</h2>
                    <a href="{{ url('/workspace#zw-companies') }}" class="btn btn-sm btn-outline-primary ml-2 d-inline-flex align-items-center" style="height: 30px; border-radius: 6px; font-weight: 650; font-size: 11.5px; gap: 5px;">
                        <i class="fa fa-cubes"></i> Master Group Insight
                    </a>
                    <p class="w-100 mb-0 mt-1">
                        Receivables, payables, cash, inventory and party counts show current balances or totals.
                        @if ($ledger)
                            Revenue, profit, expenses and cash reflect the selected branch across its warehouses.
                        @endif
                    </p>
                </div>
                <form action="{{ route('dashboard') }}" method="GET" class="dash-filters" aria-label="Dashboard filters">
                    @if (Auth::user()->role_id <= 2)
                        <div class="dash-filter">
                            <label for="warehouse_btn">Warehouse</label>
                            <select class="form-control custom-select-native" name="warehouse_id" id="warehouse_btn">
                                <option value="0">All warehouses</option>
                                @foreach ($warehouses as $warehouse)
                                    <option value="{{ $warehouse->id }}" @selected($warehouseId === $warehouse->id)>{{ $warehouse->name }}</option>
                                @endforeach
                            </select>
                        </div>
                    @endif
                    <div class="dash-filter">
                        <label for="dash-period">Period</label>
                        <select class="form-control custom-select-native" id="dash-period" name="period">
                            <option value="today" @selected($period === 'today')>{{ __('db.Today') }}</option>
                            <option value="week" @selected($period === 'week')>{{ __('db.Last 7 Days') }}</option>
                            <option value="month" @selected($period === 'month')>{{ __('db.This Month') }}</option>
                            <option value="year" @selected($period === 'year')>Financial year</option>
                        </select>
                    </div>
                    <noscript><button type="submit" class="btn btn-outline-secondary">Apply</button></noscript>
                </form>
            </div>
            <div class="dash-metrics">
                @foreach ($metrics as [$label, $icon, $tone, $amount, $field, $note, $detail, $detailField, $help])
                    <article class="dash-card dash-metric">
                        <div class="dash-metric-head">
                            <span class="dash-icon dash-tone-{{ $tone }}"><i class="dripicons-{{ $icon }}" aria-hidden="true"></i></span>
                            <h3>
                                @if ($pnlUrl && in_array($field, ['revenue', 'profit', 'expense'], true))
                                    <a href="{{ $pnlUrl }}">{{ $label }}</a>
                                @else
                                    {{ $label }}
                                @endif
                            </h3>
                            <x-info :title="$help" type="info" />
                        </div>
                        <p class="dash-value" data-metric="{{ $field }}" data-amount="{{ $amount }}">{{ $money($amount) }}</p>
                        <p class="dash-note">
                            <span>{{ $note }}</span>
                            @if ($detailField)
                                <strong data-metric="{{ $detailField }}" data-amount="{{ $detail }}">{{ $money($detail) }}</strong>
                            @elseif ($detail !== null)
                                <strong>{{ number_format($detail) }}</strong>
                            @endif
                        </p>
                    </article>
                @endforeach
            </div>
        </section>
    @endif

    @if ($showCashFlow || $showMonthly)
        <div class="dash-pair">
            @if ($showCashFlow)
                <section class="dash-card" aria-labelledby="dash-cash-title">
                    <div class="dash-panel-head">
                        <div class="dash-heading">
                            <span class="dash-icon"><i class="dripicons-pulse" aria-hidden="true"></i></span>
                            <div>
                                <h2 id="dash-cash-title">{{ __('db.Cash Flow') }}</h2>
                                <p>{{ $ledger ? 'Posted cash movements by month' : 'Monthly payments received and sent' }}</p>
                            </div>
                        </div>
                    </div>
                    <div class="dash-chart-body">
                        <div class="dash-chart">
                            <canvas id="cashFlow" role="img" aria-label="Monthly cash flow" aria-describedby="dash-cash-description"
                                data-recieved="{{ json_encode($payment_recieved) }}" data-sent="{{ json_encode($payment_sent) }}"
                                data-month="{{ json_encode($month) }}" data-label1="Payments received" data-label2="Payments sent"
                                data-sales-url="{{ url('sales') }}" data-dues-url="{{ url('dues') }}"></canvas>
                        </div>
                        <p class="sr-only" id="dash-cash-description">
                            @foreach ($month as $index => $label)
                                {{ $label }}. Received {{ $money($payment_recieved[$index]) }}. Sent {{ $money($payment_sent[$index]) }}.
                            @endforeach
                        </p>
                    </div>
                </section>
            @endif

            @if ($showMonthly)
                <section class="dash-card" aria-labelledby="dash-monthly-title">
                    <div class="dash-panel-head">
                        <div class="dash-heading">
                            <span class="dash-icon dash-tone-success"><i class="dripicons-graph-pie" aria-hidden="true"></i></span>
                            <div>
                                <h2 id="dash-monthly-title">{{ $breakdownTitle }}</h2>
                                <p>{{ $dateRange }}</p>
                            </div>
                        </div>
                    </div>
                    <div class="dash-breakdown">
                        @if ($hasBreakdown)
                            <div class="dash-donut" aria-hidden="true">
                                <canvas id="transactionChart" data-revenue="{{ $revenue }}" data-purchase="{{ $purchase }}"
                                    data-expense="{{ $expense }}" data-label1="Purchases" data-label2="Revenue" data-label3="Expenses"
                                    data-purchases-url="{{ url('purchases') }}" data-sales-url="{{ url('sales') }}" data-expenses-url="{{ url('expenses') }}"></canvas>
                            </div>
                        @endif
                        <dl class="dash-breakdown-values">
                            @foreach ([['Revenue', 'success', $revenue], ['Purchases', 'primary', $purchase], ['Expenses', 'warning', $expense]] as [$label, $tone, $amount])
                                <div>
                                    <dt><span class="dash-dot dash-tone-{{ $tone }}" aria-hidden="true"></span>{{ $label }}</dt>
                                    <dd>{{ $money($amount) }}</dd>
                                </div>
                            @endforeach
                        </dl>
                    </div>
                </section>
            @endif
        </div>
    @endif

    <div class="dash-pair">
        <section class="dash-card" aria-labelledby="dash-activity-title">
            <div class="dash-panel-head">
                <div class="dash-heading">
                    <span class="dash-icon dash-tone-info"><i class="dripicons-swap" aria-hidden="true"></i></span>
                    <div>
                        <h2 id="dash-activity-title">Recent activity</h2>
                        <p>Latest 5 transactions</p>
                    </div>
                </div>
                <select id="dash-activity-kind" class="form-control custom-select-native" aria-label="Transaction type">
                    <option value="sale" data-url="{{ url('/recent-sale') . $warehouseQuery }}">Sales</option>
                    <option value="purchase" data-url="{{ url('/recent-purchase') . $warehouseQuery }}">Purchases</option>
                    <option value="quotation" data-url="{{ url('/recent-quotation') . $warehouseQuery }}">Quotations</option>
                    <option value="payment" data-url="{{ url('/recent-payment') . $warehouseQuery }}">Payments</option>
                </select>
            </div>
            <div class="table-responsive" id="dash-activity-results" role="region" aria-label="Recent transactions" tabindex="0">
                <table class="table table-sm dash-table" id="dash-activity-table" aria-labelledby="dash-activity-title">
                    <thead>
                        <tr>
                            <th scope="col">{{ __('db.reference') }}</th>
                            <th scope="col">{{ __('db.date') }}</th>
                            <th scope="col" data-activity-party>{{ __('db.customer') }}</th>
                            <th scope="col" data-activity-status>{{ __('db.status') }}</th>
                            <th scope="col" class="dash-number">{{ __('db.Amount') }}</th>
                        </tr>
                    </thead>
                    <tbody><tr><td colspan="5" class="dash-table-message" role="status">Loading transactions…</td></tr></tbody>
                </table>
            </div>
        </section>

        <section class="dash-card" aria-labelledby="dash-stock-title">
            <div class="dash-panel-head">
                <div class="dash-heading">
                    <span class="dash-icon dash-tone-{{ $low_stock_count ? 'warning' : 'success' }}"><i class="dripicons-stack" aria-hidden="true"></i></span>
                    <div>
                        <h2 id="dash-stock-title">Stock alerts</h2>
                        <p>{{ $low_stock_count ? $low_stock_count . ' stock entries at or below threshold' : 'No stock entries at or below threshold' }}</p>
                    </div>
                </div>
                @if ($stockUrl)
                    <a href="{{ $stockUrl }}" class="dash-link">View stock <i class="dripicons-arrow-thin-right" aria-hidden="true"></i></a>
                @endif
            </div>
            @if ($low_stock_products->isNotEmpty())
                <div class="table-responsive" role="region" aria-label="Low stock entries" tabindex="0">
                    <table class="table table-sm dash-table" aria-labelledby="dash-stock-title">
                        <thead>
                            <tr>
                                <th scope="col">Item</th>
                                <th scope="col">Warehouse</th>
                                <th scope="col" class="dash-number">On hand</th>
                                <th scope="col" class="dash-number">Threshold</th>
                            </tr>
                        </thead>
                        <tbody>
                            @foreach ($low_stock_products as $item)
                                <tr>
                                    <th scope="row">{{ $item->name }} <small>{{ $item->code }}</small></th>
                                    <td>{{ $item->warehouse_name }}</td>
                                    <td class="dash-number">{{ $item->qty }}</td>
                                    <td class="dash-number">{{ $item->alert_quantity }}</td>
                                </tr>
                            @endforeach
                        </tbody>
                    </table>
                </div>
            @else
                <p class="dash-empty">Items reaching their reorder threshold will appear here.</p>
            @endif
        </section>
    </div>

    @php
        $dsSummary = $driver_settlements['summary'] ?? [];
        $dsActivities = $driver_settlements['activities'] ?? [];
        $dsRange = $driver_settlements['range'] ?? ['start_date' => date('Y-m-d'), 'end_date' => date('Y-m-d')];
    @endphp
    <section class="dash-card mt-3" id="dash-driver-settlements-card" aria-labelledby="dash-settlements-title">
        <div class="dash-panel-head flex-wrap" style="gap: 10px;">
            <div class="dash-heading">
                <span class="dash-icon dash-tone-success"><i class="fa fa-money" aria-hidden="true"></i></span>
                <div>
                    <h2 id="dash-settlements-title">Driver Cash Settlements</h2>
                    <p id="ds-range-label">{{ $dsRange['label'] ?? 'Today' }} ({{ $dsSummary['settlement_count'] ?? 0 }} settlements)</p>
                </div>
            </div>
            <div class="d-flex flex-wrap align-items-center" style="gap: 6px;">
                <div class="btn-group btn-group-sm" role="group" aria-label="Settlement period">
                    <button type="button" class="btn btn-outline-primary active js-ds-period" data-period="today">Today</button>
                    <button type="button" class="btn btn-outline-primary js-ds-period" data-period="yesterday">Yesterday</button>
                    <button type="button" class="btn btn-outline-primary js-ds-period" data-period="7d">7 Days</button>
                    <button type="button" class="btn btn-outline-primary js-ds-period" data-period="this_month">Month</button>
                </div>
                <input type="date" id="ds-start-date" class="form-control form-control-sm" style="width:auto;" value="{{ $dsRange['start_date'] ?? date('Y-m-d') }}">
                <input type="date" id="ds-end-date" class="form-control form-control-sm" style="width:auto;" value="{{ $dsRange['end_date'] ?? date('Y-m-d') }}">
                <button type="button" id="ds-apply-custom" class="btn btn-primary btn-sm">Filter</button>
            </div>
        </div>
        <div class="row text-center border-bottom pb-2 mb-2">
            <div class="col-md-3 col-6">
                <small class="text-muted text-uppercase">Settled Cash</small>
                <div class="font-weight-bold text-success" id="ds-total-settled">{{ $money($dsSummary['total_surrendered'] ?? 0) }}</div>
            </div>
            <div class="col-md-3 col-6">
                <small class="text-muted text-uppercase">Pending Cash</small>
                <div class="font-weight-bold text-warning" id="ds-total-pending">{{ $money($dsSummary['total_pending_cash'] ?? 0) }}</div>
            </div>
            <div class="col-md-3 col-6">
                <small class="text-muted text-uppercase">Settlements (Quick / Manual)</small>
                <div class="font-weight-bold" id="ds-mode-counts">{{ (int) ($dsSummary['quick_count'] ?? 0) }} Quick / {{ (int) ($dsSummary['manual_count'] ?? 0) }} Manual</div>
            </div>
            <div class="col-md-3 col-6">
                <small class="text-muted text-uppercase">Empties / Shortage</small>
                <div class="font-weight-bold" id="ds-empties-short">{{ (int) ($dsSummary['empties_returned'] ?? 0) }} Cans / {{ $money($dsSummary['total_shortage'] ?? 0) }}</div>
            </div>
        </div>
        <div class="table-responsive">
            <table class="table table-sm dash-table" id="ds-activity-table">
                <thead>
                    <tr>
                        <th>Receipt</th>
                        <th>Date</th>
                        <th>Driver</th>
                        <th>Vehicle</th>
                        <th>Mode</th>
                        <th class="dash-number">Settled</th>
                        <th class="dash-number">Empties</th>
                        <th>Status</th>
                    </tr>
                </thead>
                <tbody id="ds-activity-tbody">
                    @forelse($dsActivities as $act)
                        <tr>
                            <td><span class="badge badge-light border">{{ $act['receipt_no'] }}</span></td>
                            <td>{{ $act['date'] }} <small class="text-muted">{{ $act['time'] }}</small></td>
                            <td><strong>{{ $act['driver_name'] }}</strong></td>
                            <td>{{ $act['vehicle_no'] }}</td>
                            <td>
                                <span class="badge {{ ($act['surrender_mode'] ?? 'manual') === 'quick_full' ? 'badge-success' : 'badge-info' }}">
                                    {{ ($act['surrender_mode'] ?? 'manual') === 'quick_full' ? 'Quick 1-Click' : 'Manual' }}
                                </span>
                            </td>
                            <td class="dash-number font-weight-bold text-success">{{ $money($act['cash_surrendered'] ?? 0) }}</td>
                            <td class="dash-number">{{ (int) ($act['empty_cans_returned'] ?? 0) }}</td>
                            <td><small>{{ $act['status'] }}</small></td>
                        </tr>
                    @empty
                        <tr><td colspan="8" class="text-center text-muted py-2">No driver settlements in this date range.</td></tr>
                    @endforelse
                </tbody>
            </table>
        </div>
    </section>
    <script>
    (function () {
        var endpoint = @json(route('dashboard.driverSettlements'));
        var currSym = @json($currency_symbol ?? '₹');
        function fmtMoney(v) { return currSym + ' ' + Number(v || 0).toLocaleString(undefined, { minimumFractionDigits: 2, maximumFractionDigits: 2 }); }
        function loadSettlements(params) {
            var qs = new URLSearchParams(params).toString();
            fetch(endpoint + '?' + qs, { headers: { 'Accept': 'application/json' } })
                .then(function (r) { return r.json(); })
                .then(function (json) {
                    var d = json.data || {};
                    var s = d.summary || {};
                    var r = d.range || {};
                    document.getElementById('ds-range-label').textContent = (r.label || 'Range') + ' (' + (s.settlement_count || 0) + ' settlements)';
                    document.getElementById('ds-total-settled').textContent = fmtMoney(s.total_surrendered);
                    document.getElementById('ds-total-pending').textContent = fmtMoney(s.total_pending_cash);
                    document.getElementById('ds-mode-counts').textContent = (s.quick_count || 0) + ' Quick / ' + (s.manual_count || 0) + ' Manual';
                    document.getElementById('ds-empties-short').textContent = (s.empties_returned || 0) + ' Cans / ' + fmtMoney(s.total_shortage);
                    if (r.start_date) document.getElementById('ds-start-date').value = r.start_date;
                    if (r.end_date) document.getElementById('ds-end-date').value = r.end_date;
                    var tbody = document.getElementById('ds-activity-tbody');
                    var rows = d.activities || [];
                    if (!rows.length) {
                        tbody.innerHTML = '<tr><td colspan="8" class="text-center text-muted py-2">No driver settlements in this date range.</td></tr>';
                        return;
                    }
                    tbody.innerHTML = rows.map(function (a) {
                        var isQuick = a.surrender_mode === 'quick_full';
                        return '<tr>' +
                            '<td><span class="badge badge-light border">' + (a.receipt_no || '') + '</span></td>' +
                            '<td>' + (a.date || '') + ' <small class="text-muted">' + (a.time || '') + '</small></td>' +
                            '<td><strong>' + (a.driver_name || '') + '</strong></td>' +
                            '<td>' + (a.vehicle_no || '') + '</td>' +
                            '<td><span class="badge ' + (isQuick ? 'badge-success' : 'badge-info') + '">' + (isQuick ? 'Quick 1-Click' : 'Manual') + '</span></td>' +
                            '<td class="dash-number font-weight-bold text-success">' + fmtMoney(a.cash_surrendered) + '</td>' +
                            '<td class="dash-number">' + (a.empty_cans_returned || 0) + '</td>' +
                            '<td><small>' + (a.status || '') + '</small></td>' +
                            '</tr>';
                    }).join('');
                }).catch(function () {});
        }
        document.querySelectorAll('.js-ds-period').forEach(function (btn) {
            btn.addEventListener('click', function () {
                document.querySelectorAll('.js-ds-period').forEach(function (b) { b.classList.remove('active'); });
                btn.classList.add('active');
                loadSettlements({ period: btn.getAttribute('data-period') });
            });
        });
        document.getElementById('ds-apply-custom')?.addEventListener('click', function () {
            document.querySelectorAll('.js-ds-period').forEach(function (b) { b.classList.remove('active'); });
            loadSettlements({
                period: 'custom',
                start_date: document.getElementById('ds-start-date').value,
                end_date: document.getElementById('ds-end-date').value
            });
        });
    })();
    </script>

    @php
        $attToday = $attendance_today ?? ['date' => now()->toDateString(), 'counts' => [], 'present' => [], 'late' => [], 'on_leave' => [], 'absent' => []];
        $attCounts = $attToday['counts'] ?? [];
    @endphp
    <section class="dash-card" aria-labelledby="dash-attendance-title">
        <div class="dash-panel-head d-flex flex-wrap justify-content-between align-items-center gap-2">
            <div class="dash-heading">
                <span class="dash-icon dash-tone-info"><i class="dripicons-user-group" aria-hidden="true"></i></span>
                <div>
                    <h2 id="dash-attendance-title">Staff Attendance Overview</h2>
                    <p id="att-date-label">{{ $attToday['date'] ?? now()->toDateString() }} · {{ (int) ($attCounts['total_staff'] ?? 0) }} total staff</p>
                </div>
            </div>
            <div class="d-flex align-items-center gap-1 flex-wrap">
                <input type="date" id="att-filter-date" class="form-control form-control-sm" style="width:auto;" value="{{ $attToday['date'] ?? now()->toDateString() }}">
                <button type="button" class="btn btn-sm btn-primary" id="att-refresh-btn">Refresh</button>
                <a href="{{ route('attendance.index') }}" class="btn btn-sm btn-outline-secondary">Open Attendance</a>
            </div>
        </div>
        <div class="row g-2 mb-3">
            <div class="col-6 col-md-3">
                <div class="p-2 border rounded bg-light">
                    <small class="text-muted text-uppercase d-block">Present</small>
                    <strong class="h5 mb-0 text-success" id="att-present-count">{{ (int) ($attCounts['present_count'] ?? 0) }}</strong>
                    <small class="text-muted d-block">On Time: <span id="att-ontime-count">{{ (int) ($attCounts['on_time_count'] ?? 0) }}</span></small>
                </div>
            </div>
            <div class="col-6 col-md-3">
                <div class="p-2 border rounded bg-light">
                    <small class="text-muted text-uppercase d-block">Late</small>
                    <strong class="h5 mb-0 text-warning" id="att-late-count">{{ (int) ($attCounts['late_count'] ?? 0) }}</strong>
                </div>
            </div>
            <div class="col-6 col-md-3">
                <div class="p-2 border rounded bg-light">
                    <small class="text-muted text-uppercase d-block">On Leave</small>
                    <strong class="h5 mb-0 text-info" id="att-leave-count">{{ (int) ($attCounts['on_leave_count'] ?? 0) }}</strong>
                </div>
            </div>
            <div class="col-6 col-md-3">
                <div class="p-2 border rounded bg-light">
                    <small class="text-muted text-uppercase d-block">Absent</small>
                    <strong class="h5 mb-0 text-danger" id="att-absent-count">{{ (int) ($attCounts['absent_count'] ?? 0) }}</strong>
                </div>
            </div>
        </div>
        <div class="row g-2" id="att-buckets-container">
            <div class="col-md-3 col-sm-6">
                <div class="small font-weight-bold text-success mb-1">Present</div>
                <div id="att-list-present" class="d-flex flex-wrap gap-1">
                    @forelse(($attToday['present'] ?? []) as $p)
                        <span class="badge badge-light border text-dark mr-1 mb-1">{{ $p['name'] }} @if(!empty($p['checkin']))<small class="text-muted">({{ substr($p['checkin'], 0, 5) }})</small>@endif</span>
                    @empty
                        <small class="text-muted">None</small>
                    @endforelse
                </div>
            </div>
            <div class="col-md-3 col-sm-6">
                <div class="small font-weight-bold text-warning mb-1">Late Arrivals</div>
                <div id="att-list-late" class="d-flex flex-wrap gap-1">
                    @forelse(($attToday['late'] ?? []) as $p)
                        <span class="badge badge-warning text-dark mr-1 mb-1">{{ $p['name'] }} @if(!empty($p['late_minutes']))({{ $p['late_minutes'] }}m)@endif</span>
                    @empty
                        <small class="text-muted">None</small>
                    @endforelse
                </div>
            </div>
            <div class="col-md-3 col-sm-6">
                <div class="small font-weight-bold text-info mb-1">On Leave</div>
                <div id="att-list-leave" class="d-flex flex-wrap gap-1">
                    @forelse(($attToday['on_leave'] ?? []) as $p)
                        <span class="badge badge-info mr-1 mb-1">{{ $p['name'] }} ({{ $p['leave_type'] ?? 'Leave' }})</span>
                    @empty
                        <small class="text-muted">None</small>
                    @endforelse
                </div>
            </div>
            <div class="col-md-3 col-sm-6">
                <div class="small font-weight-bold text-danger mb-1">Absent / Not Checked In</div>
                <div id="att-list-absent" class="d-flex flex-wrap gap-1">
                    @forelse(($attToday['absent'] ?? []) as $p)
                        <span class="badge badge-light border text-danger mr-1 mb-1">{{ $p['name'] }}</span>
                    @empty
                        <small class="text-muted">None</small>
                    @endforelse
                </div>
            </div>
        </div>
    </section>
    <script>
    (function () {
        var attEndpoint = @json(route('dashboard.attendanceSummary'));
        function renderChips(elId, list, cls, fmtExtra) {
            var el = document.getElementById(elId);
            if (!el) return;
            if (!list || !list.length) {
                el.innerHTML = '<small class="text-muted">None</small>';
                return;
            }
            el.innerHTML = list.map(function (p) {
                var extra = fmtExtra ? fmtExtra(p) : '';
                return '<span class="badge ' + cls + ' mr-1 mb-1">' + (p.name || '') + extra + '</span>';
            }).join('');
        }
        document.getElementById('att-refresh-btn')?.addEventListener('click', function () {
            var d = document.getElementById('att-filter-date')?.value || '';
            fetch(attEndpoint + '?date=' + encodeURIComponent(d), { headers: { 'Accept': 'application/json' } })
                .then(function (r) { return r.json(); })
                .then(function (json) {
                    var res = json.data || {};
                    var c = res.counts || {};
                    document.getElementById('att-date-label').textContent = (res.date || d) + ' · ' + (c.total_staff || 0) + ' total staff';
                    document.getElementById('att-present-count').textContent = c.present_count || 0;
                    document.getElementById('att-ontime-count').textContent = c.on_time_count || 0;
                    document.getElementById('att-late-count').textContent = c.late_count || 0;
                    document.getElementById('att-leave-count').textContent = c.on_leave_count || 0;
                    document.getElementById('att-absent-count').textContent = c.absent_count || 0;
                    renderChips('att-list-present', res.present, 'badge-light border text-dark', function (p) { return p.checkin ? ' (' + p.checkin.slice(0,5) + ')' : ''; });
                    renderChips('att-list-late', res.late, 'badge-warning text-dark', function (p) { return p.late_minutes ? ' (' + p.late_minutes + 'm)' : ''; });
                    renderChips('att-list-leave', res.on_leave, 'badge-info', function (p) { return p.leave_type ? ' (' + p.leave_type + ')' : ''; });
                    renderChips('att-list-absent', res.absent, 'badge-light border text-danger');
                }).catch(function () {});
        });
    })();
    </script>

    @if (!empty($daily_labels))
        @php $activeDailyDays = (int) ($dailyDays ?? 14); @endphp
        <section class="dash-card" aria-labelledby="dash-daily-sales-title">
            <div class="dash-panel-head d-flex flex-wrap justify-content-between align-items-center" style="gap: 8px;">
                <div class="dash-heading">
                    <span class="dash-icon dash-tone-success"><i class="dripicons-graph-line" aria-hidden="true"></i></span>
                    <div>
                        <h2 id="dash-daily-sales-title">Daily sales &amp; collections</h2>
                        <p>Last {{ $activeDailyDays }} days billed vs collected trend · Click any bar for details</p>
                    </div>
                </div>
                <div class="btn-group btn-group-sm" role="group" aria-label="Daily chart range">
                    @foreach ([7, 14, 30] as $dOpt)
                        <a href="{{ request()->fullUrlWithQuery(['days' => $dOpt]) }}"
                           class="btn {{ $activeDailyDays === $dOpt ? 'btn-primary' : 'btn-outline-secondary' }}">
                            {{ $dOpt }}D
                        </a>
                    @endforeach
                </div>
            </div>
            <div class="dash-chart-body">
                <div class="dash-chart">
                    <canvas id="dailySalesChart" role="img" aria-label="Daily sales and collections over the last {{ $activeDailyDays }} days"
                        data-labels="{{ json_encode($daily_labels) }}"
                        data-sales="{{ json_encode($daily_sales_values ?? []) }}"
                        data-collected="{{ json_encode($daily_collected_values ?? []) }}"
                        data-label1="Billed Sales" data-label2="Collected"
                        data-sales-url="{{ url('sales') }}"
                        data-dues-url="{{ url('dues') }}"></canvas>
                </div>
                <div id="daily-sales-selected-banner" class="small text-muted mt-2 d-none"></div>
            </div>
        </section>
    @endif

    @if ($showYearly)
        <section class="dash-card" aria-labelledby="dash-yearly-title">
            <div class="dash-panel-head">
                <div class="dash-heading">
                    <span class="dash-icon"><i class="dripicons-graph-bar" aria-hidden="true"></i></span>
                    <div>
                        <h2 id="dash-yearly-title">Sales and purchases</h2>
                        <p>Monthly totals for {{ $year->name }} · Click bar to open register</p>
                    </div>
                </div>
            </div>
            <div class="dash-chart-body">
                <div class="dash-chart">
                    <canvas id="saleChart" role="img" aria-label="Monthly sales and purchase totals for {{ $year->name }}" aria-describedby="dash-yearly-description"
                        data-sale_chart_value="{{ json_encode($yearly_sale_amount) }}" data-purchase_chart_value="{{ json_encode($yearly_purchase_amount) }}"
                        data-label1="Purchases" data-label2="Sales" data-month="{{ json_encode($month) }}"
                        data-purchases-url="{{ url('purchases') }}" data-sales-url="{{ url('sales') }}"></canvas>
                </div>
                <p class="sr-only" id="dash-yearly-description">
                    @foreach ($yearly_sale_amount as $index => $amount)
                        {{ $month[$index] }}. Sales {{ $money($amount) }}. Purchases {{ $money($yearly_purchase_amount[$index]) }}.
                    @endforeach
                </p>
            </div>
        </section>
    @endif

    <div class="dash-rankings">
        @foreach ([
            ['monthly-best-selling-qty', 'Best sellers this month', $reportDate->format('F Y'), 'Quantity'],
            ['yearly-best-selling-qty', 'Best sellers by quantity', $year->name, 'Quantity'],
            ['yearly-best-selling-price', 'Best sellers by value', $year->name, 'Sales value'],
        ] as [$key, $title, $period, $unit])
            <section class="dash-card" aria-labelledby="{{ $key }}-title">
                <div class="dash-panel-head">
                    <div class="dash-heading">
                        <span class="dash-icon dash-tone-warning"><i class="dripicons-star" aria-hidden="true"></i></span>
                        <div>
                            <h2 id="{{ $key }}-title">{{ $title }}</h2>
                            <p>{{ $period }} · Top 5</p>
                        </div>
                    </div>
                </div>
                <table class="table table-sm dash-table" aria-labelledby="{{ $key }}-title" data-ranking-url="{{ url('/' . $key) . $warehouseQuery }}" @if ($unit === 'Sales value') data-ranking-value @endif>
                    <thead><tr><th scope="col">Product</th><th scope="col" class="dash-number">{{ $unit }}</th></tr></thead>
                    <tbody><tr><td colspan="2" class="dash-table-message" role="status">Loading best sellers…</td></tr></tbody>
                </table>
            </section>
        @endforeach
    </div>
</div>
@endsection

@push('scripts')
<script src="{{ versioned_asset('js/dashboard.js') }}"></script>
@endpush
