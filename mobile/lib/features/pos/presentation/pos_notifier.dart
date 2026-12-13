import 'dart:math' show max;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_result.dart';
import '../../../core/providers.dart';
import '../data/pos_repository.dart';
import '../domain/pos_models.dart';

final posRepositoryProvider = Provider<PosRepository>((ref) {
  final authKey = ref.watch(authNotifierProvider.select((s) => (
        userId: s.user?.id,
        companyId: s.activeCompany?.id,
        branchId: s.activeBranch?.id,
      )));
  return PosRepository(
    ref.watch(apiClientProvider),
    ref.watch(localDatabaseProvider),
    activeCompanyId: authKey.companyId,
    activeBranchId: authKey.branchId,
  );
});

@immutable
class PosBillTabDraft {
  final String id;
  final String label;
  final String orderType;
  final int? selectedWarehouseId;
  final int? selectedCustomerId;
  final int? selectedTableId;
  final String priceTier;
  final double orderDiscount;
  final double packingCharge;
  final bool autoRoundOff;
  final bool kotFirstMode;
  final int? resumingOrderId;
  final List<PosCartItem> cart;

  const PosBillTabDraft({
    required this.id,
    required this.label,
    this.orderType = 'takeaway',
    this.selectedWarehouseId,
    this.selectedCustomerId,
    this.selectedTableId,
    this.priceTier = 'Retail MRP',
    this.orderDiscount = 0,
    this.packingCharge = 0,
    this.autoRoundOff = false,
    this.kotFirstMode = false,
    this.resumingOrderId,
    this.cart = const [],
  });

  int get totalItemsCount =>
      cart.fold<int>(0, (sum, item) => sum + (item.qty < 1 ? 1 : item.qty.round()));

  double get subtotal => cart.fold<double>(0, (sum, item) => sum + item.lineTotal);

  double get grandTotal {
    final pre = (subtotal - orderDiscount + packingCharge).clamp(0.0, double.infinity);
    final round = autoRoundOff ? (pre.roundToDouble() - pre) : 0.0;
    return (pre + round).clamp(0.0, double.infinity);
  }
}

@immutable
class PosTerminalState {
  static const Map<String, double> priceTierMultipliers = {
    'Retail MRP': 1.0,
    'Wholesale': 0.88,
    'Staff Rate': 0.60,
    'Online Aggregator': 1.15,
  };

  final bool isLoading;
  final bool isSubmitting;
  final bool isFromCache;
  final String? errorMessage;
  final PosBootstrapData? bootstrap;
  final PosShift? activeShift;
  final String orderType;
  final int? selectedWarehouseId;
  final int? selectedCustomerId;
  final int? selectedTableId;
  final int? selectedCategoryId;
  final String searchQuery;
  final double orderDiscount;
  final double packingCharge;
  final bool autoRoundOff;
  final bool kotFirstMode;
  final String priceTier;
  final int? resumingOrderId;
  final List<PosCartItem> cart;
  final PosOrderSummary? lastReceipt;
  final List<PosBillTabDraft> billTabs;
  final int activeBillTabIndex;

  const PosTerminalState({
    this.isLoading = true,
    this.isSubmitting = false,
    this.isFromCache = false,
    this.errorMessage,
    this.bootstrap,
    this.activeShift,
    this.orderType = 'takeaway',
    this.selectedWarehouseId,
    this.selectedCustomerId,
    this.selectedTableId,
    this.selectedCategoryId,
    this.searchQuery = '',
    this.orderDiscount = 0,
    this.packingCharge = 0,
    this.autoRoundOff = false,
    this.kotFirstMode = false,
    this.priceTier = 'Retail MRP',
    this.resumingOrderId,
    this.cart = const [],
    this.lastReceipt,
    this.billTabs = const [PosBillTabDraft(id: 'bill_1', label: 'Bill #1')],
    this.activeBillTabIndex = 0,
  });

  double get tierMultiplier => priceTierMultipliers[priceTier] ?? 1.0;

  double priceForProduct(PosProduct product) {
    return double.parse((product.price * tierMultiplier).toStringAsFixed(2));
  }

