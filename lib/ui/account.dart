import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/dates.dart';
import '../data/db.dart';
import '../services/app_lock.dart';
import '../services/demo_data.dart';
import '../services/problem_reports.dart';
import '../services/quick_entry.dart';
import '../services/reminders.dart';
import '../services/sync/drive.dart';
import '../services/sync/google_auth.dart';
import '../services/sync/sync.dart';
import '../state/actions.dart';
import '../state/providers.dart';
import 'app_keys.dart';
import 'nav.dart';
import 'settings/widgets_screen.dart';
import 'theme.dart';
import 'widgets/adaptive.dart';
import 'widgets/common.dart';

const _failed = 'Logging in did not work. Please try again.';

void _explain(Object error, StackTrace stack) {
  debugPrint('Could not log in: $error');
  problemReports.report(error, stack, 'account.login');
  toast(
    error is OtherAccount
        ? 'This device is logged in as ${error.expected}. Choose that account, or log out first.'
        : _failed,
  );
}

/// Continues the sync when the app opens, or finishes a login that left the
/// page for Google.
Future<void> resumeSync(ProviderContainer app) async {
  final sync = app.read(syncProvider.notifier);
  final back = GoogleAuth.takeReturn();
  if (back == null) return sync.start();
  // The page has to be there before a message can show on it.
  await WidgetsBinding.instance.endOfFrame;
  if (!back) {
    await sync.start();
    return toast(_failed);
  }
  try {
    await sync.finishSignIn();
  } catch (e, stack) {
    _explain(e, stack);
    await sync.start();
  }
}

/// Asks for the Google account and brings in what is saved there. Entries made
/// on this device without an account are added to it.
Future<void> logIn(BuildContext context, WidgetRef ref) async {
  final sync = ref.read(syncProvider.notifier);
  if (!ref.read(syncProvider).isOn) {
    final sample = await ref.read(dbProvider).get(Stores.kv, DemoData.marker) != null;
    if (!context.mounted) return;
    final hasEntries = ref.read(transactionsProvider).isNotEmpty || ref.read(friendsProvider).isNotEmpty;
    if (sample || hasEntries) {
      final ok = await confirm(
        context,
        title: sample ? 'Clear the sample data?' : 'Add these entries to your account?',
        message: sample
            ? 'Logging in starts with your own data. The sample data, and anything you added to it, is removed.'
            : 'What is on this device now is added to the Google account you choose, next to what is already there.',
        confirmLabel: 'Continue',
        destructive: false,
      );
      if (!ok) return;
    }
  }
  try {
    await sync.signIn();
  } catch (e, stack) {
    _explain(e, stack);
  }
}

/// Saves what is new to the account, then removes everything from this device.
Future<void> logOut(BuildContext context) async {
  final app = ProviderScope.containerOf(context, listen: false);
  final sync = app.read(syncProvider.notifier);
  await QuickEntry.takeEntries(app.read(actionsProvider).importWidgetEntries);
  await sync.sync().timeout(const Duration(seconds: 20), onTimeout: () {});
  if (sync.hasUnsaved) {
    if (!context.mounted) return;
    final ok = await confirm(
      context,
      title: 'Not everything is saved yet',
      message:
          'Some changes on this device have not reached your Google account. '
          'If you log out now, they are lost. Check your connection and try again to keep them.',
      confirmLabel: 'Log out anyway',
    );
    if (!ok) return;
  }
  final locked = app.read(settingsProvider).lockEnabled;
  try {
    await sync.logOut();
  } on DriveUnavailable {
    return toast('Connect to the internet to log out.');
  }
  rootNavigatorKey.currentState?.popUntil((r) => r.isFirst);
  app.read(tabProvider.notifier).go(AppTab.home);
  await QuickEntry.clearWidgets();
  await Reminders.clear();
  if (locked) await AppLock.apply();
  toast('Logged out');
}

