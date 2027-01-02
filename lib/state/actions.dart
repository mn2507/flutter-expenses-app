import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import '../core/catalog.dart';
import '../core/currencies.dart';
import '../core/dates.dart';
import '../core/money.dart';
import '../data/db.dart';
import '../data/models.dart';
import '../logic/details.dart';
import '../logic/habits.dart';
import '../logic/ledger.dart';
import '../logic/planning.dart';
import '../logic/quick.dart';
import '../logic/receipt_parser.dart' show paymentHint;
import '../logic/split.dart';
import 'providers.dart';

/// Operations that touch more than one collection.
class AppActions {
  AppActions(this.ref);

  final Ref ref;

  Collection<Txn> get _txns => ref.read(transactionsProvider.notifier);
  Collection<SharedExpense> get _shared => ref.read(sharedExpensesProvider.notifier);

  // -------------------------------------------------------------------------
  // Transactions, accounts and categories
  // -------------------------------------------------------------------------

  Future<void> saveTxn(Txn t) async {
    await _txns.upsert(t);
    final s = ref.read(settingsProvider);
    if (s.recentCurrencies.firstOrNull != t.currency) {
      await ref.read(settingsProvider.notifier).touchCurrency(t.currency);
    }
  }

  /// Records several transactions at once.
  Future<void> addTxns(List<Txn> txns) => _txns.upsertAll(txns);

  /// Records [source] again as of now: same amount, account, category, payee
  /// and tags, without its note, photos or line items.
  Future<Txn> repeatTxn(Txn source) async {
    final now = DateTime.now();
    final again = Txn(
      id: newId(),
      type: source.type,
      amount: source.amount,
      currency: source.currency,
      accountId: source.accountId,
      accountAmount: source.accountAmount,
      categoryId: source.categoryId,
      date: now,
      payee: source.payee,
      tags: source.tags,
      createdAt: now,
    );
    await saveTxn(again);
    return again;
  }

  Future<void> deleteTxn(Txn t) async {
    await _txns.remove(t.id);
    for (final id in t.attachmentIds) {
      await ref.read(dbProvider).deleteFile(id);
    }
  }

  Future<void> deleteTxns(Iterable<Txn> txns) async {
    final ids = {for (final t in txns) t.id};
    final files = [for (final t in txns) ...t.attachmentIds];
    await _txns.removeWhere((t) => ids.contains(t.id));
    for (final id in files) {
      await ref.read(dbProvider).deleteFile(id);
    }
  }

  /// Creates the account a new user starts with. Its id depends only on the
  /// currency, so starting on two devices still gives one account.
  Future<void> createFirstAccount() async {
    final settings = ref.read(settingsProvider);
    final account = Account(
      id: 'main_${settings.baseCurrency}',
      name: 'My money',
      type: AccountType.wallet,
      currency: settings.baseCurrency,
      openingBalance: 0,
      color: appPalette[10].toARGB32(),
      icon: AccountType.wallet.icon,
    );
    await ref.read(accountsProvider.notifier).upsert(account);
    await ref.read(settingsProvider.notifier).change((s) => s.copyWith(defaultAccountId: account.id));
  }

  /// Deletes an account together with its transactions.
  Future<void> deleteAccount(Account a) async {
    await _txns.removeWhere((t) => t.accountId == a.id || t.toAccountId == a.id);
    await ref
        .read(recurringProvider.notifier)
        .removeWhere((r) => r.template.accountId == a.id || r.template.toAccountId == a.id);
    await ref.read(accountsProvider.notifier).remove(a.id);
    if (ref.read(settingsProvider).defaultAccountId == a.id) {
      final next = ref.read(activeAccountsProvider).firstOrNull;
      await ref
          .read(settingsProvider.notifier)
          .change((s) => AppSettings.fromJson({...s.toJson(), 'defaultAccountId': next?.id}));
    }
  }