  double get subtotal => cart.fold<double>(0, (sum, item) => sum + item.lineTotal);
  double get preRoundGrandTotal => (subtotal - orderDiscount + packingCharge).clamp(0, double.infinity);
  double get roundOffAmount => autoRoundOff ? (preRoundGrandTotal.roundToDouble() - preRoundGrandTotal) : 0.0;
  double get grandTotal => (preRoundGrandTotal + roundOffAmount).clamp(0, double.infinity);
  int get totalItemsCount => cart.fold<int>(0, (sum, item) => sum + (item.qty < 1 ? 1 : item.qty.round()));
  double get totalUnitsCount => cart.fold<double>(0, (sum, item) => sum + item.qty);

  PosPartyOption? get selectedCustomer {
    final list = bootstrap?.customers ?? const <PosPartyOption>[];
    final targetId = selectedCustomerId ?? bootstrap?.defaultCustomerId;
    if (targetId == null) return null;
    for (final c in list) {
      if (c.id == targetId) return c;
    }
    return null;
  }

  double customerCreditShortfall(double paidAmount) {
    final customer = selectedCustomer;
    if (customer == null || customer.creditLimit <= 0) return 0;
    final addedCredit = max(0.0, grandTotal - paidAmount);
    if (addedCredit <= 0.01) return 0;
    final projectedDue = customer.dueAmount + addedCredit;
    return projectedDue > customer.creditLimit ? (projectedDue - customer.creditLimit) : 0;
  }

  bool isCreditBlocked(double paidAmount) => customerCreditShortfall(paidAmount) > 0.01;

  List<PosProduct> get filteredProducts {
    final all = bootstrap?.products ?? const [];
    final q = searchQuery.trim().toLowerCase();
    return all.where((p) {
      if (selectedCategoryId != null && p.categoryId != selectedCategoryId) {
        return false;
      }
      if (q.isNotEmpty) {
        return p.name.toLowerCase().contains(q) || p.code.toLowerCase().contains(q);
      }
      return true;
    }).toList();
  }

  PosTerminalState copyWith({
    bool? isLoading,
    bool? isSubmitting,
    bool? isFromCache,
    String? errorMessage,
    bool clearError = false,
    PosBootstrapData? bootstrap,
    PosShift? activeShift,
    bool clearShift = false,
    String? orderType,
    int? selectedWarehouseId,
    int? selectedCustomerId,
    int? selectedTableId,
    bool clearTable = false,
    int? selectedCategoryId,
    bool clearCategory = false,
    String? searchQuery,
    double? orderDiscount,
    double? packingCharge,
    bool? autoRoundOff,
    bool? kotFirstMode,
    String? priceTier,
    int? resumingOrderId,
    bool clearResumingOrder = false,
    List<PosCartItem>? cart,
    PosOrderSummary? lastReceipt,
    bool clearReceipt = false,
    List<PosBillTabDraft>? billTabs,
    int? activeBillTabIndex,
  }) {
    return PosTerminalState(
      isLoading: isLoading ?? this.isLoading,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      isFromCache: isFromCache ?? this.isFromCache,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      bootstrap: bootstrap ?? this.bootstrap,
      activeShift: clearShift ? null : (activeShift ?? this.activeShift),
      orderType: orderType ?? this.orderType,
      selectedWarehouseId: selectedWarehouseId ?? this.selectedWarehouseId,
      selectedCustomerId: selectedCustomerId ?? this.selectedCustomerId,
      selectedTableId: clearTable ? null : (selectedTableId ?? this.selectedTableId),
      selectedCategoryId: clearCategory ? null : (selectedCategoryId ?? this.selectedCategoryId),
      searchQuery: searchQuery ?? this.searchQuery,
      orderDiscount: orderDiscount ?? this.orderDiscount,
      packingCharge: packingCharge ?? this.packingCharge,
      autoRoundOff: autoRoundOff ?? this.autoRoundOff,
      kotFirstMode: kotFirstMode ?? this.kotFirstMode,
      priceTier: priceTier ?? this.priceTier,
      resumingOrderId: clearResumingOrder ? null : (resumingOrderId ?? this.resumingOrderId),
      cart: cart ?? this.cart,
      lastReceipt: clearReceipt ? null : (lastReceipt ?? this.lastReceipt),
      billTabs: billTabs ?? this.billTabs,
      activeBillTabIndex: activeBillTabIndex ?? this.activeBillTabIndex,
    );
  }
}

class PosNotifier extends StateNotifier<PosTerminalState> {
  final PosRepository _repo;
  final Ref _ref;
  int _billSeq = 1;

  PosNotifier(this._repo, this._ref) : super(const PosTerminalState());

