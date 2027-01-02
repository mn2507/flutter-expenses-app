import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/currencies.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../app_keys.dart';
import '../theme.dart';
import '../sea/whale.dart';
import 'private.dart';
import 'rolling.dart';

const tabularFigures = [FontFeature.tabularFigures()];

/// Shown instead of amounts while privacy mode is on.
const hiddenAmount = '••••';

/// An amount of money. Respects privacy mode and can color itself by sign.
class MoneyText extends ConsumerWidget {
  const MoneyText(
    this.amount,
    this.currency, {
    super.key,
    this.style,
    this.sign = false,
    this.colorize = false,
    this.color,
    this.compact = false,
    this.animate = false,
    this.income = false,
    this.taps = false,
  });

  final int amount;
  final String currency;
  final TextStyle? style;

  /// Prefix positive amounts with "+".
  final bool sign;

  /// Green when positive, red when negative.
  final bool colorize;
  final Color? color;
  final bool compact;

  /// Count smoothly to new values.
  final bool animate;

  /// Money that came in, or a figure that gives it away. Shown as dots where
  /// income must not be in screenshots.
  final bool income;

  /// Whether a tap shows such [income], and hides it again.
  final bool taps;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(settingsProvider.select((s) => s.hideAmounts));
    final privacy = income ? PrivateArea.maybeOf(context) : null;
    final dots = privacy?.dots ?? false;
    final text = _text(context, hidden: hidden || dots);
    if (hidden || !taps || !(privacy?.taps ?? false)) return text;
    return Semantics(
      button: true,
      label: dots ? 'Show income' : 'Hide income',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          ref.read(incomeShownProvider.notifier).set(dots);
          if (dots) toast('Screenshots are blocked while income shows. Tap it again to hide it.');
        },
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: text),
      ),
    );
  }

  Widget _text(BuildContext context, {required bool hidden}) {
    final c =
        color ??
        (colorize
            ? (amount > 0
                  ? context.colors.income
                  : amount < 0
                  ? context.colors.expense
                  : null)
            : null);
    final textStyle = (style ?? DefaultTextStyle.of(context).style).copyWith(color: c, fontFeatures: tabularFigures);
    if (hidden) return Text(hiddenAmount, style: textStyle);
    if (!animate) {
      return Text(
        formatMoney(amount, currency, sign: sign, compact: compact),
        style: textStyle,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.fade,
      );
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(end: amount.toDouble()),
      duration: const Duration(milliseconds: 700),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) => Text(
        formatMoney(value.round(), currency, sign: sign, compact: compact),
        style: textStyle,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.fade,
      ),
    );
  }
}

/// The one large amount on a screen, with its currency symbol and decimals set
/// smaller so the whole number stands out. Its digits roll to new values.
class BigMoney extends ConsumerStatefulWidget {
  const BigMoney(this.amount, this.currency, {super.key, this.size = 52, this.color});

  final int amount;
  final String currency;
  final double size;
  final Color? color;

  @override
  ConsumerState<BigMoney> createState() => _BigMoneyState();
}

class _BigMoneyState extends ConsumerState<BigMoney> {
  bool _up = true;

  @override
  void didUpdateWidget(BigMoney old) {
    super.didUpdateWidget(old);
    if (widget.amount != old.amount) _up = widget.amount > old.amount;
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final style = context.text.displayMedium!.copyWith(fontSize: size, height: 1.1, color: widget.color);
    if (ref.watch(settingsProvider.select((s) => s.hideAmounts))) return Text(hiddenAmount, style: style);
    final decimals = currencyOf(widget.currency).decimals;
    final small = style.copyWith(
      fontSize: size * 0.54,
      letterSpacing: 0,
      color: (widget.color ?? context.scheme.onSurface).withValues(alpha: 0.62),
    );
    final text = formatMoney(widget.amount, widget.currency);
    final first = text.indexOf(RegExp(r'\d'));
    final last = text.lastIndexOf(RegExp(r'\d')) + 1;
    final whole = decimals == 0 ? last : last - decimals - 1;
    final before = text.substring(0, first);
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: RollingNumber([
        (before.length > 1 ? '$before ' : before, small),
        (text.substring(first, whole), style),
        (text.substring(whole), small),
      ], up: _up),
    );
  }
}

