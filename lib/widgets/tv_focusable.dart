import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';

/// Pembungkus interaktif bergaya flat modern TiviMate untuk semua elemen UI Android TV.
/// Mendukung navigasi D-Pad, OK/Select, Long-Press OK, dan auto-scroll ke viewport.
class TvFocusable extends StatefulWidget {
  final Widget Function(BuildContext context, bool isFocused) builder;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final VoidCallback? onFocus;
  final KeyEventResult Function(FocusNode node, KeyEvent event)? onKeyEvent;
  final FocusNode? focusNode;
  final bool autofocus;
  final BorderRadius borderRadius;
  final double focusScale;
  final Color focusBorderColor;
  final Color? unfocusedBorderColor;
  final double borderWidth;
  final bool showGlow;
  final EdgeInsetsGeometry? margin;
  final bool ensureVisibleOnFocus;

  const TvFocusable({
    super.key,
    required this.builder,
    this.onPressed,
    this.onLongPress,
    this.onFocus,
    this.onKeyEvent,
    this.focusNode,
    this.autofocus = false,
    this.borderRadius = const BorderRadius.all(Radius.circular(7)),
    this.focusScale = 1.0,
    this.focusBorderColor = AppTheme.focusBorder,
    this.unfocusedBorderColor,
    this.borderWidth = 2.0,
    this.showGlow = false,
    this.margin,
    this.ensureVisibleOnFocus = true,
  });

  @override
  State<TvFocusable> createState() => _TvFocusableState();
}

class _TvFocusableState extends State<TvFocusable> {
  FocusNode? _internalFocusNode;
  bool _isFocused = false;
  DateTime? _okKeyDownAt;
  bool _longPressTriggered = false;

  FocusNode get _effectiveFocusNode {
    if (widget.focusNode != null) return widget.focusNode!;
    return _internalFocusNode ??= FocusNode();
  }

  @override
  void dispose() {
    _internalFocusNode?.dispose();
    super.dispose();
  }

  void _handleFocusChange(bool hasFocus) {
    if (_isFocused != hasFocus) {
      setState(() => _isFocused = hasFocus);
    }
    if (!hasFocus) {
      _okKeyDownAt = null;
      _longPressTriggered = false;
    } else {
      widget.onFocus?.call();
      if (widget.ensureVisibleOnFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          Scrollable.ensureVisible(
            context,
            alignment: 0.45,
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutCubic,
          );
        });
      }
    }
  }

  bool _isActivateKey(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.gameButtonA;
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (widget.onKeyEvent != null) {
      final customResult = widget.onKeyEvent!(node, event);
      if (customResult == KeyEventResult.handled) {
        return KeyEventResult.handled;
      }
    }

    if (widget.onLongPress != null && _isActivateKey(event.logicalKey)) {
      if (event is KeyDownEvent) {
        _okKeyDownAt = DateTime.now();
        _longPressTriggered = false;
        return KeyEventResult.handled;
      }
      if (event is KeyRepeatEvent) {
        final downAt = _okKeyDownAt;
        if (!_longPressTriggered &&
            downAt != null &&
            DateTime.now().difference(downAt).inMilliseconds >= 450) {
          _longPressTriggered = true;
          widget.onLongPress?.call();
        }
        return KeyEventResult.handled;
      }
      if (event is KeyUpEvent) {
        final wasLong = _longPressTriggered;
        _okKeyDownAt = null;
        _longPressTriggered = false;
        if (!wasLong) {
          widget.onPressed?.call();
        }
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final borderColor = _isFocused
        ? widget.focusBorderColor
        : (widget.unfocusedBorderColor ?? Colors.transparent);

    final focusWidget = Focus(
      focusNode: _effectiveFocusNode,
      autofocus: widget.autofocus,
      onFocusChange: _handleFocusChange,
      onKeyEvent: _handleKeyEvent,
      child: MouseRegion(
        cursor: widget.onPressed != null
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        child: GestureDetector(
          onTap: () {
            _effectiveFocusNode.requestFocus();
            widget.onPressed?.call();
          },
          onLongPress: widget.onLongPress != null
              ? () {
                  _effectiveFocusNode.requestFocus();
                  widget.onLongPress?.call();
                }
              : null,
          child: Container(
            margin: widget.margin,
            child: AnimatedScale(
              scale: _isFocused ? widget.focusScale : 1.0,
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOutCubic,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  borderRadius: widget.borderRadius,
                  border: Border.all(
                    color: borderColor,
                    width: _isFocused ? widget.borderWidth : 1.0,
                  ),
                  boxShadow: (_isFocused && widget.showGlow)
                      ? [
                          BoxShadow(
                            color: widget.focusBorderColor.withAlpha(65),
                            blurRadius: 10,
                          ),
                        ]
                      : null,
                ),
                child: ClipRRect(
                  borderRadius: widget.borderRadius,
                  child: widget.builder(context, _isFocused),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    if (widget.onLongPress != null) {
      return focusWidget;
    }

    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.gameButtonA): ActivateIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (intent) {
              widget.onPressed?.call();
              return null;
            },
          ),
        },
        child: focusWidget,
      ),
    );
  }
}
