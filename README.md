# Whalespend

An all-in-one expense tracker and bill splitter, built with Flutter for Android, iOS and the web from one codebase.

Everything is stored on the device. The app opens with a Google login, which is optional: it keeps one person's phone and web app the same
through a hidden folder in their own Google Drive. Syncing shared bills between different people is planned as the next
phase.

## What it does

**Track money**

- Expenses, income and transfers in any currency, with live exchange rates and rates you can set yourself.
- Accounts for cash, bank, cards, e-wallets, savings, investments and loans, with net worth.
- Categories and subcategories you can rename, recolor and add to. Tags, payees, notes and receipt photos.
- Budgets per category or for all spending, with warnings as you get close.
- Repeating transactions and bills, with reminders.
- Savings goals.
- A calendar view, search, filters and multi-select.

**Add quickly**

- The add screen is an amount, a grid of categories and a number pad. Type the amount and tap a category: the
  expense is saved, with no Save button to press (this can be turned off in Settings). The account, the date,
  who shares it and everything else (note, payee, tags, photo, repeat) sit behind small buttons. Calculator
  keys can be turned on in Settings.
- Press and hold a category to choose what is inside it, such as Coffee inside Food, or to add something new there.
  What you bought can be picked in the same place, such as milk powder and eggs, or typed. It is offered again next time.
- Paying off a credit card that is kept as an account is saved as a transfer to it, so its purchases count once.
- "Again" chips on Home and on the add screen: one tap records a usual purchase again, with Undo. What you usually buy
  around this time of day comes first, and regular income shows up when it is about due.
- On Android, speak: "twelve fifty lunch" is saved, from the app or a widget, turned into text by the phone itself and never sent anywhere. It knows your usual shops and asks once for what is missing.
- On Android, add from bank notifications: when an app you picked tells you about a payment, one tap adds it. Off until
  turned on, and only the picked apps are read, on the phone. Left out of the releases on GitHub, because Play Protect
  blocks installing apps with it from outside a store. Build with `--dart-define=BANK_NOTIFICATIONS=true` to have it.
- Tap a category before typing and it offers the amounts usual there, such as last month's salary. One tap saves it.
- Receipts and screenshots: take a photo or choose pictures, and what was paid is read on the device or in the
  browser. A payment screen becomes an expense or an income, a bank or e-wallet history becomes a list to tick and
  add together, and a receipt keeps its items. What is already there is left out. What was
  bought picks the category: petrol goes under Fuel, also when the station calls itself a mart.
  Printed or handwritten receipts are recognized without choosing a language: Malay, Indonesian, English and others in
  Latin letters, Chinese, Japanese, Korean, Hindi, Thai, Tamil and Arabic. 
- Scan is at the end of the bar on every tab and opens the scanner at once: one button takes the picture, "Pictures" adds from what is there
  already, "Paste text" takes an order confirmation from an email. A receipt that leaves nothing in doubt is saved
  right away, with room for a note, Undo and Edit. Anything unclear is shown first.
- A note can be added to any entry: under the amount while adding, after a scan, and on a saved entry.
- On Android, share a screenshot to Whalespend from any app. Several at once work too.
- Shops and items that come up often are recognised, put in their usual category and offered when it is held.
- Home screen and lock screen widgets and app icon shortcuts for expense, income, scan and split. The larger
  widget also lists your usual purchases and income that is about due, each added again with one tap.
- On Android the widget is a number pad: type the amount, tap a category, and it is saved without opening the
  app, with Undo. Right after, one more tap moves the entry into a subcategory, because the home screen keeps
  pressing and holding for itself. Made shorter, it shows totals, buttons and usual purchases instead.
- On Android, an "Add expense" button for the quick settings panel opens the same number pad over any screen,
  the lock screen included. There, categories can be held as in the app. There it only adds: totals and past purchases stay hidden while the phone is locked.
- More Android widgets: a bar with every way to add, usual purchases to add again, spending with the last seven days,
  what is left of each budget, the bills that are due next, and small buttons to add or to scan a receipt.
- Most phone brands keep widgets of other apps off the lock screen. For those, a silent notification that stays opens
  the number pad or the scanner. A second app icon opens the number pad too, for lock screen corners and side keys
  that can open an app. Both are off until turned on in Settings, "Widgets and lock screen", which also says what each brand allows.
- On the web, the installed app's shortcuts open straight on a new entry (`?quick=expense`, `income`, `scan`
  or `split`). With a keyboard, N adds and / searches.

**Split bills**

- Shared equally right on the add screen: tap "Just me", pick friends or a group, then tap the category.
- Friends and groups, with bills split equally, by exact amounts, percentages, shares, adjustments or items.
- Several payers on one bill, any currency, receipt photos and comments.
- Who owes whom across everything, simplified debts inside groups, settle up and reminders to share.
- Your share of every bill also lands in your own spending, so reports stay complete.

**Understand**

- Home shows the month so far and every day in it. Insights has the category breakdown, cash flow, spending pace, net worth over time and plain-language insights.
- Export to CSV, import from CSV, and a full backup file that includes receipt photos, with a password if you like.

**Feel**

