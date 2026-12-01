@extends('backend.layout.main')

@push('css')
<link rel="stylesheet" href="{{ asset('css/workspace-home.css') }}?v={{ @filemtime(public_path('css/workspace-home.css')) }}">
@endpush

@section('content')
<div class="zw zw-setup">
    @if(session('status'))<div class="zw-flash" role="status"><i class="fa fa-check-circle" aria-hidden="true"></i> {{ session('status') }}</div>@endif
    @if($errors->any())<div class="zw-flash is-error" role="alert"><strong>Check these fields</strong>@foreach($errors->all() as $error)<div>{{ $error }}</div>@endforeach</div>@endif

    <div class="zw-page-head">
        <div><p class="zw-eyebrow"><a href="/workspace">Workspace</a> <span aria-hidden="true">›</span> Settings</p><h1>Company setup</h1><p class="zw-legal">{{ $company['legal_name'] }} · <code>{{ $company['code'] }}</code></p></div>
        <div class="d-flex align-items-center gap-2">
            <a class="zw-link mr-3" href="{{ route('company.select', ['manage' => 1, 'return' => 'workspace']) }}">+ Create / Manage Companies →</a>
            <a class="zw-link" href="{{ route('settings.company') }}">Company profile (address, GSTIN, logo) →</a>
        </div>
    </div>

    <section class="zw-panel"><h2>Business details</h2>
        <form method="post" action="/workspace/setup/company?company_id={{ $company['id'] }}">@csrf
            <div class="zw-fields">
                <label>Legal name<input name="legal_name" value="{{ old('legal_name',$company['legal_name']) }}" required maxlength="255"></label>
                <label>Trade name<input name="trade_name" value="{{ old('trade_name',$company['trade_name']) }}" maxlength="255"></label>
                <label>State code<input name="state_code" value="{{ old('state_code',$company['state_code']) }}" required maxlength="20"></label>
                <label>Currency<select name="base_currency_id" required>@foreach($currencies as $currency)<option value="{{ $currency->id }}" @selected($currency->id == $company['base_currency_id'])>{{ $currency->code }} · {{ $currency->name }}</option>@endforeach</select></label>
                <label>Preferred print format<select name="print_format">@foreach(['a4'=>'A4','thermal'=>'Thermal','dot_matrix'=>'Dot Matrix'] as $key=>$label)<option value="{{ $key }}" @selected($print_format === $key)>{{ $label }}</option>@endforeach</select></label>
            </div>
            <button class="zw-btn">Save business details</button>
        </form>
    </section>

    <div class="zw-setup-grid">
        <section class="zw-panel"><h2>Financial years</h2>
            <ul class="zw-list">@forelse($years as $year)<li>{{ $year->name }} <span class="zw-pill">{{ $year->status }}</span></li>@empty<li>No financial year yet.</li>@endforelse</ul>
            <p class="zw-hint">Closed years remain available for historical reads.</p>
            <a class="zw-link" href="/company/financial-years/setup?company_id={{ $company['id'] }}">Manage financial years →</a>
        </section>

        <section class="zw-panel" id="branches-panel"><h2>Branches</h2>
            <ul class="zw-list">
                @foreach($branches as $branch)
                    <li style="flex-direction:column;align-items:stretch;gap:6px;">
                        <div class="d-flex flex-wrap align-items-center justify-content-between" style="gap:6px;">
                            <div>
                                <strong>{{ $branch->name }}</strong>
                                @if(!empty($branch->code))<code>{{ $branch->code }}</code>@endif
                                @if(!empty($branch->branch_type))<span class="zw-pill">{{ strtoupper($branch->branch_type) }}</span>@endif
                                @if(!empty($branch->phone) || !empty($branch->address))
                                    <div class="text-muted small">{{ collect([$branch->phone, $branch->address])->filter()->implode(' · ') }}</div>
                                @endif
                            </div>
                        </div>
                        <details>
                            <summary class="zw-link" style="cursor:pointer;font-size:12.5px;">Edit branch details</summary>
                            <form method="post" action="{{ route('workspace.setup.branch.update', $branch->id) }}?company_id={{ $company['id'] }}" class="mt-2">
                                @csrf
                                <input type="hidden" name="target_company_id" value="{{ $company['id'] }}">
                                <div class="zw-fields">
                                    <label>Branch Name *<input name="name" value="{{ $branch->name }}" required maxlength="255"></label>
                                    <label>Code<input name="code" value="{{ $branch->code }}" pattern="[A-Za-z0-9_-]+" maxlength="50"></label>
                                    <label>Branch Type
                                        <select name="branch_type">
                                            @foreach(['branch'=>'Branch Office','depot'=>'Depot / Distribution Hub','plant'=>'Plant / Production Unit','retail_outlet'=>'Retail Outlet / Counter','warehouse'=>'Warehouse / Godown','main'=>'Main / Head Office'] as $btKey => $btLabel)
                                                <option value="{{ $btKey }}" @selected(($branch->branch_type ?: 'branch') === $btKey)>{{ $btLabel }}</option>
                                            @endforeach
                                        </select>
                                    </label>
                                    <label>Contact Phone<input name="phone" value="{{ $branch->phone }}" maxlength="50"></label>
                                    <label>Email<input name="email" type="email" value="{{ $branch->email }}" maxlength="255"></label>
                                    <label class="zw-wide">Address<textarea name="address" maxlength="1000">{{ $branch->address }}</textarea></label>
                                </div>
                                <button class="zw-btn">Save branch changes</button>
                            </form>
                        </details>
                    </li>
                @endforeach
            </ul>
            <details open><summary>Add branch under Main Company / Branch</summary>
                <form method="post" action="/workspace/setup/branch?company_id={{ $company['id'] }}">@csrf
                    <div class="zw-fields">
                        @if(isset($userCompanies) && $userCompanies->isNotEmpty())
                            <label>Main Company *
                                <select name="target_company_id" id="setup_target_company_id" required onchange="syncSetupParentBranches()">
                                    @foreach($userCompanies as $uComp)
                                        <option value="{{ $uComp->id }}" @selected($uComp->id == $company['id'])>{{ $uComp->trade_name ?: $uComp->legal_name }} ({{ $uComp->code }})</option>
                                    @endforeach
                                </select>
                            </label>
                        @endif
                        @if(isset($mainBranches) && $mainBranches->isNotEmpty())
                            <label>Main / Parent Branch *
                                <select name="parent_branch_id" id="setup_parent_branch_id">
                                    @foreach($mainBranches as $mb)
                                        <option value="{{ $mb->id }}" data-company-id="{{ $mb->company_id }}" @selected($mb->company_id == $company['id'])>{{ $mb->name }} ({{ $mb->code }} · {{ strtoupper($mb->branch_type ?: 'MAIN') }})</option>
                                    @endforeach
                                </select>
                            </label>
                        @endif
                        <label>Branch Name<input name="name" required maxlength="255" placeholder="e.g. North Depot"></label>
                        <label>Code (auto if blank)<input name="code" pattern="[A-Z0-9_-]+" maxlength="50"></label>
                        <label>Branch Type<select name="branch_type"><option value="branch">Branch Office</option><option value="depot">Depot / Distribution Hub</option><option value="plant">Plant / Production Unit</option><option value="retail_outlet">Retail Outlet / Counter</option><option value="warehouse">Warehouse / Godown</option><option value="main">Main / Head Office</option></select></label>
                        <label>Contact Phone<input name="phone" maxlength="50"></label>
                        <label>Email<input name="email" type="email" maxlength="255"></label>
                        <label class="zw-wide">Address<textarea name="address" maxlength="1000"></textarea></label>
                        <label><input type="checkbox" name="create_warehouse" value="1" checked> Auto-create linked warehouse</label>
                        <label>Warehouse Name (optional)<input name="warehouse_name" maxlength="255"></label>
                    </div>
                    <button class="zw-btn">Add branch</button>
                </form>
            </details>
            <script>
                function syncSetupParentBranches() {
                    var compSel = document.getElementById('setup_target_company_id');
                    var brSel = document.getElementById('setup_parent_branch_id');
                    if (!compSel || !brSel) return;
                    var cid = compSel.value;
                    var matched = null;
                    Array.from(brSel.options).forEach(function (opt) {
                        var isMatch = opt.getAttribute('data-company-id') === cid;
                        opt.hidden = !isMatch;
                        opt.disabled = !isMatch;
                        if (isMatch && !matched) matched = opt;
                    });
                    if (matched) brSel.value = matched.value;
                }
                document.addEventListener('DOMContentLoaded', syncSetupParentBranches);
            </script>
        </section>

        <section class="zw-panel" id="warehouses-panel"><h2>Warehouses</h2>
            <ul class="zw-list">
                @forelse($warehouses as $warehouse)
                    @php
                        $homeBranch = $branches->firstWhere('id', $warehouse->branch_id);
                        $sharedIds = $warehouse->shared_branch_ids ?? [];
                    @endphp
                    <li style="flex-direction:column;align-items:stretch;gap:6px;">
                        <div class="d-flex flex-wrap align-items-center justify-content-between" style="gap:6px;">
                            <div>
                                <strong>{{ $warehouse->name }}</strong>
                                @if($homeBranch)
                                    <span class="zw-pill">{{ $homeBranch->name }}</span>
                                @endif
                                @if($warehouse->is_shared)
                                    <span class="zw-pill" style="background:#e0f2fe;color:#0369a1;">
                                        {{ empty($sharedIds) ? 'Common · All Branches' : 'Shared · ' . count($sharedIds) . ' Branches' }}
                                    </span>
                                @endif
                            </div>
                        </div>
                        <details>
                            <summary class="zw-link" style="cursor:pointer;font-size:12.5px;">Edit warehouse / branch sharing</summary>
                            <form method="post" action="{{ route('workspace.setup.warehouse.update', $warehouse->id) }}?company_id={{ $company['id'] }}" class="mt-2">
                                @csrf
                                <div class="zw-fields">
                                    <label>Primary Branch
                                        <select name="branch_id" required>
                                            @foreach($branches as $branch)
                                                <option value="{{ $branch->id }}" @selected((int) $warehouse->branch_id === (int) $branch->id)>{{ $branch->name }}</option>
                                            @endforeach
                                        </select>
                                    </label>
                                    <label>Name<input name="name" value="{{ $warehouse->name }}" required maxlength="255"></label>
                                    <label>Phone<input name="phone" value="{{ $warehouse->phone }}" maxlength="50"></label>
                                    <label>Email<input name="email" type="email" value="{{ $warehouse->email }}" maxlength="255"></label>
                                    <label class="zw-wide">Address<textarea name="address" required maxlength="1000">{{ $warehouse->address }}</textarea></label>
                                    <label class="zw-wide">
                                        <input type="hidden" name="is_shared" value="0">
                                        <input type="checkbox" name="is_shared" value="1" @checked($warehouse->is_shared)>
                                        Common warehouse across multiple branches (leave branch boxes unchecked below for ALL branches)
                                    </label>
                                    @if($branches->count() > 1)
                                        <div class="zw-wide d-flex flex-wrap gap-3" style="font-size:12.5px;">
                                            @foreach($branches as $b)
                                                <label style="display:inline-flex;align-items:center;gap:4px;font-weight:500;">
                                                    <input type="checkbox" name="branch_ids[]" value="{{ $b->id }}" @checked(in_array((int) $b->id, $sharedIds, true))>
                                                    {{ $b->name }}
                                                </label>
                                            @endforeach
                                        </div>
                                    @endif
                                </div>
                                <button class="zw-btn">Save warehouse changes</button>
                            </form>
                        </details>
                    </li>
                @empty
                    <li>Add a warehouse before receiving stock.</li>
                @endforelse
            </ul>
            <details><summary>Add warehouse</summary>
                <form method="post" action="/workspace/setup/warehouse?company_id={{ $company['id'] }}">@csrf
                    <div class="zw-fields">
                        <label>Primary Branch<select name="branch_id" required>@foreach($branches as $branch)<option value="{{ $branch->id }}">{{ $branch->name }}</option>@endforeach</select></label>
                        <label>Name<input name="name" required maxlength="255"></label>
                        <label>Phone<input name="phone" maxlength="50"></label>
                        <label>Email<input name="email" type="email" maxlength="255"></label>
                        <label class="zw-wide">Address<textarea name="address" required maxlength="1000"></textarea></label>
                        <label class="zw-wide">
                            <input type="hidden" name="is_shared" value="0">
                            <input type="checkbox" name="is_shared" value="1">
                            Common warehouse across multiple branches (leave checkboxes empty for ALL branches)
                        </label>
                        @if($branches->count() > 1)
                            <div class="zw-wide d-flex flex-wrap gap-3" style="font-size:12.5px;">
                                @foreach($branches as $b)
                                    <label style="display:inline-flex;align-items:center;gap:4px;font-weight:500;">
                                        <input type="checkbox" name="branch_ids[]" value="{{ $b->id }}">
                                        {{ $b->name }}
                                    </label>
                                @endforeach
                            </div>
                        @endif
                    </div>
                    <button class="zw-btn">Add warehouse</button>
                </form>
            </details>
        </section>

        <section class="zw-panel"><h2>Business profile and capabilities</h2>
            <p class="zw-hint">Optional activation: {{ $activation_ready ? 'Foundation accepted' : 'Awaiting company isolation acceptance' }}. Opening data and production activation require reconciliation and reviewed acceptance.</p>
            <ul class="zw-list">@foreach($capabilities as $key=>$state)@if($state['enabled'])<li>{{ \App\Services\Platform\CapabilityCatalog::DEFINITIONS[$key][0] }}</li>@endif
            @endforeach</ul>
            <a class="zw-link" href="{{ route('accounting.semantic-mappings') }}">Account mappings →</a>
        </section>

        <section class="zw-panel"><h2>Master registers</h2>
            <p class="zw-hint">Numbering and the lists used on bills, DCs and GRNs. Also in the sidebar under Product.</p>
            <ul class="zw-list">
                <li><a href="{{ route('document-series.index') }}">Voucher series (Ctrl+F9)</a></li>
                <li><a href="{{ route('sale-type.index') }}">Sale types</a></li>
                <li><a href="{{ route('purchase-type.index') }}">Purchase types</a></li>
                <li><a href="{{ route('bill-sundry.index') }}">Bill sundry</a></li>
                <li><a href="{{ route('agent.index') }}">Agents &amp; brokers</a></li>
                <li><a href="{{ route('area.index') }}">Areas</a></li>
                <li><a href="{{ route('standard-remark.index') }}">Standard remarks</a></li>
            </ul>
        </section>
    </div>
</div>
@endsection