  List<PosBillTabDraft> _snapshotCurrentTab({List<PosBillTabDraft>? base}) {
    final list = List<PosBillTabDraft>.from(base ?? state.billTabs);
    if (list.isEmpty) {
      list.add(const PosBillTabDraft(id: 'bill_1', label: 'Bill #1'));
    }
    final idx = state.activeBillTabIndex.clamp(0, list.length - 1);
    final prev = list[idx];
    list[idx] = PosBillTabDraft(
      id: prev.id,
      label: prev.label,
      orderType: state.orderType,
      selectedWarehouseId: state.selectedWarehouseId,
      selectedCustomerId: state.selectedCustomerId,
      selectedTableId: state.selectedTableId,
      priceTier: state.priceTier,
      orderDiscount: state.orderDiscount,
      packingCharge: state.packingCharge,
      autoRoundOff: state.autoRoundOff,
      kotFirstMode: state.kotFirstMode,
      resumingOrderId: state.resumingOrderId,
      cart: List<PosCartItem>.from(state.cart),
    );
    return list;
  }

  void _applyDraft(PosBillTabDraft draft, List<PosBillTabDraft> tabs, int index) {
    state = state.copyWith(
      orderType: draft.orderType,
      selectedWarehouseId: draft.selectedWarehouseId ?? state.selectedWarehouseId,
      selectedCustomerId: draft.selectedCustomerId ?? state.bootstrap?.defaultCustomerId,
      selectedTableId: draft.selectedTableId,
      clearTable: draft.selectedTableId == null,
      priceTier: draft.priceTier,
      orderDiscount: draft.orderDiscount,
      packingCharge: draft.packingCharge,
      autoRoundOff: draft.autoRoundOff,
      kotFirstMode: draft.kotFirstMode,
      resumingOrderId: draft.resumingOrderId,
      clearResumingOrder: draft.resumingOrderId == null,
      cart: List<PosCartItem>.from(draft.cart),
      billTabs: tabs,
      activeBillTabIndex: index,
      clearError: true,
    );
  }

  void createNewBillTab() {
    final tabs = _snapshotCurrentTab();
    _billSeq += 1;
    final fresh = PosBillTabDraft(
      id: 'bill_${DateTime.now().microsecondsSinceEpoch}_$_billSeq',
      label: 'Bill #$_billSeq',
      orderType: 'takeaway',
      selectedWarehouseId: state.selectedWarehouseId,
      selectedCustomerId: state.bootstrap?.defaultCustomerId,
    );
    tabs.add(fresh);
    _applyDraft(fresh, tabs, tabs.length - 1);
  }

  void switchBillTab(int index) {
    final tabs = _snapshotCurrentTab();
    if (index < 0 || index >= tabs.length || index == state.activeBillTabIndex) return;
    _applyDraft(tabs[index], tabs, index);
  }

  void closeBillTab(int index) {
    final tabs = _snapshotCurrentTab();
    if (tabs.length <= 1) {
      clearCart();
      return;
    }
    if (index < 0 || index >= tabs.length) return;
    tabs.removeAt(index);
    int nextIdx = state.activeBillTabIndex;
    if (index < nextIdx || nextIdx >= tabs.length) {
      nextIdx = (nextIdx - 1).clamp(0, tabs.length - 1);
    }
    _applyDraft(tabs[nextIdx], tabs, nextIdx);
  }

  Future<void> loadBootstrap({int? warehouseId, bool resetSelection = false}) async {
    state = state.copyWith(isLoading: true, clearError: true);
    final requestedWhId = resetSelection ? warehouseId : (warehouseId ?? state.selectedWarehouseId);
    final res = await _repo.fetchBootstrap(warehouseId: requestedWhId);
    switch (res) {
      case ApiSuccess<PosBootstrapData>(data: final data, isFromCache: final cached):
        final validWarehouses = data.warehouses;
        final currentWhId = resetSelection ? data.activeWarehouseId : (state.selectedWarehouseId ?? data.activeWarehouseId);
        final resolvedWhId = validWarehouses.any((w) => w.id == currentWhId)
            ? currentWhId
            : (data.activeWarehouseId ?? (validWarehouses.isNotEmpty ? validWarehouses.first.id : null));
        state = state.copyWith(
          isLoading: false,
          isFromCache: cached,
          bootstrap: data,
          activeShift: data.shift,
          clearShift: data.shift == null,
          selectedWarehouseId: resolvedWhId,
          selectedCustomerId: state.selectedCustomerId ?? data.defaultCustomerId,
        );
      case ApiFailure<PosBootstrapData>(failure: final f):
        state = state.copyWith(
          isLoading: false,
          errorMessage: f.message,
        );
    }
  }

