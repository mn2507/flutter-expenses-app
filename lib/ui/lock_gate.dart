import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../services/app_lock.dart';
import '../state/providers.dart';
import 'theme.dart';
import 'widgets/private.dart';

/// Whether the app is locked right now, or out of view and maybe about to be.
/// Keyboard shortcuts and links must not do anything then.
bool get appLocked => _LockGateState._isLocked;

/// Called when [appLocked] is over.
VoidCallback? onAppUnlocked;

/// Whether being out of view for this long locks the app again. Whoever holds
/// the phone can set its clock back, and the stopwatch stands still while the
/// phone sleeps, so either one is enough.
@visibleForTesting
bool locksAfter({required Duration clock, required Duration stopwatch}) =>
    clock > _LockGateState._grace || clock.isNegative || stopwatch > _LockGateState._grace;

/// Covers the app until the user unlocks it, when the app lock is on. Locks
/// again after the app has been in the background for a while.
class LockGate extends ConsumerStatefulWidget {
  const LockGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<LockGate> createState() => _LockGateState();
}

class _LockGateState extends ConsumerState<LockGate> with WidgetsBindingObserver {
  static const _grace = Duration(seconds: 30);
  static bool _isLocked = false;

  late bool _locked = ref.read(settingsProvider).lockEnabled && !AppLock.unlockedAtStart;

  /// The app is out of view. Covered so that nothing shows in the list of
  /// recent apps, or for a moment on coming back before the lock appears.
  bool _covered = false;
  DateTime? _leftAt;
  final _gone = Stopwatch();
  bool _asking = false;
  bool _noScreenLock = false;

  @override
  void initState() {
    super.initState();
    _isLocked = _locked;
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual(
      settingsProvider.select((s) => s.lockEnabled),
      (_, on) => AppLock.hideInRecents(on),
      fireImmediately: true,
    );
    if (_locked) WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  @override
  void dispose() {
    _isLocked = false;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _set({bool? locked, bool? covered}) {
    if (!mounted) return;
    setState(() {
      _locked = locked ?? _locked;
      _covered = covered ?? _covered;
    });
    final was = _isLocked;
    _isLocked = _locked || _covered;
    if (was && !_isLocked) onAppUnlocked?.call();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden) ref.read(incomeShownProvider.notifier).set(false);
    if (!ref.read(settingsProvider).lockEnabled) {
      _leftAt = null;
      if (_covered) _set(covered: false);
      return;
    }
    switch (state) {
      case AppLifecycleState.inactive:
        // A browser reports this whenever another window is in front.
        if (!kIsWeb) _set(covered: true);
      case AppLifecycleState.hidden:
        // The screen lock can take the place of the app while it is asked for.
        if (!_asking && _leftAt == null) {
          _leftAt = DateTime.now();
          _gone
            ..reset()
            ..start();
        }
        _set(covered: true);
      case AppLifecycleState.resumed:
        final left = _leftAt;
        _leftAt = null;
        _gone.stop();
        final lock = left != null && locksAfter(clock: DateTime.now().difference(left), stopwatch: _gone.elapsed);
        _set(locked: _locked || lock, covered: false);
        if (lock) _unlock();
      case AppLifecycleState.paused || AppLifecycleState.detached:
        break;
    }
  }

  Future<void> _unlock() async {
    if (_asking) return;
    _asking = true;
    final ok = await AppLock.unlock();
    final noScreenLock = !ok && !await AppLock.available();
    _asking = false;
    if (!mounted) return;
    _noScreenLock = noScreenLock;
    _set(locked: !ok);
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      // The app stays mounted underneath so nothing is lost while locked.
      ExcludeSemantics(
        excluding: _locked,
        // A keyboard must not reach what is underneath either.
        child: ExcludeFocus(excluding: _locked, child: widget.child),
      ),
      if (_locked || _covered)
        Positioned.fill(
          child: Material(
            color: context.scheme.surface,
            child: DisplayFeatureSubScreen(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.lock_rounded, size: 56, color: context.scheme.primary),
                    if (_locked) ...[
                      const SizedBox(height: 16),
                      Text('Whalespend is locked', style: context.text.titleLarge),
                      if (_noScreenLock)
                        const Padding(
                          padding: EdgeInsets.fromLTRB(32, 8, 32, 0),
                          child: Text(
                            'This device no longer has a screen lock. Set one up in its settings to unlock the app.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      const SizedBox(height: 24),
                      FilledButton.icon(
                        onPressed: _unlock,
                        icon: const Icon(Icons.fingerprint_rounded),
                        label: const Text('Unlock'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
    ],
  );
}
