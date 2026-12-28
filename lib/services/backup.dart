import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/currencies.dart';
import '../core/money.dart';
import '../data/boot.dart';
import '../data/db.dart';
import '../data/models.dart';
import '../state/providers.dart';
import 'demo_data.dart';

const _appId = 'expense_tracker';
const _backupVersion = 1;

final backupProvider = Provider<Backup>(Backup.new);

/// What a CSV import found.
class CsvImportResult {
  const CsvImportResult({required this.imported, required this.skipped, this.createdCategories = 0});

  final int imported;
  final int skipped;
  final int createdCategories;
}

/// Backup, restore, export and import of the user's data.
class Backup {
  Backup(this.ref);

  final Ref ref;

  AppDb get _db => ref.read(dbProvider);

  // -------------------------------------------------------------------------
  // Full backup
  // -------------------------------------------------------------------------

  /// Everything the app stores, as one JSON document. Receipt photos are
  /// included so a backup restores completely on another device.
  Future<Uint8List> exportJson() async {
    final attachmentIds = <String>{
      for (final t in ref.read(transactionsProvider)) ...t.attachmentIds,
      for (final e in ref.read(sharedExpensesProvider)) ...e.attachmentIds,
    };
    final files = <String, String>{};
    for (final id in attachmentIds) {
      final bytes = await _db.readFile(id);
      if (bytes != null) files[id] = base64Encode(bytes);
    }
    final doc = {
      'app': _appId,
      'version': _backupVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'settings': ref.read(settingsProvider).toJson(),
      'manualRates': ref.read(ratesProvider).manual,
      'stores': {
        Stores.accounts: [for (final e in ref.read(accountsProvider)) e.toJson()],
        Stores.categories: [for (final e in ref.read(categoriesProvider)) e.toJson()],
        Stores.transactions: [for (final e in ref.read(transactionsProvider)) e.toJson()],
        Stores.budgets: [for (final e in ref.read(budgetsProvider)) e.toJson()],
        Stores.recurring: [for (final e in ref.read(recurringProvider)) e.toJson()],
        Stores.goals: [for (final e in ref.read(goalsProvider)) e.toJson()],
        Stores.people: [for (final e in ref.read(peopleProvider)) e.toJson()],
        Stores.groups: [for (final e in ref.read(groupsProvider)) e.toJson()],
        Stores.sharedExpenses: [for (final e in ref.read(sharedExpensesProvider)) e.toJson()],
        Stores.activity: [for (final e in ref.read(activityProvider)) e.toJson()],
      },
      'files': files,
    };
    await ref.read(settingsProvider.notifier).change((s) => s.copyWith(lastBackupAt: DateTime.now()));
    return utf8.encode(jsonEncode(doc));
  }