  /// Deletes a category and its subcategories. Their transactions stay and
  /// become uncategorized.
  Future<void> deleteCategory(Category c) async {
    final ids = {
      c.id,
      for (final s in ref.read(categoriesProvider))
        if (s.parentId == c.id) s.id,
    };
    final affected = [
      for (final t in ref.read(transactionsProvider))
        if (ids.contains(t.categoryId)) Txn.fromJson({...t.toJson(), 'categoryId': null}),
    ];
    await _txns.upsertAll(affected);
    await ref.read(categoriesProvider.notifier).removeWhere((x) => ids.contains(x.id));
  }

  Future<String> saveAttachment(Uint8List bytes) async {
    final id = newId();
    await ref.read(dbProvider).writeFile(id, bytes);
    return id;
  }

  // -------------------------------------------------------------------------
  // Widgets
  // -------------------------------------------------------------------------

  /// What stands before and after the number, such as "RM" or " €".
  Json _money(String code) {
    final around = formatMoney(0, code).split(formatMoney(0, code, symbol: false));
    return {'decimals': currencyOf(code).decimals, 'prefix': around.first, 'suffix': around.last};
  }

  Json _look(Category? c) => {
    'icon': (c == null ? Icons.pie_chart_rounded : iconFor(c.icon)).codePoint,
    'color': c?.color ?? appPalette.last.toARGB32(),
  };

  /// Everything the number pad on a widget needs to work without the app: the
  /// currency, categories and usual purchases, and what was spent so far
  /// ([today] and [month] in the base currency). Read by QuickPad.kt.
  Json quickPad({required DateTime now, required int today, required int month, required DateTime monthEnd}) {
    final fx = ref.read(fxProvider);
    final settings = ref.read(settingsProvider);
    final accounts = ref.read(accountMapProvider);
    final categories = ref.read(categoryMapProvider);
    final account = defaultAccount();
    final currency = account?.currency ?? fx.base;
    final recent = ref.read(sortedTxnsProvider).take(recentForCategories);

    // Paying off a card kept as an account is a transfer, which the pad can't make.
    final hasCard = ref.read(activeAccountsProvider).any((a) => a.type == AccountType.card);
    final offered = [
      for (final c in categories.values)
        if (!hasCard || c.id != cardPaymentCategory) c,
    ];
    Json tile(Category c) => {
      'id': c.id,
      'name': c.name.split(' & ').first,
      'icon': iconFor(c.icon).codePoint,
      'color': c.color,
    };
    List<Json> top(CategoryKind kind) => [
      for (final c in categoriesByUse(offered, kind, recent).take(padCategories))
        {
          ...tile(c),
          'subs': [for (final s in suboptions(offered, c).take(padCategories)) tile(s)],
          'items': itemChoices(c, offered, settings.hideOutside ? const [] : recent).take(padItems).toList(),
          // For when the phone is locked: nothing that was recorded before.
          'builtInItems': itemChoices(c, offered, const []).take(padItems).toList(),
        },
    ];

    List<Json> repeats(Provider<List<Txn>> offered) => [
      for (final t in ref.read(offered).take(widgetUsuals))
        {
          ..._look(categories[t.categoryId]),
          'source': t.id,
          'type': t.type.name,
          'name': repeatName(t, categories, hidden: settings.hideOutside),
          'show': settings.hideOutside ? '' : (t.type == TxType.income ? '+' : '') + formatMoney(t.amount, t.currency),
          'amount': t.amount,
          'currency': t.currency,
          'accountId': t.accountId,
          'accountAmount': t.accountAmount,
          'categoryId': t.categoryId,
          'payee': t.payee,
          'tags': t.tags,
          'base': fx.txnBase(t, accounts),
        },
    ];

    return {
      'currency': currency,
      'accountId': account?.id,
      'money': _money(currency),
      'base': _money(fx.base),
      'toBase': fx.convert(1000000, currency, fx.base) / 1000000,
      'hide': settings.hideOutside,
      'privateEntries': settings.privateScreens.contains(PrivateScreen.entries),
      'privateIncome':
          settings.privateScreens.contains(PrivateScreen.entries) ||
          settings.privateScreens.contains(PrivateScreen.income),
      'day': dayKey(now),
      'today': settings.hideOutside ? 0 : today,
      'month': settings.hideOutside ? 0 : month,
      'monthEnd': dayKey(monthEnd),
      'expense': top(CategoryKind.expense),
      'income': top(CategoryKind.income),
      'moreIcon': Icons.apps_rounded.codePoint,
      'repeats': repeats(widgetRepeatsProvider),
      'incomeRepeats': repeats(incomeRepeatsProvider),
    };
  }

