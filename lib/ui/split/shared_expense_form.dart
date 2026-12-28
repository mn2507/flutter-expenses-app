import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/currencies.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../logic/split.dart';
import '../../state/actions.dart';
import '../../state/providers.dart';
import '../app_keys.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/attachments.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';

/// Values to start a new shared bill from, for example a scanned receipt.
class SharedExpenseDraft {
  const SharedExpenseDraft({
    this.description = '',
    this.amount = 0,
    this.currency,
    this.date,
    this.categoryId,
    this.accountId,
    this.items = const [],
    this.receiptImage,
  });

  final String description;
  final int amount;
  final String? currency;
  final DateTime? date;
  final String? categoryId;
  final String? accountId;
  final List<LineItem> items;
  final Uint8List? receiptImage;
}

Future<void> openSharedExpenseForm(
  BuildContext context, {
  SharedExpense? existing,
  SharedExpenseDraft? draft,
  String? groupId,
  String? friendId,
}) =>
    openModal<void>(context, SharedExpenseForm(existing: existing, draft: draft, groupId: groupId, friendId: friendId));

class SharedExpenseForm extends ConsumerStatefulWidget {
  const SharedExpenseForm({super.key, this.existing, this.draft, this.groupId, this.friendId});

  final SharedExpense? existing;
  final SharedExpenseDraft? draft;

  /// The group or friend the bill is being added for.
  final String? groupId;
  final String? friendId;

  @override
  ConsumerState<SharedExpenseForm> createState() => _SharedExpenseFormState();
}

class _SharedExpenseFormState extends ConsumerState<SharedExpenseForm> {
  final _description = TextEditingController();
  final _amountText = TextEditingController();
  final _note = TextEditingController();
  late String _currency;
  late DateTime _date;
  Category? _category;
  Group? _group;

  /// Everyone on the bill other than me.
  Set<String> _friendIds = {};
  SplitMethod _method = SplitMethod.equal;

  /// Who takes part in an equal or adjusted split.
  Set<String> _included = {};

  /// What was typed per person for the current method.
  final Map<String, TextEditingController> _inputs = {};
  List<SplitItem> _items = [];

  /// The single payer, or null when several people paid.
  String? _payer;
  final Map<String, TextEditingController> _paidInputs = {};
  String? _myAccountId;
  List<String> _attachments = [];
  Uint8List? _pendingPhoto;
  bool _saving = false;

  /// The parts of the form a plain bill (you paid, split equally, today) does
  /// not need. They open when asked for, or when the bill already uses them.
  bool _showPaidBy = false;
  bool _showSplit = false;
  bool _showDetails = false;

  bool get _isEdit => widget.existing != null;

  String get _me => ref.read(meProvider).id;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final d = widget.draft;
    final settings = ref.read(settingsProvider);
    final groups = ref.read(groupMapProvider);
    final me = _me;

    _group = groups[e?.groupId ?? widget.groupId];
    _currency = e?.currency ?? d?.currency ?? _group?.currency ?? settings.baseCurrency;
    _date = e?.date ?? d?.date ?? DateTime.now();
    _category = ref.read(categoryMapProvider)[e?.categoryId ?? d?.categoryId];
    _description.text = e?.description ?? d?.description ?? '';
    final amount = e?.amount ?? d?.amount ?? 0;
    if (amount > 0) _amountText.text = plainAmount(amount, _currency);
    _note.text = e?.note ?? '';
    _pendingPhoto = d?.receiptImage;
    _myAccountId = e != null ? e.myAccountId : (d?.accountId ?? settings.defaultAccountId);
    if (!ref.read(accountMapProvider).containsKey(_myAccountId)) _myAccountId = null;

