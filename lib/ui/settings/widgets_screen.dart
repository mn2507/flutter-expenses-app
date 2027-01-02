import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/quick_entry.dart';
import '../../services/reminders.dart';
import '../app_keys.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';

/// The Android widgets: class, name and what it is for.
const _widgets = [
  ('QuickAddWidgetProvider', 'Quick add', 'Type an amount and tap what it was for.'),
  ('BarWidgetProvider', 'Quick bar', 'One slim row with every way to add.'),
  ('UsualWidgetProvider', 'Add again', 'What you buy most, added with one tap.'),
  ('SpendingWidgetProvider', 'Spending', 'Today and this month. Wider, the last seven days.'),
  ('BudgetsWidgetProvider', 'Budgets', 'What is left of each budget.'),
  ('ComingWidgetProvider', 'Coming up', 'Bills and income that are due next.'),
  ('AddButtonWidgetProvider', 'Add expense', 'A small button that opens the number pad.'),
  ('ScanButtonWidgetProvider', 'Scan receipt', 'A small button that opens the camera.'),
  ('SpeakButtonWidgetProvider', 'Say an expense', 'A small button that listens. Needs Android 12 or newer.'),
];

/// What the lock screen of a brand of phone can do, in short, and how.
/// [asks] is for brands where showing over the lock screen has to be allowed.
typedef LockGuide = ({String name, List<String> steps, bool asks});

/// By the maker's name as Android gives it.
LockGuide lockGuide(String maker) {
  const button = 'Turn on the lock screen button above. It needs no widget support from the phone.';
  switch (maker.toLowerCase()) {
    case 'google':
      return (
        name: 'Google Pixel',
        steps: [
          'With Android 16 or newer, search your phone\'s settings for "Widgets on lock screen" and turn it on.',
          'Swipe left on the lock screen, hold the page and add a Whalespend widget.',
        ],
        asks: false,
      );
    case 'samsung':
      return (
        name: 'Samsung Galaxy',
        steps: [
          'For real widgets, install Good Lock from the Galaxy Store, then its LockStar part. Hold the lock screen, tap '
              'LockStar and choose App Widgets.',
          'For a corner, turn on the Add expense icon above. Hold the lock screen, tap a shortcut in a bottom corner and '
              'pick Add expense.',
          'For the side button, turn on the same icon, then open Settings, Advanced features, Side button, Double press.',
        ],
        asks: false,
      );
    case 'xiaomi' || 'redmi' || 'poco':
      return (
        name: 'Xiaomi, Redmi and POCO',
        steps: [
          button,
          'Where your phone lets you change the lock screen shortcuts, turn on the Add expense icon above and pick it there.',
        ],
        asks: true,
      );
    case 'oppo' || 'oneplus' || 'realme':
      return (
        name: 'OPPO, OnePlus and realme',
        steps: ['The lock screen only takes the phone\'s own widgets.', button],
        asks: true,
      );
    case 'vivo' || 'iqoo':
      return (
        name: 'vivo and iQOO',
        steps: ['The lock screen only takes the phone\'s own widgets.', button],
        asks: true,
      );
    default:
      return (
        name: 'your phone',
        steps: [button, 'If its lock screen takes widgets, Whalespend is in that list too.'],
        asks: false,
      );
  }
}

/// Every way to add from the home and lock screen of an Android phone.
class WidgetsScreen extends ConsumerStatefulWidget {
  const WidgetsScreen({super.key});

  @override
  ConsumerState<WidgetsScreen> createState() => _WidgetsScreenState();
}

class _WidgetsScreenState extends ConsumerState<WidgetsScreen> with WidgetsBindingObserver {
  ({bool button, bool icon, String brand})? _lock;
  Set<String> _placed = const {};
  final _pictures = <String, Uint8List>{};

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

