import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/domain/auth_models.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/ui/adaptive_layout.dart';
import '../../../core/ui/amount_text.dart';
import '../../../core/ui/empty_state.dart';
import '../../../core/ui/error_state.dart';
import '../../../core/ui/ledger_transactions_section.dart';

class AccountingBooksScreen extends ConsumerStatefulWidget {
  const AccountingBooksScreen({super.key});

  @override
  ConsumerState<AccountingBooksScreen> createState() => _AccountingBooksScreenState();
}

class _AccountingBooksScreenState extends ConsumerState<AccountingBooksScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  int _selectedBook = 0; // 0: Cash Book (1010), 1: Bank Book (1020)
  bool _isLoading = true;
  String? _errorMessage;
  Map<String, dynamic>? _financials;

  @override
  void initState() {
    super.initState();
    _fetchFinancials();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchFinancials() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final client = ref.read(apiClientProvider);
    final result = await client.get(
      ApiEndpoints.financials,
      fromJson: (data) => data as Map<String, dynamic>,
    );

    if (!mounted) return;

    if (result.isSuccess) {
      final rawData = result.dataOrNull ?? <String, dynamic>{};
      final liveData = rawData['data'] is Map<String, dynamic>
          ? rawData['data'] as Map<String, dynamic>
          : (rawData['data'] is Map ? Map<String, dynamic>.from(rawData['data'] as Map) : rawData);
      setState(() {
        _financials = liveData;
        _isLoading = false;
      });
    } else {
      setState(() {
        _isLoading = false;
        _errorMessage = result.failureOrNull?.message ?? 'Failed to load ledger books';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authNotifierProvider, (previous, next) {
      if (previous?.activeCompany?.id != next.activeCompany?.id ||
          previous?.activeBranch?.id != next.activeBranch?.id ||
          previous?.activeFinancialYear?.id != next.activeFinancialYear?.id) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _fetchFinancials();
        });
      }
    });
    final skin = RippleSkin.of(context);
    final cashBalance = _financials?['cash_balance'] as num? ??
        _financials?['cash_in_hand_1010'] as num? ?? 0;
    final bankBalance = _financials?['bank_balance'] as num? ??
        _financials?['bank_account_1020'] as num? ?? 0;
    final receivables = _financials?['receivables'] as num? ?? 0;
    final payables = _financials?['payables'] as num? ?? 0;

    final allTx = (_financials?['recent_transactions'] as List<dynamic>?) ?? [];
    final currentBookType = _selectedBook == 0 ? 'cash' : 'bank';
    final query = _searchCtrl.text.trim().toLowerCase();
    final filteredTx = allTx.where((t) {
      if (t is! Map) return false;
      final type = (t['account_type'] ?? 'cash').toString().toLowerCase();
      if (type != currentBookType) return false;
      if (query.isEmpty) return true;
      final title = (t['title'] ?? '').toString().toLowerCase();
      final date = (t['date'] ?? '').toString().toLowerCase();
      return title.contains(query) || date.contains(query);
    }).toList();

    return Scaffold(
      backgroundColor: skin.canvas,
      appBar: AppBar(
        title: const Text('Accounting & Cash Books'),
        actions: [
          IconButton(
            tooltip: 'Refresh Books',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _fetchFinancials,
          ),
        ],
      ),
      body: AdaptivePageConstraint(
        maxWidth: 1120,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: skin.surface,
                border: Border(bottom: BorderSide(color: skin.hairline, width: 1)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: 0, label: Text('Cash Book (1010)')),
                        ButtonSegment(value: 1, label: Text('Bank Book (1020)')),
                      ],
                      selected: {_selectedBook},
                      onSelectionChanged: (selected) {
                        setState(() => _selectedBook = selected.first);
                      },
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: LayoutBuilder(
                builder: (ctx, constraints) {
                  final heroCard = Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: skin.surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: skin.hairline),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _selectedBook == 0
                                  ? 'Current Cash in Hand (1010)'
                                  : 'Current Bank Balance (1020)',
                              style: AppTypography.caption.copyWith(color: skin.muted),
                            ),
                            const SizedBox(height: 6),
                            AmountText(
                              amount: _selectedBook == 0 ? cashBalance : bankBalance,
                              style: AppTypography.numberDisplay.copyWith(
                                color: skin.primary,
                                fontSize: 26,
                              ),
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: skin.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(
                            _selectedBook == 0 ? Icons.payments_rounded : Icons.account_balance_rounded,
                            size: 28,
                            color: skin.primary,
                          ),
                        ),
                      ],
                    ),
                  );

                  final sideSummary = Row(
                    children: [
                      Expanded(
                        child: _LedgerMiniCard(
                          label: 'Receivables (AR)',
                          amount: receivables,
                          color: AppColors.success,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _LedgerMiniCard(
                          label: 'Payables (AP)',
                          amount: payables,
                          color: AppColors.warning,
                        ),
                      ),
                    ],
                  );

                  if (constraints.maxWidth >= 760) {
                    return Column(
                      children: [
                        Row(
                          children: [
                            Expanded(flex: 3, child: heroCard),
                            const SizedBox(width: 12),
                            Expanded(flex: 2, child: sideSummary),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _searchCtrl,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            hintText: 'Filter ledger entries by memo or date...',
                            prefixIcon: Icon(Icons.search_rounded, color: skin.primary),
                          ),
                        ),
                      ],
                    );
                  }

                  return Column(
                    children: [
                      heroCard,
                      const SizedBox(height: 10),
                      sideSummary,
                      const SizedBox(height: 10),
                      TextField(
                        controller: _searchCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: 'Filter ledger entries...',
                          prefixIcon: Icon(Icons.search_rounded, color: skin.primary),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _errorMessage != null
                      ? ErrorState(message: _errorMessage ?? 'An error occurred', onRetry: _fetchFinancials)
                      : filteredTx.isEmpty
                          ? EmptyState(
                              title: 'No Postings',
                              message: 'No ${_selectedBook == 0 ? "cash" : "bank"} transactions recorded yet for this company.',
                              icon: Icons.receipt_long_outlined,
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                              itemCount: filteredTx.length + 1,
                              itemBuilder: (ctx, idx) {
                                if (idx == 0) {
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: Text(
                                      'Recent Journal Postings',
                                      style: AppTypography.section.copyWith(fontSize: 16, color: skin.ink),
                                    ),
                                  );
                                }
                                final tx = filteredTx[idx - 1] as Map;
                                final title = tx['title']?.toString() ?? 'Journal Posting';
                                final amount = num.tryParse(tx['amount']?.toString() ?? '0') ?? 0;
                                final isCredit = tx['is_credit'] == true || tx['is_credit'] == 1;
                                final dateStr = tx['date']?.toString() ?? '';
                                final formattedAmount = '${isCredit ? "+" : "-"}${AmountText.format(amount)}';
                                return _buildLedgerRow(
                                  title,
                                  formattedAmount,
                                  isCredit,
                                  dateStr,
                                  skin,
                                  onTap: () => showJournalPostingDetailSheet(context, tx),
                                );
                              },
                            ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLedgerRow(
    String title,
    String amountStr,
    bool isCredit,
    String dateStr,
    RippleSkin skin, {
    VoidCallback? onTap,
  }) {
    final badgeCol = isCredit ? AppColors.success : AppColors.danger;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: skin.hairline),
      ),
      child: ListTile(
        onTap: onTap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        leading: CircleAvatar(
          backgroundColor: badgeCol.withValues(alpha: 0.12),
          child: Icon(
            isCredit ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
            size: 18,
            color: badgeCol,
          ),
        ),
        title: Text(title, style: AppTypography.label.copyWith(color: skin.ink)),
        subtitle: Text(dateStr, style: AppTypography.caption.copyWith(color: skin.muted)),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              amountStr,
              style: AppTypography.numberInline.copyWith(fontSize: 15, fontWeight: FontWeight.w800, color: badgeCol),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 16, color: skin.muted),
          ],
        ),
      ),
    );
  }
}

class _LedgerMiniCard extends StatelessWidget {
  final String label;
  final num amount;
  final Color color;

  const _LedgerMiniCard({
    required this.label,
    required this.amount,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final skin = RippleSkin.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: skin.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: skin.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTypography.caption.copyWith(color: skin.muted, fontSize: 11)),
          const SizedBox(height: 6),
          AmountText(
            amount: amount,
            color: color,
            style: AppTypography.numberInline.copyWith(fontSize: 15.5, fontWeight: FontWeight.w800, color: color),
          ),
        ],
      ),
    );
  }
}
