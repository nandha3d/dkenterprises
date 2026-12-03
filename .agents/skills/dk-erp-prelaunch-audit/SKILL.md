---
name: dk-erp-prelaunch-audit
description: >-
  Use when running a full pre-launch health check across DK Enterprises Laravel
  and Flutter codebases: PHP syntax lint, Blade compilation, controller method vs
  route matching, dead route() calls, Flutter GoRouter checks, and auth/security
  sanity checks.
---

# DK Enterprises Pre-Launch Audit Checklist

Run these non-destructive checks before any release or live go-live:

1. **PHP Syntax Lint**: Run `php -l` across all files in `app/`, `routes/`, `config/`, `database/` -> expect 0 errors.
2. **Blade Compilation**: Compile every `resources/views/**/*.blade.php` using Laravel's `blade.compiler` -> expect 0 compile exceptions.
3. **Registered Routes vs Controller Methods**: Compare `php artisan route:list --json` actions against `class_exists` / `method_exists` (separating unused Laravel resource stubs from actively linked endpoints).
4. **Dead `route('...')` Names**: Scan non-vendor `resources/views/**/*.blade.php` against registered route names; guard optional routes with `Route::has(...)`.
5. **Flutter Checks** (in `mobile/`):
   - `flutter analyze --no-pub` -> 0 issues.
   - Verify every `context.go(...)` / `context.push(...)` target matches `mobile/lib/core/routing/app_router.dart`.
   - `flutter test` -> 100% pass.
   - Ensure no `MediaQuery.of(context)` or `.withOpacity(` in new/edited files.
6. **Live Config & Logs Sanity**: Confirm `APP_DEBUG=false`, `MailSetting` or `MAIL_*` configured for password resets, and check `storage/logs/laravel.log` for recent 500s.
