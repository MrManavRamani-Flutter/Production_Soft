import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/date_parse_utils.dart';
import '../../core/utils/production_pdf_builder.dart';
import '../../core/widgets/app_date_field.dart';
import '../../core/widgets/app_dropdown.dart';
import '../../core/widgets/app_snack_bar.dart';
import '../../core/widgets/app_text_field.dart';
import '../../models/production_entry.dart';
import '../../providers/production_state.dart';

/// Dedicated PDF Export & Live Preview Studio:
/// - Editable Header & Footer
/// - Full Production Filters
/// - Khata-wise separate tables + Light-Red highlight for low stitch rows
/// - Live interactive PdfPreview before final Save/Export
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
  DateTime? _fromDate;
  DateTime? _toDate;
  final TextEditingController _searchCtrl = TextEditingController();

  late TextEditingController _headerTitleCtrl;
  late TextEditingController _headerSubCtrl;
  late TextEditingController _footerLeftCtrl;
  late TextEditingController _footerRightCtrl;
  bool _khataWiseSeparate = true;
  bool _highlightLowStitch = true;
  bool _showSummaryBar = true;

  @override
  void initState() {
    super.initState();
    final prefs = context.read<ProductionState>().prefs;
    _headerTitleCtrl = TextEditingController(text: prefs.companyName);
    _headerSubCtrl = TextEditingController(text: 'Production Pulse | Khata-wise Production Report');
    _footerLeftCtrl = TextEditingController(text: 'Production Pulse | Precision Embroidery Management');
    _footerRightCtrl = TextEditingController(text: '');
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _headerTitleCtrl.dispose();
    _headerSubCtrl.dispose();
    _footerLeftCtrl.dispose();
    _footerRightCtrl.dispose();
    super.dispose();
  }

  List<ProductionEntry> _filtered(ProductionState state) {
    final q = _searchCtrl.text.trim().toLowerCase();
    return state.entries.where((e) {
      if (_khataFilter != AppStrings.allKhatas && e.khataName != _khataFilter) return false;
      if (_machineFilter != AppStrings.allMachines && e.machineNo != _machineFilter) return false;
      if (_shiftFilter != AppStrings.shiftAll && e.shift != _shiftFilter) return false;
      if (_operatorFilter != AppStrings.allOperators && e.operatorName != _operatorFilter) return false;
      if (_sampleFilter == 'Real' && e.isSample) return false;
      if (_sampleFilter == 'Sample' && !e.isSample) return false;
      final d = DateParseUtils.dateOnly(e.date);
      if (_fromDate != null && d.isBefore(DateParseUtils.dateOnly(_fromDate!))) return false;
      if (_toDate != null && d.isAfter(DateParseUtils.dateOnly(_toDate!))) return false;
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
    if (_fromDate != null || _toDate != null) {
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
      );

  Future<void> _saveFinalPdf(List<ProductionEntry> rows, ProductionState state) async {
    final bytes = await ProductionPdfBuilder.build(
      rows: rows,
      prefs: state.prefs,
      config: _config(),
    );
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Export Final Production PDF',
      fileName: 'Production_Report_${DateFormat('dd-MM-yyyy').format(DateTime.now())}.pdf',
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
    final rows = _filtered(state);

    return Row(
      children: [
        // Left Controls: Filters + Header/Footer Customization
        Container(
          width: 330,
          decoration: BoxDecoration(
            color: AppTheme.cardBg(context, prefs),
            border: Border(right: BorderSide(color: border)),
          ),
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: border))),
                child: Row(
                  children: [
                    const Icon(Icons.picture_as_pdf_rounded, color: AppTheme.dangerRed, size: 20),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text('PDF Export Studio', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    ),
                    ElevatedButton.icon(
                      onPressed: rows.isEmpty ? null : () => _saveFinalPdf(rows, state),
                      icon: const Icon(Icons.download_rounded, size: 16),
                      label: const Text('Save PDF'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: AppTheme.contrastText(accent),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('1. Data Filters (${rows.length} entries)', style: TextStyle(fontWeight: FontWeight.bold, color: accent)),
                      const SizedBox(height: 8),
                      AppDropdown<String>(
                        label: AppStrings.colKhata,
                        value: _khataFilter,
                        prefs: prefs,
                        items: [
                          const DropdownMenuItem(value: AppStrings.allKhatas, child: Text(AppStrings.allKhatas)),
                          ...state.activeKhatas.map((k) => DropdownMenuItem(value: k.name, child: Text(k.name))),
                        ],
                        onChanged: (v) => setState(() {
                          _khataFilter = v ?? AppStrings.allKhatas;
                          _machineFilter = AppStrings.allMachines;
                        }),
                      ),
                      const SizedBox(height: 8),
                      AppDropdown<String>(
                        label: AppStrings.colMachine,
                        value: _machineFilter,
                        prefs: prefs,
                        items: [
                          const DropdownMenuItem(value: AppStrings.allMachines, child: Text(AppStrings.allMachines)),
                          ...state.machinesForKhata(_khataFilter).map((m) => DropdownMenuItem(value: m.machineNo, child: Text('${m.machineNo} (${m.khataName})'))),
                        ],
                        onChanged: (v) => setState(() => _machineFilter = v ?? AppStrings.allMachines),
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
                              onChanged: (v) => setState(() => _shiftFilter = v ?? AppStrings.shiftAll),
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
                              onChanged: (v) => setState(() => _sampleFilter = v ?? 'Real'),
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
                        onChanged: (v) => setState(() => _operatorFilter = v ?? AppStrings.allOperators),
                      ),
                      const SizedBox(height: 8),
                      const Text('From Date', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 3),
                      AppDateField(
                        value: _fromDate,
                        prefs: prefs,
                        allowClear: true,
                        onChanged: (d) => setState(() => _fromDate = d),
                      ),
                      const SizedBox(height: 8),
                      const Text('To Date', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 3),
                      AppDateField(
                        value: _toDate,
                        prefs: prefs,
                        allowClear: true,
                        onChanged: (d) => setState(() => _toDate = d),
                      ),
                      const SizedBox(height: 14),
                      Divider(color: border),
                      const SizedBox(height: 8),
                      Text('2. PDF Header & Footer', style: TextStyle(fontWeight: FontWeight.bold, color: accent)),
                      const SizedBox(height: 8),
                      AppTextField(
                        label: 'Header Title',
                        controller: _headerTitleCtrl,
                        prefs: prefs,
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 8),
                      AppTextField(
                        label: 'Header Subtitle',
                        controller: _headerSubCtrl,
                        prefs: prefs,
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 8),
                      AppTextField(
                        label: 'Footer Left',
                        controller: _footerLeftCtrl,
                        prefs: prefs,
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 8),
                      AppTextField(
                        label: 'Footer Right (optional)',
                        controller: _footerRightCtrl,
                        prefs: prefs,
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 10),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Khata-wise Separate Tables'),
                        value: _khataWiseSeparate,
                        onChanged: (v) => setState(() => _khataWiseSeparate = v),
                      ),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Highlight Low Stitch (Light Red)'),
                        value: _highlightLowStitch,
                        onChanged: (v) => setState(() => _highlightLowStitch = v),
                      ),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Show Summary Bar'),
                        value: _showSummaryBar,
                        onChanged: (v) => setState(() => _showSummaryBar = v),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        // Right Panel: Live PDF Preview
        Expanded(
          child: PdfPreview(
            key: ValueKey(
              '${rows.length}_${_khataFilter}_${_machineFilter}_${_shiftFilter}_${_operatorFilter}_${_sampleFilter}_${_fromDate?.millisecondsSinceEpoch}_${_toDate?.millisecondsSinceEpoch}_${_headerTitleCtrl.text}_${_headerSubCtrl.text}_${_footerLeftCtrl.text}_${_footerRightCtrl.text}_${_khataWiseSeparate}_${_highlightLowStitch}_$_showSummaryBar',
            ),
            canChangeOrientation: false,
            canChangePageFormat: false,
            allowSharing: false,
            allowPrinting: true,
            useActions: true,
            build: (_) => ProductionPdfBuilder.build(
              rows: rows,
              prefs: prefs,
              config: _config(),
            ),
          ),
        ),
      ],
    );
  }
}
