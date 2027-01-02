import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart';
import '../core/currencies.dart';
import '../data/boot.dart';
import '../services/demo_data.dart';
import '../services/sync/sync.dart';
import '../state/actions.dart';
import '../state/providers.dart';
import 'account.dart';
import 'theme.dart';
import 'widgets/common.dart';
import 'widgets/pickers.dart';

/// First launch: log in, and whoever used the app before is straight back with
/// their entries. Only someone new is asked for a currency, which is guessed;
/// a name, balances and more accounts can wait until they are wanted.
class Onboarding extends ConsumerStatefulWidget {
  const Onboarding({super.key});

  @override
  ConsumerState<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends ConsumerState<Onboarding> {
  /// What the user picked in place of the guess.
  String? _picked;
  bool _withoutAccount = !Sync.available;
  bool _working = false;

  Future<void> _start({bool sample = false}) async {
    if (_working) return;
    setState(() => _working = true);
    final settings = ref.read(settingsProvider.notifier);
    if (_picked != null) await settings.change((s) => s.copyWith(baseCurrency: _picked));
    if (sample) {
      await ref.read(demoDataProvider).load();
    } else {
      await ref.read(actionsProvider).createFirstAccount();
    }
    await settings.change((s) => s.copyWith(onboarded: true));
  }

  Future<void> _otherAccount() async {
    setState(() => _working = true);
    await logOut(context);
    if (mounted) setState(() => _working = false);
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(syncProvider);
    final (step, content) = switch (account) {
      SyncState(isOn: true, lastSync: _?) => ('new', _newUser(account.email)),
      SyncState(isOn: true, status: != SyncStatus.working) => ('problem', _problem(account)),
      SyncState(isOn: true) || SyncState(loggingIn: true) => ('fetching', _fetching()),
      _ when _withoutAccount => ('new', _newUser(null)),
      _ => ('login', _login()),
    };
    return Scaffold(
      body: DisplayFeatureSubScreen(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _Tiles(),
                    const SizedBox(height: 36),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      child: Column(
                        key: ValueKey(step),
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: content,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _heading(String title, String text) => [
    Text(title, style: context.text.headlineMedium?.copyWith(fontSize: 32), textAlign: TextAlign.center),
    const SizedBox(height: 12),
    Text(
      text,
      style: context.text.bodyLarge?.copyWith(color: context.scheme.onSurfaceVariant),
      textAlign: TextAlign.center,
    ),
    const SizedBox(height: 36),
  ];

  Widget _mainButton(String label, VoidCallback onPressed, {Widget? icon}) => SizedBox(
    height: 58,
    child: FilledButton.icon(onPressed: _working ? null : onPressed, icon: icon, label: Text(label)),
  );

  Widget _quietButton(String label, VoidCallback onPressed) =>
      TextButton(onPressed: _working ? null : onPressed, child: Text(label));

  List<Widget> _login() => [
    ..._heading('Welcome to Whalespend', 'Log in to see your entries here, or to start if you are new.'),
    _mainButton(
      'Continue with Google',
      () => logIn(context, ref),
      icon: const DecoratedBox(
        decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle),
        child: Padding(padding: EdgeInsets.all(5), child: GoogleLogo()),
      ),
    ),
    Padding(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 16),
      child: Text(
        'Your entries are kept in your own Google account. Whalespend cannot see your other files.',
        style: context.text.bodySmall?.copyWith(color: context.scheme.onSurfaceVariant),
        textAlign: TextAlign.center,
      ),
    ),
    _quietButton('Use without an account', () => setState(() => _withoutAccount = true)),
    _quietButton('Look around with sample data', () => _start(sample: true)),
  ];

  List<Widget> _fetching() => [
    ..._heading('Getting your entries', 'This takes a moment.'),
    const Center(child: CircularProgressIndicator()),
  ];

  List<Widget> _problem(SyncState account) => [
    ..._heading('Almost there', switch (account.status) {
      SyncStatus.signIn => 'Google did not allow access for ${account.email}. Please log in again.',
      SyncStatus.updateNeeded => 'Another device has a newer version of Whalespend. Update this one to log in.',
      _ => 'You are logged in as ${account.email}, but your entries could not be fetched. Check your connection.',
    }),
    _mainButton(
      'Try again',
      () => account.status == SyncStatus.signIn ? logIn(context, ref) : ref.read(syncProvider.notifier).sync(),
    ),
    const SizedBox(height: 8),
    _quietButton('Use another account', _otherAccount),
  ];

  /// [email] is null without an account.
  List<Widget> _newUser(String? email) {
    final currency = currencyOf(_picked ?? ref.watch(settingsProvider.select((s) => s.baseCurrency)));
    return [
      ..._heading(
        'Type the amount.\nTap what it was for.',
        email == null
            ? 'That is all it takes. Your entries stay on this device only.'
            : 'That is all it takes. You are logged in as $email, and there are no entries in this account yet.',
      ),
      FieldTile(
        icon: Icons.payments_rounded,
        label: 'Your currency',
        value: '${currency.flag}  ${currency.name}',
        onTap: () async {
          final c = await pickCurrency(context, ref, selected: currency.code);
          if (c != null && mounted) setState(() => _picked = c);
        },
      ),
      const SizedBox(height: 12),
      _mainButton('Start', _start),
      const SizedBox(height: 8),
      if (email != null)
        _quietButton('Use another account', _otherAccount)
      else if (Sync.available)
        _quietButton('Back', () => setState(() => _withoutAccount = false))
      else
        _quietButton('Look around with sample data', () => _start(sample: true)),
    ];
  }
}

/// The category tiles people will tap, dropping into place.
class _Tiles extends StatelessWidget {
  const _Tiles();

  @override
  Widget build(BuildContext context) => Center(
    child: Wrap(
      spacing: 12,
      runSpacing: 12,
      alignment: WrapAlignment.center,
      children: [
        for (final (i, c) in defaultCategories().where((c) => c.parentId == null).take(8).indexed)
          IconBadge(icon: iconFor(c.icon), color: Color(c.color), size: 64)
              .animate()
              .fadeIn(delay: (50 * i).ms, duration: 250.ms)
              .scale(begin: const Offset(0.5, 0.5), delay: (50 * i).ms, duration: 450.ms, curve: Curves.easeOutBack),
      ],
    ),
  );
}
