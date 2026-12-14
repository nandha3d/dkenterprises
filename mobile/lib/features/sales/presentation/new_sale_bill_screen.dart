import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers.dart';
import '../../auth/domain/auth_models.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/ui/amount_text.dart';

class _SaleLineItem {
  int? productId;
  String itemName;
  final TextEditingController qtyController;
  final TextEditingController priceController;

  _SaleLineItem({
    this.productId,
    required this.itemName,
    double qty = 1,
    double unitPrice = 0,
  })  : qtyController = TextEditingController(
          text: (qty - qty.roundToDouble()).abs() < 0.001
              ? qty.round().toString()
              : qty.toStringAsFixed(2),
        ),
        priceController = TextEditingController(
          text: unitPrice > 0 ? unitPrice.toStringAsFixed(2) : '',
        );

  double get qty => (double.tryParse(qtyController.text.trim()) ?? 0.0).clamp(0.0, 999999.0);
  double get unitPrice => (double.tryParse(priceController.text.trim()) ?? 0.0).clamp(0.0, 9999999.0);
  double get lineTotal => double.parse((qty * unitPrice).toStringAsFixed(2));

  void setQty(double nextQty) {
    final safe = nextQty < 1 ? 1.0 : nextQty;
    qtyController.text = (safe - safe.roundToDouble()).abs() < 0.001
        ? safe.round().toString()
        : safe.toStringAsFixed(2);
  }

  void setPrice(double nextPrice) {
    priceController.text = nextPrice > 0 ? nextPrice.toStringAsFixed(2) : '';
  }

  void dispose() {
    qtyController.dispose();
    priceController.dispose();
  }
}

class NewSaleBillScreen extends ConsumerStatefulWidget {
  const NewSaleBillScreen({super.key});

  @override
  ConsumerState<NewSaleBillScreen> createState() => _NewSaleBillScreenState();
}

