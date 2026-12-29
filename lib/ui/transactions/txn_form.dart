import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/currencies.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../logic/planning.dart';
import '../../logic/quick.dart';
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

/// Opens the form to add or edit a transaction. Completes with what was
/// saved, or null when the form was closed without saving.
Future<Txn?> openTxnForm(
  BuildContext context, {
  Txn? existing,
  TxType type = TxType.expense,
  Txn? template,
  String? accountId,
  DateTime? date,
  Uint8List? receiptImage,
}) => openModal<Txn>(
  context,
  TxnForm(
    existing: existing,
    type: type,
    template: template,
    accountId: accountId,
    date: date,
    receiptImage: receiptImage,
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
  bool _showDetails = false;
  bool _saving = false;

  /// Whether the screen has room for two rows of categories.
  bool _roomy = true;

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
    _currency = src?.currency ?? _account?.currency ?? settings.baseCurrency;
    _currencyChosen = src != null;
    _category = ref.read(categoryMapProvider)[src?.categoryId];
    _date = src?.date ?? widget.date ?? DateTime.now();
    _payee.text = src?.payee ?? '';
    _note.text = src?.note ?? '';
    _tags = [...?src?.tags];
    _items = [...?src?.items];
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
      initial: src == null || src.amount == 0 ? '' : plainAmount(src.amount, _currency),
    )..addListener(_onAmount);
    _showDetails =
        _payee.text.isNotEmpty ||
        _note.text.isNotEmpty ||
        _tags.isNotEmpty ||
        _attachments.isNotEmpty ||
        _pendingPhoto != null ||
        _items.isNotEmpty;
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

  void _chooseCategory(Category c) {
    setState(() => _category = c);
    if (_quickSave && _amount > 0) _save();
  }

  Future<void> _pickCategory() async {
    final c = await pickCategory(context, ref, _kind, selected: _category?.id);
    if (c != null && mounted) _chooseCategory(c);
  }

  /// Records a frequent purchase again without typing anything.
  Future<void> _addAgain(Txn source) async {
    if (_saving) return;
    setState(() => _saving = true);
    final actions = ref.read(actionsProvider);
    final txn = await actions.repeatTxn(source);
    tapFeedback(ref);
    if (!mounted) return;
    final message = savedMessage(ref, txn);
    Navigator.pop(context, txn);
    toast(message, actionLabel: 'Undo', onAction: () => actions.deleteTxn(txn));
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
    final result = await scanReceipt(context, ref);
    if (result == null || !mounted) return;
    final r = result.receipt;
    setState(() {
      _type = TxType.expense;
      _setCurrency(r.currency);
      if (r.total != null) _calc.setText(plainAmount(r.total!, r.currency));
      if (r.merchant != null) _payee.text = r.merchant!;
      if (r.date != null) _date = r.date!;
      _items = r.items;
      _category = matchCategory(ref.read(categoriesProvider), r.categoryHint) ?? _category;
      _pendingPhoto = result.image;
      _showDetails = true;
    });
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

  Future<void> _save() async {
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
    final actions = ref.read(actionsProvider);
    final attachments = [..._attachments];
    if (_pendingPhoto != null) attachments.add(await actions.saveAttachment(_pendingPhoto!));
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
    final message = _isEdit ? 'Changes saved' : savedMessage(ref, txn);
    Navigator.pop(context, txn);
    if (_isEdit) {
      toast(message);
    } else {
      // A quick save closes the form at once, so the way back in is right here.
      toast(
        message,
        actionLabel: 'Edit',
        onAction: () {
          final context = rootNavigatorKey.currentContext;
          if (context != null) openTxnForm(context, existing: txn);
        },
      );
    }
  }

  Future<void> _delete() async {
    final ok = await confirm(context, title: 'Delete this transaction?');
    if (!ok || !mounted) return;
    await ref.read(actionsProvider).deleteTxn(widget.existing!);
    if (mounted) Navigator.pop(context);
    toast('Transaction deleted');
  }

  void _splitInstead() {
    final draft = SharedExpenseDraft(
      description: _payee.text.trim().isNotEmpty ? _payee.text.trim() : _note.text.trim(),
      amount: _amount,
      currency: _currency,
      date: _date,
      categoryId: _category?.id,
      accountId: _account?.id,
      items: _items,
    );
    final navigator = Navigator.of(context);
    final rootContext = rootNavigatorKey.currentContext;
    navigator.pop();
    if (rootContext != null) openSharedExpenseForm(rootContext, draft: draft);
  }

  // -------------------------------------------------------------------------
  // UI
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final mirrored = widget.existing?.sharedExpenseId != null;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: 'Close',
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          widget.onSubmit != null
              ? 'Repeating transaction'
              : '${_isEdit ? 'Edit' : 'Add'} ${_type.label.toLowerCase()}',
        ),
        actions: [
          if (!_isEdit && widget.onSubmit == null && _type == TxType.expense)
            TextButton.icon(
              onPressed: _scan,
              icon: const Icon(Icons.document_scanner_rounded),
              label: const Text('Scan receipt'),
            ),
          if (_isEdit)
            IconButton(icon: const Icon(Icons.delete_outline_rounded), tooltip: 'Delete', onPressed: _delete),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Two rows of categories when they fit above the keypad along
                  // with everything else. Not re-decided while the keyboard is up.
                  if (!keyboardOpen) _roomy = constraints.maxHeight >= 430;
                  return ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    children: [
                      if (mirrored)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Panel(
                            color: context.scheme.tertiaryContainer,
                            padding: const EdgeInsets.all(14),
                            child: Text(
                              'This entry belongs to a split bill. Edit the bill to change it.',
                              style: context.text.bodyMedium?.copyWith(color: context.scheme.onTertiaryContainer),
                            ),
                          ),
                        ),
                      SegmentedButton<TxType>(
                        segments: [
                          // The icons go on a narrow phone, where the labels would wrap.
                          for (final (type, icon) in const [
                            (TxType.expense, Icons.arrow_upward_rounded),
                            (TxType.income, Icons.arrow_downward_rounded),
                            (TxType.transfer, Icons.swap_horiz_rounded),
                          ])
                            ButtonSegment(
                              value: type,
                              label: Text(type.label, maxLines: 1, softWrap: false),
                              icon: MediaQuery.sizeOf(context).width < 400 ? null : Icon(icon),
                            ),
                        ],
                        selected: {_type},
                        showSelectedIcon: false,
                        onSelectionChanged: (s) => _setType(s.first),
                      ),
                      const SizedBox(height: 4),
                      _amountDisplay(context),
                      _guide(),
                      const SizedBox(height: 6),
                      if (_type == TxType.transfer) ..._transferFields(context) else ..._categoryFields(context),
                      const SizedBox(height: 12),
                      _options(),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: _showDetails ? _details(context) : const SizedBox(width: double.infinity),
                      ),
                    ],
                  );
                },
              ),
            ),
            if (!keyboardOpen)
              Container(
                padding: const EdgeInsets.fromLTRB(13, 8, 13, 12),
                decoration: BoxDecoration(
                  color: context.scheme.surfaceContainerLow,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AmountKeypad(
                      controller: _calc,
                      onSubmit: _save,
                      haptics: ref.watch(settingsProvider.select((s) => s.haptics)),
                      operators: ref.watch(settingsProvider.select((s) => s.calculatorKeys)),
                    ),
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: SizedBox(
                        width: double.infinity,
                        height: 54,
                        child: FilledButton.icon(
                          onPressed: _saving ? null : _save,
                          icon: const Icon(Icons.check_rounded),
                          label: Text(_isEdit ? 'Save changes' : 'Save'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The line between the amount and the categories. Before an amount is
  /// typed it offers the purchases made most often, one tap each, or says
  /// what to do. After, it says how to finish.
  Widget _guide() {
    final blank = !_isEdit && widget.onSubmit == null && widget.template == null;
    final repeats = blank && _type == TxType.expense ? ref.watch(repeatSuggestionsProvider) : const <Txn>[];
    final typed = _amount > 0;
    final Widget child;
    if (!typed && repeats.isNotEmpty) {
      final categories = ref.watch(categoryMapProvider);
      child = ListView.separated(
        key: const ValueKey('again'),
        scrollDirection: Axis.horizontal,
        itemCount: repeats.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          if (i == 0) {
            return Center(
              child: Text('Again', style: context.text.labelMedium?.copyWith(color: context.scheme.onSurfaceVariant)),
            );
          }
          final t = repeats[i - 1];
          final category = categories[t.categoryId];
          return ActionChip(
            avatar: category == null ? null : Icon(iconFor(category.icon), size: 18, color: Color(category.color)),
            label: Text('${repeatName(t, categories)} · ${formatMoney(t.amount, t.currency)}'),
            tooltip: 'Add this again',
            onPressed: () => _addAgain(t),
          );
        },
      );
    } else if (_quickSave) {
      child = Center(
        key: ValueKey(typed),
        child: Text(
          typed ? 'Now tap a category to save' : 'Type the amount, then tap a category',
          style: context.text.labelLarge?.copyWith(
            color: typed ? context.scheme.primary : context.scheme.onSurfaceVariant,
          ),
        ),
      );
    } else {
      child = const SizedBox.shrink();
    }
    return SizedBox(
      height: repeats.isNotEmpty ? 40 : 24,
      child: AnimatedSwitcher(duration: const Duration(milliseconds: 180), child: child),
    );
  }

  Widget _amountDisplay(BuildContext context) {
    final color = switch (_type) {
      TxType.expense => context.colors.expense,
      TxType.income => context.colors.income,
      TxType.transfer => context.colors.transfer,
    };
    final c = currencyOf(_currency);
    final typed = _calc.expression.replaceAll('-', '−');
    final calculator = ref.watch(settingsProvider.select((s) => s.calculatorKeys));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        children: [
          Row(
            children: [
              // The two side controls are the same width, so the amount stays centered.
              SizedBox(
                width: 84,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: context.scheme.onSurfaceVariant,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: _type == TxType.transfer ? null : _pickCurrency,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(c.code),
                        if (_type != TxType.transfer) const Icon(Icons.arrow_drop_down_rounded, size: 20),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 200),
                    style: context.text.displayLarge!.copyWith(
                      color: _calc.isEmpty ? context.scheme.outlineVariant : color,
                      fontFeatures: tabularFigures,
                    ),
                    child: Text(_calc.isEmpty ? '0' : typed),
                  ),
                ),
              ),
              SizedBox(
                width: 84,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: IconButton(
                    isSelected: calculator,
                    icon: const Icon(Icons.calculate_outlined),
                    selectedIcon: const Icon(Icons.calculate_rounded),
                    color: context.scheme.onSurfaceVariant,
                    tooltip: calculator ? 'Hide the calculator keys' : 'Show calculator keys',
                    onPressed: () => ref
                        .read(settingsProvider.notifier)
                        .change((s) => s.copyWith(calculatorKeys: !s.calculatorKeys)),
                  ),
                ),
              ),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 160),
            child: _calc.hasOperator
                ? Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '= ${formatMoney(_amount, _currency)}',
                      style: context.text.titleMedium?.copyWith(color: context.scheme.onSurfaceVariant),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  List<Widget> _categoryFields(BuildContext context) {
    final account = _account;
    return [
      _CategoryStrip(
        kind: _kind,
        selected: _category,
        twoRows: _roomy,
        onSelected: _chooseCategory,
        onMore: _pickCategory,
      ),
      if (account != null && account.currency != _currency && _amount > 0) ...[
        const SizedBox(height: 10),
        FieldTile(
          icon: Icons.currency_exchange_rounded,
          label: 'Charged to ${account.name}',
          value: formatMoney(_chargedAmount(), account.currency),
          trailing: const Icon(Icons.edit_rounded, size: 18),
          onTap: () => _editConverted(destination: false),
        ),
      ],
    ];
  }

  /// The few things most entries never change, as small chips: which account,
  /// which day, and the way in to everything else.
  Widget _options() {
    final account = _account;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (_type != TxType.transfer) ...[
          // The only one with a name of the user's making, so the one that
          // gives way to keep all three on one line.
          Flexible(
            child: OptionPill(
              icon: account == null ? Icons.account_balance_wallet_rounded : iconFor(account.icon),
              iconColor: account == null ? null : Color(account.color),
              label: account?.name ?? 'Choose account',
              tooltip: 'Account',
              onTap: _pickAccount,
            ),
          ),
          const SizedBox(width: 8),
        ],
        OptionPill(icon: Icons.event_rounded, label: friendlyDay(_date), tooltip: 'Date and time', onTap: _pickDate),
        const SizedBox(width: 8),
        OptionPill(
          icon: _showDetails ? Icons.expand_less_rounded : Icons.edit_note_rounded,
          label: 'Details',
          tooltip: _showDetails ? 'Hide the details' : 'Note, who it was paid to, tags, photo, repeat',
          onTap: () => setState(() => _showDetails = !_showDetails),
        ),
      ],
    );
  }

  List<Widget> _transferFields(BuildContext context) {
    final from = _account;
    final to = _toAccount;
    Widget tile(String label, Account? a, VoidCallback onTap) => FieldTile(
      icon: Icons.account_balance_wallet_rounded,
      label: label,
      value: a?.name,
      leading: a == null ? null : IconBadge(icon: iconFor(a.icon), color: Color(a.color), size: 34),
      trailing: const SizedBox.shrink(),
      onTap: onTap,
    );
    return [
      Row(
        children: [
          Expanded(child: tile('From', from, _pickAccount)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Icon(Icons.arrow_forward_rounded, color: context.scheme.onSurfaceVariant),
          ),
          Expanded(child: tile('To', to, () => _pickAccount(destination: true))),
        ],
      ),
      if (to != null && to.currency != _currency && _amount > 0) ...[
        const SizedBox(height: 10),
        FieldTile(
          icon: Icons.currency_exchange_rounded,
          label: '${to.name} receives',
          value: formatMoney(_receivedAmount(), to.currency),
          trailing: const Icon(Icons.edit_rounded, size: 18),
          onTap: () => _editConverted(destination: true),
        ),
      ],
    ];
  }

  Widget _payeeSuggestions() {
    final q = _payee.text.trim().toLowerCase();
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
          key: ValueKey(q),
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

  Widget _details(BuildContext context) {
    final muted = context.scheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        TextField(
          controller: _payee,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            hintText: _type == TxType.income
                ? 'Received from'
                : (_type == TxType.transfer ? 'Title (optional)' : 'Paid to'),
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
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final t in _tags)
              InputChip(label: Text('#$t'), onDeleted: () => setState(() => _tags = [..._tags]..remove(t))),
            ActionChip(
              avatar: const Icon(Icons.tag_rounded, size: 18),
              label: const Text('Add tag'),
              onPressed: _addTag,
            ),
            for (final t in ref.watch(tagsProvider).where((t) => !_tags.contains(t)).take(4))
              ActionChip(label: Text('#$t'), onPressed: () => setState(() => _tags = [..._tags, t])),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 78,
          child: ListView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            padding: const EdgeInsets.only(top: 6),
            children: [
              for (final id in _attachments)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: AttachmentThumb(
                    id,
                    onRemove: () => setState(() => _attachments = [..._attachments]..remove(id)),
                  ),
                ),
              if (_pendingPhoto != null)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      GestureDetector(
                        onTap: () => showPhoto(context, _pendingPhoto!),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Image.memory(_pendingPhoto!, width: 72, height: 72, fit: BoxFit.cover),
                        ),
                      ),
                      Positioned(
                        top: -6,
                        right: -6,
                        child: GestureDetector(
                          onTap: () => setState(() => _pendingPhoto = null),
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
                onTap: _addPhoto,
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
        if (_items.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('Items', style: context.text.titleSmall),
          const SizedBox(height: 4),
          for (final item in _items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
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
        ],
        if (!_isEdit && widget.onSubmit == null) ...[
          const SizedBox(height: 14),
          Text('Repeat', style: context.text.titleSmall),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Never'),
                selected: _repeat == null,
                onSelected: (_) => setState(() => _repeat = null),
              ),
              for (final f in Frequency.values)
                ChoiceChip(
                  label: Text(f.describe(1)),
                  selected: _repeat == f,
                  onSelected: (_) => setState(() => _repeat = f),
                ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        if (_type != TxType.transfer)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Leave out of reports and budgets'),
            subtitle: const Text('For money that is not really spending or income'),
            value: _exclude,
            onChanged: (v) => setState(() => _exclude = v),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Pending'),
          subtitle: const Text('Not cleared by the bank yet'),
          value: _pending,
          onChanged: (v) => setState(() => _pending = v),
        ),
        if (!_isEdit && widget.onSubmit == null && _type == TxType.expense)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.call_split_rounded),
            title: const Text('Split this with friends'),
            subtitle: const Text('Turns it into a shared bill'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _splitInstead,
          ),
      ],
    );
  }
}

