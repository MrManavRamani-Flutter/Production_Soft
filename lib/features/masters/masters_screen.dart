import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/hotkey_catalog.dart';
import '../../core/utils/production_analytics.dart';
import '../../core/utils/scroll_helper.dart';
import '../../core/widgets/app_dropdown.dart';
import '../../core/widgets/app_excel_table.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/shortcut_badge.dart';
import '../../models/khata_account.dart';
import '../../models/machine_unit.dart';
import '../../models/operator_profile.dart';
import '../../providers/production_state.dart';
import 'operator_detail_screen.dart';

/// Master setup screen for Khata Accounts, Machines, and Operators with
/// Search, Khata, Status filters, and full keyboard shortcuts.
class MastersScreen extends StatefulWidget {
  const MastersScreen({super.key});

  @override
  State<MastersScreen> createState() => _MastersScreenState();
}

class _MastersScreenState extends State<MastersScreen> {
  int _tab = 0;
  String _khataFilter = AppStrings.allKhatas;
  String _statusFilter = 'All'; // All, Active, Inactive
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final ScrollController _tableScroll = ScrollController();
  int? _selectedRowIndex;
  String _cachedOpReportSig = '';
  ProductionAnalyticsReport? _cachedOpReport;

  ProductionAnalyticsReport _getOperatorReport(ProductionState state) {
    final sig = '${identityHashCode(state.entries)}|${identityHashCode(state.operators)}|${state.entries.length}|${state.operators.length}';
    if (_cachedOpReport != null && _cachedOpReportSig == sig) return _cachedOpReport!;
    _cachedOpReportSig = sig;
    _cachedOpReport = ProductionAnalytics.analyze(
      state.entries,
      knownOperators: state.operators.map((o) => o.name).toList(),
    );
    return _cachedOpReport!;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    _tableScroll.dispose();
    super.dispose();
  }

  List<KhataAccount> _filteredKhatas(ProductionState state) {
    final q = _searchCtrl.text.trim().toLowerCase();
    return state.khatas.where((k) {
      if (!_matchesStatus(k.isActive)) return false;
      if (q.isEmpty) return true;
      return k.name.toLowerCase().contains(q) ||
          k.area.toLowerCase().contains(q) ||
          k.notes.toLowerCase().contains(q);
    }).toList();
  }

  List<MachineUnit> _filteredMachines(ProductionState state) {
    final q = _searchCtrl.text.trim().toLowerCase();
    return state.machines.where((m) {
      if (_khataFilter != AppStrings.allKhatas && m.khataName != _khataFilter) return false;
      if (!_matchesStatus(m.isActive)) return false;
      if (q.isEmpty) return true;
      return m.machineNo.toLowerCase().contains(q) ||
          m.name.toLowerCase().contains(q) ||
          m.khataName.toLowerCase().contains(q) ||
          m.defaultOperator.toLowerCase().contains(q);
    }).toList();
  }

  List<OperatorProfile> _filteredOperators(ProductionState state) {
    final q = _searchCtrl.text.trim().toLowerCase();
    return state.operators.where((o) {
      if (!_matchesStatus(o.isActive)) return false;
      if (_khataFilter != AppStrings.allKhatas) {
        final hasKhata = o.assignedMachines.any((k) => k.toLowerCase().startsWith('${_khataFilter.toLowerCase()}::'));
        if (!hasKhata) return false;
      }
      if (q.isEmpty) return true;
      return o.name.toLowerCase().contains(q) ||
          o.phone.toLowerCase().contains(q) ||
          o.assignedMachines.any((m) => m.toLowerCase().contains(q));
    }).toList();
  }

  void _resetFilters() {
    setState(() {
      _khataFilter = AppStrings.allKhatas;
      _statusFilter = 'All';
      _searchCtrl.clear();
    });
  }

