import 'dart:async';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/date_parse_utils.dart';
import '../../core/utils/hotkey_catalog.dart';
import '../../core/utils/production_analytics.dart';
import '../../core/utils/production_pdf_builder.dart';
import '../../core/utils/rankings_pdf_builder.dart';
import '../../core/widgets/app_date_field.dart';
import '../../core/widgets/app_dropdown.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/shortcut_badge.dart';
import '../../models/production_entry.dart';
import '../../providers/production_state.dart';

/// Dedicated PDF Export & Live Preview Studio:
/// - Single Date or Date Range + full filters
/// - Editable Header & Footer (debounced preview update to avoid unnecessary reloads)
/// - Khata-wise separate tables & per-Khata column visibility customization
/// - Auto-hide empty Item/Meter option & Light-Red highlight for low stitch rows
class PdfExportScreen extends StatefulWidget {
  const PdfExportScreen({super.key});

  @override
  State<PdfExportScreen> createState() => _PdfExportScreenState();
}

class _PdfExportScreenState extends State<PdfExportScreen> {
  String _khataFilter = AppStrings.allKhatas;
  String _machineFilter = AppStrings.allMachines;
  String _shiftFilter = AppStrings.shiftAll;
  String _operatorFilter = AppStrings.allOperators;
  String _sampleFilter = 'Real';
  bool _singleDateMode = true;
  DateTime? _singleDate;
  DateTime? _fromDate;
  DateTime? _toDate;
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  late TextEditingController _headerTitleCtrl;
  late TextEditingController _headerSubCtrl;
  late TextEditingController _footerLeftCtrl;
  late TextEditingController _footerRightCtrl;
  bool _khataWiseSeparate = true;
  bool _highlightLowStitch = true;
  bool _showSummaryBar = true;
  bool _autoHideEmptyItemMeter = true;
  bool _includeAmount = true;
  String _reportType = 'production'; // 'production' | 'operator_ranking'
  RankingCalcMode _rankingMode = RankingCalcMode.totalStitch;
  PerformanceTier? _performanceFilter;
  bool _machineWiseOperators = false;
  String _rankingGroupBy = 'khata'; // 'none' | 'khata' | 'machine'
  final Set<String> _rankingFields = Set<String>.from(PdfReportConfig.defaultRankingFields);

  // Column customization (Default + Khata-wise overrides)
  String _selectedColKhata = AppStrings.allKhatas;
  PdfColumnConfig _defaultCols = const PdfColumnConfig();
  final Map<String, PdfColumnConfig> _khataCols = {};

  // Debounced preview trigger so typing doesn't reload the preview on every keystroke
  Timer? _debounce;
  int _previewVersion = 0;

