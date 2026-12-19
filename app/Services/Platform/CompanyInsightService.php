<?php

namespace App\Services\Platform;

use App\Models\Company;
use Carbon\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

class CompanyInsightService
{
    /**
     * Compute operational and financial insights for a single company.
     *
     * @param int $companyId
     * @return array
     */
    public function companyInsight(int $companyId): array
    {
        try {
            $hasSales = Schema::hasTable('sales');
            $hasReturns = Schema::hasTable('returns');
            $hasIncomes = Schema::hasTable('incomes');
            $hasExpenses = Schema::hasTable('expenses');
            $hasPurchases = Schema::hasTable('purchases');
            $hasReturnPurchases = Schema::hasTable('return_purchases');
            $hasProductSales = Schema::hasTable('product_sales');
            $hasProductPurchases = Schema::hasTable('product_purchases');
            $hasOpenItems = Schema::hasTable('account_open_items');

            // 1. Sales & Invoices
            $grossSales = 0.0;
            $salesCount = 0;
            if ($hasSales) {
                $saleQuery = DB::table('sales')->where('company_id', $companyId)->whereNull('deleted_at');
                $grossSales = (float) (clone $saleQuery)->sum('grand_total');
                $salesCount = (int) (clone $saleQuery)->count();
            }

            // 2. Returns
            $salesReturns = $hasReturns
                ? (float) DB::table('returns')->where('company_id', $companyId)->sum('grand_total')
                : 0.0;

            // 3. Incomes & Expenses
            $income = $hasIncomes
                ? (float) DB::table('incomes')->where('company_id', $companyId)->sum('amount')
                : 0.0;
            $expense = $hasExpenses
                ? (float) DB::table('expenses')->where('company_id', $companyId)->sum('amount')
                : 0.0;

            // Net Revenue = Gross Sales - Sales Returns + Income
            $netRevenue = max(0, $grossSales - $salesReturns + $income);

            // 4. Purchases
            $purchases = 0.0;
            $purchasesCount = 0;
            if ($hasPurchases) {
                $purchaseQuery = DB::table('purchases')->where('company_id', $companyId)->whereNull('deleted_at');
                $purchases = (float) (clone $purchaseQuery)->sum('grand_total');
                $purchasesCount = (int) (clone $purchaseQuery)->count();
            }

            $purchaseReturns = $hasReturnPurchases
                ? (float) DB::table('return_purchases')->where('company_id', $companyId)->sum('grand_total')
                : 0.0;

            // 5. COGS (Cost of Goods Sold for items sold by this company)
            $cogs = 0.0;
            if ($hasProductSales && $hasSales) {
                try {
                    $hasReturnQty = Schema::hasColumn('product_sales', 'return_qty');
                    $returnQtySelect = $hasReturnQty ? 'SUM(product_sales.return_qty)' : '0';
                    $soldItems = DB::table('product_sales')
                        ->join('sales', 'product_sales.sale_id', '=', 'sales.id')
                        ->where('sales.company_id', $companyId)
                        ->whereNull('sales.deleted_at')
                        ->select(
                            'product_sales.product_id',
                            'product_sales.product_batch_id',
                            DB::raw('SUM(product_sales.qty) as sold_qty'),
                            DB::raw($returnQtySelect . ' as returned_qty')
                        )
                        ->groupBy('product_sales.product_id', 'product_sales.product_batch_id')
                        ->get();

                    foreach ($soldItems as $item) {
                        $netQty = max(0, (float) $item->sold_qty - (float) $item->returned_qty);
                        if ($netQty <= 0) {
                            continue;
                        }

                        $avgCost = 0.0;
                        if ($hasProductPurchases && $hasPurchases) {
                            $avgCost = DB::table('product_purchases')
                                ->join('purchases', 'product_purchases.purchase_id', '=', 'purchases.id')
                                ->where('purchases.company_id', $companyId)
                                ->where('product_purchases.product_id', $item->product_id)
                                ->when($item->product_batch_id, fn ($q) => $q->where('product_purchases.product_batch_id', $item->product_batch_id))
                                ->avg('product_purchases.net_unit_cost');
                        }

                        if (!$avgCost || $avgCost <= 0) {
                            $avgCost = Schema::hasTable('products')
                                ? (float) DB::table('products')->where('id', $item->product_id)->value('cost') ?: 0.0
                                : 0.0;
                        }
                        $cogs += $netQty * (float) $avgCost;
                    }
                } catch (\Throwable $e) {
                    $cogs = 0.0;
                }
            }

            // Net Profit = Net Revenue + Purchase Returns - COGS - Expenses
            $profit = round($netRevenue + $purchaseReturns - $cogs - $expense, 2);
            $isLoss = $profit < 0;
            $marginPercent = $netRevenue > 0 ? round(($profit / $netRevenue) * 100, 1) : ($profit < 0 ? -100.0 : 0.0);

            // 6. Outstanding Receivables (Customer Dues) & Payables (Supplier Dues)
            $receivables = $hasOpenItems
                ? (float) DB::table('account_open_items')->where('company_id', $companyId)->where('party_type', 'customer')->sum('open_amount')
                : 0.0;

            $payables = $hasOpenItems
                ? (float) DB::table('account_open_items')->where('company_id', $companyId)->where('party_type', 'supplier')->sum('open_amount')
                : 0.0;

            // 7. Last 6 Months Sales & Financial Trajectory for Visual Charts
            $monthlyTrend = [];
            for ($i = 5; $i >= 0; $i--) {
                $month = Carbon::now()->subMonths($i);
                $ym = $month->format('Y-m');
                $salesVal = $hasSales
                    ? (float) DB::table('sales')->where('company_id', $companyId)->whereNull('deleted_at')->where('created_at', 'like', "{$ym}%")->sum('grand_total')
                    : 0.0;
                $purchasesVal = $hasPurchases
                    ? (float) DB::table('purchases')->where('company_id', $companyId)->whereNull('deleted_at')->where('created_at', 'like', "{$ym}%")->sum('grand_total')
                    : 0.0;
                $expensesVal = $hasExpenses
                    ? (float) DB::table('expenses')->where('company_id', $companyId)->where('created_at', 'like', "{$ym}%")->sum('amount')
                    : 0.0;
                $monthProfit = round($salesVal - $purchasesVal - $expensesVal, 2);

                $monthlyTrend[] = [
                    'month' => $month->format('M'),
                    'year_month' => $ym,
                    'sales' => round($salesVal, 2),
                    'purchases' => round($purchasesVal, 2),
                    'expenses' => round($expensesVal, 2),
                    'profit' => $monthProfit,
                    'amount' => round($salesVal, 2), // backward compatibility
                ];
            }

            return [
                'company_id' => $companyId,
                'revenue' => round($netRevenue, 2),
                'gross_sales' => round($grossSales, 2),
                'sales_count' => $salesCount,
                'purchases' => round($purchases, 2),
                'purchases_count' => $purchasesCount,
                'cogs' => round($cogs, 2),
                'expenses' => round($expense, 2),
                'profit' => $profit,
                'margin_percent' => $marginPercent,
                'is_loss' => $isLoss,
                'receivables' => round($receivables, 2),
                'payables' => round($payables, 2),
                'monthly_trend' => $monthlyTrend,
            ];
        } catch (\Throwable $e) {
            return [
                'company_id' => $companyId,
                'revenue' => 0.0,
                'gross_sales' => 0.0,
                'sales_count' => 0,
                'purchases' => 0.0,
                'purchases_count' => 0,
                'cogs' => 0.0,
                'expenses' => 0.0,
                'profit' => 0.0,
                'margin_percent' => 0.0,
                'is_loss' => false,
                'receivables' => 0.0,
                'payables' => 0.0,
                'monthly_trend' => [],
            ];
        }
    }