/// Turns the app lock on or off, after asking for the fingerprint, face or
/// screen lock.
Future<void> setAppLock(BuildContext context, WidgetRef ref, bool on) async {
  final note = AppLock.turnOnNote;
  if (on && note != null) {
    final go = await confirm(
      context,
      title: 'Turn on the app lock?',
      message: note,
      confirmLabel: 'Turn on',
      destructive: false,
    );
    if (!go) return;
  }
  // Turning it off asks too, or anyone handed the open app could do it.
  if (!await (on ? AppLock.turnOn() : AppLock.unlock(reason: 'Confirm to turn off the app lock'))) {
    return toast('The app lock was not turned ${on ? 'on' : 'off'}.');
  }
  await ref
      .read(settingsProvider.notifier)
      .change((s) => s.copyWith(lockEnabled: on, dismissed: {...s.dismissed, _Hint.lock.name}.toList()));
  await Reminders.sync(ref.read(settingsProvider), ref.read(recurringProvider));
  await AppLock.apply();
}

/// The rows in Settings that say who is logged in, and let them log out.
class AccountTiles extends ConsumerStatefulWidget {
  const AccountTiles({super.key});

  @override
  ConsumerState<AccountTiles> createState() => _AccountTilesState();
}

class _AccountTilesState extends ConsumerState<AccountTiles> {
  bool _leaving = false;

