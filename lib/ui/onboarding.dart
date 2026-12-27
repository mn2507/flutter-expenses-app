import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/catalog.dart';
import '../core/currencies.dart';
import '../core/money.dart';
import '../data/models.dart';
import '../services/demo_data.dart';
import '../state/providers.dart';
import 'app_keys.dart';
import 'theme.dart';
import 'widgets/common.dart';
import 'widgets/pickers.dart';

/// First launch: a short welcome, then the few things the app needs to know.
class Onboarding extends ConsumerStatefulWidget {
  const Onboarding({super.key});

  @override
  ConsumerState<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends ConsumerState<Onboarding> {
  final _pages = PageController();
  final _name = TextEditingController();
  final _balance = TextEditingController();
  late String _currency = ref.read(settingsProvider).baseCurrency;
  AccountType _accountType = AccountType.bank;
  bool _working = false;

  @override
  void dispose() {
    _pages.dispose();
    _name.dispose();
    _balance.dispose();
    super.dispose();
  }

  Future<void> _finish({required bool sample}) async {
    if (_working) return;
    final balance = _balance.text.trim().isEmpty ? 0 : parseMoney(_balance.text, _currency);
    if (!sample && balance == null) {
      toast('The balance is not a number.');
      return;
    }
    setState(() => _working = true);
    final settings = ref.read(settingsProvider.notifier);
    await settings.change((s) => s.copyWith(baseCurrency: _currency));

    final name = _name.text.trim();
    if (name.isNotEmpty) {
      await ref.read(peopleProvider.notifier).upsert(ref.read(meProvider).copyWith(name: name));
    }
    if (sample) {
      await ref.read(demoDataProvider).load();
    } else {
      final account = Account(
        id: newId(),
        name: _accountType == AccountType.cash ? 'Cash' : _accountType.label,
        type: _accountType,
        currency: _currency,
        openingBalance: balance ?? 0,
        color: argb(appPalette[10]),
        icon: _accountType.icon,
      );
      await ref.read(accountsProvider.notifier).upsert(account);
      await settings.change((s) => s.copyWith(defaultAccountId: account.id));
    }
    await settings.change((s) => s.copyWith(onboarded: true));
  }

  @override
  Widget build(BuildContext context) {
    final currency = currencyOf(_currency);
    final muted = context.scheme.onSurfaceVariant;

    final welcome = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 112,
          height: 112,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(36),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [context.colors.heroStart, context.colors.heroEnd],
            ),
          ),
          child: Icon(Icons.account_balance_wallet_rounded, size: 56, color: context.colors.onHero),
        ).animate().scale(begin: const Offset(0.6, 0.6), duration: 600.ms, curve: Curves.easeOutBack),
        const SizedBox(height: 28),
        Text('All your money,\none calm place', style: context.text.headlineMedium, textAlign: TextAlign.center)
            .animate()
            .fadeIn(delay: 150.ms, duration: 400.ms),
        const SizedBox(height: 28),
        for (final (i, (icon, color, title, text)) in const [
          (
            Icons.bolt_rounded,
            Color(0xFFF59E0B),
            'Add anything in seconds',
            'Any currency, any account, from the app, a widget or a receipt photo.',
          ),
          (
            Icons.call_split_rounded,
            Color(0xFF14B8A6),
            'Split bills with friends',
            'Groups, uneven splits, who owes whom and settling up.',
          ),
          (
            Icons.insights_rounded,
            Color(0xFF6366F1),
            'See where it goes',
            'Budgets, goals, charts and reminders, all on your device.',
          ),
        ].indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                IconBadge(icon: icon, color: color, size: 46),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: context.text.titleSmall),
                      Text(text, style: context.text.bodySmall?.copyWith(color: muted)),
                    ],
                  ),
                ),
              ],
            ),
          ).animate().fadeIn(delay: (300 + 120 * i).ms, duration: 400.ms).slideX(begin: 0.08, end: 0),
        const SizedBox(height: 28),
        SizedBox(
          width: double.infinity,
          height: 54,
          child: FilledButton(
            onPressed: () => _pages.nextPage(
              duration: const Duration(milliseconds: 400),
              curve: Curves.easeOutCubic,
            ),
            child: const Text('Get started'),
          ),
        ),
      ],
    );

    final setup = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Set things up', style: context.text.headlineMedium),
        const SizedBox(height: 6),
        Text('You can change all of this later.', style: context.text.bodyMedium?.copyWith(color: muted)),
        const SizedBox(height: 24),
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Your name (optional)',
            prefixIcon: Icon(Icons.person_rounded),
          ),
        ),
        const SizedBox(height: 12),
        FieldTile(
          icon: Icons.payments_rounded,
          label: 'Main currency',
          value: '${currency.flag}  ${currency.code} · ${currency.name}',
          onTap: () async {
            final c = await pickCurrency(context, ref, selected: _currency);
            if (c != null) setState(() => _currency = c);
          },
        ),
        const SizedBox(height: 20),
        Text('Your first account', style: context.text.labelLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in const [AccountType.bank, AccountType.cash, AccountType.wallet, AccountType.card])
              ChoiceChip(
                avatar: Icon(iconFor(t.icon), size: 18),
                label: Text(t.label),
                selected: _accountType == t,
                showCheckmark: false,
                onSelected: (_) => setState(() => _accountType = t),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _balance,
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
          decoration: InputDecoration(
            labelText: 'How much is in it now? (optional)',
            prefixText: '${currency.symbol} ',
          ),
        ),
        const SizedBox(height: 28),
        SizedBox(
          height: 54,
          child: FilledButton(
            onPressed: _working ? null : () => _finish(sample: false),
            child: const Text('Start tracking'),
          ),
        ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: _working ? null : () => _finish(sample: true),
          child: const Text('Look around with sample data first'),
        ),
      ],
    );

    Widget page(Widget child) => Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460), child: child),
      ),
    );

    return Scaffold(
      body: SafeArea(
        child: PageView(
          controller: _pages,
          physics: const NeverScrollableScrollPhysics(),
          children: [page(welcome), page(setup)],
        ),
      ),
    );
  }
}
