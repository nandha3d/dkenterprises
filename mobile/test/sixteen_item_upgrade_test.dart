import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dk_track_mobile/features/auth/domain/auth_models.dart';
import 'package:dk_track_mobile/features/pos/domain/pos_layout_presets.dart';

void main() {
  group('Sixteen-item ERP upgrade core unit checks', () {
    test('PosColorTheme parses hex values and serializes cleanly', () {
      final theme = PosColorTheme.fromJson(const {
        'header_bg': '#123456',
        'canvas_bg': '#FBF4EA',
        'primary_btn': '#D97706',
      });

      expect(PosColorTheme.parseHex(theme.headerBg), const Color(0xFF123456));
      expect(PosColorTheme.parseHex('#ZZZZZZ'), isNull);
      expect(theme.toJson(), {
        'header_bg': '#123456',
        'canvas_bg': '#FBF4EA',
        'primary_btn': '#D97706',
      });
    });

    test('AuthState enforces module Read / Write and Super Admin checks', () {
      const restricted = AuthState(
        isAuthenticated: true,
        roles: ['cashier'],
        permissions: ['sales-index', 'expenses-index', 'expenses-delete'],
      );

      expect(restricted.isSuperAdmin, isFalse);
      expect(restricted.canRead('sales'), isTrue);
      expect(restricted.canWrite('sales'), isFalse);
      expect(restricted.canRead('expenses'), isTrue);
      expect(restricted.canWrite('expenses'), isTrue);
      expect(restricted.hasPermission('expenses-delete'), isTrue);

      const admin = AuthState(
        isAuthenticated: true,
        roles: ['Admin'],
        permissions: [],
      );
      expect(admin.isSuperAdmin, isTrue);
      expect(admin.canWrite('users_roles'), isTrue);
      expect(admin.canWrite('sales'), isTrue);
    });
  });
}
