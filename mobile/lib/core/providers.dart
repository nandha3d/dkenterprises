import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../features/auth/data/auth_repository.dart';
import '../features/auth/domain/auth_models.dart';
import 'gps/gps_pinger.dart';
import 'gps/gps_service.dart';
import 'lifecycle/app_keep_alive_manager.dart';
import 'network/api_client.dart';
import 'notifications/push_notification_service.dart';
import 'storage/local_database.dart';
import 'storage/secure_storage_service.dart';
import 'sync/sync_worker.dart';
import 'theme/app_theme.dart';

// SharedPreferences must be overridden in main()
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('SharedPreferences must be initialized in main()');
});

final secureStorageProvider = Provider<SecureStorageService>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  const secureStorage = FlutterSecureStorage();
  return SecureStorageService(secureStorage, prefs);
});

final localDatabaseProvider = Provider<LocalDatabase>((ref) {
  return LocalDatabase();
});

final apiClientProvider = Provider<ApiClient>((ref) {
  final storage = ref.watch(secureStorageProvider);
  return ApiClient(storage);
});

final syncWorkerProvider = ChangeNotifierProvider<SyncWorker>((ref) {
  final client = ref.watch(apiClientProvider);
  final db = ref.watch(localDatabaseProvider);
  return SyncWorker(client, db);
});

final authNotifierProvider = StateNotifierProvider<AuthNotifier, AuthState>((ref) {
  final client = ref.watch(apiClientProvider);
  final storage = ref.watch(secureStorageProvider);
  final db = ref.watch(localDatabaseProvider);
  return AuthNotifier(client, storage, localDb: db);
});

final localeProvider = StateProvider<Locale>((ref) {
  return const Locale('en');
});

final activeRippleRoleProvider = Provider<RippleRole>((ref) {
  final authState = ref.watch(authNotifierProvider);
  final user = authState.user;
  return resolveRippleRole(
    role: user?.role,
    roleId: user?.roleId,
    isSuperAdmin: authState.isSuperAdmin,
    username: user?.username,
    email: user?.email,
    roles: authState.roles,
  );
});

final activeDriverFlavorProvider = Provider<RippleDriverFlavor>((ref) {
  final authState = ref.watch(authNotifierProvider);
  final user = authState.user;
  return resolveDriverFlavor(
    role: user?.role,
    username: user?.username,
    email: user?.email,
    roles: authState.roles,
  );
});

class ThemeModeNotifier extends StateNotifier<ThemeMode> {
  final SecureStorageService _storage;

  ThemeModeNotifier(this._storage) : super(_parseMode(_storage.getThemeMode()));

  static ThemeMode _parseMode(String mode) {
    return switch (mode) {
      'dark' => ThemeMode.dark,
      'system' => ThemeMode.system,
      _ => ThemeMode.light, // Default light theme!
    };
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = mode;
    final modeStr = switch (mode) {
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
      ThemeMode.light => 'light',
    };
    await _storage.setThemeMode(modeStr);
  }

  void toggleTheme() {
    setThemeMode(state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark);
  }
}

final themeModeProvider = StateNotifierProvider<ThemeModeNotifier, ThemeMode>((ref) {
  final storage = ref.watch(secureStorageProvider);
  return ThemeModeNotifier(storage);
});

final dashboardRefreshSignalProvider = StateProvider<int>((ref) => 0);

final pushNotificationServiceProvider =
    ChangeNotifierProvider<PushNotificationService>((ref) {
  final client = ref.watch(apiClientProvider);
  return PushNotificationService(client);
});

final keepAliveManagerProvider = Provider<AppKeepAliveManager>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider);
  final syncWorker = ref.watch(syncWorkerProvider);
  final pushService = ref.watch(pushNotificationServiceProvider);
  final manager = AppKeepAliveManager(
    prefs: prefs,
    syncWorker: syncWorker,
    pushService: pushService,
  );
  ref.onDispose(manager.detach);
  return manager;
});

final gpsServiceProvider = Provider<GpsService>((ref) {
  return GpsService();
});

final gpsPingerProvider = ChangeNotifierProvider<GpsPinger>((ref) {
  final client = ref.watch(apiClientProvider);
  final gpsService = ref.watch(gpsServiceProvider);
  final localDb = ref.watch(localDatabaseProvider);
  return GpsPinger(client, gpsService, localDb: localDb);
});

