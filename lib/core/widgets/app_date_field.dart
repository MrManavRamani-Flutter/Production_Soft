import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/app_preferences.dart';
import '../theme/app_theme.dart';
import '../utils/date_parse_utils.dart';
import 'production_calendar_dialog.dart';

/// Date input supporting BOTH manual typing (DD-MM-YYYY, DD/MM/YY, etc.)
/// and a separate calendar date-picker button.
class AppDateField extends StatefulWidget {
  final DateTime? value;
  final String label;
  final String hint;
  final AppPreferences prefs;
  final bool allowClear;
  final bool useProductionCalendar;
  final String shiftFilter;
  final ValueChanged<DateTime?> onChanged;

  const AppDateField({
    super.key,
    required this.value,
    required this.prefs,
    required this.onChanged,
    this.label = '',
    this.hint = 'DD-MM-YYYY',
    this.allowClear = false,
    this.useProductionCalendar = false,
    this.shiftFilter = 'All',
  });

  @override
  State<AppDateField> createState() => _AppDateFieldState();
}

class _AppDateFieldState extends State<AppDateField> {
  late final TextEditingController _ctrl;
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: widget.value != null ? DateParseUtils.formatDmy(widget.value!) : '',
    );
    _focus.addListener(() {
      if (!_focus.hasFocus) _commitTyped();
    });
  }

  @override
  void didUpdateWidget(covariant AppDateField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value && !_focus.hasFocus) {
      final next = widget.value != null ? DateParseUtils.formatDmy(widget.value!) : '';
      if (_ctrl.text != next) _ctrl.text = next;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commitTyped() {
    final raw = _ctrl.text.trim();
    if (raw.isEmpty) {
      if (widget.allowClear) {
        widget.onChanged(null);
      } else if (widget.value != null) {
        _ctrl.text = DateParseUtils.formatDmy(widget.value!);
      }
      return;
    }
    final parsed = DateParseUtils.parseFlexible(raw);
    if (parsed != null) {
      _ctrl.text = DateParseUtils.formatDmy(parsed);
      widget.onChanged(parsed);
    } else if (widget.value != null) {
      _ctrl.text = DateParseUtils.formatDmy(widget.value!);
    }
  }

  Future<void> _pickDate() async {
    final DateTime? picked;
    if (widget.useProductionCalendar) {
      picked = await showDialog<DateTime>(
        context: context,
        builder: (_) => ProductionCalendarDialog(
          initialDate: widget.value ?? DateTime.now(),
          shiftFilter: widget.shiftFilter,
        ),
      );
    } else {
      picked = await showDatePicker(
        context: context,
        initialDate: widget.value ?? DateTime.now(),
        firstDate: DateTime(2015),
        lastDate: DateTime(2050),
      );
    }
    if (picked != null && mounted) {
      _ctrl.text = DateParseUtils.formatDmy(picked);
      widget.onChanged(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final radius = widget.prefs.borderRadius;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Expanded(
          child: Focus(
            onKeyEvent: (_, ev) {
              if (ev is KeyDownEvent &&
                  (ev.logicalKey == LogicalKeyboardKey.f4 ||
                      (ev.logicalKey == LogicalKeyboardKey.arrowDown &&
                          HardwareKeyboard.instance.isAltPressed))) {
                _pickDate();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: TextField(
              controller: _ctrl,
              focusNode: _focus,
              textInputAction: TextInputAction.next,
              style: TextStyle(fontSize: AppTheme.scaled(12.5, widget.prefs)),
              onSubmitted: (_) {
                _commitTyped();
                FocusScope.of(context).nextFocus();
              },
              onChanged: (v) {
                if (v.trim().length >= 8) {
                  final p = DateParseUtils.parseFlexible(v);
                  if (p != null) widget.onChanged(p);
                }
              },
              decoration: InputDecoration(
                labelText: widget.label.isEmpty ? null : widget.label,
                hintText: widget.hint,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(radius)),
                suffixIcon: widget.allowClear && _ctrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 15),
                        tooltip: 'Clear Date',
                        onPressed: () {
                          _ctrl.clear();
                          widget.onChanged(null);
                        },
                      )
                    : null,
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        Tooltip(
          message: 'Pick Date from Calendar (F4 / Alt+↓)',
          child: OutlinedButton(
            onPressed: _pickDate,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              minimumSize: const Size(38, 36),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
            ),
            child: const Icon(Icons.calendar_month_rounded, size: 17),
          ),
        ),
      ],
    );
  }
}

