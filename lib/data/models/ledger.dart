import 'base.dart';

// ---------------------------------------------------------------------------
// Accounts
// ---------------------------------------------------------------------------

enum AccountType { cash, bank, card, wallet, savings, investment, loan, other }

extension AccountTypeInfo on AccountType {
  String get label => switch (this) {
    AccountType.cash => 'Cash',
    AccountType.bank => 'Bank account',
    AccountType.card => 'Credit card',
    AccountType.wallet => 'E-wallet',
    AccountType.savings => 'Savings',
    AccountType.investment => 'Investment',
    AccountType.loan => 'Loan',
    AccountType.other => 'Other',
  };

  String get icon => switch (this) {
    AccountType.cash => 'cash',
    AccountType.bank => 'bank',
    AccountType.card => 'card',
    AccountType.wallet => 'wallet',
    AccountType.savings => 'savings',
    AccountType.investment => 'invest',
    AccountType.loan => 'loan',
    AccountType.other => 'coins',
  };

  /// Accounts that normally carry a negative balance.
  bool get isLiability => this == AccountType.card || this == AccountType.loan;
}

class Account implements Entity {
  const Account({
    required this.id,
    required this.name,
    required this.type,
    required this.currency,
    this.openingBalance = 0,
    required this.color,
    required this.icon,
    this.includeInTotal = true,
    this.archived = false,
    this.creditLimit,
    this.note = '',
    this.order = 0,
  });

  @override
  final String id;
  final String name;
  final AccountType type;
  final String currency;
  final int openingBalance;
  final int color;
  final String icon;
  final bool includeInTotal;
  final bool archived;
  final int? creditLimit;
  final String note;
  final int order;

  Account copyWith({
    String? name,
    AccountType? type,
    String? currency,
    int? openingBalance,
    int? color,
    String? icon,
    bool? includeInTotal,
    bool? archived,
    int? order,
  }) => Account(
    id: id,
    name: name ?? this.name,
    type: type ?? this.type,
    currency: currency ?? this.currency,
    openingBalance: openingBalance ?? this.openingBalance,
    color: color ?? this.color,
    icon: icon ?? this.icon,
    includeInTotal: includeInTotal ?? this.includeInTotal,
    archived: archived ?? this.archived,
    creditLimit: creditLimit,
    note: note,
    order: order ?? this.order,
  );

  factory Account.fromJson(Json j) => Account(
    id: str(j, 'id'),
    name: str(j, 'name'),
    type: enumByName(AccountType.values, j['type'], AccountType.other),
    currency: str(j, 'currency', 'USD'),
    openingBalance: integer(j, 'openingBalance'),
    color: integer(j, 'color', 0xFF6366F1),
    icon: str(j, 'icon', 'wallet'),
    includeInTotal: boolean(j, 'includeInTotal', true),
    archived: boolean(j, 'archived'),
    creditLimit: integerOrNull(j, 'creditLimit'),
    note: str(j, 'note'),
    order: integer(j, 'order'),
  );

  @override
  Json toJson() => {
    'id': id,
    'name': name,
    'type': type.name,
    'currency': currency,
    'openingBalance': openingBalance,
    'color': color,
    'icon': icon,
    'includeInTotal': includeInTotal,
    'archived': archived,
    'creditLimit': creditLimit,
    'note': note,
    'order': order,
  };
}

// ---------------------------------------------------------------------------
// Categories
// ---------------------------------------------------------------------------

enum CategoryKind { expense, income }

class Category implements Entity {
  const Category({
    required this.id,
    required this.name,
    required this.kind,
    required this.icon,
    required this.color,
    this.parentId,
    this.archived = false,
    this.order = 0,
  });

  @override
  final String id;
  final String name;
  final CategoryKind kind;
  final String icon;
  final int color;

  /// Set for subcategories.
  final String? parentId;
  final bool archived;
  final int order;

  Category copyWith({String? name, String? icon, int? color, bool? archived, int? order}) => Category(
    id: id,
    name: name ?? this.name,
    kind: kind,
    icon: icon ?? this.icon,
    color: color ?? this.color,
    parentId: parentId,
    archived: archived ?? this.archived,
    order: order ?? this.order,
  );

  factory Category.fromJson(Json j) => Category(
    id: str(j, 'id'),
    name: str(j, 'name'),
    kind: enumByName(CategoryKind.values, j['kind'], CategoryKind.expense),
    icon: str(j, 'icon', 'other'),
    color: integer(j, 'color', 0xFF64748B),
    parentId: strOrNull(j, 'parentId'),
    archived: boolean(j, 'archived'),
    order: integer(j, 'order'),
  );

