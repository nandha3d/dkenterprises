import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/ui/adaptive_layout.dart';

class PermissionMatrixScreen extends ConsumerStatefulWidget {
  const PermissionMatrixScreen({super.key});

  @override
  ConsumerState<PermissionMatrixScreen> createState() => _PermissionMatrixScreenState();
}

class _PermissionMatrixScreenState extends ConsumerState<PermissionMatrixScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  bool _isLoading = true;
  bool _isSaving = false;
  String? _error;

  List<Map<String, dynamic>> _modules = [];
  List<Map<String, dynamic>> _roles = [];
  List<Map<String, dynamic>> _staff = [];

  int? _selectedRoleId;
  Set<String> _rolePerms = {};

  int? _selectedUserId;
  Map<String, String> _userOverrides = {}; // perm -> 'allow' | 'deny'
  Set<String> _userEffective = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadMatrix();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadMatrix() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    final client = ref.read(apiClientProvider);
    final res = await client.get<Map<String, dynamic>>(
      ApiEndpoints.permissionsMatrix,
      fromJson: (raw) {
        if (raw is Map && raw['data'] is Map) {
          return Map<String, dynamic>.from(raw['data'] as Map);
        }
        return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      },
    );
    if (!mounted) return;

    if (!res.isSuccess || res.dataOrNull == null) {
      setState(() {
        _isLoading = false;
        _error = res.failureOrNull?.message ?? 'Failed to load permission matrix.';
      });
      return;
    }

    final data = res.dataOrNull!;
    final modules = (data['modules'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final roles = (data['roles'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final staff = (data['staff'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    final defaultRole = roles.firstWhere(
      (r) => (int.tryParse((r['id'] ?? '').toString()) ?? 0) > 2,
      orElse: () => roles.isNotEmpty ? roles.first : const <String, dynamic>{},
    );
    final roleId = _selectedRoleId != null &&
            roles.any((r) => int.tryParse((r['id'] ?? '').toString()) == _selectedRoleId)
        ? _selectedRoleId
        : int.tryParse((defaultRole['id'] ?? '').toString());
    final activeRoleMap = roles.firstWhere(
      (r) => int.tryParse((r['id'] ?? '').toString()) == roleId,
      orElse: () => const <String, dynamic>{},
    );
    final rolePerms = (activeRoleMap['permissions'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toSet();

    final firstUserId = _selectedUserId != null &&
            staff.any((u) => int.tryParse((u['id'] ?? '').toString()) == _selectedUserId)
        ? _selectedUserId
        : (staff.isNotEmpty ? int.tryParse((staff.first['id'] ?? '').toString()) : null);

    setState(() {
      _modules = modules;
      _roles = roles;
      _staff = staff;
      _selectedRoleId = roleId;
      _rolePerms = rolePerms;
      _selectedUserId = firstUserId;
      _isLoading = false;
    });

    if (firstUserId != null) {
      await _loadUserPermissions(firstUserId);
    }
  }

  Future<void> _loadUserPermissions(int userId) async {
    final client = ref.read(apiClientProvider);
    final res = await client.get<Map<String, dynamic>>(
      ApiEndpoints.permissionUser(userId),
      fromJson: (raw) {
        if (raw is Map && raw['data'] is Map) {
          return Map<String, dynamic>.from(raw['data'] as Map);
        }
        return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
      },
    );
    if (!mounted || !res.isSuccess || res.dataOrNull == null) return;
    final data = res.dataOrNull!;
    final rawOv = data['overrides'];
    final ovMap = <String, String>{};
    if (rawOv is Map) {
      rawOv.forEach((k, v) {
        ovMap[k.toString()] = v.toString();
      });
    }
    final eff = (data['effective_permissions'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toSet();
    setState(() {
      _selectedUserId = userId;
      _userOverrides = ovMap;
      _userEffective = eff;
    });
  }

  Future<void> _saveRolePermissions() async {
    final roleId = _selectedRoleId;
    if (roleId == null) return;
    setState(() => _isSaving = true);

    final res = await ref.read(apiClientProvider).put<Map<String, dynamic>>(
      ApiEndpoints.permissionRoleUpdate(roleId),
      data: {'permissions': _rolePerms.toList()},
      fromJson: (raw) => raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{},
    );
    if (!mounted) return;
    setState(() => _isSaving = false);

    if (res.isSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Role Read/Write permissions saved cleanly.'),
          backgroundColor: AppColors.success,
        ),
      );
      await _loadMatrix();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.failureOrNull?.message ?? 'Failed to save role permissions.'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  Future<void> _saveUserOverrides() async {
    final userId = _selectedUserId;
    if (userId == null) return;
    setState(() => _isSaving = true);

    final payloadOverrides = <String, String>{};
    for (final mod in _modules) {
      final allPerms = {
        ...((mod['read'] as List<dynamic>? ?? const []).map((e) => e.toString())),
        ...((mod['write'] as List<dynamic>? ?? const []).map((e) => e.toString())),
      };
      for (final p in allPerms) {
        payloadOverrides[p] = _userOverrides[p] ?? 'inherit';
      }
    }

    final res = await ref.read(apiClientProvider).put<Map<String, dynamic>>(
      ApiEndpoints.permissionUser(userId),
      data: {'overrides': payloadOverrides},
      fromJson: (raw) => raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{},
    );
    if (!mounted) return;
    setState(() => _isSaving = false);

    if (res.isSuccess) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Staff permission overrides updated!'),
          backgroundColor: AppColors.success,
        ),
      );
      await _loadUserPermissions(userId);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.failureOrNull?.message ?? 'Failed to save staff overrides.'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = RippleSkin.of(context);
    return Scaffold(
      backgroundColor: skin.canvas,
      appBar: AppBar(
        title: const Text('Role & Staff Permissions'),
        bottom: TabBar(
          controller: _tabController,
          tabs: const [
            Tab(icon: Icon(Icons.security_rounded, size: 18), text: 'Role Read / Write'),
            Tab(icon: Icon(Icons.person_search_rounded, size: 18), text: 'Staff Overrides'),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _isLoading ? null : _loadMatrix,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: AdaptivePageConstraint(
        maxWidth: 980,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          FilledButton(onPressed: _loadMatrix, child: const Text('Retry')),
                        ],
                      ),
                    ),
                  )
                : TabBarView(
                    controller: _tabController,
                    children: [
                      _buildRoleMatrixTab(skin),
                      _buildStaffOverridesTab(skin),
                    ],
                  ),
      ),
    );
  }

  Widget _buildRoleMatrixTab(RippleSkin skin) {
    final roleIds = _roles
        .map((r) => int.tryParse((r['id'] ?? '').toString()))
        .whereType<int>()
        .toSet();
    final safeRoleId = _selectedRoleId != null && roleIds.contains(_selectedRoleId)
        ? _selectedRoleId
        : null;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: DropdownButtonFormField<int>(
            value: safeRoleId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Select Role',
              prefixIcon: Icon(Icons.badge_outlined, size: 18),
            ),
            items: _roles.map((r) {
              final id = int.tryParse((r['id'] ?? '').toString()) ?? 0;
              return DropdownMenuItem<int>(
                value: id,
                child: Text(
                  '${r['name']}${id <= 2 ? ' (Full Access Admin)' : ''}',
                  overflow: TextOverflow.ellipsis,
                ),
              );
            }).toList(),
            onChanged: (val) {
              if (val == null) return;
              final match = _roles.firstWhere(
                (r) => int.tryParse((r['id'] ?? '').toString()) == val,
                orElse: () => const <String, dynamic>{},
              );
              final perms = (match['permissions'] as List<dynamic>? ?? const [])
                  .map((e) => e.toString())
                  .toSet();
              setState(() {
                _selectedRoleId = val;
                _rolePerms = perms;
              });
            },
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
            itemCount: _modules.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (_, idx) {
              final mod = _modules[idx];
              final label = (mod['label'] ?? mod['key'] ?? 'Module').toString();
              final readPerms = (mod['read'] as List<dynamic>? ?? const []).map((e) => e.toString()).toList();
              final writePerms = (mod['write'] as List<dynamic>? ?? const []).map((e) => e.toString()).toList();
              final hasRead = readPerms.isNotEmpty && readPerms.every(_rolePerms.contains);
              final hasWrite = writePerms.isNotEmpty && writePerms.every(_rolePerms.contains);

              return Material(
                color: skin.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: skin.hairline),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: skin.ink)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: SwitchListTile.adaptive(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              title: const Text('Read Access', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                              value: hasRead,
                              onChanged: (on) {
                                setState(() {
                                  if (on) {
                                    _rolePerms.addAll(readPerms);
                                  } else {
                                    _rolePerms.removeAll(readPerms);
                                  }
                                });
                              },
                            ),
                          ),
                          Expanded(
                            child: SwitchListTile.adaptive(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              title: const Text('Write Access', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                              value: hasWrite,
                              onChanged: (on) {
                                setState(() {
                                  if (on) {
                                    _rolePerms.addAll(writePerms);
                                  } else {
                                    _rolePerms.removeAll(writePerms);
                                  }
                                });
                              },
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
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                onPressed: _isSaving ? null : _saveRolePermissions,
                icon: _isSaving
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.save_rounded),
                label: Text(_isSaving ? 'Saving...' : 'Save Role Matrix'),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStaffOverridesTab(RippleSkin skin) {
    final staffIds = _staff
        .map((u) => int.tryParse((u['id'] ?? '').toString()))
        .whereType<int>()
        .toSet();
    final safeUserId = _selectedUserId != null && staffIds.contains(_selectedUserId)
        ? _selectedUserId
        : null;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: DropdownButtonFormField<int>(
            value: safeUserId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Select Staff Member',
              prefixIcon: Icon(Icons.person_outline_rounded, size: 18),
            ),
            items: _staff.map((u) {
              final id = int.tryParse((u['id'] ?? '').toString()) ?? 0;
              return DropdownMenuItem<int>(
                value: id,
                child: Text(
                  '${u['name']} (${u['role_name'] ?? 'Staff'})',
                  overflow: TextOverflow.ellipsis,
                ),
              );
            }).toList(),
            onChanged: (val) {
              if (val != null) {
                _loadUserPermissions(val);
              }
            },
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
            itemCount: _modules.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (_, idx) {
              final mod = _modules[idx];
              final label = (mod['label'] ?? mod['key'] ?? 'Module').toString();
              final readPerms = (mod['read'] as List<dynamic>? ?? const []).map((e) => e.toString()).toList();
              final writePerms = (mod['write'] as List<dynamic>? ?? const []).map((e) => e.toString()).toList();

              String resolveGroupState(List<String> perms) {
                if (perms.isEmpty) return 'inherit';
                final states = perms.map((p) => _userOverrides[p] ?? 'inherit').toSet();
                return states.length == 1 ? states.first : 'inherit';
              }

              final readPolicy = resolveGroupState(readPerms);
              final writePolicy = resolveGroupState(writePerms);
              final readEffective = readPerms.isNotEmpty && readPerms.every(_userEffective.contains);
              final writeEffective = writePerms.isNotEmpty && writePerms.every(_userEffective.contains);

              return Material(
                color: skin.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: skin.hairline),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: skin.ink)),
                      const SizedBox(height: 8),
                      _overridePolicyRow(
                        title: 'Read (${readEffective ? 'Allowed' : 'Blocked'})',
                        value: readPolicy,
                        onChanged: (next) {
                          setState(() {
                            for (final p in readPerms) {
                              if (next == 'inherit') {
                                _userOverrides.remove(p);
                              } else {
                                _userOverrides[p] = next;
                              }
                            }
                          });
                        },
                      ),
                      const SizedBox(height: 6),
                      _overridePolicyRow(
                        title: 'Write (${writeEffective ? 'Allowed' : 'Blocked'})',
                        value: writePolicy,
                        onChanged: (next) {
                          setState(() {
                            for (final p in writePerms) {
                              if (next == 'inherit') {
                                _userOverrides.remove(p);
                              } else {
                                _userOverrides[p] = next;
                              }
                            }
                          });
                        },
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                onPressed: _isSaving ? null : _saveUserOverrides,
                icon: _isSaving
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.save_rounded),
                label: Text(_isSaving ? 'Saving...' : 'Save Staff Overrides'),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _overridePolicyRow({
    required String title,
    required String value,
    required ValueChanged<String> onChanged,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(title, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
        ),
        SegmentedButton<String>(
          showSelectedIcon: false,
          style: ButtonStyle(
            visualDensity: VisualDensity.compact,
            textStyle: WidgetStateProperty.all(const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
          ),
          segments: const [
            ButtonSegment(value: 'inherit', label: Text('Inherit')),
            ButtonSegment(value: 'allow', label: Text('Allow')),
            ButtonSegment(value: 'deny', label: Text('Deny')),
          ],
          selected: {value},
          onSelectionChanged: (sel) => onChanged(sel.first),
        ),
      ],
    );
  }
}
