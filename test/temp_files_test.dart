import 'dart:io';

import 'package:expense_tracker/services/temp_files_io.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('copies left by the camera, file chooser and share sheet are removed', () async {
    final dir = await Directory.systemTemp.createTemp('cache');
    addTearDown(() => dir.delete(recursive: true));
    for (final f in ['scaled_receipt.jpg', 'share_plus/export.csv', 'file_picker/1/backup.json', 'com.apple.x/db']) {
      await File('${dir.path}/$f').create(recursive: true);
    }
    await clearFolder(dir);
    expect(dir.listSync().single.path, endsWith('com.apple.x'));
  });
}
