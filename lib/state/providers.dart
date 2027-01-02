import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/boot.dart';
import '../data/db.dart';
import '../data/models.dart';
import '../logic/ledger.dart';
import '../logic/quick.dart';
import '../logic/split.dart';
import '../services/problem_reports.dart';
import '../services/rates_service.dart';

/// The open database. Overridden in `main` once it has been opened.
final dbProvider = Provider<AppDb>((ref) => throw UnimplementedError('dbProvider is not set'));

/// Everything read from the database at startup.
final bootProvider = Provider<BootData>((ref) => throw UnimplementedError('bootProvider is not set'));

/// A list of records kept in memory and written through to the database.
///
/// The whole data set of a personal finance app is small, so screens read
/// these lists directly and derive what they show from them.
class Collection<T extends Entity> extends Notifier<List<T>> {
  Collection(this.store, this.fromJson);

  final String store;
  final T Function(Json) fromJson;

  @override
  List<T> build() => [for (final j in ref.watch(bootProvider).records[store] ?? const <Json>[]) fromJson(j)];

  AppDb get _db => ref.read(dbProvider);

  T? byId(String? id) {
    if (id == null) return null;
    for (final e in state) {
      if (e.id == id) return e;
    }
    return null;
  }

  Future<void> upsert(T item) async {
    final i = state.indexWhere((e) => e.id == item.id);
    state = i < 0 ? [...state, item] : ([...state]..[i] = item);
    await _db.put(store, item.id, item.toJson());
  }

  Future<void> upsertAll(Iterable<T> items) async {
    if (items.isEmpty) return;
    final incoming = {for (final i in items) i.id: i};
    final seen = <String>{};
    final next = <T>[];
    for (final e in state) {
      final replacement = incoming[e.id];
      if (replacement != null) seen.add(e.id);
      next.add(replacement ?? e);
    }
    for (final i in incoming.values) {
      if (!seen.contains(i.id)) next.add(i);
    }
    state = next;
    await _db.putAll(store, {for (final i in incoming.values) i.id: i.toJson()});
  }

  Future<void> remove(String id) async {
    state = [
      for (final e in state)
        if (e.id != id) e,
    ];
    await _db.delete(store, id);
  }

  Future<void> removeWhere(bool Function(T) test) async {
    final gone = [
      for (final e in state)
        if (test(e)) e.id,
    ];
    if (gone.isEmpty) return;
    state = [
      for (final e in state)
        if (!test(e)) e,
    ];
    await _db.deleteAll(store, gone);
  }

  /// Replaces everything, used when restoring a backup.
  Future<void> replaceAll(List<T> items) async {
    final old = [for (final e in state) e.id];
    state = items;
    await _db.replace(store, {for (final i in items) i.id: i.toJson()}, old: old);
  }

  /// Shows [records] that are being stored by the sync, not by this list.
  void showSynced(Map<String, Json?> records) {
    final incoming = {
      for (final e in records.entries)
        if (e.value != null) e.key: fromJson(e.value!),
    };
    state = [
      for (final e in state)
        if (!records.containsKey(e.id)) e else ?incoming.remove(e.id),
      ...incoming.values,
    ];
  }

  List<T> read(List<Json> records) => [for (final j in records) fromJson(j)];

  List<Json> get stored => [for (final e in state) e.toJson()];

  void showStored(List<Json> records) => state = read(records);
}

typedef CollectionProvider<T extends Entity> = NotifierProvider<Collection<T>, List<T>>;

final CollectionProvider<Account> accountsProvider = NotifierProvider(
  () => Collection(Stores.accounts, Account.fromJson),
);
final CollectionProvider<Category> categoriesProvider = NotifierProvider(
  () => Collection(Stores.categories, Category.fromJson),
);
final CollectionProvider<Txn> transactionsProvider = NotifierProvider(
  () => Collection(Stores.transactions, Txn.fromJson),
);
final CollectionProvider<Budget> budgetsProvider = NotifierProvider(() => Collection(Stores.budgets, Budget.fromJson));
final CollectionProvider<Recurring> recurringProvider = NotifierProvider(
  () => Collection(Stores.recurring, Recurring.fromJson),
);
final CollectionProvider<Goal> goalsProvider = NotifierProvider(() => Collection(Stores.goals, Goal.fromJson));
final CollectionProvider<Person> peopleProvider = NotifierProvider(() => Collection(Stores.people, Person.fromJson));
final CollectionProvider<Group> groupsProvider = NotifierProvider(() => Collection(Stores.groups, Group.fromJson));
final CollectionProvider<SharedExpense> sharedExpensesProvider = NotifierProvider(
  () => Collection(Stores.sharedExpenses, SharedExpense.fromJson),
);
final CollectionProvider<Activity> activityProvider = NotifierProvider(
  () => Collection(Stores.activity, Activity.fromJson),
);

