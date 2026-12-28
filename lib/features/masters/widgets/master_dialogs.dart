import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/database/schema/db_schema.dart';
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

Widget _inlineErrorBanner(BuildContext context, ProductionState state, String? error) {
  if (error == null) return const SizedBox.shrink();
  return Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 10),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: AppTheme.dangerRed.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(state.prefs.borderRadius),
      border: Border.all(color: AppTheme.dangerRed.withValues(alpha: 0.6)),
    ),
    child: Row(
      children: [
        const Icon(Icons.error_outline_rounded, color: AppTheme.dangerRed, size: 17),
        const SizedBox(width: 8),
        Expanded(
          child: SelectionArea(
            child: Text(
              error,
              style: TextStyle(
                fontSize: AppTheme.scaled(12, state.prefs),
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimary(context, state.prefs),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

Future<void> openKhataDialog(BuildContext context, ProductionState state, {KhataAccount? existing}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _KhataDialog(state: state, existing: existing),
  );
}

Future<void> openMachineDialog(BuildContext context, ProductionState state, {MachineUnit? existing}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _MachineDialog(state: state, existing: existing),
  );
}

Future<void> openOperatorDialog(BuildContext context, ProductionState state, {OperatorProfile? existing}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _OperatorDialog(state: state, existing: existing),
  );
}

class _KhataDialog extends StatefulWidget {
  final ProductionState state;
  final KhataAccount? existing;
  const _KhataDialog({required this.state, this.existing});

  @override
  State<_KhataDialog> createState() => _KhataDialogState();
}

class _KhataDialogState extends State<_KhataDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _areaCtrl;
  late final TextEditingController _orderCtrl;
  late final TextEditingController _notesCtrl;
  late bool _isActive;
  String? _inlineError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _areaCtrl = TextEditingController(text: e?.area ?? '');
    _orderCtrl = TextEditingController(text: '${e?.displayOrder ?? (widget.state.khatas.length + 1)}');
    _notesCtrl = TextEditingController(text: e?.notes ?? '');
    _isActive = e?.isActive ?? true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _areaCtrl.dispose();
    _orderCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final raw = _nameCtrl.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (raw.isEmpty) {
      setState(() => _inlineError = 'Khata Name is required.');
      return;
    }
    final name = DbSchema.canonicalKhataName(raw);
    final dup = widget.state.khatas
        .where((k) =>
            k.id != widget.existing?.id &&
            DbSchema.canonicalKhataName(k.name.replaceAll(RegExp(r'\s+'), ' ').trim()).toLowerCase() ==
                name.toLowerCase())
        .firstOrNull;
    if (dup != null) {
      setState(() => _inlineError =
          'Khata "${dup.name}" already exists (Order #${dup.displayOrder}${dup.area.isNotEmpty ? ', Area: ${dup.area}' : ''}).');
      return;
    }
    _saving = true;
    try {
      if (widget.existing != null) {
        final ok = await showPasswordConfirmDialog(
          context,
          title: 'Confirm Khata Update',
          message: 'Enter password to save changes to Khata "$name".',
          confirmLabel: 'Update',
        );
        if (!ok || !mounted) return;
      }
      await widget.state.saveKhata(KhataAccount(
        id: widget.existing?.id,
        name: name,
        area: _areaCtrl.text.trim(),
        displayOrder: int.tryParse(_orderCtrl.text.trim()) ?? 0,
        colorHex: widget.existing?.colorHex ?? '#2563EB',
        isActive: _isActive,
        notes: _notesCtrl.text.trim(),
      ));
      if (!mounted) return;
      final nav = Navigator.of(context);
      nav.pop();
      AppSnackBar.showSuccess(nav.context, message: 'Khata saved.');
    } finally {
      _saving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = widget.state.prefs;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): _save,
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(context),
      },
      child: AlertDialog(
        title: Text(widget.existing == null ? 'Add Khata' : 'Edit Khata'),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppTextField(label: 'Khata Name', controller: _nameCtrl, prefs: prefs),
                const SizedBox(height: 10),
                AppTextField(label: 'Area', controller: _areaCtrl, prefs: prefs),
                const SizedBox(height: 10),
                AppTextField(label: 'Display Order', controller: _orderCtrl, prefs: prefs, keyboardType: TextInputType.number),
                const SizedBox(height: 10),
                AppTextField(label: 'Notes', controller: _notesCtrl, prefs: prefs, textInputAction: TextInputAction.done, onFieldSubmitted: (_) => _save()),
                const SizedBox(height: 6),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(_isActive ? 'Status: ACTIVE' : 'Status: INACTIVE',
                      style: TextStyle(fontWeight: FontWeight.bold, color: _isActive ? AppTheme.successGreen : AppTheme.dangerRed)),
                  value: _isActive,
                  onChanged: (v) => setState(() => _isActive = v),
                ),
                _inlineErrorBanner(context, widget.state, _inlineError),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('${AppStrings.btnCancel} (Esc)')),
          ElevatedButton(onPressed: _save, child: Text('${AppStrings.btnSave} (${ShortcutLabels.combo('↵')})')),
        ],
      ),
    );
  }
}