String _qty(double q) => q == q.roundToDouble() ? q.toInt().toString() : q.toString();

/// What to tell the user after a new [txn] is saved: what was recorded and,
/// when the expense pushed a budget near or over its limit, a warning.
String savedMessage(WidgetRef ref, Txn txn) {
  final categories = ref.read(categoryMapProvider);
  final amount = formatMoney(txn.amount, txn.currency);
  final category = categories[txn.categoryId]?.name;
  final saved = txn.type == TxType.transfer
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

/// Finds a category by the name a receipt suggests.
Category? matchCategory(List<Category> categories, String? hint) {
  if (hint == null) return null;
  final h = hint.toLowerCase();
  for (final c in categories) {
    if (c.kind == CategoryKind.expense && !c.archived && c.name.toLowerCase() == h) return c;
  }
  final word = h.split(' ').first;
  for (final c in categories) {
    if (c.kind == CategoryKind.expense && !c.archived && c.name.toLowerCase().contains(word)) return c;
  }
  return null;
}

/// A scrolling row of the categories used most, for one-tap choice.
class _CategoryStrip extends ConsumerWidget {
  const _CategoryStrip({
    required this.kind,
    required this.selected,
    required this.twoRows,
    required this.onSelected,
    required this.onMore,
  });

  final CategoryKind kind;
  final Category? selected;

  /// A grid of two rows instead of one row that scrolls sideways.
  final bool twoRows;
  final ValueChanged<Category> onSelected;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = [
      for (final c in ref.watch(categoriesProvider))
        if (c.kind == kind && !c.archived) c,
    ];
    final usage = <String, int>{};
    for (final t in ref.watch(sortedTxnsProvider).take(300)) {
      final id = t.categoryId;
      if (id != null) usage.update(id, (v) => v + 1, ifAbsent: () => 1);
    }
    // Most used first; unused top-level categories fill the rest.
    categories.sort((a, b) {
      final c = (usage[b.id] ?? 0).compareTo(usage[a.id] ?? 0);
      if (c != 0) return c;
      if ((a.parentId == null) != (b.parentId == null)) return a.parentId == null ? -1 : 1;
      return a.order.compareTo(b.order);
    });
    Widget item(Category c) => _StripItem(
      label: c.name,
      selected: c.id == selected?.id,
      onTap: () => onSelected(c),
      child: CategoryBadge(c, size: 46),
    );
    final all = _StripItem(
      label: 'All',
      selected: false,
      onTap: onMore,
      child: IconBadge(icon: Icons.apps_rounded, color: context.scheme.outline, size: 46),
    );
    List<Category> top(int count) {
      final shown = categories.take(count).toList();
      if (selected != null && !shown.any((c) => c.id == selected!.id)) {
        if (shown.length == count) shown.removeLast();
        shown.insert(0, selected!);
      }
      return shown;
    }

    if (!twoRows) {
      final shown = top(10);
      return SizedBox(
        height: _StripItem.height,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: shown.length + 1,
          separatorBuilder: (_, _) => const SizedBox(width: 4),
          itemBuilder: (context, i) => i == shown.length ? all : item(shown[i]),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.maxWidth / _StripItem.width).floor().clamp(3, 8);
        final cells = [for (final c in top(columns * 2 - 1)) item(c), all];
        return Column(
          children: [
            for (var row = 0; row * columns < cells.length; row++)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = row * columns; i < (row + 1) * columns; i++)
                    i < cells.length ? cells[i] : const SizedBox(width: _StripItem.width),
                ],
              ),
          ],
        );
      },
    );
  }
}

class _StripItem extends StatelessWidget {
  const _StripItem({required this.label, required this.selected, required this.onTap, required this.child});

  static const width = 74.0;
  static const height = 96.0;

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(18),
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: width,
      height: height,
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: selected ? context.scheme.secondaryContainer : Colors.transparent,
      ),
      child: Column(
        children: [
          child,
          const SizedBox(height: 5),
          // A long word gets room to stay whole, then the label shrinks to fit.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: label.split(RegExp('[ -]')).any((word) => word.length > 11) ? width * 1.3 : width - 8,
              ),
              child: Text(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: context.text.labelSmall?.copyWith(
                  color: selected ? context.scheme.onSecondaryContainer : context.scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