/// A small button for one option of an entry, such as its account or date.
/// Its label says what is chosen now, and shortens when squeezed.
class OptionPill extends StatelessWidget {
  const OptionPill({
    super.key,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.iconColor,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final Color? iconColor;

  /// Tinted, because the choice differs from what most entries use.
  final bool active;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: active ? context.scheme.primaryContainer : context.scheme.surfaceContainerLow,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 18,
                color: active ? context.scheme.onPrimaryContainer : iconColor ?? context.scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.labelLarge),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A few choices side by side with a thumb that slides to the chosen one.
class SlideTabs<T> extends StatelessWidget {
  const SlideTabs({super.key, required this.values, required this.selected, required this.onChanged});

  final Map<T, String> values;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final index = values.keys.toList().indexOf(selected);
    return Container(
      height: 42,
      padding: const EdgeInsets.all(4),
      decoration: ShapeDecoration(color: context.scheme.surfaceContainerHigh, shape: const StadiumBorder()),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment(values.length < 2 ? 0 : index * 2 / (values.length - 1) - 1, 0),
            child: FractionallySizedBox(
              widthFactor: 1 / values.length,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: ShapeDecoration(color: context.scheme.primary, shape: const StadiumBorder()),
              ),
            ),
          ),
          Row(
            children: [
              for (final e in values.entries)
                Expanded(
                  child: Semantics(
                    selected: e.key == selected,
                    button: true,
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: () => onChanged(e.key),
                      child: Center(
                        child: AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 200),
                          style: context.text.labelLarge!.copyWith(
                            color: e.key == selected ? context.scheme.onPrimary : context.scheme.onSurfaceVariant,
                          ),
                          child: Text(e.value, maxLines: 1, softWrap: false),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A round colored badge with an icon, used for categories and accounts.
class IconBadge extends StatelessWidget {
  const IconBadge({super.key, required this.icon, required this.color, this.size = 44});

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Lighten on dark backgrounds and darken on light ones so the icon keeps
    // its hue but stays readable.
    final fg = dark ? Color.lerp(color, Colors.white, 0.35)! : Color.lerp(color, Colors.black, 0.15)!;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: dark ? 0.24 : 0.14),
        borderRadius: BorderRadius.circular(size * 0.34),
      ),
      child: Icon(icon, color: fg, size: size * 0.5),
    );
  }
}

class CategoryBadge extends StatelessWidget {
  const CategoryBadge(this.category, {super.key, this.size = 44});

  final Category? category;
  final double size;

  @override
  Widget build(BuildContext context) => IconBadge(
    icon: iconFor(category?.icon),
    color: category == null ? context.scheme.outline : Color(category!.color),
    size: size,
  );
}

class PersonAvatar extends StatelessWidget {
  const PersonAvatar(this.person, {super.key, this.size = 40});

  final Person? person;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = Color(person?.color ?? 0xFF64748B);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color, Color.lerp(color, Colors.black, 0.25)!],
        ),
      ),
      child: Text(
        person?.initials ?? '?',
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: size * 0.38, letterSpacing: 0),
      ),
    );
  }
}

/// Overlapping avatars for a list of people.
class AvatarStack extends StatelessWidget {
  const AvatarStack(this.people, {super.key, this.size = 28, this.max = 4});

  final List<Person> people;
  final double size;
  final int max;

  @override
  Widget build(BuildContext context) {
    final shown = people.take(max).toList();
    final extra = people.length - shown.length;
    final step = size * 0.7;
    final count = shown.length + (extra > 0 ? 1 : 0);
    if (count == 0) return const SizedBox.shrink();
    return SizedBox(
      width: step * (count - 1) + size,
      height: size,
      child: Stack(
        children: [
          for (final (i, p) in shown.indexed)
            Positioned(
              left: i * step,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: context.scheme.surfaceContainerLow, width: 2),
                ),
                position: DecorationPosition.foreground,
                child: PersonAvatar(p, size: size),
              ),
            ),
          if (extra > 0)
            Positioned(
              left: shown.length * step,
              child: Container(
                width: size,
                height: size,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, color: context.scheme.surfaceContainerHighest),
                child: Text('+$extra', style: context.text.labelSmall),
              ),
            ),
        ],
      ),
    );
  }
}

/// A rounded surface that groups related content.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.onTap,
    this.color,
    this.radius = 24,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final double radius;

  @override
  Widget build(BuildContext context) => Material(
    color: color ?? context.scheme.surfaceContainerLow,
    borderRadius: BorderRadius.circular(radius),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.action, this.onAction, this.padding});

  final String title;
  final String? action;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding ?? const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        Expanded(child: Text(title, style: context.text.titleMedium)),
        if (action != null)
          InkWell(
            onTap: onAction,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Text(action!, style: context.text.labelLarge?.copyWith(color: context.scheme.primary)),
            ),
          ),
      ],
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, this.icon, required this.title, this.message, this.actionLabel, this.onAction});

  /// Shown beside the whale. Null where a whale is already in view.
  final IconData? icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null)
            Porthole(icon!).animate().scale(begin: const Offset(0.7, 0.7), duration: 450.ms, curve: Curves.easeOutBack),
          const SizedBox(height: 20),
          Text(title, style: context.text.titleLarge, textAlign: TextAlign.center),
          if (message != null) ...[
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(
                message!,
                style: context.text.bodyMedium?.copyWith(color: context.scheme.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
            ),
          ],
          if (actionLabel != null) ...[
            const SizedBox(height: 20),
            FilledButton.icon(onPressed: onAction, icon: const Icon(Icons.add_rounded), label: Text(actionLabel!)),
          ],
        ],
      ),
    ),
  );
}

