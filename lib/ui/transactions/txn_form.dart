import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/currencies.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../logic/details.dart';
import '../../logic/planning.dart';
import '../../logic/quick.dart';
import '../../services/app_lock.dart';
import '../../state/actions.dart';
import '../../state/providers.dart';
import '../app_keys.dart';
import '../scan/scan_receipt.dart';
import '../split/shared_expense_form.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/attachments.dart';
import '../widgets/common.dart';
import '../widgets/keypad.dart';
import '../widgets/pickers.dart';
import '../widgets/private.dart';
import 'again_row.dart';
import 'category_grid.dart';
import 'item_chips.dart';

/// Opens the one screen everything is added and edited on. Completes with a
/// line saying what was saved, or null when it was closed without saving.
Future<String?> openTxnForm(
  BuildContext context, {
  Txn? existing,
  TxType type = TxType.expense,
  Txn? template,
  String? accountId,
  DateTime? date,
  Uint8List? receiptImage,
  Sharing sharing = justMe,
  bool split = false,
  String? amount,
  Category? hold,
  List<LineItem> items = const [],
  Found? found,
}) => openModal<String>(
  context,
  TxnForm(
    existing: existing,
    type: type,
    template: template,
    accountId: accountId,
    date: date,
    receiptImage: receiptImage,
    sharing: sharing,
    split: split,
    amount: amount,
    hold: hold,
    items: items,
    found: found,
  ),
);

class TxnForm extends ConsumerStatefulWidget {
  const TxnForm({
    super.key,
    this.existing,
    this.type = TxType.expense,
    this.template,
    this.accountId,
    this.date,
    this.receiptImage,
    this.sharing = justMe,
    this.split = false,
    this.amount,
    this.hold,
    this.items = const [],
    this.found,
    this.onSubmit,
  });

  /// The transaction being edited, or null for a new one.
  final Txn? existing;
  final TxType type;

  /// Values to start a new transaction from: a duplicate or a scanned receipt.
  final Txn? template;
  final String? accountId;

  /// The day a new transaction starts on. Defaults to now.
  final DateTime? date;

  /// A receipt photo to attach when the transaction is saved.
  final Uint8List? receiptImage;

  /// Who shares a new expense, when it is added for a friend or group.
  final Sharing sharing;

  /// Start by asking who shares the expense.
  final bool split;

  /// The amount a new entry starts with, as it was typed on a widget.
  final String? amount;

  /// A category to open at once, as if it had been held.
  final Category? hold;

  /// What was already picked, on a widget.
  final List<LineItem> items;

  /// What was understood of a notification or of something said.
  final Found? found;

  /// When set, the finished transaction is handed here instead of being
  /// saved. Used to edit what a repeating transaction records.
  final ValueChanged<Txn>? onSubmit;

  @override
  ConsumerState<TxnForm> createState() => _TxnFormState();
}

class _TxnFormState extends ConsumerState<TxnForm> {
  late TxType _type;
  late String _currency;
  late final CalcController _calc;
  Account? _account;
  Account? _toAccount;
  Category? _category;
  late DateTime _date;
  final _payee = TextEditingController();
  final _note = TextEditingController();
  List<String> _tags = [];
  List<String> _attachments = [];
  List<LineItem> _items = [];
  Uint8List? _pendingPhoto;

  /// What the account is charged when paying in another currency.
  int? _accountAmount;

  /// What the destination account receives on a cross-currency transfer.
  int? _toAmount;
  Frequency? _repeat;
  bool _exclude = false;
  bool _pending = false;
  bool _currencyChosen = false;
  bool _saving = false;

  /// Whether this became a transfer because a card is being paid off.
  bool _payingCard = false;

  /// The form as it last looked. Once saving starts it stays that way, so that
  /// nothing competes with the animation over it.
  Widget? _form;
  bool _frozen = false;

  /// Saved by tapping a category, so no Save button has to appear.
  bool _tapSaved = false;
  late Sharing _sharing = widget.sharing;

  /// What the closing animation shows, once something was saved.
  _Saved? _saved;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final src = widget.existing ?? widget.template;
    final settings = ref.read(settingsProvider);
    final accounts = ref.read(accountMapProvider);
    final active = ref.read(activeAccountsProvider);

