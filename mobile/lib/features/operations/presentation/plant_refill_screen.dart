import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/ui/scrollable_counter_field.dart';

class _IntakeLineDraft {
  String name;
  String canSize;
  int? productId;
  int qty;
  double unitPrice;

  _IntakeLineDraft({
    required this.name,
    required this.canSize,
    this.productId,
    this.qty = 0,
    this.unitPrice = 0.0,
  });

  Map<String, dynamic> toJson() => {
        if (productId != null) 'product_id': productId,
        'name': name,
        'can_size': canSize,
        'qty': qty,
        'unit_price': unitPrice,
      };
}

class PlantRefillScreen extends ConsumerStatefulWidget {
  const PlantRefillScreen({super.key});

  @override
  ConsumerState<PlantRefillScreen> createState() => _PlantRefillScreenState();
}

class _PlantRefillScreenState extends ConsumerState<PlantRefillScreen> {
  final _vehicleController = TextEditingController();
  final List<_IntakeLineDraft> _lines = [
    _IntakeLineDraft(name: '20L Can', canSize: '20L Can', qty: 0, unitPrice: 8.0),
  ];

  List<Map<String, dynamic>> _vehicles = [];
  List<Map<String, dynamic>> _catalogProducts = [];
  int? _selectedVehicleId;
  bool _manualVehicleMode = false;
  int _routeId = 1;
  int _emptyHandedOver = 0;
  int _damagedJars = 0;
  bool _isSubmitting = false;
  bool _loadingVehicles = true;

  @override
  void initState() {
    super.initState();
    _loadDriverManifestAndVehicles();
  }