  // Back from the phone's own question, a widget may have been added.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _lock != null) _reload();
  }

  Future<void> _load() async {
    final lock = await QuickEntry.lockScreen();
    for (final (id, _, _) in _widgets) {
      _pictures[id] = await QuickEntry.widgetPicture(id);
    }
    final placed = await QuickEntry.placedWidgets();
    if (!mounted) return;
    setState(() {
      _lock = lock;
      _placed = placed;
    });
  }

  Future<void> _reload() async {
    final lock = await QuickEntry.lockScreen();
    final placed = await QuickEntry.placedWidgets();
    if (!mounted) return;
    setState(() {
      _lock = lock;
      _placed = placed;
    });
  }

  Future<void> _add(String id) async {
    if (await HomeWidget.isRequestPinWidgetSupported() ?? false) {
      await HomeWidget.requestPinWidget(qualifiedAndroidName: QuickEntry.androidClass(id));
    } else {
      toast('Long-press your home screen, choose Widgets and find Whalespend.');
    }
  }

  Future<void> _setButton(bool on) async {
    if (on && !await Reminders.requestPermission()) {
      toast('Allow notifications for Whalespend first. The button is a silent one.');
      return;
    }
    await QuickEntry.setLockButton(on);
    await _reload();
  }

  Future<void> _setIcon(bool on) async {
    await QuickEntry.setLockIcon(on);
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final lock = _lock;
    final muted = context.text.bodyMedium?.copyWith(color: context.scheme.onSurfaceVariant);
    Widget title(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(8, 22, 8, 8),
      child: Text(text, style: context.text.titleSmall?.copyWith(color: context.scheme.onSurfaceVariant)),
    );
    if (lock == null) return Scaffold(appBar: AppBar(title: const Text('Widgets and lock screen')));
    final guide = lockGuide(lock.brand);
    return Scaffold(
      appBar: AppBar(title: const Text('Widgets and lock screen')),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          children: [
            title('Lock screen'),
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: [
                  SwitchListTile(
                    secondary: const Icon(Icons.lock_clock_rounded),
                    title: const Text('Lock screen button'),
                    subtitle: const Text(
                      'A silent notification that stays. Tap it to add, on any phone. Open it up to scan a receipt.',
                    ),
                    value: lock.button,
                    onChanged: _setButton,
                  ),
                  SwitchListTile(
                    secondary: const Icon(Icons.add_circle_rounded),
                    title: const Text('Add expense icon'),
                    subtitle: const Text(
                      'A second app icon that opens the number pad. Pick it for a lock screen corner or the side key.',
                    ),
                    value: lock.icon,
                    onChanged: _setIcon,
                  ),
                  ListTile(
                    leading: const Icon(Icons.swipe_down_rounded),
                    title: const Text('Quick settings button'),
                    subtitle: const Text('Swipe down from any screen, even the lock screen, and tap Add expense.'),
                    trailing: const Icon(Icons.add_rounded),
                    onTap: () async {
                      if (!await QuickEntry.requestTile()) {
                        toast('Swipe down twice from the top, tap the pencil and drag Add expense into place.');
                      }
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('On ${guide.name}', style: context.text.titleMedium),
                  for (final step in guide.steps)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(step, style: muted),
                    ),
                  if (guide.asks) ...[
                    const SizedBox(height: 8),
                    Text(
                      'If a tap asks you to unlock first, look for "Show on Lock screen" or a similar permission.',
                      style: muted,
                    ),
                    const SizedBox(height: 6),
                    TextButton(onPressed: QuickEntry.openLockPermissions, child: const Text('Open permissions')),
                  ],
                ],
              ),
            ),
            title('Home screen'),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
              child: Text(
                'To change the size of a widget, hold it on your home screen and drag its edges.',
                style: muted,
              ),
            ),
            for (final (id, name, what) in _widgets)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Panel(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: double.infinity,
                        height: id.contains('Button') ? 100 : 190,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF7A9BB5),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Image.memory(_pictures[id]!, excludeFromSemantics: true),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(name, style: context.text.titleMedium),
                                Text(what, style: muted),
                                if (_placed.contains(id))
                                  Text(
                                    'On your home screen',
                                    style: context.text.bodyMedium?.copyWith(color: context.colors.income),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          FilledButton(onPressed: () => _add(id), child: const Text('Add')),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