- Light, dark and true black themes, accent colors, and Material You colors on Android.
- Layouts for phones, tablets, foldables and desktop browsers: bottom bar or side rail, and list-detail panes.
- App lock with fingerprint, face or screen lock. It also keeps the app out of recent apps on Android, and hides amounts
  and names on widgets and in reminders.
- On Android, you choose which screens can't be in screenshots. At first that is income: other screens show it as dots
  until you tap them.
- On phones, entries and receipt photos are encrypted with a key kept by the phone (Android Keystore, iOS Keychain).
  What the Android widgets work with is encrypted the same way.
  Phone backups don't include any of it on Android; use Google Drive sync or a saved backup to move to another phone.
- Crashes, errors and loading times can be reported to fix them. Off until you agree, and never with anything you entered:
  see [Problem reports](#problem-reports).

## Run it

You need the [Flutter SDK](https://docs.flutter.dev/get-started/install) (3.50 or newer).

```sh
flutter pub get
flutter run                 # on a connected phone or emulator
flutter run -d chrome       # in the browser
flutter test                # unit tests for the money, splitting, planning and receipt logic
```

Build an installable Android app with `flutter build apk`. The website, receipt reading included, is built and put
online from `server/`. That and setting up Google sign-in are in [docs/google-drive-sync.md](docs/google-drive-sync.md).

iOS needs a Mac with Xcode. The widgets need a few manual steps there, listed in
[docs/ios-setup.md](docs/ios-setup.md).

## Before publishing

- The app id is `com.whalespend.app` on Android and iOS. It can't change once the app is in a store.
- Android release builds use the permanent signing key when `android/key.properties` points to it, and the debug key
  otherwise. See [docs/google-drive-sync.md](docs/google-drive-sync.md).
- Exchange rates come from the free [ExchangeRate-API](https://www.exchangerate-api.com) open endpoint, which asks
  for the attribution shown on the exchange rates screen.

## Problem reports

Home asks once whether problems may be reported to [Sentry](https://sentry.io), and **More settings → Send problem
reports** changes the answer on that device. Until someone agrees, nothing is sent. Only release builds ask.

- A report is the kind of error, where in the code it happened, a fixed word for the part of the app such as `sync.run`,
  the versions of the app and system, and the device model. Error messages can quote entries, so they are left out, except
  for a few fixed ones. Nothing in a report tells people or devices apart.
- Each cause is sent once, and at most five each time the app starts.
- Besides errors there are two figures: how long the app took to open (`app.start`) and the share of late frames
  (`frames.slow`).
- Reports are built from a list of allowed facts in `lib/services/problem_reports.dart` for Dart, `ProblemReports.kt` for
  Android, which also covers the widgets and bank notifications, `ProblemReports.swift` for iOS, `web/reports.js` for the
  page around the web app and `server/src/problems.ts` for the server. Keep their `area` a fixed word.
- The web app sends reports to `/api/problem` on its own server, which passes them on. The server always reports its own
  faults, as they hold nothing about anyone.
- An error that the app gets over by itself is still reported: catch it as `(e, stack)` and call
  `problemReports.report(e, stack, 'fixed.word')`. A lost connection, a full phone and a refusal are not.
- Errors in Dart on the web, and crashes outside Dart on iOS, show places in the compiled code only, as no source maps or
  symbols are uploaded.

## Releasing

Android versions go on the [releases page](https://github.com/mn2507/flutter-expenses-app/releases). Every release gets a
new version number:

- Raise `version` in `pubspec.yaml` and `appVersion` in `lib/ui/settings/settings_screen.dart`: the last number for fixes
  only (1.1.1), the middle one for new features (1.2.0). The number after the `+` goes up by one every time.
- The tag and the title are both `v1.1.0`, and the file is `whalespend-1.1.0.apk`.
- Build it with `flutter build apk --release --target-platform android-arm64 --split-per-abi`, so that it holds only what
  today's phones need, and `--dart-define=GOOGLE_SYNC=true`.
- It is a normal release, marked as the latest, never a pre-release.

## How the code is laid out

| Folder | What is in it |
| --- | --- |
| `lib/core` | Currencies, money maths, dates and the built-in categories |
| `lib/data` | Models, the on-device database and its encryption |
| `lib/logic` | Pure rules: balances, budgets, repeating schedules, bill splitting, receipt reading |
| `lib/state` | Riverpod providers and the actions screens call |
| `lib/services/sync` | Keeping devices the same through Google Drive |
| `lib/services` | Exchange rates, backup and CSV, reminders, app lock, widgets and shortcuts, problem reports |
| `lib/ui` | Screens and shared widgets |
| `android/app/src/main` | Android widgets, shortcut icons and permissions |
| `web` | The page around the web app: loading screen, offline use, running the models that read receipts |
| `assets/ocr` | The models that read receipts, made by `tool/ocr_models.py` from [PaddleOCR](https://github.com/PaddlePaddle/PaddleOCR) (Apache 2.0) |
| `server` | Hosts the web app and keeps people signed in to Google there |
| `ios/WidgetSources` | The iOS widget, added to the project by following `docs/ios-setup.md` |