  Future<void> _loadDriverManifestAndVehicles() async {
    final client = ref.read(apiClientProvider);
    try {
      final results = await Future.wait([
        client.get<Map<String, dynamic>>(
          ApiEndpoints.driverManifest,
          fromJson: (data) {
            if (data is Map && data['data'] is Map) {
              return Map<String, dynamic>.from(data['data'] as Map);
            }
            return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
          },
        ),
        client.get<List<Map<String, dynamic>>>(
          ApiEndpoints.waterVehicles,
          fromJson: (data) {
            final raw = data is Map && data['data'] != null ? data['data'] : data;
            final list = raw is List ? raw : (raw is Map && raw['vehicles'] is List ? raw['vehicles'] as List : const []);
            return list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
          },
        ),
        client.get<List<Map<String, dynamic>>>(
          ApiEndpoints.products,
          fromJson: (data) {
            final list = data is Map && data['data'] is List ? data['data'] as List : (data is List ? data : const []);
            return list.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
          },
        ),
      ]);

      if (!mounted) return;
      final manifest = results[0].isSuccess ? (results[0].dataOrNull as Map<String, dynamic>?) ?? const {} : const {};
      final apiVehicles = results[1].isSuccess ? (results[1].dataOrNull as List<Map<String, dynamic>>?) ?? [] : <Map<String, dynamic>>[];
      final apiProducts = results[2].isSuccess ? (results[2].dataOrNull as List<Map<String, dynamic>>?) ?? [] : <Map<String, dynamic>>[];

      final manifestVehicles = (manifest['vehicles'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      final mergedVehicles = <Map<String, dynamic>>[];
      final seenPlates = <String>{};
      for (final v in [...apiVehicles, ...manifestVehicles]) {
        final plate = (v['vehicle_number'] ?? v['vehicle_name'] ?? '').toString().trim();
        final key = plate.toUpperCase();
        if (key.isNotEmpty && seenPlates.contains(key)) continue;
        if (key.isNotEmpty) seenPlates.add(key);
        mergedVehicles.add(v);
      }

      final veh = manifest['vehicle'];
      int? assignedId;
      if (veh is Map) {
        final routeId = int.tryParse((veh['route_id'] ?? veh['id'] ?? '').toString());
        if (routeId != null && routeId > 0) _routeId = routeId;
        assignedId = int.tryParse((veh['vehicle_id'] ?? veh['id'] ?? '').toString());
        final vehicleNo = veh['vehicle_number']?.toString().trim() ?? '';
        if (vehicleNo.isNotEmpty && _vehicleController.text.trim().isEmpty) {
          _vehicleController.text = vehicleNo;
        }
      }

      final assignedMatch = mergedVehicles.cast<Map<String, dynamic>?>().firstWhere(
            (v) => v?['is_assigned_to_me'] == true || int.tryParse((v?['id'] ?? '').toString()) == assignedId,
            orElse: () => mergedVehicles.isNotEmpty ? mergedVehicles.first : null,
          );

      final manifestProducts = (manifest['products'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      setState(() {
        _vehicles = mergedVehicles;
        _catalogProducts = apiProducts.isNotEmpty ? apiProducts : manifestProducts;
        if (assignedMatch != null) {
          _selectedVehicleId = int.tryParse((assignedMatch['id'] ?? '').toString());
          final rid = int.tryParse((assignedMatch['route_id'] ?? '').toString());
          if (rid != null && rid > 0) _routeId = rid;
          _vehicleController.text = (assignedMatch['vehicle_number'] ?? assignedMatch['vehicle_name'] ?? '').toString();
        }
        _loadingVehicles = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingVehicles = false);
    }
  }

  @override
  void dispose() {
    _vehicleController.dispose();
    super.dispose();
  }

  int get _totalLoadedUnits => _lines.fold<int>(0, (sum, line) => sum + line.qty);

  void _addProductLine() {
    final options = <({String label, String size, int? productId, double price})>[
      for (final size in kWaterContainerSizes)
        if (size != 'Custom') (label: size, size: size, productId: null, price: 0.0),
      for (final p in _catalogProducts)
        (
          label: (p['name'] ?? 'Product').toString(),
          size: (p['name'] ?? 'Item').toString(),
          productId: int.tryParse((p['id'] ?? '').toString()),
          price: double.tryParse((p['price'] ?? 0).toString()) ?? 0.0,
        ),
    ];

    final defaultPick = options.firstWhere(
      (o) => !_lines.any((l) => l.name.toLowerCase() == o.label.toLowerCase()),
      orElse: () => (label: '300ml Box', size: '300ml Box', productId: null, price: 0.0),
    );
    setState(() {
      _lines.add(_IntakeLineDraft(
        name: defaultPick.label,
        canSize: defaultPick.size,
        productId: defaultPick.productId,
        qty: 1,
        unitPrice: defaultPick.price,
      ));
    });
  }

  Future<void> _submitRefill() async {
    final validItems = _lines.where((l) => l.qty > 0).toList();
    if (_emptyHandedOver <= 0 && validItems.isEmpty && _damagedJars <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter at least 1 loaded item, empty handover, or damaged container count.'),
          backgroundColor: AppColors.warning,
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    final client = ref.read(apiClientProvider);
    final db = ref.read(localDatabaseProvider);
    final syncWorker = ref.read(syncWorkerProvider);

    final vehicleText = _vehicleController.text.trim().isNotEmpty
        ? _vehicleController.text.trim()
        : 'Assigned Route Van';

    final primarySize = validItems.isNotEmpty ? validItems.first.canSize : _lines.first.canSize;
    final totalLoaded = _totalLoadedUnits;

    final payload = {
      'route_id': _routeId,
      if (!_manualVehicleMode && _selectedVehicleId != null) 'vehicle_id': _selectedVehicleId,
      'vehicle_no': vehicleText,
      'can_size': primarySize,
      'items': validItems.map((e) => e.toJson()).toList(),
      'empty_cans_handed_over': _emptyHandedOver,
      'cans_loaded': totalLoaded,
      'full_cans_loaded': totalLoaded,
      'damaged_cans': _damagedJars,
      'client_timestamp': DateTime.now().toIso8601String(),
    };

    final idempotencyKey = const Uuid().v4();

    final result = await client.post(
      ApiEndpoints.plantIntakes,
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
          content: Text('Plant refill manifest confirmed and stock updated!'),
          backgroundColor: AppColors.success,
        ),
      );
      Navigator.of(context).pop();
    } else if (result.failureOrNull?.statusCode == 422 ||
        result.failureOrNull?.statusCode == 403 ||
        result.failureOrNull?.statusCode == 400) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.failureOrNull?.message ?? 'Validation error checking refill manifest.'),
          backgroundColor: AppColors.danger,
        ),
      );
    } else {
      await db.queueMutation(
        id: const Uuid().v4(),
        endpoint: ApiEndpoints.plantIntakes,
        method: 'POST',
        payload: payload,
        idempotencyKey: idempotencyKey,
      );
      await syncWorker.refreshPendingCount();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Refill manifest saved to offline Outbox!'),
          backgroundColor: AppColors.warning,
        ),
      );
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textCol = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;

