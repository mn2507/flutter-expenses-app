import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../core/currencies.dart';
import '../../data/models.dart';
import '../../state/actions.dart';
import '../../state/providers.dart';
import '../app_keys.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';

/// Creates or edits a group. Returns the saved group.
Future<Group?> openGroupForm(BuildContext context, {Group? existing}) =>
    openModal<Group>(context, GroupForm(existing: existing), maxWidth: 520);

class GroupForm extends ConsumerStatefulWidget {
  const GroupForm({super.key, this.existing});

  final Group? existing;

  @override
  ConsumerState<GroupForm> createState() => _GroupFormState();
}

class _GroupFormState extends ConsumerState<GroupForm> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _note = TextEditingController(text: widget.existing?.note ?? '');
  late GroupType _type = widget.existing?.type ?? GroupType.trip;
  late Set<String> _members = {...?widget.existing?.memberIds};
  late bool _simplify = widget.existing?.simplifyDebts ?? true;
  late String _currency = widget.existing?.currency ?? ref.read(settingsProvider).baseCurrency;
  late Color _color = Color(widget.existing?.color ?? argb(appPalette[11]));

  @override
  void initState() {
    super.initState();
    _members.add(ref.read(meProvider).id);
  }

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickMembers() async {
    final me = ref.read(meProvider).id;
    final picked = await pickPeople(context, selected: {..._members}..remove(me), title: 'Group members');
    if (picked == null) return;
    final old = widget.existing;
    if (old != null) {
      // People with bills in the group have to stay in it.
      final onBills = <String>{
        for (final e in ref.read(sharedExpensesProvider))
          if (e.groupId == old.id) ...e.personIds,
      };
      final dropped = _members.difference({...picked, me}).intersection(onBills);
      if (dropped.isNotEmpty) {
        final people = ref.read(personMapProvider);
        toast(
          '${dropped.map((id) => people[id]?.firstName ?? '?').join(', ')} still on bills here, so kept in the group.',
        );
        picked.addAll(dropped);
      }
    }
    setState(() => _members = {me, ...picked});
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      toast('Give the group a name.');
      return;
    }
    if (_members.length < 2) {
      toast('Add at least one other person.');
      return;
    }
    final old = widget.existing;
    final group = Group(
      id: old?.id ?? newId(),
      name: name,
      type: _type,
      memberIds: _members.toList(),
      simplifyDebts: _simplify,
      currency: _currency,
      color: argb(_color),
      note: _note.text.trim(),
      archived: old?.archived ?? false,
      createdAt: old?.createdAt ?? DateTime.now(),
    );
    await ref.read(actionsProvider).saveGroup(group, isNew: old == null);
    if (mounted) Navigator.pop(context, group);
  }

  @override
  Widget build(BuildContext context) {
    final people = ref.watch(personMapProvider);
    final members = [for (final id in _members) ?people[id]];
    final currency = currencyOf(_currency);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          tooltip: 'Close',
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(widget.existing == null ? 'New group' : 'Edit group'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(onPressed: _save, child: const Text('Save')),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              children: [
                IconBadge(icon: iconFor(_type.icon), color: _color, size: 60),
                const SizedBox(width: 14),
                Expanded(
                  child: TextField(
                    controller: _name,
                    autofocus: widget.existing == null,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Group name', hintText: 'Bali trip'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text('Type', style: context.text.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in GroupType.values)
                  ChoiceChip(
                    avatar: Icon(iconFor(t.icon), size: 18, color: _type == t ? context.scheme.onPrimary : null),
                    label: Text(t.label),
                    selected: _type == t,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _type = t),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            FieldTile(
              icon: Icons.group_rounded,
              label: 'Members',
              value: members.map((p) => p.isMe ? 'You' : p.firstName).join(', '),
              trailing: AvatarStack(members, size: 30),
              onTap: _pickMembers,
            ),
            const SizedBox(height: 10),
            FieldTile(
              icon: Icons.payments_rounded,
              label: 'Default currency',
              value: '${currency.flag}  ${currency.code} · ${currency.name}',
              onTap: () async {
                final c = await pickCurrency(context, ref, selected: _currency);
                if (c != null) setState(() => _currency = c);
              },
            ),
            const SizedBox(height: 10),
            Material(
              color: context.scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: SwitchListTile(
                value: _simplify,
                onChanged: (v) => setState(() => _simplify = v),
                secondary: const Icon(Icons.auto_fix_high_rounded),
                title: const Text('Simplify debts'),
                subtitle: const Text('Fewer payments: if Ana owes Ben and Ben owes Cy, Ana pays Cy directly.'),
              ),
            ),
            const SizedBox(height: 20),
            Text('Color', style: context.text.labelLarge),
            const SizedBox(height: 10),
            ColorSwatches(selected: _color, onChanged: (c) => setState(() => _color = c)),
            const SizedBox(height: 20),
            TextField(
              controller: _note,
              minLines: 2,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Notes (optional)',
                hintText: 'Wi-Fi password, house rules, booking references',
                alignLabelWithHint: true,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
