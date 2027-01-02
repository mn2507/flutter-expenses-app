import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/catalog.dart';
import '../../core/currencies.dart';
import '../../core/dates.dart';
import '../../data/models.dart';
import '../../services/app_lock.dart';
import '../../services/backup.dart';
import '../../services/demo_data.dart';
import '../../services/problem_reports.dart';
import '../../services/reminders.dart';
import '../../services/quick_entry.dart';
import '../../services/sync/sync.dart';
import '../../state/providers.dart';
import '../account.dart';
import '../app_keys.dart';
import '../more/categories.dart';
import '../split/person_form.dart';
import '../theme.dart';
import '../widgets/adaptive.dart';
import '../widgets/common.dart';
import '../widgets/files.dart';
import '../widgets/password_dialog.dart';
import '../widgets/pickers.dart';
import 'alerts_screen.dart';
import 'private_screens_page.dart';
import 'rates_screen.dart';
import 'widgets_screen.dart';

/// The same as in pubspec.yaml, which a test checks.
const appVersion = '1.15.0';

/// Settings: the few that people look for first. The rest are one tap away,
/// on the same screen opened with [more].
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key, this.more = false});

  final bool more;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _lockAvailable = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    AppLock.available().then((v) {
      if (mounted) setState(() => _lockAvailable = v);
    });
  }

  Future<void> _change(AppSettings Function(AppSettings) edit) => ref.read(settingsProvider.notifier).change(edit);

  Future<void> _syncReminders() => Reminders.sync(ref.read(settingsProvider), ref.read(recurringProvider));

  /// Runs [work] with a progress bar and turns failures into a message.
  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } on FormatException catch (e) {
      toast(e.message);
    } catch (e, stack) {
      problemReports.report(e, stack, 'settings.data');
      toast('Something went wrong: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _stamp => DateFormat('yyyy-MM-dd').format(DateTime.now());

  Future<void> _backup() async {
    final password = await askBackupPassword(context, newBackup: true);
    if (password == null) return;
    await _run(() async {
      final bytes = await ref.read(backupProvider).exportJson(password: password);
      final saved = await saveBytes('whalespend-backup-$_stamp.json', 'application/json', bytes);
      if (!saved) return;
      await _change((s) => s.copyWith(lastBackupAt: DateTime.now()));
      toast('Backup saved');
    });
  }

  Future<void> _restore() async {
    final ok = await confirm(
      context,
      title: 'Restore a backup?',
      message: 'Everything in the app now is replaced by the content of the backup file.',
      confirmLabel: 'Choose file',
      destructive: false,
    );
    if (!ok) return;
    await _run(() async {
      final bytes = await pickFileBytes(['json']);
      if (bytes == null) return;
      var password = '';
      if (Backup.isProtected(bytes)) {
        if (!mounted) return;
        final typed = await askBackupPassword(context, newBackup: false);
        if (typed == null) return;
        password = typed;
      }
      await ref.read(backupProvider).restoreJson(bytes, password: password);
      await _syncReminders();
      toast('Backup restored');
    });
  }

  Future<void> _exportCsv() => _run(() async {
    final txns = ref.read(sortedTxnsProvider);
    if (txns.isEmpty) {
      toast('There is nothing to export yet.');
      return;
    }
    await shareBytes('transactions-$_stamp.csv', 'text/csv', ref.read(backupProvider).transactionsCsv(txns));
  });

  Future<void> _importCsv() async {
    final account = await pickAccount(context, ref, title: 'Import into which account?');
    if (account == null) return;
    await _run(() async {
      final bytes = await pickFileBytes(['csv', 'txt']);
      if (bytes == null) return;
      final result = await ref
          .read(backupProvider)
          .importTransactionsCsv(utf8.decode(bytes, allowMalformed: true), accountId: account.id);
      toast(
        'Imported ${result.imported} transactions'
        '${result.skipped > 0 ? ', skipped ${result.skipped} rows' : ''}'
        '${result.createdCategories > 0 ? ', added ${result.createdCategories} categories' : ''}.',
      );
    });
  }

  Future<void> _erase() async {
    final ok = await confirm(
      context,
      title: 'Erase everything?',
      message:
          'All accounts, transactions, budgets, friends and bills are deleted from '
          '${ref.read(syncProvider).isOn ? 'this device, your other synced devices and your Google Drive' : 'this device'}. '
          'This cannot be undone. Save a backup first if you might want them back.',
      confirmLabel: 'Erase everything',
    );
    if (!ok) return;
    await _run(() async {
      await ref.read(backupProvider).eraseAll();
      await Reminders.clear();
      await _syncReminders();
      toast('Everything was erased');
    });
  }

  Future<void> _toggleReminder(bool on) async {
    if (on && !await Reminders.requestPermission()) {
      toast('Allow notifications for this app in system settings first.');
      return;
    }
    await _change((s) => s.copyWith(dailyReminder: on));
    await _syncReminders();
  }

  Future<void> _pickReminderTime(AppSettings s) async {
    final t = await showTimePicker(
      context: context,
      useRootNavigator: true,
      initialTime: TimeOfDay(hour: s.reminderHour, minute: s.reminderMinute),
      builder: fitShort,
    );
    if (t == null) return;
    await _change((x) => x.copyWith(reminderHour: t.hour, reminderMinute: t.minute));
    await _syncReminders();
  }

  Future<void> _pickBaseCurrency(AppSettings s) async {
    final c = await pickCurrency(context, ref, selected: s.baseCurrency);
    if (c == null || c == s.baseCurrency) return;
    await _change((x) => x.copyWith(baseCurrency: c));
    toast('Totals and reports now show in $c. Amounts already recorded keep their own currency.');
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);
    final me = ref.watch(meProvider);
    final accounts = ref.watch(accountMapProvider);
    final rates = ref.watch(ratesProvider);
    final isEmpty = ref.watch(transactionsProvider).isEmpty && ref.watch(accountsProvider).isEmpty;
    final base = currencyOf(s.baseCurrency);
    final muted = context.scheme.onSurfaceVariant;
    const weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

    // One card of related settings, with a quiet title above it.
    List<Widget> group(String? title, List<Widget> rows) => [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 22, 8, 8),
        child: title == null ? null : Text(title, style: context.text.titleSmall?.copyWith(color: muted)),
      ),
      Panel(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(children: rows),
      ),
    ];

    final main = [
      Panel(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: ListTile(
          leading: PersonAvatar(me, size: 48),
          title: Text(me.name == 'You' ? 'Add your name' : me.name),
          subtitle: const Text('How you appear to friends'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => openPersonForm(context, existing: me),
        ),
      ),
      if (Sync.available) ...group('Account', [const AccountTiles()]),
      ...group('Look', [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: SlideTabs<AppThemeMode>(
            values: const {AppThemeMode.system: 'Automatic', AppThemeMode.light: 'Light', AppThemeMode.dark: 'Dark'},
            selected: s.themeMode,
            onChanged: (v) => _change((x) => x.copyWith(themeMode: v)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
          // All in one row, each with the whole of its share to tap.
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Row(
              children: [
                for (final e in themeSeeds.entries)
                  Expanded(
                    child: Tooltip(
                      message: e.key,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _change((x) => x.copyWith(seedColor: argb(e.value), useDynamicColor: false)),
                        child: SizedBox(
                          height: 48,
                          child: Center(
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: e.value,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: !s.useDynamicColor && s.seedColor == argb(e.value)
                                      ? context.scheme.onSurface
                                      : Colors.transparent,
                                  width: 3,
                                ),
                              ),
                              child: !s.useDynamicColor && s.seedColor == argb(e.value)
                                  ? Icon(Icons.check_rounded, color: inkOn(e.value), size: 18)
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ]),
      ...group('Everyday', [
        ListTile(
          leading: const Icon(Icons.payments_rounded),
          title: const Text('Main currency'),
          subtitle: Text('${base.flag}  ${base.code} · ${base.name}'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _pickBaseCurrency(s),
        ),
        ListTile(
          leading: const Icon(Icons.category_rounded),
          title: const Text('Categories'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => openPage<void>(context, const CategoriesScreen()),
        ),
        if (Reminders.supported) ...[
          SwitchListTile(
            secondary: const Icon(Icons.notifications_active_rounded),
            title: const Text('Daily reminder'),
            subtitle: const Text('A nudge to record the day\'s spending.'),
            value: s.dailyReminder,
            onChanged: _toggleReminder,
          ),
          if (s.dailyReminder)
            ListTile(
              leading: const Icon(Icons.schedule_rounded),
              title: const Text('Remind me at'),
              trailing: Text(
                TimeOfDay(hour: s.reminderHour, minute: s.reminderMinute).format(context),
                style: context.text.titleSmall,
              ),
              onTap: () => _pickReminderTime(s),
            ),
        ],
        SwitchListTile(
          secondary: const Icon(Icons.visibility_off_rounded),
          title: const Text('Hide amounts'),
          subtitle: const Text('Shows dots instead of numbers, handy in public.'),
          value: s.hideAmounts,
          onChanged: (v) => _change((x) => x.copyWith(hideAmounts: v)),
        ),
        if (_lockAvailable)
          SwitchListTile(
            secondary: const Icon(Icons.fingerprint_rounded),
            title: const Text('App lock'),
            subtitle: const Text(
              'Ask for your fingerprint, face or screen lock to open the app. Widgets and reminders then hide amounts and names.',
            ),
            value: s.lockEnabled,
            onChanged: (v) => setAppLock(context, ref, v),
          ),
        if (AppLock.blocksScreenshots)
          ListTile(
            leading: const Icon(Icons.screenshot_rounded),
            title: const Text('Private screens'),
            subtitle: const Text('Choose what can\'t be in screenshots.'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => openPage<void>(context, const PrivateScreensPage()),
          ),
      ]),
      if (QuickEntry.supported)
        ...group('Add without opening the app', [
          if (QuickEntry.hasLockScreen)
            ListTile(
              leading: const Icon(Icons.widgets_rounded),
              title: const Text('Widgets and lock screen'),
              subtitle: const Text('Add from your home screen, or without unlocking your phone.'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => openPage<void>(context, const WidgetsScreen()),
            ),
          if (QuickEntry.hasAlerts)
            ListTile(
              leading: const Icon(Icons.notifications_rounded),
              title: const Text('Add from bank notifications'),
              subtitle: const Text('Offers to add a payment when your bank or e-wallet tells you about it.'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => openPage<void>(context, const AlertsScreen()),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              defaultTargetPlatform == TargetPlatform.android
                  ? 'You can also long-press the app icon for shortcuts.'
                  : 'Long-press your Home Screen or Lock Screen, tap Edit, and add Whalespend. '
                        'You can also long-press the app icon for shortcuts.',
              style: context.text.bodySmall?.copyWith(color: muted),
            ),
          ),
        ]),
      ...group('Keep it safe', [
        if (!ref.read(dbProvider).isProtected)
          ListTile(
            leading: Icon(Icons.gpp_maybe_rounded, color: context.scheme.error),
            title: const Text('Entries are not encrypted'),
            subtitle: const Text('This phone could not keep a key for it. Only the phone\'s own lock protects them.'),
          ),
        ListTile(
          leading: const Icon(Icons.cloud_download_rounded),
          title: const Text('Save a backup'),
          subtitle: Text(
            s.lastBackupAt == null
                ? 'One file with everything, including receipt photos.'
                : 'Last saved ${relativeDays(s.lastBackupAt!)}',
          ),
          onTap: _backup,
        ),
        ListTile(
          leading: const Icon(Icons.settings_backup_restore_rounded),
          title: const Text('Restore a backup'),
          onTap: _restore,
        ),
      ]),
      ...group(null, [
        ListTile(
          leading: const Icon(Icons.tune_rounded),
          title: const Text('More settings'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => openPage<void>(context, const SettingsScreen(more: true)),
        ),
      ]),
    ];

    final more = [
      ...group('Adding', [
        SwitchListTile(
          secondary: const Icon(Icons.bolt_rounded),
          title: const Text('Save when I pick a category'),
          subtitle: const Text(
            'Type the amount, tap a category, done. Clearly read receipts save by themselves too. '
            'Turn off to always press Save.',
          ),
          value: s.quickSave,
          onChanged: (v) => _change((x) => x.copyWith(quickSave: v)),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.calculate_rounded),
          title: const Text('Calculator keys'),
          subtitle: const Text('Add, subtract, multiply and divide on the number pad.'),
          value: s.calculatorKeys,
          onChanged: (v) => _change((x) => x.copyWith(calculatorKeys: v)),
        ),
        ListTile(
          leading: const Icon(Icons.account_balance_wallet_rounded),
          title: const Text('Default account'),
          subtitle: Text(accounts[s.defaultAccountId]?.name ?? 'The first account'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () async {
            final a = await pickAccount(context, ref, selected: s.defaultAccountId, title: 'Default account');
            if (a != null) await _change((x) => x.copyWith(defaultAccountId: a.id));
          },
        ),
        SwitchListTile(
          secondary: const Icon(Icons.vibration_rounded),
          title: const Text('Vibrate on taps'),
          value: s.haptics,
          onChanged: (v) => _change((x) => x.copyWith(haptics: v)),
        ),
      ]),
      ...group('Money and dates', [
        ListTile(
          leading: const Icon(Icons.currency_exchange_rounded),
          title: const Text('Exchange rates'),
          subtitle: Text(rates.isLive ? 'Updated ${relativeDays(rates.fetchedAt!)}' : 'Not downloaded yet'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => openPage<void>(context, const RatesScreen()),
        ),
        ListTile(
          leading: const Icon(Icons.view_week_rounded),
          title: const Text('Week starts on'),
          trailing: DropdownButton<int>(
            value: s.firstDayOfWeek,
            underline: const SizedBox.shrink(),
            items: [
              for (final d in const [1, 6, 7]) DropdownMenuItem(value: d, child: Text(weekdays[d - 1])),
            ],
            onChanged: (v) => _change((x) => x.copyWith(firstDayOfWeek: v)),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.calendar_month_rounded),
          title: const Text('Month starts on day'),
          subtitle: const Text('Set this to your payday to budget from pay to pay.'),
          trailing: DropdownButton<int>(
            value: s.monthStartDay,
            underline: const SizedBox.shrink(),
            menuMaxHeight: 320,
            items: [for (var d = 1; d <= 28; d++) DropdownMenuItem(value: d, child: Text('$d'))],
            onChanged: (v) => _change((x) => x.copyWith(monthStartDay: v)),
          ),
        ),
      ]),
      ...group('Look', [
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
          SwitchListTile(
            secondary: const Icon(Icons.wallpaper_rounded),
            title: const Text('Match my wallpaper'),
            subtitle: const Text('Uses your phone\'s colors on Android 12 and newer.'),
            value: s.useDynamicColor,
            onChanged: (v) => _change((x) => x.copyWith(useDynamicColor: v)),
          ),
        SwitchListTile(
          secondary: const Icon(Icons.contrast_rounded),
          title: const Text('True black in dark mode'),
          subtitle: const Text('Saves battery on OLED screens.'),
          value: s.amoled,
          onChanged: (v) => _change((x) => x.copyWith(amoled: v)),
        ),
      ]),
      ...group('Your data', [
        ListTile(
          leading: const Icon(Icons.table_view_rounded),
          title: const Text('Export to a spreadsheet'),
          subtitle: const Text('A CSV file for Excel, Numbers or Google Sheets.'),
          onTap: _exportCsv,
        ),
        ListTile(
          leading: const Icon(Icons.upload_file_rounded),
          title: const Text('Import from a spreadsheet'),
          subtitle: const Text('A CSV file with Date and Amount columns.'),
          onTap: _importCsv,
        ),
        if (problemReports.available)
          SwitchListTile(
            secondary: const Icon(Icons.healing_rounded),
            title: const Text('Send problem reports'),
            subtitle: const Text('Helps fix crashes and errors. Your entries are never part of it.'),
            value: ref.watch(reportsChoiceProvider) ?? false,
            onChanged: ref.read(reportsChoiceProvider.notifier).choose,
          ),
        if (isEmpty)
          ListTile(
            leading: const Icon(Icons.auto_awesome_rounded),
            title: const Text('Load sample data'),
            subtitle: const Text('Three months of made-up activity to explore the app with.'),
            onTap: () => _run(() async {
              await ref.read(demoDataProvider).load();
              toast('Sample data loaded');
            }),
          ),
        ListTile(
          leading: Icon(Icons.delete_forever_rounded, color: context.scheme.error),
          title: Text('Erase everything', style: TextStyle(color: context.scheme.error)),
          onTap: _erase,
        ),
      ]),
      ...group('About', [
        ListTile(
          leading: const Icon(Icons.info_outline_rounded),
          title: const Text('Whalespend'),
          subtitle: Text(
            'Version $appVersion. Your entries stay on this device'
            '${ref.watch(syncProvider).isOn ? ' and in your own Google Drive' : ''}.',
          ),
          onTap: () => showLicensePage(
            context: context,
            applicationName: 'Whalespend',
            applicationVersion: appVersion,
            useRootNavigator: true,
          ),
        ),
        if (Sync.available)
          ListTile(
            leading: const Icon(Icons.policy_outlined),
            title: const Text('Privacy policy'),
            onTap: () => launchUrl(Uri.parse('https://whalespend.mutwo.dev/privacy')),
          ),
      ]),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.more ? 'More settings' : 'Settings'),
        bottom: _busy
            ? const PreferredSize(preferredSize: Size.fromHeight(3), child: LinearProgressIndicator(minHeight: 3))
            : null,
      ),
      body: ContentWidth(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 40), children: widget.more ? more : main),
      ),
    );
  }
}