    final productChoices = <({String key, String name, String size, int? productId, double price})>[
      for (final size in kWaterContainerSizes)
        if (size != 'Custom') (key: 'size:$size', name: size, size: size, productId: null, price: 0.0),
      for (final p in _catalogProducts)
        if (p['name'] != null)
          (
            key: 'prod:${p['id']}',
            name: p['name'].toString(),
            size: p['name'].toString(),
            productId: int.tryParse((p['id'] ?? '').toString()),
            price: double.tryParse((p['price'] ?? 0).toString()) ?? 0.0,
          ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Plant Refill Manifest'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Vehicle / Route Van', style: AppTypography.label.copyWith(color: textCol)),
                      if (_vehicles.isNotEmpty)
                        TextButton(
                          onPressed: () => setState(() => _manualVehicleMode = !_manualVehicleMode),
                          child: Text(_manualVehicleMode ? 'Pick From Fleet' : 'Type Manually'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_loadingVehicles)
                    const LinearProgressIndicator(minHeight: 2)
                  else if (!_manualVehicleMode && _vehicles.isNotEmpty)
                    DropdownButtonFormField<int>(
                      key: const Key('plant_refill_vehicle_dropdown'),
                      value: _vehicles.any((v) => int.tryParse((v['id'] ?? '').toString()) == _selectedVehicleId)
                          ? _selectedVehicleId
                          : null,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Select Existing Fleet Vehicle',
                        prefixIcon: Icon(Icons.local_shipping_rounded, size: 20),
                        border: OutlineInputBorder(),
                      ),
                      items: _vehicles.map((v) {
                        final id = int.tryParse((v['id'] ?? '').toString()) ?? 0;
                        final plate = (v['vehicle_number'] ?? v['vehicle_name'] ?? 'Vehicle #$id').toString();
                        final label = (v['vehicle_type_label'] ?? v['model_type'] ?? '').toString();
                        return DropdownMenuItem<int>(
                          value: id,
                          child: Text(label.isNotEmpty ? '$plate · $label' : plate, overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val == null) return;
                        final match = _vehicles.firstWhere(
                          (v) => int.tryParse((v['id'] ?? '').toString()) == val,
                          orElse: () => <String, dynamic>{},
                        );
                        setState(() {
                          _selectedVehicleId = val;
                          final rid = int.tryParse((match['route_id'] ?? '').toString());
                          if (rid != null && rid > 0) _routeId = rid;
                          _vehicleController.text = (match['vehicle_number'] ?? match['vehicle_name'] ?? '').toString();
                        });
                      },
                    )
                  else
                    TextFormField(
                      controller: _vehicleController,
                      decoration: const InputDecoration(
                        hintText: 'e.g. TN-38-AQ-4411 (Route Van)',
                        prefixIcon: Icon(Icons.local_shipping_rounded, size: 20),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Multi-Product Plant Intake Card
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
                            Text('Multi-Product Load Items', style: AppTypography.label.copyWith(color: textCol)),
                            const Text(
                              'Load 20L cans + small packs (e.g. 300ml bottle cases) together',
                              style: AppTypography.caption,
                            ),
                          ],
                        ),
                      ),
                      FilledButton.tonalIcon(
                        key: const Key('plant_refill_add_item_btn'),
                        onPressed: _addProductLine,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add Item'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  for (var idx = 0; idx < _lines.length; idx++) ...[
                    if (idx > 0) const Divider(height: 22),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: productChoices.any((c) => c.name.toLowerCase() == _lines[idx].name.toLowerCase())
                                ? productChoices
                                    .firstWhere((c) => c.name.toLowerCase() == _lines[idx].name.toLowerCase())
                                    .key
                                : null,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: 'Product / Container #${idx + 1}',
                              isDense: true,
                              border: const OutlineInputBorder(),
                            ),
                            items: productChoices
                                .map((c) => DropdownMenuItem<String>(
                                      value: c.key,
                                      child: Text(c.name, overflow: TextOverflow.ellipsis),
                                    ))
                                .toList(),
                            onChanged: (k) {
                              if (k == null) return;
                              final picked = productChoices.firstWhere((c) => c.key == k);
                              setState(() {
                                _lines[idx].name = picked.name;
                                _lines[idx].canSize = picked.size;
                                _lines[idx].productId = picked.productId;
                                _lines[idx].unitPrice = picked.price;
                              });
                            },
                          ),
                        ),
                        if (_lines.length > 1) ...[
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'Remove item',
                            icon: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                            onPressed: () => setState(() => _lines.removeAt(idx)),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 8),
                    ScrollableCounterRow(
                      title: 'Loaded Qty (${_lines[idx].name})',
                      subtitle: 'Scroll wheel or tap to type quantity',
                      value: _lines[idx].qty,
                      onChanged: (val) => setState(() => _lines[idx].qty = val),
                      titleColor: textCol,
                    ),
                  ],
                  const SizedBox(height: 10),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Chip(
                      label: Text(
                        'Total Loaded: $_totalLoadedUnits units across ${_lines.where((l) => l.qty > 0).length} item(s)',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  ScrollableCounterRow(
                    title: 'Empty Cans Handed Over',
                    subtitle: '${_lines.first.canSize} · Scroll wheel or tap to type',
                    value: _emptyHandedOver,
                    onChanged: (val) => setState(() => _emptyHandedOver = val),
                    titleColor: textCol,
                  ),
                  const Divider(height: 24),
                  ScrollableCounterRow(
                    title: 'Damaged / Leakage Jars',
                    subtitle: '${_lines.first.canSize} · Scroll wheel or tap to type',
                    value: _damagedJars,
                    onChanged: (val) => setState(() => _damagedJars = val),
                    titleColor: textCol,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 32),

          ElevatedButton(
            onPressed: _isSubmitting ? null : _submitRefill,
            child: _isSubmitting
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                  )
                : const Text('Confirm Plant Intake'),
          ),
        ],
      ),
    );
  }
}