/// Every list of records, by the name of its store.
final collectionsProvider = Provider<Map<String, Collection>>(
  (ref) => {
    Stores.accounts: ref.read(accountsProvider.notifier),
    Stores.categories: ref.read(categoriesProvider.notifier),
    Stores.transactions: ref.read(transactionsProvider.notifier),
    Stores.budgets: ref.read(budgetsProvider.notifier),
    Stores.recurring: ref.read(recurringProvider.notifier),
    Stores.goals: ref.read(goalsProvider.notifier),
    Stores.people: ref.read(peopleProvider.notifier),
    Stores.groups: ref.read(groupsProvider.notifier),
    Stores.sharedExpenses: ref.read(sharedExpensesProvider.notifier),
    Stores.activity: ref.read(activityProvider.notifier),
  },
);

// ---------------------------------------------------------------------------
// Settings and exchange rates
// ---------------------------------------------------------------------------

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() => ref.watch(bootProvider).settings;

  Future<void> change(AppSettings Function(AppSettings) edit) async {
    final before = state.toJson();
    state = edit(state);
    final after = state.toJson();
    const same = DeepCollectionEquality();
    await ref
        .read(dbProvider)
        .putDocument('settings', after, changed: AppSettings.shared.where((k) => !same.equals(before[k], after[k])));
  }

  /// Shows settings that are being stored by the sync, not by this notifier.
  void show(AppSettings settings) => state = settings;

  /// Remembers [code] at the front of the recently used currencies.
  Future<void> touchCurrency(String code) => change(
    (s) => s.copyWith(recentCurrencies: [code, ...s.recentCurrencies.where((c) => c != code)].take(6).toList()),
  );
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

/// Downloads the latest rates. Replaced with a fake in tests.
final ratesFetcherProvider = Provider<Future<Map<String, double>> Function()>((ref) => fetchLatestRates);

class RatesNotifier extends Notifier<Rates> {
  @override
  Rates build() => ref.watch(bootProvider).rates;

  Future<void> _save({bool manualChanged = false}) =>
      ref.read(dbProvider).putDocument('rates', state.toJson(), changed: [if (manualChanged) manualRates]);

  /// The name the user's own rates sync under, next to the shared settings.
  static const manualRates = 'manualRates';

  /// Shows rates that are being stored by the sync, not by this notifier.
  void show(Rates rates) => state = rates;

  /// Downloads fresh rates. Returns false when offline or the service fails;
  /// the rates already stored keep working.
  Future<bool> refresh() async {
    try {
      final live = await ref.read(ratesFetcherProvider)();
      if (live.isEmpty) return false;
      state = state.copyWith(live: live, fetchedAt: DateTime.now());
      await _save();
      return true;
    } catch (e, stack) {
      problemReports.report(e, stack, 'rates.refresh');
      return false;
    }
  }

  /// Refreshes when the stored rates are more than [maxAge] old.
  Future<void> refreshIfStale({Duration maxAge = const Duration(hours: 12)}) async {
    final at = state.fetchedAt;
    if (at == null || DateTime.now().difference(at) > maxAge) await refresh();
  }

  /// Sets (or with null, clears) the user's own rate for [code], quoted as
  /// units of [code] per one US dollar.
  Future<void> setManual(String code, double? rate) async {
    final manual = {...state.manual};
    if (rate == null) {
      manual.remove(code);
    } else {
      manual[code] = rate;
    }
    state = state.copyWith(manual: manual);
    await _save(manualChanged: true);
  }

  Future<void> replace(Rates rates) async {
    state = rates;
    await _save(manualChanged: true);
  }
}

final ratesProvider = NotifierProvider<RatesNotifier, Rates>(RatesNotifier.new);

final fxProvider = Provider<Fx>(
  (ref) => Fx(ref.watch(ratesProvider), ref.watch(settingsProvider.select((s) => s.baseCurrency))),
);

// ---------------------------------------------------------------------------
// Derived data
// ---------------------------------------------------------------------------

final accountMapProvider = Provider<Map<String, Account>>(
  (ref) => {for (final a in ref.watch(accountsProvider)) a.id: a},
);

final categoryMapProvider = Provider<Map<String, Category>>(
  (ref) => {for (final c in ref.watch(categoriesProvider)) c.id: c},
);

final personMapProvider = Provider<Map<String, Person>>((ref) => {for (final p in ref.watch(peopleProvider)) p.id: p});

final groupMapProvider = Provider<Map<String, Group>>((ref) => {for (final g in ref.watch(groupsProvider)) g.id: g});

