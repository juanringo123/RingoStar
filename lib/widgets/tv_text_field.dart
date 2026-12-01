import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';

/// Input teks yang dioptimalkan untuk Remote Android TV:
/// - Navigasi D-Pad Up/Down antar input tanpa terjebak di dalam keyboard.
/// - Tekan OK/Select untuk mengaktifkan keyboard virtual TV dan mengetik.
/// - Tekan Back/Escape untuk keluar dari mode ketik kembali ke fokus tombol luar.
class TvTextField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String hint;
  final IconData icon;
  final bool obscureText;
  final TextInputType keyboardType;
  final TextInputAction textInputAction;
  final FocusNode? outerFocusNode;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;

  const TvTextField({
    super.key,
    required this.controller,
    required this.label,
    required this.hint,
    required this.icon,
    this.obscureText = false,
    this.keyboardType = TextInputType.text,
    this.textInputAction = TextInputAction.next,
    this.outerFocusNode,
    this.autofocus = false,
    this.onSubmitted,
  });

  @override
  State<TvTextField> createState() => _TvTextFieldState();
}

class _TvTextFieldState extends State<TvTextField> {
  FocusNode? _ownedOuterNode;
  final FocusNode _inputNode = FocusNode();
  bool _outerFocused = false;
  bool _editing = false;
  bool _obscured = true;

  FocusNode get _outerNode {
    if (widget.outerFocusNode != null) return widget.outerFocusNode!;
    return _ownedOuterNode ??= FocusNode();
  }

  @override
  void initState() {
    super.initState();
    _obscured = widget.obscureText;
    _inputNode.addListener(_onInputFocusChanged);
  }

  void _onInputFocusChanged() {
    if (!_inputNode.hasFocus && _editing && mounted) {
      setState(() => _editing = false);
    }
  }

  @override
  void dispose() {
    _inputNode.removeListener(_onInputFocusChanged);
    _inputNode.dispose();
    _ownedOuterNode?.dispose();
    super.dispose();
  }

  void _startEditing() {
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _inputNode.requestFocus();
      }
    });
  }

  void _stopEditing({bool moveNext = false}) {
    setState(() => _editing = false);
    _outerNode.requestFocus();
    if (moveNext) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          FocusScope.of(context).focusInDirection(TraversalDirection.down);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isHighlighted = _outerFocused || _editing;

    return Focus(
      focusNode: _outerNode,
      autofocus: widget.autofocus,
      onFocusChange: (hasFocus) {
        setState(() => _outerFocused = hasFocus);
        if (hasFocus) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.4,
            duration: const Duration(milliseconds: 160),
          );
        }
      },
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.select ||
            key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter ||
            key == LogicalKeyboardKey.gameButtonA) {
          if (!_editing) {
            _startEditing();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: _startEditing,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: isHighlighted
                ? AppTheme.surfaceElevated
                : AppTheme.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _editing
                  ? AppTheme.accentCyan
                  : (_outerFocused
                      ? AppTheme.focusBorder
                      : AppTheme.borderSubtle),
              width: isHighlighted ? 2.2 : 1.2,
            ),
            boxShadow: _outerFocused
                ? [
                    BoxShadow(
                      color: AppTheme.focusBorder.withAlpha(70),
                      blurRadius: 14,
                    ),
                  ]
                : null,
          ),
          child: Row(
            children: [
              Icon(
                widget.icon,
                color: isHighlighted
                    ? AppTheme.accentGoldBright
                    : AppTheme.textSecondary,
                size: 22,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Text(
                          widget.label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: isHighlighted
                                ? AppTheme.accentGoldBright
                                : AppTheme.textSecondary,
                          ),
                        ),
                        const Spacer(),
                        if (_outerFocused && !_editing)
                          Text(
                            'Tekan OK untuk ketik',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppTheme.accentCyan.withAlpha(220),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Focus(
                      canRequestFocus: false,
                      onKeyEvent: (_, event) {
                        if (event is KeyDownEvent &&
                            (event.logicalKey == LogicalKeyboardKey.escape ||
                                event.logicalKey == LogicalKeyboardKey.goBack)) {
                          _stopEditing();
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: TextField(
                        controller: widget.controller,
                        focusNode: _inputNode,
                        readOnly: !_editing,
                        obscureText: widget.obscureText && _obscured,
                        keyboardType: widget.keyboardType,
                        textInputAction: widget.textInputAction,
                        style: const TextStyle(
                          fontSize: 16,
                          color: AppTheme.textPrimary,
                          fontWeight: FontWeight.w500,
                        ),
                        cursorColor: AppTheme.accentGoldBright,
                        decoration: InputDecoration(
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(vertical: 4),
                          border: InputBorder.none,
                          hintText: widget.hint,
                          hintStyle: const TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 15,
                          ),
                        ),
                        onSubmitted: (val) {
                          widget.onSubmitted?.call(val);
                          _stopEditing(
                            moveNext:
                                widget.textInputAction == TextInputAction.next,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.obscureText)
                ExcludeFocus(
                  child: IconButton(
                    onPressed: () => setState(() => _obscured = !_obscured),
                    icon: Icon(
                      _obscured ? Icons.visibility_off : Icons.visibility,
                      color: AppTheme.textSecondary,
                      size: 20,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
