import 'base.dart';

// ---------------------------------------------------------------------------
// People and groups
// ---------------------------------------------------------------------------

class Person implements Entity {
  const Person({
    required this.id,
    required this.name,
    this.email = '',
    this.phone = '',
    required this.color,
    this.isMe = false,
    this.note = '',
  });

  @override
  final String id;
  final String name;
  final String email;
  final String phone;
  final int color;

  /// Exactly one person is the app's owner.
  final bool isMe;
  final String note;

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1)).toUpperCase();
  }

  String get firstName => name.trim().split(RegExp(r'\s+')).first;

  Person copyWith({String? name, String? email, String? phone, int? color, String? note}) =>
      Person(
        id: id,
        name: name ?? this.name,
        email: email ?? this.email,
        phone: phone ?? this.phone,
        color: color ?? this.color,
        isMe: isMe,
        note: note ?? this.note,
      );

  factory Person.fromJson(Json j) => Person(
    id: str(j, 'id'),
    name: str(j, 'name'),
    email: str(j, 'email'),
    phone: str(j, 'phone'),
    color: integer(j, 'color', 0xFF6366F1),
    isMe: boolean(j, 'isMe'),
    note: str(j, 'note'),
  );

  @override
  Json toJson() => {
    'id': id,
    'name': name,
    'email': email,
    'phone': phone,
    'color': color,
    'isMe': isMe,
    'note': note,
  };
}

enum GroupType { trip, home, couple, friends, work, event, other }

extension GroupTypeInfo on GroupType {
  String get label => switch (this) {
    GroupType.trip => 'Trip',
    GroupType.home => 'Home',
    GroupType.couple => 'Couple',
    GroupType.friends => 'Friends',
    GroupType.work => 'Work',
    GroupType.event => 'Event',
    GroupType.other => 'Other',
  };

  String get icon => switch (this) {
    GroupType.trip => 'flight',
    GroupType.home => 'home',
    GroupType.couple => 'health',
    GroupType.friends => 'group',
    GroupType.work => 'work',
    GroupType.event => 'party',
    GroupType.other => 'other',
  };
}

class Group implements Entity {
  const Group({
    required this.id,
    required this.name,
    required this.type,
    required this.memberIds,
    this.simplifyDebts = true,
    required this.currency,
    required this.color,
    this.note = '',
    this.archived = false,
    required this.createdAt,
  });

  @override
  final String id;
  final String name;
  final GroupType type;

  /// Includes the app's owner.
  final List<String> memberIds;

  /// Combine debts inside the group into the fewest possible payments.
  final bool simplifyDebts;

  /// Default currency for new expenses in this group.
  final String currency;
  final int color;

  /// Shared notes ("whiteboard"): wifi password, booking references and so on.
  final String note;
  final bool archived;
  final DateTime createdAt;

  Group copyWith({
    String? name,
    GroupType? type,
    List<String>? memberIds,
    bool? simplifyDebts,
    String? currency,
    int? color,
    String? note,
    bool? archived,
  }) => Group(
    id: id,
    name: name ?? this.name,
    type: type ?? this.type,
    memberIds: memberIds ?? this.memberIds,
    simplifyDebts: simplifyDebts ?? this.simplifyDebts,
    currency: currency ?? this.currency,
    color: color ?? this.color,
    note: note ?? this.note,
    archived: archived ?? this.archived,
    createdAt: createdAt,
  );

  factory Group.fromJson(Json j) => Group(
    id: str(j, 'id'),
    name: str(j, 'name'),
    type: enumByName(GroupType.values, j['type'], GroupType.other),
    memberIds: strings(j, 'memberIds'),
    simplifyDebts: boolean(j, 'simplifyDebts', true),
    currency: str(j, 'currency', 'USD'),
    color: integer(j, 'color', 0xFF14B8A6),
    note: str(j, 'note'),
    archived: boolean(j, 'archived'),
    createdAt: dt(j, 'createdAt'),
  );

  @override
  Json toJson() => {
    'id': id,
    'name': name,
    'type': type.name,
    'memberIds': memberIds,
    'simplifyDebts': simplifyDebts,
    'currency': currency,
    'color': color,
    'note': note,
    'archived': archived,
    'createdAt': iso(createdAt),
  };
}

