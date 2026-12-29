import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'data/boot.dart';
import 'data/db.dart';
import 'services/quick_entry.dart';
import 'services/sync/sync.dart';
import 'state/providers.dart';
import 'ui/sync_tile.dart';

Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();

  // Dates and numbers follow the device's language and region.
  final locale = binding.platformDispatcher.locale.toLanguageTag().replaceAll('-', '_');
  Intl.defaultLocale = NumberFormat.localeExists(locale) ? locale : 'en_US';
  await initializeDateFormatting();

  // Tells which currency to start with. The app also works without it.
  try {
    deviceTimeZone = (await FlutterTimezone.getLocalTimezone()).identifier;
  } catch (_) {}

  final db = await AppDb.open();
  final boot = await loadBoot(db);
  // Not awaited, so the first screen is not held up. A link that arrives
  // later still opens, because the home screen listens for it.
  QuickEntry.init();

  final app = ProviderContainer(overrides: [dbProvider.overrideWithValue(db), bootProvider.overrideWithValue(boot)]);
  runApp(UncontrolledProviderScope(container: app, child: const ExpenseApp()));
  if (Sync.available) resumeSync(app);
}
