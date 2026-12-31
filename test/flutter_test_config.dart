import 'dart:async';

import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';

/// Every test also fails when something it opened was never let go of.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  LeakTesting.enable();
  LeakTesting.settings = LeakTesting.settings.withIgnored(
    classes: [
      // Made by flutter_animate. They go together with the animation they follow.
      'CurvedAnimation',
      // QuickEntry.pending, kept on purpose for as long as the app runs.
      'ValueNotifier<QuickLink?>',
      // Flutter's image cache still holds them when a test ends. See photo_test.dart.
      '_CachedImage',
      'Image',
      'ImageInfo',
      'ImageStreamCompleterHandle',
    ],
  );
  await testMain();
}