    if (e != null) {
      _attachments = [...e.attachmentIds];
      _friendIds = {
        for (final s in e.shares)
          if (s.personId != me) s.personId,
      };
      if (_group != null) _friendIds.addAll(_group!.memberIds.where((id) => id != me));
      _method = e.method;
      _items = [...e.items];
      _included = {
        for (final s in e.shares)
          if (s.owed > 0) s.personId,
      };
      final payers = e.payers;
      if (payers.length == 1) {
        _payer = payers.single.personId;
      } else {
        for (final s in payers) {
          _paidInputs[s.personId] = TextEditingController(text: plainAmount(s.paid, _currency));
        }
      }
      for (final s in e.shares) {
        final text = switch (e.method) {
          SplitMethod.exact => plainAmount(s.owed, _currency),
          SplitMethod.adjustment => s.weight == 0 ? '' : plainAmount(s.weight.round(), _currency),
          SplitMethod.percent || SplitMethod.shares => s.weight == 0 ? '' : _trimNumber(s.weight),
          _ => '',
        };
        _inputs[s.personId] = TextEditingController(text: text);
      }
    } else {
      if (_group != null) {
        _friendIds = {..._group!.memberIds.where((id) => id != me)};
      } else if (widget.friendId != null) {
        _friendIds = {widget.friendId!};
      }
      _payer = me;
      _included = {me, ..._friendIds};
      if (d != null && d.items.isNotEmpty) {
        _items = [
          for (final i in d.items) SplitItem(name: i.name, amount: i.amount, personIds: [me, ..._friendIds]),
        ];
        _method = SplitMethod.itemized;
      }
    }
    _amountText.addListener(() => setState(() {}));
    _showDetails = _note.text.isNotEmpty || _attachments.isNotEmpty || _pendingPhoto != null;
  }

  /// How the split reads in the summary line: "Paid by you and split equally".
  String get _splitPhrase => switch (_method) {
    SplitMethod.equal => 'equally',
    SplitMethod.exact => 'by exact amounts',
    SplitMethod.percent => 'by percentages',
    SplitMethod.shares => 'by shares',
    SplitMethod.adjustment => 'with adjustments',
    SplitMethod.itemized => 'by item',
  };

  @override
  void dispose() {
    _description.dispose();
    _amountText.dispose();
    _note.dispose();
    for (final c in [..._inputs.values, ..._paidInputs.values]) {
      c.dispose();
    }
    super.dispose();
  }

  // -------------------------------------------------------------------------
  // Derived values
  // -------------------------------------------------------------------------

  int get _amount => parseMoney(_amountText.text, _currency) ?? 0;

  /// Me first, then friends by name.
  List<String> get _people {
    final map = ref.read(personMapProvider);
    final friends = _friendIds.toList()
      ..sort((a, b) => (map[a]?.name ?? '').toLowerCase().compareTo((map[b]?.name ?? '').toLowerCase()));
    return [_me, ...friends];
  }

  String _name(String id) {
    final p = ref.read(personMapProvider)[id];
    return p == null ? 'Someone' : (p.isMe ? 'You' : p.firstName);
  }

  TextEditingController _input(String id) =>
      _inputs.putIfAbsent(id, () => TextEditingController()..addListener(() => setState(() {})));

  TextEditingController _paidInput(String id) =>
      _paidInputs.putIfAbsent(id, () => TextEditingController()..addListener(() => setState(() {})));

  Map<String, double> _weights() => {
    for (final id in _people)
      id: switch (_method) {
        SplitMethod.exact || SplitMethod.adjustment => (parseMoney(_input(id).text, _currency) ?? 0).toDouble(),
        SplitMethod.percent || SplitMethod.shares => parseDecimal(_input(id).text) ?? 0,
        _ => 0,
      },
  };

  SplitResult get _split => computeOwed(
    method: _method,
    total: _amount,
    people: _people,
    included: _included,
    weights: _weights(),
    items: _items,
    money: (v) => formatMoney(v, _currency),
  );

  Map<String, int> get _paid {
    if (_payer != null) return {_payer!: _amount};
    return {for (final id in _people) id: parseMoney(_paidInput(id).text, _currency) ?? 0};
  }

  String? get _paidProblem {
    if (_payer != null) return _people.contains(_payer) ? null : 'Choose who paid.';
    final sum = _paid.values.fold<int>(0, (a, b) => a + b);
    if (sum == _amount) return null;
    final diff = _amount - sum;
    return diff > 0
        ? 'Payments are ${formatMoney(diff, _currency)} short of the total.'
        : 'Payments are ${formatMoney(-diff, _currency)} over the total.';
  }

  String? get _problem {
    if (_description.text.trim().isEmpty) return 'Add a description.';
    if (_amount <= 0) return 'Enter the total amount.';
    if (_friendIds.isEmpty) return 'Add at least one friend.';
    return _paidProblem ?? _split.error;
  }

  // -------------------------------------------------------------------------
  // Actions
  // -------------------------------------------------------------------------

  void _setMethod(SplitMethod m) => setState(() {
    _method = m;
    // Only the equal split lets people be left out with a checkbox.
    if (m != SplitMethod.equal) _included = {..._people};
    for (final c in _inputs.values) {
      c.text = m == SplitMethod.shares ? '1' : '';
    }
    if (m == SplitMethod.itemized && _items.isEmpty && _amount > 0) {
      _items = [SplitItem(name: 'Item 1', amount: _amount, personIds: _people)];
    }
  });

  Future<void> _pickPeople() async {
    final chosen = await pickPeople(context, selected: _friendIds, title: 'Split with');
    if (chosen == null) return;
    setState(() {
      final me = _me;
      final added = chosen.difference(_friendIds);
      _friendIds = chosen;
      _group = null;
      _included = {me, ..._included.intersection(chosen), ...added};
      _items = [
        for (final i in _items)
          i.copyWith(personIds: [...i.personIds.where((p) => p == me || chosen.contains(p)), ...added]),
      ];
      if (_payer != null && _payer != me && !chosen.contains(_payer)) _payer = me;
    });
  }

  Future<void> _pickGroup() async {
    final groups = [
      for (final g in ref.read(groupsProvider))
        if (!g.archived) g,
    ];
    final picked = await openSheet<Object>(
      context,
      (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('Group', style: context.text.titleLarge),
          ),
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person_rounded)),
            title: const Text('No group'),
            subtitle: const Text('Just between friends'),
            onTap: () => Navigator.pop(context, false),
          ),
          for (final g in groups)
            ListTile(
              leading: IconBadge(icon: iconFor(g.type.icon), color: Color(g.color)),
              title: Text(g.name),
              subtitle: Text('${g.memberIds.length} members'),
              onTap: () => Navigator.pop(context, g),
            ),
        ],
      ),
    );
    if (picked == null) return;
    setState(() {
      if (picked is Group) {
        final me = _me;
        _group = picked;
        _friendIds = {...picked.memberIds.where((id) => id != me)};
        _included = {me, ..._friendIds};
        _items = [for (final i in _items) i.copyWith(personIds: _people)];
        if (!_isEdit && _amount == 0) _currency = picked.currency;
        if (_payer != null && !_people.contains(_payer)) _payer = me;
      } else {
        _group = null;
      }
    });
  }

  Future<void> _editItem([int? index]) async {
    final existing = index == null ? null : _items[index];
    final result = await showDialog<SplitItem>(
      context: context,
      useRootNavigator: true,
      builder: (_) => _ItemDialog(item: existing, currency: _currency, people: _people),
    );
    if (result == null) return;
    setState(() {
      if (index == null) {
        _items = [..._items, result];
      } else {
        _items = [..._items]..[index] = result;
      }
    });
  }

  Future<void> _save() async {
    final problem = _problem;
    if (problem != null) {
      toast(problem);
      return;
    }
    if (_saving) return;
    setState(() => _saving = true);
    final actions = ref.read(actionsProvider);
    final attachments = [..._attachments];
    if (_pendingPhoto != null) attachments.add(await actions.saveAttachment(_pendingPhoto!));

    final people = _people;
    final owed = _split.owed;
    final paid = _paid;
    final weights = _weights();
    final shares = [
      for (final (i, id) in people.indexed)
        if (owed[i] != 0 || (paid[id] ?? 0) != 0)
          Share(personId: id, paid: paid[id] ?? 0, owed: owed[i], weight: weights[id] ?? 0),
    ];
    final e = widget.existing;
    final bill = SharedExpense(
      id: e?.id ?? newId(),
      groupId: _group?.id,
      description: _description.text.trim(),
      amount: _amount,
      currency: _currency,
      date: _date,
      categoryId: _category?.id,
      method: _method,
      shares: shares,
      items: _method == SplitMethod.itemized ? _items : const [],
      note: _note.text.trim(),
      attachmentIds: attachments,
      comments: e?.comments ?? const [],
      myAccountId: shares.any((s) => s.personId == _me) ? _myAccountId : null,
      createdAt: e?.createdAt ?? DateTime.now(),
    );
    await actions.saveSharedExpense(bill, isNew: e == null);
    tapFeedback(ref);
    if (!mounted) return;
    Navigator.pop(context);
    toast(e == null ? 'Bill added' : 'Bill updated');
  }

  Future<void> _delete() async {
    final ok = await confirm(
      context,
      title: 'Delete this bill?',
      message: 'It is removed for everyone on it and balances are recalculated.',
    );
    if (!ok || !mounted) return;
    await ref.read(actionsProvider).deleteSharedExpense(widget.existing!);
    if (mounted) Navigator.pop(context);
    toast('Bill deleted');
  }

  // -------------------------------------------------------------------------
  // UI
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final people = ref.watch(personMapProvider);
    final c = currencyOf(_currency);
    final split = _split;
    final problem = _problem;
    final myIndex = _people.indexOf(_me);
    // A part stays open while the bill uses it, so nothing typed is ever hidden.
    final paidByOpen = _showPaidBy || _payer != _me;
    final splitOpen = _showSplit || _method != SplitMethod.equal || _people.any((id) => !_included.contains(id));
    final myNet = (_paid[_me] ?? 0) - (myIndex < 0 ? 0 : split.owed[myIndex]);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context)),
        title: Text(_isEdit ? 'Edit bill' : 'Split a bill'),
        actions: [
          if (_isEdit)
            IconButton(icon: const Icon(Icons.delete_outline_rounded), tooltip: 'Delete', onPressed: _delete),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  // Who is on the bill.
                  Row(
                    children: [
                      Expanded(
                        child: FieldTile(
                          icon: Icons.groups_rounded,
                          label: 'Group',
                          value: _group?.name ?? 'No group',
                          trailing: const SizedBox.shrink(),
                          onTap: _pickGroup,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FieldTile(
                          icon: Icons.person_add_alt_1_rounded,
                          label: 'With you and',
                          value: _friendIds.isEmpty
                              ? null
                              : _friendIds.length == 1
                              ? people[_friendIds.first]?.name
                              : '${_friendIds.length} people',
                          trailing: const SizedBox.shrink(),
                          onTap: _pickPeople,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () async {
                          final picked = await pickCategory(
                            context,
                            ref,
                            CategoryKind.expense,
                            selected: _category?.id,
                          );
                          if (picked != null) setState(() => _category = picked);
                        },
                        child: CategoryBadge(_category, size: 56),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _description,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(hintText: 'What was it for?'),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () async {
                          final code = await pickCurrency(context, ref, selected: _currency);
                          if (code != null) setState(() => _currency = code);
                        },
                        child: Container(
                          width: 56,
                          height: 56,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: context.scheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(c.flag, style: const TextStyle(fontSize: 18)),
                              Text(c.code, style: context.text.labelSmall),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _amountText,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          style: context.text.headlineSmall?.copyWith(fontFeatures: tabularFigures),
                          decoration: InputDecoration(
                            hintText: '0${c.decimals > 0 ? '.${'0' * c.decimals}' : ''}',
                            prefixText: '${c.symbol} ',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // Who paid and how it is split, in one line. Most bills never change it.
                  Panel(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      children: [
                        Text('Paid by', style: context.text.bodyLarge),
                        ActionChip(
                          label: Text(
                            _payer == null
                                ? 'several people'
                                : _payer == _me
                                ? 'you'
                                : _name(_payer!),
                          ),
                          tooltip: 'Change who paid',
                          onPressed: () => setState(() => _showPaidBy = !_showPaidBy),
                        ),
                        Text('and split', style: context.text.bodyLarge),
                        ActionChip(
                          label: Text(_splitPhrase),
                          tooltip: 'Change how it is split',
                          onPressed: () => setState(() => _showSplit = !_showSplit),
                        ),
                      ],
                    ),
                  ),
                  if (paidByOpen) ...[
                    const SizedBox(height: 16),
                    Text('Paid by', style: context.text.titleMedium),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final id in _people)
                          ChoiceChip(
                            avatar: PersonAvatar(people[id], size: 24),
                            label: Text(_name(id)),
                            selected: _payer == id,
                            onSelected: (_) => setState(() => _payer = id),
                          ),
                        ChoiceChip(
                          avatar: const Icon(Icons.group_rounded, size: 18),
                          label: const Text('Several people'),
                          selected: _payer == null,
                          onSelected: (_) => setState(() => _payer = null),
                        ),
                      ],
                    ),
                    if (_payer == null) ...[
                      const SizedBox(height: 8),
                      for (final id in _people)
                        _PersonRow(
                          person: people[id],
                          name: _name(id),
                          trailing: _NumberField(controller: _paidInput(id), prefix: c.symbol, hint: '0'),
                        ),
                      if (_paidProblem != null && _amount > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(_paidProblem!, style: TextStyle(color: context.scheme.error)),
                        ),
                    ],
                  ],
                  if (splitOpen) ...[
                    const SizedBox(height: 16),

                    // How it is split.
                    Text('Split', style: context.text.titleMedium),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 40,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: SplitMethod.values.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, i) {
                          final m = SplitMethod.values[i];
                          return ChoiceChip(
                            label: Text(m.label),
                            selected: _method == m,
                            onSelected: (_) => _setMethod(m),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(_method.hint, style: context.text.bodySmall?.copyWith(color: context.scheme.onSurfaceVariant)),
                    const SizedBox(height: 8),
                    if (_method == SplitMethod.itemized)
                      _itemsEditor(context, people)
                    else
                      for (final (i, id) in _people.indexed)
                        _PersonRow(
                          person: people[id],
                          name: _name(id),
                          subtitle: _amount > 0 && _method != SplitMethod.exact
                              ? formatMoney(split.owed[i], _currency)
                              : null,
                          dimmed: _method == SplitMethod.equal && !_included.contains(id),
                          trailing: switch (_method) {
                            SplitMethod.equal => Checkbox(
                              value: _included.contains(id),
                              onChanged: (v) => setState(() => (v ?? false) ? _included.add(id) : _included.remove(id)),
                            ),
                            SplitMethod.exact => _NumberField(controller: _input(id), prefix: c.symbol, hint: '0'),
                            SplitMethod.percent => _NumberField(controller: _input(id), suffix: '%', hint: '0'),
                            SplitMethod.shares => _Stepper(
                              value: (parseDecimal(_input(id).text) ?? 0).round(),
                              onChanged: (v) => setState(() => _input(id).text = '$v'),
                            ),
                            SplitMethod.adjustment => _NumberField(
                              controller: _input(id),
                              prefix: '+${c.symbol}',
                              hint: '0',
                            ),
                            SplitMethod.itemized => const SizedBox.shrink(),
                          },
                        ),
                    if (_method == SplitMethod.itemized && _amount > 0 && split.ok) ...[
                      const SizedBox(height: 8),
                      for (final (i, id) in _people.indexed)
                        _PersonRow(
                          person: people[id],
                          name: _name(id),
                          trailing: MoneyText(
                            split.owed[i],
                            _currency,
                            style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                    ],
                  ],
                  const SizedBox(height: 12),

                  // Everything else.
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      OptionPill(
                        icon: Icons.event_rounded,
                        label: friendlyDay(_date),
                        tooltip: 'Date',
                        onTap: () async {
                          final d = await pickDate(context, _date);
                          if (d != null) setState(() => _date = d);
                        },
                      ),
                      const SizedBox(width: 8),
                      OptionPill(
                        icon: _showDetails ? Icons.expand_less_rounded : Icons.edit_note_rounded,
                        label: 'Details',
                        tooltip: _showDetails ? 'Hide the details' : 'Note, receipt photo and which account',
                        onTap: () => setState(() => _showDetails = !_showDetails),
                      ),
                    ],
                  ),
                  if (_showDetails) ...[
                    const SizedBox(height: 12),
                    FieldTile(
                      icon: Icons.account_balance_wallet_rounded,
                      label: 'Record in my accounts',
                      value: ref.watch(accountMapProvider)[_myAccountId]?.name ?? 'Do not record',
                      onTap: _pickMyAccount,
                    ),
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
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final id in _attachments)
                          AttachmentThumb(
                            id,
                            onRemove: () => setState(() => _attachments = [..._attachments]..remove(id)),
                          ),
                        if (_pendingPhoto != null)
                          GestureDetector(
                            onTap: () => showPhoto(context, _pendingPhoto!),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: Image.memory(_pendingPhoto!, width: 72, height: 72, fit: BoxFit.cover),
                            ),
                          ),
                        ActionChip(
                          avatar: const Icon(Icons.add_a_photo_rounded, size: 18),
                          label: const Text('Add receipt photo'),
                          onPressed: () async {
                            final bytes = await pickPhoto(context);
                            if (bytes == null) return;
                            final id = await ref.read(actionsProvider).saveAttachment(bytes);
                            if (mounted) setState(() => _attachments = [..._attachments, id]);
                          },
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              decoration: BoxDecoration(
                color: context.scheme.surfaceContainerLow,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_amount > 0 && _friendIds.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        problem ??
                            (myNet > 0
                                ? 'You get back ${formatMoney(myNet, _currency)}'
                                : myNet < 0
                                ? 'You owe ${formatMoney(-myNet, _currency)}'
                                : 'You are all square on this one'),
                        style: context.text.labelLarge?.copyWith(
                          color: problem != null
                              ? context.scheme.error
                              : myNet > 0
                              ? context.colors.income
                              : myNet < 0
                              ? context.colors.expense
                              : context.scheme.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: const Icon(Icons.check_rounded),
                      label: Text(_isEdit ? 'Save changes' : 'Save bill'),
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

  Future<void> _pickMyAccount() async {
    final accounts = ref.read(activeAccountsProvider);
    final picked = await openSheet<Object>(
      context,
      (context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text('Record in my accounts', style: context.text.titleLarge),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Your share shows up as spending, and the account changes by what you really paid.',
              style: context.text.bodySmall?.copyWith(color: context.scheme.onSurfaceVariant),
            ),
          ),
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.block_rounded)),
            title: const Text('Do not record'),
            onTap: () => Navigator.pop(context, false),
          ),
          for (final a in accounts)
            ListTile(
              leading: IconBadge(icon: iconFor(a.icon), color: Color(a.color)),
              title: Text(a.name),
              subtitle: Text(a.type.label),
              onTap: () => Navigator.pop(context, a),
            ),
        ],
      ),
    );
    if (picked == null) return;
    setState(() => _myAccountId = picked is Account ? picked.id : null);
  }

  Widget _itemsEditor(BuildContext context, Map<String, Person> people) {
    final itemsTotal = _items.fold<int>(0, (a, b) => a + b.amount);
    final extra = _amount - itemsTotal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, item) in _items.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Panel(
              color: context.scheme.surfaceContainerHigh,
              padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
              radius: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => _editItem(i),
                          child: Text(item.name, style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                        ),
                      ),
                      MoneyText(
                        item.amount,
                        _currency,
                        style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Remove item',
                        onPressed: () => setState(() => _items = [..._items]..removeAt(i)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final id in _people)
                        FilterChip(
                          avatar: PersonAvatar(people[id], size: 22),
                          label: Text(_name(id)),
                          selected: item.personIds.contains(id),
                          visualDensity: VisualDensity.compact,
                          onSelected: (v) => setState(() {
                            final ids = [...item.personIds];
                            v ? ids.add(id) : ids.remove(id);
                            _items = [..._items]..[i] = item.copyWith(personIds: ids);
                          }),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        Row(
          children: [
            TextButton.icon(onPressed: _editItem, icon: const Icon(Icons.add_rounded), label: const Text('Add item')),
            const Spacer(),
            if (_amount > 0 && extra != 0 && _items.isNotEmpty)
              Text(
                extra > 0
                    ? '${formatMoney(extra, _currency)} tax, tip and fees shared in proportion'
                    : '${formatMoney(-extra, _currency)} discount shared in proportion',
                style: context.text.bodySmall?.copyWith(color: context.scheme.onSurfaceVariant),
              ),
          ],
        ),
      ],
    );
  }
}