  @override
  void initState() {
    super.initState();
    final prefs = context.read<ProductionState>().prefs;
    _headerTitleCtrl = TextEditingController(text: prefs.companyName);
    _headerSubCtrl = TextEditingController(text: 'Production Pulse | Khata-wise Production Report');
    _footerLeftCtrl = TextEditingController(text: 'Production Pulse | Precision Embroidery Management');
    _footerRightCtrl = TextEditingController(text: '');
    if (prefs.pdfColumnsJson.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(prefs.pdfColumnsJson) as Map<String, dynamic>;
        if (decoded['default'] is Map) {
          _defaultCols = PdfColumnConfig.fromMap(Map<String, dynamic>.from(decoded['default'] as Map));
        }
        if (decoded['khatas'] is Map) {
          final kMap = Map<String, dynamic>.from(decoded['khatas'] as Map);
          for (final e in kMap.entries) {
            if (e.value is Map) {
              _khataCols[e.key] = PdfColumnConfig.fromMap(Map<String, dynamic>.from(e.value as Map));
            }
          }
        }
        if (decoded['rankingFields'] is List) {
          _rankingFields
            ..clear()
            ..addAll((decoded['rankingFields'] as List).map((e) => e.toString()));
          if (!_rankingFields.contains('machine')) {
            _rankingFields.addAll(['khata', 'machine']);
          }
        }
      } catch (_) {}
    }
  }

  void _persistPdfColumns(ProductionState state) {
    final encoded = jsonEncode({
      'default': _defaultCols.toMap(),
      'khatas': {for (final e in _khataCols.entries) e.key: e.value.toMap()},
      'rankingFields': _rankingFields.toList(),
    });
    state.updatePreferences(state.prefs.copyWith(pdfColumnsJson: encoded));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    _headerTitleCtrl.dispose();
    _headerSubCtrl.dispose();
    _footerLeftCtrl.dispose();
    _footerRightCtrl.dispose();
    super.dispose();
  }

  void _triggerPreview({bool immediate = false}) {
    _debounce?.cancel();
    if (immediate) {
      setState(() => _previewVersion++);
    } else {
      _debounce = Timer(const Duration(milliseconds: 500), () {
        if (mounted) setState(() => _previewVersion++);
      });
    }
  }

  PdfColumnConfig get _activeEditingCols =>
      _selectedColKhata == AppStrings.allKhatas ? _defaultCols : (_khataCols[_selectedColKhata] ?? _defaultCols);

  void _updateActiveCols(PdfColumnConfig next) {
    setState(() {
      if (_selectedColKhata == AppStrings.allKhatas) {
        _defaultCols = next;
      } else {
        _khataCols[_selectedColKhata] = next;
      }
      _previewVersion++;
    });
    _persistPdfColumns(context.read<ProductionState>());
  }

  List<String> _scopedKnownOperators(ProductionState state) {
    if (_operatorFilter != AppStrings.allOperators) return [_operatorFilter];
    return state.activeOperators.where((o) {
      if (_machineFilter != AppStrings.allMachines) {
        final parts = _machineFilter.split('::');
        if (parts.length == 2) return o.isAssignedTo(parts[0], parts[1]);
        return o.isAssignedTo(_khataFilter, _machineFilter);
      }
      if (_khataFilter != AppStrings.allKhatas) {
        final prefix = '${_khataFilter.trim().toLowerCase()}::';
        return o.assignedMachines.any((m) => m.trim().toLowerCase().startsWith(prefix));
      }
      return true;
    }).map((o) => o.name).toList();
  }

  List<ProductionEntry> _filtered(ProductionState state) {
    final q = _searchCtrl.text.trim().toLowerCase();
    return state.entries.where((e) {
      if (_khataFilter != AppStrings.allKhatas && e.khataName != _khataFilter) return false;
      if (_machineFilter != AppStrings.allMachines) {
        final parts = _machineFilter.split('::');
        if (parts.length == 2) {
          if (e.khataName.trim().toLowerCase() != parts[0].trim().toLowerCase() ||
              e.machineNo.trim().toUpperCase() != parts[1].trim().toUpperCase()) {
            return false;
          }
        } else if (e.machineNo != _machineFilter) {
          return false;
        }
      }
      if (_shiftFilter != AppStrings.shiftAll && e.shift != _shiftFilter) return false;
      if (_operatorFilter != AppStrings.allOperators && e.operatorName != _operatorFilter) return false;
      if (_sampleFilter == 'Real' && e.isSample) return false;
      if (_sampleFilter == 'Sample' && !e.isSample) return false;
      if (_reportType == 'production' && _performanceFilter != null) {
        if (e.isBreakdown || e.isSample || e.isMeterMode) return false;
        if (PerformanceClassifier.classify(e.totalStitch, state.prefs.lowStitchThreshold) != _performanceFilter) {
          return false;
        }
      }
      final d = DateParseUtils.dateOnly(e.date);
      if (_singleDateMode) {
        if (_singleDate != null && !DateParseUtils.isSameDay(d, _singleDate!)) return false;
      } else {
        if (_fromDate != null && d.isBefore(DateParseUtils.dateOnly(_fromDate!))) return false;
        if (_toDate != null && d.isAfter(DateParseUtils.dateOnly(_toDate!))) return false;
      }
      if (q.isNotEmpty) {
        return e.khataName.toLowerCase().contains(q) ||
            e.machineNo.toLowerCase().contains(q) ||
            e.operatorName.toLowerCase().contains(q) ||
            e.designNo.toLowerCase().contains(q) ||
            e.notes.toLowerCase().contains(q);
      }
      return true;
    }).toList();
  }

  String _filterSummary() {
    final parts = <String>[
      'Khata: $_khataFilter',
      'Machine: $_machineFilter',
      'Shift: $_shiftFilter',
      'Operator: $_operatorFilter',
      'Type: $_sampleFilter',
    ];
    if (_singleDateMode && _singleDate != null) {
      parts.add('Date: ${DateParseUtils.formatDmy(_singleDate!)}');
    } else if (!_singleDateMode && (_fromDate != null || _toDate != null)) {
      final f = _fromDate != null ? DateParseUtils.formatDmy(_fromDate!) : '...';
      final t = _toDate != null ? DateParseUtils.formatDmy(_toDate!) : '...';
      parts.add('Date: $f to $t');
    }
    if (_searchCtrl.text.trim().isNotEmpty) {
      parts.add('Search: "${_searchCtrl.text.trim()}"');
    }
    return parts.join('  |  ');
  }

  PdfReportConfig _config() => PdfReportConfig(
        headerTitle: _headerTitleCtrl.text.trim(),
        headerSubtitle: _headerSubCtrl.text.trim(),
        footerLeft: _footerLeftCtrl.text.trim(),
        footerRight: _footerRightCtrl.text.trim(),
        filterSummary: _filterSummary(),
        khataWiseSeparate: _khataWiseSeparate,
        highlightLowStitch: _highlightLowStitch,
        showSummaryBar: _showSummaryBar,
        autoHideEmptyItemMeter: _autoHideEmptyItemMeter,
        includeAmount: _includeAmount,
        defaultColumns: _defaultCols,
        khataColumns: _khataCols,
        rankingMode: _rankingMode,
        performanceFilter: _performanceFilter,
        rankingFields: _rankingFields,
        machineWiseOperators: _machineWiseOperators,
        rankingGroupBy: _rankingGroupBy,
        sampleMode: _sampleFilter,
      );

  Map<String, List<String>> _scopedOperatorMachines(ProductionState state) {
    final out = <String, List<String>>{};
    for (final o in state.activeOperators) {
      if (_operatorFilter != AppStrings.allOperators &&
          o.name.trim().toUpperCase() != _operatorFilter.trim().toUpperCase()) {
        continue;
      }
      final list = o.assignedMachines.where((raw) {
        final parts = raw.split('::');
        if (parts.length != 2) return false;
        if (_machineFilter != AppStrings.allMachines) {
          final mParts = _machineFilter.split('::');
          if (mParts.length == 2) {
            return parts[0].trim().toLowerCase() == mParts[0].trim().toLowerCase() &&
                parts[1].trim().toUpperCase() == mParts[1].trim().toUpperCase();
          }
          return parts[1].trim().toUpperCase() == _machineFilter.trim().toUpperCase();
        }
        if (_khataFilter != AppStrings.allKhatas) {
          return parts[0].trim().toLowerCase() == _khataFilter.trim().toLowerCase();
        }
        return true;
      }).toList();
      out[o.name.trim().toUpperCase()] = list;
    }
    return out;
  }

  Future<void> _saveFinalPdf(List<ProductionEntry> rows, ProductionState state) async {
    final bytes = _reportType == 'operator_ranking'
        ? await ProductionPdfBuilder.buildOperatorRanking(
            report: ProductionAnalytics.analyze(
              rows,
              knownOperators: _scopedKnownOperators(state),
              knownOperatorMachines: _scopedOperatorMachines(state),
              sampleMode: _sampleFilter,
            ),
            prefs: state.prefs,
            config: _config(),
            rawEntries: rows,
          )
        : await ProductionPdfBuilder.build(
            rows: rows,
            prefs: state.prefs,
            config: _config(),
          );
    final prefix = _reportType == 'operator_ranking' ? 'Operator_Ranking' : 'Production_Report';
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Export Final Production PDF',
      fileName: '${prefix}_${DateFormat('dd-MM-yyyy').format(DateTime.now())}.pdf',
      bytes: bytes,
    );
    if (saved != null && mounted) {
      AppSnackBar.showSuccess(context, message: 'PDF exported: $saved');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<ProductionState>();
    final prefs = state.prefs;
    final accent = AppTheme.parseColor(prefs.accentColorHex);
    final border = AppTheme.border(context, prefs);

    if (_khataFilter != AppStrings.allKhatas &&
        !state.activeKhatas.any((k) => k.name == _khataFilter)) {
      _khataFilter = AppStrings.allKhatas;
      _machineFilter = AppStrings.allMachines;
    }
    if (_machineFilter != AppStrings.allMachines &&
        !state.machinesForKhata(_khataFilter).any((m) => '${m.khataName}::${m.machineNo}' == _machineFilter)) {
      _machineFilter = AppStrings.allMachines;
    }
    if (_operatorFilter != AppStrings.allOperators &&
        !state.activeOperators.any((o) => o.name == _operatorFilter)) {
      _operatorFilter = AppStrings.allOperators;
    }

    final rows = _filtered(state);
    final rankingReport = _reportType == 'operator_ranking'
        ? ProductionAnalytics.analyze(
            rows,
            knownOperators: _scopedKnownOperators(state),
            knownOperatorMachines: _scopedOperatorMachines(state),
            sampleMode: _sampleFilter,
          )
        : null;
    final opSourceList = rankingReport == null
        ? const <OperatorAttendanceRank>[]
        : (_machineWiseOperators ? rankingReport.machineOperatorRanks : rankingReport.operatorRanks);
    final effectiveCount = _reportType == 'operator_ranking'
        ? (_performanceFilter == null
            ? opSourceList.length
            : opSourceList
                .where((r) => PerformanceClassifier.classify(r.avgStitchPerDay, prefs.lowStitchThreshold) == _performanceFilter)
                .length)
        : rows.length;
    final isExportEmpty = effectiveCount == 0;
    final colCfg = _activeEditingCols;

    final bindings = <ShortcutActivator, VoidCallback>{};
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.pdfSave, () {
      if (!isExportEmpty) _saveFinalPdf(rows, state);
    });
    HotkeyCatalog.bind(bindings, prefs, HotkeyCatalog.pdfSearch, _searchFocus.requestFocus);

    return CallbackShortcuts(
      bindings: bindings,
      child: Row(
      children: [
        // Left Controls: Filters, Header/Footer, and Khata-wise Column Selector
        Container(
          width: 345,
          decoration: BoxDecoration(
            color: AppTheme.cardBg(context, prefs),
            border: Border(right: BorderSide(color: border)),
          ),
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: border))),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.picture_as_pdf_rounded, color: AppTheme.dangerRed, size: 20),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'PDF Export Studio',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          tooltip: 'Refresh Preview',
                          onPressed: () => _triggerPreview(immediate: true),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: isExportEmpty ? null : () => _saveFinalPdf(rows, state),
                        icon: const Icon(Icons.download_rounded, size: 16),
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('Save PDF'),
                            const SizedBox(width: 6),
                            ShortcutBadge(
                              HotkeyCatalog.label(prefs, HotkeyCatalog.pdfSave),
                              prefs: prefs,
                              inverted: true,
                              disabled: isExportEmpty,
                            ),
                          ],
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: AppTheme.contrastText(accent),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Material(
                  type: MaterialType.transparency,
                  child: SingleChildScrollView(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Report Mode & Amount', style: TextStyle(fontWeight: FontWeight.bold, color: accent)),
                      const SizedBox(height: 8),
                      AppDropdown<String>(
                        label: 'PDF Report Type',
                        value: _reportType,
                        prefs: prefs,
                        items: const [
                          DropdownMenuItem(value: 'production', child: Text('Production Sheet (Khata-wise)')),
                          DropdownMenuItem(value: 'operator_ranking', child: Text('Operator Ranking & Attendance')),
                        ],
                        onChanged: (v) {
                          setState(() => _reportType = v ?? 'production');
                          _triggerPreview(immediate: true);
                        },
                      ),
                      const SizedBox(height: 4),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('With Amount (Include Amount Column)'),
                        value: _includeAmount,
                        onChanged: (v) {
                          setState(() => _includeAmount = v);
                          _triggerPreview(immediate: true);
                        },
                      ),
                      Divider(color: border),
                      const SizedBox(height: 6),
                      Text(
                        _reportType == 'operator_ranking'
                            ? '1. Data Filters ($effectiveCount operators / ${rows.length} entries)'
                            : '1. Data Filters (${rows.length} entries)',
                        style: TextStyle(fontWeight: FontWeight.bold, color: accent),
                      ),
                      const SizedBox(height: 8),
                      AppTextField(
                        label: 'Search M.No, Operator, D.No (${HotkeyCatalog.label(prefs, HotkeyCatalog.pdfSearch)})',
                        controller: _searchCtrl,
                        focusNode: _searchFocus,
                        prefs: prefs,
                        prefixIcon: Icons.search_rounded,
                        onChanged: (_) => _triggerPreview(),
                      ),
                      const SizedBox(height: 8),
                      AppDropdown<String>(
                        label: AppStrings.colKhata,
                        value: _khataFilter,
                        prefs: prefs,
                        items: [
                          const DropdownMenuItem(value: AppStrings.allKhatas, child: Text(AppStrings.allKhatas)),
                          ...state.activeKhatas.map((k) => DropdownMenuItem(value: k.name, child: Text(k.name))),
                        ],
                        onChanged: (v) {
                          setState(() {
                            _khataFilter = v ?? AppStrings.allKhatas;
                            _machineFilter = AppStrings.allMachines;
                          });
                          _triggerPreview(immediate: true);
                        },
                      ),
                      const SizedBox(height: 8),
                      AppDropdown<String>(
                        label: AppStrings.colMachine,
                        value: _machineFilter,
                        prefs: prefs,
                        items: [
                          const DropdownMenuItem(value: AppStrings.allMachines, child: Text(AppStrings.allMachines)),
                          ...state.machinesForKhata(_khataFilter).map((m) => DropdownMenuItem(
                                value: '${m.khataName}::${m.machineNo}',
                                child: Text('${m.machineNo} (${m.khataName})'),
                              )),
                        ],
                        onChanged: (v) {
                          setState(() => _machineFilter = v ?? AppStrings.allMachines);
                          _triggerPreview(immediate: true);
                        },
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: AppDropdown<String>(
                              label: AppStrings.colShift,
                              value: _shiftFilter,
                              prefs: prefs,
                              items: const [
                                DropdownMenuItem(value: AppStrings.shiftAll, child: Text(AppStrings.shiftAll)),
                                DropdownMenuItem(value: AppStrings.shiftDay, child: Text(AppStrings.shiftDay)),
                                DropdownMenuItem(value: AppStrings.shiftNight, child: Text(AppStrings.shiftNight)),
                              ],
                              onChanged: (v) {
                                setState(() => _shiftFilter = v ?? AppStrings.shiftAll);
                                _triggerPreview(immediate: true);
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: AppDropdown<String>(
                              label: 'Type',
                              value: _sampleFilter,
                              prefs: prefs,
                              items: const [
                                DropdownMenuItem(value: 'Real', child: Text('Real')),
                                DropdownMenuItem(value: 'Sample', child: Text('Sample')),
                                DropdownMenuItem(value: 'All', child: Text('All')),
                              ],
                              onChanged: (v) {
                                setState(() => _sampleFilter = v ?? 'Real');
                                _triggerPreview(immediate: true);
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      AppDropdown<String>(
                        label: AppStrings.colOperator,
                        value: _operatorFilter,
                        prefs: prefs,
                        items: [
                          const DropdownMenuItem(value: AppStrings.allOperators, child: Text(AppStrings.allOperators)),
                          ...state.activeOperators.map((o) => DropdownMenuItem(value: o.name, child: Text(o.name))),
                        ],
                        onChanged: (v) {
                          setState(() => _operatorFilter = v ?? AppStrings.allOperators);
                          _triggerPreview(immediate: true);
                        },
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            label: const Text('Single Date'),
                            selected: _singleDateMode,
                            onSelected: (_) => setState(() {
                              _singleDateMode = true;
                              _previewVersion++;
                            }),
                          ),
                          ChoiceChip(
                            label: const Text('Date Range'),
                            selected: !_singleDateMode,
                            onSelected: (_) => setState(() {
                              _singleDateMode = false;
                              _previewVersion++;
                            }),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (_singleDateMode)
                        AppDateField(
                          value: _singleDate,
                          hint: 'Single Date (DD-MM-YYYY)',
                          prefs: prefs,
                          allowClear: true,
                          onChanged: (d) {
                            setState(() => _singleDate = d);
                            _triggerPreview(immediate: true);
                          },
                        )
                      else ...[
                        const Text('From Date', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 3),
                        AppDateField(
                          value: _fromDate,
                          prefs: prefs,
                          allowClear: true,
                          onChanged: (d) {
                            setState(() => _fromDate = d);
                            _triggerPreview(immediate: true);
                          },
                        ),
                        const SizedBox(height: 6),
                        const Text('To Date', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 3),
                        AppDateField(
                          value: _toDate,
                          prefs: prefs,
                          allowClear: true,
                          onChanged: (d) {
                            setState(() => _toDate = d);
                            _triggerPreview(immediate: true);
                          },
                        ),
                      ],
                      const SizedBox(height: 12),
                      AppDropdown<PerformanceTier?>(
                        label: 'Performance Filter (Green / Orange / Red)',
                        value: _performanceFilter,
                        prefs: prefs,
                        items: [
                          const DropdownMenuItem(value: null, child: Text('All Performance Tiers')),
                          ...PerformanceTier.values.map((t) => DropdownMenuItem(value: t, child: Text(t.filterLabel))),
                        ],
                        onChanged: (v) {
                          setState(() => _performanceFilter = v);
                          _triggerPreview(immediate: true);
                        },
                      ),
                      const SizedBox(height: 10),
                      Divider(color: border),
                      const SizedBox(height: 6),
                      Text(
                        _reportType == 'operator_ranking'
                            ? '2. Ranking Mode & Visible Fields'
                            : '2. PDF Columns & Khata-wise Fields',
                        style: TextStyle(fontWeight: FontWeight.bold, color: accent),
                      ),
                      const SizedBox(height: 6),
                      if (_reportType == 'operator_ranking') ...[
                        AppDropdown<bool>(
                          label: 'Operator Ranking Mode',
                          value: _machineWiseOperators,
                          prefs: prefs,
                          items: const [
                            DropdownMenuItem(value: false, child: Text('Operator-wise (Combined + M.No)')),
                            DropdownMenuItem(value: true, child: Text('Machine-wise (Op + M.No Pairs)')),
                          ],
                          onChanged: (v) {
                            setState(() => _machineWiseOperators = v ?? false);
                            _triggerPreview(immediate: true);
                          },
                        ),
                        const SizedBox(height: 8),
                        AppDropdown<String>(
                          label: 'Ranking Tables Grouping',
                          value: _rankingGroupBy,
                          prefs: prefs,
                          items: const [
                            DropdownMenuItem(value: 'none', child: Text('Single Combined Table')),
                            DropdownMenuItem(value: 'khata', child: Text('Khata-wise Separate Tables')),
                            DropdownMenuItem(value: 'machine', child: Text('Machine-wise Separate Tables')),
                          ],
                          onChanged: (v) {
                            setState(() => _rankingGroupBy = v ?? 'khata');
                            _triggerPreview(immediate: true);
                          },
                        ),
                        const SizedBox(height: 8),
                        AppDropdown<RankingCalcMode>(
                          label: 'Ranking Calculation Mode',
                          value: _rankingMode,
                          prefs: prefs,
                          items: RankingCalcMode.values
                              .map((m) => DropdownMenuItem(value: m, child: Text(m.label)))
                              .toList(),
                          onChanged: (v) {
                            setState(() => _rankingMode = v ?? RankingCalcMode.totalStitch);
                            _triggerPreview(immediate: true);
                          },
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (final item in const [
                              ('rank', 'Rank'),
                              ('perf', 'Perf (R/O/G)'),
                              ('khata', 'Khata'),
                              ('machine', 'M.No'),
                              ('working_days', 'W.Days'),
                              ('day', 'Day'),
                              ('night', 'Night'),
                              ('shifts', 'Shifts'),
                              ('off', 'Off'),
                              ('total_stitch', 'Total Stitch'),
                              ('stitch_day', 'Stitch/Day'),
                              ('day_avg', 'Day Avg'),
                              ('night_avg', 'Night Avg'),
                              ('day_rank', 'Day Rank'),
                              ('workday_rank', 'WorkDay Rank'),
                            ])
                              _colChip(item.$2, _rankingFields.contains(item.$1), (v) {
                                setState(() {
                                  if (v) {
                                    _rankingFields.add(item.$1);
                                  } else {
                                    _rankingFields.remove(item.$1);
                                  }
                                  _previewVersion++;
                                });
                                _persistPdfColumns(state);
                              }),
                          ],
                        ),
                      ] else ...[
                        AppDropdown<String>(
                          label: 'Customize Columns For',
                          value: _selectedColKhata,
                          prefs: prefs,
                          items: [
                            const DropdownMenuItem(value: AppStrings.allKhatas, child: Text('Default (All Khatas)')),
                            ...state.activeKhatas.map((k) => DropdownMenuItem(value: k.name, child: Text('${k.name} (Custom)'))),
                          ],
                          onChanged: (v) => setState(() => _selectedColKhata = v ?? AppStrings.allKhatas),
                        ),
                        const SizedBox(height: 6),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Auto-hide Empty Item / Meter'),
                          value: _autoHideEmptyItemMeter,
                          onChanged: (v) {
                            setState(() => _autoHideEmptyItemMeter = v);
                            _triggerPreview(immediate: true);
                          },
                        ),
                      ],
                      if (_reportType != 'operator_ranking')
                        Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _colChip('Frame', colCfg.showFrame, (v) => _updateActiveCols(colCfg.copyWith(showFrame: v))),
                          _colChip('T.Break', colCfg.showTBreak, (v) => _updateActiveCols(colCfg.copyWith(showTBreak: v))),
                          _colChip('Time', colCfg.showTime, (v) => _updateActiveCols(colCfg.copyWith(showTime: v))),
                          _colChip('Item', colCfg.showItem, (v) => _updateActiveCols(colCfg.copyWith(showItem: v))),
                          _colChip('Meter', colCfg.showMeter, (v) => _updateActiveCols(colCfg.copyWith(showMeter: v))),
                          _colChip('Heads', colCfg.showHeads, (v) => _updateActiveCols(colCfg.copyWith(showHeads: v))),
                          _colChip('Rate', colCfg.showRate, (v) => _updateActiveCols(colCfg.copyWith(showRate: v))),
                          _colChip('Off (Break)', colCfg.showOff, (v) => _updateActiveCols(colCfg.copyWith(showOff: v))),
                          _colChip('Sample', colCfg.showSample, (v) => _updateActiveCols(colCfg.copyWith(showSample: v))),
                          _colChip('Notes', colCfg.showNotes, (v) => _updateActiveCols(colCfg.copyWith(showNotes: v))),
                          _colChip('Meter?', colCfg.showMeterSwitch, (v) => _updateActiveCols(colCfg.copyWith(showMeterSwitch: v))),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Divider(color: border),
                      const SizedBox(height: 6),
                      Text('3. PDF Header & Footer', style: TextStyle(fontWeight: FontWeight.bold, color: accent)),
                      const SizedBox(height: 8),
                      AppTextField(
                        label: 'Header Title',
                        controller: _headerTitleCtrl,
                        prefs: prefs,
                        onChanged: (_) => _triggerPreview(),
                      ),
                      const SizedBox(height: 8),
                      AppTextField(
                        label: 'Header Subtitle',
                        controller: _headerSubCtrl,
                        prefs: prefs,
                        onChanged: (_) => _triggerPreview(),
                      ),
                      const SizedBox(height: 8),
                      AppTextField(
                        label: 'Footer Left',
                        controller: _footerLeftCtrl,
                        prefs: prefs,
                        onChanged: (_) => _triggerPreview(),
                      ),
                      const SizedBox(height: 8),
                      AppTextField(
                        label: 'Footer Right (optional)',
                        controller: _footerRightCtrl,
                        prefs: prefs,
                        onChanged: (_) => _triggerPreview(),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Khata-wise Separate Tables'),
                        value: _khataWiseSeparate,
                        onChanged: (v) {
                          setState(() => _khataWiseSeparate = v);
                          _triggerPreview(immediate: true);
                        },
                      ),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Highlight Performance (Green / Orange / Red)'),
                        value: _highlightLowStitch,
                        onChanged: (v) {
                          setState(() => _highlightLowStitch = v);
                          _triggerPreview(immediate: true);
                        },
                      ),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Show Summary Bar'),
                        value: _showSummaryBar,
                        onChanged: (v) {
                          setState(() => _showSummaryBar = v);
                          _triggerPreview(immediate: true);
                        },
                      ),
                    ],
                  ),
                ),
                ),
              ),
            ],
          ),
        ),
        // Right Panel: Live PDF Preview (only reloads when _previewVersion increments)
        Expanded(
          child: PdfPreview(
            key: ValueKey('pdf_preview_$_previewVersion'),
            canChangeOrientation: false,
            canChangePageFormat: false,
            allowSharing: false,
            allowPrinting: true,
            useActions: true,
            build: (_) => _reportType == 'operator_ranking'
                ? ProductionPdfBuilder.buildOperatorRanking(
                    report: ProductionAnalytics.analyze(
                      rows,
                      knownOperators: _scopedKnownOperators(state),
                      knownOperatorMachines: _scopedOperatorMachines(state),
                      sampleMode: _sampleFilter,
                    ),
                    prefs: prefs,
                    config: _config(),
                    rawEntries: rows,
                  )
                : ProductionPdfBuilder.build(
                    rows: rows,
                    prefs: prefs,
                    config: _config(),
                  ),
          ),
        ),
      ],
    ),
    );
  }

  Widget _colChip(String label, bool selected, ValueChanged<bool> onChanged) {
    return FilterChip(
      label: Text(label, style: const TextStyle(fontSize: 11)),
      selected: selected,
      onSelected: onChanged,
      visualDensity: VisualDensity.compact,
    );
  }
}
