import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/models/category.dart';
import 'package:frosty/models/channel.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';
import 'package:mobx/mobx.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'search_store.g.dart';

class SearchStore = SearchStoreBase with _$SearchStore;

abstract class SearchStoreBase with Store {
  final AuthStore authStore;

  final TwitchApi twitchApi;

  final textEditingController = TextEditingController();

  final textFieldFocusNode = FocusNode();

  Timer? _debounceTimer;

  ReactionDisposer? _disposeReaction;

  /// The words in the search field, without the spaces around them.
  @readonly
  var _searchText = '';

  @readonly
  var _searchHistory = ObservableList<String>();

  /// The search on top of the history that someone may still be typing. What it
  /// grows into takes its place, so a search is saved once and not at every
  /// pause.
  String? _unfinishedSearch;

  @readonly
  var _isSearching = false;

  @readonly
  ObservableFuture<List<ChannelQuery>>? _channelFuture;

  @readonly
  ObservableFuture<CategoriesTwitch?>? _categoryFuture;

  SearchStoreBase({required this.authStore, required this.twitchApi}) {
    init();
  }

  @action
  Future<void> init() async {
    // Load SharedPreferences for local search history.
    final prefs = await SharedPreferences.getInstance();

    // Retrieve the search history from local storage. If it doesn't exist, use an empty list.
    _searchHistory =
        prefs.getStringList('search_history')?.asObservable() ??
        ObservableList<String>();

    // Create a reaction that will limit the history to 8 entries and update it to local storage automatically.
    _disposeReaction = autorun((_) {
      if (_searchHistory.length > 8) {
        _searchHistory.removeRange(8, _searchHistory.length);
      }
      prefs.setStringList('search_history', _searchHistory);
    });

    // Add a listener to update the cancel button visibility whenever the text changes.
    textEditingController.addListener(
      () => _searchText = textEditingController.text.trim(),
    );
  }

  /// Debounced handler for search-as-you-type.
  @action
  void onSearchTextChanged(String text) {
    _debounceTimer?.cancel();

    final query = text.trim();

    if (query.isEmpty) {
      _unfinishedSearch = null;
      _isSearching = false;
      _channelFuture = null;
      _categoryFuture = null;
      return;
    }

    // Show loading state immediately for responsive feedback.
    _isSearching = true;

    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      runInAction(() {
        _saveUnfinishedSearch(query);
        _performSearch(query);
      });
    });
  }

  /// Obtain the channels and categories that match the provided [query].
  @action
  void handleQuery(String text) {
    final query = text.trim();
    if (query.isEmpty) return;

    // Cancel any pending debounce since we're searching immediately.
    _debounceTimer?.cancel();

    _saveSearch(query);
    _performSearch(query);
  }

  /// Saves the words as they are once someone opened what they found.
  @action
  void finishSearch() {
    if (_searchText.isNotEmpty) _saveSearch(_searchText);
  }

  /// Puts [query] on top of the history. It takes the place of the unfinished
  /// search if someone typed on from that one or cut it short.
  void _saveSearch(String query) {
    if (_unfinishedSearch case final unfinished?
        when query.startsWith(unfinished) || unfinished.startsWith(query)) {
      _searchHistory.remove(unfinished);
    }
    _unfinishedSearch = null;

    _searchHistory.remove(query);
    _searchHistory.insert(0, query);
  }

  /// Saves words that someone paused at and may go on typing.
  void _saveUnfinishedSearch(String query) {
    // They are deleting letters, and may go on from there or start over.
    if (_unfinishedSearch?.startsWith(query) ?? false) return;

    // An earlier search stays when someone types past it.
    final isEarlierSearch = _searchHistory.contains(query);
    _saveSearch(query);
    if (!isEarlierSearch) _unfinishedSearch = query;
  }

  /// Performs the actual search API calls.
  @action
  void _performSearch(String query) {
    // Futures are now pending, so isSearching can be cleared.
    _isSearching = false;

    // Fetch the matching channels and put the live ones first.
    _channelFuture = twitchApi.searchChannels(query: query).then((channels) {
      // Twitch puts the best match first, so each group keeps its order.
      return [
        ...channels.where((channel) => channel.isLive),
        ...channels.where((channel) => !channel.isLive),
      ];
    }).asObservable();

    // Fetch and set the categories that match the query.
    _categoryFuture = twitchApi.searchCategories(query: query).then((
      categories,
    ) {
      // Move exact matches to the first result
      final matchingIndex = categories.data.indexWhere(
        (c) => c.name.toLowerCase() == query.toLowerCase(),
      );
      if (matchingIndex >= 1) {
        final matchingCategory = categories.data.removeAt(matchingIndex);
        categories.data.insert(0, matchingCategory);
      }
      return categories;
    }).asObservable();
  }

  /// Find a specific channel provided the [query].
  /// This is used for channels that may not show up in the search results.
  Future<Channel> searchChannel(String query) async {
    final user = await twitchApi.getUser(userLogin: query);
    return await twitchApi.getChannel(userId: user.id);
  }

  void dispose() {
    _disposeReaction?.call();
    _debounceTimer?.cancel();
    textEditingController.dispose();
    textFieldFocusNode.dispose();
  }
}
