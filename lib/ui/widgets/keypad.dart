import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// The expression typed on the amount keypad, such as `12.50+3×2`.
class CalcController extends ChangeNotifier {
  CalcController({this.decimals = 2, String initial = ''}) : _expr = initial;

  /// Decimal places allowed for the currency being typed.
  int decimals;
  String _expr;

  static const operators = '+-×÷';

  String get expression => _expr;

  bool get isEmpty => _expr.isEmpty;

  bool get hasOperator => _expr.split('').skip(1).any(operators.contains);

  String get _operand {
    var i = _expr.length;
    while (i > 0 && !operators.contains(_expr[i - 1])) {
      i--;
    }
    return _expr.substring(i);
  }

  void setText(String text) {
    _expr = text;
    notifyListeners();
  }

  void clear() => setText('');

  /// Handles one key: a digit, `.`, an operator, `back` or `=`.
  void press(String key) {
    if (key == 'back') {
      if (_expr.isNotEmpty) _expr = _expr.substring(0, _expr.length - 1);
    } else if (key == '=') {
      final v = value;
      _expr = v == null ? '' : _format(v);
    } else if (operators.contains(key)) {
      if (_expr.isEmpty) return;
      if (operators.contains(_expr[_expr.length - 1])) {
        _expr = _expr.substring(0, _expr.length - 1);
      }
      _expr += key;
    } else if (key == '.') {
      if (decimals == 0) return;
      final op = _operand;
      if (op.contains('.')) return;
      _expr += op.isEmpty ? '0.' : '.';
    } else if (RegExp(r'^\d$').hasMatch(key)) {
      final op = _operand;
      final dot = op.indexOf('.');
      if (dot >= 0 && op.length - dot - 1 >= decimals) return;
      if (op.replaceAll('.', '').length >= 12) return;
      if (op == '0') {
        _expr = _expr.substring(0, _expr.length - 1);
      }
      _expr += key;
    } else {
      return;
    }
    notifyListeners();
  }

  String _format(double v) {
    final s = v.toStringAsFixed(decimals);
    return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
  }

  /// The result of the expression, or null when nothing was typed.
  double? get value {
    var e = _expr;
    while (e.isNotEmpty && (operators.contains(e[e.length - 1]) || e.endsWith('.'))) {
      e = e.substring(0, e.length - 1);
    }
    if (e.isEmpty) return null;
    final numbers = <double>[];
    final ops = <String>[];
    var current = '';
    for (final ch in e.split('')) {
      if (operators.contains(ch) && current.isNotEmpty) {
        numbers.add(double.tryParse(current) ?? 0);
        ops.add(ch);
        current = '';
      } else {
        current += ch;
      }
    }
    numbers.add(double.tryParse(current) ?? 0);

    // Multiply and divide first.
    for (var i = 0; i < ops.length;) {
      if (ops[i] == '×' || ops[i] == '÷') {
        final b = numbers.removeAt(i + 1);
        final a = numbers[i];
        numbers[i] = ops[i] == '×' ? a * b : (b == 0 ? 0 : a / b);
        ops.removeAt(i);
      } else {
        i++;
      }
    }
    var result = numbers.first;
    for (var i = 0; i < ops.length; i++) {
      result = ops[i] == '+' ? result + numbers[i + 1] : result - numbers[i + 1];
    }
    return result < 0 ? 0 : result;
  }
}

/// A number pad for typing amounts quickly with one thumb, laid out like a
/// phone's. With [operators] it gains a column of calculator keys. A hardware
/// keyboard works too, operators included.
class AmountKeypad extends StatelessWidget {
  const AmountKeypad({
    super.key,
    required this.controller,
    this.onSubmit,
    this.haptics = true,
    this.operators = false,
    this.keyHeight,
  });

  final CalcController controller;
  final VoidCallback? onSubmit;
  final bool haptics;
  final bool operators;

  /// How tall each key is. By default that depends on the screen.
  final double? keyHeight;

  static const _keys = [
    ['1', '2', '3', '÷'],
    ['4', '5', '6', '×'],
    ['7', '8', '9', '-'],
    ['.', '0', 'back', '+'],
  ];

  void _press(String key) {
    if (haptics) HapticFeedback.selectionClick();
    controller.press(key);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.backspace) {
      controller.press('back');
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      onSubmit?.call();
      return KeyEventResult.handled;
    }
    final ch = event.character;
    if (ch == null) return KeyEventResult.ignored;
    const map = {'*': '×', 'x': '×', '/': '÷', ',': '.'};
    final mapped = map[ch] ?? ch;
    if (RegExp(r'^[\d.+\-×÷=]$').hasMatch(mapped)) {
      controller.press(mapped);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.scheme;
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final row in _keys)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Row(
                children: [
                  for (final key in operators ? row : row.take(3))
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: _Key(
                          label: key,
                          // On a short phone the keys give up some height for the categories.
                          height: keyHeight ?? (MediaQuery.sizeOf(context).height < 700 ? 46 : 54),
                          background: CalcController.operators.contains(key)
                              ? scheme.surfaceContainerHigh
                              : Colors.transparent,
                          foreground: scheme.onSurface,
                          onTap: () => _press(key),
                          onLongPress: key == 'back' ? controller.clear : null,
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({
    required this.label,
    required this.height,
    required this.background,
    required this.foreground,
    required this.onTap,
    this.onLongPress,
  });

  final String label;
  final double height;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => Material(
    color: background,
    borderRadius: BorderRadius.circular(18),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: SizedBox(
        height: height,
        child: Center(
          child: label == 'back'
              ? Icon(Icons.backspace_outlined, color: foreground, size: 22)
              : Text(
                  label == '-' ? '−' : label,
                  style: context.text.headlineMedium?.copyWith(color: foreground, fontWeight: FontWeight.w500),
                ),
        ),
      ),
    ),
  );
}
