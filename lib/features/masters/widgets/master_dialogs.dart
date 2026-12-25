import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_dropdown.dart';
import '../../../core/widgets/app_snack_bar.dart';
import '../../../core/widgets/app_text_field.dart';
import '../../../core/widgets/confirm_dialog.dart';
import '../../../core/widgets/shortcut_badge.dart';
import '../../../models/khata_account.dart';
import '../../../models/machine_unit.dart';
import '../../../models/operator_profile.dart';
import '../../../providers/production_state.dart';

Future<void> openKhataDialog(BuildContext context, ProductionState state, {KhataAccount? existing}) async {
  final nameCtrl = TextEditingController(text: existing?.name ?? '');
  final areaCtrl = TextEditingController(text: existing?.area ?? '');
  final orderCtrl = TextEditingController(text: '${existing?.displayOrder ?? (state.khatas.length + 1)}');
  final notesCtrl = TextEditingController(text: existing?.notes ?? '');

  Future<void> save(BuildContext ctx) async {
    final name = nameCtrl.text.trim();
    if (name.isEmpty) return;
    final dup = state.khatas
        .where((k) => k.id != existing?.id && k.name.trim().toLowerCase() == name.toLowerCase())
        .firstOrNull;
    if (dup != null) {
      AppSnackBar.showError(
        ctx,
        message: 'Khata "${dup.name}" already exists (Order #${dup.displayOrder}${dup.area.isNotEmpty ? ', Area: ${dup.area}' : ''}).',
      );
      return;
    }
    if (existing != null) {
      final ok = await showConfirmDialog(
        ctx,
        title: 'Confirm Edit',
        message: 'Save changes to Khata "${nameCtrl.text.trim()}"?',
        confirmLabel: 'Update',
      );
      if (!ok) return;
    }
    await state.saveKhata(KhataAccount(
      id: existing?.id,
      name: nameCtrl.text.trim(),
      area: areaCtrl.text.trim(),
      displayOrder: int.tryParse(orderCtrl.text.trim()) ?? 0,
      colorHex: existing?.colorHex ?? '#2563EB',
      notes: notesCtrl.text.trim(),
    ));
    if (ctx.mounted) Navigator.pop(ctx);
    if (context.mounted) AppSnackBar.showSuccess(context, message: 'Khata saved.');
  }

  await showDialog<void>(
    context: context,
    builder: (ctx) => CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): () => save(ctx),
        const SingleActivator(LogicalKeyboardKey.enter, control: true): () => save(ctx),
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(ctx),
      },
      child: AlertDialog(
        title: Text(existing == null ? 'Add Khata' : 'Edit Khata'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppTextField(label: 'Khata Name', controller: nameCtrl, prefs: state.prefs),
              const SizedBox(height: 10),
              AppTextField(label: 'Area', controller: areaCtrl, prefs: state.prefs),
              const SizedBox(height: 10),
              AppTextField(label: 'Display Order', controller: orderCtrl, prefs: state.prefs, keyboardType: TextInputType.number),
              const SizedBox(height: 10),
              AppTextField(label: 'Notes', controller: notesCtrl, prefs: state.prefs, textInputAction: TextInputAction.done, onFieldSubmitted: (_) => save(ctx)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('${AppStrings.btnCancel} (Esc)')),
          ElevatedButton(onPressed: () => save(ctx), child: Text('${AppStrings.btnSave} (${ShortcutLabels.combo('↵')})')),
        ],
      ),
    ),
  );
}

