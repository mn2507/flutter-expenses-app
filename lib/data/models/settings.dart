import 'base.dart';

enum AppThemeMode { system, light, dark }

/// What the user can keep out of screenshots. Income is part of other screens
/// too, see `privacyOf`.
enum PrivateScreen { income, home, entries, insights, friends, wallet }

class AppSettings {
  const AppSettings({
    this.baseCurrency = 'USD',
    this.themeMode = AppThemeMode.system,
    this.amoled = false,
    this.seedColor = 0xFFFFC533,
    this.useDynamicColor = false,
    this.firstDayOfWeek = 1,
    this.monthStartDay = 1,
    this.onboarded = false,
    this.defaultAccountId,
    this.lockEnabled = false,
    this.hideAmounts = false,
    this.privateScreens = const {PrivateScreen.income},
    this.dailyReminder = false,
    this.reminderHour = 20,
    this.reminderMinute = 0,
    this.recentCurrencies = const [],
    this.haptics = true,
    this.quickSave = true,
    this.calculatorKeys = false,
    this.lastBackupAt,
    this.dismissed = const [],
  });

  /// Everything is totalled and reported in this currency.
  final String baseCurrency;
  final AppThemeMode themeMode;

  /// Pure black backgrounds in dark mode.
  final bool amoled;
  final int seedColor;

  /// Follow the phone's wallpaper colors (Android 12+).
  final bool useDynamicColor;

  /// 1 is Monday, 7 is Sunday.
  final int firstDayOfWeek;

  /// Day of the month on which the budgeting month starts (1 to 28).
  final int monthStartDay;
  final bool onboarded;
  final String? defaultAccountId;
  final bool lockEnabled;
  final bool hideAmounts;
  final Set<PrivateScreen> privateScreens;

  /// Whether widgets, which anyone holding the phone can see, show no
  /// amounts. The lock would be of little use if they did.
  bool get hideOutside => hideAmounts || lockEnabled;
  final bool dailyReminder;
  final int reminderHour;
  final int reminderMinute;
  final List<String> recentCurrencies;
  final bool haptics;

  /// A new expense or income saves as soon as a category is tapped.
  final bool quickSave;

  /// The add screen's keypad also shows plus, minus, times and divide.
  final bool calculatorKeys;
  final DateTime? lastBackupAt;

  /// The suggestions on Home that were answered or closed on this device.
  final List<String> dismissed;

  AppSettings copyWith({
    String? baseCurrency,
    AppThemeMode? themeMode,
    bool? amoled,
    int? seedColor,
    bool? useDynamicColor,
    int? firstDayOfWeek,
    int? monthStartDay,
    bool? onboarded,
    String? defaultAccountId,
    bool? lockEnabled,
    bool? hideAmounts,
    Set<PrivateScreen>? privateScreens,
    bool? dailyReminder,
    int? reminderHour,
    int? reminderMinute,
    List<String>? recentCurrencies,
    bool? haptics,
    bool? quickSave,
    bool? calculatorKeys,
    DateTime? lastBackupAt,
    List<String>? dismissed,
  }) => AppSettings(
    baseCurrency: baseCurrency ?? this.baseCurrency,
    themeMode: themeMode ?? this.themeMode,
    amoled: amoled ?? this.amoled,
    seedColor: seedColor ?? this.seedColor,
    useDynamicColor: useDynamicColor ?? this.useDynamicColor,
    firstDayOfWeek: firstDayOfWeek ?? this.firstDayOfWeek,
    monthStartDay: monthStartDay ?? this.monthStartDay,
    onboarded: onboarded ?? this.onboarded,
    defaultAccountId: defaultAccountId ?? this.defaultAccountId,
    lockEnabled: lockEnabled ?? this.lockEnabled,
    hideAmounts: hideAmounts ?? this.hideAmounts,
    privateScreens: privateScreens ?? this.privateScreens,
    dailyReminder: dailyReminder ?? this.dailyReminder,
    reminderHour: reminderHour ?? this.reminderHour,
    reminderMinute: reminderMinute ?? this.reminderMinute,
    recentCurrencies: recentCurrencies ?? this.recentCurrencies,
    haptics: haptics ?? this.haptics,
    quickSave: quickSave ?? this.quickSave,
    calculatorKeys: calculatorKeys ?? this.calculatorKeys,
    lastBackupAt: lastBackupAt ?? this.lastBackupAt,
    dismissed: dismissed ?? this.dismissed,
  );

  factory AppSettings.fromJson(Json j) => AppSettings(
    baseCurrency: str(j, 'baseCurrency', 'USD'),
    themeMode: enumByName(AppThemeMode.values, j['themeMode'], AppThemeMode.system),
    amoled: boolean(j, 'amoled'),
    seedColor: integer(j, 'seedColor', 0xFFFFC533),
    useDynamicColor: boolean(j, 'useDynamicColor'),
    firstDayOfWeek: integer(j, 'firstDayOfWeek', 1).clamp(1, 7),
    monthStartDay: integer(j, 'monthStartDay', 1).clamp(1, 28),
    onboarded: boolean(j, 'onboarded'),
    defaultAccountId: strOrNull(j, 'defaultAccountId'),
    lockEnabled: boolean(j, 'lockEnabled'),
    hideAmounts: boolean(j, 'hideAmounts'),
    privateScreens: j['privateScreens'] is List
        ? {
            for (final s in PrivateScreen.values)
              if (strings(j, 'privateScreens').contains(s.name)) s,
          }
        : const {PrivateScreen.income},
    dailyReminder: boolean(j, 'dailyReminder'),
    reminderHour: integer(j, 'reminderHour', 20).clamp(0, 23),
    reminderMinute: integer(j, 'reminderMinute').clamp(0, 59),
    recentCurrencies: strings(j, 'recentCurrencies'),
    haptics: boolean(j, 'haptics', true),
    quickSave: boolean(j, 'quickSave', true),
    calculatorKeys: boolean(j, 'calculatorKeys', false),
    lastBackupAt: dtOrNull(j, 'lastBackupAt'),
    dismissed: strings(j, 'dismissed'),
  );

