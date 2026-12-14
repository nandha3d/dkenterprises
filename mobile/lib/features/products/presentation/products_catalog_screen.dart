import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers.dart';
import '../../auth/domain/auth_models.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/ui/empty_state.dart';
import 'product_form_screen.dart';

class ProductsCatalogScreen extends ConsumerStatefulWidget {
  const ProductsCatalogScreen({super.key});

  @override
  ConsumerState<ProductsCatalogScreen> createState() => _ProductsCatalogScreenState();
}

class _ProductsCatalogScreenState extends ConsumerState<ProductsCatalogScreen> {
  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _filteredProducts = [];
  bool _isLoading = true;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadProducts();
  }

  Future<void> _loadProducts() async {
    setState(() => _isLoading = true);
    final client = ref.read(apiClientProvider);

    try {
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

      if (res.isSuccess) {
        setState(() {
          _products = res.dataOrNull ?? [];
          _applyFilter();
          _isLoading = false;
        });
      } else {
        setState(() => _isLoading = false);
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _applyFilter() {
    var list = List<Map<String, dynamic>>.from(_products);
    if (_searchQuery.trim().isNotEmpty) {
      final q = _searchQuery.toLowerCase().trim();
      list = list.where((p) {
        final name = (p['name'] ?? '').toString().toLowerCase();
        final code = (p['code'] ?? '').toString().toLowerCase();
        return name.contains(q) || code.contains(q);
      }).toList();
    }
    _filteredProducts = list;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authNotifierProvider, (prev, next) {
      if (prev?.activeCompany?.id != next.activeCompany?.id ||
          prev?.activeBranch?.id != next.activeBranch?.id) {
        if (mounted) {
          setState(() {
            _products = [];
            _filteredProducts = [];
          });
          _loadProducts();
        }
      }
    });
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardCol = isDark ? AppColors.darkCard : AppColors.lightCard;
    final borderCol = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final textCol = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textMuted = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    final authState = ref.watch(authNotifierProvider);
    final isOwner = authState.isSuperAdmin || (authState.user?.roleId ?? 99) <= 2;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Product Catalog & Config'),
        actions: [
          if (isOwner)
            IconButton(
              tooltip: 'Import from Branch',
              icon: const Icon(Icons.copy_all_rounded, color: AppColors.primary),
              onPressed: _openBranchImportSheet,
            ),
          IconButton(
            tooltip: 'Refresh Catalog',
            icon: const Icon(Icons.refresh),
            onPressed: _loadProducts,
          ),
          IconButton(
            tooltip: 'Add New Product',
            icon: const Icon(Icons.add_circle_outline, color: AppColors.primary),
            onPressed: () async {
              final result = await Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) => const ProductFormScreen(),
                ),
              );
              if (result == true) {
                _loadProducts();
              }
            },
          ),
        ],
      ),
      body: Column(
        children: [
          // Search & Summary Card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cardCol,
              border: Border(bottom: BorderSide(color: borderCol)),
            ),
            child: Column(
              children: [
                TextField(
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search, size: 20),
                    hintText: 'Search product by name, SKU or barcode...',
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              setState(() {
                                _searchQuery = '';
                                _applyFilter();
                              });
                            },
                          )
                        : null,
                  ),
                  onChanged: (val) {
                    setState(() {
                      _searchQuery = val;
                      _applyFilter();
                    });
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${_filteredProducts.length} Products Listed',
                      style: AppTypography.caption.copyWith(color: textMuted, fontWeight: FontWeight.w700),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'FULL CONFIG READY',
                        style: TextStyle(
                          color: AppColors.primary,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Product List
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _filteredProducts.isEmpty
                    ? const EmptyState(
                        title: 'No Products Found',
                        message: 'No items match your search. Tap + to configure a new product.',
                        icon: Icons.inventory_2_outlined,
                      )
                    : RefreshIndicator(
                        onRefresh: _loadProducts,
                        child: ListView.separated(
                          padding: const EdgeInsets.all(16),
                          itemCount: _filteredProducts.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 12),
                          itemBuilder: (ctx, index) {
                            final p = _filteredProducts[index];
                            final name = p['name']?.toString() ?? 'Product';
                            final code = p['code']?.toString() ?? 'SKU';
                            final price = (p['price'] as num?)?.toDouble() ?? 0.0;
                            final cost = (p['cost'] as num?)?.toDouble() ?? 0.0;
                            final type = p['type']?.toString().toUpperCase() ?? 'STANDARD';
                            final hasVariant = p['is_variant'] == 1 || p['is_variant'] == true;
                            final hasBatch = p['is_batch'] == 1 || p['is_batch'] == true;
                            final isWater = p['is_water_logistics'] == true || p['is_water_logistics'] == 1;
                            final billingMode = (p['billing_mode'] ?? 'volume_kl').toString();
                            final capSpec = (p['water_capacity_spec'] ?? '').toString();
                            final compConfig = (p['water_compartment_config'] ?? '').toString();
                            final segsList = p['segments'] is List ? p['segments'] as List : const [];

                            return Card(
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () async {
                                  final result = await Navigator.of(context).push<bool>(
                                    MaterialPageRoute(
                                      builder: (_) => ProductFormScreen(initialProduct: p),
                                    ),
                                  );
                                  if (result == true) {
                                    _loadProducts();
                                  }
                                },
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        width: 44,
                                        height: 44,
                                        decoration: BoxDecoration(
                                          color: AppColors.primary.withOpacity(0.12),
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: const Icon(Icons.inventory_2_rounded, color: AppColors.primary, size: 22),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    name,
                                                    style: AppTypography.label.copyWith(fontSize: 14, color: textCol),
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                                Text(
                                                  '₹${price.toStringAsFixed(2)}',
                                                  style: AppTypography.numberCard.copyWith(
                                                    fontSize: 15,
                                                    color: AppColors.success,
                                                    fontWeight: FontWeight.w900,
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Row(
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                                                    borderRadius: BorderRadius.circular(4),
                                                  ),
                                                  child: Text(
                                                    code,
                                                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Text(
                                                  'Cost: ₹${cost.toStringAsFixed(2)}',
                                                  style: AppTypography.caption.copyWith(color: textMuted),
                                                ),
                                                const Spacer(),
                                                const Icon(Icons.edit_note_rounded, size: 18, color: AppColors.primary),
                                                const SizedBox(width: 2),
                                                const Text(
                                                  'Configure',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                    color: AppColors.primary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            Wrap(
                                              spacing: 6,
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                                  decoration: BoxDecoration(
                                                    color: AppColors.primary.withOpacity(0.08),
                                                    borderRadius: BorderRadius.circular(4),
                                                  ),
                                                  child: Text(
                                                    type,
                                                    style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: AppColors.primary),
                                                  ),
                                                ),
                                                if (hasVariant)
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                                    decoration: BoxDecoration(
                                                      color: AppColors.brandPurple.withOpacity(0.12),
                                                      borderRadius: BorderRadius.circular(4),
                                                    ),
                                                    child: const Text(
                                                      'VARIANTS',
                                                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: AppColors.brandPurple),
                                                    ),
                                                  ),
                                                if (hasBatch)
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                                    decoration: BoxDecoration(
                                                      color: AppColors.warning.withOpacity(0.12),
                                                      borderRadius: BorderRadius.circular(4),
                                                    ),
                                                    child: const Text(
                                                      'BATCH EXPIRY',
                                                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: AppColors.warning),
                                                    ),
                                                  ),
                                                if (isWater)
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                                    decoration: BoxDecoration(
                                                      color: Colors.teal.withOpacity(0.12),
                                                      borderRadius: BorderRadius.circular(4),
                                                    ),
                                                    child: Text(
                                                      billingMode == 'segment'
                                                          ? 'SEGMENT-WISE${segsList.isNotEmpty ? " (${segsList.length})" : ""}'
                                                          : (billingMode == 'full_load' ? 'FULL LOAD' : 'PER KL'),
                                                      style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Colors.teal),
                                                    ),
                                                  ),
                                                if (capSpec.isNotEmpty)
                                                  Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                                    decoration: BoxDecoration(
                                                      color: Colors.indigo.withOpacity(0.12),
                                                      borderRadius: BorderRadius.circular(4),
                                                    ),
                                                    child: Text(
                                                      capSpec,
                                                      style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Colors.indigo),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                            if (compConfig.isNotEmpty) ...[
                                              const SizedBox(height: 5),
                                              Text(
                                                compConfig,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(fontSize: 10.5, color: textMuted),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final result = await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => const ProductFormScreen(),
            ),
          );
          if (result == true) {
            _loadProducts();
          }
        },
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('New Product'),
      ),
    );
  }

  Future<void> _openBranchImportSheet() async {
    final imported = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _BranchImportSheet(ref: ref),
    );
    if (imported == true && mounted) {
      await _loadProducts();
    }
  }
}

