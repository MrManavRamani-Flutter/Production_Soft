import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/production_analytics.dart';
import '../../core/widgets/app_dropdown.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../models/khata_account.dart';
import '../../models/machine_unit.dart';
import '../../models/operator_profile.dart';
import '../../providers/production_state.dart';
import 'operator_detail_screen.dart';

/// Master setup screen for Khata Accounts, Machines, and Operators.
class MastersScreen extends StatefulWidget {
  const MastersScreen({super.key});

  @override
  State<MastersScreen> createState() => _MastersScreenState();
}

class _MastersScreenState extends State<MastersScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          decoration: BoxDecoration(
            color: AppTheme.cardBg(context, prefs),
            border: Border(bottom: BorderSide(color: AppTheme.border(context, prefs))),
          ),
          child: Row(
            children: [
              SegmentedButton<int>(
                segments: [
                  ButtonSegment(value: 0, label: Text('Khatas (${state.khatas.length})')),
                  ButtonSegment(value: 1, label: Text('Machines (${state.machines.length})')),
                  ButtonSegment(value: 2, label: Text('Operators (${state.operators.length})')),
                ],
                selected: {_tab},
                onSelectionChanged: (v) => setState(() => _tab = v.first),
              ),
              const Spacer(),
              ElevatedButton.icon(
                onPressed: () {
                  if (_tab == 0) _openKhataDialog(context, state);
                  if (_tab == 1) _openMachineDialog(context, state);
                  if (_tab == 2) _openOperatorDialog(context, state);
                },
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(_tab == 0 ? 'Add Khata' : (_tab == 1 ? 'Add Machine' : 'Add Operator')),
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: AppTheme.contrastText(accent),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _tab == 0
              ? _buildKhatasList(context, state)
              : (_tab == 1 ? _buildMachinesList(context, state) : _buildOperatorsList(context, state)),
        ),
      ],
    );
  }

  Widget _excelHeader(BuildContext context, List<(String, int, TextAlign)> cols, dynamic prefs, Color border) {
    return Container(
      height: AppTheme.rowHeight(prefs),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSubtle(context, prefs),
        border: Border(bottom: BorderSide(color: border, width: 1.2)),
      ),
      child: Row(
        children: cols
            .map((c) => Expanded(
                  flex: c.$2,
                  child: Container(
                    alignment: c.$3 == TextAlign.right
                        ? Alignment.centerRight
                        : (c.$3 == TextAlign.center ? Alignment.center : Alignment.centerLeft),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(border: Border(right: BorderSide(color: border.withValues(alpha: 0.45), width: 0.6))),
                    child: Text(
                      c.$1,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(11.5, prefs)),
                    ),
                  ),
                ))
            .toList(),
      ),
    );
  }

  Widget _excelCell(
    BuildContext context,
    String text,
    int flex,
    dynamic prefs,
    Color border, {
    TextAlign align = TextAlign.left,
    Color? color,
    FontWeight? weight,
  }) {
    return Expanded(
      flex: flex,
      child: Container(
        height: double.infinity,
        alignment: align == TextAlign.right
            ? Alignment.centerRight
            : (align == TextAlign.center ? Alignment.center : Alignment.centerLeft),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          border: Border(
            right: BorderSide(color: border.withValues(alpha: 0.4), width: 0.6),
            bottom: BorderSide(color: border.withValues(alpha: 0.5), width: 0.6),
          ),
        ),
        child: Tooltip(
          message: text,
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: align,
            style: TextStyle(fontSize: AppTheme.scaled(12, prefs), color: color, fontWeight: weight),
          ),
        ),
      ),
    );
  }

  Widget _actionCell(BuildContext context, Color border, {required VoidCallback onEdit, required VoidCallback onDelete}) {
    return Expanded(
      flex: 4,
      child: Container(
        height: double.infinity,
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: border.withValues(alpha: 0.5), width: 0.6))),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              icon: const Icon(Icons.edit_outlined, size: 16),
              tooltip: AppStrings.btnEdit,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              onPressed: onEdit,
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline, size: 16, color: AppTheme.dangerRed),
              tooltip: AppStrings.btnDelete,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKhatasList(BuildContext context, ProductionState state) {
    final prefs = state.prefs;
    final border = AppTheme.border(context, prefs);
    return Column(
      children: [
        _excelHeader(context, const [
          ('#', 2, TextAlign.center),
          ('Order', 3, TextAlign.center),
          ('Khata Name', 8, TextAlign.left),
          ('Area', 6, TextAlign.left),
          ('Notes', 14, TextAlign.left),
          ('Action', 4, TextAlign.center),
        ], prefs, border),
        Expanded(
          child: ListView.builder(
            itemCount: state.khatas.length,
            itemBuilder: (_, i) {
              final k = state.khatas[i];
              final c = AppTheme.parseColor(k.colorHex);
              final bg = i.isEven ? Colors.transparent : AppTheme.surfaceSubtle(context, prefs).withValues(alpha: 0.35);
              return Container(
                height: AppTheme.rowHeight(prefs),
                color: bg,
                child: Row(
                  children: [
                    _excelCell(context, '${i + 1}', 2, prefs, border, align: TextAlign.center, color: AppTheme.textSecondary(context, prefs)),
                    _excelCell(context, '${k.displayOrder}', 3, prefs, border, align: TextAlign.center, color: c, weight: FontWeight.bold),
                    _excelCell(context, k.name, 8, prefs, border, weight: FontWeight.bold),
                    _excelCell(context, k.area.isEmpty ? '-' : k.area, 6, prefs, border),
                    _excelCell(context, k.notes.isEmpty ? '-' : k.notes, 14, prefs, border),
                    _actionCell(
                      context,
                      border,
                      onEdit: () => _openKhataDialog(context, state, existing: k),
                      onDelete: () async {
                        final ok = await showConfirmDialog(
                          context,
                          title: 'Delete Khata?',
                          message: 'Delete "${k.name}"?',
                          confirmLabel: 'Delete',
                          confirmColor: AppTheme.dangerRed,
                        );
                        if (ok && k.id != null) await state.deleteKhata(k.id!);
                      },
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMachinesList(BuildContext context, ProductionState state) {
    final prefs = state.prefs;
    final border = AppTheme.border(context, prefs);
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    return Column(
      children: [
        _excelHeader(context, const [
          ('#', 2, TextAlign.center),
          ('Khata', 6, TextAlign.left),
          ('M.No', 4, TextAlign.center),
          ('Heads', 4, TextAlign.center),
          ('Machine Name', 8, TextAlign.left),
          ('Default Operator', 7, TextAlign.left),
          ('Action', 4, TextAlign.center),
        ], prefs, border),
        Expanded(
          child: ListView.builder(
            itemCount: state.machines.length,
            itemBuilder: (_, i) {
              final m = state.machines[i];
              final bg = i.isEven ? Colors.transparent : AppTheme.surfaceSubtle(context, prefs).withValues(alpha: 0.35);
              return Container(
                height: AppTheme.rowHeight(prefs),
                color: bg,
                child: Row(
                  children: [
                    _excelCell(context, '${i + 1}', 2, prefs, border, align: TextAlign.center, color: AppTheme.textSecondary(context, prefs)),
                    _excelCell(context, m.khataName, 6, prefs, border, weight: FontWeight.w600),
                    _excelCell(context, m.machineNo, 4, prefs, border, align: TextAlign.center, color: accent, weight: FontWeight.bold),
                    _excelCell(context, '${m.headCapacity}', 4, prefs, border, align: TextAlign.center),
                    _excelCell(context, m.name.isEmpty ? '-' : m.name, 8, prefs, border),
                    _excelCell(context, m.defaultOperator.isEmpty ? '-' : m.defaultOperator, 7, prefs, border),
                    _actionCell(
                      context,
                      border,
                      onEdit: () => _openMachineDialog(context, state, existing: m),
                      onDelete: () async {
                        final ok = await showConfirmDialog(
                          context,
                          title: 'Delete Machine?',
                          message: 'Delete "${m.khataName} - ${m.machineNo}"?',
                          confirmLabel: 'Delete',
                          confirmColor: AppTheme.dangerRed,
                        );
                        if (ok && m.id != null) await state.deleteMachine(m.id!);
                      },
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildOperatorsList(BuildContext context, ProductionState state) {
    final prefs = state.prefs;
    final border = AppTheme.border(context, prefs);
    final report = ProductionAnalytics.analyze(
      state.entries,
      knownOperators: state.operators.map((o) => o.name).toList(),
    );
    final attMap = {
      for (final r in report.operatorRanks) r.operatorName.toUpperCase(): r,
    };
    final fmt = NumberFormat.decimalPattern('en_IN');

    return Column(
      children: [
        _excelHeader(context, const [
          ('#', 2, TextAlign.center),
          ('Rank', 3, TextAlign.center),
          ('Operator Name', 7, TextAlign.left),
          ('Assigned Machines', 9, TextAlign.left),
          ('Present Days', 4, TextAlign.center),
          ('Day', 3, TextAlign.center),
          ('Night', 3, TextAlign.center),
          ('Shifts', 3, TextAlign.center),
          ('Avg Stitch', 5, TextAlign.right),
          ('Total Amount', 5, TextAlign.right),
          ('Action', 4, TextAlign.center),
        ], prefs, border),
        Expanded(
          child: ListView.builder(
            itemCount: state.operators.length,
            itemBuilder: (_, i) {
              final o = state.operators[i];
              final att = attMap[o.name.trim().toUpperCase()];
              final bg = i.isEven ? Colors.transparent : AppTheme.surfaceSubtle(context, prefs).withValues(alpha: 0.35);
              return InkWell(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => OperatorDetailScreen(operatorName: o.name)),
                ),
                child: Container(
                  height: AppTheme.rowHeight(prefs),
                  color: bg,
                  child: Row(
                    children: [
                      _excelCell(context, '${i + 1}', 2, prefs, border, align: TextAlign.center, color: AppTheme.textSecondary(context, prefs)),
                      _excelCell(context, att != null && att.totalShifts > 0 ? '#${att.rank}' : '-', 3, prefs, border, align: TextAlign.center, color: AppTheme.warningAmber, weight: FontWeight.bold),
                      _excelCell(context, o.name, 7, prefs, border, weight: FontWeight.bold, color: AppTheme.infoBlue),
                      _excelCell(context, o.assignedMachines.isEmpty ? 'All' : o.assignedMachines.join(', '), 9, prefs, border),
                      _excelCell(context, '${att?.presentDays ?? 0}', 4, prefs, border, align: TextAlign.center, color: AppTheme.infoBlue, weight: FontWeight.w600),
                      _excelCell(context, '${att?.dayShifts ?? 0}', 3, prefs, border, align: TextAlign.center),
                      _excelCell(context, '${att?.nightShifts ?? 0}', 3, prefs, border, align: TextAlign.center),
                      _excelCell(context, '${att?.totalShifts ?? 0}', 3, prefs, border, align: TextAlign.center),
                      _excelCell(context, att != null && att.totalShifts > 0 ? fmt.format(att.avgStitch.round()) : '-', 5, prefs, border, align: TextAlign.right),
                      _excelCell(context, att != null && att.totalAmount > 0 ? '₹${NumberFormat('#,##,##0.00').format(att.totalAmount)}' : '-', 5, prefs, border, align: TextAlign.right, color: AppTheme.successGreen, weight: FontWeight.w600),
                      _actionCell(
                        context,
                        border,
                        onEdit: () => _openOperatorDialog(context, state, existing: o),
                        onDelete: () async {
                          final ok = await showConfirmDialog(
                            context,
                            title: 'Delete Operator?',
                            message: 'Delete operator "${o.name}"?',
                            confirmLabel: 'Delete',
                            confirmColor: AppTheme.dangerRed,
                          );
                          if (ok && o.id != null) await state.deleteOperator(o.id!);
                        },
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Future<void> _openKhataDialog(BuildContext context, ProductionState state, {KhataAccount? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final areaCtrl = TextEditingController(text: existing?.area ?? '');
    final orderCtrl = TextEditingController(text: '${existing?.displayOrder ?? (state.khatas.length + 1)}');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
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
              AppTextField(label: 'Notes', controller: notesCtrl, prefs: state.prefs),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text(AppStrings.btnCancel)),
          ElevatedButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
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
            },
            child: const Text(AppStrings.btnSave),
          ),
        ],
      ),
    );
  }

  Future<void> _openMachineDialog(BuildContext context, ProductionState state, {MachineUnit? existing}) async {
    final noCtrl = TextEditingController(text: existing?.machineNo ?? '');
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final headsCtrl = TextEditingController(text: '${existing?.headCapacity ?? 23}');
    String khata = existing?.khataName ?? (state.khatas.isNotEmpty ? state.khatas.first.name : 'Beads');
    final opCtrl = TextEditingController(text: existing?.defaultOperator ?? '');
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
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
                AppTextField(label: 'Machine No. (e.g. M-01)', controller: noCtrl, prefs: state.prefs),
                const SizedBox(height: 10),
                AppTextField(label: 'Machine Name', controller: nameCtrl, prefs: state.prefs),
                const SizedBox(height: 10),
                AppTextField(label: 'Head Capacity', controller: headsCtrl, prefs: state.prefs, keyboardType: TextInputType.number),
                const SizedBox(height: 10),
                AppTextField(label: 'Default Operator', controller: opCtrl, prefs: state.prefs),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text(AppStrings.btnCancel)),
            ElevatedButton(
              onPressed: () async {
                if (noCtrl.text.trim().isEmpty) return;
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
              },
              child: const Text(AppStrings.btnSave),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openOperatorDialog(BuildContext context, ProductionState state, {OperatorProfile? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final selected = <String>{...?existing?.assignedMachines};
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null ? 'Add Operator' : 'Edit Operator'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppTextField(label: 'Operator Name', controller: nameCtrl, prefs: state.prefs),
                  const SizedBox(height: 10),
                  AppTextField(label: 'Phone', controller: phoneCtrl, prefs: state.prefs),
                  const SizedBox(height: 12),
                  const Text('Assign Khata Machines:', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: state.machines.map((m) {
                      final key = OperatorProfile.machineKey(m.khataName, m.machineNo);
                      final isOn = selected.contains(key);
                      return FilterChip(
                        label: Text('${m.khataName}: ${m.machineNo}'),
                        selected: isOn,
                        onSelected: (v) => setLocal(() => v ? selected.add(key) : selected.remove(key)),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text(AppStrings.btnCancel)),
            ElevatedButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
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
                ));
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) AppSnackBar.showSuccess(context, message: 'Operator saved.');
              },
              child: const Text(AppStrings.btnSave),
            ),
          ],
        ),
      ),
    );
  }
}

