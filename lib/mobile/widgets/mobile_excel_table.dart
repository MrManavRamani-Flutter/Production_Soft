import 'package:flutter/material.dart';

typedef ExcelCellSpec = ({String text, Color? color, FontWeight? weight});

/// Reusable Excel-format table with image-style pinch-to-zoom (`InteractiveViewer`),
/// double-tap zoom (`100% <-> 200%`), `+` / `-` / `Reset` controls, full-screen zoom
/// mode (zero ListView gesture conflict), screen-width auto-fit, and totals footer.
class MobileZoomableExcelTable extends StatefulWidget {
  final List<String> headers;
  final List<bool> rightAligns;
  final List<List<ExcelCellSpec>> rows;
  final List<String>? footerRow;
  final void Function(int rowIndex)? onRowTap;
  final Color accent;
  final Color border;
  final Color cardBg;
  final String? title;
  final bool fitScreenWidth;

  const MobileZoomableExcelTable({
    super.key,
    required this.headers,
    required this.rightAligns,
    required this.rows,
    this.footerRow,
    this.onRowTap,
    required this.accent,
    required this.border,
    required this.cardBg,
    this.title,
    this.fitScreenWidth = true,
  });

  static ExcelCellSpec cell(String text, {Color? color, FontWeight? weight}) =>
      (text: text, color: color, weight: weight);

  @override
  State<MobileZoomableExcelTable> createState() => _MobileZoomableExcelTableState();
}

class _MobileZoomableExcelTableState extends State<MobileZoomableExcelTable> {
  final TransformationController _txCtrl = TransformationController();
  double _scale = 1.0;

  @override
  void dispose() {
    _txCtrl.dispose();
    super.dispose();
  }

  void _setScale(double next) {
    final clamped = next.clamp(0.8, 4.0);
    _txCtrl.value = Matrix4.diagonal3Values(clamped, clamped, 1.0);
    setState(() => _scale = clamped);
  }

  void _toggleDoubleTap() {
    _setScale(_scale > 1.2 ? 1.0 : 2.0);
  }

  void _openFullScreenZoom(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _FullScreenExcelZoomPage(widget: widget),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pct = (_scale * 100).round();
    return Container(
      decoration: BoxDecoration(
        color: widget.cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: widget.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: widget.accent.withValues(alpha: 0.1),
              border: Border(bottom: BorderSide(color: widget.border.withValues(alpha: 0.6))),
            ),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  widget.title ?? 'Excel View ($pct%)',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: widget.accent),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _zoomBtn(Icons.zoom_out_rounded, 'Zoom Out', () => _setScale(_scale - 0.3)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text('$pct%', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                    ),
                    _zoomBtn(Icons.zoom_in_rounded, 'Zoom In', () => _setScale(_scale + 0.3)),
                    if ((_scale - 1.0).abs() > 0.05)
                      _zoomBtn(Icons.fit_screen_rounded, 'Reset Zoom', () => _setScale(1.0)),
                    _zoomBtn(Icons.fullscreen_rounded, 'Full Screen Zoom', () => _openFullScreenZoom(context)),
                  ],
                ),
              ],
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final table = _buildExcelTable(widget);
              return GestureDetector(
                onDoubleTap: _toggleDoubleTap,
                child: ClipRect(
                  child: InteractiveViewer(
                    transformationController: _txCtrl,
                    minScale: 0.8,
                    maxScale: 4.0,
                    panEnabled: _scale > 1.02,
                    boundaryMargin: const EdgeInsets.all(24),
                    constrained: widget.fitScreenWidth,
                    onInteractionEnd: (_) {
                      final s = _txCtrl.value.getMaxScaleOnAxis();
                      if ((s - _scale).abs() > 0.02 && mounted) {
                        setState(() => _scale = s.clamp(0.8, 4.0));
                      }
                    },
                    child: widget.fitScreenWidth
                        ? FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.topLeft,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(minWidth: constraints.maxWidth),
                              child: table,
                            ),
                          )
                        : table,
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _zoomBtn(IconData icon, String tooltip, VoidCallback onTap) => Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Icon(icon, size: 17, color: widget.accent),
          ),
        ),
      );
}

