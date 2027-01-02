import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../state/actions.dart';
import '../../state/providers.dart';
import '../app_keys.dart';
import '../theme.dart';
import '../transactions/txn_form.dart';
import '../transactions/txn_tile.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import '../widgets/private.dart';

/// Shows [txn], which was read from a picture and is saved already. Nothing has
/// to be done here: a note can be added, and what was misread put right.
Future<void> showSavedScan(BuildContext context, WidgetRef ref, Txn txn, String message) async {
  final actions = ref.read(actionsProvider);
  final root = Navigator.of(context, rootNavigator: true).context;
  var note = '';
  final next = await openSheet<_Next>(context, (_) => _SavedScan(txn, message, (text) => note = text));
  // However the sheet was closed, a note that was typed counts.
  final noted = txn.copyWith(note: note.trim());
  if (next == _Next.undo) {
    await actions.deleteTxn(txn);
    return toast('Removed');
  }
  if (noted.note.isNotEmpty) await actions.saveTxn(noted);
  if (next == _Next.edit && root.mounted) await openTxnForm(root, existing: noted);
}

enum _Next { undo, edit }

class _SavedScan extends ConsumerWidget {
  const _SavedScan(this.txn, this.message, this.onNote);

  final Txn txn;
  final String message;
  final ValueChanged<String> onNote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = TxnLook(txn, ref.watch(categoryMapProvider), ref.watch(accountMapProvider));
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              look.badge(context, size: 52),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(look.title, style: context.text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(
                      '${friendlyDay(txn.date)} · ${look.category?.name ?? 'No category'}',
                      style: context.text.bodyMedium?.copyWith(color: context.scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              MoneyText(txn.amount, txn.currency, style: context.text.headlineSmall),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(Icons.check_circle_rounded, size: 20, color: context.colors.income),
              const SizedBox(width: 8),
              Expanded(child: Text(message, style: context.text.bodyMedium)),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            onChanged: onNote,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'Add a note (optional)', prefixIcon: Icon(Icons.notes_rounded)),
            onSubmitted: (_) => Navigator.pop(context),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(onPressed: () => Navigator.pop(context, _Next.undo), child: const Text('Undo')),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(onPressed: () => Navigator.pop(context, _Next.edit), child: const Text('Edit')),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
              ),
            ],
          ),
        ],
      ),
    ).private(PrivateScreen.entries);
  }
}