  @override
  Json toJson() => {
    'id': id,
    'name': name,
    'kind': kind.name,
    'icon': icon,
    'color': color,
    'parentId': parentId,
    'archived': archived,
    'order': order,
  };
}

// ---------------------------------------------------------------------------
// Transactions
// ---------------------------------------------------------------------------

enum TxType { expense, income, transfer }

extension TxTypeLabel on TxType {
  String get label => switch (this) {
    TxType.expense => 'Expense',
    TxType.income => 'Income',
    TxType.transfer => 'Transfer',
  };
}

/// One line of a receipt.
///
/// An [amount] of zero means the price is not known, as when the user only
/// picked what was bought.
class LineItem {
  const LineItem({required this.name, required this.amount, this.quantity = 1});

  final String name;
  final int amount;
  final double quantity;

  factory LineItem.fromJson(Json j) =>
      LineItem(name: str(j, 'name'), amount: integer(j, 'amount'), quantity: decimal(j, 'quantity', 1));

  Json toJson() => {'name': name, 'amount': amount, 'quantity': quantity};
}

class Txn implements Entity {
  const Txn({
    required this.id,
    required this.type,
    required this.amount,
    required this.currency,
    required this.accountId,
    required this.accountAmount,
    this.toAccountId,
    this.toAmount,
    this.categoryId,
    required this.date,
    this.payee = '',
    this.note = '',
    this.tags = const [],
    this.attachmentIds = const [],
    this.items = const [],
    this.recurringId,
    this.sharedExpenseId,
    this.excludeFromReports = false,
    this.pending = false,
    required this.createdAt,
  });

  @override
  final String id;
  final TxType type;

  /// What was paid, in minor units of [currency].
  final int amount;
  final String currency;

  final String accountId;

  /// What the account was charged, in minor units of the account's currency.
  /// Equal to [amount] unless the purchase was in a foreign currency.
  final int accountAmount;

  /// Destination account and the amount it received (transfers only).
  final String? toAccountId;
  final int? toAmount;

  final String? categoryId;
  final DateTime date;
  final String payee;
  final String note;
  final List<String> tags;
  final List<String> attachmentIds;
  final List<LineItem> items;

  /// The recurring rule that created this transaction, if any.
  final String? recurringId;

  /// The shared bill this transaction mirrors in the user's own accounts.
  final String? sharedExpenseId;

  /// True for money that moved but is not spending or earning, such as
  /// lending a friend their share of a bill or being paid back.
  final bool excludeFromReports;
  final bool pending;
  final DateTime createdAt;

  /// The display title: payee, else note, else what was bought, else [fallback].
  String title(String fallback) =>
      [payee, note, items.map((i) => i.name).join(', '), fallback].firstWhere((s) => s.isNotEmpty, orElse: () => '');

  Txn copyWith({
    String? id,
    int? amount,
    int? accountAmount,
    String? accountId,
    String? categoryId,
    DateTime? date,
    String? payee,
    String? note,
    List<String>? tags,
    List<String>? attachmentIds,
    List<LineItem>? items,
    String? recurringId,
    bool? pending,
    DateTime? createdAt,
  }) => Txn(
    id: id ?? this.id,
    type: type,
    amount: amount ?? this.amount,
    currency: currency,
    accountId: accountId ?? this.accountId,
    accountAmount: accountAmount ?? this.accountAmount,
    toAccountId: toAccountId,
    toAmount: toAmount,
    categoryId: categoryId ?? this.categoryId,
    date: date ?? this.date,
    payee: payee ?? this.payee,
    note: note ?? this.note,
    tags: tags ?? this.tags,
    attachmentIds: attachmentIds ?? this.attachmentIds,
    items: items ?? this.items,
    recurringId: recurringId ?? this.recurringId,
    sharedExpenseId: sharedExpenseId,
    excludeFromReports: excludeFromReports,
    pending: pending ?? this.pending,
    createdAt: createdAt ?? this.createdAt,
  );