  /// Replaces everything in the app with the content of a backup made by
  /// [exportJson]. Throws a [FormatException] when the file is not a backup.
  Future<void> restoreJson(Uint8List bytes) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(bytes));
    } catch (_) {
      throw const FormatException('This file is not a backup from this app.');
    }
    if (decoded is! Map || decoded['app'] != _appId || decoded['stores'] is! Map) {
      throw const FormatException('This file is not a backup from this app.');
    }
    final version = decoded['version'];
    if (version is! int || version > _backupVersion) {
      throw const FormatException('This backup was made by a newer version of the app.');
    }
    final stores = decoded['stores'] as Map;
    final records = withFixedOwner({
      for (final store in Stores.collections)
        store: [
          for (final r in (stores[store] as List? ?? const []))
            if (r is Map) r.cast<String, Object?>(),
        ],
    });
    List<Json> rows(String store) => records[store]!;

    final people = [for (final j in rows(Stores.people)) Person.fromJson(j)];
    if (!people.any((p) => p.isMe)) {
      throw const FormatException('This backup is missing its owner profile.');
    }

    await _db.removeDocument(DemoData.marker);
    final files = decoded['files'];
    if (files is Map) {
      for (final e in files.entries) {
        if (e.key is String && e.value is String) {
          await _db.writeFile(e.key as String, base64Decode(e.value as String));
        }
      }
    }

    await ref.read(accountsProvider.notifier).replaceAll([for (final j in rows(Stores.accounts)) Account.fromJson(j)]);
    await ref.read(categoriesProvider.notifier).replaceAll([
      for (final j in rows(Stores.categories)) Category.fromJson(j),
    ]);
    await ref.read(transactionsProvider.notifier).replaceAll([
      for (final j in rows(Stores.transactions)) Txn.fromJson(j),
    ]);
    await ref.read(budgetsProvider.notifier).replaceAll([for (final j in rows(Stores.budgets)) Budget.fromJson(j)]);
    await ref.read(recurringProvider.notifier).replaceAll([
      for (final j in rows(Stores.recurring)) Recurring.fromJson(j),
    ]);
    await ref.read(goalsProvider.notifier).replaceAll([for (final j in rows(Stores.goals)) Goal.fromJson(j)]);
    await ref.read(peopleProvider.notifier).replaceAll(people);
    await ref.read(groupsProvider.notifier).replaceAll([for (final j in rows(Stores.groups)) Group.fromJson(j)]);
    await ref.read(sharedExpensesProvider.notifier).replaceAll([
      for (final j in rows(Stores.sharedExpenses)) SharedExpense.fromJson(j),
    ]);
    await ref.read(activityProvider.notifier).replaceAll([for (final j in rows(Stores.activity)) Activity.fromJson(j)]);

    final settings = decoded['settings'];
    if (settings is Map) {
      // The lock and reminder belong to this device, so they keep their
      // current state.
      final current = ref.read(settingsProvider);
      final restored = AppSettings.fromJson(settings.cast<String, Object?>());
      await ref
          .read(settingsProvider.notifier)
          .change(
            (_) => AppSettings.fromJson({
              ...restored.toJson(),
              'onboarded': true,
              'lockEnabled': current.lockEnabled,
              'dailyReminder': current.dailyReminder,
            }),
          );
    }
    final manual = decoded['manualRates'];
    if (manual is Map) {
      await ref
          .read(ratesProvider.notifier)
          .replace(
            ref
                .read(ratesProvider)
                .copyWith(
                  manual: {
                    for (final e in manual.entries)
                      if (e.key is String && e.value is num) e.key as String: (e.value as num).toDouble(),
                  },
                ),
          );
    }
  }

  /// Deletes everything and starts again with the default categories.
  Future<void> eraseAll() async {
    final files = <String>{
      for (final t in ref.read(transactionsProvider)) ...t.attachmentIds,
      for (final e in ref.read(sharedExpensesProvider)) ...e.attachmentIds,
    };
    for (final id in files) {
      await _db.deleteFile(id);
    }
    await _db.removeDocument(DemoData.marker);
    final me = ref.read(meProvider);
    await ref.read(accountsProvider.notifier).replaceAll(const []);
    await ref.read(categoriesProvider.notifier).replaceAll(defaultCategories());
    await ref.read(transactionsProvider.notifier).replaceAll(const []);
    await ref.read(budgetsProvider.notifier).replaceAll(const []);
    await ref.read(recurringProvider.notifier).replaceAll(const []);
    await ref.read(goalsProvider.notifier).replaceAll(const []);
    await ref.read(peopleProvider.notifier).replaceAll([me]);
    await ref.read(groupsProvider.notifier).replaceAll(const []);
    await ref.read(sharedExpensesProvider.notifier).replaceAll(const []);
    await ref.read(activityProvider.notifier).replaceAll(const []);
    await ref
        .read(settingsProvider.notifier)
        .change((s) => AppSettings.fromJson({...s.toJson(), 'defaultAccountId': null}));
  }

  // -------------------------------------------------------------------------
  // CSV
  // -------------------------------------------------------------------------

  static final _day = DateFormat('yyyy-MM-dd');
  static final _time = DateFormat('HH:mm');

  static const _txnHeader = [
    'Date',
    'Time',
    'Type',
    'Amount',
    'Currency',
    'Category',
    'Account',
    'To account',
    'Payee',
    'Note',
    'Tags',
  ];

  /// Transactions as a spreadsheet-friendly CSV file.
  Uint8List transactionsCsv(Iterable<Txn> txns) {
    final categories = ref.read(categoryMapProvider);
    final accounts = ref.read(accountMapProvider);
    final rows = <List<Object?>>[
      _txnHeader,
      for (final t in txns)
        [
          _day.format(t.date),
          _time.format(t.date),
          t.type.name,
          plainAmount(t.amount, t.currency),
          t.currency,
          categories[t.categoryId]?.name ?? '',
          accounts[t.accountId]?.name ?? '',
          accounts[t.toAccountId]?.name ?? '',
          t.payee,
          t.note,
          t.tags.join(' '),
        ],
    ];
    return utf8.encode(excel.encode(rows));
  }

  /// Shared bills as CSV with one column per person showing their net
  /// position on each bill (positive means they are owed).
  Uint8List billsCsv(Iterable<SharedExpense> bills) {
    final people = ref.read(personMapProvider);
    final groups = ref.read(groupMapProvider);
    final categories = ref.read(categoryMapProvider);
    final ids = <String>{for (final b in bills) ...b.personIds}.toList();
    final rows = <List<Object?>>[
      [
        'Date',
        'Description',
        'Group',
        'Category',
        'Cost',
        'Currency',
        for (final id in ids) people[id]?.name ?? 'Someone',
      ],
      for (final b in bills)
        [
          _day.format(b.date),
          b.isPayment ? 'Payment' : b.description,
          groups[b.groupId]?.name ?? '',
          categories[b.categoryId]?.name ?? '',
          plainAmount(b.amount, b.currency),
          b.currency,
          for (final id in ids) plainAmount(b.shareOf(id)?.net ?? 0, b.currency),
        ],
    ];
    return utf8.encode(excel.encode(rows));
  }

  /// Imports transactions from CSV text into [accountId].
  ///
  /// The first row must name the columns. Recognized names (any case):
  /// date, time, type, amount, currency, category, payee or description,
  /// note, tags. Without a type, amounts are expenses unless the file uses
  /// negative numbers, in which case positive amounts are income. Unknown
  /// categories are created.
  Future<CsvImportResult> importTransactionsCsv(String text, {required String accountId}) async {
    final account = ref.read(accountMapProvider)[accountId];
    if (account == null) throw const FormatException('Choose an account to import into.');
    final rows = csv.decode(text.replaceFirst('\uFEFF', ''));
    if (rows.length < 2) throw const FormatException('The file has no rows to import.');
    final header = [for (final h in rows.first) h.toString().trim().toLowerCase()];
    int col(List<String> names) => header.indexWhere(names.contains);
    final iDate = col(['date', 'day']);
    final iAmount = col(['amount', 'cost', 'value', 'sum']);
    if (iDate < 0 || iAmount < 0) {
      throw const FormatException('The file needs a "Date" and an "Amount" column.');
    }
    final iTime = col(['time']);
    final iType = col(['type', 'kind']);
    final iCurrency = col(['currency']);
    final iCategory = col(['category']);
    final iPayee = col(['payee', 'description', 'merchant', 'title', 'name']);
    final iNote = col(['note', 'notes', 'memo', 'comment']);
    final iTags = col(['tags', 'labels']);

    String cell(List<dynamic> row, int i) => i < 0 || i >= row.length ? '' : row[i].toString().trim();

    final fx = ref.read(fxProvider);
    final categories = [...ref.read(categoriesProvider)];
    final newCategories = <Category>[];
    final txns = <Txn>[];
    var skipped = 0;
    final now = DateTime.now();

    // A plain list of positive amounts is a list of expenses. Only when the
    // file uses signs do positive amounts mean income.
    final signed = rows.skip(1).any((r) => cell(r, iAmount).contains(RegExp(r'[-(]')));

    for (final row in rows.skip(1)) {
      final date = _parseDate(cell(row, iDate), cell(row, iTime));
      final raw = cell(row, iAmount);
      final currencyCell = cell(row, iCurrency).toUpperCase();
      final currency = isKnownCurrency(currencyCell) ? currencyCell : account.currency;
      final parsed = parseDecimal(raw.replaceAll(RegExp(r'[^\d.,\-()]'), ''));
      if (date == null || parsed == null || parsed == 0) {
        skipped++;
        continue;
      }
      final negative = parsed < 0 || raw.contains('(');
      final typeCell = cell(row, iType).toLowerCase();
      if (typeCell.startsWith('trans')) {
        // Transfers need two accounts, which a flat file cannot say reliably.
        skipped++;
        continue;
      }
      final type = typeCell.startsWith('inc') || typeCell == 'credit'
          ? TxType.income
          : typeCell.startsWith('exp') || typeCell == 'debit' || !signed
          ? TxType.expense
          : (negative ? TxType.expense : TxType.income);
      final amount = fromMajor(parsed.abs(), currency);

      String? categoryId;
      final categoryName = cell(row, iCategory);
      if (categoryName.isNotEmpty) {
        final kind = type == TxType.income ? CategoryKind.income : CategoryKind.expense;
        var match = categories
            .where((c) => c.kind == kind && c.name.toLowerCase() == categoryName.toLowerCase())
            .firstOrNull;
        if (match == null) {
          match = Category(
            id: newId(),
            name: categoryName,
            kind: kind,
            icon: 'other',
            color: 0xFF64748B,
            order: categories.length,
          );
          categories.add(match);
          newCategories.add(match);
        }
        categoryId = match.id;
      }

      txns.add(
        Txn(
          id: newId(),
          type: type,
          amount: amount,
          currency: currency,
          accountId: account.id,
          accountAmount: fx.convert(amount, currency, account.currency),
          categoryId: categoryId,
          date: date,
          payee: cell(row, iPayee),
          note: cell(row, iNote),
          tags: [
            for (final t in cell(row, iTags).split(RegExp(r'[\s,;]+')))
              if (t.isNotEmpty) t.replaceFirst('#', ''),
          ],
          createdAt: now,
        ),
      );
    }

    await ref.read(categoriesProvider.notifier).upsertAll(newCategories);
    await ref.read(transactionsProvider.notifier).upsertAll(txns);
    return CsvImportResult(imported: txns.length, skipped: skipped, createdCategories: newCategories.length);
  }

  static DateTime? _parseDate(String date, String time) {
    if (date.isEmpty) return null;
    DateTime? d = DateTime.tryParse(date);
    if (d == null) {
      for (final pattern in ['d/M/y', 'M/d/y', 'd-M-y', 'd.M.y', 'd MMM y', 'MMM d, y', 'y/M/d']) {
        try {
          d = DateFormat(pattern).parseStrict(date);
          break;
        } catch (_) {}
      }
    }
    if (d == null) return null;
    if (d.year < 100) d = DateTime(d.year + 2000, d.month, d.day);
    final t = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(time);
    if (t != null) {
      return DateTime(d.year, d.month, d.day, int.parse(t.group(1)!), int.parse(t.group(2)!));
    }
    return d.hour == 0 && d.minute == 0 ? DateTime(d.year, d.month, d.day, 12) : d;
  }
}
