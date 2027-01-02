import 'dart:typed_data';

import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/currencies.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../logic/habits.dart';
import '../../logic/ledger.dart';
import '../../logic/quick.dart';
import '../../logic/receipt_parser.dart';
import '../../services/ocr.dart';
import '../../services/problem_reports.dart';
import '../../services/temp_files.dart';
import '../../state/actions.dart';
import '../../state/providers.dart';
import '../app_keys.dart';
import '../split/shared_expense_form.dart';
import '../theme.dart';
import '../transactions/txn_form.dart';
import '../widgets/adaptive.dart';
import '../widgets/attachments.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';
import '../widgets/private.dart';
import 'saved_scan.dart';
import 'viewfinder.dart';

/// What the user wants to do with what was read.
enum ScanChoice { save, edit, split }

/// One payment read from a picture, together with what is known from before.
class Scanned {
  Scanned(this.read, {this.shop, this.category, this.image});

  final ParsedReceipt read;

  /// The shop it was recognised as, if the user has been there before.
  final Habit? shop;
  Category? category;

  /// The picture, unless it shows more than this payment.
  final Uint8List? image;

  /// Whether it looks like something that was added earlier.
  bool added = false;
  bool ticked = true;

  /// What the user wants to remember about it.
  String note = '';

  /// The same with [total], which the user says is the right one.
  Scanned withTotal(int total) =>
      Scanned(read.withTotal(total), shop: shop, category: category, image: image)..added = added;

  /// Whether nothing about it is in doubt, so that it can be saved without
  /// being looked at first.
  bool get isSure {
    final date = read.date, now = DateTime.now();
    return read.type == TxType.expense &&
        (read.total ?? 0) > 0 &&
        read.totalLabelled &&
        read.otherTotals.isEmpty &&
        !added &&
        category != null &&
        (read.categoryClear || shop != null) &&
        date != null &&
        now.difference(date).inDays <= 60 &&
        !date.isAfter(now.add(const Duration(days: 1)));
  }

  String get payee => shop?.payee ?? read.merchant ?? '';

  Txn txn(Account account, Fx fx, {List<String> attachmentIds = const []}) {
    final now = DateTime.now();
    final amount = read.total ?? 0;
    return Txn(
      id: newId(),
      type: read.type,
      amount: amount,
      currency: read.currency,
      accountId: account.id,
      accountAmount: fx.convert(amount, read.currency, account.currency),
      categoryId: category?.id,
      date: read.date ?? now,
      payee: payee,
      note: note,
      items: read.items,
      attachmentIds: attachmentIds,
      createdAt: now,
    );
  }
}

class ScanResult {
  const ScanResult(this.scanned, this.choice, {this.unseen = false}) : message = null;

  /// Several payments were found and saved on the spot.
  const ScanResult.saved(this.message) : scanned = null, choice = ScanChoice.save, unseen = false;

  final Scanned? scanned;
  final ScanChoice choice;
  final String? message;

  /// It was read so clearly that the user was not asked.
  final bool unseen;
}

/// Reads receipts and screenshots and lets the user check what was found.
/// [pictures] were already chosen, in another app. [standalone] is for when no
/// entry is being filled in behind it.
Future<ScanResult?> scanReceipt(BuildContext context, {bool standalone = false, List<String> pictures = const []}) =>
    openModal<ScanResult>(context, ScanReceiptPage(standalone: standalone, pictures: pictures));

/// Scans, then saves or opens the right form with everything filled in.
/// Completes with a line saying what was saved, or null when nothing was.
Future<String?> startScanFlow(BuildContext context, WidgetRef ref, {List<String> pictures = const []}) async {
  final result = await scanReceipt(context, standalone: true, pictures: pictures);
  final found = result?.scanned;
  if (found == null || !context.mounted) return result?.message;
  final r = found.read;
  if (result!.choice == ScanChoice.split) {
    await openSharedExpenseForm(
      context,
      draft: SharedExpenseDraft(
        description: found.payee,
        amount: r.total ?? 0,
        currency: r.currency,
        date: r.date,
        note: found.note,
        categoryId: found.category?.id,
        items: r.items,
        receiptImage: found.image,
      ),
    );
    return null;
  }
  final account = ref.read(actionsProvider).defaultAccount();
  if (result.choice == ScanChoice.save && account != null) {
    final actions = ref.read(actionsProvider);
    final photo = found.image == null ? null : await actions.saveAttachment(found.image!);
    final txn = found.txn(account, ref.read(fxProvider), attachmentIds: [?photo]);
    await actions.saveTxn(txn);
    final message = savedMessage(ref, txn);
    // What was shared from another app goes straight back there.
    if (result.unseen && pictures.isEmpty && context.mounted) {
      await showSavedScan(context, ref, txn, message);
      return message;
    }
    toast(
      message,
      actionLabel: 'Edit',
      onAction: () {
        final context = rootNavigatorKey.currentContext;
        if (context != null) openTxnForm(context, existing: txn);
      },
    );
    return message;
  }
  return openTxnForm(
    context,
    receiptImage: found.image,
    template: Txn.fromJson({
      ...found
          .txn(
            account ?? const Account(id: '', name: '', type: AccountType.other, currency: 'USD', color: 0, icon: ''),
            ref.read(fxProvider),
          )
          .toJson(),
      'id': '',
    }),
  );
}