class _NewSaleBillScreenState extends ConsumerState<NewSaleBillScreen> {
  final _customerController = TextEditingController(text: 'Walk-in Retail Customer');
  String _paymentMode = 'Cash'; // Cash, UPI, Credit
  List<Map<String, dynamic>> _customers = [];
  int? _selectedCustomerId;
  List<Map<String, dynamic>> _products = [];
  final List<_SaleLineItem> _lines = [];
  bool _isLoadingProducts = true;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _lines.add(
      _SaleLineItem(
        itemName: 'Standard Commercial Item',
        qty: 1,
        unitPrice: 35.0,
      ),
    );
    _fetchProducts();
    _fetchCustomers();
  }

  Future<void> _fetchCustomers() async {
    final client = ref.read(apiClientProvider);
    final res = await client.get(
      ApiEndpoints.customers,
      fromJson: (data) {
        final list = data is Map && data['data'] is List
            ? data['data'] as List
            : (data is List ? data : []);
        return list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      },
    );
    if (!mounted) return;
    if (res.isSuccess && (res.dataOrNull?.isNotEmpty ?? false)) {
      setState(() {
        _customers = res.dataOrNull ?? [];
        if (_selectedCustomerId == null && _customers.isNotEmpty) {
          final first = _customers.first;
          _selectedCustomerId = int.tryParse((first['id'] ?? '').toString());
          final name = first['name']?.toString() ?? '';
          if (name.isNotEmpty) {
            _customerController.text = name;
          }
        }
      });
    }
  }

  Future<void> _fetchProducts() async {
    final client = ref.read(apiClientProvider);
    final res = await client.get(
      ApiEndpoints.products,
      fromJson: (data) {
        final list = data is Map && data['data'] is List
            ? data['data'] as List
            : (data is List ? data : []);
        return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      },
    );
    if (!mounted) return;
    setState(() {
      _isLoadingProducts = false;
      if (res.isSuccess && (res.dataOrNull?.isNotEmpty ?? false)) {
        _products = res.dataOrNull ?? [];
        if (_lines.length == 1 && _lines.first.productId == null) {
          final first = _products.first;
          final catalogPrice = (first['price'] as num?)?.toDouble() ?? 0.0;
          _lines.first.productId = first['id'] as int?;
          _lines.first.itemName = first['name']?.toString() ?? 'Standard Product';
          _lines.first.setPrice(catalogPrice);
        }
      }
    });
  }

  @override
  void dispose() {
    _customerController.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  double get _totalQty => _lines.fold<double>(0.0, (sum, l) => sum + l.qty);
  double get _totalAmount =>
      double.parse(_lines.fold<double>(0.0, (sum, l) => sum + l.lineTotal).toStringAsFixed(2));

  void _addProductLine([Map<String, dynamic>? presetProduct]) {
    setState(() {
      if (presetProduct != null) {
        final id = presetProduct['id'] as int?;
        final existingIdx = id != null ? _lines.indexWhere((l) => l.productId == id) : -1;
        if (existingIdx >= 0) {
          _lines[existingIdx].setQty(_lines[existingIdx].qty + 1);
          return;
        }
        _lines.add(
          _SaleLineItem(
            productId: id,
            itemName: presetProduct['name']?.toString() ?? 'Product',
            qty: 1,
            unitPrice: (presetProduct['price'] as num?)?.toDouble() ?? 0.0,
          ),
        );
        return;
      }

      if (_products.isNotEmpty) {
        final nextProd = _products.firstWhere(
          (p) => !_lines.any((l) => l.productId == p['id']),
          orElse: () => _products.first,
        );
        _lines.add(
          _SaleLineItem(
            productId: nextProd['id'] as int?,
            itemName: nextProd['name']?.toString() ?? 'Product',
            qty: 1,
            unitPrice: (nextProd['price'] as num?)?.toDouble() ?? 0.0,
          ),
        );
      } else {
        _lines.add(
          _SaleLineItem(
            itemName: 'Item ${_lines.length + 1}',
            qty: 1,
            unitPrice: 0.0,
          ),
        );
      }
    });
  }

  void _removeLine(int index) {
    if (_lines.length <= 1) return;
    setState(() {
      final removed = _lines.removeAt(index);
      removed.dispose();
    });
  }

  Future<void> _submitSale() async {
    final validLines = _lines.where((l) => l.qty > 0).toList();
    if (validLines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Add at least 1 product line with quantity greater than 0.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    if (_totalAmount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a Unit Price (₹) greater than 0 before issuing bill.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    final client = ref.read(apiClientProvider);
    final db = ref.read(localDatabaseProvider);
    final syncWorker = ref.read(syncWorkerProvider);

    final totalQty = validLines.fold<double>(0.0, (s, l) => s + l.qty);
    final grandTotal = _totalAmount;
    final avgUnitPrice = totalQty > 0 ? double.parse((grandTotal / totalQty).toStringAsFixed(2)) : 0.0;

    final payload = {
      if (_selectedCustomerId != null) 'customer_id': _selectedCustomerId,
      'customer_name': _customerController.text.trim(),
      'item_name': validLines.length == 1
          ? validLines.first.itemName
          : '${validLines.first.itemName} +${validLines.length - 1} more',
      'product_id': validLines.first.productId,
      'qty': totalQty,
      'unit_price': avgUnitPrice,
      'grand_total': grandTotal,
      'paid_amount': _paymentMode == 'Credit' ? 0 : grandTotal,
      'payment_mode': _paymentMode,
      'items': validLines
          .map((l) => {
                if (l.productId != null) 'product_id': l.productId,
                'item_name': l.itemName,
                'qty': l.qty,
                'unit_price': l.unitPrice,
                'net_unit_price': l.unitPrice,
                'total': l.lineTotal,
              })
          .toList(),
      'client_timestamp': DateTime.now().toIso8601String(),
    };

    final idempotencyKey = const Uuid().v4();

    final result = await client.post(
      ApiEndpoints.sales,
      data: payload,
      idempotencyKey: idempotencyKey,
      fromJson: (data) => data,
    );

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (result.isSuccess) {
      ref.read(dashboardRefreshSignalProvider.notifier).state++;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sale bill created and posted to general ledger!'),
          backgroundColor: AppColors.success,
        ),
      );
      Navigator.of(context).pop();
    } else if (result.failureOrNull?.statusCode == 422 || result.failureOrNull?.statusCode == 403) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.failureOrNull?.message ?? 'Validation blocked this bill.'),
          backgroundColor: AppColors.danger,
        ),
      );
    } else {
      await db.queueMutation(
        id: const Uuid().v4(),
        endpoint: ApiEndpoints.sales,
        method: 'POST',
        payload: payload,
        idempotencyKey: idempotencyKey,
      );
      await syncWorker.refreshPendingCount();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Saved offline to Outbox! Will sync automatically.'),
          backgroundColor: AppColors.warning,
        ),
      );
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authNotifierProvider, (prev, next) {
      if (prev?.activeCompany?.id != next.activeCompany?.id ||
          prev?.activeBranch?.id != next.activeBranch?.id) {
        if (mounted) {
          setState(() {
            _customers = [];
            _products = [];
            _selectedCustomerId = null;
          });
          _fetchCustomers();
          _fetchProducts();
        }
      }
    });
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textCol = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final mutedCol = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;
    final borderCol = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final accentCol = isDark ? AppColors.primaryDark : AppColors.primary;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Create Sale Bill'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Customer Picker Box
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Customer Name / Account',
                        style: AppTypography.label.copyWith(color: textCol),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          await context.push('/customers/new');
                          if (mounted) _fetchCustomers();
                        },
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        ),
                        icon: const Icon(Icons.add_location_alt_rounded, size: 15),
                        label: const Text('+ Add & Pin', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                  if (_customers.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          flex: 5,
                          child: DropdownButtonFormField<int>(
                            value: _customers.any((c) => int.tryParse((c['id'] ?? '').toString()) == _selectedCustomerId)
                                ? _selectedCustomerId
                                : null,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Select Customer',
                              prefixIcon: Icon(Icons.people_alt_rounded, size: 18),
                              isDense: true,
                            ),
                            items: _customers
                                .map((c) {
                                  final id = int.tryParse((c['id'] ?? '').toString());
                                  if (id == null) return null;
                                  final phone = c['phone']?.toString() ?? c['phone_number']?.toString() ?? '';
                                  return DropdownMenuItem<int>(
                                    value: id,
                                    child: Text(
                                      phone.isNotEmpty ? '${c['name'] ?? 'Customer'} ($phone)' : (c['name']?.toString() ?? 'Customer'),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  );
                                })
                                .whereType<DropdownMenuItem<int>>()
                                .toList(),
                            onChanged: (id) {
                              if (id == null) return;
                              for (final c in _customers) {
                                if (int.tryParse((c['id'] ?? '').toString()) == id) {
                                  setState(() {
                                    _selectedCustomerId = id;
                                    _customerController.text = c['name']?.toString() ?? _customerController.text;
                                  });
                                  break;
                                }
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 4,
                          child: TextFormField(
                            controller: _customerController,
                            decoration: const InputDecoration(
                              prefixIcon: Icon(Icons.person_search_rounded, size: 18),
                              hintText: 'Customer name',
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    const SizedBox(height: 4),
                    TextFormField(
                      controller: _customerController,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.person_search_rounded, size: 20),
                        hintText: 'Search or enter customer name',
                        isDense: true,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Multi-Product Line Items Card with Live Price Override
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Bill Items (${_lines.length})',
                              style: AppTypography.section.copyWith(fontSize: 16, color: textCol),
                            ),
                            Text(
                              'Add multiple products & edit Unit Price anytime',
                              style: AppTypography.caption.copyWith(color: mutedCol),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (_isLoadingProducts)
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        FilledButton.tonalIcon(
                          onPressed: () => _addProductLine(),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Add Product'),
                        ),
                    ],
                  ),
                  if (_products.length > 1) ...[
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: _products.take(8).map((p) {
                          final price = (p['price'] as num?)?.toDouble() ?? 0.0;
                          final added = _lines.any((l) => l.productId == p['id']);
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ActionChip(
                              avatar: Icon(
                                added ? Icons.add_circle_rounded : Icons.add_rounded,
                                size: 15,
                                color: accentCol,
                              ),
                              label: Text(
                                price > 0
                                    ? '${p['name']} (₹${price.toStringAsFixed(0)})'
                                    : '${p['name']}',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                              ),
                              onPressed: () => _addProductLine(p),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                  const Divider(height: 22),

                  ...List.generate(_lines.length, (idx) {
                    final line = _lines[idx];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: borderCol),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _products.isNotEmpty
                                    ? DropdownButtonFormField<int>(
                                        value: _products.any((p) => p['id'] == line.productId)
                                            ? line.productId
                                            : null,
                                        isExpanded: true,
                                        decoration: const InputDecoration(
                                          labelText: 'Product',
                                          isDense: true,
                                        ),
                                        items: _products.map((p) {
                                          final pPrice = (p['price'] as num?)?.toDouble() ?? 0.0;
                                          return DropdownMenuItem<int>(
                                            value: p['id'] as int?,
                                            child: Text(
                                              pPrice > 0
                                                  ? '${p['name']} · ₹${pPrice.toStringAsFixed(0)}'
                                                  : '${p['name']}',
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                                            ),
                                          );
                                        }).toList(),
                                        onChanged: (id) {
                                          if (id == null) return;
                                          final p = _products.firstWhere((item) => item['id'] == id);
                                          final pPrice = (p['price'] as num?)?.toDouble() ?? 0.0;
                                          setState(() {
                                            line.productId = id;
                                            line.itemName = p['name']?.toString() ?? 'Product';
                                            if (pPrice > 0) {
                                              line.setPrice(pPrice);
                                            }
                                          });
                                        },
                                      )
                                    : TextFormField(
                                        initialValue: line.itemName,
                                        decoration: const InputDecoration(
                                          labelText: 'Item Name',
                                          isDense: true,
                                        ),
                                        onChanged: (v) => line.itemName = v.trim().isEmpty ? 'Item' : v.trim(),
                                      ),
                              ),
                              if (_lines.length > 1) ...[
                                const SizedBox(width: 6),
                                IconButton(
                                  onPressed: () => _removeLine(idx),
                                  tooltip: 'Remove item',
                                  icon: const Icon(Icons.delete_outline_rounded, color: AppColors.danger, size: 20),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              // Quantity Stepper + Editable Box
                              Expanded(
                                flex: 5,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Quantity', style: AppTypography.caption.copyWith(color: mutedCol)),
                                    const SizedBox(height: 4),
                                    Row(
                                      children: [
                                        IconButton.filledTonal(
                                          visualDensity: VisualDensity.compact,
                                          onPressed: line.qty > 1
                                              ? () => setState(() => line.setQty(line.qty - 1))
                                              : null,
                                          icon: const Icon(Icons.remove_rounded, size: 17),
                                        ),
                                        Expanded(
                                          child: TextFormField(
                                            controller: line.qtyController,
                                            textAlign: TextAlign.center,
                                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                            decoration: const InputDecoration(
                                              isDense: true,
                                              contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                                            ),
                                            onChanged: (_) => setState(() {}),
                                          ),
                                        ),
                                        IconButton.filledTonal(
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () => setState(() => line.setQty(line.qty + 1)),
                                          icon: const Icon(Icons.add_rounded, size: 17),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              // Editable Unit Price Override
                              Expanded(
                                flex: 4,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('Unit Price (Override)', style: AppTypography.caption.copyWith(color: mutedCol)),
                                    const SizedBox(height: 4),
                                    TextFormField(
                                      controller: line.priceController,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: const InputDecoration(
                                        prefixText: '₹ ',
                                        hintText: '0.00',
                                        isDense: true,
                                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                                      ),
                                      onChanged: (_) => setState(() {}),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${line.qty % 1 == 0 ? line.qty.round() : line.qty} × ₹${line.unitPrice.toStringAsFixed(2)}',
                                style: AppTypography.caption.copyWith(color: mutedCol),
                              ),
                              AmountText(
                                amount: line.lineTotal,
                                style: AppTypography.label.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: accentCol,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }),

                  const Divider(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Subtotal (${_totalQty % 1 == 0 ? _totalQty.round() : _totalQty} units)',
                        style: AppTypography.section.copyWith(fontSize: 16, color: textCol),
                      ),
                      AmountText(
                        amount: _totalAmount,
                        style: AppTypography.title.copyWith(color: accentCol),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Payment Mode Selector
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Payment Mode',
                    style: AppTypography.label.copyWith(color: textCol),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _buildPaymentModeOption('Cash', Icons.money_rounded),
                      const SizedBox(width: 8),
                      _buildPaymentModeOption('UPI', Icons.qr_code_rounded),
                      const SizedBox(width: 8),
                      _buildPaymentModeOption('Credit', Icons.credit_score_rounded),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 32),
        ],
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkCard : AppColors.lightCard,
          border: Border(top: BorderSide(color: borderCol, width: 1)),
        ),
        child: SafeArea(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Total Payable (${_lines.length} items)', style: AppTypography.caption),
                    AmountText(
                      amount: _totalAmount,
                      style: AppTypography.title.copyWith(color: accentCol),
                    ),
                  ],
                ),
              ),
              ElevatedButton(
                onPressed: _isSubmitting ? null : _submitSale,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(160, 48),
                ),
                child: _isSubmitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Text('Save & Issue Bill'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPaymentModeOption(String mode, IconData icon) {
    final isSelected = _paymentMode == mode;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _paymentMode = mode),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: isSelected
                ? (isDark ? AppColors.primaryDark : AppColors.primary)
                : (isDark ? AppColors.darkBorder : const Color(0xFFF1F5F9)),
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: isSelected ? (isDark ? Colors.black : Colors.white) : AppColors.lightTextSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                mode,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: isSelected ? (isDark ? Colors.black : Colors.white) : AppColors.lightTextSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