class _MachineDialog extends StatefulWidget {
  final ProductionState state;
  final MachineUnit? existing;
  const _MachineDialog({required this.state, this.existing});

  @override
  State<_MachineDialog> createState() => _MachineDialogState();
}

class _MachineDialogState extends State<_MachineDialog> {
  late final TextEditingController _noCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _headsCtrl;
  late final TextEditingController _opCtrl;
  late final TextEditingController _notesCtrl;
  late String _khata;
  late bool _isActive;
  String? _inlineError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _noCtrl = TextEditingController(text: e?.machineNo ?? '');
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _headsCtrl = TextEditingController(text: '${e?.headCapacity ?? 23}');
    _opCtrl = TextEditingController(text: e?.defaultOperator ?? '');
    _notesCtrl = TextEditingController(text: e?.notes ?? '');
    final khataNames = widget.state.khatas.map((k) => k.name).toList();
    final candidate = e?.khataName ?? (khataNames.isNotEmpty ? khataNames.first : 'Beads');
    _khata = khataNames.contains(candidate) ? candidate : (khataNames.firstOrNull ?? candidate);
    _isActive = e?.isActive ?? true;
  }

  @override
  void dispose() {
    _noCtrl.dispose();
    _nameCtrl.dispose();
    _headsCtrl.dispose();
    _opCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final mNo = _noCtrl.text.replaceAll(RegExp(r'\s+'), ' ').trim().toUpperCase();
    final canonicalKhata = DbSchema.canonicalKhataName(_khata.replaceAll(RegExp(r'\s+'), ' ').trim());
    if (mNo.isEmpty) {
      setState(() => _inlineError = 'Machine No. is required.');
      return;
    }
    if (widget.state.khatas.isEmpty) {
      setState(() => _inlineError = 'Please create a Khata first.');
      return;
    }
    final headCap = int.tryParse(_headsCtrl.text.trim());
    if (headCap == null || headCap <= 0) {
      setState(() => _inlineError = 'Head Capacity must be a positive number.');
      return;
    }
    final dup = widget.state.machines
        .where((m) =>
            m.id != widget.existing?.id &&
            DbSchema.canonicalKhataName(m.khataName).toLowerCase() == canonicalKhata.toLowerCase() &&
            m.machineNo.replaceAll(RegExp(r'\s+'), ' ').trim().toUpperCase() == mNo)
        .firstOrNull;
    if (dup != null) {
      setState(() => _inlineError =
          'Machine "${dup.machineNo}" already exists in Khata "${dup.khataName}" (Heads: ${dup.headCapacity}, Name: ${dup.name}).');
      return;
    }
    _saving = true;
    try {
      if (widget.existing != null) {
        final ok = await showPasswordConfirmDialog(
          context,
          title: 'Confirm Machine Update',
          message: 'Enter password to save changes to Machine "$mNo".',
          confirmLabel: 'Update',
        );
        if (!ok || !mounted) return;
      }
      await widget.state.saveMachine(MachineUnit(
        id: widget.existing?.id,
        machineNo: mNo,
        name: _nameCtrl.text.trim(),
        khataName: _khata,
        headCapacity: headCap,
        defaultOperator: _opCtrl.text.trim().toUpperCase(),
        isActive: _isActive,
        notes: _notesCtrl.text.trim(),
      ));
      if (!mounted) return;
      final nav = Navigator.of(context);
      nav.pop();
      AppSnackBar.showSuccess(nav.context, message: 'Machine saved.');
    } finally {
      _saving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = widget.state.prefs;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): _save,
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(context),
      },
      child: AlertDialog(
        title: Text(widget.existing == null ? 'Add Machine' : 'Edit Machine'),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.state.khatas.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.warningAmber.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(prefs.borderRadius),
                      border: Border.all(color: AppTheme.warningAmber),
                    ),
                    child: const Text(
                      'No Khatas available. Create a Khata first before adding machines.',
                      style: TextStyle(fontSize: 12, color: AppTheme.warningAmber, fontWeight: FontWeight.w600),
                    ),
                  )
                else
                  AppDropdown<String>(
                    label: 'Khata',
                    value: _khata,
                    items: widget.state.khatas.map((k) => DropdownMenuItem(value: k.name, child: Text(k.name))).toList(),
                    onChanged: (v) => setState(() => _khata = v ?? _khata),
                    prefs: prefs,
                  ),
                const SizedBox(height: 10),
                AppTextField(label: 'Machine No. (e.g. M-01)', controller: _noCtrl, prefs: prefs, uppercase: true),
                const SizedBox(height: 10),
                AppTextField(label: 'Machine Name', controller: _nameCtrl, prefs: prefs, uppercase: true),
                const SizedBox(height: 10),
                AppTextField(label: 'Head Capacity', controller: _headsCtrl, prefs: prefs, keyboardType: TextInputType.number),
                const SizedBox(height: 10),
                AppTextField(label: 'Default Operator', controller: _opCtrl, prefs: prefs, uppercase: true),
                const SizedBox(height: 10),
                AppTextField(label: 'Notes', controller: _notesCtrl, prefs: prefs, textInputAction: TextInputAction.done, onFieldSubmitted: (_) => _save()),
                const SizedBox(height: 6),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(_isActive ? 'Status: ACTIVE' : 'Status: INACTIVE',
                      style: TextStyle(fontWeight: FontWeight.bold, color: _isActive ? AppTheme.successGreen : AppTheme.dangerRed)),
                  value: _isActive,
                  onChanged: (v) => setState(() => _isActive = v),
                ),
                _inlineErrorBanner(context, widget.state, _inlineError),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('${AppStrings.btnCancel} (Esc)')),
          ElevatedButton(onPressed: _save, child: Text('${AppStrings.btnSave} (${ShortcutLabels.combo('↵')})')),
        ],
      ),
    );
  }
}

