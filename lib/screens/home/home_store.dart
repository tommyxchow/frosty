import 'package:flutter/widgets.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobx/mobx.dart';

part 'home_store.g.dart';

/// The home store that handles scrolling and navigating between tabs on the home screen.
class HomeStore = HomeStoreBase with _$HomeStore;

abstract class HomeStoreBase with Store {
  final AuthStore authStore;

  /// The scroll controller for controlling the scroll to top on the followed section.
  final followedScrollController = ScrollController();

  /// The scroll controllers for controlling the scroll to top on the top section.
  /// One controller is for the top streams tab and the other is for the top categories tab.
  final topSectionScrollControllers = [ScrollController(), ScrollController()];

  /// The scroll controller for controlling the scroll to top on the search section.
  final searchScrollController = ScrollController();

  /// The current index of the top section tab. Changes when switching between the streams and categories tabs.
  @observable
  var topSectionCurrentIndex = 0;

  /// The current selected index/tab of the bottom navigation bar.
  @readonly
  var _selectedIndex = 0;

  late final ReactionDisposer _disposeReaction;
  HomeStoreBase({required this.authStore}) {
    // Signing in puts Following before the other tabs, so the open one is one
    // further. It can come late, when someone is already looking around.
    // Signing out returns to the first tab.
    _disposeReaction = reaction(
      (_) => authStore.isLoggedIn,
      (isLoggedIn) => _selectedIndex = isLoggedIn ? _selectedIndex + 1 : 0,
    );
  }

  @action
  void handleTap(int index) {
    // If tapping a different tab, set the new index to show.
    if (index != _selectedIndex) {
      _selectedIndex = index;
    } else {
      // Tapping the open tab scrolls its page to the top.
      final controller = [
        if (authStore.isLoggedIn) followedScrollController,
        topSectionScrollControllers[topSectionCurrentIndex],
        searchScrollController,
      ][index];

      // A page that is still loading or has nothing to show can't scroll.
      if (controller.hasClients) {
        controller.animateTo(
          0.0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    }
  }

  void dispose() {
    _disposeReaction();

    followedScrollController.dispose();
    searchScrollController.dispose();

    for (final controller in topSectionScrollControllers) {
      controller.dispose();
    }
  }
}
