import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/app_preferences.dart';
import '../theme/app_theme.dart';
import 'upper_case_formatter.dart';

/// Reusable keyboard-first autocomplete cell using [OverlayPortal].
/// - `ArrowDown` / `ArrowUp` ALWAYS navigates inside the suggestion popup when open.
/// - `Enter` / `NumpadEnter` selects the highlighted suggestion and moves to the next field.
/// - `Shift+Enter` / `ArrowLeft` (at start) moves to previous field.
/// - `Ctrl+ArrowUp/Down` or `PgUp/PgDn` moves between grid rows.
/// - `Escape` closes the suggestion popup.
class GridAutocompleteCell extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final AppPreferences prefs;
  final List<String> options;
  final String hintText;
  final double popupWidth;
  final bool uppercase;
  final bool openOnFocus;
  final InputDecoration? decoration;
  final VoidCallback onNextField;
  final VoidCallback onPrevField;
  final VoidCallback onNextRow;
  final VoidCallback onPrevRow;

  const GridAutocompleteCell({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.prefs,
    required this.options,
    required this.onNextField,
    required this.onPrevField,
    required this.onNextRow,
    required this.onPrevRow,
    this.hintText = '',
    this.popupWidth = 190,
    this.uppercase = true,
    this.openOnFocus = true,
    this.decoration,
  });

  @override
  State<GridAutocompleteCell> createState() => _GridAutocompleteCellState();
}

class _GridAutocompleteCellState extends State<GridAutocompleteCell> {
  final OverlayPortalController _overlay = OverlayPortalController();
  final LayerLink _link = LayerLink();
  final ScrollController _scroll = ScrollController();

  int _highlighted = 0;
  bool _userNavigated = false;
  late String _lastText = widget.controller.text;
  bool _dismissed = false;
  double _popupMaxHeight = 200.0;
  ScrollPosition? _parentScrollPos;

