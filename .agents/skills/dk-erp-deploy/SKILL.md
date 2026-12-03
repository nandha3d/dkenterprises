---
name: dk-erp-deploy
description: >-
  Use when deploying DK Enterprises ERP web backend or Android APK updates to
  production (`dkenterprises.animazon.in`), clearing Laravel caches, or verifying
  live HTTP endpoints after deployment.
---

# DK Enterprises Production Deploy Runbook

## Rules
1. Never stage untracked `mobile/drinka_logo.png` or temporary `.log`/key files.
2. Never hardcode business names, demo passwords, or delete-data actions in UI.
3. Run PHPUnit and Flutter tests **before** pushing or uploading APK.

## Steps
1. **Verify Locally**:
   - Backend: `vendor/bin/phpunit tests/Unit/UserPasswordFormTest.php tests/Unit/AuthAndAuditIntegrityTest.php`
   - Mobile (if `mobile/` changed): `F:\dev\flutter\bin\flutter.bat analyze --no-pub` and `F:\dev\flutter\bin\flutter.bat test`
2. **Build Release APK** (only if `mobile/` changed):
   - `F:\dev\flutter\bin\flutter.bat build apk --release` inside `mobile/`
   - Copy `mobile/build/app/outputs/flutter-apk/app-release.apk` to `public/downloads/dk-track-field-erp.apk`
3. **Commit & Push**:
   - Stage explicit files and `git push origin main`
4. **Remote Server Deploy** (`animazon1@45.199.139.25`, `/var/www/2928957e-908a-4326-a64d-a58ad5b99ca0/dkenterprises.animazon.in`):
   - `git pull origin main && php artisan optimize:clear && php artisan view:clear`
   - Run `php artisan migrate --force` only if new migrations were added.
   - If APK rebuilt, `scp` APK to `<remote>/public/dkenterprises.apk`.
   - Always delete any temporary `SSH_ASKPASS` helper file immediately in a `finally` block.
5. **Smoke Check Live URLs**:
   - Verify HTTP 200 on `/login`, `/password/reset`, `/api/v1/health`, and `HEAD /dkenterprises.apk`.
