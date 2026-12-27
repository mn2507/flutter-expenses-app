import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The tabs of the app, in the order they appear in the navigation bar.
enum AppTab { home, transactions, split, reports, more }

class TabNotifier extends Notifier<AppTab> {
  @override
  AppTab build() => AppTab.home;

  void go(AppTab tab) => state = tab;
}

/// The tab that is showing.
final tabProvider = NotifierProvider<TabNotifier, AppTab>(TabNotifier.new);
