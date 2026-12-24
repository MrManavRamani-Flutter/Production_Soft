import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/production_analytics.dart';
import '../../core/widgets/app_dropdown.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/app_text_field.dart';
import '../../models/khata_account.dart';
import '../../models/machine_unit.dart';
import '../../models/operator_profile.dart';
import '../../providers/production_state.dart';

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

  Widget _buildKhatasList(BuildContext context, ProductionState state) {
    final prefs = state.prefs;
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: state.khatas.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final k = state.khatas[i];
        final c = AppTheme.parseColor(k.colorHex);
        return Card(
          child: ListTile(
            leading: CircleAvatar(backgroundColor: c, child: Text('${k.displayOrder}', style: TextStyle(color: AppTheme.contrastText(c)))),
            title: Text(k.name, style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(14, prefs))),
            subtitle: Text('Area: ${k.area.isEmpty ? "-" : k.area} • ${k.notes}'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(icon: const Icon(Icons.edit_outlined), onPressed: () => _openKhataDialog(context, state, existing: k)),
                IconButton(
                  icon: const Icon(Icons.delete_outline, color: AppTheme.dangerRed),
                  onPressed: () async {
                    if (k.id != null) await state.deleteKhata(k.id!);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMachinesList(BuildContext context, ProductionState state) {
    final prefs = state.prefs;
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: state.machines.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final m = state.machines[i];
        return Card(
          child: ListTile(
            leading: CircleAvatar(child: Text(m.machineNo.replaceAll('M-', ''))),
            title: Text('${m.khataName} • ${m.machineNo} (${m.headCapacity} Heads)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(14, prefs))),
            subtitle: Text('${m.name}${m.defaultOperator.isNotEmpty ? " • Default: ${m.defaultOperator}" : ""}'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(icon: const Icon(Icons.edit_outlined), onPressed: () => _openMachineDialog(context, state, existing: m)),
                IconButton(
                  icon: const Icon(Icons.delete_outline, color: AppTheme.dangerRed),
                  onPressed: () async {
                    if (m.id != null) await state.deleteMachine(m.id!);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildOperatorsList(BuildContext context, ProductionState state) {
    final prefs = state.prefs;
    final report = ProductionAnalytics.analyze(
      state.entries,
      knownOperators: state.operators.map((o) => o.name).toList(),
    );
    final attMap = {
      for (final r in report.operatorRanks) r.operatorName.toUpperCase(): r,
    };
    final fmt = NumberFormat.decimalPattern('en_IN');

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: state.operators.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final o = state.operators[i];
        final att = attMap[o.name.trim().toUpperCase()];
        return Card(
          child: ListTile(
            leading: CircleAvatar(child: Text('${i + 1}')),
            title: Row(
              children: [
                Text(o.name, style: TextStyle(fontWeight: FontWeight.bold, fontSize: AppTheme.scaled(14, prefs))),
                if (att != null && att.totalShifts > 0) ...[
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppTheme.infoBlue.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Rank #${att.rank} • Present: ${att.presentDays}d (D:${att.dayShifts} / N:${att.nightShifts}) • Avg: ${fmt.format(att.avgStitch.round())}',
                      style: TextStyle(fontSize: AppTheme.scaled(11, prefs), color: AppTheme.infoBlue, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ],
            ),
            subtitle: Text('Machines: ${o.assignedMachines.isEmpty ? "All" : o.assignedMachines.join(", ")}'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(icon: const Icon(Icons.edit_outlined), onPressed: () => _openOperatorDialog(context, state, existing: o)),
                IconButton(
                  icon: const Icon(Icons.delete_outline, color: AppTheme.dangerRed),
                  onPressed: () async {
                    if (o.id != null) await state.deleteOperator(o.id!);
                  },
                ),
              ],
            ),
          ),
        );
      },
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

