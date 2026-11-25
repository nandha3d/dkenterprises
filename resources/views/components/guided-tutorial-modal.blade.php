@php
    $tourPayload = null;
    try {
        $tourService = app(\App\Services\Platform\OnboardingTourService::class);
        if (\Illuminate\Support\Facades\Auth::check()) {
            $user = \Illuminate\Support\Facades\Auth::user();
            $companyCtx = request()->attributes->get(\App\Services\Platform\CompanyContext::class);
            $requestedId = $companyCtx instanceof \App\Services\Platform\CompanyContext
                ? $companyCtx->companyId
                : (request()->hasSession() && session('company_id') ? (int) session('company_id') : null);
            $cid = $tourService->resolveCompanyIdForUser($user, $requestedId);
            $tourPayload = $tourService->buildForCompany($cid, (int) $user->id);
        } else {
            $tourPayload = $tourService->buildForCompany(1, null);
        }
    } catch (\Throwable $e) {
        $tourPayload = null;
    }

    if (!is_array($tourPayload) || empty($tourPayload['steps'])) {
        $tourPayload = [
            'company_id' => 1,
            'company_name' => 'DK Enterprises',
            'industry' => 'general',
            'total_steps' => 10,
            'completed_steps' => 0,
            'completion_percent' => 0,
            'recommended_step' => 1,
            'last_step' => 1,
            'dismissed_auto_show' => false,
            'should_auto_show' => false,
            'completed_at' => null,
            'steps' => [],
        ];
    }

    $faIcons = [
        'building' => 'fa-building-o',
        'warehouse' => 'fa-archive',
        'shield' => 'fa-shield',
        'truck' => 'fa-truck',
        'driver' => 'fa-user',
        'box' => 'fa-cubes',
        'users' => 'fa-users',
        'dispatch' => 'fa-file-text-o',
        'receipt' => 'fa-money',
        'chart' => 'fa-bar-chart',
    ];
    $steps = $tourPayload['steps'] ?? [];
    $initialStep = max(1, (int) ($tourPayload['last_step'] ?? 1));
    $completedCount = (int) ($tourPayload['completed_steps'] ?? 0);
    $totalCount = max(1, (int) ($tourPayload['total_steps'] ?? 10));
    $completionPercent = (int) ($tourPayload['completion_percent'] ?? 0);
@endphp

