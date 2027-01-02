import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'data/boot.dart';
import 'data/db.dart';
import 'services/app_lock.dart';
import 'services/problem_reports.dart';
import 'services/quick_entry.dart';
import 'services/sync/sync.dart';
import 'services/temp_files.dart';
import 'state/providers.dart';
import 'ui/account.dart';
import 'ui/start_problem.dart';

final _starting = Stopwatch();

/// The zone catches what nobody waits for in a browser. On phones Sentry does.
void main() => kIsWeb ? runZonedGuarded(_main, (e, stack) => problemReports.report(e, stack, 'uncaught')) : _main();

Future<void> _main() async {
  _starting.start();
  final binding = WidgetsFlutterBinding.ensureInitialized();
  // Errors can quote entries, which do not belong in the device's log.
  if (kReleaseMode) debugPrint = (_, {wrapWidth}) {};

  await problemReports.load();

  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['PaddleOCR models'], await rootBundle.loadString('assets/ocr/LICENSE'));
  });

  // Dates and numbers follow the device's language and region.
  final locale = binding.platformDispatcher.locale.toLanguageTag().replaceAll('-', '_');
  Intl.defaultLocale = NumberFormat.localeExists(locale) ? locale : 'en_US';
  await initializeDateFormatting();

  // Tells which currency to start with. The app also works without it.
  try {
    deviceTimeZone = (await FlutterTimezone.getLocalTimezone()).identifier;
  } catch (e, stack) {
    problemReports.report(e, stack, 'start.timezone');
  }

  await _start();
}

Future<void> _start() async {
  final AppDb db;
  final BootData boot;
  try {
    db = await AppDb.open();
    boot = await loadBoot(db);
  } catch (e, stack) {
    debugPrint('Could not open the entries: $e');
    _starting.stop();
    problemReports.report(e, stack, 'start.open');
    return runApp(const StartProblem(retry: _start));
  }
  // Not awaited, so the first screen is not held up. A link that arrives
  // later still opens, because the home screen listens for it.
  QuickEntry.init();

  final app = ProviderContainer(overrides: [dbProvider.overrideWithValue(db), bootProvider.overrideWithValue(boot)]);
  clearTempFiles();
  runApp(UncontrolledProviderScope(container: app, child: const ExpenseApp()));
  if (Sync.available) resumeSync(app);

  await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
  // Unlocking and trying again take as long as the person does.
  if (_starting.isRunning && !AppLock.unlockedAtStart) problemReports.timing('app.start', _starting.elapsed);
}
