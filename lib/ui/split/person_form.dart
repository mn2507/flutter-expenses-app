import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/catalog.dart';
import '../../data/models.dart';
import '../../state/actions.dart';
import '../../state/providers.dart';
import '../app_keys.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import '../widgets/pickers.dart';

/// Adds a friend or edits one (including my own profile). Returns the saved
/// person.
Future<Person?> openPersonForm(BuildContext context, {Person? existing}) =>
    openModal<Person>(context, PersonForm(existing: existing), maxWidth: 480);

class PersonForm extends ConsumerStatefulWidget {
  const PersonForm({super.key, this.existing});

  final Person? existing;

  @override
  ConsumerState<PersonForm> createState() => _PersonFormState();
}

class _PersonFormState extends ConsumerState<PersonForm> {
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _email = TextEditingController(text: widget.existing?.email ?? '');
  late final _phone = TextEditingController(text: widget.existing?.phone ?? '');
  late final _note = TextEditingController(text: widget.existing?.note ?? '');
  late Color? _color = widget.existing == null ? null : Color(widget.existing!.color);

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      toast('Enter a name.');
      return;
    }
    final old = widget.existing;
    final duplicate = ref
        .read(peopleProvider)
        .any((p) => p.id != old?.id && p.name.toLowerCase() == name.toLowerCase());
    if (duplicate) {
      toast('You already have someone called $name.');
      return;
    }
    final person = Person(
      id: old?.id ?? newId(),
      name: name,
      email: _email.text.trim(),
      phone: _phone.text.trim(),
      color: argb(_color ?? colorForName(name)),
      isMe: old?.isMe ?? false,
      note: _note.text.trim(),
    );
    await ref.read(actionsProvider).savePerson(person, isNew: old == null);
    if (mounted) Navigator.pop(context, person);
  }

  Future<void> _delete() async {
    final p = widget.existing!;
    if (ref.read(actionsProvider).personInUse(p)) {
      toast('${p.firstName} is on bills or in a group. Remove those first.');
      return;
    }
    final ok = await confirm(context, title: 'Remove ${p.name}?');
    if (!ok) return;
    await ref.read(actionsProvider).deletePerson(p);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final old = widget.existing;
    final preview = Person(
      id: 'preview',
      name: _name.text.trim().isEmpty ? '?' : _name.text.trim(),
      color: argb(_color ?? colorForName(_name.text.trim())),
    );
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context)),
        title: Text(
          old == null
              ? 'Add friend'
              : old.isMe
              ? 'Your profile'
              : 'Edit friend',
        ),
        actions: [
          if (old != null && !old.isMe)
            IconButton(
              tooltip: 'Remove friend',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: _delete,
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Center(child: PersonAvatar(preview, size: 84)),
            const SizedBox(height: 20),
            TextField(
              controller: _name,
              autofocus: old == null,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name', prefixIcon: Icon(Icons.person_rounded)),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(
                labelText: 'Email (optional)',
                prefixIcon: Icon(Icons.alternate_email_rounded),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Phone (optional)',
                prefixIcon: Icon(Icons.phone_rounded),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                prefixIcon: Icon(Icons.notes_rounded),
              ),
            ),
            const SizedBox(height: 20),
            Text('Color', style: context.text.labelLarge),
            const SizedBox(height: 10),
            ColorSwatches(
              selected: _color ?? colorForName(_name.text.trim()),
              onChanged: (c) => setState(() => _color = c),
            ),
            const SizedBox(height: 28),
            SizedBox(
              height: 54,
              child: FilledButton(onPressed: _save, child: Text(old == null ? 'Add friend' : 'Save')),
            ),
          ],
        ),
      ),
    );
  }
}
