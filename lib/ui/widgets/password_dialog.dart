import 'package:material_ui/material_ui.dart';

/// The shortest password a new backup can have.
const minPasswordLength = 8;

/// Asks for the password of a backup. For a [newBackup] it can be left out,
/// which returns an empty text. Null means the user cancelled.
Future<String?> askBackupPassword(BuildContext context, {required bool newBackup}) => showDialog<String>(
  context: context,
  useRootNavigator: true,
  builder: (_) => _PasswordDialog(newBackup: newBackup),
);

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({required this.newBackup});

  final bool newBackup;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _password = TextEditingController();
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _password.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  bool get _ready => _password.text.length >= (widget.newBackup ? minPasswordLength : 1);

  void _done() {
    if (_ready) Navigator.pop(context, _password.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.newBackup ? 'Protect this backup' : 'Backup password'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.newBackup
              ? 'Without a password, anyone who gets the file can read all your entries and receipts. '
                    'A forgotten password cannot be recovered.'
              : 'This backup is protected. Enter the password it was saved with.',
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _password,
          autofocus: true,
          obscureText: !_visible,
          autocorrect: false,
          enableSuggestions: false,
          onSubmitted: (_) => _done(),
          decoration: InputDecoration(
            labelText: 'Password',
            helperText: widget.newBackup ? 'At least $minPasswordLength characters' : null,
            suffixIcon: IconButton(
              tooltip: _visible ? 'Hide password' : 'Show password',
              onPressed: () => setState(() => _visible = !_visible),
              icon: Icon(_visible ? Icons.visibility_off_rounded : Icons.visibility_rounded),
            ),
          ),
        ),
      ],
    ),
    actions: [
      if (widget.newBackup)
        TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('No password'))
      else
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _ready ? _done : null, child: Text(widget.newBackup ? 'Protect' : 'Restore')),
    ],
  );
}
