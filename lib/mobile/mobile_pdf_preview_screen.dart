import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import '../core/utils/date_parse_utils.dart';
import '../core/widgets/app_pdf_viewer.dart';
import '../models/app_preferences.dart';
import 'mobile_analytics.dart';
import 'mobile_export_service.dart';

/// Full-screen Mobile PDF Preview with live With/Without Amount toggle and Share action.
class MobilePdfPreviewScreen extends StatefulWidget {
  final MobileSnapshot snapshot;
  final AppPreferences prefs;
  final bool initialIncludeAmount;
  final Future<void> Function(String detail)? onExportLogged;

  const MobilePdfPreviewScreen({
    super.key,
    required this.snapshot,
    required this.prefs,
    this.initialIncludeAmount = true,
    this.onExportLogged,
  });

  @override
  State<MobilePdfPreviewScreen> createState() => _MobilePdfPreviewScreenState();
}

class _MobilePdfPreviewScreenState extends State<MobilePdfPreviewScreen> {
  late bool _includeAmount = widget.initialIncludeAmount;
  String _reportType = 'production';
  bool _sharing = false;

  Future<void> _share() async {
    setState(() => _sharing = true);
    try {
      await MobileExportService.sharePdfReport(
        snapshot: widget.snapshot,
        prefs: widget.prefs,
        includeAmount: _includeAmount,
      );
      await widget.onExportLogged?.call(_includeAmount ? 'PDF With Amount' : 'PDF Without Amount');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Share failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.snapshot;
    final accent = AppTheme.parseColor(widget.prefs.accentColorHex);
    final border = AppTheme.border(context, widget.prefs);
    final rangeText = '${DateParseUtils.formatDmy(s.range.start)}'
        '${s.range.dayCount > 1 ? ' to ${DateParseUtils.formatDmy(s.range.end)}' : ''}';

    return Scaffold(
      appBar: AppBar(
        title: const Text('PDF Report Preview'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.icon(
              onPressed: _sharing ? null : _share,
              style: FilledButton.styleFrom(backgroundColor: accent),
              icon: _sharing
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.share_rounded, size: 16),
              label: const Text('Share'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppTheme.cardBg(context, widget.prefs),
              border: Border(bottom: BorderSide(color: border)),
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${s.range.label} ($rangeText) • ${s.entries.length} rows',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('Production', style: TextStyle(fontSize: 11.5)),
                      selected: _reportType == 'production',
                      onSelected: (_) => setState(() => _reportType = 'production'),
                    ),
                    ChoiceChip(
                      label: const Text('Operators', style: TextStyle(fontSize: 11.5)),
                      selected: _reportType == 'operator',
                      onSelected: (_) => setState(() => _reportType = 'operator'),
                    ),
                    ChoiceChip(
                      label: const Text('Khata', style: TextStyle(fontSize: 11.5)),
                      selected: _reportType == 'khata',
                      onSelected: (_) => setState(() => _reportType = 'khata'),
                    ),
                    ChoiceChip(
                      label: const Text('With Amount', style: TextStyle(fontSize: 11.5)),
                      selected: _includeAmount,
                      onSelected: (_) => setState(() => _includeAmount = true),
                    ),
                    ChoiceChip(
                      label: const Text('No Amount', style: TextStyle(fontSize: 11.5)),
                      selected: !_includeAmount,
                      onSelected: (_) => setState(() => _includeAmount = false),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: s.entries.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'No production entries found in the selected period to generate a PDF.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : AppPdfViewer(
                    buildPdf: () => MobileExportService.buildPdfBytes(
                      snapshot: s,
                      prefs: widget.prefs,
                      includeAmount: _includeAmount,
                      reportType: _reportType,
                    ),
                    versionKey: '${s.range.label}_${s.entries.length}_${_includeAmount}_$_reportType',
                    fileName: 'production_pulse_${_reportType}_${_includeAmount ? "with_amt" : "no_amt"}.pdf',
                    allowPrinting: false,
                  ),
          ),
        ],
      ),
    );
  }
}