class _EditableImportRow {
  final int sourceProductId;
  bool selected;
  bool expanded;
  final TextEditingController nameCtrl;
  final TextEditingController catCtrl;
  final TextEditingController codeCtrl;
  final TextEditingController priceCtrl;
  final TextEditingController costCtrl;
  final TextEditingController wholesaleCtrl;
  final TextEditingController qtyCtrl;
  final TextEditingController alertCtrl;
  final TextEditingController hsnCtrl;
  String? posColorHex;

  _EditableImportRow.fromMap(Map<String, dynamic> raw)
      : sourceProductId = int.tryParse((raw['id'] ?? 0).toString()) ?? 0,
        selected = true,
        expanded = false,
        nameCtrl = TextEditingController(text: (raw['name'] ?? '').toString()),
        catCtrl = TextEditingController(text: (raw['category_name'] ?? 'General').toString()),
        codeCtrl = TextEditingController(text: (raw['code'] ?? '').toString()),
        priceCtrl = TextEditingController(text: ((raw['price'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)),
        costCtrl = TextEditingController(text: ((raw['cost'] as num?)?.toDouble() ?? 0).toStringAsFixed(2)),
        wholesaleCtrl = TextEditingController(
          text: raw['wholesale_price'] != null ? ((raw['wholesale_price'] as num).toDouble()).toStringAsFixed(2) : '',
        ),
        qtyCtrl = TextEditingController(text: ((raw['qty'] as num?)?.toDouble() ?? 0).toStringAsFixed(0)),
        alertCtrl = TextEditingController(text: ((raw['alert_quantity'] as num?)?.toDouble() ?? 5).toStringAsFixed(0)),
        hsnCtrl = TextEditingController(text: (raw['hsn_code'] ?? '').toString()),
        posColorHex = raw['pos_color_hex']?.toString();

  void dispose() {
    nameCtrl.dispose();
    catCtrl.dispose();
    codeCtrl.dispose();
    priceCtrl.dispose();
    costCtrl.dispose();
    wholesaleCtrl.dispose();
    qtyCtrl.dispose();
    alertCtrl.dispose();
    hsnCtrl.dispose();
  }
}

class _BranchImportSheet extends StatefulWidget {
  final WidgetRef ref;
  const _BranchImportSheet({required this.ref});

  @override
  State<_BranchImportSheet> createState() => _BranchImportSheetState();
}

class _BranchImportSheetState extends State<_BranchImportSheet> {
  bool _loading = true;
  bool _submitting = false;
  String? _error;
  Map<String, dynamic>? _targetBranch;
  List<Map<String, dynamic>> _allBranches = [];
  int? _selectedSourceBranchId;
  int? _selectedTargetBranchId;
  List<_EditableImportRow> _rows = [];
  String _search = '';
  bool _includeCategories = true;
  bool _includeExpenseCategories = false;
  bool _overrideExisting = true;

  @override
  void initState() {
    super.initState();
    _loadPreview();
  }

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _loadPreview({int? sourceBranchId, int? targetBranchId}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final client = widget.ref.read(apiClientProvider);
    final qp = <String, dynamic>{};
    if (sourceBranchId != null) qp['source_branch_id'] = sourceBranchId;
    if (targetBranchId != null) qp['target_branch_id'] = targetBranchId;
    final res = await client.get<Map<String, dynamic>>(
      ApiEndpoints.branchImportPreview,
      queryParameters: qp.isEmpty ? null : qp,
      fromJson: (raw) => raw is Map && raw['data'] is Map
          ? Map<String, dynamic>.from(raw['data'] as Map)
          : (raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{}),
    );
    if (!mounted) return;
    if (!res.isSuccess || res.dataOrNull == null) {
      setState(() {
        _loading = false;
        _error = res.failureOrNull?.message ?? 'Failed to load branch catalog.';
      });
      return;
    }
    final data = res.dataOrNull!;
    for (final r in _rows) {
      r.dispose();
    }
    final rawAllBranches = (data['all_branches'] as List<dynamic>?) ??
        (data['source_branches'] as List<dynamic>?) ??
        const [];
    final rawProducts = data['products'] as List<dynamic>? ?? const [];
    setState(() {
      _targetBranch = data['target_branch'] is Map ? Map<String, dynamic>.from(data['target_branch'] as Map) : null;
      _allBranches = rawAllBranches.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      _selectedSourceBranchId = int.tryParse((data['selected_source_branch_id'] ?? '').toString());
      _selectedTargetBranchId = int.tryParse((data['selected_target_branch_id'] ?? _targetBranch?['id'] ?? '').toString());
      _rows = rawProducts.whereType<Map>().map((e) => _EditableImportRow.fromMap(Map<String, dynamic>.from(e))).toList();
      _loading = false;
    });
  }

  Future<void> _executeImport() async {
    if (_selectedSourceBranchId == null || _selectedTargetBranchId == null || _selectedSourceBranchId == _selectedTargetBranchId) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select two different source and target branches.')),
      );
      return;
    }
    final selected = _rows.where((r) => r.selected).toList();
    if (selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select at least one item to import.')),
      );
      return;
    }