class _OperatorDialog extends StatefulWidget {
  final ProductionState state;
  final OperatorProfile? existing;
  const _OperatorDialog({required this.state, this.existing});

  @override
  State<_OperatorDialog> createState() => _OperatorDialogState();
}

class _OperatorDialogState extends State<_OperatorDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _notesCtrl;
  final Map<String, String> _selectedLower = {};
  late bool _isActive;
  String? _inlineError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _phoneCtrl = TextEditingController(text: e?.phone ?? '');
    _notesCtrl = TextEditingController(text: e?.notes ?? '');
    _isActive = e?.isActive ?? true;
    for (final m in e?.assignedMachines ?? const <String>[]) {
      _selectedLower[m.trim().toLowerCase()] = m.trim();
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final opName = _nameCtrl.text.replaceAll(RegExp(r'\s+'), ' ').trim().toUpperCase();
    if (opName.isEmpty) {
      setState(() => _inlineError = 'Operator Name is required.');
      return;
    }
    final dup = widget.state.operators
        .where((o) => o.id != widget.existing?.id && o.name.replaceAll(RegExp(r'\s+'), ' ').trim().toUpperCase() == opName)
        .firstOrNull;
    if (dup != null) {
      setState(() => _inlineError =
          'Operator "${dup.name}" already exists (${dup.isActive ? 'ACTIVE' : 'INACTIVE'}, Machines: ${dup.assignedMachines.isEmpty ? 'Unassigned' : dup.assignedMachines.join(', ')}).');
      return;
    }
    _saving = true;
    try {
      if (widget.existing != null) {
        final ok = await showPasswordConfirmDialog(
          context,
          title: 'Confirm Operator Update',
          message: 'Enter password to save changes to Operator "$opName".',
          confirmLabel: 'Update',
        );
        if (!ok || !mounted) return;
      }
      await widget.state.saveOperator(OperatorProfile(
        id: widget.existing?.id,
        name: opName,
        phone: _phoneCtrl.text.trim(),
        gender: widget.existing?.gender ?? 'Male',
        assignedMachines: _selectedLower.values.toList()..sort(),
        isActive: _isActive,
        notes: _notesCtrl.text.trim(),
      ));
      if (!mounted) return;
      final nav = Navigator.of(context);
      nav.pop();
      AppSnackBar.showSuccess(nav.context, message: 'Operator saved.');
    } finally {
      _saving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = widget.state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final byKhata = <String, List<MachineUnit>>{};
    for (final m in widget.state.machines) {
      byKhata.putIfAbsent(m.khataName, () => []).add(m);
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): _save,
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(context),
      },
      child: AlertDialog(
        title: Text(widget.existing == null ? 'Add Operator' : 'Edit Operator'),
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
                      child: AppTextField(label: 'Operator Name', controller: _nameCtrl, prefs: prefs, uppercase: true),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AppTextField(label: 'Phone', controller: _phoneCtrl, prefs: prefs),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                AppTextField(label: 'Notes', controller: _notesCtrl, prefs: prefs),
                const SizedBox(height: 6),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(_isActive ? 'Operator Status: ACTIVE' : 'Operator Status: INACTIVE',
                      style: TextStyle(fontWeight: FontWeight.bold, color: _isActive ? AppTheme.successGreen : AppTheme.dangerRed)),
                  value: _isActive,
                  onChanged: (v) => setState(() => _isActive = v),
                ),
                const Divider(height: 12),
                Row(
                  children: [
                    const Text('Assign Khata Machines', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    const Spacer(),
                    Text('${_selectedLower.length} selected', style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary(context, prefs))),
                    const SizedBox(width: 8),
                    if (_selectedLower.isNotEmpty)
                      TextButton(
                        onPressed: () => setState(_selectedLower.clear),
                        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                        child: const Text('Clear All'),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 220),
                  child: ListView(
                    shrinkWrap: true,
                    children: byKhata.entries.map((entry) {
                      final keys = entry.value.map((m) => OperatorProfile.machineKey(m.khataName, m.machineNo)).toList();
                      final count = keys.where((k) => _selectedLower.containsKey(k.toLowerCase())).length;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceSubtle(context, prefs),
                          borderRadius: BorderRadius.circular(prefs.borderRadius),
                          border: Border.all(color: AppTheme.border(context, prefs)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text('${entry.key} ($count/${entry.value.length})', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: accent)),
                                const Spacer(),
                                InkWell(
                                  onTap: () => setState(() {
                                    for (final k in keys) {
                                      _selectedLower[k.toLowerCase()] = k;
                                    }
                                  }),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    child: Text('All', style: TextStyle(fontSize: 11, color: accent, fontWeight: FontWeight.w600)),
                                  ),
                                ),
                                InkWell(
                                  onTap: () => setState(() {
                                    for (final k in keys) {
                                      _selectedLower.remove(k.toLowerCase());
                                    }
                                  }),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    child: Text('Clear', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary(context, prefs))),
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
                                final isOn = _selectedLower.containsKey(key.toLowerCase());
                                return FilterChip(
                                  label: Text(m.machineNo, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                                  selected: isOn,
                                  visualDensity: VisualDensity.compact,
                                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  onSelected: (v) => setState(() {
                                    if (v) {
                                      _selectedLower[key.toLowerCase()] = key;
                                    } else {
                                      _selectedLower.remove(key.toLowerCase());
                                    }
                                  }),
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
                _inlineErrorBanner(context, widget.state, _inlineError),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('${AppStrings.btnCancel} (Esc)')),
          ElevatedButton(onPressed: _save, child: Text('${AppStrings.btnSave} (${ShortcutLabels.combo('↵')})')),
        ],
      ),
    );
  }
}

/// Declarative option displayed as a checkbox inside [showCascadeDeleteDialog].
class DeleteOption {
  final String key;
  final String label;
  final String checkedHint;
  final String uncheckedHint;
  final bool initialValue;

  const DeleteOption({
    required this.key,
    required this.label,
    required this.checkedHint,
    required this.uncheckedHint,
    this.initialValue = false,
  });
}

/// Reusable confirmation dialog for deleting a master entity with optional
/// cascade checkboxes (all unchecked by default so related data stays safe).
/// Returns `null` if cancelled, or a map of option keys -> checked state.
Future<Map<String, bool>?> showCascadeDeleteDialog(
  BuildContext context, {
  required String title,
  required String message,
  String? note,
  required String confirmOnlyLabel,
  String Function(Map<String, bool> selected)? confirmLabelBuilder,
  List<DeleteOption> options = const [],
}) {
  final state = <String, bool>{for (final o in options) o.key: o.initialValue};
  return showDialog<Map<String, bool>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) {
        final anyChecked = state.values.any((v) => v);
        final confirmText = anyChecked && confirmLabelBuilder != null
            ? confirmLabelBuilder(state)
            : confirmOnlyLabel;
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(ctx),
          },
          child: AlertDialog(
            title: Text(title),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(message),
                if (note != null && note.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(note, style: const TextStyle(fontSize: 12)),
                ],
                if (options.isNotEmpty) const SizedBox(height: 12),
                for (final o in options)
                  CheckboxListTile(
                    value: state[o.key] ?? false,
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: AppTheme.dangerRed,
                    title: Text(o.label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                    subtitle: Text(
                      (state[o.key] ?? false) ? o.checkedHint : o.uncheckedHint,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: (state[o.key] ?? false) ? AppTheme.dangerRed : AppTheme.successGreen,
                      ),
                    ),
                    onChanged: (v) => setDlg(() => state[o.key] = v ?? false),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('${AppStrings.btnCancel} (Esc)'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.dangerRed, foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(ctx, Map<String, bool>.from(state)),
              child: Text(confirmText),
            ),
          ],
          ),
        );
      },
    ),
  );
}