  /// What the other Android widgets show: spending by day for the last week,
  /// the fullest [budgets], and what is due next. Read by DailyWidgets.kt.
  /// Nothing while amounts are hidden outside the app.
  Json widgetFigures({required DateTime now, required List<BudgetStatus> budgets}) {
    if (ref.read(settingsProvider).hideOutside) return const {};
    final fx = ref.read(fxProvider);
    final accounts = ref.read(accountMapProvider);
    final categories = ref.read(categoryMapProvider);
    DateTime ago(int days) => DateTime(now.year, now.month, now.day - days);
    final week = [
      for (final t in ref.read(transactionsProvider))
        if (!t.date.isBefore(ago(6))) t,
    ];
    final due = [
      for (final r in ref.read(recurringProvider))
        if (r.active && r.template.type != TxType.transfer && r.nextDate.isBefore(ago(-32))) r,
    ]..sort((a, b) => a.nextDate.compareTo(b.nextDate));
    return {
      'days': {
        for (var i = 0; i < 7; i++)
          dayKey(ago(i)): totalsFor(week, DateRange(ago(i), ago(i - 1)), fx, accounts).expense,
      },
      'budgets': [
        for (final s in budgets.sortedBy((s) => -s.ratio).take(widgetLines))
          {
            ..._look(categories[s.budget.categoryIds.firstOrNull]),
            'name': s.budget.name,
            'spent': s.spent,
            'limit': s.limit,
            'money': _money(s.budget.currency),
            'rate': fx.convert(1000000, fx.base, s.budget.currency) / 1000000,
            'end': dayKey(s.range.end),
            // Subcategories count too. Empty means everything does.
            'covers': [
              for (final c in categories.values)
                if (s.budget.categoryIds.contains(c.id) || s.budget.categoryIds.contains(c.parentId)) c.id,
            ],
          },
      ],
      'coming': [
        for (final r in due.take(widgetLines))
          {
            ..._look(categories[r.template.categoryId]),
            'name': r.template.title(categories[r.template.categoryId]?.name ?? 'Payment'),
            'show': formatMoney(r.template.amount, r.template.currency),
            'day': dayKey(r.nextDate),
            'income': r.template.type == TxType.income,
          },
      ],
    };
  }

  /// What MoneyAlerts.kt needs to read amounts in notifications and to show them.
  Json alertConfig() {
    final settings = ref.read(settingsProvider);
    final fx = ref.read(fxProvider);
    final currency = defaultAccount()?.currency ?? fx.base;
    Json unit(Currency c) {
      final around = formatMoney(0, c.code).split(formatMoney(0, c.code, symbol: false));
      return {'symbol': c.symbol, 'decimals': c.decimals, 'prefix': around.first, 'suffix': around.last};
    }

    return {
      'currency': currency,
      'toBase': fx.convert(1000000, currency, fx.base) / 1000000,
      'hide': settings.hideOutside,
      'units': {for (final c in allCurrencies) c.code: unit(c)},
    };
  }