  Future<void> selectWarehouse(int warehouseId) async {
    state = state.copyWith(selectedWarehouseId: warehouseId, clearError: true);
    await loadBootstrap(warehouseId: warehouseId);
  }

  void setCategory(int? categoryId) {
    state = state.copyWith(
      selectedCategoryId: categoryId,
      clearCategory: categoryId == null,
    );
  }

  void setSearchQuery(String q) {
    state = state.copyWith(searchQuery: q);
  }

  void setOrderType(String orderType) {
    state = state.copyWith(
      orderType: orderType,
      clearTable: orderType != 'dine_in',
    );
  }

  void setTable(int? tableId) {
    state = state.copyWith(
      selectedTableId: tableId,
      clearTable: tableId == null,
      orderType: tableId != null ? 'dine_in' : state.orderType,
    );
  }

  void setCustomer(int? customerId) {
    state = state.copyWith(selectedCustomerId: customerId);
  }

  void setOrderDiscount(double discount) {
    state = state.copyWith(orderDiscount: discount.clamp(0, state.subtotal));
  }

  void setPackingCharge(double charge) {
    state = state.copyWith(packingCharge: charge.clamp(0, 99999));
  }

  void setAutoRoundOff(bool enabled) {
    state = state.copyWith(autoRoundOff: enabled);
  }

  void setKotFirstMode(bool enabled) {
    state = state.copyWith(kotFirstMode: enabled);
  }

  void setPriceTier(String tier) {
    final multiplier = PosTerminalState.priceTierMultipliers[tier] ?? 1.0;
    final repricedCart = state.cart.map((item) {
      final tierPrice = double.parse((item.product.price * multiplier).toStringAsFixed(2));
      return tier == 'Retail MRP'
          ? item.copyWith(clearUnitPriceOverride: true)
          : item.copyWith(unitPriceOverride: tierPrice);
    }).toList();
    state = state.copyWith(
      priceTier: tier,
      cart: repricedCart,
      clearError: true,
    );
  }

  void addProduct(PosProduct product, {double qty = 1.0, String? note}) {
    final current = List<PosCartItem>.from(state.cart);
    final idx = current.indexWhere((c) => c.product.id == product.id);
    final tierPrice = state.priceForProduct(product);
    final override = (tierPrice - product.price).abs() > 0.001 ? tierPrice : null;
    if (idx >= 0) {
      final existing = current[idx];
      current[idx] = existing.copyWith(
        qty: double.parse((existing.qty + qty).toStringAsFixed(2)),
        note: (note != null && note.trim().isNotEmpty) ? note.trim() : existing.note,
      );
    } else {
      current.add(
        PosCartItem(
          product: product,
          qty: double.parse(qty.toStringAsFixed(2)),
          unitPriceOverride: override,
          note: (note != null && note.trim().isNotEmpty) ? note.trim() : null,
        ),
      );
    }
    state = state.copyWith(cart: current, clearError: true);
  }

  bool addByBarcodeOrQuery(String rawInput) {
    final q = rawInput.trim().toLowerCase();
    if (q.isEmpty) return false;
    final all = state.bootstrap?.products ?? const <PosProduct>[];
    PosProduct? match;
    for (final p in all) {
      if (p.code.toLowerCase() == q) {
        match = p;
        break;
      }
    }
    match ??= all.cast<PosProduct?>().firstWhere(
          (p) => p != null && p.name.toLowerCase() == q,
          orElse: () => null,
        );
    if (match == null) {
      final filtered = all.where((p) {
        if (state.selectedCategoryId != null && p.categoryId != state.selectedCategoryId) {
          return false;
        }
        return p.name.toLowerCase().contains(q) || p.code.toLowerCase().contains(q);
      }).toList();
      if (filtered.length == 1) {
        match = filtered.first;
      }
    }
    if (match == null) return false;
    addProduct(match);
    state = state.copyWith(searchQuery: '');
    return true;
  }

