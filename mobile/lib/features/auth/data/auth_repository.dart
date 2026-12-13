import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/storage/secure_storage_service.dart';
import '../domain/auth_models.dart';

class AuthNotifier extends StateNotifier<AuthState> {
  final ApiClient _apiClient;
  final SecureStorageService _storage;
  final LocalDatabase? _localDb;

  AuthNotifier(this._apiClient, this._storage, {LocalDatabase? localDb})
      : _localDb = localDb,
        super(const AuthState()) {
    checkInitialAuth();
  }

  Future<void> checkInitialAuth() async {
    final token = await _storage.getToken();
    if (token == null || token.isEmpty) {
      state = state.copyWith(isLoading: false, isAuthenticated: false);
      return;
    }

    state = state.copyWith(isLoading: true, token: token);
    await refreshMe();
  }

  Future<bool> login({
    required String username,
    required String password,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    // Ensure no stale session headers/context from a prior account leak into login.
    final prevUsername = _storage.getUsername()?.trim().toLowerCase();
    final nextUsername = username.trim().toLowerCase();
    if (prevUsername != null && prevUsername.isNotEmpty && prevUsername != nextUsername) {
      await _storage.clearSession();
      await _localDb?.clearAll();
    }

    final loginResult = await _apiClient.post(
      ApiEndpoints.login,
      data: {
        'username': username.trim(),
        'email': username.trim(),
        'name': username.trim(),
        'password': password,
      },
      fromJson: (data) => data as Map<String, dynamic>,
    );

    if (loginResult.isFailure) {
      final failure = loginResult.failureOrNull;
      state = state.copyWith(
        isLoading: false,
        isAuthenticated: false,
        errorMessage: failure?.message ?? 'Login failed. Please check credentials.',
      );
      return false;
    }

    final rawData = loginResult.dataOrNull ?? <String, dynamic>{};
    if (rawData['success'] == false) {
      final message = rawData['message']?.toString() ?? 'Authentication failed.';
      state = state.copyWith(
        isLoading: false,
        isAuthenticated: false,
        errorMessage: message,
      );
      return false;
    }

    final data = rawData['data'] is Map<String, dynamic>
        ? rawData['data'] as Map<String, dynamic>
        : (rawData['data'] is Map ? Map<String, dynamic>.from(rawData['data'] as Map) : rawData);
    final token = data['token']?.toString() ??
        rawData['token']?.toString() ??
        data['access_token']?.toString() ??
        rawData['access_token']?.toString() ??
        '';
    if (token.isEmpty) {
      state = state.copyWith(
        isLoading: false,
        isAuthenticated: false,
        errorMessage: 'Invalid authentication response: Missing token.',
      );
      return false;
    }

    // Always clear previous session context & local DB cache on fresh login so branch-locked
    // users (e.g. Aran Cafe 2 vs Aran Cafe 1) never inherit stale active_branch_id or POS cache.
    await _storage.clearSession();
    await _localDb?.clearAll();

    final loginUserMap = data['user'] is Map
        ? Map<String, dynamic>.from(data['user'] as Map)
        : <String, dynamic>{};
    final loginUser = loginUserMap.isNotEmpty ? UserProfile.fromJson(loginUserMap) : state.user;
    final loginRoles = (data['roles'] as List<dynamic>? ?? [])
        .map((r) => r.toString())
        .toList();
    if (loginRoles.isEmpty && data['role'] != null) {
      loginRoles.add(data['role'].toString());
    }
    final loginPermissions = (data['permissions'] as List<dynamic>? ?? [])
        .map((p) => p.toString())
        .toList();
    final loginCompaniesJson = data['companies'] as List<dynamic>? ?? [];
    final loginCompanies = loginCompaniesJson
        .whereType<Map>()
        .map((c) => CompanyInfo.fromJson(Map<String, dynamic>.from(c)))
        .toList();
    final initialContext = await _resolveAndPersistContext(loginCompanies);

    if (loginUser != null) {
      await _storage.saveUserSession(
        token: token,
        userId: loginUser.id,
        username: loginUser.username.isNotEmpty ? loginUser.username : username.trim(),
        role: loginUser.role,
      );
    } else {
      await _storage.saveToken(token);
    }

    // Fetch /me before flipping isAuthenticated=true so GoRouter & background pollers
    // receive the complete user + companies + branches + FY context atomically.
    final meResult = await _apiClient.get(
      ApiEndpoints.me,
      fromJson: (d) => d as Map<String, dynamic>,
    );

    if (meResult.isFailure) {
      final failure = meResult.failureOrNull;
      if (failure?.isUnauthorized == true) {
        await logout();
        state = state.copyWith(
          isLoading: false,
          isAuthenticated: false,
          errorMessage: failure?.message ?? 'Session could not be verified. Please sign in again.',
        );
        return false;
      }

      final loginIsSuperAdmin = data['is_super_admin'] == true ||
          data['is_super_admin'] == 1 ||
          (loginUser?.isSuperAdminFlag ?? false) ||
          (loginUser?.roleId != null && loginUser!.roleId! <= 2);

      // Transient /me failure: still complete login cleanly using /mobile/login payload.
      state = AuthState(
        isAuthenticated: true,
        isLoading: false,
        token: token,
        user: loginUser,
        roles: loginRoles,
        permissions: loginPermissions,
        companies: loginCompanies,
        activeCompany: initialContext.company,
        activeBranch: initialContext.branch,
        activeFinancialYear: initialContext.fy,
        isSuperAdminFlag: loginIsSuperAdmin,
        errorMessage: null,
      );
      return true;
    }

    final meRaw = meResult.dataOrNull ?? <String, dynamic>{};
    await _applyMePayload(
      meRaw,
      tokenOverride: token,
      fallbackUser: loginUser,
      fallbackRoles: loginRoles,
      fallbackPermissions: loginPermissions,
      fallbackCompanies: loginCompanies,
    );
    return true;
  }

  List<CompanyInfo> _mergeCompanyLists(
    List<CompanyInfo> primary,
    List<CompanyInfo> fallback,
  ) {
    final byId = <int, CompanyInfo>{};
    for (final c in fallback) {
      byId[c.id] = c;
    }
    for (final c in primary) {
      final prev = byId[c.id];
      if (prev == null) {
        byId[c.id] = c;
      } else {
        byId[c.id] = c.mergedWithFallback(prev);
      }
    }
    return byId.values.toList();
  }

  Future<({CompanyInfo? company, BranchInfo? branch, FinancialYearInfo? fy})>
      _resolveAndPersistContext(List<CompanyInfo> companies) async {
    final savedCompanyId = _storage.getActiveCompanyId();
    CompanyInfo? activeComp;
    if (savedCompanyId != null) {
      activeComp = companies.cast<CompanyInfo?>().firstWhere(
            (c) => c?.id == savedCompanyId,
            orElse: () => companies.isNotEmpty ? companies.first : null,
          );
    } else if (companies.isNotEmpty) {
      activeComp = companies.first;
    }

    BranchInfo? activeBranch;
    FinancialYearInfo? activeFY;

    if (activeComp != null) {
      final savedBranchId = _storage.getActiveBranchId();
      if (savedBranchId != null) {
        activeBranch = activeComp.branches.cast<BranchInfo?>().firstWhere(
              (b) => b?.id == savedBranchId,
              orElse: () => activeComp?.branches.isNotEmpty == true ? activeComp?.branches.first : null,
            );
      } else if (activeComp.branches.isNotEmpty) {
        activeBranch = activeComp.branches.first;
      }

      final savedFYId = _storage.getActiveFinancialYearId();
      if (savedFYId != null) {
        activeFY = activeComp.financialYears.cast<FinancialYearInfo?>().firstWhere(
              (f) => f?.id == savedFYId,
              orElse: () => activeComp?.financialYears.isNotEmpty == true ? activeComp?.financialYears.first : null,
            );
      } else if (activeComp.financialYears.isNotEmpty) {
        activeFY = activeComp.financialYears.first;
      }

      await _storage.setActiveContext(
        companyId: activeComp.id,
        branchId: activeBranch?.id,
        financialYearId: activeFY?.id,
      );
    }

    return (company: activeComp, branch: activeBranch, fy: activeFY);
  }

  Future<void> syncCompaniesFromWorkspace(List<CompanyInfo> workspaceCompanies) async {
    if (workspaceCompanies.isEmpty) return;
    if (!state.isAdmin && state.companies.isNotEmpty) {
      // Never widen a branch-locked non-admin user's branches from workspace summary.
      return;
    }
    final merged = _mergeCompanyLists(state.companies, workspaceCompanies);
    final ctx = await _resolveAndPersistContext(merged);
    state = state.copyWith(
      companies: merged,
      activeCompany: ctx.company ?? state.activeCompany,
      activeBranch: ctx.branch ?? state.activeBranch,
      activeFinancialYear: ctx.fy ?? state.activeFinancialYear,
    );
  }

  Future<void> refreshMe() async {
    final result = await _apiClient.get(
      ApiEndpoints.me,
      fromJson: (data) => data as Map<String, dynamic>,
    );

    if (result.isFailure) {
      final failure = result.failureOrNull;
      if (failure?.isUnauthorized == true) {
        await logout();
      } else {
        state = state.copyWith(
          isLoading: false,
          errorMessage: failure?.message ?? 'Failed to retrieve profile',
        );
      }
      return;
    }

    final rawData = result.dataOrNull ?? <String, dynamic>{};
    await _applyMePayload(rawData);
  }

  Future<void> _applyMePayload(
    Map<String, dynamic> rawData, {
    String? tokenOverride,
    UserProfile? fallbackUser,
    List<String> fallbackRoles = const [],
    List<String> fallbackPermissions = const [],
    List<CompanyInfo> fallbackCompanies = const [],
  }) async {
    final data = rawData['data'] is Map<String, dynamic>
        ? rawData['data'] as Map<String, dynamic>
        : (rawData['data'] is Map ? Map<String, dynamic>.from(rawData['data'] as Map) : rawData);
    final userJson = data['user'] is Map
        ? Map<String, dynamic>.from(data['user'] as Map)
        : <String, dynamic>{};
    final user = userJson.isNotEmpty ? UserProfile.fromJson(userJson) : (fallbackUser ?? state.user);

    final roles = (data['roles'] as List<dynamic>? ?? [])
        .map((r) => r.toString())
        .toList();
    final effectiveRoles = roles.isNotEmpty
        ? roles
        : (fallbackRoles.isNotEmpty ? fallbackRoles : state.roles);

    final permissions = (data['permissions'] as List<dynamic>? ?? [])
        .map((p) => p.toString())
        .toList();
    final effectivePermissions = permissions.isNotEmpty
        ? permissions
        : (fallbackPermissions.isNotEmpty ? fallbackPermissions : state.permissions);

    final companiesJson = data['companies'] as List<dynamic>? ?? [];
    final parsedCompanies = companiesJson
        .whereType<Map>()
        .map((c) => CompanyInfo.fromJson(Map<String, dynamic>.from(c)))
        .toList();
    final companies = _mergeCompanyLists(
      parsedCompanies,
      fallbackCompanies.isNotEmpty ? fallbackCompanies : state.companies,
    );

    final activeModules = (data['active_modules'] as List<dynamic>? ?? [])
        .map((m) => m.toString())
        .toList();

    final capabilities = data['capabilities'] is Map
        ? Map<String, dynamic>.from(data['capabilities'] as Map)
        : Map<String, dynamic>.from(state.capabilities);
    if (data.containsKey('can_mark_team_attendance')) {
      capabilities['can_mark_team_attendance'] = data['can_mark_team_attendance'] == true;
    }
    if (data.containsKey('geofence_auto_enabled')) {
      capabilities['geofence_auto_enabled'] = data['geofence_auto_enabled'] == true;
    }

    final ctx = await _resolveAndPersistContext(companies);

    final effectiveToken = tokenOverride ?? state.token;
    if (user != null && effectiveToken != null && effectiveToken.isNotEmpty) {
      await _storage.saveUserSession(
        token: effectiveToken,
        userId: user.id,
        username: user.username.isNotEmpty ? user.username : user.name,
        role: user.role,
      );
    }

    final meIsSuperAdmin = data['is_super_admin'] == true ||
        data['is_super_admin'] == 1 ||
        userJson['is_super_admin'] == true ||
        userJson['is_super_admin'] == 1 ||
        (user?.isSuperAdminFlag ?? false) ||
        (user?.roleId != null && user!.roleId! <= 2) ||
        effectivePermissions.contains('*');

    state = state.copyWith(
      isAuthenticated: true,
      isLoading: false,
      token: effectiveToken,
      user: user,
      roles: effectiveRoles,
      permissions: effectivePermissions,
      companies: companies,
      activeCompany: ctx.company,
      activeBranch: ctx.branch,
      activeFinancialYear: ctx.fy,
      activeModules: activeModules,
      capabilities: capabilities,
      isSuperAdminFlag: meIsSuperAdmin,
      errorMessage: null,
    );
  }

  Future<void> switchCompany(CompanyInfo company, {BranchInfo? branch, FinancialYearInfo? fy}) async {
    final chosenBranch = branch ?? (company.branches.isNotEmpty ? company.branches.first : null);
    final chosenFY = fy ?? (company.financialYears.isNotEmpty ? company.financialYears.first : null);

    await _storage.setActiveContext(
      companyId: company.id,
      branchId: chosenBranch?.id,
      financialYearId: chosenFY?.id,
    );

    state = state.copyWith(
      activeCompany: company,
      activeBranch: chosenBranch,
      activeFinancialYear: chosenFY,
    );
  }

  /// Create a brand new company directly from the mobile phone and switch into it immediately.
  Future<CompanyInfo?> createCompany({
    required String name,
    required String industry,
    String? stateCode,
    String? taxRegistrationStatus,
    String? gstin,
    String? phone,
    String? email,
    String? address,
    String? city,
    String? pincode,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    final payload = <String, dynamic>{
      'name': name,
      'legal_name': name,
      'trade_name': name,
      'industry': industry,
      'state_code': stateCode ?? '33',
      'tax_registration_status': taxRegistrationStatus ?? 'unregistered',
      'switch_active': true,
      if (gstin != null && gstin.trim().isNotEmpty) 'gstin': gstin.trim().toUpperCase(),
      if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
      if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
      if (address != null && address.trim().isNotEmpty) 'address': address.trim(),
      if (city != null && city.trim().isNotEmpty) 'city': city.trim(),
      if (pincode != null && pincode.trim().isNotEmpty) 'pincode': pincode.trim(),
    };

    final result = await _apiClient.post(
      ApiEndpoints.companies,
      data: payload,
      fromJson: (data) => data as Map<String, dynamic>,
    );

    if (result.isFailure) {
      final msg = result.failureOrNull?.message ?? 'Failed to create company';
      state = state.copyWith(isLoading: false, errorMessage: msg);
      return null;
    }

    final rawData = result.dataOrNull ?? <String, dynamic>{};
    final data = rawData['data'] is Map<String, dynamic>
        ? rawData['data'] as Map<String, dynamic>
        : (rawData['data'] is Map ? Map<String, dynamic>.from(rawData['data'] as Map) : rawData);

    final companyMap = data['company'] is Map
        ? Map<String, dynamic>.from(data['company'] as Map)
        : data;
    final newCompany = CompanyInfo.fromJson(companyMap);

    await refreshMe();
    await switchCompany(newCompany);
    return newCompany;
  }

  /// Create a new operational branch (with full webapp setup parity: branch type, document series, admin access & warehouse)
  /// directly from mobile and switch to it.
  Future<BranchInfo?> createBranch({
    required int companyId,
    required String name,
    String? code,
    String? branchType,
    String? address,
    String? phone,
    String? email,
    bool createWarehouse = true,
    String? warehouseName,
    String? warehouseAddress,
    String? warehousePhone,
    String? warehouseEmail,
    bool grantAllAdmins = true,
    bool switchActive = true,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    final payload = <String, dynamic>{
      'name': name.trim(),
      'create_warehouse': createWarehouse,
      'grant_all_admins': grantAllAdmins,
      if (branchType != null && branchType.trim().isNotEmpty) 'branch_type': branchType.trim(),
      if (code != null && code.trim().isNotEmpty) 'code': code.trim().toUpperCase(),
      if (address != null && address.trim().isNotEmpty) 'address': address.trim(),
      if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
      if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
      if (createWarehouse && warehouseName != null && warehouseName.trim().isNotEmpty)
        'warehouse_name': warehouseName.trim(),
      if (createWarehouse && warehouseAddress != null && warehouseAddress.trim().isNotEmpty)
        'warehouse_address': warehouseAddress.trim(),
      if (createWarehouse && warehousePhone != null && warehousePhone.trim().isNotEmpty)
        'warehouse_phone': warehousePhone.trim(),
      if (createWarehouse && warehouseEmail != null && warehouseEmail.trim().isNotEmpty)
        'warehouse_email': warehouseEmail.trim(),
    };

    final result = await _apiClient.post(
      ApiEndpoints.companyBranches(companyId),
      data: payload,
      fromJson: (data) => data as Map<String, dynamic>,
    );

    if (result.isFailure) {
      final msg = result.failureOrNull?.message ?? 'Failed to create branch';
      state = state.copyWith(isLoading: false, errorMessage: msg);
      return null;
    }

    final rawData = result.dataOrNull ?? <String, dynamic>{};
    final data = rawData['data'] is Map<String, dynamic>
        ? rawData['data'] as Map<String, dynamic>
        : (rawData['data'] is Map ? Map<String, dynamic>.from(rawData['data'] as Map) : rawData);

    final branchMap = data['branch'] is Map
        ? Map<String, dynamic>.from(data['branch'] as Map)
        : data;
    final newBranch = BranchInfo.fromJson(branchMap);

    await refreshMe();

    if (switchActive) {
      final targetCompany = state.companies.cast<CompanyInfo?>().firstWhere(
            (c) => c?.id == companyId,
            orElse: () => state.activeCompany,
          );
      if (targetCompany != null) {
        final matchedBranch = targetCompany.branches.cast<BranchInfo?>().firstWhere(
              (b) => b?.id == newBranch.id,
              orElse: () => newBranch,
            );
        await switchCompany(targetCompany, branch: matchedBranch);
      }
    }

    return newBranch;
  }

  /// Update an existing operational branch (name, code, type, contact, address)
  /// and refresh active tenant & branch context.
  Future<BranchInfo?> updateBranch({
    required int companyId,
    required int branchId,
    required String name,
    String? code,
    String? branchType,
    String? address,
    String? phone,
    String? email,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    final payload = <String, dynamic>{
      'name': name.trim(),
      if (code != null && code.trim().isNotEmpty) 'code': code.trim().toUpperCase(),
      if (branchType != null && branchType.trim().isNotEmpty) 'branch_type': branchType.trim(),
      'address': address?.trim() ?? '',
      'phone': phone?.trim() ?? '',
      if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
    };

    final result = await _apiClient.put(
      ApiEndpoints.companyBranchById(companyId, branchId),
      data: payload,
      fromJson: (data) => data is Map<String, dynamic>
          ? data
          : (data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{}),
    );

    if (result.isFailure) {
      final msg = result.failureOrNull?.message ?? 'Failed to update branch';
      state = state.copyWith(isLoading: false, errorMessage: msg);
      return null;
    }

    final rawData = result.dataOrNull ?? <String, dynamic>{};
    final data = rawData['data'] is Map<String, dynamic>
        ? rawData['data'] as Map<String, dynamic>
        : (rawData['data'] is Map ? Map<String, dynamic>.from(rawData['data'] as Map) : rawData);
    final branchMap = data['branch'] is Map
        ? Map<String, dynamic>.from(data['branch'] as Map)
        : data;
    final updatedBranch = BranchInfo.fromJson(branchMap);

    await refreshMe();

    final targetCompany = state.companies.cast<CompanyInfo?>().firstWhere(
          (c) => c?.id == companyId,
          orElse: () => state.activeCompany,
        );
    if (targetCompany != null && state.activeCompany?.id == companyId) {
      final refreshedActiveBranch = state.activeBranch?.id == branchId
          ? (targetCompany.branches.cast<BranchInfo?>().firstWhere(
                (b) => b?.id == branchId,
                orElse: () => updatedBranch,
              ))
          : state.activeBranch;
      state = state.copyWith(
        isLoading: false,
        activeCompany: targetCompany,
        activeBranch: refreshedActiveBranch,
      );
    } else {
      state = state.copyWith(isLoading: false);
    }

    return updatedBranch;
  }

  Future<({bool success, String message})> requestPasswordReset(String identifier) async {
    final trimmed = identifier.trim();
    if (trimmed.isEmpty) {
      return (success: false, message: 'Please enter your email or username.');
    }

    final result = await _apiClient.post(
      ApiEndpoints.forgotPassword,
      data: {
        'identifier': trimmed,
        'email': trimmed,
      },
      fromJson: (data) => data is Map<String, dynamic>
          ? data
          : (data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{}),
    );

    if (result.isFailure) {
      final msg = result.failureOrNull?.message ??
          'Unable to send reset link. Contact your ERP Administrator.';
      return (success: false, message: msg);
    }

    final raw = result.dataOrNull ?? <String, dynamic>{};
    if (raw['success'] == false) {
      return (
        success: false,
        message: raw['message']?.toString() ?? 'Password reset request failed.',
      );
    }

    return (
      success: true,
      message: raw['message']?.toString() ??
          'Password reset link has been sent to your registered email address.',
    );
  }

  Future<({bool success, String message})> changePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    final result = await _apiClient.post(
      ApiEndpoints.changePassword,
      data: {
        'current_password': currentPassword,
        'password': newPassword,
        'password_confirmation': confirmPassword,
      },
      fromJson: (data) => data is Map<String, dynamic>
          ? data
          : (data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{}),
    );

    if (result.isFailure) {
      final msg = result.failureOrNull?.message ?? 'Failed to change password.';
      return (success: false, message: msg);
    }

    final raw = result.dataOrNull ?? <String, dynamic>{};
    if (raw['success'] == false) {
      return (
        success: false,
        message: raw['message']?.toString() ?? 'Failed to change password.',
      );
    }

    return (
      success: true,
      message: raw['message']?.toString() ?? 'Password changed successfully.',
    );
  }

  Future<void> logout() async {
    await _storage.clearSession();
    await _localDb?.clearAll();
    state = const AuthState(isAuthenticated: false, isLoading: false);
  }
}
