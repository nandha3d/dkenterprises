library;

/// Authentication Domain Models for DK Enterprises ERP Mobile.

String _firstNonEmpty(List<dynamic> candidates, String fallback) {
  for (final candidate in candidates) {
    final s = candidate?.toString().trim() ?? '';
    if (s.isNotEmpty && s.toLowerCase() != 'null') {
      return s;
    }
  }
  return fallback;
}

class BranchInfo {
  final int id;
  final String name;
  final String? code;
  final String? branchType;
  final String? address;
  final String? phone;
  final String? email;
  final bool isMain;

  const BranchInfo({
    required this.id,
    required this.name,
    this.code,
    this.branchType,
    this.address,
    this.phone,
    this.email,
    this.isMain = false,
  });

  factory BranchInfo.fromJson(Map<String, dynamic> json) {
    final bType = json['branch_type']?.toString();
    return BranchInfo(
      id: json['id'] is int ? json['id'] as int : int.tryParse(json['id'].toString()) ?? 1,
      name: _firstNonEmpty([json['name'], json['code']], 'Main Branch'),
      code: json['code']?.toString(),
      branchType: bType,
      address: json['address']?.toString(),
      phone: json['phone']?.toString(),
      email: json['email']?.toString(),
      isMain: json['is_main'] == true || json['is_main'] == 1 || bType == 'main',
    );
  }
}

class FinancialYearInfo {
  final int id;
  final String name;
  final bool isCurrent;

  const FinancialYearInfo({
    required this.id,
    required this.name,
    this.isCurrent = false,
  });

  factory FinancialYearInfo.fromJson(Map<String, dynamic> json) {
    return FinancialYearInfo(
      id: json['id'] is int ? json['id'] as int : int.tryParse(json['id'].toString()) ?? 1,
      name: _firstNonEmpty([json['financial_year'], json['name']], 'FY Current'),
      isCurrent: json['is_current'] == true || json['is_current'] == 1,
    );
  }
}

class CompanyInfo {
  final int id;
  final String name;
  final String? code;
  final String? industry;
  final String? gstin;
  final String? upiVpa;
  final List<BranchInfo> branches;
  final List<FinancialYearInfo> financialYears;
  final String? taxRegistrationStatus;
  final String? stateCode;
  final String? stateName;
  final String? phone;
  final String? email;
  final String? address;
  final String? city;
  final String? pincode;

  const CompanyInfo({
    required this.id,
    required this.name,
    this.code,
    this.industry,
    this.gstin,
    this.upiVpa,
    this.branches = const [],
    this.financialYears = const [],
    this.taxRegistrationStatus,
    this.stateCode,
    this.stateName,
    this.phone,
    this.email,
    this.address,
    this.city,
    this.pincode,
  });

  /// Returns a copy where blank fields of this company are filled from [other].
  CompanyInfo mergedWithFallback(CompanyInfo other) {
    String? pick(String? a, String? b) => (a ?? '').trim().isNotEmpty ? a : b;
    return CompanyInfo(
      id: id,
      name: (name.trim().isNotEmpty && name != 'DK Enterprises')
          ? name
          : (other.name.trim().isNotEmpty ? other.name : name),
      code: pick(code, other.code),
      industry: (industry != null && industry!.isNotEmpty && industry != 'general')
          ? industry
          : other.industry,
      gstin: pick(gstin, other.gstin),
      upiVpa: pick(upiVpa, other.upiVpa),
      branches: branches.isNotEmpty ? branches : other.branches,
      financialYears: financialYears.isNotEmpty ? financialYears : other.financialYears,
      taxRegistrationStatus: pick(taxRegistrationStatus, other.taxRegistrationStatus),
      stateCode: pick(stateCode, other.stateCode),
      stateName: pick(stateName, other.stateName),
      phone: pick(phone, other.phone),
      email: pick(email, other.email),
      address: pick(address, other.address),
      city: pick(city, other.city),
      pincode: pick(pincode, other.pincode),
    );
  }

  factory CompanyInfo.fromJson(Map<String, dynamic> json) {
    final branchesJson = json['branches'] as List<dynamic>? ?? [];
    final fyJson = (json['fiscal_years'] ?? json['financial_years'] ?? json['open_financial_years']) as List<dynamic>? ?? [];
    final resolvedIndustry = _firstNonEmpty(
      [json['industry'], json['profile_key']],
      'general',
    );

    return CompanyInfo(
      id: json['id'] is int ? json['id'] as int : int.tryParse(json['id'].toString()) ?? 1,
      name: _firstNonEmpty(
        [json['trade_name'], json['name'], json['legal_name'], json['code']],
        'DK Enterprises',
      ),
      code: json['code']?.toString(),
      industry: resolvedIndustry,
      gstin: json['gstin']?.toString(),
      upiVpa: json['upi_vpa']?.toString(),
      taxRegistrationStatus: json['tax_registration_status']?.toString(),
      stateCode: json['state_code']?.toString(),
      stateName: json['state_name']?.toString(),
      phone: json['phone']?.toString(),
      email: json['email']?.toString(),
      address: json['address']?.toString(),
      city: json['city']?.toString(),
      pincode: (json['pincode'] ?? json['postal_code'])?.toString(),
      branches: branchesJson
          .whereType<Map>()
          .map((b) => BranchInfo.fromJson(Map<String, dynamic>.from(b)))
          .toList(),
      financialYears: fyJson
          .whereType<Map>()
          .map((f) => FinancialYearInfo.fromJson(Map<String, dynamic>.from(f)))
          .toList(),
    );
  }
}

