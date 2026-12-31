import 'dart:convert';

import 'package:expense_tracker/data/models.dart';
import 'package:expense_tracker/state/actions.dart';
import 'package:expense_tracker/state/providers.dart';
import 'package:flutter_test/flutter_test.dart';

import 'backup_test.dart' show addAccount, freshApp;

void main() {
  test('with the app lock on, widgets are given no totals, and no amounts or names to show', () async {
    final app = await freshApp();
    await addAccount(app);
    final now = DateTime.now();
    for (var i = 0; i < 4; i++) {
      await app
          .read(actionsProvider)
          .saveTxn(
            Txn(
              id: 't$i',
              type: TxType.expense,
              amount: 98765,
              currency: 'USD',
              accountId: 'acc',
              accountAmount: 98765,
              categoryId: 'cat_food',
              payee: 'Clinic',
              date: now.subtract(Duration(days: i)),
              createdAt: now,
            ),
          );
    }
    Json pad() => app.read(actionsProvider).quickPad(now: now, today: 43210, month: 54321, monthEnd: now);
    expect(jsonEncode(pad()), contains('987.65'));

    await app.read(settingsProvider.notifier).change((s) => s.copyWith(lockEnabled: true));
    expect(pad()['hide'], isTrue);
    expect(jsonEncode(pad()), isNot(anyOf(contains('987.65'), contains('43210'), contains('54321'))));
    // The shop is only there to be recorded again, not to be shown.
    final repeats = (pad()['repeats']! as List).cast<Json>();
    expect(repeats.map((r) => r['name']), isNotEmpty);
    expect(repeats.map((r) => r['name']), isNot(contains('Clinic')));
  });
}