    setState(() => _submitting = true);
    final itemsPayload = selected.map((r) {
      final wholesale = double.tryParse(r.wholesaleCtrl.text.trim());
      return {
        'source_product_id': r.sourceProductId,
        'name': r.nameCtrl.text.trim().isEmpty ? 'Item' : r.nameCtrl.text.trim(),
        'category_name': r.catCtrl.text.trim().isEmpty ? null : r.catCtrl.text.trim(),
        'code': r.codeCtrl.text.trim().isEmpty ? null : r.codeCtrl.text.trim(),
        'price': double.tryParse(r.priceCtrl.text.trim()) ?? 0.0,
        'cost': double.tryParse(r.costCtrl.text.trim()) ?? 0.0,
        if (wholesale != null) 'wholesale_price': wholesale,
        'opening_qty': double.tryParse(r.qtyCtrl.text.trim()) ?? 0.0,
        'alert_quantity': double.tryParse(r.alertCtrl.text.trim()) ?? 5.0,
        'hsn_code': r.hsnCtrl.text.trim().isEmpty ? null : r.hsnCtrl.text.trim(),
        if (r.posColorHex != null) 'pos_color_hex': r.posColorHex,
      };
    }).toList();

    final client = widget.ref.read(apiClientProvider);
    final res = await client.post<Map<String, dynamic>>(
      ApiEndpoints.branchImportExecute,
      data: {
        'source_branch_id': _selectedSourceBranchId,
        'target_branch_id': _selectedTargetBranchId,
        'include_categories': _includeCategories,
        'include_expense_categories': _includeExpenseCategories,
        'override_existing': _overrideExisting,
        'items': itemsPayload,
      },
      fromJson: (raw) => raw is Map && raw['data'] is Map
          ? Map<String, dynamic>.from(raw['data'] as Map)
          : <String, dynamic>{},
    );

