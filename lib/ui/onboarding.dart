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
import 'sync_tile.dart';
import 'theme.dart';
import 'widgets/common.dart';
import 'widgets/pickers.dart';

/// First launch: one screen. Only the currency matters now, and it is guessed;
/// a name, balances and more accounts can wait until they are wanted.
class Onboarding extends ConsumerStatefulWidget {
  const Onboarding({super.key});

  @override
  ConsumerState<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends ConsumerState<Onboarding> {
  late String _currency = ref.read(settingsProvider).baseCurrency;
  bool _working = false;

  Future<void> _start({bool sample = false}) async {
    if (_working) return;
    setState(() => _working = true);
    final settings = ref.read(settingsProvider.notifier);
    await settings.change((s) => s.copyWith(baseCurrency: _currency));
    if (sample) {
      await ref.read(demoDataProvider).load();
    } else {
      await ref.read(actionsProvider).createFirstAccount();
    }
    await settings.change((s) => s.copyWith(onboarded: true));
  }

  Future<void> _signIn() async {
    await ref.read(settingsProvider.notifier).change((s) => s.copyWith(baseCurrency: _currency));
    await signInWithGoogle(ref);
  }

  @override
  Widget build(BuildContext context) {
    final fetching = ref.watch(syncProvider).status == SyncStatus.working;
    final busy = _working || fetching;
    final currency = currencyOf(_currency);
    final muted = context.scheme.onSurfaceVariant;

    return Scaffold(
      body: SafeArea(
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
                  Text(
                    'Type the amount.\nTap what it was for.',
                    style: context.text.headlineMedium?.copyWith(fontSize: 32),
                    textAlign: TextAlign.center,
                  ).animate().fadeIn(delay: 250.ms, duration: 400.ms),
                  const SizedBox(height: 12),
                  Text(
                    'That is all it takes to keep track, alone or shared with friends.',
                    style: context.text.bodyLarge?.copyWith(color: muted),
                    textAlign: TextAlign.center,
                  ).animate().fadeIn(delay: 350.ms, duration: 400.ms),
                  const SizedBox(height: 36),
                  FieldTile(
                    icon: Icons.payments_rounded,
                    label: 'Your currency',
                    value: '${currency.flag}  ${currency.name}',
                    onTap: () async {
                      final c = await pickCurrency(context, ref, selected: _currency);
                      if (c != null) setState(() => _currency = c);
                    },
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 58,
                    child: FilledButton(onPressed: busy ? null : _start, child: const Text('Start')),
                  ),
                  const SizedBox(height: 8),
                  if (Sync.available) ...[
                    SizedBox(
                      height: 58,
                      child: OutlinedButton(
                        onPressed: busy ? null : _signIn,
                        child: Text(fetching ? 'Getting your data…' : 'Sign in with Google'),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                      child: Text(
                        'Keeps your phone and the web the same, through your own Google Drive.',
                        style: context.text.bodySmall?.copyWith(color: muted),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                  TextButton(
                    onPressed: busy ? null : () => _start(sample: true),
                    child: const Text('Look around with sample data'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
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
