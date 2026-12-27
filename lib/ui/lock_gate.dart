import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../services/app_lock.dart';
import '../state/providers.dart';
import 'theme.dart';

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

  late bool _locked = ref.read(settingsProvider).lockEnabled;
  DateTime? _leftAt;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_locked) WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _leftAt = DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final left = _leftAt;
      _leftAt = null;
      if (left != null &&
          ref.read(settingsProvider).lockEnabled &&
          DateTime.now().difference(left) > _grace) {
        setState(() => _locked = true);
        _unlock();
      }
    }
  }

  Future<void> _unlock() async {
    if (_asking) return;
    _asking = true;
    final ok = await AppLock.unlock();
    _asking = false;
    if (ok && mounted) setState(() => _locked = false);
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      // The app stays mounted underneath so nothing is lost while locked.
      ExcludeSemantics(excluding: _locked, child: widget.child),
      if (_locked)
        Positioned.fill(
          child: Material(
            color: context.scheme.surface,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_rounded, size: 56, color: context.scheme.primary),
                  const SizedBox(height: 16),
                  Text('Expense Tracker is locked', style: context.text.titleLarge),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: _unlock,
                    icon: const Icon(Icons.fingerprint_rounded),
                    label: const Text('Unlock'),
                  ),
                ],
              ),
            ),
          ),
        ),
    ],
  );
}
