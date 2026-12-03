---
name: dk-erp-multitenant-auth
description: >-
  Use when adding or modifying controllers, API v1 endpoints, user/profile
  handlers, or auth/password flows in DK Enterprises ERP to preserve
  multi-company/branch isolation, StaffIdentityResolver sync, and Sanctum/web
  security.
---

# Multi-Tenant & Auth Safety Rules

1. **Company, Branch & Financial Year Scoping**:
   - Web controllers read active `CompanyContext` (`$request->attributes->get(CompanyContext::class)`).
   - API v1 controllers resolve company via `StaffIdentityResolver::resolveLockedCompanyId(Auth::user(), $requestedId)` and protect mutations with `company.context` middleware.
   - Never expose cross-company records in queries, dropdowns, or user lists.
2. **Auth & Password Workflows**:
   - Web and API mail dispatch must configure transport via `App\Traits\MailInfo::configureActiveMailTransport()` (reads DB `mail_settings`, falls back to `.env` `MAIL_*` in Laravel 10 `config/mail.php` format, purges `mail.manager`).
   - Never use `$request->all()` directly in `User::update(...)`; always validate and whitelist allowed profile fields (`name`, `email`, `phone`, `company_name`).
   - Password changes and resets must revoke prior Sanctum tokens and clear session company/branch/FY state.
   - Public registration (`RegisterController`) must respect `general_settings.disable_signup`, reject privileged `role_id <= 2`, and keep new accounts inactive without auto-login.
3. **Zero Hardcoding**: Keep credentials, passwords, business names, and test tokens out of shipped UI and production fallbacks.