/// Confirmation dialog for removing a machine from a Khata.
/// By default, only the machine is moved to Recycle Bin and its production records remain safe.
Future<({bool deleteEntries})?> showDeleteMachineDialog(
  BuildContext context, {
  required MachineUnit machine,
  required int entryCount,
}) async {
  final res = await showCascadeDeleteDialog(
    context,
    title: 'Delete Machine?',
    message: 'Remove "${machine.khataName} • ${machine.machineNo}" from Khata "${machine.khataName}"?',
    note: entryCount > 0
        ? 'This machine will be moved to Recycle Bin and can be restored anytime.'
        : 'This machine will be moved to Recycle Bin. No production records exist for this machine.',
    confirmOnlyLabel: 'Delete Machine Only',
    confirmLabelBuilder: (_) => 'Delete Machine & $entryCount Records',
    options: [
      if (entryCount > 0)
        DeleteOption(
          key: 'entries',
          label: 'Also delete $entryCount production record${entryCount == 1 ? '' : 's'} for this machine',
          checkedHint: 'All $entryCount records will be moved to Recycle Bin (restorable).',
          uncheckedHint: 'Unchecked (recommended): only the machine is removed; all $entryCount records stay safe.',
        ),
    ],
  );
  if (res == null) return null;
  return (deleteEntries: res['entries'] ?? false);
}