  /// The settings that follow the user to other devices. The rest belong to
  /// one device, such as its lock and its light or dark look.
  static const shared = {
    'baseCurrency',
    'seedColor',
    'firstDayOfWeek',
    'monthStartDay',
    'defaultAccountId',
    'recentCurrencies',
    'quickSave',
    'calculatorKeys',
  };

  Json toJson() => {
    'baseCurrency': baseCurrency,
    'themeMode': themeMode.name,
    'amoled': amoled,
    'seedColor': seedColor,
    'useDynamicColor': useDynamicColor,
    'firstDayOfWeek': firstDayOfWeek,
    'monthStartDay': monthStartDay,
    'onboarded': onboarded,
    'defaultAccountId': defaultAccountId,
    'lockEnabled': lockEnabled,
    'hideAmounts': hideAmounts,
    'privateScreens': [for (final s in privateScreens) s.name],
    'dailyReminder': dailyReminder,
    'reminderHour': reminderHour,
    'reminderMinute': reminderMinute,
    'recentCurrencies': recentCurrencies,
    'haptics': haptics,
    'quickSave': quickSave,
    'calculatorKeys': calculatorKeys,
    'lastBackupAt': lastBackupAt == null ? null : iso(lastBackupAt!),
    'dismissed': dismissed,
  };
}

/// Exchange rates quoted as units of each currency per one US dollar.
class Rates {
  const Rates({this.live = const {}, this.manual = const {}, this.fetchedAt});

  /// Rates downloaded from the rate service.
  final Map<String, double> live;

  /// Rates the user typed in. They win over [live].
  final Map<String, double> manual;
  final DateTime? fetchedAt;

  /// Rough built-in figures so conversion works before the first download.
  /// They are only a starting point and are replaced as soon as live rates
  /// arrive.
  static const Map<String, double> builtIn = {
    'USD': 1,
    'EUR': 0.92,
    'GBP': 0.78,
    'JPY': 150,
    'CNY': 7.2,
    'INR': 85,
    'AUD': 1.52,
    'CAD': 1.38,
    'CHF': 0.88,
    'SGD': 1.33,
    'MYR': 4.4,
    'HKD': 7.8,
    'NZD': 1.68,
    'KRW': 1400,
    'AED': 3.6725,
    'SAR': 3.75,
    'QAR': 3.64,
    'THB': 35,
    'IDR': 16000,
    'PHP': 57,
    'VND': 25500,
    'TWD': 32,
    'PKR': 280,
    'BDT': 120,
    'LKR': 300,
    'NPR': 136,
    'ZAR': 18,
    'NGN': 1550,
    'EGP': 50,
    'KES': 129,
    'TRY': 38,
    'RUB': 90,
    'UAH': 41,
    'PLN': 3.95,
    'CZK': 23,
    'HUF': 365,
    'RON': 4.6,
    'SEK': 10.5,
    'NOK': 10.8,
    'DKK': 6.9,
    'ISK': 138,
    'ILS': 3.65,
    'BRL': 5.6,
    'MXN': 19,
    'ARS': 1100,
    'CLP': 950,
    'COP': 4200,
    'PEN': 3.75,
    'KWD': 0.307,
    'BHD': 0.376,
    'OMR': 0.385,
    'JOD': 0.709,
    'BND': 1.33,
    'MOP': 8.05,
    'KHR': 4050,
    'MMK': 2100,
    'LAK': 21800,
    'BGN': 1.8,
    'GHS': 15,
    'MAD': 9.9,
    'TZS': 2600,
    'UGX': 3700,
  };

  /// Units of [code] per one US dollar, or null when unknown.
  double? rate(String code) => manual[code] ?? live[code] ?? builtIn[code];

  bool get isLive => live.isNotEmpty;

  /// Converts [amount] minor units of [from] into minor units of [to].
  /// Returns null when either rate is unknown.
  int? convert(int amount, String from, String to, int fromScale, int toScale) {
    if (from == to) return amount;
    final rf = rate(from);
    final rt = rate(to);
    if (rf == null || rt == null || rf == 0) return null;
    return (amount / fromScale / rf * rt * toScale).round();
  }

  Rates copyWith({Map<String, double>? live, Map<String, double>? manual, DateTime? fetchedAt}) =>
      Rates(live: live ?? this.live, manual: manual ?? this.manual, fetchedAt: fetchedAt ?? this.fetchedAt);

  static Map<String, double> _map(Object? v) => v is Map
      ? {
          for (final e in v.entries)
            if (e.key is String && e.value is num) e.key as String: (e.value as num).toDouble(),
        }
      : {};

  factory Rates.fromJson(Json j) =>
      Rates(live: _map(j['live']), manual: _map(j['manual']), fetchedAt: dtOrNull(j, 'fetchedAt'));

  Json toJson() => {'live': live, 'manual': manual, 'fetchedAt': fetchedAt?.toIso8601String()};
}
