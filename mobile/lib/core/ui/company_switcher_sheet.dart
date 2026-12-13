import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/auth/domain/auth_models.dart';
import '../providers.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';

class CompanySwitcherSheet extends ConsumerWidget {
  const CompanySwitcherSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => const CompanySwitcherSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authNotifierProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? AppColors.darkCard : AppColors.lightCard;
    final borderColor = isDark ? AppColors.darkBorder : AppColors.lightBorder;
    final titleColor = isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final subtitleColor = isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.84,
      ),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(top: BorderSide(color: borderColor, width: 1)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: borderColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Organizations & Branches',
                style: AppTypography.section.copyWith(color: titleColor),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded, size: 20),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Switch active company or branch, or create a new branch directly from the Main Branch selector.',
            style: AppTypography.caption.copyWith(color: subtitleColor),
          ),
          if (authState.activeCompany != null) ...[
            const SizedBox(height: 12),
            Builder(builder: (_) {
              final activeComp = authState.activeCompany!;
              final branches = activeComp.branches;
              final currentBranchId = (authState.activeBranch != null &&
                      branches.any((b) => b.id == authState.activeBranch!.id))
                  ? authState.activeBranch!.id
                  : (branches.isNotEmpty ? branches.first.id : null);

              return Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: currentBranchId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Main / Active Branch (${activeComp.name})',
                        prefixIcon: const Icon(Icons.account_tree_rounded, size: 18),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        isDense: true,
                      ),
                      items: [
                        for (var idx = 0; idx < branches.length; idx++)
                          DropdownMenuItem<int>(
                            value: branches[idx].id,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    branches[idx].code != null && branches[idx].code!.isNotEmpty
                                        ? '${branches[idx].name} (${branches[idx].code})'
                                        : branches[idx].name,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                                  ),
                                ),
                                if (branches[idx].isMain || idx == 0)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: AppColors.primary.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Text(
                                      'MAIN',
                                      style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: AppColors.primary),
                                    ),
                                  )
                                else if ((branches[idx].branchType ?? '').isNotEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.teal.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      branches[idx].branchType!.toUpperCase(),
                                      style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Colors.teal),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        if (authState.isSuperAdmin || authState.canWrite('settings'))
                          const DropdownMenuItem<int>(
                            value: -1,
                            child: Row(
                              children: [
                                Icon(Icons.add_circle_outline_rounded, size: 17, color: AppColors.primary),
                                SizedBox(width: 8),
                                Text(
                                  '+ Create New Company Branch...',
                                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.primary),
                                ),
                              ],
                            ),
                          ),
                      ],
                      onChanged: (val) async {
                        if (val == null) return;
                        if (val == -1) {
                          showCreateBranchModal(context, ref, company: activeComp);
                          return;
                        }
                        final matched = branches.cast<BranchInfo?>().firstWhere(
                              (b) => b?.id == val,
                              orElse: () => null,
                            );
                        if (matched != null) {
                          final navigator = Navigator.of(context);
                          await ref.read(authNotifierProvider.notifier).switchCompany(activeComp, branch: matched);
                          if (context.mounted && navigator.canPop()) {
                            navigator.pop();
                          }
                        }
                      },
                    ),
                  ),
                  if (branches.isNotEmpty && (authState.isSuperAdmin || authState.canWrite('settings'))) ...[
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      key: const Key('company_sheet_edit_active_branch_btn'),
                      tooltip: 'Edit Selected Branch',
                      icon: const Icon(Icons.edit_location_alt_outlined, size: 19),
                      onPressed: () {
                        final targetBr = branches.cast<BranchInfo?>().firstWhere(
                              (b) => b?.id == currentBranchId,
                              orElse: () => branches.first,
                            );
                        showEditBranchModal(
                          context,
                          ref,
                          company: activeComp,
                          branch: targetBr,
                        );
                      },
                    ),
                  ],
                ],
              );
            }),
          ],
          const SizedBox(height: 14),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: authState.companies.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (ctx, index) {
                final company = authState.companies[index];
                final isSelected = company.id == authState.activeCompany?.id;
                final activeBranchId = authState.activeBranch?.id;

                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? (isDark ? AppColors.darkBorder.withValues(alpha: 0.45) : const Color(0xFFF0F9FF))
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected
                          ? (isDark ? AppColors.primaryDark : AppColors.primary)
                          : borderColor,
                      width: isSelected ? 1.5 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        onTap: () async {
                          final navigator = Navigator.of(context);
                          await ref.read(authNotifierProvider.notifier).switchCompany(company);
                          if (context.mounted) {
                            navigator.pop();
                          }
                        },
                        borderRadius: BorderRadius.circular(8),
                        child: Row(
                          children: [
                            Builder(builder: (context) {
                              final nameLower = company.name.toLowerCase();
                              final ind = company.industry?.toLowerCase() ?? '';
                              final isDrinka = ind == 'packaged_water' ||
                                  nameLower.contains('drinka') ||
                                  nameLower.contains('mineral') ||
                                  nameLower.contains('20l') ||
                                  nameLower.contains('can');
                              final isDk = ind == 'bulk_water' ||
                                  nameLower.contains('dk') ||
                                  nameLower.contains('tanker') ||
                                  ind == 'general' ||
                                  ind.isEmpty;

                              if (isDrinka || isDk) {
                                return Container(
                                  width: 40,
                                  height: 40,
                                  padding: const EdgeInsets.all(3),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: isSelected
                                          ? (isDrinka ? AppColors.drinkaBrandBlue : AppColors.dkBrandGreen)
                                          : (isDark ? AppColors.darkBorder : const Color(0xFFCBD5E1)),
                                      width: isSelected ? 2 : 1,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withOpacity(0.06),
                                        blurRadius: 4,
                                      ),
                                    ],
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: Image.asset(
                                      isDrinka ? 'assets/images/drinka_logo.png' : 'assets/images/dk_logo.png',
                                      fit: BoxFit.contain,
                                    ),
                                  ),
                                );
                              }

                              return Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? (isDark ? AppColors.primaryDark : AppColors.primary)
                                      : (isDark ? AppColors.darkBorder : const Color(0xFFE2E8F0)),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  company.name.isNotEmpty ? company.name.substring(0, 1).toUpperCase() : 'C',
                                  style: TextStyle(
                                    color: isSelected ? Colors.white : titleColor,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18,
                                  ),
                                ),
                              );
                            }),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    company.name,
                                    style: AppTypography.label.copyWith(color: titleColor),
                                  ),
                                  if (company.industry != null) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      'Industry: ${company.industry} • ${company.branches.length} Branch(es)',
                                      style: AppTypography.caption.copyWith(color: subtitleColor),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (isSelected)
                              Icon(
                                Icons.check_circle_rounded,
                                color: isDark ? AppColors.primaryDark : AppColors.primary,
                                size: 22,
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ...company.branches.map((branch) {
                            final isBranchSelected = isSelected && branch.id == activeBranchId;
                            return ChoiceChip(
                              selected: isBranchSelected,
                              label: Text(
                                branch.code != null && branch.code!.isNotEmpty
                                    ? '${branch.name} (${branch.code})'
                                    : branch.name,
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                              ),
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) async {
                                final navigator = Navigator.of(context);
                                await ref
                                    .read(authNotifierProvider.notifier)
                                    .switchCompany(company, branch: branch);
                                if (context.mounted) {
                                  navigator.pop();
                                }
                              },
                            );
                          }),
                          ActionChip(
                            avatar: const Icon(Icons.add_location_alt_outlined, size: 15),
                            label: const Text('Add Branch', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => showCreateBranchModal(context, ref, company: company),
                          ),
                          if (company.branches.isNotEmpty)
                            ActionChip(
                              avatar: const Icon(Icons.edit_outlined, size: 15),
                              label: const Text('Edit Branch', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => showEditBranchModal(
                                context,
                                ref,
                                company: company,
                                branch: isSelected && authState.activeBranch != null
                                    ? company.branches.cast<BranchInfo?>().firstWhere(
                                          (b) => b?.id == authState.activeBranch!.id,
                                          orElse: () => company.branches.first,
                                        )
                                    : company.branches.first,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => showCreateCompanyModal(context, ref),
                  icon: const Icon(Icons.add_business_rounded, size: 18),
                  label: const Text('New Company'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    side: BorderSide(color: isDark ? AppColors.primaryDark : AppColors.primary),
                    foregroundColor: isDark ? AppColors.primaryDark : AppColors.primary,
                  ),
                ),
              ),
              if (authState.activeCompany != null) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => showCreateBranchModal(context, ref, company: authState.activeCompany),
                    icon: const Icon(Icons.account_tree_rounded, size: 18),
                    label: const Text('New Branch'),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  static void showCreateBranchModal(
    BuildContext context,
    WidgetRef ref, {
    CompanyInfo? company,
  }) {
    final authState = ref.read(authNotifierProvider);
    final companies = authState.companies;
    var targetCompany = company ?? authState.activeCompany ?? (companies.isNotEmpty ? companies.first : null);
    if (targetCompany == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please create or select a company first.')),
      );
      return;
    }

    int selectedCompanyId = targetCompany.id;
    String selectedBranchType = 'branch';
    final nameCtrl = TextEditingController();
    final codeCtrl = TextEditingController();
    final addressCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final whNameCtrl = TextEditingController();
    final whAddrCtrl = TextEditingController();
    bool createWarehouse = true;
    bool grantAllAdmins = true;
    bool isSaving = false;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    const branchTypes = [
      ('branch', 'Branch Office'),
      ('depot', 'Depot / Distribution Hub'),
      ('plant', 'Plant / Production Unit'),
      ('retail_outlet', 'Retail Outlet / Counter'),
      ('warehouse', 'Warehouse / Godown'),
      ('main', 'Main / Head Office'),
    ];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final resolvedCompany = companies.cast<CompanyInfo?>().firstWhere(
                (c) => c?.id == selectedCompanyId,
                orElse: () => targetCompany,
              )!;
          final mainBranch = resolvedCompany.branches.cast<BranchInfo?>().firstWhere(
                (b) => b?.isMain == true,
                orElse: () => resolvedCompany.branches.isNotEmpty ? resolvedCompany.branches.first : null,
              );

          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
            child: Container(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.90),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkCard : AppColors.lightCard,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              ),
              padding: const EdgeInsets.all(20),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Create Company Branch (Full Setup)',
                                style: AppTypography.section.copyWith(
                                  color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                                ),
                              ),
                              Text(
                                mainBranch != null
                                    ? '${resolvedCompany.name} · Main Branch: ${mainBranch.name}'
                                    : resolvedCompany.name,
                                style: AppTypography.caption.copyWith(
                                  color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (companies.isNotEmpty) ...[
                      DropdownButtonFormField<int>(
                        value: companies.any((c) => c.id == selectedCompanyId)
                            ? selectedCompanyId
                            : companies.first.id,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Parent Company *',
                          prefixIcon: Icon(Icons.business_rounded, size: 18),
                          border: OutlineInputBorder(),
                        ),
                        items: companies
                            .map((c) => DropdownMenuItem<int>(
                                  value: c.id,
                                  child: Text('${c.name} (${c.branches.length} branches)', overflow: TextOverflow.ellipsis),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setModalState(() => selectedCompanyId = v);
                        },
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Branch / Depot Name *',
                        hintText: 'e.g. Coimbatore Plant Depot',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: codeCtrl,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(
                              labelText: 'Branch Code (opt)',
                              hintText: 'Auto e.g. CBE_01',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: selectedBranchType,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Branch Type',
                              border: OutlineInputBorder(),
                            ),
                            items: branchTypes
                                .map((t) => DropdownMenuItem<String>(
                                      value: t.$1,
                                      child: Text(t.$2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5)),
                                    ))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setModalState(() => selectedBranchType = v);
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: addressCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Branch Address / Area',
                        hintText: '125 Industrial Estate, Coimbatore',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: phoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: 'Contact Phone',
                              hintText: '9842100000',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: emailCtrl,
                            keyboardType: TextInputType.emailAddress,
                            decoration: const InputDecoration(
                              labelText: 'Branch Email (opt)',
                              hintText: 'branch@company.in',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Auto-create Linked Warehouse / Godown',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      subtitle: const Text(
                        'Seeds document series for open FYs + stock godown + admin access',
                        style: TextStyle(fontSize: 11),
                      ),
                      value: createWarehouse,
                      onChanged: (v) => setModalState(() => createWarehouse = v),
                    ),
                    if (createWarehouse) ...[
                      TextField(
                        controller: whNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Warehouse / Godown Name (optional)',
                          hintText: 'Defaults to "{Branch Name} Warehouse"',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: whAddrCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Warehouse Address (optional)',
                          hintText: 'Defaults to branch address',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Grant branch access to all Company Admins',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      value: grantAllAdmins,
                      onChanged: (v) => setModalState(() => grantAllAdmins = v),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _setupChip('Voucher Series Seeded', Icons.receipt_long_rounded),
                        if (createWarehouse) _setupChip('Godown Ready', Icons.warehouse_outlined),
                        if (grantAllAdmins) _setupChip('Admin Access', Icons.verified_user_outlined),
                      ],
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: isSaving
                            ? null
                            : () async {
                                final name = nameCtrl.text.trim();
                                if (name.isEmpty) {
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                    const SnackBar(content: Text('Please enter a branch name')),
                                  );
                                  return;
                                }
                                setModalState(() => isSaving = true);
                                final created = await ref.read(authNotifierProvider.notifier).createBranch(
                                      companyId: selectedCompanyId,
                                      name: name,
                                      code: codeCtrl.text.trim(),
                                      branchType: selectedBranchType,
                                      address: addressCtrl.text.trim(),
                                      phone: phoneCtrl.text.trim(),
                                      email: emailCtrl.text.trim(),
                                      createWarehouse: createWarehouse,
                                      warehouseName: whNameCtrl.text.trim(),
                                      warehouseAddress: whAddrCtrl.text.trim(),
                                      grantAllAdmins: grantAllAdmins,
                                      switchActive: true,
                                    );
                                if (!ctx.mounted) return;
                                if (created != null) {
                                  Navigator.of(ctx).pop();
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text("Branch '${created.name}' provisioned & activated!")),
                                    );
                                  }
                                } else {
                                  setModalState(() => isSaving = false);
                                  final err = ref.read(authNotifierProvider).errorMessage ?? 'Failed to create branch';
                                  ScaffoldMessenger.of(ctx).showSnackBar(
                                    SnackBar(content: Text(err)),
                                  );
                                }
                              },
                        icon: isSaving
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.check_rounded, size: 18),
                        label: Text(isSaving ? 'Provisioning Branch...' : 'Create & Switch to Branch'),
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  static Future<BranchInfo?> showEditBranchModal(
    BuildContext context,
    WidgetRef ref, {
    CompanyInfo? company,
    BranchInfo? branch,
  }) async {
    final authState = ref.read(authNotifierProvider);
    final companies = authState.companies;
    final targetCompany =
        company ?? authState.activeCompany ?? (companies.isNotEmpty ? companies.first : null);
    if (targetCompany == null || targetCompany.branches.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No branches available to edit for this company.')),
      );
      return null;
    }

    var selectedBranch = branch ??
        (authState.activeCompany?.id == targetCompany.id && authState.activeBranch != null
            ? targetCompany.branches.cast<BranchInfo?>().firstWhere(
                  (b) => b?.id == authState.activeBranch!.id,
                  orElse: () => targetCompany.branches.first,
                )!
            : targetCompany.branches.first);

    const branchTypes = [
      ('branch', 'Branch Office'),
      ('depot', 'Depot / Distribution Hub'),
      ('plant', 'Plant / Production Unit'),
      ('retail_outlet', 'Retail Outlet / Counter'),
      ('warehouse', 'Warehouse / Godown'),
      ('main', 'Main / Head Office'),
    ];

    String resolveBranchType(BranchInfo br) {
      final raw = (br.branchType ?? '').trim().toLowerCase();
      if (branchTypes.any((t) => t.$1 == raw)) return raw;
      return br.isMain ? 'main' : 'branch';
    }

    String selectedBranchType = resolveBranchType(selectedBranch);
    final nameCtrl = TextEditingController(text: selectedBranch.name);
    final codeCtrl = TextEditingController(text: selectedBranch.code ?? '');
    final phoneCtrl = TextEditingController(text: selectedBranch.phone ?? '');
    final emailCtrl = TextEditingController(text: selectedBranch.email ?? '');
    final addressCtrl = TextEditingController(text: selectedBranch.address ?? '');
    bool isSaving = false;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return showModalBottomSheet<BranchInfo>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: Container(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.90),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkCard : AppColors.lightCard,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            ),
            padding: const EdgeInsets.all(20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Edit Company Branch',
                              style: AppTypography.section.copyWith(
                                color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                              ),
                            ),
                            Text(
                              targetCompany.name,
                              style: AppTypography.caption.copyWith(
                                color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                  if (targetCompany.branches.length > 1) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      value: selectedBranch.id,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Select Branch to Edit',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: targetCompany.branches
                          .map(
                            (b) => DropdownMenuItem<int>(
                              value: b.id,
                              child: Text(
                                (b.code ?? '').isNotEmpty ? '${b.name} (${b.code})' : b.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (val) {
                        if (val == null || val == selectedBranch.id) return;
                        final next = targetCompany.branches
                            .cast<BranchInfo?>()
                            .firstWhere((b) => b?.id == val, orElse: () => null);
                        if (next != null) {
                          setModalState(() {
                            selectedBranch = next;
                            selectedBranchType = resolveBranchType(next);
                            nameCtrl.text = next.name;
                            codeCtrl.text = next.code ?? '';
                            phoneCtrl.text = next.phone ?? '';
                            emailCtrl.text = next.email ?? '';
                            addressCtrl.text = next.address ?? '';
                          });
                        }
                      },
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: nameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Branch Name *',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: codeCtrl,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            labelText: 'Branch Code',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: selectedBranchType,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Branch Type',
                      border: OutlineInputBorder(),
                    ),
                    items: branchTypes
                        .map(
                          (t) => DropdownMenuItem<String>(
                            value: t.$1,
                            child: Text(t.$2),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) setModalState(() => selectedBranchType = val);
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: phoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Contact Phone',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(
                            labelText: 'Branch Email',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: addressCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Branch Address',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      key: const Key('save_edit_branch_btn'),
                      onPressed: isSaving
                          ? null
                          : () async {
                              final name = nameCtrl.text.trim();
                              if (name.isEmpty) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  const SnackBar(content: Text('Branch name is required')),
                                );
                                return;
                              }
                              setModalState(() => isSaving = true);
                              final updated = await ref
                                  .read(authNotifierProvider.notifier)
                                  .updateBranch(
                                    companyId: targetCompany.id,
                                    branchId: selectedBranch.id,
                                    name: name,
                                    code: codeCtrl.text.trim(),
                                    branchType: selectedBranchType,
                                    address: addressCtrl.text.trim(),
                                    phone: phoneCtrl.text.trim(),
                                    email: emailCtrl.text.trim(),
                                  );
                              if (!ctx.mounted) return;
                              if (updated != null) {
                                Navigator.of(ctx).pop(updated);
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text("Branch '${updated.name}' updated!")),
                                  );
                                }
                              } else {
                                setModalState(() => isSaving = false);
                                final err = ref.read(authNotifierProvider).errorMessage ??
                                    'Failed to update branch';
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  SnackBar(content: Text(err)),
                                );
                              }
                            },
                      icon: isSaving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.save_rounded, size: 18),
                      label: Text(isSaving ? 'Saving Branch...' : 'Save Branch Changes'),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static Widget _setupChip(String label, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: AppColors.primary),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.primary)),
        ],
      ),
    );
  }

  static void showCreateCompanyModal(
    BuildContext context,
    WidgetRef ref, {
    String? initialIndustry,
  }) {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final gstinCtrl = TextEditingController();
    String selectedIndustry =
        (initialIndustry != null && initialIndustry.trim().isNotEmpty)
            ? initialIndustry.trim()
            : 'bulk_water';
    String selectedTaxStatus = 'unregistered';

    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(ctx).bottom,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkCard : AppColors.lightCard,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            ),
            padding: const EdgeInsets.all(20),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Create Company',
                        style: AppTypography.section.copyWith(
                          color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Company / Business Name *',
                      hintText: 'e.g. DK Mineral Waters',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: selectedIndustry,
                    decoration: const InputDecoration(
                      labelText: 'Business Vertical *',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'packaged_water',
                        child: Text('Packaged Water (20L Cans)'),
                      ),
                      DropdownMenuItem(
                        value: 'bulk_water',
                        child: Text('Bulk Water Tankers (KL)'),
                      ),
                      DropdownMenuItem(
                        value: 'cafe_bakery',
                        child: Text('Cafe & Bakery POS'),
                      ),
                      DropdownMenuItem(
                        value: 'retail_fmcg',
                        child: Text('Retail / General Trade'),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        setModalState(() => selectedIndustry = val);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: selectedTaxStatus,
                    decoration: const InputDecoration(
                      labelText: 'GST Registration *',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'unregistered',
                        child: Text('Unregistered (Small Business)'),
                      ),
                      DropdownMenuItem(
                        value: 'regular',
                        child: Text('Regular GST Registered'),
                      ),
                      DropdownMenuItem(
                        value: 'composition',
                        child: Text('Composition Scheme'),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        setModalState(() => selectedTaxStatus = val);
                      }
                    },
                  ),
                  if (selectedTaxStatus != 'unregistered') ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: gstinCtrl,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: '15-digit GSTIN *',
                        hintText: '33AAAAA0000A1Z5',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Contact Phone Number',
                      hintText: '9842100000',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () async {
                        final name = nameCtrl.text.trim();
                        if (name.isEmpty) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(content: Text('Please enter company name')),
                          );
                          return;
                        }
                        Navigator.of(ctx).pop(); // close modal
                        if (Navigator.of(context).canPop()) {
                          Navigator.of(context).pop(); // close switcher if open
                        }

                        final newCompany = await ref.read(authNotifierProvider.notifier).createCompany(
                          name: name,
                          industry: selectedIndustry,
                          taxRegistrationStatus: selectedTaxStatus,
                          gstin: gstinCtrl.text.trim(),
                          phone: phoneCtrl.text.trim(),
                        );

                        if (newCompany != null && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text("Company '${newCompany.name}' created and activated!")),
                          );
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      child: const Text('Create & Launch Company'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