  Future<void> _logOut() async {
    final ok = await confirm(
      context,
      title: 'Log out?',
      message:
          'Your entries are removed from this device and stay safe in your Google account. '
          'Log in again to see them.',
      confirmLabel: 'Log out',
      destructive: false,
    );
    if (!ok || !mounted) return;
    setState(() => _leaving = true);
    try {
      await logOut(context);
    } finally {
      if (mounted) setState(() => _leaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(syncProvider);
    if (!s.isOn) {
      return ListTile(
        leading: const GoogleLogo(),
        title: Text(s.loggingIn ? 'Logging in…' : 'Continue with Google'),
        subtitle: const Text('Log in to see your entries on your phone and the web. Now they are only on this device.'),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: s.loggingIn ? null : () => logIn(context, ref),
      );
    }
    final last = s.lastSync;
    final (text, problem) = switch (s.status) {
      SyncStatus.off || SyncStatus.working => ('Saving…', false),
      SyncStatus.upToDate => ('Everything is saved to your Google account', false),
      SyncStatus.offline => (
        'Waiting for a connection. ${last == null ? 'Nothing is saved yet.' : 'Last saved ${relativeDays(last)}.'}',
        false,
      ),
      SyncStatus.signIn => ('Tap to log in again.', true),
      SyncStatus.updateNeeded => ('Update the app to keep saving. Another device has a newer version.', true),
      SyncStatus.failed => ('Something went wrong. It will be tried again.', true),
    };
    return Column(
      children: [
        ListTile(
          leading: Icon(problem ? Icons.sync_problem_rounded : Icons.cloud_done_rounded),
          title: Text(s.email),
          subtitle: Text(text, style: problem ? TextStyle(color: context.scheme.error) : null),
          trailing: Icon(problem ? Icons.chevron_right_rounded : Icons.sync_rounded),
          onTap: _leaving
              ? null
              : () => s.status == SyncStatus.signIn ? logIn(context, ref) : ref.read(syncProvider.notifier).sync(),
        ),
        ListTile(
          leading: const Icon(Icons.logout_rounded),
          title: Text(_leaving ? 'Logging out…' : 'Log out'),
          onTap: _leaving ? null : _logOut,
        ),
      ],
    );
  }
}

class GoogleLogo extends StatelessWidget {
  const GoogleLogo({super.key});

  @override
  Widget build(BuildContext context) =>
      Image.asset('assets/google.png', width: 22, height: 22, excludeFromSemantics: true);
}

final _lockAvailable = FutureProvider.autoDispose((ref) => AppLock.available());

/// Whether widgets are worth a word: a few entries were made, and none is on the home screen.
final _widgetsMissing = FutureProvider.autoDispose((ref) async {
  // One may be added or removed while the app is away.
  ref.onDispose(AppLifecycleListener(onResume: ref.invalidateSelf).dispose);
  if (!QuickEntry.hasLockScreen || ref.watch(transactionsProvider.select((all) => all.length < 3))) return false;
  return (await QuickEntry.placedWidgets()).isEmpty;
});

enum _Hint { logInAgain, reports, logIn, lock, widget }

/// At most one question or suggestion about the account, problem reports or widgets at the top of Home. Takes no space
/// when there is nothing to do.
class AccountHint extends ConsumerWidget {
  const AccountHint({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(syncProvider);
    final (dismissed, locked) = ref.watch(settingsProvider.select((s) => (s.dismissed, s.lockEnabled)));
    bool open(_Hint h) => !dismissed.contains(h.name);
    final hint = switch (account) {
      SyncState(status: SyncStatus.signIn) when Sync.available => _Hint.logInAgain,
      _ when problemReports.available && ref.watch(reportsChoiceProvider) == null => _Hint.reports,
      SyncState(isOn: false) when Sync.available && open(_Hint.logIn) => _Hint.logIn,
      SyncState(isOn: true) when !locked && open(_Hint.lock) && (ref.watch(_lockAvailable).value ?? false) =>
        _Hint.lock,
      _ when open(_Hint.widget) && (ref.watch(_widgetsMissing).value ?? false) => _Hint.widget,
      _ => null,
    };
    if (hint == null) return const SizedBox.shrink();

    final (icon, title, text, action) = switch (hint) {
      _Hint.logInAgain => (
        Icons.sync_problem_rounded,
        'Log in again',
        'Google needs to know it is still you. Until then, new entries stay on this device.',
        'Continue with Google',
      ),
      _Hint.reports => (
        Icons.healing_rounded,
        'Help fix problems?',
        'Whalespend can send a report when something goes wrong. It says what failed and on which kind of device, '
            'never your entries, photos, bank notifications or account. You can change this in Settings.',
        'Send reports',
      ),
      _Hint.logIn => (
        Icons.account_circle_rounded,
        'Log in to your account',
        'See the same entries on your phone and the web, and keep them if you lose this device.',
        'Continue with Google',
      ),
      _Hint.lock => (
        Icons.fingerprint_rounded,
        'Keep it private',
        'Ask for your fingerprint, face or screen lock whenever Whalespend opens.',
        'Turn on',
      ),
      _Hint.widget => (
        Icons.widgets_rounded,
        'Add from your home screen',
        'With a widget, a purchase takes one or two taps and the app stays closed.',
        'Choose a widget',
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon),
                const SizedBox(width: 12),
                Expanded(child: Text(title, style: context.text.titleMedium)),
              ],
            ),
            const SizedBox(height: 6),
            Text(text, style: context.text.bodyMedium?.copyWith(color: context.scheme.onSurfaceVariant)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  onPressed: account.loggingIn
                      ? null
                      : () => switch (hint) {
                          _Hint.reports => ref.read(reportsChoiceProvider.notifier).choose(true),
                          _Hint.lock => setAppLock(context, ref, true),
                          _Hint.widget => openPage<void>(
                            context,
                            const WidgetsScreen(),
                          ).then((_) => ref.invalidate(_widgetsMissing)),
                          _ => logIn(context, ref),
                        },
                  child: Text(account.loggingIn ? 'Logging in…' : action),
                ),
                if (hint != _Hint.logInAgain)
                  TextButton(
                    onPressed: () => hint == _Hint.reports
                        ? ref.read(reportsChoiceProvider.notifier).choose(false)
                        : ref
                              .read(settingsProvider.notifier)
                              .change((s) => s.copyWith(dismissed: [...s.dismissed, hint.name])),
                    child: Text(hint == _Hint.reports ? 'No thanks' : 'Not now'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
