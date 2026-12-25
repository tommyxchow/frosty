import 'package:frosty/apis/twitch_api.dart';
import 'package:frosty/models/category.dart';
import 'package:frosty/screens/home/load_error.dart';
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
  @action
  Future<void> getCategories({bool fromStart = false}) async {
    final cursor = fromStart ? null : _categoriesCursor;
    final request = ++_request;
    _isLoading = true;

    try {
      final result = await twitchApi.getTopCategories(cursor: cursor);

      if (request != _request) return;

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

      _error = null;
      _nextPageFailed = false;
    } catch (e) {
      if (request != _request) return;
      _error = describeLoadError(e, 'categories');
    }

    if (_error != null && cursor != null) _nextPageFailed = true;
    _isLoading = false;
  }

  /// Tries again to load the next page if it failed, after a person scrolled.
  void retryFailedPage() {
    if (_nextPageFailed && hasMore) getCategories();
  }

  /// Fetches the categories again from the start.
  Future<void> refreshCategories() async {
    final before = lastTimeRefreshed;
    lastTimeRefreshed = now();

    await getCategories(fromStart: true);

    // A reload that failed leaves the list as old as it was.
    if (_error != null) lastTimeRefreshed = before;
  }

  /// Checks the last time the categories were refreshed and updates them if it has been more than 5 minutes.
  void checkLastTimeRefreshedAndUpdate() {
    if (now().difference(lastTimeRefreshed).inMinutes >= 5) refreshCategories();
  }
}