  /// Puts an entry read from a notification in the category its shop usually
  /// has, or the one its name suggests.
  Txn _sorted(Txn t) {
    if (t.categoryId != null || t.payee.isEmpty) return t;
    final shop = knownShop(ref.read(transactionsProvider), t.payee, t.type);
    final id =
        ref.read(categoryMapProvider)[shop?.categoryId]?.id ??
        categoryNamed(
          ref.read(categoriesProvider),
          paymentHint(t.payee, t.type == TxType.income),
          t.type == TxType.income ? CategoryKind.income : CategoryKind.expense,
        )?.id;
    return id == null ? t : t.copyWith(categoryId: id, payee: shop?.payee);
  }

  /// Saves what was said, when nothing about it is in doubt.
  Future<Txn> saveFound(Found found, Account account) async {
    final now = DateTime.now();
    final currency = found.currency ?? account.currency;
    final txn = Txn(
      id: newId(),
      type: found.type,
      amount: found.amount!,
      currency: currency,
      accountId: account.id,
      accountAmount: ref.read(fxProvider).convert(found.amount!, currency, account.currency),
      categoryId: found.categoryId,
      date: found.date ?? now,
      payee: found.payee,
      items: found.items,
      createdAt: now,
    );
    await saveTxn(txn);
    return txn;
  }

  /// [found] with the category its shop usually has.
  Found completed(Found found) {
    final now = DateTime.now();
    final t = _sorted(
      Txn(
        id: '',
        type: found.type,
        amount: found.amount ?? 0,
        currency: found.currency ?? '',
        accountId: '',
        accountAmount: 0,
        payee: found.payee,
        date: now,
        createdAt: now,
      ),
    );
    return Found(
      type: found.type,
      amount: found.amount,
      currency: found.currency,
      payee: t.payee,
      categoryId: t.categoryId,
    );
  }

  /// Records what was added on a widget while the app was closed, and removes
  /// what was undone there. Entries that are already here are left alone, so
  /// bringing in the same ones twice changes nothing.
  Future<void> importWidgetEntries(List<Json> entries) async {
    final undone = {
      for (final e in entries)
        if (e['op'] == 'undo') e['id'],
    };
    final fallback = defaultAccount();
    if (fallback != null) {
      final known = {for (final t in ref.read(transactionsProvider)) t.id};
      await _txns.upsertAll([
        for (final e in entries)
          if (e['op'] == 'add' && !undone.contains(e['id']) && !known.contains(e['id']))
            _sorted(
              txnFromWidget(
                e,
                accounts: ref.read(accountMapProvider),
                categories: ref.read(categoryMapProvider),
                fallback: fallback,
                fx: ref.read(fxProvider),
              ),
            ),
      ]);
    }
    await _txns.removeWhere((t) => undone.contains(t.id));
  }

  /// The account a new entry goes on.
  Account? defaultAccount() =>
      ref.read(accountMapProvider)[ref.read(settingsProvider).defaultAccountId] ??
      ref.read(activeAccountsProvider).firstOrNull;

  // -------------------------------------------------------------------------
  // Recurring
  // -------------------------------------------------------------------------

  /// The id says which occurrence it is, so two devices that both record it
  /// end up with one transaction.
  String _occurrenceId(Recurring r, DateTime date) => '${r.id}@${dayKey(date)}';

  bool _isRecorded(Recurring r, DateTime date) =>
      ref.read(dbProvider).wasStored(Stores.transactions, _occurrenceId(r, date));

  Txn _instantiate(Recurring r, DateTime date) => Txn.fromJson({
    ...r.template.toJson(),
    'id': _occurrenceId(r, date),
    'date': iso(date),
    'recurringId': r.id,
    'createdAt': iso(DateTime.now()),
  });

  Future<void> _moveOn(Recurring r, DateTime from) async {
    final next = occurrenceAfter(r, from);
    await ref
        .read(recurringProvider.notifier)
        .upsert(next == null ? r.copyWith(active: false) : r.copyWith(nextDate: next));
  }

  /// Records the next occurrence of [r] now.
  Future<void> postOccurrence(Recurring r) async {
    if (!_isRecorded(r, r.nextDate)) await saveTxn(_instantiate(r, r.nextDate));
    await _moveOn(r, r.nextDate);
  }