/// Confirmation dialog for deleting a Khata.
/// By default, only the Khata is moved to Recycle Bin; machines & production records stay safe.
Future<({bool deleteMachines, bool deleteEntries})?> showDeleteKhataDialog(
  BuildContext context, {
  required KhataAccount khata,
  required int machineCount,
  required int entryCount,
}) async {
  final res = await showCascadeDeleteDialog(
    context,
    title: 'Delete Khata?',
    message: 'Remove Khata "${khata.name}"?',
    note: (machineCount == 0 && entryCount == 0)
        ? 'This Khata will be moved to Recycle Bin. No machines or production records exist.'
        : 'This Khata will be moved to Recycle Bin and can be restored anytime.',
    confirmOnlyLabel: 'Delete Khata Only',
    confirmLabelBuilder: (sel) {
      final parts = <String>[
        'Khata',
        if ((sel['machines'] ?? false) && machineCount > 0) '$machineCount Machines',
        if ((sel['entries'] ?? false) && entryCount > 0) '$entryCount Records',
      ];
      return 'Delete ${parts.join(' & ')}';
    },
    options: [
      if (machineCount > 0)
        DeleteOption(
          key: 'machines',
          label: 'Also delete $machineCount machine${machineCount == 1 ? '' : 's'} in this Khata',
          checkedHint: 'All $machineCount machines will be moved to Recycle Bin (restorable).',
          uncheckedHint: 'Unchecked (recommended): machines & operator assignments stay safe.',
        ),
      if (entryCount > 0)
        DeleteOption(
          key: 'entries',
          label: 'Also delete $entryCount production record${entryCount == 1 ? '' : 's'} in this Khata',
          checkedHint: 'All $entryCount records will be moved to Recycle Bin (restorable).',
          uncheckedHint: 'Unchecked (recommended): all $entryCount production records stay safe.',
        ),
    ],
  );
  if (res == null) return null;
  return (
    deleteMachines: res['machines'] ?? false,
    deleteEntries: res['entries'] ?? false,
  );
}

/// Confirmation dialog for deleting an Operator.
/// By default, only the operator is moved to Recycle Bin; production records stay safe.
Future<({bool deleteEntries})?> showDeleteOperatorDialog(
  BuildContext context, {
  required OperatorProfile operator,
  required int entryCount,
}) async {
  final res = await showCascadeDeleteDialog(
    context,
    title: 'Delete Operator?',
    message: 'Remove operator "${operator.name}"?',
    note: entryCount > 0
        ? 'This operator will be moved to Recycle Bin and can be restored anytime.'
        : 'This operator will be moved to Recycle Bin. No production records reference this operator.',
    confirmOnlyLabel: 'Delete Operator Only',
    confirmLabelBuilder: (_) => 'Delete Operator & $entryCount Records',
    options: [
      if (entryCount > 0)
        DeleteOption(
          key: 'entries',
          label: 'Also delete $entryCount production record${entryCount == 1 ? '' : 's'} for this operator',
          checkedHint: 'All $entryCount records will be moved to Recycle Bin (restorable).',
          uncheckedHint: 'Unchecked (recommended): only the operator is removed; all $entryCount records stay safe.',
        ),
    ],
  );
  if (res == null) return null;
  return (deleteEntries: res['entries'] ?? false);
}