  List<String> get _matches {
    final q = widget.controller.text.trim().toLowerCase();
    if (q.isEmpty) return widget.options;
    return widget.options.where((o) => o.toLowerCase().contains(q)).toList();
  }

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_onFocusChange);
    widget.controller.addListener(_onTextChange);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextPos = Scrollable.maybeOf(context)?.position;
    if (nextPos != _parentScrollPos) {
      _parentScrollPos?.isScrollingNotifier.removeListener(_onParentScrollState);
      _parentScrollPos = nextPos;
      _parentScrollPos?.isScrollingNotifier.addListener(_onParentScrollState);
    }
  }

  void _onParentScrollState() {
    if (mounted && _overlay.isShowing && !(_parentScrollPos?.isScrollingNotifier.value ?? false)) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(covariant GridAutocompleteCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocusChange);
      widget.focusNode.addListener(_onFocusChange);
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChange);
      _lastText = widget.controller.text;
      widget.controller.addListener(_onTextChange);
    }
    if (!widget.enabled && _overlay.isShowing) {
      _overlay.hide();
    }
  }

  @override
  void dispose() {
    _parentScrollPos?.isScrollingNotifier.removeListener(_onParentScrollState);
    widget.focusNode.removeListener(_onFocusChange);
    widget.controller.removeListener(_onTextChange);
    _scroll.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (!mounted) return;
    if (widget.focusNode.hasFocus && widget.enabled) {
      _dismissed = false;
      _userNavigated = false;
      _highlighted = 0;
      _lastText = widget.controller.text;
      if (widget.controller.text.isNotEmpty) {
        widget.controller.selection = TextSelection(
          baseOffset: 0,
          extentOffset: widget.controller.text.length,
        );
      }
      if (widget.openOnFocus && _matches.isNotEmpty) _overlay.show();
    } else {
      if (_overlay.isShowing) _overlay.hide();
    }
  }

  void _onTextChange() {
    if (!mounted || !widget.focusNode.hasFocus || !widget.enabled) return;
    if (widget.controller.text == _lastText) return;
    _lastText = widget.controller.text;
    _dismissed = false;
    final list = _matches;
    if (list.isEmpty) {
      if (_overlay.isShowing) _overlay.hide();
    } else {
      setState(() {
        _highlighted = _highlighted.clamp(0, list.length - 1);
      });
      if (!_overlay.isShowing) _overlay.show();
    }
  }

  void _selectOption(String val) {
    final normalized = widget.uppercase ? val.toUpperCase() : val;
    widget.controller.text = normalized;
    widget.controller.selection = TextSelection.collapsed(offset: normalized.length);
    _dismissed = true;
    _userNavigated = false;
    if (_overlay.isShowing) _overlay.hide();
    widget.onNextField();
  }

  void _scrollToHighlighted() {
    if (!_scroll.hasClients) return;
    const itemHeight = 30.0;
    final viewH = _scroll.position.viewportDimension > 0 ? _scroll.position.viewportDimension : _popupMaxHeight;
    final targetOffset = _highlighted * itemHeight;
    if (targetOffset < _scroll.offset) {
      _scroll.jumpTo(targetOffset);
    } else if (targetOffset + itemHeight > _scroll.offset + viewH) {
      _scroll.jumpTo(targetOffset + itemHeight - viewH);
    }
  }

  KeyEventResult _onKeyEvent(FocusNode _, KeyEvent ev) {
    if (ev is! KeyDownEvent) return KeyEventResult.ignored;
    final ctrlOrMeta = HardwareKeyboard.instance.isControlPressed || HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;

    if (ev.logicalKey == LogicalKeyboardKey.pageDown ||
        (ctrlOrMeta && ev.logicalKey == LogicalKeyboardKey.arrowDown)) {
      if (_overlay.isShowing) _overlay.hide();
      widget.onNextRow();
      return KeyEventResult.handled;
    }
    if (ev.logicalKey == LogicalKeyboardKey.pageUp ||
        (ctrlOrMeta && ev.logicalKey == LogicalKeyboardKey.arrowUp)) {
      if (_overlay.isShowing) _overlay.hide();
      widget.onPrevRow();
      return KeyEventResult.handled;
    }
    if (ev.logicalKey == LogicalKeyboardKey.escape) {
      if (_overlay.isShowing) {
        _dismissed = true;
        _overlay.hide();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    final list = _matches;
    if (ev.logicalKey == LogicalKeyboardKey.arrowDown) {
      if (list.isNotEmpty && (_overlay.isShowing || (widget.openOnFocus && !_dismissed))) {
        if (!_overlay.isShowing) {
          _dismissed = false;
          _overlay.show();
          setState(() {
            _highlighted = 0;
            _userNavigated = true;
          });
        } else {
          setState(() {
            _highlighted = _userNavigated ? (_highlighted + 1) % list.length : 0;
            _userNavigated = true;
          });
          WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToHighlighted());
        }
        return KeyEventResult.handled;
      }
      widget.onNextRow();
      return KeyEventResult.handled;
    }

    if (ev.logicalKey == LogicalKeyboardKey.arrowUp) {
      if (list.isNotEmpty && (_overlay.isShowing || (widget.openOnFocus && !_dismissed))) {
        if (!_overlay.isShowing) _overlay.show();
        setState(() {
          _highlighted = _userNavigated ? (_highlighted - 1 + list.length) % list.length : list.length - 1;
          _userNavigated = true;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToHighlighted());
        return KeyEventResult.handled;
      }
      widget.onPrevRow();
      return KeyEventResult.handled;
    }

    if (ev.logicalKey == LogicalKeyboardKey.enter ||
        ev.logicalKey == LogicalKeyboardKey.numpadEnter) {
      if (ctrlOrMeta) return KeyEventResult.ignored;
      if (shift) {
        if (_overlay.isShowing) _overlay.hide();
        widget.onPrevField();
        return KeyEventResult.handled;
      }
      if (_overlay.isShowing && list.isNotEmpty && _userNavigated) {
        _selectOption(list[_highlighted.clamp(0, list.length - 1)]);
        return KeyEventResult.handled;
      }
      if (_overlay.isShowing) _overlay.hide();
      widget.onNextField();
      return KeyEventResult.handled;
    }

    if (ev.logicalKey == LogicalKeyboardKey.arrowLeft) {
      final sel = widget.controller.selection;
      if (widget.controller.text.isEmpty || (sel.isCollapsed && sel.baseOffset <= 0)) {
        if (_overlay.isShowing) _overlay.hide();
        widget.onPrevField();
        return KeyEventResult.handled;
      }
    }
    if (ev.logicalKey == LogicalKeyboardKey.arrowRight) {
      final sel = widget.controller.selection;
      if (widget.controller.text.isEmpty ||
          (sel.isCollapsed && sel.baseOffset >= widget.controller.text.length)) {
        if (_overlay.isShowing) _overlay.hide();
        widget.onNextField();
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.parseColor(widget.prefs.accentColorHex);
    final border = AppTheme.border(context, widget.prefs);
    final radius = BorderRadius.circular(widget.prefs.borderRadius);
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _overlay,
        overlayChildBuilder: (ctx) {
          final list = _matches;
          if (list.isEmpty) return const SizedBox.shrink();
          final safeHi = _highlighted.clamp(0, list.length - 1);

          final targetBox = context.findRenderObject() as RenderBox?;
          final overlayBox = Overlay.maybeOf(ctx)?.context.findRenderObject() as RenderBox?;
          final screenSize = overlayBox?.size ?? MediaQuery.sizeOf(ctx);
          double spaceBelow = 210.0;
          double spaceAbove = 0.0;
          double dx = 0.0;
          if (targetBox != null && targetBox.hasSize && targetBox.attached) {
            final topLeft = targetBox.localToGlobal(Offset.zero, ancestor: overlayBox);
            spaceBelow = (screenSize.height - (topLeft.dy + targetBox.size.height) - 8.0).clamp(0.0, screenSize.height);
            spaceAbove = (topLeft.dy - 8.0).clamp(0.0, screenSize.height);
            final overflowRight = (topLeft.dx + widget.popupWidth) - (screenSize.width - 8.0);
            if (overflowRight > 0) dx = -overflowRight;
          }
          final desiredHeight = (list.length * 30.0 + 4.0).clamp(34.0, 210.0);
          final openUpward = spaceBelow < desiredHeight && spaceAbove > spaceBelow;
          final availableSpace = openUpward ? spaceAbove : spaceBelow;
          final maxHeight = availableSpace < 72.0
              ? math.max(36.0, availableSpace)
              : math.min(210.0, availableSpace);
          _popupMaxHeight = maxHeight;

          return Positioned(
            width: widget.popupWidth,
            child: CompositedTransformFollower(
              link: _link,
              showWhenUnlinked: false,
              targetAnchor: openUpward ? Alignment.topLeft : Alignment.bottomLeft,
              followerAnchor: openUpward ? Alignment.bottomLeft : Alignment.topLeft,
              offset: Offset(dx, openUpward ? -4 : 4),
              child: TextFieldTapRegion(
                child: Material(
                  elevation: 8,
                  borderRadius: radius,
                  color: AppTheme.cardBg(ctx, widget.prefs),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(color: accent.withValues(alpha: 0.45)),
                    ),
                    constraints: BoxConstraints(maxHeight: maxHeight),
                    child: ListView.builder(
                      controller: _scroll,
                      padding: EdgeInsets.zero,
                      shrinkWrap: true,
                      itemExtent: 30,
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final opt = list[i];
                        final isHi = i == safeHi;
                        return InkWell(
                          canRequestFocus: false,
                          onTap: () => _selectOption(opt),
                          child: Container(
                            alignment: Alignment.centerLeft,
                            color: isHi ? accent.withValues(alpha: 0.22) : null,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Text(
                              widget.uppercase ? opt.toUpperCase() : opt,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: AppTheme.scaled(11.5, widget.prefs),
                                fontWeight: isHi ? FontWeight.bold : FontWeight.normal,
                                color: isHi ? accent : AppTheme.textPrimary(ctx, widget.prefs),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          );
        },
        child: Focus(
          onKeyEvent: _onKeyEvent,
          child: TextField(
            controller: widget.controller,
            focusNode: widget.focusNode,
            enabled: widget.enabled,
            inputFormatters: widget.uppercase ? const [UpperCaseTextFormatter()] : null,
            style: TextStyle(
              fontSize: AppTheme.scaled(11.5, widget.prefs),
              fontWeight: FontWeight.w500,
              color: AppTheme.textPrimary(context, widget.prefs),
            ),
            decoration: widget.decoration ??
                InputDecoration(
                  isDense: true,
                  filled: !widget.enabled,
                  fillColor: !widget.enabled
                      ? AppTheme.surfaceSubtle(context, widget.prefs).withValues(alpha: 0.45)
                      : null,
                  hintText: widget.hintText,
                  hintStyle: TextStyle(
                    fontSize: AppTheme.scaled(10.5, widget.prefs),
                    color: AppTheme.textSecondary(context, widget.prefs)
                        .withValues(alpha: widget.enabled ? 0.55 : 0.28),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: radius,
                    borderSide: BorderSide(color: border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: radius,
                    borderSide: BorderSide(color: accent, width: 1.6),
                  ),
                  disabledBorder: OutlineInputBorder(
                    borderRadius: radius,
                    borderSide: BorderSide(color: border.withValues(alpha: 0.30), width: 0.8),
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 5, vertical: 6),
                ),
          ),
        ),
      ),
    );
  }
}