Future<void> openMachineDialog(BuildContext context, ProductionState state, {MachineUnit? existing}) async {
  final noCtrl = TextEditingController(text: existing?.machineNo ?? '');
  final nameCtrl = TextEditingController(text: existing?.name ?? '');
  final headsCtrl = TextEditingController(text: '${existing?.headCapacity ?? 23}');
  String khata = existing?.khataName ?? (state.khatas.isNotEmpty ? state.khatas.first.name : 'Beads');
  final opCtrl = TextEditingController(text: existing?.defaultOperator ?? '');

  Future<void> save(BuildContext ctx) async {
    final mNo = noCtrl.text.trim().toUpperCase();
    if (mNo.isEmpty) return;
    final dup = state.machines
        .where((m) =>
            m.id != existing?.id &&
            m.khataName.trim().toLowerCase() == khata.trim().toLowerCase() &&
            m.machineNo.trim().toUpperCase() == mNo)
        .firstOrNull;
    if (dup != null) {
      AppSnackBar.showError(
        ctx,
        message: 'Machine "${dup.machineNo}" already exists in Khata "${dup.khataName}" (Heads: ${dup.headCapacity}, Name: ${dup.name}).',
      );
      return;
    }
    if (existing != null) {
      final ok = await showConfirmDialog(
        ctx,
        title: 'Confirm Edit',
        message: 'Save changes to Machine "${noCtrl.text.trim().toUpperCase()}"?',
        confirmLabel: 'Update',
      );
      if (!ok) return;
    }
    await state.saveMachine(MachineUnit(
      id: existing?.id,
      machineNo: noCtrl.text.trim().toUpperCase(),
      name: nameCtrl.text.trim(),
      khataName: khata,
      headCapacity: int.tryParse(headsCtrl.text.trim()) ?? 23,
      defaultOperator: opCtrl.text.trim().toUpperCase(),
    ));
    if (ctx.mounted) Navigator.pop(ctx);
    if (context.mounted) AppSnackBar.showSuccess(context, message: 'Machine saved.');
  }

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.enter, meta: true): () => save(ctx),
          const SingleActivator(LogicalKeyboardKey.enter, control: true): () => save(ctx),
          const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(ctx),
        },
        child: AlertDialog(
          title: Text(existing == null ? 'Add Machine' : 'Edit Machine'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppDropdown<String>(
                  label: 'Khata',
                  value: state.khatas.any((k) => k.name == khata) ? khata : (state.khatas.firstOrNull?.name ?? khata),
                  items: state.khatas.map((k) => DropdownMenuItem(value: k.name, child: Text(k.name))).toList(),
                  onChanged: (v) => setLocal(() => khata = v ?? khata),
                  prefs: state.prefs,
                ),
                const SizedBox(height: 10),
                AppTextField(label: 'Machine No. (e.g. M-01)', controller: noCtrl, prefs: state.prefs, uppercase: true),
                const SizedBox(height: 10),
                AppTextField(label: 'Machine Name', controller: nameCtrl, prefs: state.prefs, uppercase: true),
                const SizedBox(height: 10),
                AppTextField(label: 'Head Capacity', controller: headsCtrl, prefs: state.prefs, keyboardType: TextInputType.number),
                const SizedBox(height: 10),
                AppTextField(label: 'Default Operator', controller: opCtrl, prefs: state.prefs, uppercase: true, textInputAction: TextInputAction.done, onFieldSubmitted: (_) => save(ctx)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('${AppStrings.btnCancel} (Esc)')),
            ElevatedButton(onPressed: () => save(ctx), child: Text('${AppStrings.btnSave} (${ShortcutLabels.combo('↵')})')),
          ],
        ),
      ),
    ),
  );
}

