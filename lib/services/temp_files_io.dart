import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'problem_reports.dart';

Timer? _shared;

/// The app a file was shared with may still be reading it for a while.
void keepTempFilesForSharing() {
  _shared?.cancel();
  _shared = Timer(const Duration(minutes: 10), clearTempFiles);
}

/// Removes the unencrypted copies that the camera, the file chooser and the
/// share sheet leave behind: receipt photos, backups and exports. Done when
/// the app starts and after each use of a picked file.
Future<void> clearTempFiles() async {
  if (!Platform.isAndroid && !Platform.isIOS) return;
  if (_shared?.isActive ?? false) return;
  try {
    // On iOS these are two different folders, and plugins use both.
    for (final dir in {(await getTemporaryDirectory()).path, Directory.systemTemp.path}) {
      await clearFolder(Directory(dir));
    }
  } catch (e, stack) {
    debugPrint('Could not clear temporary files: $e');
    problemReports.report(e, stack, 'files.clear');
  }
}

@visibleForTesting
Future<void> clearFolder(Directory dir) async {
  if (!await dir.exists()) return;
  await for (final f in dir.list(followLinks: false)) {
    // These belong to the system, such as iOS's own network cache.
    if (p.basename(f.path).startsWith('com.')) continue;
    try {
      await f.delete(recursive: true);
    } on FileSystemException {
      // In use. The next start of the app gets it.
    }
  }
}