class UserProfile {
  final int id;
  final String name;
  final String username;
  final String? email;
  final String? phone;
  final String role;
  final String roleLabel;
  final int? roleId;
  final bool isSuperAdminFlag;

  const UserProfile({
    required this.id,
    required this.name,
    required this.username,
    this.email,
    this.phone,
    required this.role,
    this.roleLabel = '',
    this.roleId,
    this.isSuperAdminFlag = false,
  });

  static const Map<String, String> _canonicalNames = {
    'tanker_driver': 'K. Murugan',
    'tanker': 'K. Murugan',
    'tankerdriver': 'K. Murugan',
    'driver': 'S. Karthik',
    'can_driver': 'S. Karthik',
    'can_delivery': 'S. Karthik',
    'candelivery': 'S. Karthik',
    'delivery_driver': 'S. Karthik',
    'deliverydriver': 'S. Karthik',
    'cashier': 'A. Priya',
    'agent': 'R. Senthil',
    'field_agent': 'R. Senthil',
    'fieldagent': 'R. Senthil',
    'admin': 'DK Super Admin',
    'super_admin': 'DK Super Admin',
    'superadmin': 'DK Super Admin',
  };

  static bool looksLikeRoleSlug(String? value) {
    final trimmed = (value ?? '').trim().toLowerCase();
    if (trimmed.isEmpty) return true;
    if (_canonicalNames.containsKey(trimmed)) return true;
    return RegExp(r'^[a-z0-9]+(_[a-z0-9]+)+$').hasMatch(trimmed);
  }

  static String humanizeName(String raw, String roleSlug) {
    final trimmed = raw.trim();
    final lower = trimmed.toLowerCase();
    if (trimmed.isNotEmpty && !looksLikeRoleSlug(trimmed)) {
      return trimmed;
    }
    if (_canonicalNames.containsKey(lower)) {
      return _canonicalNames[lower]!;
    }
    final roleLower = roleSlug.trim().toLowerCase();
    if (_canonicalNames.containsKey(roleLower)) {
      return _canonicalNames[roleLower]!;
    }
    if (trimmed.isNotEmpty) {
      return trimmed
          .split(RegExp(r'[_\s-]+'))
          .where((w) => w.isNotEmpty)
          .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
          .join(' ');
    }
    return roleDisplayLabel(roleSlug);
  }

  static String roleDisplayLabel(String roleSlug) {
    return switch (roleSlug.trim().toLowerCase()) {
      'tankerdriver' || 'tanker_driver' => 'Bulk Tanker Driver',
      'deliverydriver' ||
      'delivery_driver' ||
      'can_delivery' ||
      'candelivery' ||
      'can_driver' ||
      'driver' =>
        'Water Can Delivery Driver',
      'cashier' => 'Cafe POS Cashier',
      'fieldagent' || 'field_agent' || 'agent' => 'Field Collection Incharge',
      'superadmin' || 'super_admin' || 'admin' => 'Super Admin',
      _ => 'Operations Staff',
    };
  }

  String get displayName => humanizeName(name, role);
  String get effectiveRoleLabel => roleLabel.isNotEmpty ? roleLabel : roleDisplayLabel(role);

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final rawUsername = (json['username'] ?? json['name'])?.toString() ?? '';
    final rawName = (json['display_name'] ?? json['name'])?.toString() ?? '';
    final resolvedRole = (json['role_slug'] ?? json['role'])?.toString() ?? 'user';
    final cleanName = humanizeName(rawName, resolvedRole);
    final rawRoleId = json['role_id'];
    final parsedRoleId = rawRoleId is int ? rawRoleId : int.tryParse(rawRoleId?.toString() ?? '');
    final superFlag = json['is_super_admin'] == true ||
        json['is_super_admin'] == 1 ||
        (parsedRoleId != null && parsedRoleId <= 2);
    return UserProfile(
      id: json['id'] is int ? json['id'] as int : int.parse(json['id'].toString()),
      name: cleanName,
      username: rawUsername,
      email: json['email']?.toString(),
      phone: json['phone']?.toString(),
      role: resolvedRole,
      roleLabel: json['role_label']?.toString() ?? roleDisplayLabel(resolvedRole),
      roleId: parsedRoleId,
      isSuperAdminFlag: superFlag,
    );
  }
}

