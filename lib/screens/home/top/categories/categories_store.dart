import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/models/category.dart';
import 'package:frosty/screens/settings/stores/auth_store.dart';
import 'package:mobx/mobx.dart';

part 'categories_store.g.dart';

class CategoriesStore = CategoriesStoreBase with _$CategoriesStore;

abstract class CategoriesStoreBase with Store {
  /// The authentication store.
  final AuthStore authStore;

  /// Twitch API service class for making requests.
  final TwitchApi twitchApi;

  /// The pagination cursor for the categories.
  String? _categoriesCursor;

  /// The clock, which a test can set.
  final DateTime Function() now;

  /// The last time the categories were refreshed/updated.
  DateTime lastTimeRefreshed;

  /// The loading status for pagination.
  @readonly
  bool _isLoading = false;

  /// The current visible categories, sorted by total viewers.
  @readonly
  var _categories = ObservableList<CategoryTwitch>();

  /// The error message to show if any. Will be non-null if there is an error.
  @readonly
  String? _error;

  /// Whether the page after the loaded categories failed to load. Rows then stop
  /// asking for it, since a list without a connection would ask forever.
  @readonly
  var _nextPageFailed = false;

  /// Returns whether or not there are more streams and loading status for pagination.
  @computed
  bool get hasMore => _isLoading == false && _categoriesCursor != null;

  CategoriesStoreBase({
    required this.authStore,
    required this.twitchApi,
    this.now = DateTime.now,
  }) : lastTimeRefreshed = now() {
    getCategories();
  }

  /// Fetches the next page of top categories, or the first one [fromStart].
  @action
  Future<void> getCategories({bool fromStart = false}) async {
    final cursor = fromStart ? null : _categoriesCursor;
    _isLoading = true;

    try {
      final result = await twitchApi.getTopCategories(cursor: cursor);

      if (cursor == null) {
        _categories = result.data.asObservable();
      } else {
        _categories.addAll(result.data);
      }
      _categoriesCursor = result.pagination?['cursor'];

      _error = null;
      _nextPageFailed = false;
    } on SocketException {
      _error = 'Unable to connect to Twitch';
      debugPrint('Categories SocketException: No internet connection');
    } on ApiException catch (e) {
      _error = e.message;
      debugPrint('Categories ApiException: $e');
    } catch (e) {
      _error = 'Something went wrong loading categories';
      debugPrint('Categories error: $e');
    }

    if (_error != null && cursor != null) _nextPageFailed = true;
    _isLoading = false;
  }

  /// Tries again to load the next page if it failed, after a person scrolled.
  void retryFailedPage() {
    if (_nextPageFailed && hasMore) getCategories();
  }

  /// Fetches the categories again from the start.
  Future<void> refreshCategories() => getCategories(fromStart: true);

  /// Checks the last time the categories were refreshed and updates them if it has been more than 5 minutes.
  void checkLastTimeRefreshedAndUpdate() {
    final now = this.now();
    final difference = now.difference(lastTimeRefreshed);

    if (difference.inMinutes >= 5) refreshCategories();

    lastTimeRefreshed = now;
  }
}
