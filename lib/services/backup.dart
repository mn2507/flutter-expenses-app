import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:csv/csv.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/currencies.dart';
import '../core/money.dart';
import '../data/boot.dart';
import '../data/db.dart';
import '../data/models.dart';
import '../data/vault.dart';
import '../state/providers.dart';
import 'demo_data.dart';
import 'sync/sync.dart';

const _appId = 'expense_tracker';
const _backupVersion = 1;

/// How the password of a protected backup becomes its key: Argon2id with
/// OWASP's recommended cost, which makes guessing passwords slow.
const _protection = 'argon2id-19456-2-1-chacha20poly1305';

Future<Vault> _vaultFor(String password, List<int> salt) async {
  final key = await DartArgon2id(
    memory: 19456,
    iterations: 2,
    parallelism: 1,
    hashLength: 32,
  ).deriveKey(secretKey: SecretKeyData(utf8.encode(password)), nonce: salt);
  return Vault(await key.extractBytes());
}

// Outside the class, because they run apart from the app's own thread.

Future<Uint8List> _protect((Uint8List, String) input) async {
  final salt = SecretKeyData.random(length: 16).bytes;
  final sealed = await (await _vaultFor(input.$2, salt)).seal(input.$1, context: _protection);
  return utf8.encode(
    jsonEncode({'app': _appId, 'protection': _protection, 'salt': base64Encode(salt), 'data': base64Encode(sealed)}),
  );
}

Future<Uint8List> _unprotect((Uint8List, String) input) async {
  final file = jsonDecode(utf8.decode(input.$1)) as Map;
  if (file['protection'] != _protection) {
    throw const FormatException('This backup was made by a newer version of the app.');
  }
  final vault = await _vaultFor(input.$2, base64Decode(file['salt'] as String));
  try {
    return await vault.open(base64Decode(file['data'] as String), context: _protection);
  } on SecretBoxAuthenticationError {
    throw const FormatException('That password does not open this backup.');
  }
}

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
  /// included so a backup restores completely on another device. With a
  /// [password] the file can only be read by someone who knows it.
  Future<Uint8List> exportJson({String password = ''}) async {
    final files = <String, String>{};
    for (final id in _attachmentIds()) {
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
    final bytes = utf8.encode(jsonEncode(doc));
    return password.isEmpty ? bytes : await compute(_protect, (bytes, password));
  }

  Set<String> _attachmentIds() => {
    for (final t in ref.read(transactionsProvider)) ...t.attachmentIds,
    for (final e in ref.read(sharedExpensesProvider)) ...e.attachmentIds,
  };

  /// Whether [bytes] is a backup that needs a password.
  static bool isProtected(Uint8List bytes) =>
      utf8.decode(bytes.take(200).toList(), allowMalformed: true).startsWith('{"app":"$_appId","protection":');

  /// Replaces everything in the app with the content of a backup made by
  /// [exportJson]. Throws a [FormatException] when the file is not a backup,
  /// or the [password] is not its own. Nothing has changed then.
  Future<void> restoreJson(Uint8List bytes, {String password = ''}) async {
    if (isProtected(bytes)) bytes = await compute(_unprotect, (bytes, password));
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
    // Read all of it before replacing anything, so that a damaged file leaves
    // the app as it was.
    final Map<Collection, List<Entity>> content;
    final photos = <String, Uint8List>{};
    try {
      final stores = decoded['stores'] as Map;
      final records = withFixedOwner({
        for (final store in Stores.collections)
          store: [
            for (final r in (stores[store] as List? ?? const []))
              if (r is Map) r.cast<String, Object?>(),
          ],
      });
      content = {for (final e in ref.read(collectionsProvider).entries) e.value: e.value.read(records[e.key]!)};
      final files = decoded['files'];
      if (files is Map) {
        for (final e in files.entries) {
          final id = e.key;
          if (id is String && AppDb.isFileId(id)) photos[id] = base64Decode(e.value as String);
        }
      }
    } catch (_) {
      throw const FormatException('This backup is damaged and cannot be restored.');
    }
    if (!content.values.expand((e) => e).any((e) => e is Person && e.isMe)) {
      throw const FormatException('This backup is missing its owner profile.');
    }

    await _db.removeDocument(DemoData.marker);
    for (final e in photos.entries) {
      await _db.writeFile(e.key, e.value);
    }
    for (final e in content.entries) {
      await e.key.replaceAll(e.value);
    }
    await _db.keepFiles(_attachmentIds());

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
    await _db.keepFiles(const {});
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
    await _db.compact();
    await ref.read(syncProvider.notifier).purge();
    _db.restartOtherTabs();
  }

  // -------------------------------------------------------------------------
  // CSV
  // -------------------------------------------------------------------------

  static final _day = DateFormat('yyyy-MM-dd');
  static final _time = DateFormat('HH:mm');

  /// Spreadsheets run a cell that starts like a formula, which a name on a
  /// receipt or in an imported file could abuse. A quote makes it plain text.
  /// A spreadsheet may also split the file at other signs than the one between
  /// its columns, so what follows one of those inside a text counts as well.
  static final _formula = RegExp(r'(^|[,;|\t\r\n])(?="*[=+\-@\t\r])');

  static String _text(String s) => s.replaceAllMapped(_formula, (m) => "${m[1]}'");

  static final _quoted = RegExp(r'''(^|[,;|\t\r\n])'(?="*[=+\-@\t\r])''');

  static String _plain(String s) => s.replaceAllMapped(_quoted, (m) => m[1]!);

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
          _text(t.currency),
          _text(categories[t.categoryId]?.name ?? ''),
          _text(accounts[t.accountId]?.name ?? ''),
          _text(accounts[t.toAccountId]?.name ?? ''),
          _text(t.payee),
          _text(t.note),
          _text(t.tags.join(' ')),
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
        for (final id in ids) _text(people[id]?.name ?? 'Someone'),
      ],
      for (final b in bills)
        [
          _day.format(b.date),
          _text(b.isPayment ? 'Payment' : b.description),
          _text(groups[b.groupId]?.name ?? ''),
          _text(categories[b.categoryId]?.name ?? ''),
          plainAmount(b.amount, b.currency),
          _text(b.currency),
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
      final categoryName = _plain(cell(row, iCategory));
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
          payee: _plain(cell(row, iPayee)),
          note: _plain(cell(row, iNote)),
          tags: [
            for (final t in _plain(cell(row, iTags)).split(RegExp(r'[\s,;]+')))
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