class AuthState {
  final bool isAuthenticated;
  final String? token;
  final UserProfile? user;
  final List<String> roles;
  final List<String> permissions;
  final List<CompanyInfo> companies;
  final CompanyInfo? activeCompany;
  final BranchInfo? activeBranch;
  final FinancialYearInfo? activeFinancialYear;
  final List<String> activeModules;
  final Map<String, dynamic> capabilities;
  final bool isSuperAdminFlag;
  final bool isLoading;
  final String? errorMessage;

  const AuthState({
    this.isAuthenticated = false,
    this.token,
    this.user,
    this.roles = const [],
    this.permissions = const [],
    this.companies = const [],
    this.activeCompany,
    this.activeBranch,
    this.activeFinancialYear,
    this.activeModules = const [],
    this.capabilities = const {},
    this.isSuperAdminFlag = false,
    this.isLoading = false,
    this.errorMessage,
  });

  static const Map<String, List<String>> _moduleReadPerms = {
    'dashboard': ['dashboard-index'],
    'pos': ['sales-index', 'cafe-pos-index'],
    'sales': ['sales-index', 'quotes-index'],
    'expenses': ['expenses-index'],
    'water_logistics': ['water-logistics-index', 'driver-ledger-index'],
    'inventory': ['products-index', 'adjustment'],
    'customers': ['customers-index'],
    'hrm': ['employees-index', 'attendance', 'hrm-setting'],
    'accounting': ['account-index', 'accounting.view', 'balance-sheet', 'trial-balance'],
    'reports': ['profit-loss', 'product-report', 'sale-report', 'payment-report', 'driver-settlements-index'],
    'settings': ['general-setting', 'pos-setting', 'hrm-setting'],
    'users_roles': ['users-index'],
  };

  static const Map<String, List<String>> _moduleWritePerms = {
    'dashboard': ['dashboard-index'],
    'pos': ['sales-add', 'cafe-pos-add', 'sales.override_credit'],
    'sales': ['sales-add', 'sales-edit', 'sales-delete', 'quotes-add'],
    'expenses': ['expenses-add', 'expenses-edit', 'expenses-delete'],
    'water_logistics': ['water-logistics-add', 'water-logistics-surrender'],
    'inventory': ['products-add', 'products-edit', 'products-delete', 'adjustment'],
    'customers': ['customers-add', 'customers-edit', 'customers-delete'],
    'hrm': ['employees-add', 'attendance-mark', 'attendance-team-mark', 'leave-approve', 'payroll'],
    'accounting': ['accounting.voucher.post', 'accounting.journal.reverse', 'money-transfer'],
    'reports': ['report-export'],
    'settings': ['general-setting', 'pos-setting', 'pos-colors-edit'],
    'users_roles': ['users-add', 'users-edit', 'users-delete', 'role-permission'],
  };

  bool get isSuperAdmin {
    if (isSuperAdminFlag || (user?.isSuperAdminFlag ?? false)) return true;
    final rid = user?.roleId;
    if (rid != null && rid <= 2) return true;
    if (permissions.contains('*')) return true;
    final allRoles = <String>[
      if (user?.role != null && user!.role.isNotEmpty) user!.role,
      ...roles,
    ];
    return allRoles.any((r) {
      final norm = r.toLowerCase().replaceAll(RegExp(r'[\s_\-]+'), '');
      return norm == 'admin' ||
          norm == 'superadmin' ||
          norm == 'owner' ||
          norm == 'administrator';
    });
  }

  bool get isAdmin => isSuperAdmin;

  bool hasPermission(String permission) {
    if (isSuperAdmin) {
      return true;
    }
    return permissions.contains(permission);
  }

  bool canRead(String module) {
    if (isSuperAdmin) return true;
    final list = _moduleReadPerms[module];
    if (list == null || list.isEmpty) return true;
    return list.any(permissions.contains);
  }

  bool canWrite(String module) {
    if (isSuperAdmin) return true;
    final list = _moduleWritePerms[module];
    if (list == null || list.isEmpty) return false;
    return list.any(permissions.contains);
  }

  AuthState copyWith({
    bool? isAuthenticated,
    String? token,
    UserProfile? user,
    List<String>? roles,
    List<String>? permissions,
    List<CompanyInfo>? companies,
    CompanyInfo? activeCompany,
    BranchInfo? activeBranch,
    FinancialYearInfo? activeFinancialYear,
    List<String>? activeModules,
    Map<String, dynamic>? capabilities,
    bool? isSuperAdminFlag,
    bool? isLoading,
    String? errorMessage,
  }) {
    return AuthState(
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      token: token ?? this.token,
      user: user ?? this.user,
      roles: roles ?? this.roles,
      permissions: permissions ?? this.permissions,
      companies: companies ?? this.companies,
      activeCompany: activeCompany ?? this.activeCompany,
      activeBranch: activeBranch ?? this.activeBranch,
      activeFinancialYear: activeFinancialYear ?? this.activeFinancialYear,
      activeModules: activeModules ?? this.activeModules,
      capabilities: capabilities ?? this.capabilities,
      isSuperAdminFlag: isSuperAdminFlag ?? this.isSuperAdminFlag,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
    );
  }
}
