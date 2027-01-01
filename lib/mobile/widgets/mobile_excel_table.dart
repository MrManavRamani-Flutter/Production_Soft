import 'package:flutter/material.dart';

typedef ExcelCellSpec = ({String text, Color? color, FontWeight? weight});

/// Reusable Excel-format table with image-style pinch-to-zoom (`InteractiveViewer`),
/// `+` / `-` / `Reset` zoom controls, screen-width auto-fit, alternating rows,
/// color-coded cells, and optional bold totals footer.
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
    final clamped = next.clamp(0.8, 3.0);
    _txCtrl.value = Matrix4.diagonal3Values(clamped, clamped, 1.0);
    setState(() => _scale = clamped);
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
                    _zoomBtn(Icons.zoom_out_rounded, 'Zoom Out', () => _setScale(_scale - 0.25)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text('$pct%', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                    ),
                    _zoomBtn(Icons.zoom_in_rounded, 'Zoom In', () => _setScale(_scale + 0.25)),
                    if ((_scale - 1.0).abs() > 0.05)
                      _zoomBtn(Icons.fit_screen_rounded, 'Reset Zoom', () => _setScale(1.0)),
                  ],
                ),
              ],
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              final table = _buildTable(constraints.maxWidth);
              return InteractiveViewer(
                transformationController: _txCtrl,
                minScale: 0.8,
                maxScale: 3.0,
                constrained: widget.fitScreenWidth,
                onInteractionEnd: (_) {
                  final s = _txCtrl.value.getMaxScaleOnAxis();
                  if ((s - _scale).abs() > 0.02 && mounted) {
                    setState(() => _scale = s.clamp(0.8, 3.0));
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
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _zoomBtn(IconData icon, String tooltip, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(icon, size: 17, color: widget.accent),
        ),
      );

  Widget _buildTable(double minWidth) {
    final borderSide = BorderSide(color: widget.border.withValues(alpha: 0.55), width: 0.7);
    return Table(
      defaultColumnWidth: const IntrinsicColumnWidth(),
      border: TableBorder(
        horizontalInside: borderSide,
        verticalInside: borderSide,
      ),
      children: [
        TableRow(
          decoration: BoxDecoration(color: widget.accent.withValues(alpha: 0.14)),
          children: [
            for (int c = 0; c < widget.headers.length; c++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                child: Text(
                  widget.headers[c],
                  textAlign: widget.rightAligns[c] ? TextAlign.right : TextAlign.left,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5),
                ),
              ),
          ],
        ),
        for (int r = 0; r < widget.rows.length; r++)
          TableRow(
            decoration: BoxDecoration(
              color: r.isEven ? Colors.transparent : widget.border.withValues(alpha: 0.12),
            ),
            children: [
              for (int c = 0; c < widget.rows[r].length; c++)
                TableRowInkWell(
                  onTap: widget.onRowTap == null ? null : () => widget.onRowTap!(r),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                    child: Text(
                      widget.rows[r][c].text,
                      textAlign: widget.rightAligns[c] ? TextAlign.right : TextAlign.left,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: widget.rows[r][c].color,
                        fontWeight: widget.rows[r][c].weight,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        if (widget.footerRow != null)
          TableRow(
            decoration: BoxDecoration(color: widget.accent.withValues(alpha: 0.12)),
            children: [
              for (int c = 0; c < widget.footerRow!.length; c++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                  child: Text(
                    widget.footerRow![c],
                    textAlign: widget.rightAligns[c] ? TextAlign.right : TextAlign.left,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