/// A rounded progress bar that animates to its value and turns red when the
/// value passes 1.
class MeterBar extends StatelessWidget {
  const MeterBar({super.key, required this.value, this.color, this.height = 10, this.warnAt});

  final double value;
  final Color? color;
  final double height;

  /// Fraction from which the bar turns amber.
  final double? warnAt;

  @override
  Widget build(BuildContext context) {
    final over = value > 1;
    final near = warnAt != null && value >= warnAt! && !over;
    final fill = over
        ? context.colors.expense
        : near
        ? const Color(0xFFF59E0B)
        : (color ?? context.scheme.primary);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.clamp(0, 1).toDouble()),
      duration: const Duration(milliseconds: 800),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: Stack(
          children: [
            Container(height: height, color: context.scheme.surfaceContainerHighest),
            FractionallySizedBox(
              widthFactor: v,
              child: Container(
                height: height,
                decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(height)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small rounded label.
class Pill extends StatelessWidget {
  const Pill(this.label, {super.key, this.color, this.icon});

  final String label;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.scheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(100)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 14, color: c), const SizedBox(width: 4)],
          Text(label, style: context.text.labelSmall?.copyWith(color: c)),
        ],
      ),
    );
  }
}

/// A tappable form row showing a label and the chosen value.
class FieldTile extends StatelessWidget {
  const FieldTile({
    super.key,
    required this.icon,
    required this.label,
    this.value,
    this.leading,
    this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String? value;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: context.scheme.surfaceContainerHigh,
    borderRadius: BorderRadius.circular(16),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            leading ?? Icon(icon, color: context.scheme.onSurfaceVariant),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: context.text.labelSmall?.copyWith(color: context.scheme.onSurfaceVariant)),
                  const SizedBox(height: 2),
                  Text(
                    value ?? 'Choose',
                    style: context.text.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: value == null ? context.scheme.onSurfaceVariant : null,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            trailing ?? Icon(Icons.chevron_right_rounded, color: context.scheme.onSurfaceVariant),
          ],
        ),
      ),
    ),
  );
}

/// Fades and slides a list item in, staggered by its [index].
extension Entrance on Widget {
  Widget entrance(int index) =>
      animate(delay: (30 * index.clamp(0, 12)).ms)
          .fadeIn(duration: 320.ms, curve: Curves.easeOut)
          .slideY(begin: 0.08, end: 0, duration: 320.ms, curve: Curves.easeOutCubic);
}

void tapFeedback(WidgetRef ref) {
  if (ref.read(settingsProvider).haptics) HapticFeedback.selectionClick();
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  String? message,
  String confirmLabel = 'Delete',
  bool destructive = true,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(backgroundColor: context.scheme.error, foregroundColor: context.scheme.onError)
              : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// Asks for one line of text. Returns null when cancelled.
Future<String?> promptText(
  BuildContext context, {
  required String title,
  String initial = '',
  String? hint,
  String confirmLabel = 'Save',
  TextInputType? keyboardType,
}) {
  return showDialog<String>(
    context: context,
    useRootNavigator: true,
    builder: (context) => _TextPrompt(title, initial, hint, confirmLabel, keyboardType),
  );
}

class _TextPrompt extends StatefulWidget {
  const _TextPrompt(this.title, this.initial, this.hint, this.confirmLabel, this.keyboardType);

  final String title;
  final String initial;
  final String? hint;
  final String confirmLabel;
  final TextInputType? keyboardType;

  @override
  State<_TextPrompt> createState() => _TextPromptState();
}

class _TextPromptState extends State<_TextPrompt> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      autofocus: true,
      keyboardType: widget.keyboardType,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(hintText: widget.hint),
      onSubmitted: (v) => Navigator.pop(context, v.trim()),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: () => Navigator.pop(context, _controller.text.trim()), child: Text(widget.confirmLabel)),
    ],
  );
}

/// Bottom padding that keeps the last list item clear of a page's floating
/// button and the system navigation area.
double bottomInset(BuildContext context) => MediaQuery.paddingOf(context).bottom + 96;

/// Color and label for a set of friend balances.
extension BalanceWords on int {
  String owedLabel({required String they}) => this > 0 ? '$they owes you' : (this < 0 ? 'you owe $they' : 'settled up');
}

/// Converts a palette color to the int stored in the database.
int argb(Color c) => c.toARGB32();

Color pickPaletteColor(int seed) => appPalette[seed.abs() % appPalette.length];
