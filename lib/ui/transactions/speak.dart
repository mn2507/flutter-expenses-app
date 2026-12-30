import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../logic/spoken.dart';
import '../../services/speech.dart';
import '../../state/actions.dart';
import '../../state/providers.dart';
import '../app_keys.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import 'txn_form.dart';

/// Whether this device can turn speech into text by itself.
final speechAvailableProvider = FutureProvider<bool>((ref) => Speech.available());

/// Listens, then saves what was said. When something is missing or unclear
/// the add screen opens instead, with what was understood filled in.
Future<void> addBySpeaking(BuildContext context, WidgetRef ref) async {
  final said = await openSheet<String>(context, (_) => const _Listening());
  if (said == null || said.trim().isEmpty || !context.mounted) return;
  final actions = ref.read(actionsProvider);
  final account = actions.defaultAccount();
  final found = parseSpoken(
    said,
    currency: account?.currency ?? ref.read(settingsProvider).baseCurrency,
    categories: ref.read(categoriesProvider),
    txns: ref.read(transactionsProvider),
    now: DateTime.now(),
  );
  if (!found.sure || account == null || !ref.read(settingsProvider).quickSave) {
    await openTxnForm(context, type: found.type, found: found, items: found.items);
    return;
  }
  final txn = await actions.saveFound(found, account);
  tapFeedback(ref);
  if (!context.mounted) return;
  toast(savedMessage(ref, txn), actionLabel: 'Undo', onAction: () => actions.deleteTxn(txn));
}

class _Listening extends StatefulWidget {
  const _Listening();

  @override
  State<_Listening> createState() => _ListeningState();
}

class _ListeningState extends State<_Listening> {
  String _heard = '';
  SpeechProblem? _problem;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    setState(() {
      _heard = '';
      _problem = null;
    });
    Speech.start(
      onPartial: (t) => setState(() => _heard = t),
      onDone: (t) => Navigator.pop(context, t),
      onProblem: (p) => setState(() => _problem = p),
    );
  }

  @override
  void dispose() {
    Speech.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    final muted = context.scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 36,
            backgroundColor: problem == null ? context.colors.accent : context.scheme.surfaceContainerHigh,
            child: Icon(
              problem == null ? Icons.mic_rounded : Icons.mic_off_rounded,
              size: 34,
              color: problem == null ? context.colors.onAccent : muted,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            switch (problem) {
              null => _heard.isEmpty ? 'Say the amount and what it was for' : _heard,
              SpeechProblem.unavailable => 'This phone can\'t turn speech into text by itself',
              SpeechProblem.permission => 'Allow the microphone for Whalespend in the phone\'s settings to use this',
              SpeechProblem.language =>
                'Your phone has to download its language for speech first. Try again in a few minutes',
              SpeechProblem.nothing => 'Nothing was heard',
              SpeechProblem.failed => 'That didn\'t work',
            },
            textAlign: TextAlign.center,
            style: context.text.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            problem == null ? 'Such as "twelve fifty lunch". Your voice stays on this phone.' : '',
            textAlign: TextAlign.center,
            style: context.text.bodyMedium?.copyWith(color: muted),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            height: 54,
            child: problem == null || problem == SpeechProblem.unavailable
                ? OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))
                : FilledButton(onPressed: _start, child: const Text('Try again')),
          ),
        ],
      ),
    );
  }
}
