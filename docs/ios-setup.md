# iOS setup

The iOS app was written on a machine that cannot build iOS, so it has not been run on an iPhone yet. Building it
needs a Mac with Xcode 15.3 or newer. Most settings are already in the project. The steps below are the ones Xcode
has to do itself.

Already in the project:

- Minimum iOS version 15.0.
- Camera, photo library and Face ID permission texts in `ios/Runner/Info.plist`.
- The `expensetracker://` link scheme that widgets use to open the app.
- The linker flags `-ObjC -all_load` that receipt text recognition needs, in `ios/Flutter/Debug.xcconfig` and
  `ios/Flutter/Release.xcconfig`.

## 1. Signing and bundle id

1. Run `flutter pub get`, then open `ios/Runner.xcworkspace` in Xcode.
2. Select the **Runner** target, then **Signing & Capabilities**.
3. Choose your team and replace the placeholder bundle id `com.example.expenseTracker` with your own.

## 2. Receipt text recognition

The text recognition plugin ships its language model separately.

1. Download `LatinOCRResources.bundle` from the
   [google-mlkit-swiftpm 9.0.3 release](https://github.com/d-date/google-mlkit-swiftpm/releases/tag/9.0.3).
2. Drag it into the **Runner** group in Xcode and tick the **Runner** target.
3. Check that it is listed under **Runner > Build Phases > Copy Bundle Resources**.

On iOS the plugin reads Latin script only. Receipts in other scripts will not be recognised there.

## 3. Home Screen and Lock Screen widgets

The widget source is ready in `ios/WidgetSources/ExpenseWidgets.swift`. It needs a widget target and a shared App
Group so the app can hand it today's figures.

1. In Xcode choose **File > New > Target > Widget Extension**. Name it `ExpenseWidgets`. Untick
   **Include Live Activity**, **Include Control** and **Include Configuration App Intent**.
2. Set the new target's minimum iOS version to **17.0**. The app itself still runs on iOS 15 and 16, without widgets.
3. Delete the Swift files Xcode generated in the `ExpenseWidgets` group, then add
   `ios/WidgetSources/ExpenseWidgets.swift` to the `ExpenseWidgets` target.
4. Select the **Runner** target, **Signing & Capabilities**, **+ Capability**, **App Groups**, and add
   `group.com.example.expenseTracker`. Do the same for the **ExpenseWidgets** target.
5. If you use a different group id, change it in both places it is written:
   `appGroup` in `ios/WidgetSources/ExpenseWidgets.swift` and `iosAppGroup` in `lib/services/quick_entry.dart`.

After that the widget gallery offers "Quick add" in small, medium and large Home Screen sizes and in the circular,
rectangular and inline Lock Screen sizes. The large size also lists the purchases you make most often; one tap
opens the app and records one again.

## 4. Optional: icons for app icon shortcuts

Long-pressing the app icon shows Add expense, Add income, Scan receipt and Split a bill. To give them icons, add
template images named `ic_shortcut_expense`, `ic_shortcut_income`, `ic_shortcut_scan` and `ic_shortcut_split` to
`Runner/Assets.xcassets`. Without them the shortcuts still work and show no icon.

## 5. Build

```sh
flutter build ios
```

Or press Run in Xcode with an iPhone connected.
