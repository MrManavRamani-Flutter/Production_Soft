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
    this.useProductionCalendar = true,
    this.shiftFilter = 'All',
  });

  @override
  State<AppDateField> createState() => _AppDateFieldState();
}

class _AppDateFieldState extends State<AppDateField> {
  late final TextEditingController _ctrl;
  final FocusNode _focus = FocusNode();
  bool _hasText = false;
  bool _invalid = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: widget.value != null ? DateParseUtils.formatDmy(widget.value!) : '',
    );
    _hasText = _ctrl.text.isNotEmpty;
    _ctrl.addListener(_onTextChanged);
    _focus.addListener(() {
      if (!_focus.hasFocus) _commitTyped();
    });
  }

  void _onTextChanged() {
    if (!mounted) return;
    final has = _ctrl.text.isNotEmpty;
    if (has != _hasText || _invalid) {
      setState(() {
        _hasText = has;
        _invalid = false;
      });
    }
  }

  @override
  void didUpdateWidget(covariant AppDateField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed = widget.value != oldWidget.value;
    if (changed) {
      final next = widget.value != null ? DateParseUtils.formatDmy(widget.value!) : '';
      if (_ctrl.text != next) {
        _ctrl.text = next;
        _ctrl.selection = TextSelection.collapsed(offset: next.length);
        _invalid = false;
      }
    }
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onTextChanged);
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commitTyped() {
    final raw = _ctrl.text.trim();
    if (raw.isEmpty) {
      if (widget.allowClear) {
        if (widget.value != null) widget.onChanged(null);
      } else if (widget.value != null) {
        _ctrl.text = DateParseUtils.formatDmy(widget.value!);
      }
      if (mounted && _invalid) setState(() => _invalid = false);
      return;
    }
    final parsed = DateParseUtils.parseFlexible(raw);
    if (parsed != null) {
      _ctrl.text = DateParseUtils.formatDmy(parsed);
      if (mounted && _invalid) setState(() => _invalid = false);
      if (widget.value == null || !DateParseUtils.isSameDay(parsed, widget.value!)) {
        widget.onChanged(parsed);
      }
    } else {
      if (widget.value != null) {
        _ctrl.text = DateParseUtils.formatDmy(widget.value!);
      }
      if (mounted) setState(() => _invalid = widget.value == null);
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
          preferLatestIfEmpty: widget.value == null,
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
      setState(() => _invalid = false);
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
                final trimmed = v.trim();
                if (trimmed.isEmpty) {
                  if (widget.allowClear) widget.onChanged(null);
                  return;
                }
                final hasFullYear = RegExp(r'^(\d{1,2})[-/\.](\d{1,2})[-/\.](\d{4})$').hasMatch(trimmed) ||
                    RegExp(r'^(\d{4})[-/\.](\d{1,2})[-/\.](\d{1,2})$').hasMatch(trimmed);
                if (hasFullYear) {
                  final p = DateParseUtils.parseFlexible(trimmed);
                  if (p != null && (widget.value == null || !DateParseUtils.isSameDay(p, widget.value!))) {
                    widget.onChanged(p);
                  }
                }
              },
              decoration: InputDecoration(
                labelText: widget.label.isEmpty ? null : widget.label,
                hintText: widget.hint,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(radius)),
                enabledBorder: _invalid
                    ? OutlineInputBorder(
                        borderRadius: BorderRadius.circular(radius),
                        borderSide: const BorderSide(color: AppTheme.dangerRed, width: 1.4),
                      )
                    : null,
                suffixIcon: widget.allowClear && _hasText
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 15),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                        tooltip: 'Clear Date',
                        onPressed: () {
                          _ctrl.clear();
                          setState(() => _invalid = false);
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
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
              minimumSize: const Size(34, 34),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius)),
            ),
            child: const Icon(Icons.calendar_month_rounded, size: 17),
          ),
        ),
      ],
    );
  }
}

