import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/currencies.dart';
import '../core/dates.dart';
import '../core/money.dart';
import '../data/models.dart';
import '../state/actions.dart';
import '../state/providers.dart';

final demoDataProvider = Provider<DemoData>(DemoData.new);

/// Fills an empty app with three months of believable sample data so every
/// screen can be explored before real data exists.
class DemoData {
  DemoData(this.ref);

  final Ref ref;

  /// Marks on this device that what it holds is made up.
  static const marker = 'sample';

  Future<void> load() async {
    await ref.read(dbProvider).putDocument(marker, const {});
    final base = ref.read(settingsProvider).baseCurrency;
    final fx = ref.read(fxProvider);
    final scale = currencyOf(base).scale;
    final random = Random(7);
    final now = DateTime.now();

    // Amounts are written in US dollars and converted, so they look sensible
    // in any base currency.
    int money(double usd) {
      final v = fx.convert((usd * 100).round(), 'USD', base);
      final step = scale >= 100 ? scale ~/ 10 : 1;
      return (v / step).round() * step;
    }

    final cash = Account(
      id: newId(),
      name: 'Cash',
      type: AccountType.cash,
      currency: base,
      openingBalance: money(480),
      color: 0xFF22C55E,
      icon: 'cash',
    );
    final bank = Account(
      id: newId(),
      name: 'Everyday account',
      type: AccountType.bank,
      currency: base,
      openingBalance: money(2400),
      color: 0xFF3B82F6,
      icon: 'bank',
      order: 1,
    );
    final card = Account(
      id: newId(),
      name: 'Credit card',
      type: AccountType.card,
      currency: base,
      color: 0xFF8B5CF6,
      icon: 'card',
      creditLimit: money(3000),
      order: 2,
    );
    final savings = Account(
      id: newId(),
      name: 'Savings',
      type: AccountType.savings,
      currency: base,
      openingBalance: money(5200),
      color: 0xFF14B8A6,
      icon: 'savings',
      order: 3,
    );
    await ref.read(accountsProvider.notifier).upsertAll([cash, bank, card, savings]);
    await ref.read(settingsProvider.notifier).change((s) => s.copyWith(defaultAccountId: bank.id));

    final txns = <Txn>[];
    void add(
      DateTime date,
      TxType type,
      double usd,
      Account account,
      String? category,
      String payee, {
      List<String> tags = const [],
      Account? to,
    }) {
      if (date.isAfter(now)) return;
      final amount = money(usd);
      txns.add(
        Txn(
          id: newId(),
          type: type,
          amount: amount,
          currency: base,
          accountId: account.id,
          accountAmount: amount,
          toAccountId: to?.id,
          toAmount: to == null ? null : amount,
          categoryId: category,
          date: date,
          payee: payee,
          tags: tags,
          createdAt: date,
        ),
      );
    }

    const daily = [
      // The same price every time, so the add screen has purchases to offer again.
      ('cat_food_coffee', 'Corner Cafe', 4.5, 4.5),
      ('cat_food_restaurants', 'Noodle House', 9.0, 24.0),
      ('cat_groceries', 'Fresh Market', 18.0, 65.0),
      ('cat_transport_taxi', 'Ride share', 5.0, 16.0),
      ('cat_transport_public', 'Metro card', 2.75, 2.75),
      ('cat_food_delivery', 'Food delivery', 11.0, 26.0),
      ('cat_shopping_clothes', 'Urban Outfit', 25.0, 90.0),
      ('cat_entertainment', 'Cinema', 9.0, 22.0),
      ('cat_health_pharmacy', 'Pharmacy', 6.0, 28.0),
      ('cat_transport_fuel', 'Fuel station', 28.0, 52.0),
      ('cat_personal', 'Barber', 12.0, 30.0),
      ('cat_shopping_electronics', 'Tech Store', 30.0, 160.0),
    ];
    // Everyday things come up far more often than big purchases.
    const weights = [9, 8, 6, 5, 6, 4, 2, 2, 1, 2, 1, 1];
    final totalWeight = weights.reduce((a, b) => a + b);

    for (var back = 92; back >= 0; back--) {
      final day = DateTime(now.year, now.month, now.day - back);
      final count = random.nextInt(4);
      for (var k = 0; k < count; k++) {
        var pick = random.nextInt(totalWeight);
        var index = 0;
        while (pick >= weights[index]) {
          pick -= weights[index];
          index++;
        }
        final (category, payee, low, high) = daily[index];
        final usd = low + random.nextDouble() * (high - low);
        final account = switch (random.nextInt(5)) {
          0 => cash,
          1 || 2 => card,
          _ => bank,
        };
        add(
          DateTime(day.year, day.month, day.day, 8 + random.nextInt(13), random.nextInt(60)),
          TxType.expense,
          usd,
          account,
          category,
          payee,
          tags: day.weekday >= 6 && index == 1 ? const ['weekend'] : const [],
        );
      }
    }

    for (var m = 3; m >= 0; m--) {
      final first = DateTime(now.year, now.month - m, 1);
      add(DateTime(first.year, first.month, 1, 9), TxType.income, 3400, bank, 'cat_salary', 'Salary');
      add(DateTime(first.year, first.month, 2, 10), TxType.expense, 950, bank, 'cat_home_rent', 'Rent');
      add(DateTime(first.year, first.month, 5, 10), TxType.expense, 62, bank, 'cat_home_utilities', 'Electricity');
      add(DateTime(first.year, first.month, 8, 10), TxType.expense, 35, card, 'cat_home_internet', 'Fiber internet');
      add(DateTime(first.year, first.month, 12, 10), TxType.expense, 13, card, 'cat_bills', 'Streaming');
      add(DateTime(first.year, first.month, 15, 10), TxType.expense, 29, card, 'cat_health_fitness', 'Gym');
      add(DateTime(first.year, first.month, 3, 12), TxType.transfer, 300, bank, null, 'To savings', to: savings);
      add(DateTime(first.year, first.month, 20, 12), TxType.transfer, 420, bank, null, 'Card payment', to: card);
      if (m.isEven) {
        add(DateTime(first.year, first.month, 18, 15), TxType.income, 260, bank, 'cat_freelance', 'Design project');
      }
    }
    await ref.read(transactionsProvider.notifier).upsertAll(txns);

    Txn template(double usd, Account account, String category, String payee) {
      final amount = money(usd);
      return Txn(
        id: newId(),
        type: TxType.expense,
        amount: amount,
        currency: base,
        accountId: account.id,
        accountAmount: amount,
        categoryId: category,
        date: now,
        payee: payee,
        createdAt: now,
      );
    }

    DateTime nextOn(int day) {
      final thisMonth = DateTime(now.year, now.month, day, 10);
      return thisMonth.isAfter(now) ? thisMonth : DateTime(now.year, now.month + 1, day, 10);
    }

    await ref.read(recurringProvider.notifier).upsertAll([
      for (final (usd, account, category, payee, day) in [
        (950.0, bank, 'cat_home_rent', 'Rent', 2),
        (13.0, card, 'cat_bills', 'Streaming', 12),
        (29.0, card, 'cat_health_fitness', 'Gym', 15),
        (35.0, card, 'cat_home_internet', 'Fiber internet', 8),
      ])
        Recurring(
          id: newId(),
          template: template(usd, account, category, payee),
          frequency: Frequency.monthly,
          startDate: nextOn(day),
          nextDate: nextOn(day),
          remindDaysBefore: payee == 'Rent' ? 1 : null,
        ),
    ]);

    final monthStart = DateTime(now.year, now.month, 1);
    await ref.read(budgetsProvider.notifier).upsertAll([
      Budget(
        id: newId(),
        name: 'Food & Drink',
        amount: money(450),
        currency: base,
        period: BudgetPeriod.monthly,
        categoryIds: const ['cat_food'],
        startDate: monthStart,
      ),
      Budget(
        id: newId(),
        name: 'Shopping',
        amount: money(250),
        currency: base,
        period: BudgetPeriod.monthly,
        categoryIds: const ['cat_shopping'],
        startDate: monthStart,
        rollover: true,
      ),
      Budget(
        id: newId(),
        name: 'All spending',
        amount: money(2600),
        currency: base,
        period: BudgetPeriod.monthly,
        startDate: monthStart,
      ),
    ]);

    await ref.read(goalsProvider.notifier).upsertAll([
      Goal(
        id: newId(),
        name: 'Trip to Japan',
        target: money(3000),
        currency: base,
        contributions: [
          for (var m = 3; m >= 1; m--) Contribution(date: DateTime(now.year, now.month - m, 6), amount: money(350)),
        ],
        deadline: addMonths(today(), 7),
        color: 0xFF0EA5E9,
        icon: 'flight',
        createdAt: DateTime(now.year, now.month - 3, 1),
      ),
      Goal(
        id: newId(),
        name: 'Emergency fund',
        target: money(6000),
        currency: base,
        contributions: [Contribution(date: DateTime(now.year, now.month - 2, 10), amount: money(2400))],
        color: 0xFF10B981,
        icon: 'insurance',
        createdAt: DateTime(now.year, now.month - 3, 1),
      ),
    ]);

    // Friends, a trip group and a shared flat.
    final actions = ref.read(actionsProvider);
    final me = ref.read(meProvider).id;
    final friends = [
      for (final (name, color) in const [
        ('Alex Tan', 0xFFF97316),
        ('Priya Nair', 0xFFEC4899),
        ('Sam Lee', 0xFF3B82F6),
        ('Maya Chen', 0xFF8B5CF6),
      ])
        Person(id: newId(), name: name, color: color),
    ];
    await ref.read(peopleProvider.notifier).upsertAll(friends);
    final [alex, priya, sam, maya] = friends;

    final trip = Group(
      id: newId(),
      name: 'Bali trip',
      type: GroupType.trip,
      memberIds: [me, alex.id, priya.id, sam.id],
      currency: base,
      color: 0xFF0EA5E9,
      note: 'Villa check-in is at 2 pm. Scooter rental is on Alex.',
      createdAt: now.subtract(const Duration(days: 30)),
    );
    final flat = Group(
      id: newId(),
      name: 'Flat 12B',
      type: GroupType.home,
      memberIds: [me, maya.id, sam.id],
      currency: base,
      color: 0xFF8B5CF6,
      createdAt: now.subtract(const Duration(days: 80)),
    );
    await ref.read(groupsProvider.notifier).upsertAll([trip, flat]);

    Future<void> bill(
      String description,
      double usd,
      String payer,
      List<String> people,
      int daysAgo,
      String category, {
      String? groupId,
      List<num>? weights,
    }) async {
      final amount = money(usd);
      final owed = weights == null ? splitEvenly(amount, people.length) : splitByWeights(amount, weights);
      await actions.saveSharedExpense(
        SharedExpense(
          id: newId(),
          groupId: groupId,
          description: description,
          amount: amount,
          currency: base,
          date: now.subtract(Duration(days: daysAgo, hours: 3)),
          categoryId: category,
          method: weights == null ? SplitMethod.equal : SplitMethod.shares,
          shares: [
            for (final (i, p) in people.indexed)
              Share(
                personId: p,
                paid: p == payer ? amount : 0,
                owed: owed[i],
                weight: weights == null ? 1 : weights[i].toDouble(),
              ),
          ],
          myAccountId: card.id,
          createdAt: now.subtract(Duration(days: daysAgo)),
        ),
        isNew: true,
      );
    }

    final tripPeople = [me, alex.id, priya.id, sam.id];
    await bill('Beach villa', 640, me, tripPeople, 21, 'cat_travel', groupId: trip.id);
    await bill('Seafood dinner', 96, alex.id, tripPeople, 20, 'cat_food_restaurants', groupId: trip.id);
    await bill('Scooter rental', 48, alex.id, tripPeople, 19, 'cat_transport', groupId: trip.id);
    await bill('Snorkeling tour', 140, priya.id, tripPeople, 18, 'cat_entertainment', groupId: trip.id);
    await bill('Airport transfer', 36, sam.id, tripPeople, 17, 'cat_transport_taxi', groupId: trip.id);

    final flatPeople = [me, maya.id, sam.id];
    await bill('Electricity', 84, maya.id, flatPeople, 9, 'cat_home_utilities', groupId: flat.id, weights: [2, 2, 1]);
    await bill('Groceries run', 72, me, flatPeople, 6, 'cat_groceries', groupId: flat.id);
    await bill('Cleaning supplies', 27, sam.id, flatPeople, 3, 'cat_home', groupId: flat.id);

    await bill('Concert tickets', 120, me, [me, priya.id], 12, 'cat_entertainment');
    await bill('Lunch', 31, maya.id, [me, maya.id], 2, 'cat_food_restaurants');

    await actions.settleUp(
      from: sam.id,
      to: me,
      amount: money(60),
      currency: base,
      groupId: trip.id,
      date: now.subtract(const Duration(days: 10)),
      myAccountId: bank.id,
      note: 'Bank transfer',
    );
  }
}
