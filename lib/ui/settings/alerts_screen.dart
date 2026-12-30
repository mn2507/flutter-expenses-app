import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/quick_entry.dart';
import '../../services/reminders.dart';
import '../app_keys.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';

/// Words in the names of apps that tell about payments. Those come first.
final _money = RegExp(
  r'bank|pay|wallet|money|cash|card|finance|invest|cimb|\brhb|\bmae\b|\bgx|grab|boost|bigpay|shopee|setel|wise|revolut'
  r"|touch 'n go|\btng|\btnb|amex|visa",
  caseSensitive: false,
);

/// Picking the apps whose notifications say what was paid or received.
class AlertsScreen extends ConsumerStatefulWidget {
  const AlertsScreen({super.key});

  @override
  ConsumerState<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends ConsumerState<AlertsScreen> with WidgetsBindingObserver {
  List<({String id, String name})>? _apps;
  Set<String> _picked = {};
  bool _access = false;
  bool _all = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from Android's settings.
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final state = await QuickEntry.alerts();
    final apps = _apps ?? await QuickEntry.alertApps();
    if (!mounted) return;
    setState(() {
      _access = state.access;
      _picked = state.apps;
      _apps = apps;
    });
  }

  Future<void> _pick(String id, bool on) async {
    final picked = {..._picked};
    on ? picked.add(id) : picked.remove(id);
    setState(() => _picked = picked);
    await QuickEntry.setAlerts(picked);
    if (on && !await Reminders.requestPermission()) {
      toast('Allow notifications for Whalespend too, or it can\'t show you what it found.');
    }
  }

  Future<void> _turnOff() async {
    setState(() => _picked = {});
    await QuickEntry.setAlerts(const {});
    toast('Turned off. Whalespend no longer reads any notification.');
  }

  @override
  Widget build(BuildContext context) {
    final muted = context.text.bodyMedium?.copyWith(color: context.scheme.onSurfaceVariant);
    final apps = _apps ?? const [];
    // An app that was picked is always listed, so that it can be taken off.
    final first = [
      for (final a in apps)
        if (_money.hasMatch(a.name) || _picked.contains(a.id)) a,
    ];
    final shown = _all ? [...first, ...apps.where((a) => !first.contains(a))] : first;
    return Scaffold(
      appBar: AppBar(title: const Text('Bank notifications')),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Add payments with one tap', style: context.text.titleMedium),
                  const SizedBox(height: 6),
                  Text(
                    'When your bank or e-wallet tells you about a payment or money received, Whalespend asks whether to '
                    'add it. Nothing is added until you tap.',
                    style: muted,
                  ),
                  const SizedBox(height: 12),
                  for (final line in const [
                    'Only the apps you pick are read. All others are skipped unread.',
                    'It happens on this phone. The text is not kept and not sent anywhere.',
                    'Messages with sign-in codes are ignored.',
                  ])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.check_rounded, size: 18, color: context.colors.income),
                          const SizedBox(width: 8),
                          Expanded(child: Text(line, style: context.text.bodyMedium)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (_picked.isNotEmpty && !_access)
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('One step left: allow it in Android', style: context.text.titleMedium),
                    const SizedBox(height: 6),
                    Text(
                      'Android can only allow all notifications at once, so its warning is broad. If it says the setting is '
                      'restricted, open App info, tap the three dots and choose "Allow restricted settings", then try again.',
                      style: muted,
                    ),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: QuickEntry.openAlertAccess, child: const Text('Allow in Android')),
                    TextButton(onPressed: QuickEntry.openAppInfo, child: const Text('App info')),
                  ],
                ),
              ),
            if (_picked.isNotEmpty && _access)
              Panel(
                child: Row(
                  children: [
                    Icon(Icons.check_circle_rounded, color: context.colors.income),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _picked.length == 1 ? 'On for 1 app' : 'On for ${_picked.length} apps',
                        style: context.text.titleMedium,
                      ),
                    ),
                    TextButton(onPressed: _turnOff, child: const Text('Turn off')),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 22, 8, 8),
              child: Text('Read payments from', style: context.text.titleSmall),
            ),
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  for (final a in shown)
                    SwitchListTile(
                      key: ValueKey(a.id),
                      title: Text(a.name),
                      value: _picked.contains(a.id),
                      onChanged: (on) => _pick(a.id, on),
                    ),
                  if (_apps != null && !_all)
                    ListTile(
                      leading: const Icon(Icons.expand_more_rounded),
                      title: const Text('Show all apps'),
                      onTap: () => setState(() => _all = true),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