// ---------------------------------------------------------------------------
// Shared expenses
// ---------------------------------------------------------------------------

enum SplitMethod { equal, exact, percent, shares, adjustment, itemized }

extension SplitMethodInfo on SplitMethod {
  String get label => switch (this) {
    SplitMethod.equal => 'Equally',
    SplitMethod.exact => 'Exact amounts',
    SplitMethod.percent => 'Percentages',
    SplitMethod.shares => 'Shares',
    SplitMethod.adjustment => 'Adjustment',
    SplitMethod.itemized => 'By item',
  };

  String get hint => switch (this) {
    SplitMethod.equal => 'Everyone selected pays the same.',
    SplitMethod.exact => 'Type exactly what each person owes.',
    SplitMethod.percent => 'Give each person a percentage of the bill.',
    SplitMethod.shares => 'Split by shares, such as 2 for a couple and 1 for a single.',
    SplitMethod.adjustment => 'Split equally after adding extras for some people.',
    SplitMethod.itemized => 'Assign each item to the people who had it.',
  };
}

/// One person's part in a shared expense.
class Share {
  const Share({required this.personId, this.paid = 0, this.owed = 0, this.weight = 0});

  final String personId;

  /// What this person paid towards the bill, in minor units.
  final int paid;

  /// What this person's share of the bill is, in minor units.
  final int owed;

  /// The number the user typed for this person: a percentage, a number of
  /// shares or an adjustment in minor units, depending on the split method.
  final double weight;

  int get net => paid - owed;

  Share copyWith({int? paid, int? owed, double? weight}) => Share(
    personId: personId,
    paid: paid ?? this.paid,
    owed: owed ?? this.owed,
    weight: weight ?? this.weight,
  );

  factory Share.fromJson(Json j) => Share(
    personId: str(j, 'personId'),
    paid: integer(j, 'paid'),
    owed: integer(j, 'owed'),
    weight: decimal(j, 'weight'),
  );

  Json toJson() => {'personId': personId, 'paid': paid, 'owed': owed, 'weight': weight};
}

/// A receipt line assigned to one or more people.
class SplitItem {
  const SplitItem({required this.name, required this.amount, this.personIds = const []});

  final String name;
  final int amount;
  final List<String> personIds;

  SplitItem copyWith({String? name, int? amount, List<String>? personIds}) => SplitItem(
    name: name ?? this.name,
    amount: amount ?? this.amount,
    personIds: personIds ?? this.personIds,
  );

  factory SplitItem.fromJson(Json j) => SplitItem(
    name: str(j, 'name'),
    amount: integer(j, 'amount'),
    personIds: strings(j, 'personIds'),
  );

  Json toJson() => {'name': name, 'amount': amount, 'personIds': personIds};
}

class Comment {
  const Comment({required this.personId, required this.text, required this.at});

  final String personId;
  final String text;
  final DateTime at;

  factory Comment.fromJson(Json j) =>
      Comment(personId: str(j, 'personId'), text: str(j, 'text'), at: dt(j, 'at'));

  Json toJson() => {'personId': personId, 'text': text, 'at': iso(at)};
}

class SharedExpense implements Entity {
  const SharedExpense({
    required this.id,
    this.groupId,
    required this.description,
    required this.amount,
    required this.currency,
    required this.date,
    this.categoryId,
    this.method = SplitMethod.equal,
    required this.shares,
    this.items = const [],
    this.isPayment = false,
    this.note = '',
    this.attachmentIds = const [],
    this.comments = const [],
    this.myAccountId,
    required this.createdAt,
    this.updatedAt,
  });

  @override
  final String id;

  /// Null for an expense between friends outside any group.
  final String? groupId;
  final String description;
  final int amount;
  final String currency;
  final DateTime date;
  final String? categoryId;
  final SplitMethod method;
  final List<Share> shares;
  final List<SplitItem> items;

  /// True when this records one person paying another back (settling up).
  final bool isPayment;
  final String note;
  final List<String> attachmentIds;
  final List<Comment> comments;