    /**
     * Compute actionable product, seasonality, cost-cutting, and improvement intelligence for a company.
     */
    public function businessIntelligence(int $companyId, int $days = 30, ?int $branchId = null): array
    {
        $days = max(7, min($days, 90));
        $empty = [
            'summary' => [
                'window_days' => $days,
                'total_revenue' => 0.0,
                'total_expenses' => 0.0,
                'gross_margin_pct' => 0.0,
                'expense_ratio_pct' => 0.0,
                'dead_stock_value' => 0.0,
                'active_sku_count' => 0,
                'top_selling_period_label' => "Last {$days}d",
            ],
            'top_selling_products' => [],
            'slow_or_unsold_products' => [],
            'seasonal_products' => [],
            'cost_cutting_opportunities' => [],
            'improvement_actions' => [],
        ];

        try {
            $now = Carbon::now();
            $currStart = $now->copy()->subDays($days)->startOfDay();
            $prevStart = $now->copy()->subDays($days * 2)->startOfDay();
            $prevEnd = $currStart->copy()->subSecond();
            $yearStart = $now->copy()->subMonths(12)->startOfDay();

            $hasProducts = Schema::hasTable('products');
            $hasSales = Schema::hasTable('sales');
            $hasProductSales = Schema::hasTable('product_sales');
            $hasExpenses = Schema::hasTable('expenses');
            $hasExpCats = Schema::hasTable('expense_categories');

            $isMainBranch = false;
            $branchWhIds = [];
            if ($branchId !== null && $branchId > 0) {
                if (Schema::hasTable('company_branches')) {
                    $bRow = DB::table('company_branches')
                        ->where('id', $branchId)
                        ->where('company_id', $companyId)
                        ->first(['is_main', 'branch_type', 'code']);
                    if ($bRow) {
                        $isMainBranch = ((int) ($bRow->is_main ?? 0) === 1)
                            || strtoupper((string) ($bRow->branch_type ?? '')) === 'MAIN'
                            || strtoupper((string) ($bRow->code ?? '')) === 'MAIN';
                    }
                }
                if (Schema::hasTable('warehouses') && Schema::hasColumn('warehouses', 'branch_id')) {
                    $branchWhIds = DB::table('warehouses')
                        ->where('company_id', $companyId)
                        ->where('branch_id', $branchId)
                        ->pluck('id')
                        ->map(fn ($id) => (int) $id)
                        ->all();
                }
            }

            $hasProdBranch = $hasProducts && Schema::hasColumn('products', 'branch_id');
            $hasSaleBranch = $hasSales && Schema::hasColumn('sales', 'branch_id');
            $hasExpBranch = $hasExpenses && Schema::hasColumn('expenses', 'branch_id');
            $hasExpDeleted = $hasExpenses && Schema::hasColumn('expenses', 'deleted_at');

            $applySaleScope = function ($q) use ($branchId, $hasSaleBranch, $branchWhIds, $isMainBranch) {
                if ($branchId === null || $branchId <= 0) {
                    return;
                }
                $q->where(function ($sub) use ($branchId, $hasSaleBranch, $branchWhIds, $isMainBranch) {
                    if ($hasSaleBranch) {
                        $sub->where('sales.branch_id', $branchId);
                        if ($branchWhIds !== []) {
                            $sub->orWhere(fn ($s) => $s->whereNull('sales.branch_id')->whereIn('sales.warehouse_id', $branchWhIds));
                        } elseif ($isMainBranch) {
                            $sub->orWhereNull('sales.branch_id');
                        }
                    } elseif ($branchWhIds !== []) {
                        $sub->whereIn('sales.warehouse_id', $branchWhIds);
                    } elseif (!$isMainBranch) {
                        $sub->whereRaw('1 = 0');
                    }
                });
            };

            $applyExpScope = function ($q) use ($branchId, $hasExpBranch, $branchWhIds, $isMainBranch) {
                if ($branchId === null || $branchId <= 0) {
                    return;
                }
                $q->where(function ($sub) use ($branchId, $hasExpBranch, $branchWhIds, $isMainBranch) {
                    if ($hasExpBranch) {
                        $sub->where('expenses.branch_id', $branchId);
                        if ($branchWhIds !== []) {
                            $sub->orWhere(fn ($s) => $s->whereNull('expenses.branch_id')->whereIn('expenses.warehouse_id', $branchWhIds));
                        } elseif ($isMainBranch) {
                            $sub->orWhereNull('expenses.branch_id');
                        }
                    } elseif ($branchWhIds !== []) {
                        $sub->whereIn('expenses.warehouse_id', $branchWhIds);
                    } elseif (!$isMainBranch) {
                        $sub->whereRaw('1 = 0');
                    }
                });
            };

            // 1. Load company/branch active products catalog
            $products = collect();
            if ($hasProducts) {
                $pq = DB::table('products')->where('company_id', $companyId);
                if ($branchId !== null && $branchId > 0 && $hasProdBranch) {
                    $pq->where(function ($sub) use ($branchId, $isMainBranch) {
                        $sub->where('branch_id', $branchId);
                        if ($isMainBranch) {
                            $sub->orWhereNull('branch_id');
                        }
                    });
                }
                if (Schema::hasColumn('products', 'is_active')) {
                    $pq->where(function ($q) {
                        $q->where('is_active', 1)->orWhereNull('is_active');
                    });
                }
                $selectCols = ['id', 'name', 'code', 'price', 'cost', 'qty'];
                if (Schema::hasColumn('products', 'alert_quantity')) {
                    $selectCols[] = 'alert_quantity';
                }
                $products = $pq->select($selectCols)->get()->keyBy('id');
            }

            // 2. Pull 12-month product_sales line items for this company + branch (cross-DB SQLite/MySQL safe)
            $currStats = []; // product_id => ['qty' => f, 'rev' => f]
            $prevStats = []; // product_id => ['qty' => f, 'rev' => f]
            $allRecentStats = []; // fallback 180d if current window empty
            $monthlyBuckets = []; // product_id => ['Jan' => qty, ...]
            $lastSaleAt = []; // product_id => Carbon

            $lineRows = collect();
            if ($hasSales && $hasProductSales && $hasProducts) {
                $lineQ = DB::table('product_sales')
                    ->join('sales', 'product_sales.sale_id', '=', 'sales.id')
                    ->join('products', 'product_sales.product_id', '=', 'products.id')
                    ->where('sales.company_id', $companyId)
                    ->whereNull('sales.deleted_at')
                    ->where('sales.created_at', '>=', $yearStart->toDateTimeString());
                $applySaleScope($lineQ);
                $lineRows = $lineQ
                    ->select(
                        'product_sales.product_id',
                        'product_sales.qty',
                        'product_sales.total',
                        'products.name as product_name',
                        'products.code as product_code',
                        'products.price as product_price',
                        'products.cost as product_cost',
                        'products.qty as stock_qty',
                        'sales.created_at'
                    )
                    ->get();
            }

            foreach ($lineRows as $row) {
                $pid = (int) $row->product_id;
                $qty = (float) ($row->qty ?? 0);
                $rev = (float) ($row->total ?? 0);
                $dt = Carbon::parse($row->created_at);

                if (!isset($lastSaleAt[$pid]) || $dt->gt($lastSaleAt[$pid])) {
                    $lastSaleAt[$pid] = $dt;
                }

                $monthKey = $dt->format('M');
                $monthlyBuckets[$pid][$monthKey] = ($monthlyBuckets[$pid][$monthKey] ?? 0.0) + $qty;

                if ($dt->gte($currStart)) {
                    $currStats[$pid]['qty'] = ($currStats[$pid]['qty'] ?? 0.0) + $qty;
                    $currStats[$pid]['rev'] = ($currStats[$pid]['rev'] ?? 0.0) + $rev;
                } elseif ($dt->gte($prevStart) && $dt->lte($prevEnd)) {
                    $prevStats[$pid]['qty'] = ($prevStats[$pid]['qty'] ?? 0.0) + $qty;
                    $prevStats[$pid]['rev'] = ($prevStats[$pid]['rev'] ?? 0.0) + $rev;
                }

                if ($dt->gte($now->copy()->subDays(180))) {
                    $allRecentStats[$pid]['qty'] = ($allRecentStats[$pid]['qty'] ?? 0.0) + $qty;
                    $allRecentStats[$pid]['rev'] = ($allRecentStats[$pid]['rev'] ?? 0.0) + $rev;
                }
            }

            // Revenue & COGS totals for window
            $windowRevenue = 0.0;
            if ($hasSales) {
                $revQ = DB::table('sales')
                    ->where('company_id', $companyId)
                    ->whereNull('deleted_at')
                    ->where('created_at', '>=', $currStart->toDateTimeString());
                $applySaleScope($revQ);
                $windowRevenue = (float) $revQ->sum('grand_total');
            }
            if ($windowRevenue <= 0 && !empty($currStats)) {
                $windowRevenue = array_sum(array_column($currStats, 'rev'));
            }

            // Choose top-selling source window (prefer last N days, fallback to 180d if empty)
            $useFallbackWindow = empty($currStats) && !empty($allRecentStats);
            $activeSalesMap = $useFallbackWindow ? $allRecentStats : $currStats;
            $topSellingPeriodLabel = $useFallbackWindow ? 'Last 180d' : "Last {$days}d";
            $activeTotalRev = max(0.0, array_sum(array_column($activeSalesMap, 'rev')));

            $topSelling = [];
            $lowMarginHighRev = [];
            $totalWindowCogs = 0.0;

            foreach ($activeSalesMap as $pid => $stat) {
                $prod = $products->get($pid);
                if (!$prod) {
                    continue;
                }
                $qtySold = round((float) $stat['qty'], 2);
                $rev = round((float) $stat['rev'], 2);
                if ($qtySold <= 0 && $rev <= 0) {
                    continue;
                }
                $unitCost = (float) ($prod->cost ?? 0);
                $unitPrice = (float) ($prod->price ?? 0);
                $cogs = $unitCost * $qtySold;
                if (isset($currStats[$pid])) {
                    $totalWindowCogs += $unitCost * (float) $currStats[$pid]['qty'];
                }
                $marginPct = $rev > 0 ? round((($rev - $cogs) / $rev) * 100, 1) : 0.0;
                $sharePct = $activeTotalRev > 0 ? round(($rev / $activeTotalRev) * 100, 1) : 0.0;
                $stockQty = round((float) ($prod->qty ?? 0), 2);
                $alertQty = round((float) ($prod->alert_quantity ?? 5), 2);

                $item = [
                    'product_id' => (int) $pid,
                    'name' => (string) $prod->name,
                    'code' => (string) ($prod->code ?? ''),
                    'qty_sold' => $qtySold,
                    'revenue' => $rev,
                    'unit_price' => round($unitPrice, 2),
                    'unit_cost' => round($unitCost, 2),
                    'stock_qty' => $stockQty,
                    'alert_quantity' => $alertQty,
                    'margin_pct' => $marginPct,
                    'revenue_share_pct' => $sharePct,
                ];
                $topSelling[] = $item;
                if ($unitCost > 0 && $marginPct < 15.0 && $rev > 0) {
                    $lowMarginHighRev[] = $item;
                }
            }

            usort($topSelling, function ($a, $b) {
                if ($b['revenue'] === $a['revenue']) {
                    return $b['qty_sold'] <=> $a['qty_sold'];
                }
                return $b['revenue'] <=> $a['revenue'];
            });
            $topSellingTop = array_slice($topSelling, 0, 6);

            // 3. Slow or Unsold Products ("Not Selling")
            $slowOrUnsold = [];
            $deadStockValue = 0.0;
            foreach ($products as $pid => $prod) {
                $qtySoldWindow = (float) ($currStats[$pid]['qty'] ?? 0.0);
                $stockQty = round((float) ($prod->qty ?? 0), 2);
                $unitCost = (float) ($prod->cost ?? 0);
                $unitPrice = (float) ($prod->price ?? 0);
                $lockedValue = round(max(0.0, $stockQty) * max(0.0, $unitCost > 0 ? $unitCost : $unitPrice * 0.6), 2);

                if ($qtySoldWindow <= 1.0) {
                    if ($qtySoldWindow == 0.0 && $stockQty > 0) {
                        $deadStockValue += $lockedValue;
                    }
                    $daysSince = isset($lastSaleAt[$pid]) ? (int) $lastSaleAt[$pid]->diffInDays($now) : null;
                    $slowOrUnsold[] = [
                        'product_id' => (int) $pid,
                        'name' => (string) $prod->name,
                        'code' => (string) ($prod->code ?? ''),
                        'stock_qty' => $stockQty,
                        'qty_sold' => round($qtySoldWindow, 2),
                        'unit_price' => round($unitPrice, 2),
                        'unit_cost' => round($unitCost, 2),
                        'locked_value' => $lockedValue,
                        'days_since_last_sale' => $daysSince,
                        'status' => $qtySoldWindow == 0.0 ? 'Zero Sales' : 'Slow Mover',
                    ];
                }
            }
            usort($slowOrUnsold, function ($a, $b) {
                if ($a['qty_sold'] !== $b['qty_sold']) {
                    return $a['qty_sold'] <=> $b['qty_sold'];
                }
                return $b['locked_value'] <=> $a['locked_value'];
            });
            $slowOrUnsoldTop = array_slice($slowOrUnsold, 0, 6);

            // 4. Seasonal & Demand-Spike Products
            $seasonal = [];
            $allPidsForSeason = array_unique(array_merge(array_keys($currStats), array_keys($prevStats), array_keys($monthlyBuckets)));
            foreach ($allPidsForSeason as $pid) {
                $prod = $products->get($pid);
                if (!$prod) {
                    continue;
                }
                $cQty = round((float) ($currStats[$pid]['qty'] ?? 0.0), 2);
                $pQty = round((float) ($prevStats[$pid]['qty'] ?? 0.0), 2);
                if ($cQty == 0.0 && $pQty == 0.0 && empty($monthlyBuckets[$pid])) {
                    continue;
                }

                if ($pQty > 0) {
                    $trendPct = round((($cQty - $pQty) / $pQty) * 100, 1);
                } elseif ($cQty > 0) {
                    $trendPct = 100.0;
                } else {
                    $trendPct = 0.0;
                }

                $months = $monthlyBuckets[$pid] ?? [];
                $peakMonth = !empty($months) ? (string) array_key_first($months) : $now->format('M');
                $peakQty = 0.0;
                $total12mQty = array_sum($months);
                foreach ($months as $mName => $mQty) {
                    if ($mQty >= $peakQty) {
                        $peakQty = $mQty;
                        $peakMonth = (string) $mName;
                    }
                }
                $peakConcentration = $total12mQty > 0 ? ($peakQty / $total12mQty) : 0.0;

                if ($trendPct >= 25.0) {
                    $seasonTag = 'Surging Demand';
                    $direction = 'up';
                } elseif ($trendPct <= -25.0) {
                    $seasonTag = 'Off-Peak Dip';
                    $direction = 'down';
                } elseif ($peakConcentration >= 0.45 && count($months) >= 2) {
                    $seasonTag = "Peak in {$peakMonth}";
                    $direction = 'seasonal';
                } else {
                    $seasonTag = 'Steady';
                    $direction = 'flat';
                }

                $seasonal[] = [
                    'product_id' => (int) $pid,
                    'name' => (string) $prod->name,
                    'current_qty' => $cQty,
                    'prior_qty' => $pQty,
                    'trend_pct' => $trendPct,
                    'peak_month' => $peakMonth,
                    'season_tag' => $seasonTag,
                    'direction' => $direction,
                    'months_active' => count($months),
                ];
            }
            usort($seasonal, function ($a, $b) {
                $scoreA = abs($a['trend_pct']) + ($a['direction'] === 'seasonal' ? 30 : 0);
                $scoreB = abs($b['trend_pct']) + ($b['direction'] === 'seasonal' ? 30 : 0);
                return $scoreB <=> $scoreA;
            });
            $seasonalTop = array_slice($seasonal, 0, 6);

            // 5. Cost-Cutting Opportunities
            $currExpensesTotal = 0.0;
            $prevExpensesTotal = 0.0;
            $costCandidates = [];

            if ($hasExpenses) {
                $currExpQ = DB::table('expenses')
                    ->where('expenses.company_id', $companyId)
                    ->when($hasExpDeleted, fn ($q) => $q->whereNull('expenses.deleted_at'))
                    ->where('expenses.created_at', '>=', $currStart->toDateTimeString())
                    ->when($hasExpCats, fn ($q) => $q->leftJoin('expense_categories', 'expenses.expense_category_id', '=', 'expense_categories.id'));
                $applyExpScope($currExpQ);
                $currExpRows = $currExpQ
                    ->select(
                        DB::raw($hasExpCats ? "COALESCE(expense_categories.name, 'General Expense') as cat_name" : "'General Expense' as cat_name"),
                        DB::raw('SUM(expenses.amount) as total_amt'),
                        DB::raw('COUNT(*) as entry_count')
                    )
                    ->groupBy('cat_name')
                    ->orderByDesc('total_amt')
                    ->get();

                $prevExpQ = DB::table('expenses')
                    ->where('expenses.company_id', $companyId)
                    ->when($hasExpDeleted, fn ($q) => $q->whereNull('expenses.deleted_at'))
                    ->whereBetween('expenses.created_at', [$prevStart->toDateTimeString(), $prevEnd->toDateTimeString()])
                    ->when($hasExpCats, fn ($q) => $q->leftJoin('expense_categories', 'expenses.expense_category_id', '=', 'expense_categories.id'));
                $applyExpScope($prevExpQ);
                $prevExpByCat = $prevExpQ
                    ->select(
                        DB::raw($hasExpCats ? "COALESCE(expense_categories.name, 'General Expense') as cat_name" : "'General Expense' as cat_name"),
                        DB::raw('SUM(expenses.amount) as total_amt')
                    )
                    ->groupBy('cat_name')
                    ->pluck('total_amt', 'cat_name');

                foreach ($currExpRows as $row) {
                    $currExpensesTotal += (float) $row->total_amt;
                }
                foreach ($prevExpByCat as $amt) {
                    $prevExpensesTotal += (float) $amt;
                }

                foreach ($currExpRows->take(4) as $row) {
                    $amt = round((float) $row->total_amt, 2);
                    $prevAmt = round((float) ($prevExpByCat[$row->cat_name] ?? 0.0), 2);
                    $sharePct = $currExpensesTotal > 0 ? round(($amt / $currExpensesTotal) * 100, 1) : 0.0;
                    $momChange = $prevAmt > 0 ? round((($amt - $prevAmt) / $prevAmt) * 100, 1) : ($amt > 0 ? 100.0 : 0.0);
                    $severity = ($sharePct >= 35.0 || $momChange >= 20.0) ? 'high' : 'medium';

                    $advice = $momChange >= 15.0
                        ? "Up {$momChange}% vs prior {$days}d. Audit bills & cap per-entry spend."
                        : "Accounts for {$sharePct}% of total expenses. Negotiate vendor rate or set monthly budget.";

                    $costCandidates[] = [
                        'title' => (string) $row->cat_name,
                        'category' => 'expense_category',
                        'amount' => $amt,
                        'prior_amount' => $prevAmt,
                        'mom_change_pct' => $momChange,
                        'share_pct' => $sharePct,
                        'severity' => $severity,
                        'advice' => $advice,
                    ];
                }
            }

            $companyIndustry = Schema::hasTable('companies')
                ? strtolower((string) DB::table('companies')->where('id', $companyId)->value('industry'))
                : '';
            if ($companyIndustry === 'bulk_water' && Schema::hasTable('water_tanker_trips')) {
                $hasTripBranch = Schema::hasColumn('water_tanker_trips', 'branch_id');
                $dieselSpend = round((float) DB::table('water_tanker_trips')
                    ->when($branchId !== null && $branchId > 0 && $hasTripBranch, fn ($q) => $q->where(fn ($sub) => $isMainBranch ? $sub->where('branch_id', $branchId)->orWhereNull('branch_id') : $sub->where('branch_id', $branchId)))
                    ->where('created_at', '>=', $currStart->toDateTimeString())
                    ->sum('diesel_expense'), 2);
                if ($dieselSpend > 0) {
                    $costCandidates[] = [
                        'title' => 'Fleet Diesel & Fuel',
                        'category' => 'fuel',
                        'amount' => $dieselSpend,
                        'prior_amount' => 0.0,
                        'mom_change_pct' => 0.0,
                        'share_pct' => $windowRevenue > 0 ? round(($dieselSpend / $windowRevenue) * 100, 1) : 0.0,
                        'severity' => $windowRevenue > 0 && ($dieselSpend / $windowRevenue) > 0.2 ? 'high' : 'medium',
                        'advice' => 'Compare km/L across trucks and batch nearby tanker dispatches to cut empty return runs.',
                    ];
                }
            }

            if (!empty($lowMarginHighRev)) {
                $worst = $lowMarginHighRev[0];
                $costCandidates[] = [
                    'title' => "Thin Margin: {$worst['name']}",
                    'category' => 'cogs',
                    'amount' => $worst['revenue'],
                    'prior_amount' => 0.0,
                    'mom_change_pct' => 0.0,
                    'share_pct' => $worst['margin_pct'],
                    'severity' => $worst['margin_pct'] < 8.0 ? 'high' : 'medium',
                    'advice' => "Margin is only {$worst['margin_pct']}%. Renegotiate purchase cost or raise selling rate slightly.",
                ];
            }

            // 6. Prioritized "Where to Improve" Actions
            $improvements = [];

            // A. Low-stock alert on bestsellers
            foreach ($topSellingTop as $topItem) {
                if ($topItem['stock_qty'] <= max(5.0, $topItem['alert_quantity'])) {
                    $improvements[] = [
                        'title' => "Restock Best-Seller: {$topItem['name']}",
                        'impact_area' => 'Prevent Stockout',
                        'priority' => 'high',
                        'metric' => "{$topItem['stock_qty']} left • {$topItem['qty_sold']} sold",
                        'action' => 'Reorder immediately so top-earning SKU does not go out of stock.',
                    ];
                    if (count($improvements) >= 2) {
                        break;
                    }
                }
            }

            // B. Dead-stock cash release
            if ($deadStockValue > 0 && !empty($slowOrUnsoldTop)) {
                $names = implode(', ', array_map(fn ($i) => $i['name'], array_slice($slowOrUnsoldTop, 0, 2)));
                $improvements[] = [
                    'title' => 'Clear Unsold Inventory',
                    'impact_area' => 'Free Working Capital',
                    'priority' => $deadStockValue >= 5000 ? 'high' : 'medium',
                    'metric' => 'Rs ' . number_format($deadStockValue, 0) . ' tied up',
                    'action' => "Run combo/discount offers on {$names} to convert stagnant stock into cash.",
                ];
            }

            // C. Overdue / high Receivables collection
            if ($hasSales) {
                $arQ = DB::table('sales')
                    ->where('company_id', $companyId)
                    ->whereNull('deleted_at');
                $applySaleScope($arQ);
                $arTotal = (float) $arQ
                    ->selectRaw('COALESCE(SUM(CASE WHEN grand_total > COALESCE(paid_amount, 0) THEN grand_total - COALESCE(paid_amount, 0) ELSE 0 END), 0) as due')
                    ->value('due');
                if ($arTotal > 0) {
                    $improvements[] = [
                        'title' => 'Collect Pending Credit Dues',
                        'impact_area' => 'Boost Cash Flow',
                        'priority' => ($windowRevenue > 0 && $arTotal > $windowRevenue * 0.25) ? 'high' : 'medium',
                        'metric' => 'Rs ' . number_format($arTotal, 0) . ' receivable',
                        'action' => 'Follow up on oldest unpaid bills before extending further credit.',
                    ];
                }
            }

            // D. Seasonal demand push
            foreach ($seasonalTop as $sItem) {
                if ($sItem['direction'] === 'up') {
                    $improvements[] = [
                        'title' => "Scale Surging Item: {$sItem['name']}",
                        'impact_area' => 'Revenue Growth',
                        'priority' => 'medium',
                        'metric' => "+{$sItem['trend_pct']}% vs prior {$days}d",
                        'action' => 'Feature on counter display and keep extra safety stock during peak demand.',
                    ];
                    break;
                }
            }

            // E. Expense ratio warning
            $expenseRatioPct = $windowRevenue > 0
                ? round(($currExpensesTotal / $windowRevenue) * 100, 1)
                : ($currExpensesTotal > 0 ? 100.0 : 0.0);
            if ($expenseRatioPct > 35.0 && !empty($costCandidates)) {
                $topCost = $costCandidates[0];
                $improvements[] = [
                    'title' => "Trim {$topCost['title']} Spend",
                    'impact_area' => 'Cost Control',
                    'priority' => 'high',
                    'metric' => "{$expenseRatioPct}% expense-to-sales",
                    'action' => $topCost['advice'],
                ];
            }

            $grossMarginPct = $windowRevenue > 0
                ? round((($windowRevenue - $totalWindowCogs) / $windowRevenue) * 100, 1)
                : 0.0;

            return [
                'summary' => [
                    'window_days' => $days,
                    'total_revenue' => round($windowRevenue, 2),
                    'total_expenses' => round($currExpensesTotal, 2),
                    'gross_margin_pct' => $grossMarginPct,
                    'expense_ratio_pct' => $expenseRatioPct,
                    'dead_stock_value' => round($deadStockValue, 2),
                    'active_sku_count' => $products->count(),
                    'top_selling_period_label' => $topSellingPeriodLabel,
                ],
                'top_selling_products' => $topSellingTop,
                'slow_or_unsold_products' => $slowOrUnsoldTop,
                'seasonal_products' => $seasonalTop,
                'cost_cutting_opportunities' => array_slice($costCandidates, 0, 5),
                'improvement_actions' => array_slice($improvements, 0, 5),
            ];
        } catch (\Throwable $e) {
            return $empty;
        }
    }