  factory Txn.fromJson(Json j) => Txn(
    id: str(j, 'id'),
    type: enumByName(TxType.values, j['type'], TxType.expense),
    amount: integer(j, 'amount'),
    currency: str(j, 'currency', 'USD'),
    accountId: str(j, 'accountId'),
    accountAmount: integer(j, 'accountAmount', integer(j, 'amount')),
    toAccountId: strOrNull(j, 'toAccountId'),
    toAmount: integerOrNull(j, 'toAmount'),
    categoryId: strOrNull(j, 'categoryId'),
    date: dt(j, 'date'),
    payee: str(j, 'payee'),
    note: str(j, 'note'),
    tags: strings(j, 'tags'),
    attachmentIds: strings(j, 'attachmentIds'),
    items: objects(j, 'items', LineItem.fromJson),
    recurringId: strOrNull(j, 'recurringId'),
    sharedExpenseId: strOrNull(j, 'sharedExpenseId'),
    excludeFromReports: boolean(j, 'excludeFromReports'),
    pending: boolean(j, 'pending'),
    createdAt: dt(j, 'createdAt'),
  );

  @override
  Json toJson() => {
    'id': id,
    'type': type.name,
    'amount': amount,
    'currency': currency,
    'accountId': accountId,
    'accountAmount': accountAmount,
    'toAccountId': toAccountId,
    'toAmount': toAmount,
    'categoryId': categoryId,
    'date': iso(date),
    'payee': payee,
    'note': note,
    'tags': tags,
    'attachmentIds': attachmentIds,
    'items': [for (final i in items) i.toJson()],
    'recurringId': recurringId,
    'sharedExpenseId': sharedExpenseId,
    'excludeFromReports': excludeFromReports,
    'pending': pending,
    'createdAt': iso(createdAt),
  };
}

// ---------------------------------------------------------------------------
// Budgets
// ---------------------------------------------------------------------------

enum BudgetPeriod { weekly, monthly, quarterly, yearly, once }

extension BudgetPeriodLabel on BudgetPeriod {
  String get label => switch (this) {
    BudgetPeriod.weekly => 'Weekly',
    BudgetPeriod.monthly => 'Monthly',
    BudgetPeriod.quarterly => 'Quarterly',
    BudgetPeriod.yearly => 'Yearly',
    BudgetPeriod.once => 'One time',
  };
}

class Budget implements Entity {
  const Budget({
    required this.id,
    required this.name,
    required this.amount,
    required this.currency,
    required this.period,
    this.categoryIds = const [],
    required this.startDate,
    this.endDate,
    this.rollover = false,
    this.alertPercent = 80,
    this.archived = false,
  });

  @override
  final String id;
  final String name;
  final int amount;
  final String currency;
  final BudgetPeriod period;

  /// Empty means every expense category counts.
  final List<String> categoryIds;
  final DateTime startDate;

  /// Only used for [BudgetPeriod.once].
  final DateTime? endDate;

  /// Carry unspent (or overspent) money into the next period.
  final bool rollover;
  final int alertPercent;
  final bool archived;

  factory Budget.fromJson(Json j) => Budget(
    id: str(j, 'id'),
    name: str(j, 'name'),
    amount: integer(j, 'amount'),
    currency: str(j, 'currency', 'USD'),
    period: enumByName(BudgetPeriod.values, j['period'], BudgetPeriod.monthly),
    categoryIds: strings(j, 'categoryIds'),
    startDate: dt(j, 'startDate'),
    endDate: dtOrNull(j, 'endDate'),
    rollover: boolean(j, 'rollover'),
    alertPercent: integer(j, 'alertPercent', 80),
    archived: boolean(j, 'archived'),
  );

  @override
  Json toJson() => {
    'id': id,
    'name': name,
    'amount': amount,
    'currency': currency,
    'period': period.name,
    'categoryIds': categoryIds,
    'startDate': iso(startDate),
    'endDate': endDate == null ? null : iso(endDate!),
    'rollover': rollover,
    'alertPercent': alertPercent,
    'archived': archived,
  };
}

// ---------------------------------------------------------------------------
// Recurring transactions, bills and subscriptions
// ---------------------------------------------------------------------------

enum Frequency { daily, weekly, monthly, yearly }

extension FrequencyLabel on Frequency {
  String get noun => switch (this) {
    Frequency.daily => 'day',
    Frequency.weekly => 'week',
    Frequency.monthly => 'month',
    Frequency.yearly => 'year',
  };

  String describe(int interval) => interval == 1 ? 'Every $noun' : 'Every $interval ${noun}s';
}

class Recurring implements Entity {
  const Recurring({
    required this.id,
    required this.template,
    required this.frequency,
    this.interval = 1,
    required this.startDate,
    this.endDate,
    required this.nextDate,
    this.autoPost = true,
    this.remindDaysBefore,
    this.active = true,
  });