<div id="zolo-guided-tour-modal" tabindex="-1" role="dialog" aria-labelledby="guidedTourModalLabel" aria-hidden="true" class="modal fade text-left" data-backdrop="static">
    <div role="document" class="modal-dialog modal-lg zolo-tour-dialog">
        <div class="modal-content zolo-tour-card">
            <!-- Header -->
            <div class="zolo-tour-header">
                <div class="zolo-tour-header-info">
                    <div class="zolo-tour-logo-badge">
                        <i class="dripicons-lightbulb"></i>
                    </div>
                    <div>
                        <h5 class="zolo-tour-title" id="guidedTourModalLabel">DK Enterprises Beginner Setup Tour</h5>
                        <p class="zolo-tour-subtitle mb-0">
                            <span id="tour-company-name">{{ $tourPayload['company_name'] ?? 'Active Company' }}</span>
                            &middot; Initial Owner Setup &amp; ERP Workflow Guide (Access Anytime)
                        </p>
                    </div>
                </div>
                <div class="zolo-tour-header-actions">
                    <div class="btn-group btn-group-sm zolo-tour-mode-toggle" role="group" aria-label="Tour view mode">
                        <button type="button" class="btn btn-sm active" id="btn-tour-mode-walkthrough" data-tour-mode="walkthrough">
                            <i class="fa fa-play-circle mr-1"></i>Walkthrough
                        </button>
                        <button type="button" class="btn btn-sm" id="btn-tour-mode-checklist" data-tour-mode="checklist">
                            <i class="fa fa-list-ul mr-1"></i>Full Checklist
                        </button>
                    </div>
                    <span class="zolo-tour-step-counter" id="tour-readiness-pill">{{ $completedCount }} / {{ $totalCount }} Ready &bull; {{ $completionPercent }}%</span>
                    <button type="button" class="zolo-tour-icon-btn" id="btn-tour-reset" title="Reset tour progress">
                        <i class="fa fa-refresh"></i>
                    </button>
                    <button type="button" class="zolo-tour-close-btn" data-dismiss="modal" aria-label="Close">
                        <i class="dripicons-cross"></i>
                    </button>
                </div>
            </div>

            <!-- Progress Rail -->
            <div class="zolo-tour-rail">
                <div class="d-flex justify-content-between align-items-center mb-1">
                    <span class="small font-weight-bold text-muted" id="tour-step-counter">Step {{ $initialStep }} of {{ $totalCount }}</span>
                    <span class="small text-muted" id="tour-progress-caption">{{ $completedCount }} of {{ $totalCount }} areas configured</span>
                </div>
                <div class="zolo-tour-progress-bar-wrap">
                    <div class="zolo-tour-progress-bar-fill" id="tour-progress-fill" style="width: {{ max(10, $completionPercent) }}%;"></div>
                </div>
                <div class="zolo-tour-rail-steps" id="tour-rail-steps">
                    @foreach($steps as $s)
                        @php
                            $sNum = (int) $s['step'];
                            $isDone = !empty($s['is_completed']);
                        @endphp
                        <button type="button"
                                class="tour-rail-step {{ $sNum === $initialStep ? 'active' : '' }} {{ $isDone ? 'completed' : 'pending' }}"
                                data-step="{{ $sNum }}"
                                data-step-key="{{ $s['key'] }}"
                                title="{{ $s['title'] }}">
                            <span class="step-num">@if($isDone)<i class="fa fa-check"></i>@else{{ $sNum }}@endif</span>
                            <span class="step-text">{{ $s['short_label'] }}</span>
                            <span class="step-dot" aria-hidden="true"></span>
                        </button>
                    @endforeach
                </div>
            </div>

            <!-- Body -->
            <div class="modal-body zolo-tour-body">
                <!-- Mode A: Step-by-Step Walkthrough -->
                <div id="tour-walkthrough-view">
                    @foreach($steps as $s)
                        @php
                            $sNum = (int) $s['step'];
                            $isDone = !empty($s['is_completed']);
                            $isManual = !empty($s['manual_completed']);
                            $iconClass = $faIcons[$s['icon'] ?? 'building'] ?? 'fa-cog';
                        @endphp
                        <div class="zolo-tour-slide {{ $sNum === $initialStep ? 'active' : '' }}" data-slide="{{ $sNum }}" data-step-key="{{ $s['key'] }}">
                            <div class="tour-slide-hero theme-{{ $s['theme'] ?? 'purple' }}">
                                <div class="tour-hero-icon"><i class="fa {{ $iconClass }}"></i></div>
                                <div class="tour-hero-content flex-grow-1">
                                    <div class="d-flex flex-wrap justify-content-between align-items-center mb-1">
                                        <span class="tour-step-pill mb-0">{{ $s['pill'] }}</span>
                                        <span class="tour-live-status-badge {{ $isDone ? 'is-ready' : 'is-pending' }}" data-badge-key="{{ $s['key'] }}">
                                            <i class="fa {{ $isDone ? 'fa-check-circle' : 'fa-clock-o' }} mr-1"></i>
                                            <span class="badge-text">{{ $s['status_badge'] ?? ($isDone ? 'Configured' : 'Pending Setup') }}</span>
                                        </span>
                                    </div>
                                    <h3 class="tour-hero-title">{{ $s['title'] }}</h3>
                                    <p class="tour-hero-desc">{{ $s['summary'] }}</p>
                                </div>
                            </div>

                            <div class="tour-slide-details">
                                <div class="row">
                                    <div class="col-md-7">
                                        <h6 class="font-weight-bold text-dark mb-2 tour-section-heading">What You Need to Set Up:</h6>
                                        <ul class="tour-checklist">
                                            @foreach(($s['checklist'] ?? []) as $chk)
                                                <li>
                                                    <i class="fa fa-check-circle text-success mr-2"></i>
                                                    <strong>{{ $chk['title'] }}:</strong> {{ $chk['detail'] }}
                                                </li>
                                            @endforeach
                                        </ul>
                                        @if(!empty($s['pro_tip']))
                                            <div class="tour-pro-tip mt-3">
                                                <i class="fa fa-lightbulb-o mr-2"></i>
                                                <div><strong>ERP Rule &amp; Tip:</strong> {{ $s['pro_tip'] }}</div>
                                            </div>
                                        @endif
                                    </div>
                                    <div class="col-md-5">
                                        <div class="tour-action-card">
                                            <div class="tour-action-label">Quick Destinations</div>
                                            <p class="small text-muted mb-2">Jump directly to the exact configuration screen for this step.</p>
                                            @foreach(($s['web_actions'] ?? []) as $idx => $act)
                                                @php
                                                    $btnStyle = match($act['style'] ?? 'primary') {
                                                        'info' => 'btn-info',
                                                        'success' => 'btn-success',
                                                        'warning' => 'btn-warning text-white',
                                                        'danger' => 'btn-danger',
                                                        'outline' => 'btn-outline-secondary',
                                                        default => 'btn-primary',
                                                    };
                                                @endphp
                                                <a href="{{ $act['url'] }}" class="btn btn-sm btn-block {{ $btnStyle }} {{ $idx > 0 ? 'mt-1' : '' }}">
                                                    <i class="fa fa-external-link mr-1"></i> {{ $act['label'] }}
                                                </a>
                                            @endforeach

                                            <hr class="my-2">
                                            <button type="button"
                                                    class="btn btn-sm btn-block btn-tour-toggle-ack {{ $isManual ? 'btn-success' : 'btn-outline-primary' }}"
                                                    data-step-key="{{ $s['key'] }}"
                                                    data-acknowledged="{{ $isManual ? '1' : '0' }}">
                                                <i class="fa {{ $isManual ? 'fa-check-square-o' : 'fa-square-o' }} mr-1"></i>
                                                <span>{{ $isManual ? 'Step Reviewed' : 'Mark Step Reviewed' }}</span>
                                            </button>
                                        </div>
                                    </div>
                                </div>
                            </div>
                        </div>
                    @endforeach
                </div>

                <!-- Mode B: Full 10-Step Owner Checklist Overview -->
                <div id="tour-checklist-view" style="display: none;">
                    <div class="d-flex justify-content-between align-items-center mb-3 flex-wrap">
                        <div>
                            <h6 class="font-weight-bold mb-0 tour-section-heading">Complete 10-Step Initial Setup Checklist</h6>
                            <small class="text-muted">Click any item to view detailed instructions or jump straight into configuration.</small>
                        </div>
                        <div class="btn-group btn-group-sm" role="group">
                            <button type="button" class="btn btn-sm btn-outline-secondary active" data-checklist-filter="all">All (10)</button>
                            <button type="button" class="btn btn-sm btn-outline-warning" data-checklist-filter="pending">Pending Only</button>
                        </div>
                    </div>
                    <div id="tour-checklist-items" class="tour-overview-list">
                        @foreach($steps as $s)
                            @php
                                $sNum = (int) $s['step'];
                                $isDone = !empty($s['is_completed']);
                                $firstAction = $s['web_actions'][0] ?? null;
                            @endphp
                            <div class="tour-overview-row {{ $isDone ? 'is-ready' : 'is-pending' }}" data-step="{{ $sNum }}" data-step-key="{{ $s['key'] }}">
                                <div class="tour-overview-status">
                                    <span class="step-circle">
                                        @if($isDone)<i class="fa fa-check"></i>@else{{ $sNum }}@endif
                                    </span>
                                </div>
                                <div class="tour-overview-main">
                                    <div class="d-flex align-items-center flex-wrap">
                                        <strong class="mr-2">{{ $s['title'] }}</strong>
                                        <span class="tour-live-status-badge {{ $isDone ? 'is-ready' : 'is-pending' }}">{{ $s['status_badge'] ?? '' }}</span>
                                    </div>
                                    <div class="small text-muted">{{ $s['summary'] }}</div>
                                </div>
                                <div class="tour-overview-actions">
                                    <button type="button" class="btn btn-xs btn-outline-primary js-tour-jump-step" data-step="{{ $sNum }}">Guide</button>
                                    @if($firstAction)
                                        <a href="{{ $firstAction['url'] }}" class="btn btn-xs btn-primary ml-1">Open</a>
                                    @endif
                                </div>
                            </div>
                        @endforeach
                    </div>
                </div>
            </div>

            <!-- Footer Controls -->
            <div class="zolo-tour-footer">
                <div class="zolo-tour-footer-left">
                    <label class="tour-remember-checkbox mb-0">
                        <input type="checkbox" id="chk-dismiss-guided-tour" {{ !empty($tourPayload['dismissed_auto_show']) ? 'checked' : '' }}>
                        <span>Don't auto-show automatically for this company</span>
                    </label>
                </div>
                <div class="zolo-tour-footer-right">
                    <button type="button" class="btn btn-outline-secondary btn-sm" id="btn-tour-prev" style="display: none;">
                        <i class="fa fa-angle-left mr-1"></i> Previous
                    </button>
                    <button type="button" class="btn btn-primary btn-sm" id="btn-tour-next">
                        Next Step <i class="fa fa-angle-right ml-1"></i>
                    </button>
                    <button type="button" class="btn btn-success btn-sm" id="btn-tour-finish" style="display: none;" data-dismiss="modal">
                        <i class="fa fa-check mr-1"></i> Complete Setup Tour
                    </button>
                </div>
            </div>
        </div>
    </div>