  /// The account of mine this bill was paid from or into. When set, matching
  /// transactions are kept in my own ledger.
  final String? myAccountId;
  final DateTime createdAt;
  final DateTime? updatedAt;

  Iterable<String> get personIds => shares.map((s) => s.personId);

  bool involves(String personId) => shares.any((s) => s.personId == personId);

  Share? shareOf(String personId) {
    for (final s in shares) {
      if (s.personId == personId) return s;
    }
    return null;
  }

  List<Share> get payers => [for (final s in shares) if (s.paid > 0) s];

  SharedExpense copyWith({
    List<Comment>? comments,
    List<Share>? shares,
    DateTime? date,
    DateTime? updatedAt,
    String? id,
    DateTime? createdAt,
  }) => SharedExpense(
    id: id ?? this.id,
    groupId: groupId,
    description: description,
    amount: amount,
    currency: currency,
    date: date ?? this.date,
    categoryId: categoryId,
    method: method,
    shares: shares ?? this.shares,
    items: items,
    isPayment: isPayment,
    note: note,
    attachmentIds: attachmentIds,
    comments: comments ?? this.comments,
    myAccountId: myAccountId,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  factory SharedExpense.fromJson(Json j) => SharedExpense(
    id: str(j, 'id'),
    groupId: strOrNull(j, 'groupId'),
    description: str(j, 'description'),
    amount: integer(j, 'amount'),
    currency: str(j, 'currency', 'USD'),
    date: dt(j, 'date'),
    categoryId: strOrNull(j, 'categoryId'),
    method: enumByName(SplitMethod.values, j['method'], SplitMethod.equal),
    shares: objects(j, 'shares', Share.fromJson),
    items: objects(j, 'items', SplitItem.fromJson),
    isPayment: boolean(j, 'isPayment'),
    note: str(j, 'note'),
    attachmentIds: strings(j, 'attachmentIds'),
    comments: objects(j, 'comments', Comment.fromJson),
    myAccountId: strOrNull(j, 'myAccountId'),
    createdAt: dt(j, 'createdAt'),
    updatedAt: dtOrNull(j, 'updatedAt'),
  );

  @override
  Json toJson() => {
    'id': id,
    'groupId': groupId,
    'description': description,
    'amount': amount,
    'currency': currency,
    'date': iso(date),
    'categoryId': categoryId,
    'method': method.name,
    'shares': [for (final s in shares) s.toJson()],
    'items': [for (final i in items) i.toJson()],
    'isPayment': isPayment,
    'note': note,
    'attachmentIds': attachmentIds,
    'comments': [for (final c in comments) c.toJson()],
    'myAccountId': myAccountId,
    'createdAt': iso(createdAt),
    'updatedAt': updatedAt == null ? null : iso(updatedAt!),
  };
}

// ---------------------------------------------------------------------------
// Activity feed
// ---------------------------------------------------------------------------

enum ActivityKind {
  expenseAdded,
  expenseEdited,
  expenseDeleted,
  payment,
  groupCreated,
  groupEdited,
  groupDeleted,
  friendAdded,
  comment,
}

class Activity implements Entity {
  const Activity({
    required this.id,
    required this.at,
    required this.kind,
    required this.title,
    this.detail = '',
    this.expenseId,
    this.groupId,
    this.personId,
  });

  @override
  final String id;
  final DateTime at;
  final ActivityKind kind;
  final String title;
  final String detail;
  final String? expenseId;
  final String? groupId;
  final String? personId;

  factory Activity.fromJson(Json j) => Activity(
    id: str(j, 'id'),
    at: dt(j, 'at'),
    kind: enumByName(ActivityKind.values, j['kind'], ActivityKind.expenseAdded),
    title: str(j, 'title'),
    detail: str(j, 'detail'),
    expenseId: strOrNull(j, 'expenseId'),
    groupId: strOrNull(j, 'groupId'),
    personId: strOrNull(j, 'personId'),
  );

  @override
  Json toJson() => {
    'id': id,
    'at': iso(at),
    'kind': kind.name,
    'title': title,
    'detail': detail,
    'expenseId': expenseId,
    'groupId': groupId,
    'personId': personId,
  };
}
