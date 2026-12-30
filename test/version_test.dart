import 'dart:io';

import 'package:expense_tracker/ui/settings/settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the version shown in the app is the one it is built with', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('\nversion: $appVersion+'));
  });
}
