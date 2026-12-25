// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'categories_store.dart';

// **************************************************************************
// StoreGenerator
// **************************************************************************

// ignore_for_file: non_constant_identifier_names, unnecessary_brace_in_string_interps, unnecessary_lambdas, prefer_expression_function_bodies, lines_longer_than_80_chars, avoid_as, avoid_annotating_with_dynamic, no_leading_underscores_for_local_identifiers

mixin _$CategoriesStore on CategoriesStoreBase, Store {
  Computed<bool>? _$hasMoreComputed;

  @override
  bool get hasMore => (_$hasMoreComputed ??= Computed<bool>(
    () => super.hasMore,
    name: 'CategoriesStoreBase.hasMore',
  )).value;

  late final _$_isLoadingAtom = Atom(
    name: 'CategoriesStoreBase._isLoading',
    context: context,
  );

  bool get isLoading {
    _$_isLoadingAtom.reportRead();
    return super._isLoading;
  }

  @override
  bool get _isLoading => isLoading;

  @override
  set _isLoading(bool value) {
    _$_isLoadingAtom.reportWrite(value, super._isLoading, () {
      super._isLoading = value;
    });
  }

  late final _$_categoriesAtom = Atom(
    name: 'CategoriesStoreBase._categories',
    context: context,
  );

  ObservableList<CategoryTwitch> get categories {
    _$_categoriesAtom.reportRead();
    return super._categories;
  }

  @override
  ObservableList<CategoryTwitch> get _categories => categories;

  @override
  set _categories(ObservableList<CategoryTwitch> value) {
    _$_categoriesAtom.reportWrite(value, super._categories, () {
      super._categories = value;
    });
  }

  late final _$_errorAtom = Atom(
    name: 'CategoriesStoreBase._error',
    context: context,
  );

  String? get error {
    _$_errorAtom.reportRead();
    return super._error;
  }

  @override
  String? get _error => error;

  @override
  set _error(String? value) {
    _$_errorAtom.reportWrite(value, super._error, () {
      super._error = value;
    });
  }

  late final _$_nextPageFailedAtom = Atom(
    name: 'CategoriesStoreBase._nextPageFailed',
    context: context,
  );

  bool get nextPageFailed {
    _$_nextPageFailedAtom.reportRead();
    return super._nextPageFailed;
  }

  @override
  bool get _nextPageFailed => nextPageFailed;

  @override
  set _nextPageFailed(bool value) {
    _$_nextPageFailedAtom.reportWrite(value, super._nextPageFailed, () {
      super._nextPageFailed = value;
    });
  }

  late final _$getCategoriesAsyncAction = AsyncAction(
    'CategoriesStoreBase.getCategories',
    context: context,
  );

  @override
  Future<String?> getCategories({bool fromStart = false}) {
    return _$getCategoriesAsyncAction.run(
      () => super.getCategories(fromStart: fromStart),
    );
  }

  @override
  String toString() {
    return '''
hasMore: ${hasMore}
    ''';
  }
}
