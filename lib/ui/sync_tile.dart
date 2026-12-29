import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/dates.dart';
import '../data/db.dart';
import '../services/demo_data.dart';
import '../services/sync/drive.dart';
import '../services/sync/google_auth.dart';
import '../services/sync/sync.dart';
import '../state/providers.dart';
import 'app_keys.dart';
import 'theme.dart';
import 'widgets/adaptive.dart';
import 'widgets/common.dart';

const _failed = 'Google sign-in did not work. Please try again.';

void _explain(Object error) {
  debugPrint('Could not sign in: $error');
  toast(
    error is OtherAccount
        ? 'This device syncs with ${error.expected}. Sign in with that account, or sign out first.'
        : _failed,
  );
}

/// Continues the sync when the app opens, or finishes a sign-in that left the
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
  } catch (e) {
    _explain(e);
    await sync.start();
  }
}

Future<void> signInWithGoogle(WidgetRef ref) async {
  try {
    await ref.read(syncProvider.notifier).signIn();
  } catch (e) {
    _explain(e);
  }
}

/// The row in Settings that turns the sync on and tells how it is doing.
class SyncTile extends ConsumerWidget {
  const SyncTile({super.key});

  Future<void> _turnOn(BuildContext context, WidgetRef ref) async {
    if (await ref.read(dbProvider).get(Stores.kv, DemoData.marker) != null) {
      if (!context.mounted) return;
      final ok = await confirm(
        context,
        title: 'Clear the sample data?',
        message: 'Signing in starts with your own data. The sample data, and anything you added to it, is removed.',
        confirmLabel: 'Continue',
        destructive: false,
      );
      if (!ok) return;
    }
    await signInWithGoogle(ref);
  }

  Future<void> _manage(BuildContext context, WidgetRef ref) async {
    final sync = ref.read(syncProvider.notifier);
    Widget option(BuildContext context, IconData icon, String title, String subtitle, Future<void> Function() onTap) =>
        ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(subtitle),
          onTap: () {
            Navigator.pop(context);
            onTap();
          },
        );

    Future<void> signOut({required bool erase}) async {
      try {
        await sync.disconnect(erase: erase);
        if (erase) rootNavigatorKey.currentState?.popUntil((r) => r.isFirst);
        toast('Signed out');
      } on DriveUnavailable {
        toast('Connect to the internet to sign out.');
      }
    }

    await openSheet<void>(
      context,
      (context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            option(context, Icons.sync_rounded, 'Sync now', 'It also happens by itself.', sync.sync),
            option(
              context,
              Icons.logout_rounded,
              'Sign out',
              'Your entries stay on this device and in your Google Drive, but no longer sync.',
              () => signOut(erase: false),
            ),
            option(
              context,
              Icons.phonelink_erase_rounded,
              'Sign out and clear this device',
              'For a shared computer. Your entries stay in your Google Drive. '
                  'Anything not synced yet is lost.',
              () => signOut(erase: true),
            ),
          ],
        ),
      ),
      scrollable: false,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(syncProvider);
    if (!s.isOn) {
      return ListTile(
        leading: const Icon(Icons.cloud_sync_rounded),
        title: const Text('Sync with Google Drive'),
        subtitle: const Text('The same on your phone and the web, kept in your own Google Drive.'),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => _turnOn(context, ref),
      );
    }
    final last = s.lastSync;
    final (text, problem) = switch (s.status) {
      SyncStatus.off || SyncStatus.working => ('Syncing…', false),
      SyncStatus.upToDate => ('Up to date', false),
      SyncStatus.offline => (
        'Waiting for a connection. ${last == null ? 'Nothing has synced yet.' : 'Last synced ${relativeDays(last)}.'}',
        false,
      ),
      SyncStatus.signIn => ('Tap to sign in to Google again.', true),
      SyncStatus.updateNeeded => ('Update the app to keep syncing. Another device has a newer version.', true),
      SyncStatus.failed => ('Something went wrong. It will be tried again.', true),
    };
    return ListTile(
      leading: Icon(problem ? Icons.sync_problem_rounded : Icons.cloud_done_rounded),
      title: const Text('Synced with Google Drive'),
      subtitle: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: '${s.email}\n'),
            TextSpan(
              text: text,
              style: problem ? TextStyle(color: context.scheme.error) : null,
            ),
          ],
        ),
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => s.status == SyncStatus.signIn ? signInWithGoogle(ref) : _manage(context, ref),
    );
  }
}
