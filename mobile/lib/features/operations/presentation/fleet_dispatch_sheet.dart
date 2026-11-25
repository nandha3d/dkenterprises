import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../services/api_service.dart';

/// Fleet Vehicles, Customizable Vehicle Types, Bulk Water Product & Compartments,
/// Driver HRM Configuration, Two-Step Dispatch & Attendance Payroll Sheet.
class FleetDispatchSheet extends ConsumerStatefulWidget {
  final int initialTab;
  const FleetDispatchSheet({super.key, this.initialTab = 0});

  static Future<void> show(BuildContext context, {int initialTab = 0}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => FleetDispatchSheet(initialTab: initialTab),
    );
  }

  @override
  ConsumerState<FleetDispatchSheet> createState() => _FleetDispatchSheetState();
}

class _FleetDispatchSheetState extends ConsumerState<FleetDispatchSheet>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final ApiService _apiService = ApiService();

  bool _isLoading = true;
  String? _selectedTypeFilter;
  List<Map<String, dynamic>> _vehicleTypes = [];
  List<Map<String, dynamic>> _vehicles = [];
  List<Map<String, dynamic>> _drivers = [];
  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _openOrders = [];
  Map<String, dynamic>? _payrollPreview;
  int? _selectedPayrollEmpId;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this, initialIndex: widget.initialTab);
    _loadData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _extractMapList(dynamic raw, [String? nestedKey]) {
    dynamic target = raw is Map && raw['data'] != null ? raw['data'] : raw;
    if (nestedKey != null && target is Map && target[nestedKey] is List) {
      target = target[nestedKey];
    }
    if (target is List) {
      return target.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return [];
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final client = ref.read(apiClientProvider);

    final results = await Future.wait([
      client.get(ApiEndpoints.waterVehicles, fromJson: (d) => d),
      client.get(ApiEndpoints.waterVehicleTypes, fromJson: (d) => d),
      client.get(ApiEndpoints.waterAvailableDrivers, fromJson: (d) => d),
      client.get(ApiEndpoints.products, fromJson: (d) => d),
      client.get(ApiEndpoints.waterCanOrders, fromJson: (d) => d),
    ]);

    if (!mounted) return;

    final vehRaw = results[0].dataOrNull;
    final vehicles = _extractMapList(vehRaw);

    List<Map<String, dynamic>> types = [];
    if (vehRaw is Map && vehRaw['meta'] is Map && vehRaw['meta']['vehicle_types'] is List) {
      types = _extractMapList(vehRaw['meta']['vehicle_types']);
    }
    if (types.isEmpty) {
      types = _extractMapList(results[1].dataOrNull);
    }

    final drivers = _extractMapList(results[2].dataOrNull);
    final products = _extractMapList(results[3].dataOrNull);
    final openOrders = _extractMapList(results[4].dataOrNull);

    setState(() {
      _vehicles = vehicles;
      _vehicleTypes = types;
      _drivers = drivers;
      _products = products;
      _openOrders = openOrders;
      if (_selectedTypeFilter != null &&
          !_vehicleTypes.any((t) => (t['code'] ?? '').toString() == _selectedTypeFilter)) {
        _selectedTypeFilter = null;
      }
      _isLoading = false;
    });
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? AppColors.danger : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppColors.darkCard : AppColors.lightCard;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final titleColor = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.90,
      ),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: borderColor, width: 1)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 12),
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: borderColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Fleet, Water Product & HRM Hub',
                  style: AppTypography.title.copyWith(color: titleColor),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Refresh',
                      onPressed: _loadData,
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ],
            ),
          ),
          TabBar(
            controller: _tabController,
            isScrollable: true,
            labelColor: isDark ? AppColors.primaryDark : AppColors.primary,
            unselectedLabelColor: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
            indicatorColor: isDark ? AppColors.primaryDark : AppColors.primary,
            tabs: const [
              Tab(icon: Icon(Icons.local_shipping_rounded), text: 'Vehicles & Types'),
              Tab(icon: Icon(Icons.person_pin_circle_rounded), text: 'HRM Drivers'),
              Tab(icon: Icon(Icons.alt_route_rounded), text: '2-Step Dispatch'),
              Tab(icon: Icon(Icons.payments_rounded), text: 'Payroll Calc'),
            ],
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(
                    controller: _tabController,
                    children: [
                      _buildVehiclesTab(isDark),
                      _buildDriversTab(isDark),
                      _buildDispatchTab(isDark),
                      _buildPayrollTab(isDark),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  // TAB 1: Vehicles, Inline Vehicle Types (Add/Delete in place), Compartments & Linked Products
  Widget _buildVehiclesTab(bool isDark) {
    final filteredVehicles = _selectedTypeFilter == null
        ? _vehicles
        : _vehicles
            .where((v) => (v['vehicle_type'] ?? '').toString() == _selectedTypeFilter)
            .toList();
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${filteredVehicles.length} Fleet Vehicle(s)',
                style: AppTypography.label,
              ),
              ElevatedButton.icon(
                onPressed: () => _openVehicleEditorSheet(),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add Vehicle'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Inline Vehicle Types Management Bar (Filter, + Add Type, × Delete Type all in the same place)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurface : AppColors.rippleLightCanvas,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Vehicle Types (Tap × to remove unused)',
                      style: AppTypography.caption.copyWith(fontWeight: FontWeight.w700),
                    ),
                    TextButton.icon(
                      onPressed: () => _openAddVehicleTypeDialog(),
                      icon: const Icon(Icons.add_circle_outline_rounded, size: 16),
                      label: const Text('Add Type', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: Text('All (${_vehicles.length})', style: const TextStyle(fontSize: 11.5)),
                      selected: _selectedTypeFilter == null,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _selectedTypeFilter = null),
                    ),
                    ..._vehicleTypes.map((t) {
                      final code = (t['code'] ?? '').toString();
                      final label = (t['label'] ?? code).toString();
                      final count = int.tryParse((t['vehicles_count'] ?? 0).toString()) ?? 0;
                      final isSelected = _selectedTypeFilter == code;

                      return InputChip(
                        selected: isSelected,
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          '$label ($count)',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                        ),
                        onPressed: () {
                          setState(() => _selectedTypeFilter = isSelected ? null : code);
                        },
                        deleteIcon: const Icon(Icons.close_rounded, size: 15),
                        deleteButtonTooltipMessage: 'Delete vehicle type',
                        onDeleted: () => _confirmDeleteVehicleType(code, label, count),
                      );
                    }),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: filteredVehicles.isEmpty
                ? Center(
                    child: Text(
                      _selectedTypeFilter == null
                          ? 'No vehicles found. Tap Add Vehicle to configure truck, capacity, compartments & water product.'
                          : 'No vehicles for this type yet. Tap Add Vehicle or × on the type chip to delete it.',
                      textAlign: TextAlign.center,
                    ),
                  )
                : ListView.separated(
                    itemCount: filteredVehicles.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (ctx, i) {
                      final v = filteredVehicles[i];
                      final vehId = int.tryParse((v['id'] ?? '').toString()) ?? 0;
                      final type = (v['vehicle_type'] ?? 'tanker').toString();
                      final no = (v['vehicle_number'] ?? 'Vehicle').toString();
                      final driver = (v['driver_name'] ?? 'Unassigned Driver').toString();
                      final cap = '${v['capacity_value'] ?? v['capacity_kl'] ?? 0} ${v['capacity_unit'] ?? "KL"}';
                      final unloadMode = (v['unload_mode'] ?? 'full_load_only').toString();
                      final billingMode = (v['billing_mode'] ?? 'volume_kl').toString();
                      final hasComps = v['has_compartments'] == true;
                      final compCount = int.tryParse((v['compartment_count'] ?? 1).toString()) ?? 1;
                      final compNotes = (v['compartment_notes'] ?? '').toString();
                      final prodName = (v['default_product_name'] ?? '').toString();
                      final ratePerKl = v['rate_per_kl'];

                      IconData icon = Icons.local_shipping_rounded;
                      if (type.contains('auto')) icon = Icons.electric_rickshaw_rounded;
                      if (type.contains('truck')) icon = Icons.fire_truck_rounded;

                      final unloadLabel = hasComps
                          ? '$compCount Compartments · Partial Unload'
                          : (unloadMode == 'custom_partial' ? 'Custom Partial Unload' : 'Full Load Only (No Compartments)');

                      return Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: borderColor),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  CircleAvatar(
                                    radius: 18,
                                    backgroundColor: AppColors.primary.withValues(alpha: 0.14),
                                    child: Icon(icon, color: AppColors.primary, size: 19),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '$no • $cap',
                                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                                        ),
                                        Text(
                                          '${type.toUpperCase()} • Driver: $driver',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Customize Vehicle, Product & Compartments',
                                    icon: const Icon(Icons.edit_outlined, size: 19),
                                    onPressed: () => _openVehicleEditorSheet(existing: v),
                                  ),
                                  IconButton(
                                    tooltip: 'Delete Vehicle',
                                    icon: const Icon(Icons.delete_outline_rounded, size: 19, color: AppColors.danger),
                                    onPressed: vehId > 0 ? () => _confirmDeleteVehicle(vehId, no) : null,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: (hasComps ? Colors.teal : Colors.indigo).withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      unloadLabel,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: hasComps ? Colors.teal : Colors.indigo,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: Colors.purple.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      billingMode == 'segment'
                                          ? 'SEGMENT-WISE'
                                          : (billingMode == 'full_load' ? 'FULL LOAD' : 'PER KL'),
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.purple,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: (prodName.isNotEmpty ? Colors.green : Colors.orange).withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      prodName.isNotEmpty
                                          ? 'Product: $prodName${ratePerKl != null ? " (₹$ratePerKl/KL)" : ""}'
                                          : 'Default Water Product${ratePerKl != null ? " (₹$ratePerKl/KL)" : ""}',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        color: prodName.isNotEmpty ? Colors.green.shade700 : Colors.orange.shade800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (compNotes.isNotEmpty) ...[
                                const SizedBox(height: 5),
                                Text(
                                  compNotes,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  // TAB 2: HRM Drivers & Staff
  Widget _buildDriversTab(bool isDark) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('${_drivers.length} HRM Connected Drivers', style: AppTypography.label),
              ElevatedButton.icon(
                onPressed: () => _openAddDriverDialog(),
                icon: const Icon(Icons.person_add_rounded, size: 18),
                label: const Text('Add Driver'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _drivers.isEmpty
                ? const Center(child: Text('No drivers found in HRM.'))
                : ListView.separated(
                    itemCount: _drivers.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (ctx, i) {
                      final d = _drivers[i];
                      final name = (d['name'] ?? 'Driver').toString();
                      final phone = (d['phone'] ?? '').toString();
                      final license = (d['license_number'] ?? 'No license recorded').toString();
                      final vehicle = (d['default_vehicle_number'] ?? d['assigned_vehicle_type'] ?? 'General').toString();
                      final rate = '₹${d['driver_allowance_rate'] ?? 0}/trip';

                      return Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
                        ),
                        child: ListTile(
                          leading: const CircleAvatar(
                            child: Icon(Icons.badge_rounded, size: 20),
                          ),
                          title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text('Phone: $phone • License: $license\nVehicle: $vehicle • Allowance: $rate'),
                          isThreeLine: true,
                          trailing: Chip(
                            label: Text(d['status_label'] ?? 'Available', style: const TextStyle(fontSize: 10)),
                            backgroundColor: (d['is_available'] == true) ? Colors.green.withValues(alpha: 0.15) : Colors.orange.withValues(alpha: 0.15),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  // TAB 3: Two-Step Order Dispatch (Vehicle First, Available Driver Second)
  Widget _buildDispatchTab(bool isDark) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.blue.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.blue.withValues(alpha: 0.3)),
            ),
            child: const Row(
              children: [
                Icon(Icons.info_outline, color: Colors.blue, size: 20),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Standard Dispatch Rule: Owner/Manager assigns Truck/Auto/Tanker first, then assigns available HRM driver second.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text('Customer Orders Awaiting Dispatch', style: AppTypography.label),
          const SizedBox(height: 10),
          Expanded(
            child: _openOrders.isEmpty
                ? const Center(child: Text('No pending orders. Book an order to dispatch.'))
                : ListView.separated(
                    itemCount: _openOrders.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (ctx, i) {
                      final ord = _openOrders[i];
                      final orderId = ord['id'] ?? 0;
                      final customer = ord['customer_name'] ?? 'Customer';
                      final qty = ord['ordered_cans'] ?? ord['water_quantity_kl'] ?? 0;
                      final vehicle = ord['vehicle_number_snapshot'] ?? ord['vehicle_number'];
                      final driver = ord['driver_name_snapshot'] ?? ord['driver_name'];
                      final stage = ord['dispatch_stage'] ?? (vehicle != null ? 'vehicle_assigned' : 'pending_vehicle');

                      final hasVehicle = vehicle != null && vehicle.toString().isNotEmpty;
                      final hasDriver = driver != null && driver.toString().isNotEmpty;

                      return Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text('#$orderId: $customer', style: const TextStyle(fontWeight: FontWeight.bold)),
                                  Chip(
                                    label: Text(stage.toString().replaceAll('_', ' ').toUpperCase(), style: const TextStyle(fontSize: 9)),
                                  ),
                                ],
                              ),
                              Text('Quantity: $qty • Billed Amount: ₹${ord['total_amount'] ?? ord['trip_rate'] ?? 0}'),
                              const Divider(height: 16),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: () => _openAssignVehicleDialog(orderId),
                                      icon: Icon(hasVehicle ? Icons.check_circle : Icons.local_shipping, size: 16, color: hasVehicle ? Colors.green : null),
                                      label: Text(hasVehicle ? '$vehicle' : 'Step 1: Assign Vehicle'),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: ElevatedButton.icon(
                                      onPressed: hasVehicle ? () => _openAssignDriverDialog(orderId) : null,
                                      icon: Icon(hasDriver ? Icons.check_circle : Icons.person, size: 16),
                                      label: Text(hasDriver ? '$driver' : 'Step 2: Assign Driver'),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: hasDriver ? Colors.green : AppColors.primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  // TAB 4: Attendance Driven Dynamic Payroll
  Widget _buildPayrollTab(bool isDark) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  value: _selectedPayrollEmpId,
                  decoration: const InputDecoration(
                    labelText: 'Select Staff / Driver',
                    border: OutlineInputBorder(),
                  ),
                  items: _drivers.map((d) {
                    return DropdownMenuItem<int>(
                      value: d['id'] as int,
                      child: Text('${d['name']} (ID: ${d['id']})'),
                    );
                  }).toList(),
                  onChanged: (val) {
                    setState(() => _selectedPayrollEmpId = val);
                  },
                ),
              ),
              const SizedBox(width: 10),
              ElevatedButton(
                onPressed: _selectedPayrollEmpId == null
                    ? null
                    : () async {
                        final res = await _apiService.calculatePayroll(employeeId: _selectedPayrollEmpId!);
                        if (mounted && res['success'] == true) {
                          setState(() => _payrollPreview = res['data']);
                        }
                      },
                child: const Text('Calculate from Attendance'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _payrollPreview == null
                ? const Center(child: Text('Select an employee and tap Calculate to preview dynamic payroll.'))
                : SingleChildScrollView(
                    child: Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Payroll Preview: ${_payrollPreview!['month']}', style: AppTypography.section),
                            const Divider(),
                            Text('Basic Salary: ₹${_payrollPreview!['basic_salary']} • Daily Rate: ₹${_payrollPreview!['daily_rate']}'),
                            const SizedBox(height: 8),
                            Text('Present Days: ${_payrollPreview!['attendance']['present_days']} • Half Days: ${_payrollPreview!['attendance']['half_days']} • Absent: ${_payrollPreview!['attendance']['absent_days']}'),
                            Text('Overtime: ${_payrollPreview!['earnings']['overtime_hours']} hrs (₹${_payrollPreview!['earnings']['overtime_amount']})'),
                            Text('Completed Driver Trips: ${_payrollPreview!['earnings']['completed_trips']} (Allowance: ₹${_payrollPreview!['earnings']['trip_allowance_amount']})'),
                            const Divider(),
                            Text('Gross Salary: ₹${_payrollPreview!['earnings']['gross_salary']}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                            Text('Advance Deduction: -₹${_payrollPreview!['deductions']['advance_deduction']}'),
                            Text('Shortage Deduction: -₹${_payrollPreview!['deductions']['shortage_deduction']}'),
                            Text('Total Deductions: -₹${_payrollPreview!['deductions']['total_deductions']}', style: const TextStyle(color: Colors.red)),
                            const Divider(),
                            Text('NET PAYABLE: ₹${_payrollPreview!['net_payable']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: Colors.green)),
                            const SizedBox(height: 16),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: () async {
                                  final client = ref.read(apiClientProvider);
                                  final res = await client.post(
                                    ApiEndpoints.payroll,
                                    data: {
                                      'employee_id': _selectedPayrollEmpId,
                                      'month': _payrollPreview!['month'],
                                    },
                                    fromJson: (d) => d,
                                  );
                                  if (mounted && res.isSuccess) {
                                    _showSnack('Payroll finalized and posted to ERP General Ledger!');
                                    setState(() => _payrollPreview = null);
                                  }
                                },
                                icon: const Icon(Icons.account_balance_wallet_rounded),
                                label: const Text('Finalize & Post to Accounting Ledger'),
                                style: ElevatedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  backgroundColor: Colors.green,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Future<String?> _openAddVehicleTypeDialog({void Function(String code)? onCreated}) async {
    final labelCtrl = TextEditingController();
    String defaultUnit = 'KL';
    bool isBulkWater = true;
    String? createdCode;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dCtx, setDialogState) => AlertDialog(
          title: const Text('Add Vehicle Type'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: labelCtrl,
                decoration: const InputDecoration(
                  labelText: 'Vehicle Type Name *',
                  hintText: 'e.g. 20KL Jumbo Tanker / Mini Auto',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: defaultUnit,
                decoration: const InputDecoration(
                  labelText: 'Default Capacity Unit',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'KL', child: Text('KL (Kiloliters — Bulk Water)')),
                  DropdownMenuItem(value: 'CANS', child: Text('CANS (20L Water Jars)')),
                  DropdownMenuItem(value: 'LITERS', child: Text('LITERS')),
                ],
                onChanged: (v) {
                  if (v != null) {
                    setDialogState(() {
                      defaultUnit = v;
                      isBulkWater = v == 'KL';
                    });
                  }
                },
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Bulk Water Tanker Type', style: TextStyle(fontSize: 13)),
                subtitle: const Text('Enables water product & compartment options', style: TextStyle(fontSize: 11)),
                value: isBulkWater,
                onChanged: (v) => setDialogState(() => isBulkWater = v),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                final label = labelCtrl.text.trim();
                if (label.isEmpty) return;
                final client = ref.read(apiClientProvider);
                final res = await client.post(
                  ApiEndpoints.waterVehicleTypes,
                  data: {
                    'label': label,
                    'default_unit': defaultUnit,
                    'is_bulk_water': isBulkWater,
                    'supports_compartments': isBulkWater,
                  },
                  fromJson: (d) => d,
                );
                if (!ctx.mounted) return;
                if (res.isSuccess) {
                  final raw = res.dataOrNull;
                  final dataMap = raw is Map && raw['data'] is Map ? raw['data'] as Map : null;
                  if (dataMap != null && dataMap['type'] is Map) {
                    createdCode = (dataMap['type']['code'] ?? '').toString();
                  }
                  if (dataMap != null && dataMap['types'] is List) {
                    setState(() => _vehicleTypes = _extractMapList(dataMap['types']));
                  } else {
                    await _loadData();
                  }
                  Navigator.pop(ctx);
                  if (createdCode != null && createdCode!.isNotEmpty) {
                    onCreated?.call(createdCode!);
                  }
                  _showSnack("Vehicle type '$label' added!");
                } else {
                  _showSnack(res.failureOrNull?.message ?? 'Failed to add vehicle type', isError: true);
                }
              },
              child: const Text('Add Type'),
            ),
          ],
        ),
      ),
    );
    return createdCode;
  }

  Future<bool> _confirmDeleteVehicleType(String code, String label, int activeCount) async {
    if (activeCount > 0) {
      _showSnack("Cannot delete '$label' while $activeCount active vehicle(s) use it.", isError: true);
      return false;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Vehicle Type?'),
        content: Text("Remove '$label' from your vehicle types list?"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete Type'),
          ),
        ],
      ),
    );
    if (confirm != true) return false;

    final client = ref.read(apiClientProvider);
    final res = await client.delete(ApiEndpoints.waterVehicleTypeByCode(code), fromJson: (d) => d);
    if (res.isSuccess) {
      final raw = res.dataOrNull;
      final dataMap = raw is Map && raw['data'] is Map ? raw['data'] as Map : null;
      if (dataMap != null && dataMap['types'] is List) {
        setState(() {
          _vehicleTypes = _extractMapList(dataMap['types']);
          if (_selectedTypeFilter == code) _selectedTypeFilter = null;
        });
      } else {
        await _loadData();
      }
      _showSnack("Deleted vehicle type '$label'.");
      return true;
    }

    _showSnack(res.failureOrNull?.message ?? 'Could not delete vehicle type', isError: true);
    return false;
  }

  Future<void> _confirmDeleteVehicle(int vehicleId, String vehicleNumber) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Fleet Vehicle?'),
        content: Text("Deactivate and remove vehicle '$vehicleNumber' from active fleet?"),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    final client = ref.read(apiClientProvider);
    final res = await client.delete(ApiEndpoints.waterVehicleById(vehicleId), fromJson: (d) => d);
    if (res.isSuccess) {
      _showSnack("Vehicle '$vehicleNumber' removed.");
      await _loadData();
    } else {
      _showSnack(res.failureOrNull?.message ?? 'Failed to remove vehicle', isError: true);
    }
  }

  /// Unified Add / Customize Fleet Vehicle Bottom Sheet:
  /// - Inline Add/Delete Vehicle Types right beside the dropdown
  /// - Single Full-Load (no compartments) vs 2/3/N Compartments Partial Unload vs Custom Partial
  /// - Direct ERP Product link OR inline "Create & Link Water Product"
  void _openVehicleEditorSheet({Map<String, dynamic>? existing}) {
    final isEdit = existing != null;
    final vehicleId = existing != null ? int.tryParse((existing['id'] ?? '').toString()) : null;
    final noCtrl = TextEditingController(text: (existing?['vehicle_number'] ?? '').toString());
    final capCtrl = TextEditingController(
      text: (existing?['capacity_value'] ?? existing?['capacity_kl'] ?? 20).toString(),
    );
    final ratePerKlCtrl = TextEditingController(
      text: (existing?['rate_per_kl'] ?? existing?['default_product_price'] ?? 180).toString(),
    );
    final fullLoadRateCtrl = TextEditingController(
      text: existing?['full_load_rate'] != null ? existing!['full_load_rate'].toString() : '',
    );

    String type = (existing?['vehicle_type'] ?? (_selectedTypeFilter ?? 'tanker')).toString();
    if (_vehicleTypes.isNotEmpty && !_vehicleTypes.any((t) => (t['code'] ?? '').toString() == type)) {
      type = (_vehicleTypes.first['code'] ?? 'tanker').toString();
    }
    String capacityUnit = (existing?['capacity_unit'] ?? 'KL').toString();
    String unloadMode = (existing?['unload_mode'] ?? (existing?['has_compartments'] == true ? 'compartment_partial' : 'full_load_only')).toString();
    String billingMode = (existing?['billing_mode'] ??
            ((existing?['compartments'] is List &&
                    (existing!['compartments'] as List).any(
                      (c) => c is Map && (c['price'] as num?) != null && (c['price'] as num) > 0,
                    ))
                ? 'segment'
                : 'volume_kl'))
        .toString();
    bool allowCustomOverride = existing?['allow_custom_qty_override'] ?? (unloadMode != 'full_load_only');

    int? selectedProductId = int.tryParse((existing?['default_product_id'] ?? '').toString());
    if (selectedProductId != null && !_products.any((p) => int.tryParse((p['id'] ?? '').toString()) == selectedProductId)) {
      selectedProductId = null;
    }
    bool createNewProduct = false;
    final newProdNameCtrl = TextEditingController(text: 'Bulk RO Water (${capCtrl.text} KL)');
    final newProdHsnCtrl = TextEditingController(text: '22019090');

    int? selectedDriverId = int.tryParse((existing?['driver_employee_id'] ?? '').toString());
    if (selectedDriverId != null && !_drivers.any((d) => int.tryParse((d['id'] ?? '').toString()) == selectedDriverId)) {
      selectedDriverId = null;
    }

    // Build editable compartment / segment rows
    final List<({TextEditingController label, TextEditingController kl, TextEditingController price})> compRows = [];
    void seedCompartmentsFromList(List<dynamic> rawList) {
      compRows.clear();
      for (var i = 0; i < rawList.length; i++) {
        final item = rawList[i] is Map ? rawList[i] as Map : {};
        final segVol = item['volume_kl'] ?? item['capacity_kl'] ?? item['kl'] ?? '5';
        final segPrice = item['price'] ?? item['segment_price'];
        compRows.add((
          label: TextEditingController(text: (item['label'] ?? 'Segment ${i + 1}').toString()),
          kl: TextEditingController(text: segVol.toString()),
          price: TextEditingController(text: segPrice != null ? segPrice.toString() : ''),
        ));
      }
    }

    if (existing != null && existing['compartments'] is List && (existing['compartments'] as List).length >= 2) {
      seedCompartmentsFromList(existing['compartments'] as List);
    } else {
      seedCompartmentsFromList([
        {'label': 'Front Segment', 'capacity_kl': 10, 'price': 2500},
        {'label': 'Rear Segment', 'capacity_kl': 10, 'price': 2500},
      ]);
    }

    void applyCompartmentPreset(int count) {
      final total = double.tryParse(capCtrl.text.trim()) ?? 20.0;
      final effectiveTotal = total > 0 ? total : (count * 5.0);
      final rateKl = double.tryParse(ratePerKlCtrl.text.trim()) ?? 200.0;
      final each = double.parse((effectiveTotal / count).toStringAsFixed(2));
      double running = 0.0;
      final list = <Map<String, dynamic>>[];
      for (var i = 0; i < count; i++) {
        final kl = (i == count - 1)
            ? double.parse((effectiveTotal - running).toStringAsFixed(2))
            : each;
        running += kl;
        list.add({
          'label': 'Segment ${i + 1}',
          'capacity_kl': kl,
          if (billingMode == 'segment') 'price': (kl * rateKl).round(),
        });
      }
      seedCompartmentsFromList(list);
    }

    List<double> computeAllowedSubsetSums() {
      final nums = compRows
          .map((r) => double.tryParse(r.kl.text.trim()) ?? 0.0)
          .where((v) => v > 0)
          .toList();
      final sums = <double>{0.0};
      for (final q in nums) {
        for (final s in sums.toList()) {
          sums.add(double.parse((s + q).toStringAsFixed(2)));
        }
      }
      final positive = sums.where((v) => v > 0).toList()..sort();
      return positive;
    }

    bool isSaving = false;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final allowedSums = computeAllowedSubsetSums();
          final totalCompKl = compRows.fold<double>(
            0.0,
            (sum, r) => sum + (double.tryParse(r.kl.text.trim()) ?? 0.0),
          );
          final totalCompPrice = compRows.fold<double>(
            0.0,
            (sum, r) => sum + (double.tryParse(r.price.text.trim()) ?? 0.0),
          );

          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
            child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.90,
              ),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkCard : AppColors.lightCard,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
              ),
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isEdit ? 'Customize Vehicle, Product & Tanks' : 'Add Fleet Vehicle & Water Product',
                        style: AppTypography.section,
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            controller: noCtrl,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(
                              labelText: 'Vehicle Registration No *',
                              hintText: 'TN-33-TM-2001',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          // Vehicle Type Dropdown + Inline Add/Delete buttons right beside it!
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  value: type,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Vehicle Type *',
                                    border: OutlineInputBorder(),
                                  ),
                                  items: _vehicleTypes.map((t) {
                                    final c = (t['code'] ?? '').toString();
                                    final l = (t['label'] ?? c).toString();
                                    return DropdownMenuItem<String>(value: c, child: Text(l, overflow: TextOverflow.ellipsis));
                                  }).toList(),
                                  onChanged: (val) {
                                    if (val == null) return;
                                    final matched = _vehicleTypes.firstWhere(
                                      (t) => (t['code'] ?? '').toString() == val,
                                      orElse: () => <String, dynamic>{},
                                    );
                                    setSheetState(() {
                                      type = val;
                                      final defUnit = (matched['default_unit'] ?? '').toString();
                                      if (defUnit.isNotEmpty && !isEdit) {
                                        capacityUnit = defUnit;
                                      }
                                    });
                                  },
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton.filledTonal(
                                tooltip: 'Add New Vehicle Type',
                                onPressed: () async {
                                  final newCode = await _openAddVehicleTypeDialog(
                                    onCreated: (c) => setSheetState(() => type = c),
                                  );
                                  if (newCode != null && newCode.isNotEmpty) {
                                    setSheetState(() => type = newCode);
                                  }
                                },
                                icon: const Icon(Icons.add_rounded, size: 20),
                              ),
                              IconButton.outlined(
                                tooltip: 'Delete Selected Vehicle Type',
                                onPressed: () async {
                                  final matched = _vehicleTypes.firstWhere(
                                    (t) => (t['code'] ?? '').toString() == type,
                                    orElse: () => <String, dynamic>{},
                                  );
                                  final label = (matched['label'] ?? type).toString();
                                  final cnt = int.tryParse((matched['vehicles_count'] ?? 0).toString()) ?? 0;
                                  final deleted = await _confirmDeleteVehicleType(type, label, cnt);
                                  if (deleted && _vehicleTypes.isNotEmpty) {
                                    setSheetState(() {
                                      type = (_vehicleTypes.first['code'] ?? 'tanker').toString();
                                    });
                                  }
                                },
                                icon: const Icon(Icons.delete_outline_rounded, size: 20, color: AppColors.danger),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          const Text('Selling / Billing Method', style: AppTypography.label),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              ChoiceChip(
                                label: const Text('Sell Segment-Wise', style: TextStyle(fontSize: 11.5)),
                                selected: billingMode == 'segment',
                                onSelected: (_) => setSheetState(() {
                                  billingMode = 'segment';
                                  unloadMode = 'compartment_partial';
                                  allowCustomOverride = true;
                                }),
                              ),
                              ChoiceChip(
                                label: const Text('Full Load Flat', style: TextStyle(fontSize: 11.5)),
                                selected: billingMode == 'full_load',
                                onSelected: (_) => setSheetState(() => billingMode = 'full_load'),
                              ),
                              ChoiceChip(
                                label: const Text('Per KL / Litres', style: TextStyle(fontSize: 11.5)),
                                selected: billingMode == 'volume_kl',
                                onSelected: (_) => setSheetState(() => billingMode = 'volume_kl'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          const Text('Tank Compartments & Unload Mode', style: AppTypography.label),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              ChoiceChip(
                                label: const Text('Full Load Only (No Comps)', style: TextStyle(fontSize: 11.5)),
                                selected: unloadMode == 'full_load_only',
                                onSelected: (_) => setSheetState(() {
                                  unloadMode = 'full_load_only';
                                  allowCustomOverride = false;
                                }),
                              ),
                              ChoiceChip(
                                label: const Text('Compartments (2 / 3 / N Partial)', style: TextStyle(fontSize: 11.5)),
                                selected: unloadMode == 'compartment_partial',
                                onSelected: (_) => setSheetState(() {
                                  unloadMode = 'compartment_partial';
                                  allowCustomOverride = true;
                                }),
                              ),
                              ChoiceChip(
                                label: const Text('Custom Partial Unload', style: TextStyle(fontSize: 11.5)),
                                selected: unloadMode == 'custom_partial',
                                onSelected: (_) => setSheetState(() {
                                  unloadMode = 'custom_partial';
                                  allowCustomOverride = true;
                                }),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (unloadMode != 'compartment_partial') ...[
                            Row(
                              children: [
                                Expanded(
                                  flex: 2,
                                  child: TextField(
                                    controller: capCtrl,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    decoration: const InputDecoration(
                                      labelText: 'Total Capacity *',
                                      hintText: 'e.g. 20 or 10',
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: DropdownButtonFormField<String>(
                                    value: ['KL', 'CANS', 'LITERS'].contains(capacityUnit) ? capacityUnit : 'KL',
                                    decoration: const InputDecoration(
                                      labelText: 'Unit',
                                      border: OutlineInputBorder(),
                                    ),
                                    items: const [
                                      DropdownMenuItem(value: 'KL', child: Text('KL')),
                                      DropdownMenuItem(value: 'CANS', child: Text('CANS')),
                                      DropdownMenuItem(value: 'LITERS', child: Text('LITERS')),
                                    ],
                                    onChanged: (v) {
                                      if (v != null) setSheetState(() => capacityUnit = v);
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ] else ...[
                            Wrap(
                              spacing: 6,
                              children: [
                                for (final cnt in [2, 3, 4])
                                  ActionChip(
                                    label: Text('$cnt Compartments', style: const TextStyle(fontSize: 11.5)),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => setSheetState(() => applyCompartmentPreset(cnt)),
                                  ),
                                ActionChip(
                                  avatar: const Icon(Icons.add, size: 15),
                                  label: const Text('Add Comp', style: TextStyle(fontSize: 11.5)),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => setSheetState(() {
                                    compRows.add((
                                      label: TextEditingController(text: 'Segment ${compRows.length + 1}'),
                                      kl: TextEditingController(text: '5'),
                                      price: TextEditingController(text: ''),
                                    ));
                                  }),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            ...List.generate(compRows.length, (idx) {
                              final row = compRows[idx];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  children: [
                                    Expanded(
                                      flex: 4,
                                      child: TextField(
                                        controller: row.label,
                                        decoration: InputDecoration(
                                          labelText: 'Seg ${idx + 1} Name',
                                          border: const OutlineInputBorder(),
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      flex: 2,
                                      child: TextField(
                                        controller: row.kl,
                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        onChanged: (_) => setSheetState(() {}),
                                        decoration: const InputDecoration(
                                          labelText: 'KL',
                                          border: OutlineInputBorder(),
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      flex: 3,
                                      child: TextField(
                                        controller: row.price,
                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        onChanged: (_) => setSheetState(() {}),
                                        decoration: const InputDecoration(
                                          labelText: '₹ Price',
                                          border: OutlineInputBorder(),
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                    if (compRows.length > 2)
                                      IconButton(
                                        padding: EdgeInsets.zero,
                                        constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                                        onPressed: () => setSheetState(() => compRows.removeAt(idx)),
                                        icon: const Icon(Icons.delete_outline_rounded, size: 18, color: AppColors.danger),
                                      ),
                                  ],
                                ),
                              );
                            }),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: Colors.teal.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.teal.withValues(alpha: 0.3)),
                              ),
                              child: Text(
                                'Total: ${totalCompKl.toStringAsFixed(totalCompKl % 1 == 0 ? 0 : 1)} KL • Allowed: ${allowedSums.map((s) => "${s.toStringAsFixed(s % 1 == 0 ? 0 : 1)}KL").join(", ")}${totalCompPrice > 0 ? " • Segments Sum: ₹${totalCompPrice.toStringAsFixed(0)}" : ""}',
                                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.teal),
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Allow custom KL override on trips', style: TextStyle(fontSize: 13)),
                            subtitle: const Text('Turn OFF for strict full-load-only unload enforcement', style: TextStyle(fontSize: 11)),
                            value: allowCustomOverride,
                            onChanged: (v) => setSheetState(() => allowCustomOverride = v),
                          ),
                          const Divider(height: 18),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Connected Water Product & Rate', style: AppTypography.label),
                              TextButton.icon(
                                onPressed: () => setSheetState(() => createNewProduct = !createNewProduct),
                                icon: Icon(createNewProduct ? Icons.list_alt_rounded : Icons.add_box_outlined, size: 16),
                                label: Text(createNewProduct ? 'Pick Existing Product' : 'Create & Link Product', style: const TextStyle(fontSize: 12)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          if (!createNewProduct) ...[
                            DropdownButtonFormField<int?>(
                              value: selectedProductId,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Linked Water Product (optional)',
                                border: OutlineInputBorder(),
                              ),
                              items: [
                                const DropdownMenuItem<int?>(
                                  value: null,
                                  child: Text('Use Company Default Bulk Water'),
                                ),
                                ..._products.map((p) {
                                  final pid = int.tryParse((p['id'] ?? '').toString());
                                  final pname = (p['name'] ?? 'Product').toString();
                                  final pprice = (p['price'] ?? 0).toString();
                                  return DropdownMenuItem<int?>(
                                    value: pid,
                                    child: Text('$pname (₹$pprice)', overflow: TextOverflow.ellipsis),
                                  );
                                }),
                              ],
                              onChanged: (val) {
                                setSheetState(() {
                                  selectedProductId = val;
                                  if (val != null) {
                                    final prod = _products.firstWhere(
                                      (p) => int.tryParse((p['id'] ?? '').toString()) == val,
                                      orElse: () => <String, dynamic>{},
                                    );
                                    if (prod['rate_per_kl'] != null) {
                                      ratePerKlCtrl.text = prod['rate_per_kl'].toString();
                                    } else if (prod['price'] != null && (prod['billing_mode'] ?? 'volume_kl') == 'volume_kl') {
                                      ratePerKlCtrl.text = prod['price'].toString();
                                    }
                                    if (prod['full_load_price'] != null) {
                                      fullLoadRateCtrl.text = prod['full_load_price'].toString();
                                    }
                                    if (prod['billing_mode'] != null) {
                                      billingMode = prod['billing_mode'].toString();
                                    }
                                    if (prod['segments'] is List && (prod['segments'] as List).isNotEmpty) {
                                      unloadMode = (prod['unload_mode'] ?? 'compartment_partial').toString();
                                      allowCustomOverride = unloadMode != 'full_load_only';
                                      seedCompartmentsFromList(prod['segments'] as List);
                                    }
                                    if (prod['total_volume_kl'] != null) {
                                      capCtrl.text = prod['total_volume_kl'].toString();
                                    }
                                  }
                                });
                              },
                            ),
                          ] else ...[
                            TextField(
                              controller: newProdNameCtrl,
                              decoration: const InputDecoration(
                                labelText: 'New Linked Water Product Name *',
                                hintText: 'e.g. Bulk RO Tanker Water 20KL',
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: newProdHsnCtrl,
                              decoration: const InputDecoration(
                                labelText: 'HSN Code (GST)',
                                hintText: '22019090',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: ratePerKlCtrl,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: const InputDecoration(
                                    labelText: 'Rate per KL (₹)',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  controller: fullLoadRateCtrl,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: const InputDecoration(
                                    labelText: 'Full-Load Flat Price (₹ opt)',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<int?>(
                            value: selectedDriverId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Default HRM Driver (optional)',
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              const DropdownMenuItem<int?>(
                                value: null,
                                child: Text('Unassigned (Assign per order)'),
                              ),
                              ..._drivers.map((d) {
                                final did = int.tryParse((d['id'] ?? '').toString());
                                return DropdownMenuItem<int?>(
                                  value: did,
                                  child: Text('${d['name']} (${d['status_label'] ?? "Driver"})', overflow: TextOverflow.ellipsis),
                                );
                              }),
                            ],
                            onChanged: (val) => setSheetState(() => selectedDriverId = val),
                          ),
                          const SizedBox(height: 16),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: isSaving
                          ? null
                          : () async {
                              final regNo = noCtrl.text.trim().toUpperCase();
                              if (regNo.isEmpty) {
                                _showSnack('Enter vehicle registration number', isError: true);
                                return;
                              }
                              setSheetState(() => isSaving = true);

                              final effectiveCap = unloadMode == 'compartment_partial'
                                  ? totalCompKl
                                  : (double.tryParse(capCtrl.text.trim()) ?? 0.0);
                              final compsPayload = unloadMode == 'compartment_partial'
                                  ? compRows
                                      .map((r) {
                                        final klVal = double.tryParse(r.kl.text.trim()) ?? 0.0;
                                        final pVal = double.tryParse(r.price.text.trim());
                                        return <String, dynamic>{
                                          'label': r.label.text.trim(),
                                          'volume_kl': klVal,
                                          'capacity_kl': klVal,
                                          if (pVal != null && pVal > 0) 'price': pVal,
                                        };
                                      })
                                      .where((m) => (m['capacity_kl'] as double) > 0)
                                      .toList()
                                  : <Map<String, dynamic>>[];

                              final payload = <String, dynamic>{
                                'vehicle_number': regNo,
                                'vehicle_type': type,
                                'capacity_value': effectiveCap,
                                'capacity_unit': unloadMode == 'compartment_partial' ? 'KL' : capacityUnit,
                                'unload_mode': unloadMode,
                                'billing_mode': billingMode,
                                'has_compartments': unloadMode == 'compartment_partial',
                                'allow_custom_qty_override': allowCustomOverride,
                                if (unloadMode == 'compartment_partial') 'compartments': compsPayload,
                                if (ratePerKlCtrl.text.trim().isNotEmpty)
                                  'rate_per_kl': double.tryParse(ratePerKlCtrl.text.trim()),
                                if (fullLoadRateCtrl.text.trim().isNotEmpty)
                                  'full_load_rate': double.tryParse(fullLoadRateCtrl.text.trim()),
                                if (createNewProduct && newProdNameCtrl.text.trim().isNotEmpty)
                                  'new_product': {
                                    'name': newProdNameCtrl.text.trim(),
                                    'price': double.tryParse(fullLoadRateCtrl.text.trim()) ??
                                        (totalCompPrice > 0 ? totalCompPrice : (double.tryParse(ratePerKlCtrl.text.trim()) ?? 180.0)),
                                    'hsn_code': newProdHsnCtrl.text.trim(),
                                    'billing_mode': billingMode,
                                    'unload_mode': unloadMode,
                                    if (fullLoadRateCtrl.text.trim().isNotEmpty)
                                      'full_load_price': double.tryParse(fullLoadRateCtrl.text.trim()),
                                    if (compsPayload.isNotEmpty) 'segments': compsPayload,
                                  }
                                else
                                  'default_product_id': selectedProductId,
                                'driver_employee_id': selectedDriverId,
                              };

                              final client = ref.read(apiClientProvider);
                              final res = isEdit && vehicleId != null
                                  ? await client.put(
                                      ApiEndpoints.waterVehicleById(vehicleId),
                                      data: payload,
                                      fromJson: (d) => d,
                                    )
                                  : await client.post(
                                      ApiEndpoints.waterVehicles,
                                      data: payload,
                                      fromJson: (d) => d,
                                    );

                              if (!ctx.mounted) return;
                              if (res.isSuccess) {
                                Navigator.pop(ctx);
                                _showSnack(isEdit ? "Vehicle '$regNo' updated!" : "Vehicle '$regNo' created!");
                                await _loadData();
                              } else {
                                setSheetState(() => isSaving = false);
                                _showSnack(res.failureOrNull?.message ?? 'Failed to save vehicle', isError: true);
                              }
                            },
                      icon: isSaving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.check_rounded),
                      label: Text(isSaving ? 'Saving...' : (isEdit ? 'Save Customizations' : 'Save Vehicle & Link Product')),
                      style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _openAddDriverDialog() {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final licCtrl = TextEditingController();
    final rateCtrl = TextEditingController(text: '50');
    String vehicleType = _vehicleTypes.isNotEmpty ? (_vehicleTypes.first['code'] ?? 'truck').toString() : 'truck';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          title: const Text('Add Driver in HRM Staff'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Driver Full Name *')),
                const SizedBox(height: 10),
                TextField(controller: phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone Number *')),
                const SizedBox(height: 10),
                TextField(controller: licCtrl, decoration: const InputDecoration(labelText: 'Driving License No')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: vehicleType,
                  items: [
                    ..._vehicleTypes.map((t) => DropdownMenuItem<String>(
                          value: (t['code'] ?? '').toString(),
                          child: Text((t['label'] ?? t['code'] ?? '').toString()),
                        )),
                    const DropdownMenuItem(value: 'both', child: Text('All Fleet Types')),
                  ],
                  onChanged: (val) {
                    if (val != null) setDialogState(() => vehicleType = val);
                  },
                  decoration: const InputDecoration(labelText: 'Assigned Vehicle Capability'),
                ),
                const SizedBox(height: 10),
                TextField(controller: rateCtrl, decoration: const InputDecoration(labelText: 'Trip Allowance Rate (₹/trip)')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: () async {
                final client = ref.read(apiClientProvider);
                await client.post(
                  ApiEndpoints.hrmDrivers,
                  data: {
                    'name': nameCtrl.text.trim(),
                    'phone': phoneCtrl.text.trim(),
                    'license_number': licCtrl.text.trim(),
                    'assigned_vehicle_type': vehicleType,
                    'driver_allowance_rate': double.tryParse(rateCtrl.text) ?? 50,
                  },
                  fromJson: (d) => d,
                );
                if (ctx.mounted) Navigator.pop(ctx);
                _loadData();
              },
              child: const Text('Save Driver'),
            ),
          ],
        ),
      ),
    );
  }

  void _openAssignVehicleDialog(int orderId) {
    int? selectedVehId = _vehicles.isNotEmpty ? _vehicles.first['id'] as int : null;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          title: const Text('Step 1: Assign Vehicle to Order'),
          content: DropdownButtonFormField<int>(
            value: selectedVehId,
            items: _vehicles.map((v) {
              return DropdownMenuItem<int>(
                value: v['id'] as int,
                child: Text('${v['vehicle_number']} (${v['vehicle_type']})'),
              );
            }).toList(),
            onChanged: (val) => setDialogState(() => selectedVehId = val),
            decoration: const InputDecoration(labelText: 'Choose Fleet Vehicle'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: selectedVehId == null
                  ? null
                  : () async {
                      final res = await _apiService.assignVehicleToOrder(
                        orderId: orderId,
                        vehicleId: selectedVehId!,
                        orderType: 'can',
                      );
                      if (ctx.mounted) Navigator.pop(ctx);
                      _showSnack(res['message']?.toString() ?? 'Vehicle assigned');
                      _loadData();
                    },
              child: const Text('Assign Vehicle'),
            ),
          ],
        ),
      ),
    );
  }

  void _openAssignDriverDialog(int orderId) {
    int? selectedDriverId = _drivers.isNotEmpty ? _drivers.first['id'] as int : null;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          title: const Text('Step 2: Assign Available Driver'),
          content: DropdownButtonFormField<int>(
            value: selectedDriverId,
            items: _drivers.map((d) {
              return DropdownMenuItem<int>(
                value: d['id'] as int,
                child: Text('${d['name']} (${d['status_label']})'),
              );
            }).toList(),
            onChanged: (val) => setDialogState(() => selectedDriverId = val),
            decoration: const InputDecoration(labelText: 'Choose HRM Driver'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: selectedDriverId == null
                  ? null
                  : () async {
                      final res = await _apiService.assignDriverToOrder(
                        orderId: orderId,
                        driverId: selectedDriverId!,
                        orderType: 'can',
                      );
                      if (ctx.mounted) Navigator.pop(ctx);
                      _showSnack(res['message']?.toString() ?? 'Driver assigned');
                      _loadData();
                    },
              child: const Text('Assign Driver'),
            ),
          ],
        ),
      ),
    );
  }
}