</div>

<style>
.zolo-tour-dialog { max-width: 920px; margin: 1.75rem auto; }
.zolo-tour-card {
    background: #ffffff;
    border-radius: 16px;
    box-shadow: 0 25px 60px rgba(15, 23, 42, 0.25);
    border: 1px solid #e2e8f0;
    overflow: hidden;
    display: flex;
    flex-direction: column;
}
.zolo-tour-header {
    background: #f8fafc;
    border-bottom: 1px solid #e2e8f0;
    padding: 14px 20px;
    display: flex;
    align-items: center;
    justify-content: space-between;
    flex-wrap: wrap;
    gap: 10px;
}
.zolo-tour-header-info { display: flex; align-items: center; gap: 12px; }
.zolo-tour-logo-badge {
    width: 42px; height: 42px; border-radius: 12px;
    background: linear-gradient(135deg, #7c3aed 0%, #4f46e5 100%);
    color: #ffffff; display: flex; align-items: center; justify-content: center;
    font-size: 20px; box-shadow: 0 4px 12px rgba(124, 58, 237, 0.35);
}
.zolo-tour-title { font-size: 15.5px; font-weight: 800; color: #0f172a; margin: 0; }
.zolo-tour-subtitle { font-size: 12px; color: #64748b; }
.zolo-tour-header-actions { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; }
.zolo-tour-mode-toggle .btn {
    border: 1px solid #cbd5e1;
    background: #ffffff;
    color: #475569;
    font-size: 11.5px;
    font-weight: 600;
}
.zolo-tour-mode-toggle .btn.active {
    background: #7c3aed;
    border-color: #7c3aed;
    color: #ffffff;
}
.zolo-tour-step-counter {
    background: #ede9fe; color: #6d28d9; border: 1px solid #ddd6fe;
    padding: 3px 10px; border-radius: 9999px; font-size: 11.5px; font-weight: 700;
}
.zolo-tour-icon-btn {
    background: #ffffff; border: 1px solid #e2e8f0; border-radius: 8px;
    width: 30px; height: 30px; color: #64748b; cursor: pointer;
    display: inline-flex; align-items: center; justify-content: center;
}
.zolo-tour-icon-btn:hover { background: #f1f5f9; color: #0f172a; }
.zolo-tour-close-btn {
    background: none; border: none; font-size: 18px; color: #94a3b8; cursor: pointer; padding: 4px;
}
.zolo-tour-close-btn:hover { color: #0f172a; }

.zolo-tour-rail {
    background: #ffffff;
    border-bottom: 1px solid #f1f5f9;
    padding: 10px 20px;
}
.zolo-tour-progress-bar-wrap {
    height: 5px; background: #f1f5f9; border-radius: 3px; overflow: hidden; margin-bottom: 10px;
}
.zolo-tour-progress-bar-fill {
    height: 100%; background: linear-gradient(90deg, #7c3aed 0%, #10b981 100%); transition: width 0.3s ease;
}
.zolo-tour-rail-steps {
    display: flex;
    gap: 6px;
    overflow-x: auto;
    padding-bottom: 4px;
}
.tour-rail-step {
    background: #f8fafc; border: 1px solid #e2e8f0; border-radius: 8px;
    padding: 4px 9px; display: inline-flex; align-items: center; gap: 5px;
    cursor: pointer; font-size: 11.5px; font-weight: 600; color: #64748b;
    flex-shrink: 0; transition: all 0.2s ease;
}
.tour-rail-step .step-num {
    width: 18px; height: 18px; border-radius: 50%; background: #e2e8f0; color: #475569;
    display: flex; align-items: center; justify-content: center; font-size: 10px; font-weight: 700;
}
.tour-rail-step .step-dot {
    width: 6px; height: 6px; border-radius: 50%; background: #f59e0b; display: inline-block;
}
.tour-rail-step.completed .step-dot { background: #10b981; }
.tour-rail-step.completed { background: #ecfdf5; border-color: #a7f3d0; color: #059669; }
.tour-rail-step.completed .step-num { background: #059669; color: #ffffff; }
.tour-rail-step.active {
    background: #fdf4ff; border-color: #c084fc; color: #7c3aed;
    box-shadow: 0 2px 8px rgba(124, 58, 237, 0.16);
}
.tour-rail-step.active .step-num { background: #7c3aed; color: #ffffff; }

.zolo-tour-body { padding: 20px; min-height: 360px; max-height: 68vh; overflow-y: auto; }
.zolo-tour-slide { display: none; animation: zoloTourFade 0.22s ease; }
.zolo-tour-slide.active { display: block; }
@keyframes zoloTourFade { from { opacity: 0; transform: translateY(5px); } to { opacity: 1; transform: translateY(0); } }

.tour-slide-hero {
    border-radius: 12px; padding: 18px; display: flex; align-items: flex-start; gap: 16px; margin-bottom: 18px;
}
.tour-slide-hero.theme-purple { background: linear-gradient(135deg, #faf5ff 0%, #f3e8ff 100%); border: 1px solid #e9d5ff; }
.tour-slide-hero.theme-sky { background: linear-gradient(135deg, #f0f9ff 0%, #e0f2fe 100%); border: 1px solid #bae6fd; }
.tour-slide-hero.theme-violet { background: linear-gradient(135deg, #f5f3ff 0%, #ede9fe 100%); border: 1px solid #ddd6fe; }
.tour-slide-hero.theme-cyan { background: linear-gradient(135deg, #ecfeff 0%, #cffafe 100%); border: 1px solid #a5f3fc; }
.tour-slide-hero.theme-teal { background: linear-gradient(135deg, #f0fdfa 0%, #ccfbf1 100%); border: 1px solid #99f6e4; }
.tour-slide-hero.theme-emerald { background: linear-gradient(135deg, #ecfdf5 0%, #d1fae5 100%); border: 1px solid #a7f3d0; }
.tour-slide-hero.theme-indigo { background: linear-gradient(135deg, #eef2ff 0%, #e0e7ff 100%); border: 1px solid #c7d2fe; }
.tour-slide-hero.theme-amber { background: linear-gradient(135deg, #fffbeb 0%, #fef3c7 100%); border: 1px solid #fde68a; }
.tour-slide-hero.theme-orange { background: linear-gradient(135deg, #fff7ed 0%, #ffedd5 100%); border: 1px solid #fed7aa; }
.tour-slide-hero.theme-rose { background: linear-gradient(135deg, #fff1f2 0%, #ffe4e6 100%); border: 1px solid #fecdd3; }

.tour-hero-icon {
    width: 48px; height: 48px; border-radius: 12px; background: #ffffff;
    display: flex; align-items: center; justify-content: center; font-size: 22px; flex-shrink: 0;
    box-shadow: 0 4px 12px rgba(0, 0, 0, 0.06);
}
.theme-purple .tour-hero-icon { color: #7c3aed; }
.theme-sky .tour-hero-icon { color: #0284c7; }
.theme-violet .tour-hero-icon { color: #6d28d9; }
.theme-cyan .tour-hero-icon { color: #0891b2; }
.theme-teal .tour-hero-icon { color: #0d9488; }
.theme-emerald .tour-hero-icon { color: #059669; }
.theme-indigo .tour-hero-icon { color: #4338ca; }
.theme-amber .tour-hero-icon { color: #d97706; }
.theme-orange .tour-hero-icon { color: #ea580c; }
.theme-rose .tour-hero-icon { color: #e11d48; }

.tour-step-pill {
    display: inline-block; font-size: 10.5px; font-weight: 800; text-transform: uppercase;
    letter-spacing: 0.5px; padding: 2px 8px; border-radius: 4px; background: rgba(255, 255, 255, 0.78);
    color: #334155;
}
.tour-live-status-badge {
    display: inline-flex; align-items: center; font-size: 11px; font-weight: 700;
    padding: 2px 9px; border-radius: 999px;
}
.tour-live-status-badge.is-ready { background: #dcfce7; color: #166534; border: 1px solid #86efac; }
.tour-live-status-badge.is-pending { background: #fef3c7; color: #92400e; border: 1px solid #fcd34d; }

.tour-hero-title { font-size: 17px; font-weight: 800; color: #0f172a; margin: 4px 0 6px 0; }
.tour-hero-desc { font-size: 13px; color: #475569; margin: 0; line-height: 1.5; }
.tour-checklist { list-style: none; padding-left: 0; margin: 0; }
.tour-checklist li { font-size: 12.8px; color: #334155; margin-bottom: 9px; line-height: 1.45; }
.tour-pro-tip {
    background: #eff6ff; border: 1px solid #bfdbfe; color: #1e40af;
    border-radius: 8px; padding: 10px 12px; font-size: 12px; display: flex; align-items: flex-start;
}
.tour-action-card {
    background: #f8fafc; border: 1px solid #e2e8f0; border-radius: 10px; padding: 14px; text-align: center;
}
.tour-action-label { font-size: 11px; font-weight: 700; text-transform: uppercase; color: #64748b; margin-bottom: 4px; }

.tour-overview-list { display: flex; flex-direction: column; gap: 8px; }
.tour-overview-row {
    display: flex; align-items: center; gap: 12px; padding: 10px 12px;
    border: 1px solid #e2e8f0; border-radius: 10px; background: #ffffff;
}
.tour-overview-row.is-ready { background: #f0fdf4; border-color: #bbf7d0; }
.tour-overview-status .step-circle {
    width: 28px; height: 28px; border-radius: 50%; display: flex; align-items: center; justify-content: center;
    font-size: 12px; font-weight: 800; background: #f1f5f9; color: #475569;
}
.tour-overview-row.is-ready .step-circle { background: #10b981; color: #ffffff; }
.tour-overview-main { flex: 1; min-width: 0; }
.tour-overview-actions { display: flex; align-items: center; flex-shrink: 0; }
.btn-xs { padding: 3px 8px; font-size: 11.5px; line-height: 1.4; border-radius: 5px; }

.zolo-tour-footer {
    background: #f8fafc; border-top: 1px solid #e2e8f0; padding: 12px 20px;
    display: flex; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 10px;
}
.tour-remember-checkbox { font-size: 12px; color: #64748b; display: flex; align-items: center; gap: 6px; cursor: pointer; }
.zolo-tour-footer-right { display: flex; align-items: center; gap: 8px; }

.topbar-guided-tour-btn {
    background: #fdf4ff !important; color: #7c3aed !important; border: 1px solid #f0abfc !important;
    font-weight: 700; transition: all 0.2s ease;
}
.topbar-guided-tour-btn:hover {
    background: linear-gradient(135deg, #7c3aed 0%, #6d28d9 100%) !important;
    color: #ffffff !important; border-color: transparent !important;
}

body.dark-mode .zolo-tour-card { background: #0f172a; border-color: #334155; }
body.dark-mode .zolo-tour-header,
body.dark-mode .zolo-tour-footer,
body.dark-mode .zolo-tour-rail { background: #1e293b; border-color: #334155; }
body.dark-mode .zolo-tour-title,
body.dark-mode .tour-hero-title,
body.dark-mode .tour-section-heading,
body.dark-mode .tour-overview-row strong { color: #f8fafc !important; }
body.dark-mode .zolo-tour-subtitle,
body.dark-mode .tour-hero-desc,
body.dark-mode .tour-checklist li { color: #cbd5e1; }
body.dark-mode .tour-action-card,
body.dark-mode .tour-overview-row,
body.dark-mode .zolo-tour-icon-btn { background: #1e293b; border-color: #334155; color: #e2e8f0; }
body.dark-mode .tour-overview-row.is-ready { background: #052e16; border-color: #166534; }
body.dark-mode .tour-rail-step { background: #1e293b; border-color: #334155; color: #94a3b8; }
body.dark-mode .tour-pro-tip { background: #172554; border-color: #1d4ed8; color: #bfdbfe; }
body.dark-mode .tour-slide-hero.theme-purple { background: #2e1065; border-color: #581c87; }
body.dark-mode .tour-slide-hero.theme-sky { background: #082f49; border-color: #0369a1; }
body.dark-mode .tour-slide-hero.theme-violet { background: #2e1065; border-color: #6d28d9; }
body.dark-mode .tour-slide-hero.theme-cyan { background: #083344; border-color: #0e7490; }
body.dark-mode .tour-slide-hero.theme-teal { background: #042f2e; border-color: #0f766e; }
body.dark-mode .tour-slide-hero.theme-emerald { background: #064e3b; border-color: #047857; }
body.dark-mode .tour-slide-hero.theme-indigo { background: #1e1b4b; border-color: #3730a3; }
body.dark-mode .tour-slide-hero.theme-amber { background: #451a03; border-color: #78350f; }
body.dark-mode .tour-slide-hero.theme-orange { background: #431407; border-color: #9a3412; }
body.dark-mode .tour-slide-hero.theme-rose { background: #4c0519; border-color: #881337; }
body.dark-mode .topbar-guided-tour-btn { background: #2e1065 !important; color: #ddd6fe !important; border-color: #581c87 !important; }
</style>

<script>
(function() {
    var tourState = @json($tourPayload);
    var fetchUrl = "{{ route('onboarding.guided-tour.show') }}";
    var saveUrl = "{{ route('onboarding.guided-tour.progress') }}";
    var currentStep = parseInt(tourState.last_step || 1, 10) || 1;
    var totalSteps = parseInt(tourState.total_steps || 10, 10) || 10;
    var currentMode = 'walkthrough';
    var checklistFilter = 'all';

    function csrfToken() {
        var meta = document.querySelector('meta[name="csrf-token"]');
        return meta ? meta.getAttribute('content') : '';
    }

    function dismissStorageKey() {
        return 'zolo_guided_tour_dismissed_' + (tourState.company_id || 1);
    }

    function openModalEl() {
        var el = document.getElementById('zolo-guided-tour-modal');
        if (!el) return;
        if (window.jQuery && typeof window.jQuery(el).modal === 'function') {
            window.jQuery(el).modal('show');
        } else {
            el.classList.add('show');
            el.style.display = 'block';
        }
    }

    function closeModalEl() {
        var el = document.getElementById('zolo-guided-tour-modal');
        if (!el) return;
        if (window.jQuery && typeof window.jQuery(el).modal === 'function') {
            window.jQuery(el).modal('hide');
        } else {
            el.classList.remove('show');
            el.style.display = 'none';
        }
    }

    function syncHeaderAndBadges() {
        var completed = parseInt(tourState.completed_steps || 0, 10);
        var total = parseInt(tourState.total_steps || 10, 10);
        var pct = parseInt(tourState.completion_percent || 0, 10);

        var pill = document.getElementById('tour-readiness-pill');
        if (pill) pill.textContent = completed + ' / ' + total + ' Ready • ' + pct + '%';

        var cap = document.getElementById('tour-progress-caption');
        if (cap) cap.textContent = completed + ' of ' + total + ' areas configured';

        var fill = document.getElementById('tour-progress-fill');
        if (fill) fill.style.width = Math.max(8, pct) + '%';

        var companyEl = document.getElementById('tour-company-name');
        if (companyEl && tourState.company_name) companyEl.textContent = tourState.company_name;

        var topBadge = document.getElementById('topbar-tour-progress-badge');
        if (topBadge) {
            topBadge.textContent = completed + '/' + total;
            topBadge.className = 'badge badge-pill ml-1 ' + (completed >= total ? 'badge-success' : 'badge-warning');
        }

        var chk = document.getElementById('chk-dismiss-guided-tour');
        if (chk) chk.checked = !!tourState.dismissed_auto_show;

        (tourState.steps || []).forEach(function(step) {
            var done = !!step.is_completed;
            var manual = !!step.manual_completed;
            var sNum = parseInt(step.step, 10);

            var rail = document.querySelector('.tour-rail-step[data-step="' + sNum + '"]');
            if (rail) {
                rail.classList.toggle('completed', done);
                rail.classList.toggle('pending', !done);
                var numSpan = rail.querySelector('.step-num');
                if (numSpan) numSpan.innerHTML = done ? '<i class="fa fa-check"></i>' : String(sNum);
            }

            var liveBadge = document.querySelector('.tour-live-status-badge[data-badge-key="' + step.key + '"]');
            if (liveBadge) {
                liveBadge.classList.toggle('is-ready', done);
                liveBadge.classList.toggle('is-pending', !done);
                var txt = liveBadge.querySelector('.badge-text');
                if (txt) txt.textContent = step.status_badge || (done ? 'Configured' : 'Pending Setup');
            }

            var ackBtn = document.querySelector('.btn-tour-toggle-ack[data-step-key="' + step.key + '"]');
            if (ackBtn) {
                ackBtn.setAttribute('data-acknowledged', manual ? '1' : '0');
                ackBtn.classList.toggle('btn-success', manual);
                ackBtn.classList.toggle('btn-outline-primary', !manual);
                ackBtn.innerHTML = '<i class="fa ' + (manual ? 'fa-check-square-o' : 'fa-square-o') + ' mr-1"></i><span>' + (manual ? 'Step Reviewed' : 'Mark Step Reviewed') + '</span>';
            }

            var row = document.querySelector('.tour-overview-row[data-step-key="' + step.key + '"]');
            if (row) {
                row.classList.toggle('is-ready', done);
                row.classList.toggle('is-pending', !done);
                var circle = row.querySelector('.step-circle');
                if (circle) circle.innerHTML = done ? '<i class="fa fa-check"></i>' : String(sNum);
                var rBadge = row.querySelector('.tour-live-status-badge');
                if (rBadge) {
                    rBadge.classList.toggle('is-ready', done);
                    rBadge.classList.toggle('is-pending', !done);
                    rBadge.textContent = step.status_badge || (done ? 'Configured' : 'Pending Setup');
                }
            }
        });

        applyChecklistFilter();
    }

    function showStep(step) {
        if (step < 1) step = 1;
        if (step > totalSteps) step = totalSteps;
        currentStep = step;

        var counter = document.getElementById('tour-step-counter');
        if (counter) counter.textContent = 'Step ' + currentStep + ' of ' + totalSteps;

        document.querySelectorAll('.zolo-tour-slide').forEach(function(el) {
            el.classList.toggle('active', parseInt(el.getAttribute('data-slide'), 10) === currentStep);
        });

        document.querySelectorAll('.tour-rail-step').forEach(function(el) {
            var s = parseInt(el.getAttribute('data-step'), 10);
            el.classList.toggle('active', s === currentStep);
        });

        var prevBtn = document.getElementById('btn-tour-prev');
        var nextBtn = document.getElementById('btn-tour-next');
        var finishBtn = document.getElementById('btn-tour-finish');
        if (prevBtn) prevBtn.style.display = currentStep === 1 ? 'none' : 'inline-block';
        if (nextBtn) nextBtn.style.display = currentStep === totalSteps ? 'none' : 'inline-block';
        if (finishBtn) finishBtn.style.display = currentStep === totalSteps ? 'inline-block' : 'none';
    }

    function setMode(mode) {
        currentMode = mode === 'checklist' ? 'checklist' : 'walkthrough';
        var w = document.getElementById('tour-walkthrough-view');
        var c = document.getElementById('tour-checklist-view');
        if (w) w.style.display = currentMode === 'walkthrough' ? 'block' : 'none';
        if (c) c.style.display = currentMode === 'checklist' ? 'block' : 'none';

        document.querySelectorAll('[data-tour-mode]').forEach(function(btn) {
            btn.classList.toggle('active', btn.getAttribute('data-tour-mode') === currentMode);
        });
    }

    function applyChecklistFilter() {
        document.querySelectorAll('.tour-overview-row').forEach(function(row) {
            if (checklistFilter === 'pending') {
                row.style.display = row.classList.contains('is-ready') ? 'none' : 'flex';
            } else {
                row.style.display = 'flex';
            }
        });
    }

    function saveProgress(payload) {
        return fetch(saveUrl, {
            method: 'POST',
            headers: {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
                'X-CSRF-TOKEN': csrfToken()
            },
            credentials: 'same-origin',
            body: JSON.stringify(payload || {})
        }).then(function(r) {
            return r.json();
        }).then(function(res) {
            if (res && res.success && res.data) {
                tourState = res.data;
                totalSteps = parseInt(tourState.total_steps || 10, 10);
                syncHeaderAndBadges();
            }
        }).catch(function() {});
    }

    function refreshTourData(stepOverride) {
        return fetch(fetchUrl, {
            headers: { 'Accept': 'application/json' },
            credentials: 'same-origin'
        }).then(function(r) {
            return r.json();
        }).then(function(res) {
            if (res && res.success && res.data) {
                tourState = res.data;
                totalSteps = parseInt(tourState.total_steps || 10, 10);
                syncHeaderAndBadges();
                if (stepOverride) {
                    showStep(stepOverride);
                } else if (tourState.recommended_step) {
                    showStep(parseInt(tourState.recommended_step, 10));
                }
            }
        }).catch(function() {});
    }

    document.addEventListener('DOMContentLoaded', function() {
        syncHeaderAndBadges();
        showStep(currentStep);

        var nextBtn = document.getElementById('btn-tour-next');
        if (nextBtn) {
            nextBtn.addEventListener('click', function() {
                setMode('walkthrough');
                showStep(currentStep + 1);
                saveProgress({ last_step: currentStep });
            });
        }

        var prevBtn = document.getElementById('btn-tour-prev');
        if (prevBtn) {
            prevBtn.addEventListener('click', function() {
                setMode('walkthrough');
                showStep(currentStep - 1);
                saveProgress({ last_step: currentStep });
            });
        }

        var finishBtn = document.getElementById('btn-tour-finish');
        if (finishBtn) {
            finishBtn.addEventListener('click', function() {
                try { localStorage.setItem(dismissStorageKey(), '1'); } catch (e) {}
                saveProgress({ mark_completed: true, dismissed_auto_show: true });
                closeModalEl();
            });
        }

        var resetBtn = document.getElementById('btn-tour-reset');
        if (resetBtn) {
            resetBtn.addEventListener('click', function() {
                try { localStorage.removeItem(dismissStorageKey()); } catch (e) {}
                saveProgress({ reset: true }).then(function() {
                    setMode('walkthrough');
                    showStep(1);
                });
            });
        }

        var chkDismiss = document.getElementById('chk-dismiss-guided-tour');
        if (chkDismiss) {
            chkDismiss.addEventListener('change', function() {
                var val = !!chkDismiss.checked;
                try {
                    if (val) localStorage.setItem(dismissStorageKey(), '1');
                    else localStorage.removeItem(dismissStorageKey());
                } catch (e) {}
                saveProgress({ dismissed_auto_show: val });
            });
        }

        document.querySelectorAll('.tour-rail-step').forEach(function(btn) {
            btn.addEventListener('click', function() {
                var target = parseInt(btn.getAttribute('data-step'), 10);
                setMode('walkthrough');
                showStep(target);
                saveProgress({ last_step: target });
            });
        });

        document.querySelectorAll('[data-tour-mode]').forEach(function(btn) {
            btn.addEventListener('click', function() {
                setMode(btn.getAttribute('data-tour-mode'));
            });
        });

        document.querySelectorAll('[data-checklist-filter]').forEach(function(btn) {
            btn.addEventListener('click', function() {
                checklistFilter = btn.getAttribute('data-checklist-filter') || 'all';
                document.querySelectorAll('[data-checklist-filter]').forEach(function(b) {
                    b.classList.toggle('active', b === btn);
                });
                applyChecklistFilter();
            });
        });

        document.querySelectorAll('.js-tour-jump-step').forEach(function(btn) {
            btn.addEventListener('click', function() {
                var target = parseInt(btn.getAttribute('data-step'), 10);
                setMode('walkthrough');
                showStep(target);
            });
        });

        document.querySelectorAll('.btn-tour-toggle-ack').forEach(function(btn) {
            btn.addEventListener('click', function() {
                var key = btn.getAttribute('data-step-key');
                var ack = btn.getAttribute('data-acknowledged') === '1';
                saveProgress(ack ? { unacknowledge_step: key } : { acknowledge_step: key });
            });
        });

        document.addEventListener('click', function(e) {
            var trigger = e.target.closest('#btn-open-guided-tour, .js-open-guided-tour');
            if (trigger) {
                e.preventDefault();
                setMode('walkthrough');
                openModalEl();
                refreshTourData();
            }
        });

        document.addEventListener('keydown', function(e) {
            var modal = document.getElementById('zolo-guided-tour-modal');
            if (!modal || !modal.classList.contains('show')) return;
            if (e.key === 'ArrowRight' && currentStep < totalSteps) {
                setMode('walkthrough');
                showStep(currentStep + 1);
            } else if (e.key === 'ArrowLeft' && currentStep > 1) {
                setMode('walkthrough');
                showStep(currentStep - 1);
            }
        });

        // Auto-show once for unconfigured new companies on dashboard/workspace unless dismissed
        var dismissedLocal = null;
        try { dismissedLocal = localStorage.getItem(dismissStorageKey()); } catch (e) {}
        if (!dismissedLocal && tourState.should_auto_show) {
            var path = window.location.pathname || '';
            if (path.indexOf('/dashboard') !== -1 || path.indexOf('/workspace') !== -1 || path === '/') {
                setTimeout(function() {
                    showStep(parseInt(tourState.recommended_step || 1, 10));
                    openModalEl();
                }, 900);
            }
        }
    });
})();
</script>
