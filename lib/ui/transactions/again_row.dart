import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../logic/quick.dart';
import '../../state/actions.dart';
import '../../state/providers.dart';
import '../app_keys.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import '../widgets/private.dart';
import 'category_grid.dart';
import 'speak.dart';
import 'txn_form.dart';

/// Something recorded often: tapping it records it again.
class AgainChip extends ConsumerWidget {
  const AgainChip(this.txn, {super.key, required this.onTap, this.showAmount = true});

  final Txn txn;
  final bool showAmount;

  /// Called with where on the screen it was tapped.
  final ValueChanged<Offset> onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = ref.watch(categoryMapProvider);
    final category = categories[txn.categoryId];
    final sign = txn.type == TxType.income ? '+' : '';
    return ActionChip(
      avatar: Icon(
        category == null ? Icons.replay_rounded : iconFor(category.icon),
        size: 18,
        color: category == null ? null : Color(category.color),
      ),
      label: Text(
        [repeatName(txn, categories), if (showAmount) '$sign${formatMoney(txn.amount, txn.currency)}'].join(' '),
      ),
      tooltip: 'Add this again',
      onPressed: () => onTap(centerOf(context)),
    );
  }
}

/// On Home: the short ways to add income and to
/// add by speaking, then what is usually recorded around
/// now, one tap each.
class AgainRow extends ConsumerStatefulWidget {
  const AgainRow({super.key});

  @override
  ConsumerState<AgainRow> createState() => _AgainRowState();
}

class _AgainRowState extends ConsumerState<AgainRow> {
  DateTime? _last;

  Future<void> _add(Txn source) async {
    // The chips can change places once one is used, so a double tap must not
    // add another.
    final now = DateTime.now();
    if (_last != null && now.difference(_last!) < const Duration(milliseconds: 1500)) return;
    _last = now;
    final actions = ref.read(actionsProvider);
    final txn = await actions.repeatTxn(source);
    if (!mounted) return;
    tapFeedback(ref);
    toast(savedMessage(ref, txn), actionLabel: 'Undo', onAction: () => actions.deleteTxn(txn));
  }

  @override
  Widget build(BuildContext context) {
    final repeats = ref.watch(repeatSuggestionsProvider);
    final hidden = ref.watch(settingsProvider.select((s) => s.hideAmounts));
    final dots = PrivateArea.maybeOf(context)?.dots ?? false;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: SizedBox(
        height: 48,
        child: ListView(
          scrollDirection: Axis.horizontal,
          // On a phone the row runs to the edge of the screen, not of the cards.
          clipBehavior: hasTwoPanes(context) ? Clip.hardEdge : Clip.none,
          children: [
            // These come first, so they never move.
            Center(
              child: ActionChip(
                avatar: Icon(Icons.add_rounded, size: 18, color: context.colors.income),
                label: const Text('Income'),
                tooltip: 'Add income',
                onPressed: () => openTxnForm(context, type: TxType.income),
              ),
            ),
            if (ref.watch(speechAvailableProvider).value ?? false)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Center(
                  child: ActionChip(
                    avatar: const Icon(Icons.mic_rounded, size: 18),
                    label: const Text('Say it'),
                    tooltip: 'Add by speaking',
                    onPressed: () => addBySpeaking(context, ref),
                  ),
                ),
              ),
            for (final t in repeats)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Center(
                  child: AgainChip(t, showAmount: !hidden && !(dots && t.type == TxType.income), onTap: (_) => _add(t)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