    if (!mounted) return;
    setState(() => _submitting = false);

    if (res.isSuccess) {
      final d = res.dataOrNull ?? {};
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Imported ${d['created_products'] ?? 0} new & ${d['updated_products'] ?? 0} updated items.',
          ),
          backgroundColor: AppColors.success,
        ),
      );
      Navigator.of(context).pop(true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.failureOrNull?.message ?? 'Branch import failed.'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? AppColors.darkSurface : Colors.white;
    final borderCol = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final q = _search.trim().toLowerCase();
    final visibleRows = q.isEmpty
        ? _rows
        : _rows.where((r) =>
            r.nameCtrl.text.toLowerCase().contains(q) ||
            r.codeCtrl.text.toLowerCase().contains(q) ||
            r.catCtrl.text.toLowerCase().contains(q)).toList();
    final selectedCount = _rows.where((r) => r.selected).length;

    return DraggableScrollableSheet(
      initialChildSize: 0.90,
      minChildSize: 0.55,
      maxChildSize: 0.96,
      expand: false,
      builder: (_, scrollCtrl) {
        return Container(
          decoration: BoxDecoration(
            color: surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border.all(color: borderCol),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(color: borderCol, borderRadius: BorderRadius.circular(99)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Import Catalog from Branch',
                            style: AppTypography.title.copyWith(fontSize: 16),
                          ),
                          Text(
                            _targetBranch != null
                                ? 'Target: ${_targetBranch!['name']} · Edit any field before importing'
                                : 'Clone & override items into active branch',
                            style: AppTypography.caption,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: borderCol),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(_error!, textAlign: TextAlign.center),
                            ),
                          )
                        : _allBranches.length < 2
                            ? const Center(
                                child: Padding(
                                  padding: EdgeInsets.all(24),
                                  child: Text('Need at least 2 active branches to import across branches.'),
                                ),
                              )
                            : ListView(
                                controller: scrollCtrl,
                                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                                children: [
                                  DropdownButtonFormField<int>(
                                    value: _selectedSourceBranchId,
                                    decoration: const InputDecoration(
                                      labelText: 'Source Branch (Copy From)',
                                      isDense: true,
                                    ),
                                    items: _allBranches.map((b) {
                                      return DropdownMenuItem<int>(
                                        value: int.tryParse((b['id'] ?? '').toString()),
                                        child: Text(
                                          '${b['name']} (${b['product_count']} items, ${b['category_count']} cats)',
                                        ),
                                      );
                                    }).toList(),
                                    onChanged: (val) {
                                      if (val != null) {
                                        var nextTgt = _selectedTargetBranchId;
                                        if (nextTgt == val) {
                                          final other = _allBranches.firstWhere(
                                            (b) => int.tryParse((b['id'] ?? '').toString()) != val,
                                            orElse: () => <String, dynamic>{},
                                          );
                                          nextTgt = int.tryParse((other['id'] ?? '').toString());
                                        }
                                        _loadPreview(sourceBranchId: val, targetBranchId: nextTgt);
                                      }
                                    },
                                  ),
                                  const SizedBox(height: 10),
                                  DropdownButtonFormField<int>(
                                    value: _selectedTargetBranchId,
                                    decoration: const InputDecoration(
                                      labelText: 'Target Branch (Copy To)',
                                      isDense: true,
                                    ),
                                    items: _allBranches.map((b) {
                                      return DropdownMenuItem<int>(
                                        value: int.tryParse((b['id'] ?? '').toString()),
                                        child: Text(
                                          '${b['name']} (${b['product_count']} items, ${b['category_count']} cats)',
                                        ),
                                      );
                                    }).toList(),
                                    onChanged: (val) {
                                      if (val != null) {
                                        var nextSrc = _selectedSourceBranchId;
                                        if (nextSrc == val) {
                                          final other = _allBranches.firstWhere(
                                            (b) => int.tryParse((b['id'] ?? '').toString()) != val,
                                            orElse: () => <String, dynamic>{},
                                          );
                                          nextSrc = int.tryParse((other['id'] ?? '').toString());
                                        }
                                        _loadPreview(sourceBranchId: nextSrc, targetBranchId: val);
                                      }
                                    },
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      FilterChip(
                                        label: const Text('Categories', style: TextStyle(fontSize: 11)),
                                        selected: _includeCategories,
                                        onSelected: (v) => setState(() => _includeCategories = v),
                                      ),
                                      FilterChip(
                                        label: const Text('Expense Cats', style: TextStyle(fontSize: 11)),
                                        selected: _includeExpenseCategories,
                                        onSelected: (v) => setState(() => _includeExpenseCategories = v),
                                      ),
                                      FilterChip(
                                        label: const Text('Override SKUs', style: TextStyle(fontSize: 11)),
                                        selected: _overrideExisting,
                                        onSelected: (v) => setState(() => _overrideExisting = v),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          decoration: const InputDecoration(
                                            isDense: true,
                                            prefixIcon: Icon(Icons.search, size: 18),
                                            hintText: 'Filter items...',
                                          ),
                                          onChanged: (v) => setState(() => _search = v),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      TextButton(
                                        onPressed: () {
                                          final allSel = visibleRows.every((r) => r.selected);
                                          setState(() {
                                            for (final r in visibleRows) {
                                              r.selected = !allSel;
                                            }
                                          });
                                        },
                                        child: Text(visibleRows.every((r) => r.selected) ? 'None' : 'All'),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  ...visibleRows.map((row) {
                                    return Card(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      child: Padding(
                                        padding: const EdgeInsets.all(10),
                                        child: Column(
                                          children: [
                                            Row(
                                              children: [
                                                Checkbox(
                                                  value: row.selected,
                                                  onChanged: (v) => setState(() => row.selected = v ?? false),
                                                ),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment: CrossAxisAlignment.start,
                                                    children: [
                                                      Text(
                                                        row.nameCtrl.text,
                                                        style: AppTypography.label.copyWith(fontSize: 13.5),
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                      Text(
                                                        '${row.catCtrl.text} · ${row.codeCtrl.text} · ₹${row.priceCtrl.text} (Cost ₹${row.costCtrl.text})',
                                                        style: AppTypography.caption,
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                IconButton(
                                                  tooltip: 'Override Details',
                                                  icon: Icon(row.expanded ? Icons.expand_less : Icons.edit_outlined, size: 20),
                                                  onPressed: () => setState(() => row.expanded = !row.expanded),
                                                ),
                                              ],
                                            ),
                                            if (row.expanded) ...[
                                              const Divider(height: 12),
                                              TextField(
                                                controller: row.nameCtrl,
                                                decoration: const InputDecoration(labelText: 'Item Name', isDense: true),
                                                onChanged: (_) => setState(() {}),
                                              ),
                                              const SizedBox(height: 8),
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: TextField(
                                                      controller: row.catCtrl,
                                                      decoration: const InputDecoration(labelText: 'Category', isDense: true),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    child: TextField(
                                                      controller: row.codeCtrl,
                                                      decoration: const InputDecoration(labelText: 'SKU / Code', isDense: true),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 8),
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: TextField(
                                                      controller: row.priceCtrl,
                                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                                      decoration: const InputDecoration(labelText: 'Price (₹)', isDense: true),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    child: TextField(
                                                      controller: row.costCtrl,
                                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                                      decoration: const InputDecoration(labelText: 'Cost (₹)', isDense: true),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    child: TextField(
                                                      controller: row.qtyCtrl,
                                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                                      decoration: const InputDecoration(labelText: 'Open Qty', isDense: true),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 8),
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: TextField(
                                                      controller: row.wholesaleCtrl,
                                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                                      decoration: const InputDecoration(labelText: 'Wholesale ₹', isDense: true),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    child: TextField(
                                                      controller: row.alertCtrl,
                                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                                      decoration: const InputDecoration(labelText: 'Alert Qty', isDense: true),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    child: TextField(
                                                      controller: row.hsnCtrl,
                                                      decoration: const InputDecoration(labelText: 'HSN', isDense: true),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    );
                                  }),
                                ],
                              ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(16, 10, 16, MediaQuery.viewInsetsOf(context).bottom + 14),
                child: SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton.icon(
                    onPressed: (_loading || _submitting || selectedCount == 0) ? null : _executeImport,
                    icon: _submitting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.download_rounded),
                    label: Text('Import $selectedCount Item${selectedCount == 1 ? '' : 's'} to Current Branch'),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
