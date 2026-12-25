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
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/shortcut_badge.dart';
import '../../models/khata_account.dart';
import '../../models/machine_unit.dart';
import '../../models/operator_profile.dart';
import '../../providers/production_state.dart';
import 'operator_detail_screen.dart';
import 'widgets/master_dialogs.dart';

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
  bool _khataWiseTables = true;
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final ScrollController _tableScroll = ScrollController();
  int? _selectedRowIndex;
  final Map<int, GlobalKey> _groupedRowKeys = {};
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

  String _formatAssignedMachines(List<String> rawKeys, {String? focusKhata}) {
    if (rawKeys.isEmpty) return 'ALL KHATAS';
    final byKhata = <String, List<String>>{};
    for (final k in rawKeys) {
      final parts = k.split('::');
      if (parts.length == 2) {
        final kh = parts[0].trim();
        final mNo = parts[1].trim().toUpperCase();
        byKhata.putIfAbsent(kh, () => []).add(mNo);
      } else if (k.trim().isNotEmpty) {
        byKhata.putIfAbsent('Other', () => []).add(k.trim().toUpperCase());
      }
    }
    if (byKhata.isEmpty) return 'ALL KHATAS';

    if (focusKhata != null) {
      final fKey = byKhata.keys.where((k) => k.toLowerCase() == focusKhata.toLowerCase()).firstOrNull;
      final primary = fKey != null ? (byKhata[fKey]!..sort()).join(', ') : '';
      final others = byKhata.entries
          .where((e) => e.key.toLowerCase() != focusKhata.toLowerCase())
          .map((e) => '${e.key}: ${(e.value..sort()).join(', ')}')
          .toList();
      if (primary.isNotEmpty && others.isEmpty) return primary;
      if (primary.isNotEmpty) return '$primary  •  +${others.join('  •  ')}';
      return others.join('  •  ');
    }

    return byKhata.entries
        .map((e) => '${e.key}: ${(e.value..sort()).join(', ')}')
        .join('   •   ');
  }

  List<(String, List<MachineUnit>)> _groupMachinesByKhata(ProductionState state, List<MachineUnit> filtered) {
    final ordered = <String>[
      ...state.khatas.map((k) => k.name),
    ];
    final byKhata = <String, List<MachineUnit>>{};
    for (final k in ordered) {
      byKhata[k] = [];
    }
    for (final m in filtered) {
      final key = byKhata.keys.where((k) => k.toLowerCase() == m.khataName.toLowerCase()).firstOrNull ?? m.khataName;
      byKhata.putIfAbsent(key, () => []).add(m);
    }
    return byKhata.entries.where((e) => e.value.isNotEmpty).map((e) => (e.key, e.value)).toList();
  }

  List<(String, List<OperatorProfile>)> _groupOperatorsByKhata(ProductionState state, List<OperatorProfile> filtered) {
    final ordered = state.khatas.map((k) => k.name).toList();
    final byKhata = <String, List<OperatorProfile>>{
      for (final k in ordered) k: [],
    };
    final unassigned = <OperatorProfile>[];
    for (final o in filtered) {
      if (o.assignedMachines.isEmpty) {
        unassigned.add(o);
        continue;
      }
      final matchedKhatas = <String>{};
      for (final entry in o.assignedMachines) {
        final kh = entry.split('::').first.trim();
        final canonical = ordered.where((k) => k.toLowerCase() == kh.toLowerCase()).firstOrNull ?? kh;
        if (canonical.isNotEmpty) matchedKhatas.add(canonical);
      }
      for (final k in matchedKhatas) {
        byKhata.putIfAbsent(k, () => []).add(o);
      }
    }
    final groups = <(String, List<OperatorProfile>)>[
      for (final e in byKhata.entries)
        if (e.value.isNotEmpty) (e.key, e.value),
      if (unassigned.isNotEmpty) ('All Khatas / Unassigned', unassigned),
    ];
    return groups;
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
    if (_tab == 0) openKhataDialog(context, state);
    if (_tab == 1) openMachineDialog(context, state);
    if (_tab == 2) openOperatorDialog(context, state);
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

    final machineGroups = _tab == 1 && _khataWiseTables
        ? _groupMachinesByKhata(state, machinesFiltered)
        : const <(String, List<MachineUnit>)>[];
    final flatMachines = _tab == 1 && _khataWiseTables
        ? machineGroups.expand((g) => g.$2).toList()
        : machinesFiltered;

    final opGroups = _tab == 2 && _khataWiseTables
        ? _groupOperatorsByKhata(state, opsFiltered)
        : const <(String, List<OperatorProfile>)>[];
    final flatOps = _tab == 2 && _khataWiseTables
        ? opGroups.expand((g) => g.$2).toList()
        : opsFiltered;

    final activeLen = _tab == 0 ? khatasFiltered.length : (_tab == 1 ? flatMachines.length : flatOps.length);

    void scrollSelected(int idx) {
      if (_tab != 0 && _khataWiseTables) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          ScrollHelper.ensureContextVisible(_groupedRowKeys[idx]?.currentContext);
        });
      } else {
        ScrollHelper.ensureIndexVisible(_tableScroll, idx, AppTheme.rowHeight(prefs));
      }
    }

    final bindings = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.arrowDown): () {
        if (_searchFocus.hasFocus || activeLen == 0) return;
        final next = _selectedRowIndex == null ? 0 : (_selectedRowIndex! + 1).clamp(0, activeLen - 1);
        setState(() => _selectedRowIndex = next);
        scrollSelected(next);
      },
      const SingleActivator(LogicalKeyboardKey.arrowUp): () {
        if (_searchFocus.hasFocus || activeLen == 0) return;
        final next = _selectedRowIndex == null ? 0 : (_selectedRowIndex! - 1).clamp(0, activeLen - 1);
        setState(() => _selectedRowIndex = next);
        scrollSelected(next);
      },
      const SingleActivator(LogicalKeyboardKey.enter): () {
        if (_searchFocus.hasFocus || _selectedRowIndex == null) return;
        if (_tab == 2 && _selectedRowIndex! < flatOps.length) {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => OperatorDetailScreen(operatorName: flatOps[_selectedRowIndex!].name)),
          );
        }
      },
      const SingleActivator(LogicalKeyboardKey.keyE, alt: true): () {
        if (_selectedRowIndex == null) return;
        if (_tab == 0 && _selectedRowIndex! < khatasFiltered.length) {
          openKhataDialog(context, state, existing: khatasFiltered[_selectedRowIndex!]);
        } else if (_tab == 1 && _selectedRowIndex! < flatMachines.length) {
          openMachineDialog(context, state, existing: flatMachines[_selectedRowIndex!]);
        } else if (_tab == 2 && _selectedRowIndex! < flatOps.length) {
          openOperatorDialog(context, state, existing: flatOps[_selectedRowIndex!]);
        }
      },
      const SingleActivator(LogicalKeyboardKey.delete): () async {
        if (_searchFocus.hasFocus || _selectedRowIndex == null) return;
        if (_tab == 0 && _selectedRowIndex! < khatasFiltered.length) {
          final k = khatasFiltered[_selectedRowIndex!];
          final ok = await showConfirmDialog(context, title: 'Delete Khata?', message: 'Delete "${k.name}"?', confirmLabel: 'Delete', confirmColor: AppTheme.dangerRed);
          if (ok && k.id != null) await state.deleteKhata(k.id!);
        } else if (_tab == 1 && _selectedRowIndex! < flatMachines.length) {
          final m = flatMachines[_selectedRowIndex!];
          final ok = await showConfirmDialog(context, title: 'Delete Machine?', message: 'Delete "${m.khataName} - ${m.machineNo}"?', confirmLabel: 'Delete', confirmColor: AppTheme.dangerRed);
          if (ok && m.id != null) await state.deleteMachine(m.id!);
        } else if (_tab == 2 && _selectedRowIndex! < flatOps.length) {
          final o = flatOps[_selectedRowIndex!];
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
                if (_tab != 0)
                  FilterChip(
                    label: const Text('3 Khata Tables'),
                    selected: _khataWiseTables,
                    onSelected: (v) => setState(() {
                      _khataWiseTables = v;
                      _selectedRowIndex = null;
                    }),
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
                : (_tab == 1
                    ? _buildMachinesList(context, state, machinesFiltered, machineGroups)
                    : _buildOperatorsList(context, state, opsFiltered, opGroups)),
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
                        onEdit: () => openKhataDialog(context, state, existing: k),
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

  Widget _buildMachinesList(
    BuildContext context,
    ProductionState state,
    List<MachineUnit> filtered,
    List<(String, List<MachineUnit>)> groups,
  ) {
    final prefs = state.prefs;
    final border = AppTheme.border(context, prefs);
    final accent = AppTheme.parseColor(prefs.accentColorHex);

    Widget buildRow(MachineUnit m, int displayIdx, int flatIdx, {Key? rowKey}) {
      return Container(
        key: rowKey,
        child: AppExcelRow(
          index: displayIdx,
          prefs: prefs,
          border: border,
          selected: _selectedRowIndex == flatIdx,
          onTap: () => setState(() => _selectedRowIndex = flatIdx),
          cells: [
            ExcelCellData('${displayIdx + 1}', 2, align: TextAlign.center, color: AppTheme.textSecondary(context, prefs)),
            ExcelCellData(m.khataName, 6, weight: FontWeight.w600),
            ExcelCellData(m.machineNo, 4, align: TextAlign.center, color: accent, weight: FontWeight.bold),
            ExcelCellData('${m.headCapacity}', 4, align: TextAlign.center),
            ExcelCellData(m.name.isEmpty ? '-' : m.name, 8),
            ExcelCellData(m.defaultOperator.isEmpty ? '-' : m.defaultOperator, 7),
          ],
          trailing: _actionCell(
            context,
            border,
            onEdit: () => openMachineDialog(context, state, existing: m),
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
        ),
      );
    }

    const headerCols = [
      ExcelColumnDef('#', 2, TextAlign.center),
      ExcelColumnDef('Khata', 6, TextAlign.left),
      ExcelColumnDef('M.No', 4, TextAlign.center),
      ExcelColumnDef('Heads', 4, TextAlign.center),
      ExcelColumnDef('Machine Name', 8, TextAlign.left),
      ExcelColumnDef('Default Operator', 7, TextAlign.left),
      ExcelColumnDef('Action', 4, TextAlign.center),
    ];

    if (_khataWiseTables) {
      if (groups.isEmpty) {
        return const Center(child: Text('No Machines match the active filters.'));
      }
      _groupedRowKeys.clear();
      int flatCounter = 0;
      return ListView(
        padding: const EdgeInsets.all(12),
        children: groups.map((g) {
          final khataObj = state.khatas.where((k) => k.name.toLowerCase() == g.$1.toLowerCase()).firstOrNull;
          final kColor = khataObj != null ? AppTheme.parseColor(khataObj.colorHex) : accent;
          return Container(
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context, prefs),
              borderRadius: BorderRadius.circular(prefs.borderRadius),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: kColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(prefs.borderRadius)),
                  ),
                  child: Text(
                    'Khata: ${g.$1} (${g.$2.length} machines)',
                    style: TextStyle(fontWeight: FontWeight.bold, color: kColor, fontSize: 13.5),
                  ),
                ),
                AppExcelHeader(columns: headerCols, prefs: prefs, border: border),
                for (int i = 0; i < g.$2.length; i++)
                  () {
                    final fIdx = flatCounter++;
                    final key = _groupedRowKeys.putIfAbsent(fIdx, () => GlobalKey());
                    return buildRow(g.$2[i], i, fIdx, rowKey: key);
                  }(),
              ],
            ),
          );
        }).toList(),
      );
    }

    return Column(
      children: [
        AppExcelHeader(columns: headerCols, prefs: prefs, border: border),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No Machines match the active filters.'))
              : ListView.builder(
                  controller: _tableScroll,
                  itemExtent: AppTheme.rowHeight(prefs),
                  itemCount: filtered.length,
                  itemBuilder: (_, i) => buildRow(filtered[i], i, i),
                ),
        ),
      ],
    );
  }

  Widget _buildOperatorsList(
    BuildContext context,
    ProductionState state,
    List<OperatorProfile> filtered,
    List<(String, List<OperatorProfile>)> groups,
  ) {
    final prefs = state.prefs;
    final border = AppTheme.border(context, prefs);
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final report = _getOperatorReport(state);
    final attMap = {
      for (final r in report.operatorRanks) r.operatorName.toUpperCase(): r,
    };
    final fmt = NumberFormat.decimalPattern('en_IN');

    const headerCols = [
      ExcelColumnDef('#', 2, TextAlign.center),
      ExcelColumnDef('Rank', 3, TextAlign.center),
      ExcelColumnDef('Operator Name', 6, TextAlign.left),
      ExcelColumnDef('Assigned Machines', 9, TextAlign.left),
      ExcelColumnDef('Status', 3, TextAlign.center),
      ExcelColumnDef('Present Days', 4, TextAlign.center),
      ExcelColumnDef('Day', 3, TextAlign.center),
      ExcelColumnDef('Night', 3, TextAlign.center),
      ExcelColumnDef('Shifts', 3, TextAlign.center),
      ExcelColumnDef('Avg Stitch', 5, TextAlign.right),
      ExcelColumnDef('Total Amount', 5, TextAlign.right),
      ExcelColumnDef('Action', 4, TextAlign.center),
    ];

    Widget buildOpRow(OperatorProfile o, int displayIdx, int flatIdx, {String? focusKhata, Key? rowKey}) {
      final att = attMap[o.name.trim().toUpperCase()];
      final assignedDisplay = _formatAssignedMachines(o.assignedMachines, focusKhata: focusKhata);
      return Container(
        key: rowKey,
        child: AppExcelRow(
          index: displayIdx,
          prefs: prefs,
          border: border,
          selected: _selectedRowIndex == flatIdx,
          onTap: () {
            setState(() => _selectedRowIndex = flatIdx);
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => OperatorDetailScreen(operatorName: o.name)),
            );
          },
          cells: [
            ExcelCellData('${displayIdx + 1}', 2, align: TextAlign.center, color: AppTheme.textSecondary(context, prefs)),
            ExcelCellData(att != null && att.totalShifts > 0 ? '#${att.rank}' : '-', 3, align: TextAlign.center, color: AppTheme.warningAmber, weight: FontWeight.bold),
            ExcelCellData(o.name, 6, weight: FontWeight.bold, color: o.isActive ? AppTheme.infoBlue : AppTheme.textSecondary(context, prefs)),
            ExcelCellData(assignedDisplay, 9, color: o.assignedMachines.isEmpty ? AppTheme.textSecondary(context, prefs) : accent, weight: o.assignedMachines.isEmpty ? FontWeight.normal : FontWeight.w600),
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
                    onPressed: () => openOperatorDialog(context, state, existing: o),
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
        ),
      );
    }

    if (_khataWiseTables) {
      if (groups.isEmpty) {
        return const Center(child: Text('No Operators match the active filters.'));
      }
      _groupedRowKeys.clear();
      int flatCounter = 0;
      return ListView(
        padding: const EdgeInsets.all(12),
        children: groups.map((g) {
          final isUnassigned = g.$1 == 'All Khatas / Unassigned';
          final khataObj = isUnassigned
              ? null
              : state.khatas.where((k) => k.name.toLowerCase() == g.$1.toLowerCase()).firstOrNull;
          final kColor = isUnassigned
              ? AppTheme.textSecondary(context, prefs)
              : (khataObj != null ? AppTheme.parseColor(khataObj.colorHex) : accent);
          return Container(
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context, prefs),
              borderRadius: BorderRadius.circular(prefs.borderRadius),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: kColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.vertical(top: Radius.circular(prefs.borderRadius)),
                  ),
                  child: Text(
                    isUnassigned ? '${g.$1} (${g.$2.length})' : 'Khata: ${g.$1} (${g.$2.length} operators)',
                    style: TextStyle(fontWeight: FontWeight.bold, color: kColor, fontSize: 13.5),
                  ),
                ),
                AppExcelHeader(columns: headerCols, prefs: prefs, border: border),
                for (int i = 0; i < g.$2.length; i++)
                  () {
                    final fIdx = flatCounter++;
                    final key = _groupedRowKeys.putIfAbsent(fIdx, () => GlobalKey());
                    return buildOpRow(
                      g.$2[i],
                      i,
                      fIdx,
                      focusKhata: isUnassigned ? null : g.$1,
                      rowKey: key,
                    );
                  }(),
              ],
            ),
          );
        }).toList(),
      );
    }

    return Column(
      children: [
        AppExcelHeader(columns: headerCols, prefs: prefs, border: border),
        Expanded(
          child: filtered.isEmpty
              ? const Center(child: Text('No Operators match the active filters.'))
              : ListView.builder(
                  controller: _tableScroll,
                  itemExtent: AppTheme.rowHeight(prefs),
                  itemCount: filtered.length,
                  itemBuilder: (_, i) => buildOpRow(filtered[i], i, i),
                ),
        ),
      ],
    );
  }
}
