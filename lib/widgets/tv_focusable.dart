import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';

/// Pembungkus interaktif untuk semua elemen UI Android TV agar mendukung navigasi D-Pad,
/// tombol Select/Enter/OK remote TV, efek scale membesar, dan border menyala saat fokus.
class TvFocusable extends StatefulWidget {
  final Widget Function(BuildContext context, bool isFocused) builder;
  final VoidCallback? onPressed;
  final VoidCallback? onFocus;
  final FocusNode? focusNode;
  final bool autofocus;
  final BorderRadius borderRadius;
  final double focusScale;
  final Color focusBorderColor;
  final Color? unfocusedBorderColor;
  final double borderWidth;
  final EdgeInsetsGeometry? margin;
  final bool ensureVisibleOnFocus;

  const TvFocusable({
    super.key,
    required this.builder,
    this.onPressed,
    this.onFocus,
    this.focusNode,
    this.autofocus = false,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
    this.focusScale = 1.04,
    this.focusBorderColor = AppTheme.focusBorder,
    this.unfocusedBorderColor,
    this.borderWidth = 2.5,
    this.margin,
    this.ensureVisibleOnFocus = true,
  });

  @override
  State<TvFocusable> createState() => _TvFocusableState();
}

class _TvFocusableState extends State<TvFocusable> {
  FocusNode? _internalFocusNode;
  bool _isFocused = false;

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
    if (hasFocus) {
      widget.onFocus?.call();
      if (widget.ensureVisibleOnFocus) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          Scrollable.ensureVisible(
            context,
            alignment: 0.45,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final borderColor = _isFocused
        ? widget.focusBorderColor
        : (widget.unfocusedBorderColor ?? Colors.transparent);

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
        child: Focus(
          focusNode: _effectiveFocusNode,
          autofocus: widget.autofocus,
          onFocusChange: _handleFocusChange,
          child: MouseRegion(
            cursor: widget.onPressed != null
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            child: GestureDetector(
              onTap: () {
                _effectiveFocusNode.requestFocus();
                widget.onPressed?.call();
              },
              child: Container(
                margin: widget.margin,
                child: AnimatedScale(
                  scale: _isFocused ? widget.focusScale : 1.0,
                  duration: const Duration(milliseconds: 150),
                  curve: Curves.easeOutCubic,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      borderRadius: widget.borderRadius,
                      border: Border.all(
                        color: borderColor,
                        width: _isFocused ? widget.borderWidth : 1.0,
                      ),
                      boxShadow: _isFocused
                          ? [
                              BoxShadow(
                                color: widget.focusBorderColor.withAlpha(90),
                                blurRadius: 16,
                                spreadRadius: 1,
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
        ),
      ),
    );
  }
}
