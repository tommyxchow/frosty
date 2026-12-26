import 'package:frosty/apis/base_api_client.dart';
import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/models/category.dart';
import 'package:frosty/screens/home/load_error.dart';
import 'package:frosty/screens/home/reload_when_stale.dart';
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

  /// Counts the requests. Only the answer to the last one counts, since an older
  /// one is about a list that is gone.
  var _request = 0;

  /// How many times the list is being fetched again right now.
  var _refreshes = 0;

  /// The last time the categories were loaded from the start.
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
  /// Returns what went wrong, unless a newer request has taken the place of this
  /// one or a dialog already says it.
  @action
  Future<String?> getCategories({bool fromStart = false}) async {
    final cursor = fromStart ? null : _categoriesCursor;
    final request = ++_request;
    _isLoading = true;
    var hasLoginEnded = false;

    try {
      final result = await twitchApi.getTopCategories(cursor: cursor);

      if (request != _request) return null;

      // A category that lost viewers meanwhile can be on the next page again.
      final loaded = cursor == null ? <CategoryTwitch>[] : _categories;
      final ids = {for (final category in loaded) category.id};
      _categories = [
        ...loaded,
        ...result.data.where((category) => ids.add(category.id)),
      ].asObservable();
      // An empty page is the last, or this could go on asking forever.
      _categoriesCursor = result.data.isEmpty
          ? null
          : result.pagination?['cursor'];
      if (cursor == null) lastTimeRefreshed = now();

      _error = null;
      _nextPageFailed = false;
    } catch (e) {
      if (request != _request) return null;
      hasLoginEnded = e is LoginEndedException;
      _error = describeLoadError(e, 'categories');
    }

    if (_error != null && cursor != null) _nextPageFailed = true;
    _isLoading = false;
    return hasLoginEnded ? null : _error;
  }

  /// Tries again to load the next page if it failed, after a person scrolled.
  void retryFailedPage() {
    if (_nextPageFailed && hasMore) getCategories();
  }

  /// Fetches the categories again from the start. Returns what went wrong, if
  /// anything.
  Future<String?> refreshCategories() async {
    _refreshes++;
    final error = await getCategories(fromStart: true);
    _refreshes--;
    return error;
  }

  /// Fetches the categories again if they are more than five minutes old, or
  /// never loaded. Returns what went wrong if the old ones are still shown.
  Future<FailedReload?> checkLastTimeRefreshedAndUpdate() async {
    final isOld = now().difference(lastTimeRefreshed).inMinutes >= 5;
    final neverLoaded = _error != null && _categories.isEmpty;
    if (!isOld && !neverLoaded || _refreshes > 0) return null;

    final error = await refreshCategories();
    if (error == null || _categories.isEmpty) return null;
    return (error: error, loadedAt: lastTimeRefreshed);
  }
}