  void incrementItem(int productId) {
    final current = List<PosCartItem>.from(state.cart);
    final idx = current.indexWhere((c) => c.product.id == productId);
    if (idx >= 0) {
      current[idx] = current[idx].copyWith(qty: double.parse((current[idx].qty + 1).toStringAsFixed(2)));
      state = state.copyWith(cart: current);
    }
  }

  void decrementItem(int productId) {
    final current = List<PosCartItem>.from(state.cart);
    final idx = current.indexWhere((c) => c.product.id == productId);
    if (idx >= 0) {
      if (current[idx].qty > 1.0) {
        current[idx] = current[idx].copyWith(qty: double.parse((current[idx].qty - 1).toStringAsFixed(2)));
      } else {
        current.removeAt(idx);
      }
      state = state.copyWith(cart: current);
    }
  }

  void setItemQuantity(int productId, double qty) {
    final current = List<PosCartItem>.from(state.cart);
    final idx = current.indexWhere((c) => c.product.id == productId);
    if (idx < 0) return;
    if (qty <= 0.001) {
      current.removeAt(idx);
    } else {
      current[idx] = current[idx].copyWith(qty: double.parse(qty.toStringAsFixed(2)));
    }
    state = state.copyWith(cart: current, clearError: true);
  }

  void setItemNote(int productId, String? note) {
    final current = List<PosCartItem>.from(state.cart);
    final idx = current.indexWhere((c) => c.product.id == productId);
    if (idx < 0) return;
    final clean = note?.trim();
    current[idx] = current[idx].copyWith(
      note: (clean == null || clean.isEmpty) ? null : clean,
      clearNote: clean == null || clean.isEmpty,
    );
    state = state.copyWith(cart: current);
  }

  void setItemPriceAndModifiers(
    int productId, {
    double? qty,
    double? unitPriceOverride,
    String? note,
  }) {
    final current = List<PosCartItem>.from(state.cart);
    final idx = current.indexWhere((c) => c.product.id == productId);
    if (idx < 0) return;
    if (qty != null && qty <= 0.001) {
      current.removeAt(idx);
    } else {
      final cleanNote = note?.trim();
      current[idx] = current[idx].copyWith(
        qty: qty != null ? double.parse(qty.toStringAsFixed(2)) : null,
        unitPriceOverride: unitPriceOverride,
        note: (cleanNote == null || cleanNote.isEmpty) ? null : cleanNote,
        clearNote: note != null && (cleanNote == null || cleanNote.isEmpty),
      );
    }
    state = state.copyWith(cart: current, clearError: true);
  }

  void clearCart() {
    state = state.copyWith(
      cart: const [],
      orderDiscount: 0,
      packingCharge: 0,
      clearTable: true,
      clearResumingOrder: true,
      clearError: true,
    );
  }

  /// Loads a held draft fetched from ERP `/api/v1/pos/orders/{id}` back into the cart.
  Future<bool> loadHeldOrder(int orderId) async {
    state = state.copyWith(isLoading: true, clearError: true);
    final res = await _repo.fetchOrderDetail(orderId);
    switch (res) {
      case ApiSuccess<PosOrderSummary>(data: final order):
        if (state.bootstrap == null) {
          await loadBootstrap();
        }
        final productsById = {
          for (final p in (state.bootstrap?.products ?? <PosProduct>[])) p.id: p,
        };
        final loadedCart = order.items.map((line) {
          final catalogProduct = productsById[line.productId] ??
              PosProduct(
                id: line.productId,
                name: line.productName,
                code: line.productCode,
                price: line.netUnitPrice,
              );
          return PosCartItem(
            product: catalogProduct,
            qty: line.qty > 0 ? line.qty : 1.0,
            discount: line.discount,
            unitPriceOverride: line.netUnitPrice,
            note: line.note,
          );
        }).toList();

        state = state.copyWith(
          isLoading: false,
          resumingOrderId: order.id,
          orderType: order.orderType,
          selectedCustomerId: order.customerId ?? state.selectedCustomerId,
          selectedTableId: order.tableId,
          clearTable: order.tableId == null,
          cart: loadedCart,
          orderDiscount: 0,
          packingCharge: 0,
        );
        return true;
      case ApiFailure<PosOrderSummary>(failure: final f):
        state = state.copyWith(isLoading: false, errorMessage: f.message);
        return false;
    }
  }

