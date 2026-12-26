// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'stream_list_store.dart';

// **************************************************************************
// StoreGenerator
// **************************************************************************

// ignore_for_file: non_constant_identifier_names, unnecessary_brace_in_string_interps, unnecessary_lambdas, prefer_expression_function_bodies, lines_longer_than_80_chars, avoid_as, avoid_annotating_with_dynamic, no_leading_underscores_for_local_identifiers

mixin _$ListStore on ListStoreBase, Store {
  Computed<bool>? _$hasMoreComputed;

  @override
  bool get hasMore => (_$hasMoreComputed ??= Computed<bool>(
    () => super.hasMore,
    name: 'ListStoreBase.hasMore',
  )).value;
  Computed<bool>? _$isLoadingComputed;

  @override
  bool get isLoading => (_$isLoadingComputed ??= Computed<bool>(
    () => super.isLoading,
    name: 'ListStoreBase.isLoading',
  )).value;
  Computed<bool>? _$isLoadingFirstStreamsComputed;

  @override
  bool get isLoadingFirstStreams =>
      (_$isLoadingFirstStreamsComputed ??= Computed<bool>(
        () => super.isLoadingFirstStreams,
        name: 'ListStoreBase.isLoadingFirstStreams',
      )).value;
  Computed<bool>? _$hasMoreOfflineChannelsComputed;

  @override
  bool get hasMoreOfflineChannels =>
      (_$hasMoreOfflineChannelsComputed ??= Computed<bool>(
        () => super.hasMoreOfflineChannels,
        name: 'ListStoreBase.hasMoreOfflineChannels',
      )).value;
  Computed<ObservableList<StreamTwitch>>? _$streamsComputed;

  @override
  ObservableList<StreamTwitch> get streams =>
      (_$streamsComputed ??= Computed<ObservableList<StreamTwitch>>(
        () => super.streams,
        name: 'ListStoreBase.streams',
      )).value;
  Computed<List<StreamTwitch>>? _$unpinnedStreamsComputed;

  @override
  List<StreamTwitch> get unpinnedStreams =>
      (_$unpinnedStreamsComputed ??= Computed<List<StreamTwitch>>(
        () => super.unpinnedStreams,
        name: 'ListStoreBase.unpinnedStreams',
      )).value;
  Computed<List<StreamTwitch>>? _$allPinnedChannelsComputed;

  @override
  List<StreamTwitch> get allPinnedChannels =>
      (_$allPinnedChannelsComputed ??= Computed<List<StreamTwitch>>(
        () => super.allPinnedChannels,
        name: 'ListStoreBase.allPinnedChannels',
      )).value;
  Computed<ObservableList<FollowedChannel>>? _$offlineChannelsComputed;

  @override
  ObservableList<FollowedChannel> get offlineChannels =>
      (_$offlineChannelsComputed ??= Computed<ObservableList<FollowedChannel>>(
        () => super.offlineChannels,
        name: 'ListStoreBase.offlineChannels',
      )).value;
  Computed<String?>? _$errorComputed;

  @override
  String? get error => (_$errorComputed ??= Computed<String?>(
    () => super.error,
    name: 'ListStoreBase.error',
  )).value;

  late final _$_streamsCursorAtom = Atom(
    name: 'ListStoreBase._streamsCursor',
    context: context,
  );

  @override
  String? get _streamsCursor {
    _$_streamsCursorAtom.reportRead();
    return super._streamsCursor;
  }

  @override
  set _streamsCursor(String? value) {
    _$_streamsCursorAtom.reportWrite(value, super._streamsCursor, () {
      super._streamsCursor = value;
    });
  }

  late final _$_offlineChannelsCursorAtom = Atom(
    name: 'ListStoreBase._offlineChannelsCursor',
    context: context,
  );

  @override
  String? get _offlineChannelsCursor {
    _$_offlineChannelsCursorAtom.reportRead();
    return super._offlineChannelsCursor;
  }

  @override
  set _offlineChannelsCursor(String? value) {
    _$_offlineChannelsCursorAtom.reportWrite(
      value,
      super._offlineChannelsCursor,
      () {
        super._offlineChannelsCursor = value;
      },
    );
  }

  late final _$_allStreamsAtom = Atom(
    name: 'ListStoreBase._allStreams',
    context: context,
  );

  ObservableList<StreamTwitch> get allStreams {
    _$_allStreamsAtom.reportRead();
    return super._allStreams;
  }

  @override
  ObservableList<StreamTwitch> get _allStreams => allStreams;

  @override
  set _allStreams(ObservableList<StreamTwitch> value) {
    _$_allStreamsAtom.reportWrite(value, super._allStreams, () {
      super._allStreams = value;
    });
  }

  late final _$_isAllStreamsLoadingAtom = Atom(
    name: 'ListStoreBase._isAllStreamsLoading',
    context: context,
  );

  bool get isAllStreamsLoading {
    _$_isAllStreamsLoadingAtom.reportRead();
    return super._isAllStreamsLoading;
  }

  @override
  bool get _isAllStreamsLoading => isAllStreamsLoading;

  @override
  set _isAllStreamsLoading(bool value) {
    _$_isAllStreamsLoadingAtom.reportWrite(
      value,
      super._isAllStreamsLoading,
      () {
        super._isAllStreamsLoading = value;
      },
    );
  }

  late final _$_hasLoadedStreamsAtom = Atom(
    name: 'ListStoreBase._hasLoadedStreams',
    context: context,
  );

  @override
  bool get _hasLoadedStreams {
    _$_hasLoadedStreamsAtom.reportRead();
    return super._hasLoadedStreams;
  }

  @override
  set _hasLoadedStreams(bool value) {
    _$_hasLoadedStreamsAtom.reportWrite(value, super._hasLoadedStreams, () {
      super._hasLoadedStreams = value;
    });
  }

  late final _$_pinnedStreamsAtom = Atom(
    name: 'ListStoreBase._pinnedStreams',
    context: context,
  );

  ObservableList<StreamTwitch> get pinnedStreams {
    _$_pinnedStreamsAtom.reportRead();
    return super._pinnedStreams;
  }

  @override
  ObservableList<StreamTwitch> get _pinnedStreams => pinnedStreams;

  @override
  set _pinnedStreams(ObservableList<StreamTwitch> value) {
    _$_pinnedStreamsAtom.reportWrite(value, super._pinnedStreams, () {
      super._pinnedStreams = value;
    });
  }

  late final _$_isPinnedStreamsLoadingAtom = Atom(
    name: 'ListStoreBase._isPinnedStreamsLoading',
    context: context,
  );

  bool get isPinnedStreamsLoading {
    _$_isPinnedStreamsLoadingAtom.reportRead();
    return super._isPinnedStreamsLoading;
  }

  @override
  bool get _isPinnedStreamsLoading => isPinnedStreamsLoading;

  @override
  set _isPinnedStreamsLoading(bool value) {
    _$_isPinnedStreamsLoadingAtom.reportWrite(
      value,
      super._isPinnedStreamsLoading,
      () {
        super._isPinnedStreamsLoading = value;
      },
    );
  }

  late final _$_categoryDetailsAtom = Atom(
    name: 'ListStoreBase._categoryDetails',
    context: context,
  );

  CategoryTwitch? get categoryDetails {
    _$_categoryDetailsAtom.reportRead();
    return super._categoryDetails;
  }

  @override
  CategoryTwitch? get _categoryDetails => categoryDetails;

  @override
  set _categoryDetails(CategoryTwitch? value) {
    _$_categoryDetailsAtom.reportWrite(value, super._categoryDetails, () {
      super._categoryDetails = value;
    });
  }

  late final _$_isCategoryDetailsLoadingAtom = Atom(
    name: 'ListStoreBase._isCategoryDetailsLoading',
    context: context,
  );

  bool get isCategoryDetailsLoading {
    _$_isCategoryDetailsLoadingAtom.reportRead();
    return super._isCategoryDetailsLoading;
  }

  @override
  bool get _isCategoryDetailsLoading => isCategoryDetailsLoading;

  @override
  set _isCategoryDetailsLoading(bool value) {
    _$_isCategoryDetailsLoadingAtom.reportWrite(
      value,
      super._isCategoryDetailsLoading,
      () {
        super._isCategoryDetailsLoading = value;
      },
    );
  }

  late final _$_allOfflineChannelsAtom = Atom(
    name: 'ListStoreBase._allOfflineChannels',
    context: context,
  );

  ObservableList<FollowedChannel> get allOfflineChannels {
    _$_allOfflineChannelsAtom.reportRead();
    return super._allOfflineChannels;
  }

  @override
  ObservableList<FollowedChannel> get _allOfflineChannels => allOfflineChannels;

  @override
  set _allOfflineChannels(ObservableList<FollowedChannel> value) {
    _$_allOfflineChannelsAtom.reportWrite(value, super._allOfflineChannels, () {
      super._allOfflineChannels = value;
    });
  }

  late final _$_otherPinnedChannelsAtom = Atom(
    name: 'ListStoreBase._otherPinnedChannels',
    context: context,
  );

  List<FollowedChannel> get otherPinnedChannels {
    _$_otherPinnedChannelsAtom.reportRead();
    return super._otherPinnedChannels;
  }

  @override
  List<FollowedChannel> get _otherPinnedChannels => otherPinnedChannels;

  @override
  set _otherPinnedChannels(List<FollowedChannel> value) {
    _$_otherPinnedChannelsAtom.reportWrite(
      value,
      super._otherPinnedChannels,
      () {
        super._otherPinnedChannels = value;
      },
    );
  }

  late final _$_isOfflineChannelsLoadingAtom = Atom(
    name: 'ListStoreBase._isOfflineChannelsLoading',
    context: context,
  );

  bool get isOfflineChannelsLoading {
    _$_isOfflineChannelsLoadingAtom.reportRead();
    return super._isOfflineChannelsLoading;
  }

  @override
  bool get _isOfflineChannelsLoading => isOfflineChannelsLoading;

  @override
  set _isOfflineChannelsLoading(bool value) {
    _$_isOfflineChannelsLoadingAtom.reportWrite(
      value,
      super._isOfflineChannelsLoading,
      () {
        super._isOfflineChannelsLoading = value;
      },
    );
  }

  late final _$showJumpButtonAtom = Atom(
    name: 'ListStoreBase.showJumpButton',
    context: context,
  );

  @override
  bool get showJumpButton {
    _$showJumpButtonAtom.reportRead();
    return super.showJumpButton;
  }

  @override
  set showJumpButton(bool value) {
    _$showJumpButtonAtom.reportWrite(value, super.showJumpButton, () {
      super.showJumpButton = value;
    });
  }

  late final _$isOfflineChannelsExpandedAtom = Atom(
    name: 'ListStoreBase.isOfflineChannelsExpanded',
    context: context,
  );

  @override
  bool get isOfflineChannelsExpanded {
    _$isOfflineChannelsExpandedAtom.reportRead();
    return super.isOfflineChannelsExpanded;
  }

  @override
  set isOfflineChannelsExpanded(bool value) {
    _$isOfflineChannelsExpandedAtom.reportWrite(
      value,
      super.isOfflineChannelsExpanded,
      () {
        super.isOfflineChannelsExpanded = value;
      },
    );
  }

  late final _$_streamsErrorAtom = Atom(
    name: 'ListStoreBase._streamsError',
    context: context,
  );

  String? get streamsError {
    _$_streamsErrorAtom.reportRead();
    return super._streamsError;
  }

  @override
  String? get _streamsError => streamsError;

  @override
  set _streamsError(String? value) {
    _$_streamsErrorAtom.reportWrite(value, super._streamsError, () {
      super._streamsError = value;
    });
  }

  late final _$_pinnedStreamsErrorAtom = Atom(
    name: 'ListStoreBase._pinnedStreamsError',
    context: context,
  );

  String? get pinnedStreamsError {
    _$_pinnedStreamsErrorAtom.reportRead();
    return super._pinnedStreamsError;
  }

  @override
  String? get _pinnedStreamsError => pinnedStreamsError;

  @override
  set _pinnedStreamsError(String? value) {
    _$_pinnedStreamsErrorAtom.reportWrite(value, super._pinnedStreamsError, () {
      super._pinnedStreamsError = value;
    });
  }

  late final _$_offlineChannelsErrorAtom = Atom(
    name: 'ListStoreBase._offlineChannelsError',
    context: context,
  );

  String? get offlineChannelsError {
    _$_offlineChannelsErrorAtom.reportRead();
    return super._offlineChannelsError;
  }

  @override
  String? get _offlineChannelsError => offlineChannelsError;

  @override
  set _offlineChannelsError(String? value) {
    _$_offlineChannelsErrorAtom.reportWrite(
      value,
      super._offlineChannelsError,
      () {
        super._offlineChannelsError = value;
      },
    );
  }

  late final _$_nextPageFailedAtom = Atom(
    name: 'ListStoreBase._nextPageFailed',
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

  late final _$_hasLoginEndedAtom = Atom(
    name: 'ListStoreBase._hasLoginEnded',
    context: context,
  );

  @override
  bool get _hasLoginEnded {
    _$_hasLoginEndedAtom.reportRead();
    return super._hasLoginEnded;
  }

  @override
  set _hasLoginEnded(bool value) {
    _$_hasLoginEndedAtom.reportWrite(value, super._hasLoginEnded, () {
      super._hasLoginEnded = value;
    });
  }

  late final _$getStreamsAsyncAction = AsyncAction(
    'ListStoreBase.getStreams',
    context: context,
  );

  @override
  Future<String?> getStreams({bool fromStart = false}) {
    return _$getStreamsAsyncAction.run(
      () => super.getStreams(fromStart: fromStart),
    );
  }

  late final _$getPinnedStreamsAsyncAction = AsyncAction(
    'ListStoreBase.getPinnedStreams',
    context: context,
  );

  @override
  Future<void> getPinnedStreams() {
    return _$getPinnedStreamsAsyncAction.run(() => super.getPinnedStreams());
  }

  late final _$getOfflineChannelsAsyncAction = AsyncAction(
    'ListStoreBase.getOfflineChannels',
    context: context,
  );

  @override
  Future<void> getOfflineChannels({bool fromStart = false}) {
    return _$getOfflineChannelsAsyncAction.run(
      () => super.getOfflineChannels(fromStart: fromStart),
    );
  }

  late final _$_getOtherPinnedChannelsAsyncAction = AsyncAction(
    'ListStoreBase._getOtherPinnedChannels',
    context: context,
  );

  @override
  Future<void> _getOtherPinnedChannels() {
    return _$_getOtherPinnedChannelsAsyncAction.run(
      () => super._getOtherPinnedChannels(),
    );
  }

  late final _$refreshStreamsAsyncAction = AsyncAction(
    'ListStoreBase.refreshStreams',
    context: context,
  );

  @override
  Future<String?> refreshStreams() {
    return _$refreshStreamsAsyncAction.run(() => super.refreshStreams());
  }

  late final _$_getCategoryDetailsAsyncAction = AsyncAction(
    'ListStoreBase._getCategoryDetails',
    context: context,
  );

  @override
  Future<void> _getCategoryDetails() {
    return _$_getCategoryDetailsAsyncAction.run(
      () => super._getCategoryDetails(),
    );
  }

  @override
  String toString() {
    return '''
showJumpButton: ${showJumpButton},
isOfflineChannelsExpanded: ${isOfflineChannelsExpanded},
hasMore: ${hasMore},
isLoading: ${isLoading},
isLoadingFirstStreams: ${isLoadingFirstStreams},
hasMoreOfflineChannels: ${hasMoreOfflineChannels},
streams: ${streams},
unpinnedStreams: ${unpinnedStreams},
allPinnedChannels: ${allPinnedChannels},
offlineChannels: ${offlineChannels},
error: ${error}
    ''';
  }
}