class _FullScreenExcelZoomPage extends StatefulWidget {
  final MobileZoomableExcelTable widget;

  const _FullScreenExcelZoomPage({required this.widget});

  @override
  State<_FullScreenExcelZoomPage> createState() => _FullScreenExcelZoomPageState();
}

class _FullScreenExcelZoomPageState extends State<_FullScreenExcelZoomPage> {
  final TransformationController _txCtrl = TransformationController();
  double _scale = 1.0;

  @override
  void dispose() {
    _txCtrl.dispose();
    super.dispose();
  }

  void _setScale(double next) {
    final clamped = next.clamp(0.5, 4.0);
    _txCtrl.value = Matrix4.diagonal3Values(clamped, clamped, 1.0);
    setState(() => _scale = clamped);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.widget;
    return Scaffold(
      appBar: AppBar(
        title: Text(w.title ?? 'Excel Zoom View'),
        actions: [
          IconButton(
            tooltip: 'Zoom Out',
            icon: const Icon(Icons.zoom_out_rounded),
            onPressed: () => _setScale(_scale - 0.35),
          ),
          Center(
            child: Text(
              '${(_scale * 100).round()}%',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ),
          IconButton(
            tooltip: 'Zoom In',
            icon: const Icon(Icons.zoom_in_rounded),
            onPressed: () => _setScale(_scale + 0.35),
          ),
          IconButton(
            tooltip: 'Reset',
            icon: const Icon(Icons.fit_screen_rounded),
            onPressed: () => _setScale(1.0),
          ),
        ],
      ),
      body: GestureDetector(
        onDoubleTap: () => _setScale(_scale > 1.2 ? 1.0 : 2.0),
        child: SizedBox.expand(
          child: InteractiveViewer(
            transformationController: _txCtrl,
            minScale: 0.5,
            maxScale: 4.0,
            constrained: false,
            boundaryMargin: const EdgeInsets.all(60),
            onInteractionEnd: (_) {
              final s = _txCtrl.value.getMaxScaleOnAxis();
              if ((s - _scale).abs() > 0.02 && mounted) {
                setState(() => _scale = s.clamp(0.5, 4.0));
              }
            },
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: _buildExcelTable(w),
            ),
          ),
        ),
      ),
    );
  }
}

Widget _buildExcelTable(MobileZoomableExcelTable w) {
  final borderSide = BorderSide(color: w.border.withValues(alpha: 0.55), width: 0.7);
  return Table(
    defaultColumnWidth: const IntrinsicColumnWidth(),
    border: TableBorder(
      top: borderSide,
      bottom: borderSide,
      left: borderSide,
      right: borderSide,
      horizontalInside: borderSide,
      verticalInside: borderSide,
    ),
    children: [
      TableRow(
        decoration: BoxDecoration(color: w.accent.withValues(alpha: 0.14)),
        children: [
          for (int c = 0; c < w.headers.length; c++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
              child: Text(
                w.headers[c],
                textAlign: w.rightAligns[c] ? TextAlign.right : TextAlign.left,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
              ),
            ),
        ],
      ),
      for (int r = 0; r < w.rows.length; r++)
        TableRow(
          decoration: BoxDecoration(
            color: r.isEven ? Colors.transparent : w.border.withValues(alpha: 0.12),
          ),
          children: [
            for (int c = 0; c < w.rows[r].length; c++)
              TableRowInkWell(
                onTap: w.onRowTap == null ? null : () => w.onRowTap!(r),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                  child: Text(
                    w.rows[r][c].text,
                    textAlign: w.rightAligns[c] ? TextAlign.right : TextAlign.left,
                    style: TextStyle(
                      fontSize: 12,
                      color: w.rows[r][c].color,
                      fontWeight: w.rows[r][c].weight,
                    ),
                  ),
                ),
              ),
          ],
        ),
      if (w.footerRow != null)
        TableRow(
          decoration: BoxDecoration(color: w.accent.withValues(alpha: 0.12)),
          children: [
            for (int c = 0; c < w.footerRow!.length; c++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                child: Text(
                  w.footerRow![c],
                  textAlign: w.rightAligns[c] ? TextAlign.right : TextAlign.left,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                ),
              ),
          ],
        ),
    ],
  );
}