  /// Skips the next occurrence of [r] without recording anything.
  Future<void> skipOccurrence(Recurring r) => _moveOn(r, r.nextDate);

  /// Records every automatic recurring transaction that has fallen due.
  /// Returns how many transactions were created.
  Future<int> processRecurring({DateTime? now}) async {
    var created = 0;
    final at = now ?? DateTime.now();
    for (final r in [...ref.read(recurringProvider)]) {
      if (!r.active || !r.autoPost) continue;
      final due = dueDates(r, at);
      if (due.isEmpty) continue;
      final missing = [
        for (final d in due)
          if (!_isRecorded(r, d)) _instantiate(r, d),
      ];
      await _txns.upsertAll(missing);
      created += missing.length;
      await _moveOn(r, due.last);
    }
    return created;
  }

  // -------------------------------------------------------------------------
  // Shared bills
  // -------------------------------------------------------------------------

  Future<void> _log(
    ActivityKind kind,
    String title, {
    String detail = '',
    String? expenseId,
    String? groupId,
    String? personId,
  }) => ref
      .read(activityProvider.notifier)
      .upsert(
        Activity(
          id: newId(),
          at: DateTime.now(),
          kind: kind,
          title: title,
          detail: detail,
          expenseId: expenseId,
          groupId: groupId,
          personId: personId,
        ),
      );

  String _name(String personId) {
    final p = ref.read(personMapProvider)[personId];
    return p == null ? 'Someone' : (p.isMe ? 'You' : p.firstName);
  }

  /// Keeps my own accounts in step with a shared bill.
  Future<void> _mirror(SharedExpense e) async {
    final account = ref.read(accountMapProvider)[e.myAccountId];
    final wanted = account == null
        ? const <Txn>[]
        : mirrorTxns(e, ref.read(meProvider).id, account, ref.read(fxProvider), nameOf: _name);
    final keep = {for (final t in wanted) t.id};
    await _txns.removeWhere((t) => t.sharedExpenseId == e.id && !keep.contains(t.id));
    await _txns.upsertAll(wanted);
  }

  Future<void> saveSharedExpense(SharedExpense e, {required bool isNew}) async {
    final saved = isNew ? e : e.copyWith(updatedAt: DateTime.now());
    await _shared.upsert(saved);
    await _mirror(saved);
    final group = ref.read(groupMapProvider)[e.groupId];
    final where = group == null ? '' : ' in ${group.name}';
    final amount = formatMoney(e.amount, e.currency);
    if (e.isPayment) {
      final payer = e.shares.where((s) => s.paid > 0).map((s) => _name(s.personId)).join(', ');
      final payee = e.shares.where((s) => s.owed > 0).map((s) => _name(s.personId)).join(', ');
      await _log(
        ActivityKind.payment,
        '$payer paid ${payee == 'You' ? 'you' : payee} $amount$where',
        expenseId: e.id,
        groupId: e.groupId,
      );
    } else {
      await _log(
        isNew ? ActivityKind.expenseAdded : ActivityKind.expenseEdited,
        isNew ? 'Added "${e.description}"$where' : 'Updated "${e.description}"$where',
        detail: amount,
        expenseId: e.id,
        groupId: e.groupId,
      );
    }
  }

  /// Records a cost I paid for that I share equally with [friendIds].
  Future<SharedExpense> splitEqually({
    required String description,
    required int amount,
    required String currency,
    required DateTime date,
    required Set<String> friendIds,
    String? groupId,
    String? categoryId,
    String? accountId,
    String note = '',
    List<String> attachmentIds = const [],
  }) async {
    final me = ref.read(meProvider).id;
    final people = [me, ...friendIds];
    final parts = splitEvenly(amount, people.length);
    final bill = SharedExpense(
      id: newId(),
      groupId: groupId,
      description: description,
      amount: amount,
      currency: currency,
      date: date,
      categoryId: categoryId,
      shares: [for (final (i, id) in people.indexed) Share(personId: id, paid: id == me ? amount : 0, owed: parts[i])],
      note: note,
      attachmentIds: attachmentIds,
      myAccountId: accountId,
      createdAt: DateTime.now(),
    );
    await saveSharedExpense(bill, isNew: true);
    return bill;
  }