  void _openAddForActiveTab(ProductionState state) {
    if (_tab == 0) _openKhataDialog(context, state);
    if (_tab == 1) _openMachineDialog(context, state);
    if (_tab == 2) _openOperatorDialog(context, state);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final border = AppTheme.border(context, prefs);

    final khatasFiltered = _tab == 0 ? _filteredKhatas(state) : const <KhataAccount>[];
    final machinesFiltered = _tab == 1 ? _filteredMachines(state) : const <MachineUnit>[];
    final opsFiltered = _tab == 2 ? _filteredOperators(state) : const <OperatorProfile>[];
    final activeLen = _tab == 0 ? khatasFiltered.length : (_tab == 1 ? machinesFiltered.length : opsFiltered.length);

    final bindings = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.arrowDown): () {
        if (_searchFocus.hasFocus || activeLen == 0) return;
        final next = _selectedRowIndex == null ? 0 : (_selectedRowIndex! + 1).clamp(0, activeLen - 1);
        setState(() => _selectedRowIndex = next);
        ScrollHelper.ensureIndexVisible(_tableScroll, next, AppTheme.rowHeight(prefs));
      },
      const SingleActivator(LogicalKeyboardKey.arrowUp): () {
        if (_searchFocus.hasFocus || activeLen == 0) return;
        final next = _selectedRowIndex == null ? 0 : (_selectedRowIndex! - 1).clamp(0, activeLen - 1);
        setState(() => _selectedRowIndex = next);
        ScrollHelper.ensureIndexVisible(_tableScroll, next, AppTheme.rowHeight(prefs));
      },
      const SingleActivator(LogicalKeyboardKey.enter): () {
        if (_searchFocus.hasFocus || _selectedRowIndex == null) return;
        if (_tab == 2 && _selectedRowIndex! < opsFiltered.length) {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => OperatorDetailScreen(operatorName: opsFiltered[_selectedRowIndex!].name)),
          );
        }
      },
      const SingleActivator(LogicalKeyboardKey.keyE, alt: true): () {
        if (_selectedRowIndex == null) return;
        if (_tab == 0 && _selectedRowIndex! < khatasFiltered.length) {
          _openKhataDialog(context, state, existing: khatasFiltered[_selectedRowIndex!]);
        } else if (_tab == 1 && _selectedRowIndex! < machinesFiltered.length) {
          _openMachineDialog(context, state, existing: machinesFiltered[_selectedRowIndex!]);
        } else if (_tab == 2 && _selectedRowIndex! < opsFiltered.length) {
          _openOperatorDialog(context, state, existing: opsFiltered[_selectedRowIndex!]);
        }
      },
      const SingleActivator(LogicalKeyboardKey.delete): () async {
        if (_searchFocus.hasFocus || _selectedRowIndex == null) return;
        if (_tab == 0 && _selectedRowIndex! < khatasFiltered.length) {
          final k = khatasFiltered[_selectedRowIndex!];
          final ok = await showConfirmDialog(context, title: 'Delete Khata?', message: 'Delete "${k.name}"?', confirmLabel: 'Delete', confirmColor: AppTheme.dangerRed);
          if (ok && k.id != null) await state.deleteKhata(k.id!);
        } else if (_tab == 1 && _selectedRowIndex! < machinesFiltered.length) {
          final m = machinesFiltered[_selectedRowIndex!];
          final ok = await showConfirmDialog(context, title: 'Delete Machine?', message: 'Delete "${m.khataName} - ${m.machineNo}"?', confirmLabel: 'Delete', confirmColor: AppTheme.dangerRed);
          if (ok && m.id != null) await state.deleteMachine(m.id!);
        } else if (_tab == 2 && _selectedRowIndex! < opsFiltered.length) {
          final o = opsFiltered[_selectedRowIndex!];
          final ok = await showConfirmDialog(context, title: 'Delete Operator?', message: 'Delete operator "${o.name}"?', confirmLabel: 'Delete', confirmColor: AppTheme.dangerRed);
          if (ok && o.id != null) await state.deleteOperator(o.id!);
        }
      },
      const SingleActivator(LogicalKeyboardKey.escape): () {
        if (_searchCtrl.text.isNotEmpty) {
          setState(() => _searchCtrl.clear());
        } else if (_selectedRowIndex != null) {
          setState(() => _selectedRowIndex = null);
        }
      },
    };
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.mastersAdd, () => _openAddForActiveTab(state));
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.mastersSearch, _searchFocus.requestFocus);
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.mastersReset, _resetFilters);

    return CallbackShortcuts(
      bindings: bindings,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context, prefs),
              border: Border(bottom: BorderSide(color: border)),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SegmentedButton<int>(
                  segments: [
                    ButtonSegment(value: 0, label: Text('Khatas (${state.khatas.length})')),
                    ButtonSegment(value: 1, label: Text('Machines (${state.machines.length})')),
                    ButtonSegment(value: 2, label: Text('Operators (${state.operators.length})')),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (v) => setState(() {
                    _tab = v.first;
                    _selectedRowIndex = null;
                  }),
                ),
                if (_tab != 0)
                  SizedBox(
                    width: 145,
                    child: AppDropdown<String>(
                      label: '',
                      value: _khataFilter,
                      prefs: prefs,
                      items: [
                        const DropdownMenuItem(value: AppStrings.allKhatas, child: Text(AppStrings.allKhatas)),
                        ...state.khatas.map((k) => DropdownMenuItem(value: k.name, child: Text(k.name))),
                      ],
                      onChanged: (v) => setState(() => _khataFilter = v ?? AppStrings.allKhatas),
                    ),
                  ),
                SizedBox(
                  width: 125,
                  child: AppDropdown<String>(
                    label: '',
                    value: _statusFilter,
                    prefs: prefs,
                    items: const [
                      DropdownMenuItem(value: 'All', child: Text('All Status')),
                      DropdownMenuItem(value: 'Active', child: Text('Active Only')),
                      DropdownMenuItem(value: 'Inactive', child: Text('Inactive Only')),
                    ],
                    onChanged: (v) => setState(() => _statusFilter = v ?? 'All'),
                  ),
                ),
                SizedBox(
                  width: 210,
                  child: TextField(
                    controller: _searchCtrl,
                    focusNode: _searchFocus,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: _tab == 0
                          ? 'Search Khata, Area...'
                          : (_tab == 1 ? 'Search M.No, Name, Op...' : 'Search Operator, Phone...'),
                      prefixIcon: const Icon(Icons.search_rounded, size: 16),
                      suffixIcon: _searchCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close_rounded, size: 16),
                              onPressed: () => setState(() => _searchCtrl.clear()),
                            )
                          : Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [ShortcutBadge(HotkeyCatalog.label(prefs, HotkeyCatalog.mastersSearch), prefs: prefs)],
                              ),
                            ),
                      isDense: true,
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _resetFilters,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Reset'),
                      const SizedBox(width: 5),
                      ShortcutBadge(HotkeyCatalog.label(prefs, HotkeyCatalog.mastersReset), prefs: prefs),
                    ],
                  ),
                ),
                ElevatedButton.icon(
                  onPressed: () => _openAddForActiveTab(state),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_tab == 0 ? 'Add Khata' : (_tab == 1 ? 'Add Machine' : 'Add Operator')),
                      const SizedBox(width: 6),
                      ShortcutBadge(HotkeyCatalog.label(prefs, HotkeyCatalog.mastersAdd), prefs: prefs, inverted: true),
                    ],
                  ),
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
                ? _buildKhatasList(context, state, khatasFiltered)
                : (_tab == 1 ? _buildMachinesList(context, state, machinesFiltered) : _buildOperatorsList(context, state, opsFiltered)),
          ),
        ],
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

  bool _matchesStatus(bool isActive) {
    if (_statusFilter == 'Active') return isActive;
    if (_statusFilter == 'Inactive') return !isActive;
    return true;
  }

  Widget _buildKhatasList(BuildContext context, ProductionState state, List<KhataAccount> filtered) {
    final prefs = state.prefs;
    final border = AppTheme.border(context, prefs);

    return Column(
      children: [
        AppExcelHeader(
          columns: const [
            ExcelColumnDef('#', 2, TextAlign.center),
            ExcelColumnDef('Order', 3, TextAlign.center),
            ExcelColumnDef('Khata Name', 8, TextAlign.left),
            ExcelColumnDef('Area', 6, TextAlign.left),
            ExcelColumnDef('Notes', 14, TextAlign.left),
            ExcelColumnDef('Action', 4, TextAlign.center),
          ],
          prefs: prefs,
          border: border,
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No Khatas match the active filters.'))
              : ListView.builder(
                  controller: _tableScroll,
                  itemExtent: AppTheme.rowHeight(prefs),
                  itemCount: filtered.length,
                  itemBuilder: (_, i) {
                    final k = filtered[i];
                    final c = AppTheme.parseColor(k.colorHex);
                    return AppExcelRow(
                      index: i,
                      prefs: prefs,
                      border: border,
                      selected: _selectedRowIndex == i,
                      onTap: () => setState(() => _selectedRowIndex = i),
                      cells: [
                        ExcelCellData('${i + 1}', 2, align: TextAlign.center, color: AppTheme.textSecondary(context, prefs)),
                        ExcelCellData('${k.displayOrder}', 3, align: TextAlign.center, color: c, weight: FontWeight.bold),
                        ExcelCellData(k.name, 8, weight: FontWeight.bold),
                        ExcelCellData(k.area.isEmpty ? '-' : k.area, 6),
                        ExcelCellData(k.notes.isEmpty ? '-' : k.notes, 14),
                      ],
                      trailing: _actionCell(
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
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildMachinesList(BuildContext context, ProductionState state, List<MachineUnit> filtered) {
    final prefs = state.prefs;
    final border = AppTheme.border(context, prefs);
    final accent = AppTheme.parseColor(prefs.accentColorHex);

    return Column(
      children: [
        AppExcelHeader(
          columns: const [
            ExcelColumnDef('#', 2, TextAlign.center),
            ExcelColumnDef('Khata', 6, TextAlign.left),
            ExcelColumnDef('M.No', 4, TextAlign.center),
            ExcelColumnDef('Heads', 4, TextAlign.center),
            ExcelColumnDef('Machine Name', 8, TextAlign.left),
            ExcelColumnDef('Default Operator', 7, TextAlign.left),
            ExcelColumnDef('Action', 4, TextAlign.center),
          ],
          prefs: prefs,
          border: border,
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No Machines match the active filters.'))
              : ListView.builder(
                  controller: _tableScroll,
                  itemExtent: AppTheme.rowHeight(prefs),
                  itemCount: filtered.length,
                  itemBuilder: (_, i) {
                    final m = filtered[i];
                    return AppExcelRow(
                      index: i,
                      prefs: prefs,
                      border: border,
                      selected: _selectedRowIndex == i,
                      onTap: () => setState(() => _selectedRowIndex = i),
                      cells: [
                        ExcelCellData('${i + 1}', 2, align: TextAlign.center, color: AppTheme.textSecondary(context, prefs)),
                        ExcelCellData(m.khataName, 6, weight: FontWeight.w600),
                        ExcelCellData(m.machineNo, 4, align: TextAlign.center, color: accent, weight: FontWeight.bold),
                        ExcelCellData('${m.headCapacity}', 4, align: TextAlign.center),
                        ExcelCellData(m.name.isEmpty ? '-' : m.name, 8),
                        ExcelCellData(m.defaultOperator.isEmpty ? '-' : m.defaultOperator, 7),
                      ],
                      trailing: _actionCell(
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
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildOperatorsList(BuildContext context, ProductionState state, List<OperatorProfile> filtered) {
    final prefs = state.prefs;
    final border = AppTheme.border(context, prefs);
    final report = _getOperatorReport(state);
    final attMap = {
      for (final r in report.operatorRanks) r.operatorName.toUpperCase(): r,
    };
    final fmt = NumberFormat.decimalPattern('en_IN');

    return Column(
      children: [
        AppExcelHeader(
          columns: const [
            ExcelColumnDef('#', 2, TextAlign.center),
            ExcelColumnDef('Rank', 3, TextAlign.center),
            ExcelColumnDef('Operator Name', 7, TextAlign.left),
            ExcelColumnDef('Assigned Machines', 8, TextAlign.left),
            ExcelColumnDef('Status', 3, TextAlign.center),
            ExcelColumnDef('Present Days', 4, TextAlign.center),
            ExcelColumnDef('Day', 3, TextAlign.center),
            ExcelColumnDef('Night', 3, TextAlign.center),
            ExcelColumnDef('Shifts', 3, TextAlign.center),
            ExcelColumnDef('Avg Stitch', 5, TextAlign.right),
            ExcelColumnDef('Total Amount', 5, TextAlign.right),
            ExcelColumnDef('Action', 4, TextAlign.center),
          ],
          prefs: prefs,
          border: border,
        ),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No Operators match the active filters.'))
              : ListView.builder(
                  controller: _tableScroll,
                  itemExtent: AppTheme.rowHeight(prefs),
                  itemCount: filtered.length,
                  itemBuilder: (_, i) {
                    final o = filtered[i];
                    final att = attMap[o.name.trim().toUpperCase()];
                    return AppExcelRow(
                      index: i,
                      prefs: prefs,
                      border: border,
                      selected: _selectedRowIndex == i,
                      onTap: () {
                        setState(() => _selectedRowIndex = i);
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => OperatorDetailScreen(operatorName: o.name)),
                        );
                      },
                      cells: [
                        ExcelCellData('${i + 1}', 2, align: TextAlign.center, color: AppTheme.textSecondary(context, prefs)),
                        ExcelCellData(att != null && att.totalShifts > 0 ? '#${att.rank}' : '-', 3, align: TextAlign.center, color: AppTheme.warningAmber, weight: FontWeight.bold),
                        ExcelCellData(o.name, 7, weight: FontWeight.bold, color: o.isActive ? AppTheme.infoBlue : AppTheme.textSecondary(context, prefs)),
                        ExcelCellData(o.assignedMachines.isEmpty ? 'All' : o.assignedMachines.join(', '), 8),
                        ExcelCellData(
                          o.isActive ? 'ACTIVE' : 'INACTIVE',
                          3,
                          align: TextAlign.center,
                          color: o.isActive ? AppTheme.successGreen : AppTheme.dangerRed,
                          weight: FontWeight.bold,
                        ),
                        ExcelCellData('${att?.presentDays ?? 0}', 4, align: TextAlign.center, color: AppTheme.infoBlue, weight: FontWeight.w600),
                        ExcelCellData('${att?.dayShifts ?? 0}', 3, align: TextAlign.center),
                        ExcelCellData('${att?.nightShifts ?? 0}', 3, align: TextAlign.center),
                        ExcelCellData('${att?.totalShifts ?? 0}', 3, align: TextAlign.center),
                        ExcelCellData(att != null && att.totalShifts > 0 ? fmt.format(att.avgStitch.round()) : '-', 5, align: TextAlign.right),
                        ExcelCellData(att != null && att.totalAmount > 0 ? '₹${NumberFormat('#,##,##0.00').format(att.totalAmount)}' : '-', 5, align: TextAlign.right, color: AppTheme.successGreen, weight: FontWeight.w600),
                      ],
                      trailing: Expanded(
                        flex: 4,
                        child: Container(
                          height: double.infinity,
                          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: border.withValues(alpha: 0.5), width: 0.6))),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                tooltip: o.isActive ? 'Deactivate Operator' : 'Activate Operator',
                                icon: Icon(
                                  o.isActive ? Icons.toggle_on_rounded : Icons.toggle_off_outlined,
                                  size: 20,
                                  color: o.isActive ? AppTheme.successGreen : AppTheme.dangerRed,
                                ),
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                                onPressed: () async {
                                  await state.saveOperator(o.copyWith(isActive: !o.isActive));
                                  if (context.mounted) {
                                    AppSnackBar.showInfo(
                                      context,
                                      message: '${o.name} marked ${!o.isActive ? 'ACTIVE' : 'INACTIVE'}.',
                                    );
                                  }
                                },
                              ),
                              IconButton(
                                icon: const Icon(Icons.edit_outlined, size: 16),
                                tooltip: AppStrings.btnEdit,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                                onPressed: () => _openOperatorDialog(context, state, existing: o),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline, size: 16, color: AppTheme.dangerRed),
                                tooltip: AppStrings.btnDelete,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                                onPressed: () async {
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

    Future<void> save(BuildContext ctx) async {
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

  Future<void> _openMachineDialog(BuildContext context, ProductionState state, {MachineUnit? existing}) async {
    final noCtrl = TextEditingController(text: existing?.machineNo ?? '');
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final headsCtrl = TextEditingController(text: '${existing?.headCapacity ?? 23}');
    String khata = existing?.khataName ?? (state.khatas.isNotEmpty ? state.khatas.first.name : 'Beads');
    final opCtrl = TextEditingController(text: existing?.defaultOperator ?? '');

    Future<void> save(BuildContext ctx) async {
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

  Future<void> _openOperatorDialog(BuildContext context, ProductionState state, {OperatorProfile? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final selected = <String>{...?existing?.assignedMachines};
    bool isActive = existing?.isActive ?? true;

    // Group machines by Khata for a compact, organized machine-assignment UI
    final byKhata = <String, List<MachineUnit>>{};
    for (final m in state.machines) {
      byKhata.putIfAbsent(m.khataName, () => []).add(m);
    }

    Future<void> save(BuildContext ctx) async {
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
}
