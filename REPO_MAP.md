# Repository Map — DK Enterprises ERP (Laravel 10 + Flutter 3.x)

Keep this map concise. Update it whenever adding, renaming, or removing a major module, route group, database schema, or shared utility.

## 1. Folder Structure
```text
app/
  Http/Controllers/
    Auth/                 # Web Login, Forgot/Reset Password, Register
    Api/V1/               # Sanctum REST API v1 (Auth, Mobile, Water, Cafe, HRM, Accounting, Inventory)
    Accounting/           # Double-entry Voucher, Collection, Period, Financial Reports
    Concerns/             # Document numbering & controller traits
  Models/                 # Eloquent models (User, Company, Sale, Employee, Water*, Cafe*, etc.)
  Services/
    Accounting/           # Double-entry GL posting, COA, P&L, Balance Sheet
    Platform/             # CompanyContext, CompanyContextResolver, PermissionResolverService, NavigationAccess, MenuSwitches
    Hrm/                  # GeofenceAttendanceService, DailyAttendanceSummaryService
    Inventory/            # LegacyInventoryPosting, stock valuation
  Support/                # StaffIdentityResolver (canonical staff/user/role/company sync)
  Traits/                 # MailInfo (DB mail_settings + .env transport), TenantInfo
config/                   # app.php, auth.php, mail.php (Laravel 10 mailer array), commercial.php
resources/views/
  backend/                # Blade ERP UI (auth/, role/permission_matrix, water/driver_ledger, user/, sale/, cafe/, layout/, partials/)
routes/
  web.php                 # Web ERP routes (includes commercial, orders, operations, compliance)
  api.php                 # Sanctum /api/v1/* endpoints (public health/login/forgot-pass + auth:sanctum)
mobile/
  lib/
    core/network/         # ApiClient (Dio + Sanctum + X-Company/Branch/FY headers), ApiEndpoints
    core/routing/         # app_router.dart (GoRouter routes & role guards)
    core/printing/        # ThermalPrinterService (instantPrintReceipt + saved settings)
    core/storage/         # LocalDatabase (SQLite/Drift), SecureStorageService
    core/sync/            # SyncWorker (offline-first outbox)
    features/             # Feature modules: auth, admin (permission_matrix), pos, dashboard, expenses, profile, customers, products, workspace, operations (driver_ledger, cafe_pos)
  test/                   # Flutter widget & unit tests
tests/                    # PHPUnit Feature & Unit tests
.agents/
  rules/                  # Workspace rules (repo-map.md, session-persistence.md)
  skills/                 # Project & Flutter engineering skills
```

## 2. Key Entry Points
- **Web Entry & Auth**: `routes/web.php`, `LoginController`, `ForgotPasswordController`, `ResetPasswordController`, `RegisterController`
- **Multi-Company Picker**: `/company/select` (`CompanySelectionController`) -> sets `company_id`, `branch_id`, `financial_year_id` in session
- **Web POS Terminal**: `SaleController::pos` -> `resources/views/backend/sale/pos.blade.php` (10 adaptive layouts + instant print)
- **API v1 Gateway**: `routes/api.php` (`/api/v1/health`, `/api/v1/auth/*`, `/api/v1/mobile/*`, `/api/v1/water/*`, `/api/v1/hrm/*`)
- **Mobile App Entry**: `mobile/lib/main.dart` -> `mobile/lib/core/providers.dart` -> `mobile/lib/core/routing/app_router.dart`
- **Permission Matrix & Attendance Governance**: `PermissionResolverService` + `PermissionMatrixApiController` (`user_permission_overrides`), `DailyAttendanceSummaryService` + `GeofenceAttendanceService` (`company_attendance_delegates`)
- **Mobile POS & Driver Modules**: `mobile/lib/features/operations/presentation/cafe_pos_screen.dart` + `pos_layout_presets.dart` (`PosColorTheme`) + `driver_ledger_screen.dart`, `mobile/lib/features/admin/presentation/permission_matrix_screen.dart`, and `ThermalPrinterService`

## 3. Core Database Schemas
- **Identity & Auth**: `users` (`role_id`, `warehouse_id`, `biller_id`, `is_active`, `is_deleted`), `roles`, `permissions`, `personal_access_tokens` (Sanctum), `password_resets`, `mail_settings`, `general_settings`
- **Multi-Company Scoping**: `companies`, `company_branches`, `financial_years`, `company_user`, `company_user_branches`, `company_industry_settings`
- **Commercial & POS**: `sales`, `product_sales`, `purchases`, `product_purchases`, `products`, `product_warehouse`, `customers`, `suppliers`, `payments`, `cash_registers`
- **Accounting Ledger**: `accounts`, `journal_entries`, `journal_lines` (scoped by `company_id`, `branch_id`, `financial_year_id`)
- **Water Logistics & Fleet**: `water_can_routes`, `water_vehicles`, `water_vehicle_types`, `water_can_orders`, `water_tanker_trips`, `water_plant_intakes`, `driver_locations`
- **HRM**: `employees` (linked to `users.id` + `default_vehicle_id`), `attendances`, `leaves`, `payrolls`

## 4. Shared Utilities
- `App\Support\StaffIdentityResolver`: Resolves/syncs User <-> Employee identity, role normalization, company lock
- `App\Services\Platform\CompanyContextResolver`: Enforces active company, branch, and financial year grants
- `App\Traits\MailInfo`: Applies `mail_settings` DB row or `.env` `MAIL_*` fallback and purges `mail.manager`
- `mobile/lib/core/network/api_client.dart`: Auto-attaches Bearer token, `X-Company-ID`, `X-Branch-ID`, `X-Financial-Year-ID`
- `mobile/lib/core/printing/thermal_printer_service.dart`: 1-tap `instantPrintReceipt()` + persisted printer settings

## 5. Verification & Deploy Commands
- **Local Cafe Demo Seed**: `php artisan dk:seed-local-cafe` (guarded by `APP_ENV=local`; creates Artisan Bakehouse & Cafe + 50 products locally only)
- **PHP Unit Tests**: `php vendor/bin/phpunit tests/Feature/SixIssueAuditAndFixTest.php tests/Feature/SixteenItemUpgradeVerificationTest.php`
- **Flutter Static + Tests**: `flutter analyze` and `flutter test` (inside `mobile/`, clear `HTTP_PROXY`/`HTTPS_PROXY` in Windows PowerShell)
- **Release APK**: `flutter build apk --release` -> `mobile/build/app/outputs/flutter-apk/app-release.apk`
- **Live Deploy**: `git push origin main` -> SSH `/var/www/.../dkenterprises.animazon.in` -> `git pull origin main && php artisan optimize:clear`