class ScanReceiptPage extends ConsumerStatefulWidget {
  const ScanReceiptPage({super.key, this.standalone = false, this.pictures = const []});

  final bool standalone;

  /// Paths of pictures to read right away.
  final List<String> pictures;

  @override
  ConsumerState<ScanReceiptPage> createState() => _ScanReceiptPageState();
}

class _ScanReceiptPageState extends ConsumerState<ScanReceiptPage> {
  Uint8List? _image;
  List<Scanned>? _found;
  Account? _account;
  bool _busy = false;
  bool _pasting = false;
  bool _saving = false;
  String _progress = '';
  String? _message;
  final _text = TextEditingController();
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    prepareReading();
    if (widget.pictures.isEmpty) {
      if (!hasViewfinder) WidgetsBinding.instance.addPostFrameCallback((_) => _choose());
      return;
    }
    _busy = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _read([for (final p in widget.pictures) XFile(p)]));
  }

  @override
  void dispose() {
    endReading();
    _text.dispose();
    _note.dispose();
    super.dispose();
  }

  /// Many phones outside the US are set to American English, but the receipts
  /// there are not.
  bool get _monthFirst => (Intl.defaultLocale ?? '').endsWith('US') && ref.read(settingsProvider).baseCurrency == 'USD';

  /// What [text] says, completed with what is known from earlier entries.
  List<Scanned> _parse(String text, {Uint8List? image}) {
    final entries = parseEntries(
      text,
      defaultCurrency: ref.read(settingsProvider).baseCurrency,
      monthFirst: _monthFirst,
    );
    final txns = ref.read(transactionsProvider);
    final categories = ref.read(categoriesProvider);
    return [
      for (final r in entries)
        () {
          final kind = r.type == TxType.income ? CategoryKind.income : CategoryKind.expense;
          final shop = knownShop(txns, r.merchant, r.type);
          var usual = ref.read(categoryMapProvider)[shop?.categoryId];
          if (usual != null && (usual.archived || usual.kind != kind)) usual = null;
          final read = builtInCategory(categories, r.categoryHint);
          // Once or twice can have been a mistake. After that it is how the
          // user wants it, whatever the receipt says.
          final settled = (shop?.uses ?? 0) > 2 || !r.categoryClear;
          return Scanned(
            r,
            shop: shop,
            category: settled ? usual ?? read : read ?? usual,
            image: entries.length == 1 ? image : null,
          );
        }(),
    ];
  }

  Future<void> _choose() async {
    final List<XFile> files;
    try {
      files = await ImagePicker().pickMultiImage(maxWidth: 2200, imageQuality: 85);
    } catch (e, stack) {
      problemReports.report(e, stack, 'scan.camera');
      setState(() => _message = 'The photo library could not be opened.');
      return;
    }
    if (files.isNotEmpty && mounted) await _read(files);
  }

  Future<void> _read(List<XFile> files) async {
    try {
      await _readEach(files);
    } finally {
      await clearTempFiles();
    }
  }

  Future<void> _readEach(List<XFile> files) async {
    final found = <Scanned>[];
    final earlier = [...ref.read(transactionsProvider)];
    for (final (i, file) in files.indexed) {
      final Uint8List bytes;
      var text = '';
      try {
        bytes = await file.readAsBytes();
      } catch (e, stack) {
        problemReports.report(e, stack, 'scan.photo');
        continue;
      }
      if (!mounted) return;
      setState(() {
        _busy = true;
        _message = null;
        _image = bytes;
        _progress = files.length == 1 ? 'Reading the picture…' : 'Reading ${i + 1} of ${files.length}…';
      });
      try {
        text = await recognizeReceiptText(bytes);
      } catch (e, stack) {
        problemReports.report(e, stack, 'scan.read');
      }
      if (!mounted) return;
      final here = _parse(text, image: bytes);
      // Two screenshots of one history often overlap.
      final seen = [for (final s in here) _asTxn(s)];
      for (final (n, s) in here.indexed) {
        s.added = s.read.total != null && alreadyAdded(earlier, seen[n]);
        s.ticked = !s.added && !s.read.isTopUp;
      }
      earlier.addAll(seen);
      found.addAll(here);
    }
    if (found.length == 1 && found.single.isSure && ref.read(settingsProvider).quickSave) {
      // On the add screen it fills that in, which has its own Save button.
      final choice = widget.standalone ? ScanChoice.save : ScanChoice.edit;
      return Navigator.pop(context, ScanResult(found.single, choice, unseen: true));
    }
    _show(found);
  }

  Txn _asTxn(Scanned s) => s.txn(
    const Account(id: '', name: '', type: AccountType.other, currency: 'USD', color: 0, icon: ''),
    ref.read(fxProvider),
  );

  void _show(List<Scanned> found) {
    // With several, the ones without an amount are nothing to save.
    final useful = found.length == 1 ? found : [...found.where((s) => (s.read.total ?? 0) > 0)];
    _note.clear();
    setState(() {
      _busy = false;
      _pasting = false;
      _found = useful.isEmpty ? null : useful;
      _account ??= ref.read(actionsProvider).defaultAccount();
      _message = useful.isEmpty || useful.first.read.isEmpty
          ? 'No payment could be read. Try a sharper picture, or a receipt lying flat in good light.'
          : null;
    });
  }

  void _parsePasted() {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    final found = _parse(text);
    final earlier = ref.read(transactionsProvider);
    for (final s in found) {
      s.added = s.read.total != null && alreadyAdded(earlier, _asTxn(s));
      s.ticked = !s.added && !s.read.isTopUp;
    }
    _show(found);
  }

  void _finish(ScanChoice choice) =>
      Navigator.pop(context, ScanResult(_found!.single..note = _note.text.trim(), choice));

  Future<void> _chooseCategory(Scanned s) async {
    final kind = s.read.type == TxType.income ? CategoryKind.income : CategoryKind.expense;
    final c = await pickCategory(context, ref, kind, selected: s.category?.id);
    if (c == null || !mounted) return;
    setState(() {
      // The same shop further down the list goes along.
      for (final other in _found!) {
        final same = other.read.type == s.read.type && shopKey(other.payee) == shopKey(s.payee);
        if (identical(other, s) || (same && s.payee.isNotEmpty)) other.category = c;
      }
    });
  }

  Future<void> _saveAll() async {
    final account = _account;
    if (_saving) return;
    if (account == null) return toast('Choose an account.');
    setState(() => _saving = true);
    final actions = ref.read(actionsProvider);
    final fx = ref.read(fxProvider);
    final txns = <Txn>[];
    for (final s in _found!.where((s) => s.ticked)) {
      final photo = s.image == null ? null : await actions.saveAttachment(s.image!);
      txns.add(s.txn(account, fx, attachmentIds: [?photo]));
    }
    await actions.addTxns(txns);
    tapFeedback(ref);
    if (!mounted) return;
    final message = txns.length == 1 ? '1 entry added' : '${txns.length} entries added';
    Navigator.pop(context, ScanResult.saved(message));
    toast(message, actionLabel: 'Undo', onAction: () => actions.deleteTxns(txns));
  }

  @override
  Widget build(BuildContext context) =>
      (!_busy && !_pasting && _found == null
              ? Viewfinder(
                  message: _message,
                  onTaken: (picture) => _read([picture]),
                  onChoose: _choose,
                  onPaste: () => setState(() => _pasting = true),
                  onClose: () => Navigator.pop(context),
                )
              : _page(context))
          .private(PrivateScreen.entries, income: _found?.any((s) => s.read.type == TxType.income) ?? false);

  Widget _page(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        icon: const Icon(Icons.close_rounded),
        tooltip: 'Close',
        onPressed: () => Navigator.pop(context),
      ),
      title: const Text('Receipt or screenshot'),
      actions: [
        if (_found != null)
          TextButton(
            onPressed: () => setState(() {
              _found = null;
              _image = null;
              _message = null;
            }),
            child: const Text('Scan again'),
          ),
      ],
    ),
    body: SafeArea(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: _busy
            ? _scanning(context)
            : _found != null
            ? (_found!.length == 1 ? _review(context, _found!.single) : _list(context, _found!))
            : _pasteView(context),
      ),
    ),
  );

  Widget _pasteView(BuildContext context) => Padding(
    key: const ValueKey('paste'),
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: TextField(
            controller: _text,
            autofocus: true,
            maxLines: null,
            expands: true,
            textAlignVertical: TextAlignVertical.top,
            decoration: const InputDecoration(hintText: 'Paste the receipt or order confirmation here'),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(onPressed: () => setState(() => _pasting = false), child: const Text('Back')),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(onPressed: _parsePasted, child: const Text('Read it')),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _scanning(BuildContext context) => Center(
    key: const ValueKey('scanning'),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_image != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: SizedBox(
              width: 220,
              height: 300,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Photo(_image!, size: 300),
                  // A light bar sweeping down the receipt while it is read.
                  Align(
                    alignment: Alignment.topCenter,
                    child:
                        Container(
                              height: 60,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    context.scheme.primary.withValues(alpha: 0),
                                    context.scheme.primary.withValues(alpha: 0.55),
                                  ],
                                ),
                              ),
                            )
                            .animate(onPlay: (c) => c.repeat())
                            .moveY(begin: -60, end: 300, duration: 1200.ms, curve: Curves.easeInOut),
                  ),
                ],
              ),
            ),
          )
        else
          const CircularProgressIndicator(),
        const SizedBox(height: 20),
        Text(_progress, style: context.text.titleMedium),
      ],
    ),
  );

  Widget _review(BuildContext context, Scanned found) {
    final r = found.read;
    final category = found.category;
    final muted = context.scheme.onSurfaceVariant;
    Widget row(IconData icon, String label, Widget value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 20, color: muted),
          const SizedBox(width: 12),
          Text(label, style: context.text.bodyMedium?.copyWith(color: muted)),
          const SizedBox(width: 12),
          Expanded(
            child: Align(alignment: Alignment.centerRight, child: value),
          ),
        ],
      ),
    );
    Widget text(String? v) => Text(
      v ?? 'Not found',
      style: context.text.bodyLarge?.copyWith(
        fontWeight: FontWeight.w600,
        color: v == null ? context.scheme.outline : null,
      ),
      textAlign: TextAlign.end,
    );
    Widget money(int? v) => v == null
        ? text(null)
        : MoneyText(v, r.currency, style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w700));

    return Column(
      key: const ValueKey('review'),
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            children: [
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Panel(
                    color: context.scheme.secondaryContainer,
                    padding: const EdgeInsets.all(14),
                    child: Text(_message!, style: TextStyle(color: context.scheme.onSecondaryContainer)),
                  ),
                ),
              if (found.added)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Panel(
                    color: context.scheme.secondaryContainer,
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      'You already have an entry like this on that day.',
                      style: TextStyle(color: context.scheme.onSecondaryContainer),
                    ),
                  ),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_image != null) ...[
                    GestureDetector(
                      onTap: () => showPhoto(context, _image!),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: SizedBox(width: 96, height: 128, child: Photo(_image!, size: 128)),
                      ),
                    ),
                    const SizedBox(width: 16),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.type == TxType.income ? 'Money in' : 'Total',
                          style: context.text.labelLarge?.copyWith(color: muted),
                        ),
                        if (r.total == null)
                          Text('Not found', style: context.text.headlineMedium?.copyWith(color: context.scheme.outline))
                        else
                          MoneyText(
                            r.total!,
                            r.currency,
                            style: context.text.headlineMedium,
                            sign: r.type == TxType.income,
                            color: r.type == TxType.income ? context.colors.income : null,
                          ),
                        if (r.otherTotals.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Wrap(
                              spacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text('Or is it', style: context.text.bodySmall?.copyWith(color: muted)),
                                for (final v in r.otherTotals)
                                  ActionChip(
                                    label: Text(formatMoney(v, r.currency)),
                                    onPressed: () => setState(() => _found = [found.withTotal(v)]),
                                  ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 6),
                        Text(
                          found.payee.isNotEmpty
                              ? found.payee
                              : r.type == TxType.income
                              ? 'Unknown sender'
                              : 'Unknown shop',
                          style: context.text.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        OptionPill(
                          icon: category == null ? Icons.category_rounded : iconFor(category.icon),
                          iconColor: category == null ? null : Color(category.color),
                          label: category?.name ?? 'Choose category',
                          tooltip: 'Category',
                          onTap: () => _chooseCategory(found),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _note,
                textCapitalization: TextCapitalization.sentences,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText: 'Add a note (optional)',
                  prefixIcon: Icon(Icons.notes_rounded),
                ),
              ),
              const SizedBox(height: 16),
              Panel(
                child: Column(
                  children: [
                    row(
                      Icons.event_rounded,
                      'Date',
                      text(
                        r.date == null
                            ? null
                            : '${friendlyDay(r.date!)}${r.date!.hour + r.date!.minute > 0 ? ', ${timeOfDay(r.date!)}' : ''}',
                      ),
                    ),
                    row(
                      Icons.payments_rounded,
                      'Currency',
                      text('${currencyOf(r.currency).flag} ${r.currency}${r.currencyDetected ? '' : ' (assumed)'}'),
                    ),
                    if (r.subtotal != null) row(Icons.functions_rounded, 'Subtotal', money(r.subtotal)),
                    if (r.tax != null) row(Icons.receipt_long_rounded, 'Tax', money(r.tax)),
                    if (r.tip != null) row(Icons.volunteer_activism_rounded, 'Tip or service', money(r.tip)),
                    if (r.discount != null) row(Icons.sell_rounded, 'Discount', money(r.discount)),
                  ],
                ),
              ),
              if (r.items.isNotEmpty) ...[
                const SizedBox(height: 16),
                SectionTitle('${r.items.length} items'),
                Panel(
                  child: Column(
                    children: [
                      for (final (i, item) in r.items.indexed)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.quantity == 1
                                      ? item.name
                                      : '${item.quantity.toStringAsFixed(item.quantity.truncateToDouble() == item.quantity ? 0 : 1)} × ${item.name}',
                                ),
                              ),
                              MoneyText(
                                item.amount,
                                r.currency,
                                style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ).entrance(i),
                    ],
                  ),
                ),
              ],
              if (r.rawText.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                ExpansionTile(
                  tilePadding: const EdgeInsets.symmetric(horizontal: 4),
                  shape: const Border(),
                  title: Text('Text that was read', style: context.text.titleSmall),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SelectableText(
                        r.rawText,
                        style: context.text.bodySmall?.copyWith(fontFamily: 'monospace', color: muted),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Row(
            children: [
              if (widget.standalone && r.type == TxType.expense) ...[
                Expanded(
                  child: OutlinedButton(onPressed: () => _finish(ScanChoice.split), child: const Text('Split')),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: OutlinedButton(onPressed: () => _finish(ScanChoice.edit), child: const Text('Edit')),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: (r.total ?? 0) > 0 ? () => _finish(ScanChoice.save) : null,
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Save'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Several payments, to tick and save together.
  Widget _list(BuildContext context, List<Scanned> found) {
    final muted = context.scheme.onSurfaceVariant;
    final count = found.where((s) => s.ticked).length;
    final account = _account;
    return Column(
      key: const ValueKey('list'),
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
            children: [
              for (final (i, s) in found.indexed)
                Opacity(
                  opacity: s.ticked ? 1 : 0.55,
                  child: Row(
                    children: [
                      Checkbox(value: s.ticked, onChanged: (v) => setState(() => s.ticked = v!)),
                      IconButton(
                        tooltip: s.category?.name ?? 'Choose category',
                        padding: EdgeInsets.zero,
                        onPressed: () => _chooseCategory(s),
                        icon: IconBadge(
                          icon: s.category == null ? Icons.category_rounded : iconFor(s.category!.icon),
                          color: s.category == null ? context.scheme.outline : Color(s.category!.color),
                          size: 40,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => setState(() => s.ticked = !s.ticked),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        s.payee.isEmpty ? s.read.type.label : s.payee,
                                        style: context.text.titleSmall,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        [
                                          s.added
                                              ? 'Already added'
                                              : s.read.isTopUp
                                              ? 'Top-up, not income'
                                              : (s.category?.name ?? 'No category'),
                                          friendlyDay(s.read.date ?? DateTime.now()),
                                        ].join(' · '),
                                        style: context.text.bodySmall?.copyWith(color: muted),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                MoneyText(
                                  s.read.total!,
                                  s.read.currency,
                                  sign: s.read.type == TxType.income,
                                  style: context.text.titleSmall,
                                  color: s.read.type == TxType.income ? context.colors.income : null,
                                ),
                                const SizedBox(width: 8),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ).entrance(i),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Row(
            children: [
              if (ref.watch(activeAccountsProvider).length > 1 || account == null) ...[
                Flexible(
                  child: OptionPill(
                    icon: account == null ? Icons.account_balance_wallet_rounded : iconFor(account.icon),
                    iconColor: account == null ? null : Color(account.color),
                    label: account?.name ?? 'Choose account',
                    tooltip: 'Account for all of them',
                    onTap: () async {
                      final a = await pickAccount(context, ref, selected: account?.id);
                      if (a != null && mounted) setState(() => _account = a);
                    },
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: count == 0 || _saving ? null : _saveAll,
                  icon: const Icon(Icons.check_rounded),
                  label: Text(count == 0 ? 'Nothing ticked' : 'Add $count'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