  Future<ApiResult<PosOrderSummary>> submitOrder({
    required bool hold,
    required List<PosPaymentSplit> payments,
    String? paymentMethod,
    String? saleNote,
  }) async {
    if (state.cart.isEmpty) {
      return const ApiFailure(NetworkFailure(message: 'Cart is empty. Add items before submitting.'));
    }

    state = state.copyWith(isSubmitting: true, clearError: true);
    final res = await _repo.submitOrder(
      resumingOrderId: state.resumingOrderId,
      hold: hold,
      orderType: state.orderType,
      warehouseId: state.selectedWarehouseId ?? state.bootstrap?.activeWarehouseId,
      customerId: state.selectedCustomerId ?? state.bootstrap?.defaultCustomerId,
      billerId: state.bootstrap?.defaultBillerId,
      tableId: state.selectedTableId,
      cashRegisterId: state.activeShift?.id,
      orderDiscount: state.orderDiscount,
      shippingCost: state.packingCharge,
      roundOffAmount: double.parse(state.roundOffAmount.toStringAsFixed(2)),
      priceTier: state.priceTier,
      paymentMethod: paymentMethod,
      saleNote: saleNote,
      payments: payments,
      items: state.cart,
    );

    switch (res) {
      case ApiSuccess<PosOrderSummary>(data: final order):
        if (order.isOfflineQueued) {
          _ref.read(syncWorkerProvider).drainOutbox();
        }
        final tabs = List<PosBillTabDraft>.from(state.billTabs);
        if (tabs.length > 1) {
          final removeIdx = state.activeBillTabIndex.clamp(0, tabs.length - 1);
          tabs.removeAt(removeIdx);
          final nextIdx = removeIdx.clamp(0, tabs.length - 1);
          final nextDraft = tabs[nextIdx];
          state = state.copyWith(
            isSubmitting: false,
            lastReceipt: hold ? null : order,
            billTabs: tabs,
            activeBillTabIndex: nextIdx,
            orderType: nextDraft.orderType,
            selectedCustomerId: nextDraft.selectedCustomerId ?? state.bootstrap?.defaultCustomerId,
            selectedTableId: nextDraft.selectedTableId,
            clearTable: nextDraft.selectedTableId == null,
            priceTier: nextDraft.priceTier,
            orderDiscount: nextDraft.orderDiscount,
            packingCharge: nextDraft.packingCharge,
            autoRoundOff: nextDraft.autoRoundOff,
            kotFirstMode: nextDraft.kotFirstMode,
            resumingOrderId: nextDraft.resumingOrderId,
            clearResumingOrder: nextDraft.resumingOrderId == null,
            cart: List<PosCartItem>.from(nextDraft.cart),
          );
        } else {
          state = state.copyWith(
            isSubmitting: false,
            cart: const [],
            orderDiscount: 0,
            packingCharge: 0,
            clearTable: true,
            clearResumingOrder: true,
            lastReceipt: hold ? null : order,
          );
        }
        if (!order.isOfflineQueued) {
          await loadBootstrap();
        }
      case ApiFailure<PosOrderSummary>(failure: final f):
        state = state.copyWith(isSubmitting: false, errorMessage: f.message);
    }
    return res;
  }

  Future<ApiResult<PosShift>> openShift({required double cashInHand}) async {
    final res = await _repo.openShift(
      cashInHand: cashInHand,
      warehouseId: state.selectedWarehouseId ?? state.bootstrap?.activeWarehouseId,
    );
    if (res is ApiSuccess<PosShift>) {
      state = state.copyWith(activeShift: res.data);
      await loadBootstrap();
    }
    return res;
  }

  Future<ApiResult<PosShift>> closeShift({required double actualCash, String? note}) async {
    final res = await _repo.closeShift(
      actualCash: actualCash,
      cashRegisterId: state.activeShift?.id,
      warehouseId: state.selectedWarehouseId ?? state.bootstrap?.activeWarehouseId,
      note: note,
    );
    if (res is ApiSuccess<PosShift>) {
      state = state.copyWith(clearShift: true);
      await loadBootstrap();
    }
    return res;
  }
}

final posNotifierProvider = StateNotifierProvider<PosNotifier, PosTerminalState>((ref) {
  ref.watch(authNotifierProvider.select((s) => (
        userId: s.user?.id,
        companyId: s.activeCompany?.id,
        branchId: s.activeBranch?.id,
      )));
  return PosNotifier(ref.watch(posRepositoryProvider), ref);
});