Future<void> openOperatorDialog(BuildContext context, ProductionState state, {OperatorProfile? existing}) async {
  final nameCtrl = TextEditingController(text: existing?.name ?? '');
  final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
  final selected = <String>{...?existing?.assignedMachines};
  bool isActive = existing?.isActive ?? true;

  final byKhata = <String, List<MachineUnit>>{};
  for (final m in state.machines) {
    byKhata.putIfAbsent(m.khataName, () => []).add(m);
  }

  Future<void> save(BuildContext ctx) async {
    final opName = nameCtrl.text.trim().toUpperCase();
    if (opName.isEmpty) return;
    final dup = state.operators
        .where((o) => o.id != existing?.id && o.name.trim().toUpperCase() == opName)
        .firstOrNull;
    if (dup != null) {
      AppSnackBar.showError(
        ctx,
        message: 'Operator "${dup.name}" already exists (${dup.isActive ? 'ACTIVE' : 'INACTIVE'}, Machines: ${dup.assignedMachines.isEmpty ? 'Unassigned' : dup.assignedMachines.join(', ')}).',
      );
      return;
    }
    if (existing != null) {
      final ok = await showConfirmDialog(
        ctx,
        title: 'Confirm Edit',
        message: 'Save changes to Operator "${nameCtrl.text.trim().toUpperCase()}"?',
        confirmLabel: 'Update',
      );
      if (!ok) return;
    }
    await state.saveOperator(OperatorProfile(
      id: existing?.id,
      name: nameCtrl.text.trim().toUpperCase(),
      phone: phoneCtrl.text.trim(),
      assignedMachines: selected.toList()..sort(),
      isActive: isActive,
    ));
    if (ctx.mounted) Navigator.pop(ctx);
    if (context.mounted) AppSnackBar.showSuccess(context, message: 'Operator saved.');
  }

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.enter, meta: true): () => save(ctx),
          const SingleActivator(LogicalKeyboardKey.enter, control: true): () => save(ctx),
          const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(ctx),
        },
        child: AlertDialog(
          title: Text(existing == null ? 'Add Operator' : 'Edit Operator'),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: AppTextField(label: 'Operator Name', controller: nameCtrl, prefs: state.prefs, uppercase: true),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: AppTextField(label: 'Phone', controller: phoneCtrl, prefs: state.prefs, textInputAction: TextInputAction.done, onFieldSubmitted: (_) => save(ctx)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(isActive ? 'Operator Status: ACTIVE' : 'Operator Status: INACTIVE', style: TextStyle(fontWeight: FontWeight.bold, color: isActive ? AppTheme.successGreen : AppTheme.dangerRed)),
                    value: isActive,
                    onChanged: (v) => setLocal(() => isActive = v),
                  ),
                  const Divider(height: 12),
                  Row(
                    children: [
                      const Text('Assign Khata Machines', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      const Spacer(),
                      Text('${selected.length} selected', style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary(context, state.prefs))),
                      const SizedBox(width: 8),
                      if (selected.isNotEmpty)
                        TextButton(
                          onPressed: () => setLocal(selected.clear),
                          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                          child: const Text('Clear All'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 230),
                    child: ListView(
                      shrinkWrap: true,
                      children: byKhata.entries.map((entry) {
                        final keys = entry.value.map((m) => OperatorProfile.machineKey(m.khataName, m.machineNo)).toList();
                        final count = keys.where(selected.contains).length;
                        final accent = AppTheme.parseColor(state.prefs.accentColorHex);
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceSubtle(context, state.prefs),
                            borderRadius: BorderRadius.circular(state.prefs.borderRadius),
                            border: Border.all(color: AppTheme.border(context, state.prefs)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text('${entry.key} ($count/${entry.value.length})', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: accent)),
                                  const Spacer(),
                                  InkWell(
                                    onTap: () => setLocal(() => selected.addAll(keys)),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      child: Text('All', style: TextStyle(fontSize: 11, color: accent, fontWeight: FontWeight.w600)),
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () => setLocal(() => selected.removeAll(keys)),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      child: Text('Clear', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary(context, state.prefs))),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 5,
                                runSpacing: 5,
                                children: entry.value.map((m) {
                                  final key = OperatorProfile.machineKey(m.khataName, m.machineNo);
                                  final isOn = selected.contains(key);
                                  return FilterChip(
                                    label: Text(m.machineNo, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                                    selected: isOn,
                                    visualDensity: VisualDensity.compact,
                                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    onSelected: (v) => setLocal(() => v ? selected.add(key) : selected.remove(key)),
                                  );
                                }).toList(),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('${AppStrings.btnCancel} (Esc)')),
            ElevatedButton(onPressed: () => save(ctx), child: Text('${AppStrings.btnSave} (${ShortcutLabels.combo('↵')})')),
          ],
        ),
      ),
    ),
  );
}