  Future<void> deleteSharedExpense(SharedExpense e) async {
    await _shared.remove(e.id);
    await _txns.removeWhere((t) => t.sharedExpenseId == e.id);
    for (final id in e.attachmentIds) {
      await ref.read(dbProvider).deleteFile(id);
    }
    await _log(
      ActivityKind.expenseDeleted,
      e.isPayment ? 'Deleted a payment' : 'Deleted "${e.description}"',
      detail: formatMoney(e.amount, e.currency),
      groupId: e.groupId,
    );
  }

  Future<void> addComment(SharedExpense e, String text) async {
    final me = ref.read(meProvider);
    final updated = e.copyWith(
      comments: [
        ...e.comments,
        Comment(personId: me.id, text: text, at: DateTime.now()),
      ],
    );
    await _shared.upsert(updated);
    await _log(
      ActivityKind.comment,
      'You commented on "${e.description}"',
      detail: text,
      expenseId: e.id,
      groupId: e.groupId,
    );
  }

  /// Records [from] paying [to] back.
  Future<void> settleUp({
    required String from,
    required String to,
    required int amount,
    required String currency,
    String? groupId,
    DateTime? date,
    String? myAccountId,
    String note = '',
  }) => saveSharedExpense(
    SharedExpense(
      id: newId(),
      groupId: groupId,
      description: 'Payment',
      amount: amount,
      currency: currency,
      date: date ?? DateTime.now(),
      shares: [
        Share(personId: from, paid: amount),
        Share(personId: to, owed: amount),
      ],
      isPayment: true,
      note: note,
      myAccountId: myAccountId,
      createdAt: DateTime.now(),
    ),
    isNew: true,
  );

  Future<void> saveGroup(Group g, {required bool isNew}) async {
    await ref.read(groupsProvider.notifier).upsert(g);
    await _log(
      isNew ? ActivityKind.groupCreated : ActivityKind.groupEdited,
      isNew ? 'Created the group "${g.name}"' : 'Updated the group "${g.name}"',
      groupId: g.id,
    );
  }

  /// Deletes a group and all of its bills.
  Future<void> deleteGroup(Group g) async {
    final bills = [
      for (final e in ref.read(sharedExpensesProvider))
        if (e.groupId == g.id) e,
    ];
    final ids = {for (final e in bills) e.id};
    await _shared.removeWhere((e) => ids.contains(e.id));
    await _txns.removeWhere((t) => ids.contains(t.sharedExpenseId));
    await ref.read(groupsProvider.notifier).remove(g.id);
    await _log(ActivityKind.groupDeleted, 'Deleted the group "${g.name}"');
  }

  Future<void> savePerson(Person p, {required bool isNew}) async {
    await ref.read(peopleProvider.notifier).upsert(p);
    if (isNew) await _log(ActivityKind.friendAdded, 'Added ${p.name} as a friend', personId: p.id);
  }

  /// Whether [p] still appears on a bill or in a group and so cannot be
  /// removed without losing history.
  bool personInUse(Person p) =>
      ref.read(sharedExpensesProvider).any((e) => e.involves(p.id)) ||
      ref.read(groupsProvider).any((g) => g.memberIds.contains(p.id));

  Future<void> deletePerson(Person p) => ref.read(peopleProvider.notifier).remove(p.id);

  // -------------------------------------------------------------------------
  // Goals
  // -------------------------------------------------------------------------

  Future<void> contribute(Goal g, int amount, {String note = ''}) => ref
      .read(goalsProvider.notifier)
      .upsert(g.withContributions([...g.contributions, Contribution(date: today(), amount: amount, note: note)]));
}

final actionsProvider = Provider<AppActions>(AppActions.new);
