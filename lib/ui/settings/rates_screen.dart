import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/currencies.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../services/rates_service.dart';
import '../../state/providers.dart';
import '../app_keys.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';

/// Exchange rates against the base currency, with the option to set a rate
/// by hand.
class RatesScreen extends ConsumerStatefulWidget {
  const RatesScreen({super.key});

  @override
  ConsumerState<RatesScreen> createState() => _RatesScreenState();
}

class _RatesScreenState extends ConsumerState<RatesScreen> {
  String _query = '';
  bool _refreshing = false;

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    final ok = await ref.read(ratesProvider.notifier).refresh();
    if (!mounted) return;
    setState(() => _refreshing = false);
    toast(ok ? 'Rates updated' : 'Could not reach the rate service. Check your connection.');
  }

  Future<void> _edit(Currency c) async {
    final rates = ref.read(ratesProvider);
    final fx = ref.read(fxProvider);
    final base = fx.base;
    final current = fx.pairRate(base, c.code);
    final text = await promptText(
      context,
      title: '1 $base in ${c.code}',
      initial: current == null ? '' : _trim(current),
      hint: 'Leave empty to use the downloaded rate',
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
    );
    if (text == null) return;
    final notifier = ref.read(ratesProvider.notifier);
    if (text.isEmpty) {
      await notifier.setManual(c.code, null);
      return;
    }
    final typed = parseDecimal(text);
    final baseRate = rates.rate(base);
    if (typed == null || typed <= 0 || baseRate == null) {
      toast('Enter a number greater than zero.');
      return;
    }
    // Rates are stored per US dollar, so the typed pair rate is rebased.
    await notifier.setManual(c.code, typed * baseRate);
  }

  static String _trim(double v) {
    final s = v >= 100 ? v.toStringAsFixed(2) : v.toStringAsPrecision(5);
    return s.contains('.') ? s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '') : s;
  }

  @override
  Widget build(BuildContext context) {
    final rates = ref.watch(ratesProvider);
    final fx = ref.watch(fxProvider);
    final settings = ref.watch(settingsProvider);
    final muted = context.scheme.onSurfaceVariant;
    final q = _query.toLowerCase();
    // Currencies in use come first, then the rest by code.
    final recent = settings.recentCurrencies.toSet();
    final list =
        [
          for (final c in allCurrencies)
            if (c.code != fx.base &&
                (q.isEmpty || c.code.toLowerCase().contains(q) || c.name.toLowerCase().contains(q)))
              c,
        ]..sort((a, b) {
          final r = (recent.contains(a.code) ? 0 : 1) - (recent.contains(b.code) ? 0 : 1);
          return r != 0 ? r : a.code.compareTo(b.code);
        });

    return Scaffold(
      appBar: AppBar(
        title: const Text('Exchange rates'),
        actions: [
          _refreshing
              ? const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5)),
                )
              : IconButton(tooltip: 'Update now', icon: const Icon(Icons.refresh_rounded), onPressed: _refresh),
        ],
      ),
      body: ContentWidth(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      rates.isLive
                          ? 'Updated ${relativeDays(rates.fetchedAt!)} at ${timeOfDay(rates.fetchedAt!)}'
                          : 'Using rough built-in rates until the first update',
                      style: context.text.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Rates refresh automatically when you are online. Tap a currency to set your own rate, '
                      'for example the one your bank gave you.',
                      style: context.text.bodySmall?.copyWith(color: muted),
                    ),
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: () => launchUrl(Uri.parse(ratesSourceUrl), mode: LaunchMode.externalApplication),
                      child: Text(
                        'Rates By $ratesSourceName',
                        style: context.text.labelMedium?.copyWith(
                          color: context.scheme.primary,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Search currencies',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
                onChanged: (v) => setState(() => _query = v.trim()),
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final c = list[i];
                  final rate = fx.pairRate(fx.base, c.code);
                  final manual = rates.manual.containsKey(c.code);
                  return ListTile(
                    leading: Text(c.flag, style: const TextStyle(fontSize: 26)),
                    title: Text(c.code, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          rate == null ? 'No rate' : _trim(rate),
                          style: context.text.titleSmall?.copyWith(
                            fontFeatures: tabularFigures,
                            color: rate == null ? context.scheme.error : null,
                          ),
                        ),
                        if (manual) Text('your rate', style: context.text.labelSmall?.copyWith(color: muted)),
                      ],
                    ),
                    onTap: () => _edit(c),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