String _trimNumber(double v) {
  final s = v.toStringAsFixed(2);
  return s.replaceFirst(RegExp(r'\.?0+$'), '');
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    required this.person,
    required this.name,
    required this.trailing,
    this.subtitle,
    this.dimmed = false,
  });

  final Person? person;
  final String name;
  final String? subtitle;
  final Widget trailing;
  final bool dimmed;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    duration: const Duration(milliseconds: 160),
    opacity: dimmed ? 0.45 : 1,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          PersonAvatar(person, size: 38),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: context.text.bodySmall?.copyWith(
                      color: context.scheme.onSurfaceVariant,
                      fontFeatures: tabularFigures,
                    ),
                  ),
              ],
            ),
          ),
          trailing,
        ],
      ),
    ),
  );
}

class _NumberField extends StatelessWidget {
  const _NumberField({required this.controller, this.prefix, this.suffix, this.hint});

  final TextEditingController controller;
  final String? prefix;
  final String? suffix;
  final String? hint;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 128,
    child: TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textAlign: TextAlign.end,
      style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w600, fontFeatures: tabularFigures),
      decoration: InputDecoration(
        isDense: true,
        hintText: hint,
        prefixText: prefix == null ? null : '$prefix ',
        suffixText: suffix,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      ),
    ),
  );
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton.filledTonal(
        icon: const Icon(Icons.remove_rounded, size: 18),
        visualDensity: VisualDensity.compact,
        onPressed: value > 0 ? () => onChanged(value - 1) : null,
      ),
      SizedBox(
        width: 36,
        child: Text(
          '$value',
          textAlign: TextAlign.center,
          style: context.text.titleMedium?.copyWith(fontFeatures: tabularFigures),
        ),
      ),
      IconButton.filledTonal(
        icon: const Icon(Icons.add_rounded, size: 18),
        visualDensity: VisualDensity.compact,
        onPressed: () => onChanged(value + 1),
      ),
    ],
  );
}

class _ItemDialog extends StatefulWidget {
  const _ItemDialog({this.item, required this.currency, required this.people});

  final SplitItem? item;
  final String currency;
  final List<String> people;

  @override
  State<_ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends State<_ItemDialog> {
  late final _name = TextEditingController(text: widget.item?.name ?? '');
  late final _amount = TextEditingController(
    text: widget.item == null ? '' : plainAmount(widget.item!.amount, widget.currency),
  );

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _submit() {
    final amount = parseMoney(_amount.text, widget.currency) ?? 0;
    final name = _name.text.trim();
    if (name.isEmpty || amount <= 0) return;
    Navigator.pop(context, SplitItem(name: name, amount: amount, personIds: widget.item?.personIds ?? widget.people));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.item == null ? 'Add item' : 'Edit item'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Item name'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(hintText: 'Price', prefixText: '${currencyOf(widget.currency).symbol} '),
          onSubmitted: (_) => _submit(),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _submit, child: const Text('Save')),
    ],
  );
}