/// Accounts that are in use, in the user's order.
final activeAccountsProvider = Provider<List<Account>>((ref) {
  final list = [
    for (final a in ref.watch(accountsProvider))
      if (!a.archived) a,
  ];
  list.sort((a, b) {
    final c = a.order.compareTo(b.order);
    return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return list;
});

final balancesProvider = Provider<Map<String, int>>(
  (ref) => accountBalances(ref.watch(accountsProvider), ref.watch(transactionsProvider)),
);

final netWorthProvider = Provider<int>(
  (ref) => netWorth(ref.watch(accountsProvider), ref.watch(balancesProvider), ref.watch(fxProvider)),
);

/// All transactions, newest first.
final sortedTxnsProvider = Provider<List<Txn>>((ref) {
  final list = [...ref.watch(transactionsProvider)];
  list.sort((a, b) {
    final c = b.date.compareTo(a.date);
    return c != 0 ? c : b.createdAt.compareTo(a.createdAt);
  });
  return list;
});

/// What a search looks through for each entry, prepared once so results keep
/// up with typing.
final searchTextsProvider = Provider<Map<String, String>>((ref) {
  final categories = ref.watch(categoryMapProvider);
  final accounts = ref.watch(accountMapProvider);
  return {for (final t in ref.watch(transactionsProvider)) t.id: searchText(t, categories, accounts)};
});

/// The transactions on accounts still in use, which can be recorded again.
final _repeatableProvider = Provider<List<Txn>>((ref) {
  final accounts = ref.watch(accountMapProvider);
  return [
    for (final t in ref.watch(transactionsProvider))
      if (accounts[t.accountId]?.archived == false) t,
  ];
});

/// What Home and the add screen offer to record again in one tap: income that
/// is about due, then what is usually bought around this time of day. Worked
/// out again whenever the app is returned to (see HomeShell).
final repeatSuggestionsProvider = Provider<List<Txn>>((ref) {
  final txns = ref.watch(_repeatableProvider);
  final now = DateTime.now();
  return [
    ...repeatSuggestions(txns, now, type: TxType.income, dueOnly: true, limit: 2),
    ...repeatSuggestions(txns, now, byHour: true, limit: 6),
  ];
});

/// The same for widgets, which stay as they are for hours, so the time of day
/// plays no part.
final widgetRepeatsProvider = Provider<List<Txn>>((ref) {
  final txns = ref.watch(_repeatableProvider);
  final now = DateTime.now();
  return [
    ...repeatSuggestions(txns, now, type: TxType.income, dueOnly: true, limit: 1),
    ...repeatSuggestions(txns, now, limit: 6),
  ];
});

/// Income to record again. Recorded once is enough, as most comes monthly.
final incomeRepeatsProvider = Provider<List<Txn>>(
  (ref) => repeatSuggestions(ref.watch(_repeatableProvider), DateTime.now(), type: TxType.income, times: 1, limit: 6),
);

/// Every tag in use, most used first.

final tagsProvider = Provider<List<String>>((ref) {
  final counts = <String, int>{};
  for (final t in ref.watch(transactionsProvider)) {
    for (final tag in t.tags) {
      counts.update(tag, (v) => v + 1, ifAbsent: () => 1);
    }
  }
  final tags = counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  return tags;
});

/// Payees typed before, most recent first, for suggestions.
final payeesProvider = Provider<List<String>>((ref) {
  final seen = <String>{};
  return [
    for (final t in ref.watch(sortedTxnsProvider))
      if (t.payee.isNotEmpty && t.sharedExpenseId == null && seen.add(t.payee.toLowerCase())) t.payee,
  ];
});

/// The app's owner as a person in shared bills.
final meProvider = Provider<Person>(
  (ref) => ref
      .watch(peopleProvider)
      .firstWhere(
        (p) => p.isMe,
        orElse: () => const Person(id: 'me', name: 'You', color: 0xFF5B5BD6, isMe: true),
      ),
);

/// Everyone except me, by name.
final friendsProvider = Provider<List<Person>>((ref) {
  final list = [
    for (final p in ref.watch(peopleProvider))
      if (!p.isMe) p,
  ];
  list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return list;
});

/// What stands between me and each friend.
final friendBalancesProvider = Provider<Map<String, List<BalanceLine>>>(
  (ref) => balancesWithMe(ref.watch(meProvider).id, ref.watch(groupsProvider), ref.watch(sharedExpensesProvider)),
);

/// Shared bills, newest first.
final sortedSharedProvider = Provider<List<SharedExpense>>((ref) {
  final list = [...ref.watch(sharedExpensesProvider)];
  list.sort((a, b) {
    final c = b.date.compareTo(a.date);
    return c != 0 ? c : b.createdAt.compareTo(a.createdAt);
  });
  return list;
});

/// Bills of one group (or, with null, bills outside any group), newest first.
final groupExpensesProvider = Provider.family<List<SharedExpense>, String?>((ref, groupId) {
  final groups = ref.watch(groupMapProvider);
  return [
    for (final e in ref.watch(sortedSharedProvider))
      if (groupId == null ? !groups.containsKey(e.groupId) : e.groupId == groupId) e,
  ];
});

/// Whether problem reports are sent from this device. Null until the person has answered.
class ReportsChoice extends Notifier<bool?> {
  @override
  bool? build() => problemReports.choice;

  Future<void> choose(bool on) {
    state = on;
    return problemReports.choose(on);
  }
}

final reportsChoiceProvider = NotifierProvider<ReportsChoice, bool?>(ReportsChoice.new);