  @override
  final String id;

  /// The transaction to create on each occurrence. Its id and date are
  /// placeholders that are replaced when it is posted.
  final Txn template;
  final Frequency frequency;
  final int interval;
  final DateTime startDate;
  final DateTime? endDate;

  /// The next occurrence that has not been posted or skipped yet.
  final DateTime nextDate;

  /// Create the transaction automatically when it falls due. When false it
  /// waits in the "due" list for the user to confirm.
  final bool autoPost;
  final int? remindDaysBefore;
  final bool active;

  Recurring copyWith({DateTime? nextDate, bool? active, Txn? template}) => Recurring(
    id: id,
    template: template ?? this.template,
    frequency: frequency,
    interval: interval,
    startDate: startDate,
    endDate: endDate,
    nextDate: nextDate ?? this.nextDate,
    autoPost: autoPost,
    remindDaysBefore: remindDaysBefore,
    active: active ?? this.active,
  );

  factory Recurring.fromJson(Json j) => Recurring(
    id: str(j, 'id'),
    template: Txn.fromJson((j['template'] as Map? ?? const {}).cast<String, Object?>()),
    frequency: enumByName(Frequency.values, j['frequency'], Frequency.monthly),
    interval: integer(j, 'interval', 1).clamp(1, 999),
    startDate: dt(j, 'startDate'),
    endDate: dtOrNull(j, 'endDate'),
    nextDate: dt(j, 'nextDate'),
    autoPost: boolean(j, 'autoPost', true),
    remindDaysBefore: integerOrNull(j, 'remindDaysBefore'),
    active: boolean(j, 'active', true),
  );

  @override
  Json toJson() => {
    'id': id,
    'template': template.toJson(),
    'frequency': frequency.name,
    'interval': interval,
    'startDate': iso(startDate),
    'endDate': endDate == null ? null : iso(endDate!),
    'nextDate': iso(nextDate),
    'autoPost': autoPost,
    'remindDaysBefore': remindDaysBefore,
    'active': active,
  };
}

// ---------------------------------------------------------------------------
// Savings goals
// ---------------------------------------------------------------------------

class Contribution {
  const Contribution({required this.date, required this.amount, this.note = ''});

  final DateTime date;

  /// Negative for withdrawals.
  final int amount;
  final String note;

  factory Contribution.fromJson(Json j) =>
      Contribution(date: dt(j, 'date'), amount: integer(j, 'amount'), note: str(j, 'note'));

  Json toJson() => {'date': iso(date), 'amount': amount, 'note': note};
}

class Goal implements Entity {
  const Goal({
    required this.id,
    required this.name,
    required this.target,
    required this.currency,
    this.contributions = const [],
    this.deadline,
    required this.color,
    required this.icon,
    this.note = '',
    this.archived = false,
    required this.createdAt,
  });

  @override
  final String id;
  final String name;
  final int target;
  final String currency;
  final List<Contribution> contributions;
  final DateTime? deadline;
  final int color;
  final String icon;
  final String note;
  final bool archived;
  final DateTime createdAt;

  int get saved => contributions.fold(0, (a, c) => a + c.amount);

  double get progress => target <= 0 ? 0 : (saved / target).clamp(0, 1).toDouble();

  Goal withContributions(List<Contribution> list) => Goal(
    id: id,
    name: name,
    target: target,
    currency: currency,
    contributions: list,
    deadline: deadline,
    color: color,
    icon: icon,
    note: note,
    archived: archived,
    createdAt: createdAt,
  );

  factory Goal.fromJson(Json j) => Goal(
    id: str(j, 'id'),
    name: str(j, 'name'),
    target: integer(j, 'target'),
    currency: str(j, 'currency', 'USD'),
    contributions: objects(j, 'contributions', Contribution.fromJson),
    deadline: dtOrNull(j, 'deadline'),
    color: integer(j, 'color', 0xFF10B981),
    icon: str(j, 'icon', 'savings'),
    note: str(j, 'note'),
    archived: boolean(j, 'archived'),
    createdAt: dt(j, 'createdAt'),
  );

  @override
  Json toJson() => {
    'id': id,
    'name': name,
    'target': target,
    'currency': currency,
    'contributions': [for (final c in contributions) c.toJson()],
    'deadline': deadline == null ? null : iso(deadline!),
    'color': color,
    'icon': icon,
    'note': note,
    'archived': archived,
    'createdAt': iso(createdAt),
  };
}