    /**
     * Compute directory-wide consolidated insights for groups and companies.
     *
     * @param array $directory
     * @return array
     */
    public function directoryInsights(array $directory): array
    {
        $companyInsights = [];
        $groupRollups = [];

        // 1. Process all groups and their member companies
        foreach ($directory['groups'] ?? [] as $group) {
            $groupId = $group['id'];
            $companies = $group['companies'] ?? [];
            $groupCompanyIds = array_column($companies, 'id');

            $groupRevenue = 0.0;
            $groupGrossSales = 0.0;
            $groupPurchases = 0.0;
            $groupExpenses = 0.0;
            $groupCogs = 0.0;
            $groupProfit = 0.0;
            $groupReceivables = 0.0;
            $groupPayables = 0.0;
            $groupSalesCount = 0;
            $groupPurchasesCount = 0;

            $lossCompanies = [];
            $profitableCompanies = [];
            $companyBreakdowns = [];

            foreach ($companies as $comp) {
                $cId = $comp['id'];
                $insight = $this->companyInsight($cId);
                $insight['name'] = $comp['name'];
                $insight['code'] = $comp['code'];
                $insight['industry'] = $comp['industry'] ?? 'general_trading';

                $companyInsights[$cId] = $insight;
                $companyBreakdowns[$cId] = $insight;

                $groupRevenue += $insight['revenue'];
                $groupGrossSales += $insight['gross_sales'];
                $groupPurchases += $insight['purchases'];
                $groupExpenses += $insight['expenses'];
                $groupCogs += $insight['cogs'];
                $groupProfit += $insight['profit'];
                $groupReceivables += $insight['receivables'];
                $groupPayables += $insight['payables'];
                $groupSalesCount += $insight['sales_count'];
                $groupPurchasesCount += $insight['purchases_count'];

                if ($insight['is_loss']) {
                    $lossCompanies[] = [
                        'id' => $cId,
                        'name' => $comp['name'],
                        'code' => $comp['code'],
                        'loss' => abs($insight['profit']),
                        'margin_percent' => $insight['margin_percent'],
                    ];
                } else {
                    $profitableCompanies[] = [
                        'id' => $cId,
                        'name' => $comp['name'],
                        'code' => $comp['code'],
                        'profit' => $insight['profit'],
                        'margin_percent' => $insight['margin_percent'],
                    ];
                }
            }

            $groupMarginPercent = $groupRevenue > 0
                ? round(($groupProfit / $groupRevenue) * 100, 1)
                : ($groupProfit < 0 ? -100.0 : 0.0);

            // Compute monthly trend combined for the group (Sales, Purchases, Expenses, Profit)
            $groupMonthlyTrend = [];
            for ($i = 5; $i >= 0; $i--) {
                $month = Carbon::now()->subMonths($i);
                $ym = $month->format('Y-m');
                $monthSales = 0.0;
                $monthPurchases = 0.0;
                $monthExpenses = 0.0;
                $monthProfit = 0.0;
                foreach ($groupCompanyIds as $cid) {
                    if (isset($companyInsights[$cid])) {
                        foreach ($companyInsights[$cid]['monthly_trend'] as $mt) {
                            if ($mt['year_month'] === $ym) {
                                $monthSales += $mt['sales'] ?? $mt['amount'] ?? 0.0;
                                $monthPurchases += $mt['purchases'] ?? 0.0;
                                $monthExpenses += $mt['expenses'] ?? 0.0;
                                $monthProfit += $mt['profit'] ?? 0.0;
                            }
                        }
                    }
                }
                $groupMonthlyTrend[] = [
                    'month' => $month->format('M'),
                    'year_month' => $ym,
                    'sales' => round($monthSales, 2),
                    'purchases' => round($monthPurchases, 2),
                    'expenses' => round($monthExpenses, 2),
                    'profit' => round($monthProfit, 2),
                    'amount' => round($monthSales, 2),
                ];
            }

            $groupRollups[$groupId] = [
                'group_id' => $groupId,
                'name' => $group['name'],
                'code' => $group['code'],
                'company_count' => count($companies),
                'total_revenue' => round($groupRevenue, 2),
                'total_gross_sales' => round($groupGrossSales, 2),
                'total_purchases' => round($groupPurchases, 2),
                'total_expenses' => round($groupExpenses, 2),
                'total_cogs' => round($groupCogs, 2),
                'net_profit' => round($groupProfit, 2),
                'margin_percent' => $groupMarginPercent,
                'is_loss' => $groupProfit < 0,
                'total_receivables' => round($groupReceivables, 2),
                'total_payables' => round($groupPayables, 2),
                'total_sales_count' => $groupSalesCount,
                'total_purchases_count' => $groupPurchasesCount,
                'loss_count' => count($lossCompanies),
                'loss_companies' => $lossCompanies,
                'profitable_count' => count($profitableCompanies),
                'profitable_companies' => $profitableCompanies,
                'company_breakdowns' => $companyBreakdowns,
                'monthly_trend' => $groupMonthlyTrend,
            ];
        }

        // 2. Process ungrouped companies
        foreach ($directory['ungrouped'] ?? [] as $comp) {
            $cId = $comp['id'];
            $insight = $this->companyInsight($cId);
            $insight['name'] = $comp['name'];
            $insight['code'] = $comp['code'];
            $insight['industry'] = $comp['industry'] ?? 'general_trading';
            $companyInsights[$cId] = $insight;
        }

        return [
            'companies' => $companyInsights,
            'groups' => $groupRollups,
        ];
    }
}