    _type = src?.type ?? widget.type;
    _account =
        accounts[src?.accountId] ??
        accounts[widget.accountId] ??
        accounts[settings.defaultAccountId] ??
        active.firstOrNull;
    _toAccount = accounts[src?.toAccountId];
    final found = widget.found;
    _currency = src?.currency ?? found?.currency ?? _account?.currency ?? settings.baseCurrency;
    _currencyChosen = src != null || found?.currency != null;
    _category = ref.read(categoryMapProvider)[src?.categoryId ?? found?.categoryId];
    _date = src?.date ?? widget.date ?? found?.date ?? DateTime.now();
    _payee.text = src?.payee ?? found?.payee ?? '';
    _note.text = src?.note ?? '';
    _tags = [...?src?.tags];
    _items = [...?src?.items, ...widget.items];
    _pendingPhoto = widget.receiptImage;
    if (widget.existing != null) {
      _attachments = [...widget.existing!.attachmentIds];
      _exclude = widget.existing!.excludeFromReports;
      _pending = widget.existing!.pending;
      if (_account != null && _account!.currency != _currency) {
        _accountAmount = widget.existing!.accountAmount;
      }
      _toAmount = widget.existing!.toAmount;
    }
    _calc = CalcController(
      decimals: currencyOf(_currency).decimals,
      initial: switch (src?.amount ?? found?.amount ?? 0) {
        0 => widget.amount ?? '',
        final amount => plainAmount(amount, _currency),
      },
    )..addListener(_onAmount);
    if (_sharing.groupId != null) _useGroupCurrency();
    final hold = widget.hold;
    if (hold != null) WidgetsBinding.instance.addPostFrameCallback((_) => _pickSuboption(hold));
    if (widget.split) WidgetsBinding.instance.addPostFrameCallback((_) => _pickSharing());
  }

  @override
  void dispose() {
    _calc.dispose();
    _payee.dispose();
    _note.dispose();
    super.dispose();
  }

  void _onAmount() => setState(() {
    // A typed conversion no longer applies once the amount changes.
    _accountAmount = null;
    _toAmount = null;
  });

  int get _amount => fromMajor(_calc.value ?? 0, _currency);

  CategoryKind get _kind => _type == TxType.income ? CategoryKind.income : CategoryKind.expense;

  void _setType(TxType t) => setState(() {
    _type = t;
    _payingCard = false;
    if (_category != null && _category!.kind != _kind) _category = null;
    if (t == TxType.transfer && _account != null) _setCurrency(_account!.currency, chosen: false);
  });

  void _setCurrency(String code, {bool chosen = true}) {
    _currency = code;
    _currencyChosen = chosen;
    _calc.decimals = currencyOf(code).decimals;
    _accountAmount = null;
    _toAmount = null;
  }

  Future<void> _pickCurrency() async {
    final code = await pickCurrency(context, ref, selected: _currency);
    if (code != null) setState(() => _setCurrency(code));
  }

  Future<void> _pickAccount({bool destination = false}) async {
    final a = await pickAccount(
      context,
      ref,
      selected: destination ? _toAccount?.id : _account?.id,
      exclude: destination ? _account?.id : null,
      title: destination ? 'To account' : (_type == TxType.transfer ? 'From account' : 'Account'),
    );
    if (a == null) return;
    setState(() {
      if (destination) {
        _toAccount = a;
        _toAmount = null;
      } else {
        _account = a;
        if (_toAccount?.id == a.id) _toAccount = null;
        if (!_currencyChosen || _type == TxType.transfer) _setCurrency(a.currency, chosen: false);
        _accountAmount = null;
      }
    });
  }

  bool get _isShared => _type == TxType.expense && _sharing.friendIds.isNotEmpty;

  /// Whether this is a plain new entry, the only kind that can be shared.
  bool get _isNew => !_isEdit && widget.onSubmit == null;

  void _useGroupCurrency() {
    final group = ref.read(groupMapProvider)[_sharing.groupId];
    if (group != null && !_currencyChosen && _calc.isEmpty) _setCurrency(group.currency, chosen: false);
  }

  Future<void> _pickSharing() async {
    final picked = await pickSharing(context, selected: _sharing);
    if (picked == null || !mounted) return;
    setState(() {
      _sharing = picked;
      _useGroupCurrency();
    });
  }

  /// A blank new expense or income is saved as soon as a category is tapped,
  /// once an amount is in. Edits, duplicates and scanned receipts wait for
  /// the Save button, because their details are still being reviewed.
  bool get _quickSave =>
      !_isEdit &&
      widget.onSubmit == null &&
      widget.template == null &&
      _pendingPhoto == null &&
      _type != TxType.transfer &&
      ref.read(settingsProvider).quickSave;

  void _chooseCategory(Category c, [Offset? from]) {
    if (c.id == cardPaymentCategory && _payCard()) return;
    _tapSaved = _quickSave && _amount > 0;
    setState(() => _category = c);
    if (_tapSaved) _save(from: from);
  }

  Future<void> _pickCategory() async {
    final c = await pickCategory(context, ref, _kind, selected: _category?.id);
    if (c != null && mounted) _chooseCategory(c);
  }

  /// Pressing and holding a category narrows it down first.
  Future<void> _pickSuboption(Category held, [Offset? from]) async {
    final picked = await pickSuboption(
      context,
      held,
      selected: _category?.id,
      items: _items,
      saves: _quickSave && _amount > 0,
    );
    if (picked == null || !mounted) return;
    _items = picked.items;
    if (picked.payee != null) _payee.text = picked.payee!;
    _chooseCategory(picked.category, from);
  }

  /// Turns a new entry into a transfer to the credit card, if one is kept as
  /// an account, so that what was bought with it is not counted twice.
  bool _payCard() {
    final accounts = ref.read(activeAccountsProvider);
    final card = accounts.where((a) => a.type == AccountType.card).firstOrNull;
    if (card == null || !_isNew) return false;
    setState(() {
      _setType(TxType.transfer);
      _payingCard = true;
      _toAccount = card;
      if (_account?.type == AccountType.card) {
        _account = accounts.where((a) => a.type != AccountType.card).firstOrNull;
      }
    });
    return true;
  }

  /// Shows that the entry was saved, then closes the screen. The animation
  /// starts where the finger was.
  Future<void> _close(
    String message,
    Category? category,
    Offset? from, {
    String? action,
    VoidCallback? onAction,
  }) async {
    if (!mounted) return;
    if (!MediaQuery.disableAnimationsOf(context)) {
      setState(() => _saved = _Saved(formatMoney(_amount, _currency), category, from));
      await Future<void>.delayed(const Duration(milliseconds: 620));
      if (!mounted) return;
    }
    Navigator.pop(context, message);
    toast(message, actionLabel: action, onAction: onAction);
  }

  /// Records a frequent purchase again without typing anything.
  Future<void> _addAgain(Txn source, Offset from) async {
    if (_saving) return;
    setState(() => _saving = true);
    await WidgetsBinding.instance.endOfFrame;
    final actions = ref.read(actionsProvider);
    final txn = await actions.repeatTxn(source);
    tapFeedback(ref);
    if (!mounted) return;
    _calc.setText(plainAmount(txn.amount, txn.currency));
    await _close(
      savedMessage(ref, txn),
      ref.read(categoryMapProvider)[txn.categoryId],
      from,
      action: 'Undo',
      onAction: () => actions.deleteTxn(txn),
    );
  }

  Future<void> _pickDate() async {
    final d = await pickDate(context, _date, withTime: true);
    if (d != null) setState(() => _date = d);
  }

  Future<void> _addTag() async {
    final tag = await promptText(context, title: 'Add a tag', hint: 'For example: holiday', confirmLabel: 'Add');
    final clean = tag?.replaceAll('#', '').trim().toLowerCase();
    if (clean == null || clean.isEmpty || _tags.contains(clean)) return;
    setState(() => _tags = [..._tags, clean]);
  }

  Future<void> _addPhoto() async {
    final bytes = await pickPhoto(context);
    if (bytes == null) return;
    final id = await ref.read(actionsProvider).saveAttachment(bytes);
    if (mounted) setState(() => _attachments = [..._attachments, id]);
  }

  /// The amount charged to the account in its own currency.
  int _chargedAmount() {
    final account = _account;
    if (account == null || account.currency == _currency) return _amount;
    return _accountAmount ?? ref.read(fxProvider).convert(_amount, _currency, account.currency);
  }

  int _receivedAmount() {
    final to = _toAccount;
    if (to == null || to.currency == _currency) return _amount;
    return _toAmount ?? ref.read(fxProvider).convert(_amount, _currency, to.currency);
  }

  Future<void> _editConverted({required bool destination}) async {
    final currency = destination ? _toAccount!.currency : _account!.currency;
    final v = await promptAmount(
      context,
      title: destination ? 'Amount received' : 'Amount charged to the account',
      currency: currency,
      initial: destination ? _receivedAmount() : _chargedAmount(),
    );
    if (v == null || v <= 0) return;
    setState(() => destination ? _toAmount = v : _accountAmount = v);
  }

  Future<void> _scan() async {
    final result = await scanReceipt(context);
    if (result == null || !mounted) return;
    final found = result.scanned;
    if (found == null) return Navigator.pop(context, result.message);
    final r = found.read;
    setState(() {
      _type = r.type;
      _setCurrency(r.currency);
      if (r.total != null) _calc.setText(plainAmount(r.total!, r.currency));
      if (found.payee.isNotEmpty) _payee.text = found.payee;
      if (r.date != null) _date = r.date!;
      _items = r.items;
      if (_category?.kind != _kind) _category = null;
      _category = found.category ?? _category;
      _pendingPhoto = found.image;
      if (found.note.isNotEmpty) _note.text = found.note;
    });
    if (result.choice == ScanChoice.save) await _save();
  }

  String? _problem() {
    if (_amount <= 0) return 'Enter an amount.';
    if (_account == null) return 'Choose an account.';
    if (_type == TxType.transfer) {
      if (_toAccount == null) return 'Choose the account to transfer to.';
      if (_toAccount!.id == _account!.id) return 'Choose two different accounts.';
    }
    return null;
  }

  Txn _build({required List<String> attachments}) {
    final existing = widget.existing;
    final transfer = _type == TxType.transfer;
    return Txn(
      id: existing?.id ?? newId(),
      type: _type,
      amount: _amount,
      currency: _currency,
      accountId: _account!.id,
      accountAmount: _chargedAmount(),
      toAccountId: transfer ? _toAccount!.id : null,
      toAmount: transfer ? _receivedAmount() : null,
      categoryId: transfer ? null : _category?.id,
      date: _date,
      payee: _payee.text.trim(),
      note: _note.text.trim(),
      tags: _tags,
      attachmentIds: attachments,
      items: _items,
      recurringId: existing?.recurringId,
      sharedExpenseId: existing?.sharedExpenseId,
      excludeFromReports: _exclude,
      pending: _pending,
      createdAt: existing?.createdAt ?? DateTime.now(),
    );
  }

  Future<void> _save({Offset? from}) async {
    final problem = _problem();
    if (problem != null) {
      toast(problem);
      return;
    }
    if (_saving) return;
    if (widget.onSubmit != null) {
      widget.onSubmit!(_build(attachments: const []));
      Navigator.pop(context);
      return;
    }
    setState(() => _saving = true);
    // Show what was tapped before the work starts.
    await WidgetsBinding.instance.endOfFrame;
    final actions = ref.read(actionsProvider);
    final attachments = [..._attachments];
    if (_pendingPhoto != null) attachments.add(await actions.saveAttachment(_pendingPhoto!));
    if (_isShared) return _saveShared(attachments, from);
    final txn = _build(attachments: attachments);
    await actions.saveTxn(txn);

    if (_repeat != null && !_isEdit) {
      final rule = Recurring(
        id: newId(),
        template: txn.copyWith(attachmentIds: const []),
        frequency: _repeat!,
        startDate: _date,
        nextDate: advance(_date, _repeat!, 1, _date.day),
      );
      await ref.read(recurringProvider.notifier).upsert(rule);
      await actions.saveTxn(txn.copyWith(recurringId: rule.id));
    }
    tapFeedback(ref);
    if (!mounted) return;
    if (_isEdit) {
      Navigator.pop(context, 'Changes saved');
      toast('Changes saved');
      return;
    }
    // A quick save closes the screen at once, so the way back in is right here.
    await _close(
      savedMessage(ref, txn),
      _category,
      from,
      action: 'Edit',
      onAction: () {
        final context = rootNavigatorKey.currentContext;
        if (context != null) openTxnForm(context, existing: txn);
      },
    );
  }

  /// What a shared bill is called when it has no field for the details.
  String _describe(String fallback) => [
    _payee.text.trim(),
    itemLine(_items),
    _category?.name ?? '',
  ].firstWhere((s) => s.isNotEmpty, orElse: () => fallback);

  Future<void> _saveShared(List<String> attachments, Offset? from) async {
    final bill = await ref
        .read(actionsProvider)
        .splitEqually(
          description: _describe('Shared expense'),
          amount: _amount,
          currency: _currency,
          date: _date,
          friendIds: _sharing.friendIds,
          groupId: _sharing.groupId,
          categoryId: _category?.id,
          accountId: _account?.id,
          note: _note.text.trim(),
          attachmentIds: attachments,
        );
    tapFeedback(ref);
    if (!mounted) return;
    await _close(
      '${formatMoney(_amount, _currency)} split with ${_sharingLabel()}',
      _category,
      from,
      action: 'Edit',
      onAction: () {
        final context = rootNavigatorKey.currentContext;
        if (context != null) openSharedExpenseForm(context, existing: bill);
      },
    );
  }

  /// "Maya", "3 friends" or the group's name.
  String _sharingLabel() {
    final group = ref.read(groupMapProvider)[_sharing.groupId];
    if (group != null) return group.name;
    final ids = _sharing.friendIds;
    return ids.length == 1 ? ref.read(personMapProvider)[ids.first]?.firstName ?? 'a friend' : '${ids.length} friends';
  }

  Future<void> _delete() async {
    final ok = await confirm(context, title: 'Delete this transaction?');
    if (!ok || !mounted) return;
    await ref.read(actionsProvider).deleteTxn(widget.existing!);
    if (mounted) Navigator.pop(context);
    toast('Transaction deleted');
  }

  /// Moves on to the full split form, for anything but "I paid, split equally".
  void _openSplitForm() {
    final draft = SharedExpenseDraft(
      description: _describe(''),
      note: _note.text.trim(),
      amount: _amount,
      currency: _currency,
      date: _date,
      categoryId: _category?.id,
      accountId: _account?.id,
      items: [
        for (final i in _items)
          if (i.amount != 0) i,
      ],
      receiptImage: _pendingPhoto,
      friendIds: _sharing.friendIds,
    );
    final groupId = _sharing.groupId;
    final rootContext = rootNavigatorKey.currentContext;
    Navigator.of(context).pop();
    if (rootContext != null) openSharedExpenseForm(rootContext, draft: draft, groupId: groupId);
  }

  // -------------------------------------------------------------------------
  // UI
  // -------------------------------------------------------------------------

  static const _amountHeight = 124.0;
  static const _optionsHeight = 40.0;
  static const _guideHeight = 44.0;
  static const _noteHeight = 62.0;

  @override
  Widget build(BuildContext context) {
    if (!_frozen) {
      _form = _buildForm();
      _frozen = _saving;
    }
    return Stack(
      children: [
        TickerMode(
          enabled: !_saving,
          child: RepaintBoundary(child: _form),
        ),
        if (_saved != null) Positioned.fill(child: _SavedOverlay(_saved!)),
      ],
    ).private(PrivateScreen.entries, income: _type == TxType.income);
  }

  Widget _buildForm() {
    final transfer = _type == TxType.transfer;
    final account = _account;
    final foreign = !transfer && account != null && account.currency != _currency && _amount > 0;
    final received = transfer && _toAccount != null && _toAccount!.currency != _currency && _amount > 0;
    final mirrored = widget.existing?.sharedExpenseId != null;
    final notes = [
      if (mirrored)
        const _NoteLine(icon: Icons.people_rounded, text: 'This belongs to a shared bill. Edit the bill to change it.'),
      if (_isShared) _splitLine(),
      if (_payingCard)
        const _NoteLine(
          icon: Icons.credit_card_rounded,
          text: 'Saved as a transfer, so what you bought with the card isn\'t counted twice.',
        ),
      if (foreign)
        _NoteLine(
          icon: Icons.currency_exchange_rounded,
          text: '${formatMoney(_chargedAmount(), account.currency)} from ${account.name}',
          onTap: () => _editConverted(destination: false),
        ),
      if (received)
        _NoteLine(
          icon: Icons.currency_exchange_rounded,
          text: '${_toAccount!.name} receives ${formatMoney(_receivedAmount(), _toAccount!.currency)}',
          onTap: () => _editConverted(destination: true),
        ),
    ];
    // Until a category is picked, tapping one is how a new entry is saved.
    final needsSave = !_quickSave || (_category != null && !_tapSaved);

    final entry = Expanded(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final fixed = _amountHeight + _optionsHeight + _guideHeight + notes.length * _noteHeight + 8;
          final free = constraints.maxHeight - fixed;
          final rows = (free / CategoryGrid.rowHeight).floor().clamp(1, 3);
          final needed = fixed + (transfer ? 96 : rows * CategoryGrid.rowHeight);
          // The amount takes whatever height is left over. On a very
          // short screen the whole part scrolls instead.
          return SingleChildScrollView(
            child: SizedBox(
              height: math.max(constraints.maxHeight, needed),
              child: Column(
                children: [
                  Expanded(
                    child: RepaintBoundary(child: Center(child: _amountDisplay())),
                  ),
                  SizedBox(height: _optionsHeight, child: _options()),
                  ...notes,
                  SizedBox(height: _guideHeight, child: _guide()),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: transfer
                        ? _transferFields()
                        : RepaintBoundary(
                            child: CategoryGrid(
                              kind: _kind,
                              selected: _category,
                              rows: rows,
                              lit: _amount > 0,
                              onSelected: _chooseCategory,
                              onHold: _pickSuboption,
                              onMore: _pickCategory,
                            ),
                          ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          );
        },
      ),
    );
    final haptics = ref.watch(settingsProvider.select((s) => s.haptics));
    final operators = ref.watch(settingsProvider.select((s) => s.calculatorKeys));
    Widget keys(double? keyHeight) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RepaintBoundary(
            child: AmountKeypad(
              controller: _calc,
              onSubmit: _save,
              haptics: haptics,
              operators: operators,
              keyHeight: keyHeight,
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: needsSave
                ? Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: FilledButton(
                        onPressed: _saving || _amount <= 0 ? null : _save,
                        child: Text(_isNew ? 'Save' : 'Save changes'),
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );

    final header = _header();

    // Everything has to fit above the keypad, so the largest text sizes stop
    // growing here. The amount itself is already large.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // In a wide but short space, such as a phone held sideways or half of
          // one that stands on a table, the keypad goes to the side.
          final Size(:width, :height) = constraints.biggest;
          final beside = height < 480 && width >= 500;
          // On a narrower phone that stands on a table the keypad lies flat.
          final fold = beside ? null : tableFoldOf(context);
          final insets = MediaQuery.paddingOf(context);
          return Scaffold(
            body: SafeArea(
              child: Column(
                children: [
                  header,
                  Expanded(
                    child: Flex(
                      direction: beside ? Axis.horizontal : Axis.vertical,
                      crossAxisAlignment: beside ? CrossAxisAlignment.end : CrossAxisAlignment.center,
                      children: [
                        entry,
                        SizedBox(
                          width: beside ? math.min(300, width * 0.45) : null,
                          height: fold == null ? null : height - fold.bottom - insets.bottom,
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            heightFactor: fold == null ? 1 : null,
                            // Beside, the header above and the button below need room too.
                            child: keys(beside ? ((height - insets.vertical - 136) / 4).clamp(32, 46) : null),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
    child: Row(
      children: [
        IconButton(icon: const Icon(Icons.close_rounded), tooltip: 'Close', onPressed: () => Navigator.pop(context)),
        const SizedBox(width: 4),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: SlideTabs<TxType>(
                values: {
                  for (final t in const [TxType.expense, TxType.income, TxType.transfer]) t: t.label,
                },
                selected: _type,
                onChanged: _setType,
              ),
            ),
          ),
        ),
        const SizedBox(width: 4),
        if (_isEdit)
          IconButton(icon: const Icon(Icons.delete_outline_rounded), tooltip: 'Delete', onPressed: _delete)
        else if (_isNew && _type != TxType.transfer)
          IconButton(
            icon: const Icon(Icons.document_scanner_rounded),
            tooltip: 'Receipt or screenshot',
            onPressed: _scan,
          )
        else
          const SizedBox(width: 48),
      ],
    ),
  );

  /// Fills in an amount that is usual for the chosen category, which is all a
  /// quick entry was still missing.
  void _chooseAmount(int amount, Offset from) {
    _tapSaved = _quickSave;
    _calc.setText(plainAmount(amount, _currency));
    if (_tapSaved) _save(from: from);
  }

  /// The line above the categories. Before an amount is typed it offers what
  /// is recorded most often, one tap each, and once a category is chosen the
  /// amounts usual there. After, it asks the one question that is left.
  Widget _guide() {
    final offers = _isNew && widget.template == null && _type != TxType.transfer;
    final typed = _amount > 0;
    final category = _category;
    final repeats = offers && !typed && category == null && !_isShared
        ? ref.watch(_type == TxType.income ? incomeRepeatsProvider : repeatSuggestionsProvider)
        : const <Txn>[];
    final amounts = offers && !typed && category != null
        ? usualAmounts(ref.watch(transactionsProvider), category.id, _currency, DateTime.now())
        : const <int>[];
    final Widget child;
    if (amounts.isNotEmpty) {
      child = ListView.separated(
        key: ValueKey('amounts ${category!.id}'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: amounts.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) => Center(
          child: Builder(
            builder: (context) => ActionChip(
              label: Text(formatMoney(amounts[i], _currency)),
              tooltip: 'Usual for ${category.name}',
              onPressed: () => _chooseAmount(amounts[i], centerOf(context)),
            ),
          ),
        ),
      );
    } else if (repeats.isNotEmpty) {
      child = ListView.separated(
        key: ValueKey('again $_type'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: repeats.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final t = repeats[i];
          return Center(child: AgainChip(t, onTap: (from) => _addAgain(t, from)));
        },
      );
    } else {
      final text = switch (_type) {
        TxType.transfer => 'Between which accounts?',
        _ when !typed => category == null ? 'Type the amount, or tap a category' : 'Now type the amount',
        TxType.income => _quickSave ? 'Tap to save, hold for more' : 'What is it? Hold for more',
        TxType.expense => _quickSave ? 'Tap to save, hold for more' : 'What was it for? Hold for more',
      };
      child = Center(
        key: ValueKey(text),
        child: Text(
          text,
          style: context.text.titleSmall?.copyWith(
            color: typed ? context.scheme.onSurface : context.scheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return AnimatedSwitcher(duration: const Duration(milliseconds: 180), child: child);
  }

  Widget _amountDisplay() {
    final typed = _calc.expression.replaceAll('-', '−');
    final color = switch (_type) {
      _ when _calc.isEmpty => context.scheme.outlineVariant,
      TxType.income => context.colors.income,
      _ => context.scheme.onSurface,
    };
    final style = context.text.displayLarge!.copyWith(fontSize: 64, height: 1.1, color: color);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              children: [
                Tooltip(
                  message: 'Change currency',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: _type == TxType.transfer ? null : _pickCurrency,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                      child: Row(
                        children: [
                          Text(
                            currencyOf(_currency).symbol,
                            style: context.text.headlineMedium?.copyWith(color: context.scheme.onSurfaceVariant),
                          ),
                          if (_type != TxType.transfer)
                            Icon(Icons.expand_more_rounded, size: 20, color: context.scheme.onSurfaceVariant),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                if (_calc.isEmpty)
                  Text('0', style: style)
                else
                  // Each digit slides in as it is typed.
                  for (final (i, ch) in typed.characters.indexed)
                    TweenAnimationBuilder<double>(
                      key: ValueKey('$i$ch'),
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 150),
                      curve: Curves.easeOutCubic,
                      builder: (context, t, child) => Opacity(
                        opacity: t,
                        child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: child),
                      ),
                      child: Text(ch, style: style),
                    ),
              ],
            ),
          ),
          if (_calc.hasOperator)
            Text(
              '= ${formatMoney(_amount, _currency)}',
              style: context.text.titleMedium?.copyWith(color: context.scheme.onSurfaceVariant),
            ),
          _noteButton(),
        ],
      ),
    );
  }

  /// The note, right below the amount. Nothing waits for it.
  Widget _noteButton() => TextButton.icon(
    onPressed: _editNote,
    style: TextButton.styleFrom(
      foregroundColor: context.scheme.onSurfaceVariant,
      minimumSize: const Size(48, 32),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    icon: const Icon(Icons.notes_rounded, size: 18),
    label: Text(
      _note.text.trim().isEmpty ? 'Add a note' : _note.text.trim(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );

  Future<void> _editNote() async {
    final note = await promptText(
      context,
      title: 'Note',
      initial: _note.text,
      hint: 'Such as lunch with Mei',
      confirmLabel: 'Done',
    );
    if (note != null && mounted) setState(() => _note.text = note);
  }

  /// What most entries never change, each saying what it is set to: the
  /// account, the day, who shares it, and the way in to everything else.
  Widget _options() {
    final account = _account;
    final detailed =
        _payee.text.isNotEmpty ||
        _note.text.isNotEmpty ||
        _tags.isNotEmpty ||
        _items.isNotEmpty ||
        _attachments.isNotEmpty ||
        _pendingPhoto != null ||
        _repeat != null ||
        _exclude ||
        _pending;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // With a single account there is nothing to choose.
            if (_type != TxType.transfer && (ref.watch(activeAccountsProvider).length > 1 || account == null)) ...[
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: OptionPill(
                  icon: account == null ? Icons.account_balance_wallet_rounded : iconFor(account.icon),
                  iconColor: account == null ? null : Color(account.color),
                  label: account?.name ?? 'Choose account',
                  tooltip: 'Account',
                  onTap: _pickAccount,
                ),
              ),
              const SizedBox(width: 6),
            ],
            OptionPill(
              icon: Icons.event_rounded,
              label: friendlyDay(_date),
              tooltip: 'Date and time',
              active: !isSameDay(_date, DateTime.now()),
              onTap: _pickDate,
            ),
            if (_isNew && _type == TxType.expense) ...[
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: OptionPill(
                  icon: _isShared ? Icons.people_rounded : Icons.person_rounded,
                  label: _isShared ? _sharingLabel() : 'Just me',
                  tooltip: 'Share the cost with friends',
                  active: _isShared,
                  onTap: _pickSharing,
                ),
              ),
            ],
            const SizedBox(width: 6),
            Tooltip(
              message: 'Note, photo, repeat and more',
              child: Material(
                color: detailed ? context.scheme.primaryContainer : context.scheme.surfaceContainerLow,
                shape: const StadiumBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _openDetails,
                  child: SizedBox(
                    width: 46,
                    height: _optionsHeight,
                    child: Icon(
                      Icons.edit_note_rounded,
                      size: 22,
                      color: detailed ? context.scheme.onPrimaryContainer : context.scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// How a shared cost is split. Tapping it opens every other way to split.
  Widget _splitLine() {
    final people = _sharing.friendIds.length + 1;
    final each = _amount > 0 ? ', ${formatMoney(splitEvenly(_amount, people).first, _currency)} each' : '';
    return _NoteLine(
      icon: Icons.call_split_rounded,
      text: 'You paid, split equally$each',
      action: 'Change',
      onTap: _openSplitForm,
    );
  }

  Widget _transferFields() {
    Widget side(String label, Account? a, VoidCallback onTap) => Expanded(
      child: Panel(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        onTap: onTap,
        child: Row(
          children: [
            IconBadge(
              icon: a == null ? Icons.add_rounded : iconFor(a.icon),
              color: a == null ? context.scheme.outline : Color(a.color),
              size: 38,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: context.text.labelMedium?.copyWith(color: context.scheme.onSurfaceVariant)),
                  Text(
                    a?.name ?? 'Choose',
                    style: context.text.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return Row(
      children: [
        side('From', _account, _pickAccount),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Icon(Icons.arrow_forward_rounded, color: context.scheme.onSurfaceVariant),
        ),
        side('To', _toAccount, () => _pickAccount(destination: true)),
      ],
    );
  }

  /// Everything an entry can have beyond the basics, in a sheet that edits
  /// this screen's values directly.
  Future<void> _openDetails() async {
    await openSheet<void>(
      context,
      (_) => StatefulBuilder(
        builder: (context, refresh) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: _details(context, (change) {
            if (mounted) setState(change);
            if (context.mounted) refresh(() {});
          }),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Widget _payeeSuggestions() {
    return ListenableBuilder(
      listenable: _payee,
      builder: (context, _) {
        final text = _payee.text.trim().toLowerCase();
        if (text.isEmpty) return const SizedBox.shrink();
        final matches = [
          for (final p in ref.read(payeesProvider))
            if (p.toLowerCase().contains(text) && p.toLowerCase() != text) p,
        ].take(4).toList();
        if (matches.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(
            spacing: 8,
            children: [
              for (final m in matches)
                ActionChip(
                  label: Text(m),
                  onPressed: () {
                    _payee.text = m;
                    _fillFromLast(m);
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  /// Reuses the category of the last transaction with the same payee.
  void _fillFromLast(String payee) {
    if (_category != null) return;
    final last = ref.read(sortedTxnsProvider).where((t) => t.payee == payee && t.type == _type).firstOrNull;
    final c = ref.read(categoryMapProvider)[last?.categoryId];
    if (c != null) setState(() => _category = c);
  }

  Widget _details(BuildContext context, void Function(VoidCallback change) update) {
    final muted = context.scheme.onSurfaceVariant;
    Widget photo(Widget child) => Padding(padding: const EdgeInsets.only(right: 12), child: child);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _payee,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            hintText: switch (_type) {
              TxType.expense => 'Where or what, such as Corner Cafe',
              TxType.income => 'Who it came from',
              TxType.transfer => 'Title',
            },
            prefixIcon: const Icon(Icons.storefront_rounded),
          ),
        ),
        _payeeSuggestions(),
        const SizedBox(height: 10),
        TextField(
          controller: _note,
          textCapitalization: TextCapitalization.sentences,
          minLines: 1,
          maxLines: 3,
          decoration: const InputDecoration(hintText: 'Note', prefixIcon: Icon(Icons.notes_rounded)),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 78,
          child: ListView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            padding: const EdgeInsets.only(top: 6),
            children: [
              for (final id in _attachments)
                photo(AttachmentThumb(id, onRemove: () => update(() => _attachments = [..._attachments]..remove(id)))),
              if (_pendingPhoto != null)
                photo(
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      GestureDetector(
                        onTap: () => showPhoto(context, _pendingPhoto!),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: SizedBox.square(dimension: 72, child: Photo(_pendingPhoto!, size: 72)),
                        ),
                      ),
                      Positioned(
                        top: -6,
                        right: -6,
                        child: GestureDetector(
                          onTap: () => update(() => _pendingPhoto = null),
                          child: CircleAvatar(
                            radius: 12,
                            backgroundColor: context.scheme.inverseSurface,
                            child: Icon(Icons.close_rounded, size: 14, color: context.scheme.onInverseSurface),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () async {
                  await _addPhoto();
                  update(() {});
                },
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: context.scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add_a_photo_rounded, color: muted),
                      const SizedBox(height: 4),
                      Text('Photo', style: context.text.labelSmall?.copyWith(color: muted)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_category != null || _items.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('Items', style: context.text.titleSmall),
          const SizedBox(height: 8),
          for (final item in _items.where((i) => i.amount != 0))
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      item.quantity == 1 ? item.name : '${_qty(item.quantity)} × ${item.name}',
                      style: context.text.bodyMedium,
                    ),
                  ),
                  MoneyText(item.amount, _currency, style: context.text.bodyMedium),
                ],
              ),
            ),
          ItemChips(
            choices: _category == null
                ? const []
                : itemChoices(
                    _category!,
                    ref.read(categoriesProvider),
                    ref.read(sortedTxnsProvider).take(recentForCategories),
                  ).take(12).toList(),
            items: _items,
            onChanged: (items) => update(() => _items = items),
          ),
        ],
        // A shared bill has no repeat, tags or report settings of its own.
        if (!_isShared) ...[
          if (_isNew) ...[
            const SizedBox(height: 14),
            Text('Repeat', style: context.text.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Never'),
                  selected: _repeat == null,
                  onSelected: (_) => update(() => _repeat = null),
                ),
                for (final f in Frequency.values)
                  ChoiceChip(
                    label: Text(f.describe(1)),
                    selected: _repeat == f,
                    onSelected: (_) => update(() => _repeat = f),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 6),
          ExpansionTile(
            title: const Text('Tags and more'),
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            collapsedShape: const Border(),
            initiallyExpanded: _tags.isNotEmpty || _exclude || _pending,
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in _tags)
                    InputChip(label: Text('#$t'), onDeleted: () => update(() => _tags = [..._tags]..remove(t))),
                  ActionChip(
                    avatar: const Icon(Icons.tag_rounded, size: 18),
                    label: const Text('Add tag'),
                    onPressed: () async {
                      await _addTag();
                      update(() {});
                    },
                  ),
                  for (final t in ref.read(tagsProvider).where((t) => !_tags.contains(t)).take(4))
                    ActionChip(label: Text('#$t'), onPressed: () => update(() => _tags = [..._tags, t])),
                ],
              ),
              if (_type != TxType.transfer)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Leave out of totals'),
                  subtitle: const Text('For money that is not really spending or income'),
                  value: _exclude,
                  onChanged: (v) => update(() => _exclude = v),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Pending'),
                subtitle: const Text('Not cleared by the bank yet'),
                value: _pending,
                onChanged: (v) => update(() => _pending = v),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        SizedBox(
          height: 54,
          child: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
        ),
      ],
    );
  }
}

/// A line of extra information under the options, such as how a cost is split.
class _NoteLine extends StatelessWidget {
  const _NoteLine({required this.icon, required this.text, this.action, this.onTap});

  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
    child: Panel(
      radius: 18,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      onTap: onTap,
      child: SizedBox(
        height: 52,
        child: Row(
          children: [
            Icon(icon, size: 20, color: context.scheme.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text, style: context.text.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
            ),
            if (action != null) ...[
              const SizedBox(width: 8),
              Text(action!, style: context.text.labelLarge),
              const Icon(Icons.chevron_right_rounded, size: 20),
            ] else if (onTap != null)
              Icon(Icons.edit_rounded, size: 18, color: context.scheme.onSurfaceVariant),
          ],
        ),
      ),
    ),
  );
}

class _Saved {
  const _Saved(this.amount, this.category, this.from);

  final String amount;
  final Category? category;

  /// Where on the screen the color spreads from. The middle when null.
  final Offset? from;
}

/// The category's color spreads over the screen with a tick in the middle.
class _SavedOverlay extends StatelessWidget {
  const _SavedOverlay(this.saved);

  final _Saved saved;

  @override
  Widget build(BuildContext context) {
    final color = saved.category == null ? context.colors.accent : Color(saved.category!.color);
    final on = inkOn(color);
    return AbsorbPointer(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 420),
        builder: (context, t, child) {
          final spread = Curves.easeInOutCubic.transform(t);
          final pop = Curves.easeOutBack.transform(const Interval(0.35, 1).transform(t));
          return CustomPaint(
            painter: _SpreadPainter(spread, color, saved.from, context),
            child: Center(
              child: Opacity(
                opacity: const Interval(0.35, 0.7).transform(t),
                child: Transform.scale(scale: 0.6 + 0.4 * pop, child: child),
              ),
            ),
          );
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_rounded, size: 88, color: on),
            const SizedBox(height: 4),
            Text(
              saved.amount,
              style: context.text.displaySmall?.copyWith(color: on, decoration: TextDecoration.none),
            ),
            if (saved.category != null)
              Text(
                saved.category!.name,
                style: context.text.titleMedium?.copyWith(color: on, decoration: TextDecoration.none),
              ),
          ],
        ),
      ),
    );
  }
}

class _SpreadPainter extends CustomPainter {
  _SpreadPainter(this.t, this.color, this.from, this.context);

  final double t;
  final Color color;
  final Offset? from;
  final BuildContext context;

  @override
  void paint(Canvas canvas, Size size) {
    final box = context.findRenderObject() as RenderBox?;
    final start = from == null || box == null ? size.center(Offset.zero) : box.globalToLocal(from!);
    canvas
      ..clipRect(Offset.zero & size)
      ..drawCircle(start, t * size.longestSide * 1.25, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SpreadPainter old) => old.t != t || old.color != color;
}

String _qty(double q) => q == q.roundToDouble() ? q.toInt().toString() : q.toString();

/// What to tell the user after a new [txn] is saved: what was recorded and,
/// when the expense pushed a budget near or over its limit, a warning.
String savedMessage(WidgetRef ref, Txn txn) {
  final categories = ref.read(categoryMapProvider);
  final amount = formatMoney(txn.amount, txn.currency);
  final category = categories[txn.categoryId]?.name;
  // The message shows over whatever screen is next.
  final private =
      txn.type == TxType.income &&
      AppLock.blocksScreenshots &&
      ref.read(settingsProvider).privateScreens.contains(PrivateScreen.income);
  final saved = private
      ? 'Income added${category == null ? '' : ' to $category'}'
      : txn.type == TxType.transfer
      ? 'Transfer of $amount saved'
      : category != null
      ? '$amount added to $category'
      : '${txn.type.label} of $amount saved';
  if (txn.type != TxType.expense || txn.excludeFromReports) return saved;

  final settings = ref.read(settingsProvider);
  for (final b in ref.read(budgetsProvider)) {
    if (b.archived) continue;
    final s = budgetStatus(
      b,
      ref.read(transactionsProvider),
      categories,
      ref.read(accountMapProvider),
      ref.read(fxProvider),
      firstDayOfWeek: settings.firstDayOfWeek,
      monthStartDay: settings.monthStartDay,
    );
    final counted =
        s.range.contains(txn.date) &&
        (b.categoryIds.isEmpty ||
            b.categoryIds.contains(txn.categoryId) ||
            b.categoryIds.contains(categories[txn.categoryId]?.parentId));
    if (!counted) continue;
    if (s.isOver) return '$saved. ${b.name} budget is over by ${formatMoney(-s.remaining, b.currency)}.';
    if (s.isNearLimit) return '$saved. ${b.name} budget is ${(s.ratio * 100).round()}% used.';
  }
  return saved;
}
