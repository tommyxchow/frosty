// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'auth_store.dart';

// **************************************************************************
// StoreGenerator
// **************************************************************************

// ignore_for_file: non_constant_identifier_names, unnecessary_brace_in_string_interps, unnecessary_lambdas, prefer_expression_function_bodies, lines_longer_than_80_chars, avoid_as, avoid_annotating_with_dynamic, no_leading_underscores_for_local_identifiers

mixin _$AuthStore on AuthBase, Store {
  Computed<bool>? _$hasModeratorScopesComputed;

  @override
  bool get hasModeratorScopes =>
      (_$hasModeratorScopesComputed ??= Computed<bool>(
        () => super.hasModeratorScopes,
        name: 'AuthBase.hasModeratorScopes',
      )).value;
  Computed<Map<String, String>>? _$headersTwitchComputed;

  @override
  Map<String, String> get headersTwitch =>
      (_$headersTwitchComputed ??= Computed<Map<String, String>>(
        () => super.headersTwitch,
        name: 'AuthBase.headersTwitch',
      )).value;

  late final _$_tokenAtom = Atom(name: 'AuthBase._token', context: context);

  String? get token {
    _$_tokenAtom.reportRead();
    return super._token;
  }

  @override
  String? get _token => token;

  @override
  set _token(String? value) {
    _$_tokenAtom.reportWrite(value, super._token, () {
      super._token = value;
    });
  }

  late final _$_gqlTokenAtom = Atom(
    name: 'AuthBase._gqlToken',
    context: context,
  );

  String? get gqlToken {
    _$_gqlTokenAtom.reportRead();
    return super._gqlToken;
  }

  @override
  String? get _gqlToken => gqlToken;

  @override
  set _gqlToken(String? value) {
    _$_gqlTokenAtom.reportWrite(value, super._gqlToken, () {
      super._gqlToken = value;
    });
  }

  late final _$_isLoggedInAtom = Atom(
    name: 'AuthBase._isLoggedIn',
    context: context,
  );

  bool get isLoggedIn {
    _$_isLoggedInAtom.reportRead();
    return super._isLoggedIn;
  }

  @override
  bool get _isLoggedIn => isLoggedIn;

  @override
  set _isLoggedIn(bool value) {
    _$_isLoggedInAtom.reportWrite(value, super._isLoggedIn, () {
      super._isLoggedIn = value;
    });
  }

  late final _$_signInsAtom = Atom(name: 'AuthBase._signIns', context: context);

  int get signIns {
    _$_signInsAtom.reportRead();
    return super._signIns;
  }

  @override
  int get _signIns => signIns;

  @override
  set _signIns(int value) {
    _$_signInsAtom.reportWrite(value, super._signIns, () {
      super._signIns = value;
    });
  }

  late final _$_grantedScopesAtom = Atom(
    name: 'AuthBase._grantedScopes',
    context: context,
  );

  ObservableList<String> get grantedScopes {
    _$_grantedScopesAtom.reportRead();
    return super._grantedScopes;
  }

  @override
  ObservableList<String> get _grantedScopes => grantedScopes;

  @override
  set _grantedScopes(ObservableList<String> value) {
    _$_grantedScopesAtom.reportWrite(value, super._grantedScopes, () {
      super._grantedScopes = value;
    });
  }

  late final _$_closedOffersAtom = Atom(
    name: 'AuthBase._closedOffers',
    context: context,
  );

  @override
  Set<String> get _closedOffers {
    _$_closedOffersAtom.reportRead();
    return super._closedOffers;
  }

  @override
  set _closedOffers(Set<String> value) {
    _$_closedOffersAtom.reportWrite(value, super._closedOffers, () {
      super._closedOffers = value;
    });
  }

  late final _$_errorAtom = Atom(name: 'AuthBase._error', context: context);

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

  late final _$closeOfferAsyncAction = AsyncAction(
    'AuthBase.closeOffer',
    context: context,
  );

  @override
  Future<void> closeOffer(TwitchFeature feature) {
    return _$closeOfferAsyncAction.run(() => super.closeOffer(feature));
  }

  late final _$invalidateGqlTokenAsyncAction = AsyncAction(
    'AuthBase.invalidateGqlToken',
    context: context,
  );

  @override
  Future<void> invalidateGqlToken() {
    return _$invalidateGqlTokenAsyncAction.run(
      () => super.invalidateGqlToken(),
    );
  }

  late final _$fetchMissingGuestTokenAsyncAction = AsyncAction(
    'AuthBase.fetchMissingGuestToken',
    context: context,
  );

  @override
  Future<void> fetchMissingGuestToken() {
    return _$fetchMissingGuestTokenAsyncAction.run(
      () => super.fetchMissingGuestToken(),
    );
  }

  late final _$_initAsyncAction = AsyncAction(
    'AuthBase._init',
    context: context,
  );

  @override
  Future<void> _init() {
    return _$_initAsyncAction.run(() => super._init());
  }

  late final _$_loginAsyncAction = AsyncAction(
    'AuthBase._login',
    context: context,
  );

  @override
  Future<void> _login(
    String token, {
    required bool isPasted,
    required Future<void>? after,
  }) {
    return _$_loginAsyncAction.run(
      () => super._login(token, isPasted: isPasted, after: after),
    );
  }

  late final _$allowFeatureAsyncAction = AsyncAction(
    'AuthBase.allowFeature',
    context: context,
  );

  @override
  Future<bool> allowFeature(
    TwitchFeature feature, {
    required String token,
    Route<void>? loginPage,
  }) {
    return _$allowFeatureAsyncAction.run(
      () => super.allowFeature(feature, token: token, loginPage: loginPage),
    );
  }

  late final _$_signOutAsyncAction = AsyncAction(
    'AuthBase._signOut',
    context: context,
  );

  @override
  Future<bool> _signOut() {
    return _$_signOutAsyncAction.run(() => super._signOut());
  }

  late final _$AuthBaseActionController = ActionController(
    name: 'AuthBase',
    context: context,
  );

  @override
  Future<void> init() {
    final _$actionInfo = _$AuthBaseActionController.startAction(
      name: 'AuthBase.init',
    );
    try {
      return super.init();
    } finally {
      _$AuthBaseActionController.endAction(_$actionInfo);
    }
  }

  @override
  Future<void> login({required String token, bool isPasted = false}) {
    final _$actionInfo = _$AuthBaseActionController.startAction(
      name: 'AuthBase.login',
    );
    try {
      return super.login(token: token, isPasted: isPasted);
    } finally {
      _$AuthBaseActionController.endAction(_$actionInfo);
    }
  }

  @override
  Future<void> logout() {
    final _$actionInfo = _$AuthBaseActionController.startAction(
      name: 'AuthBase.logout',
    );
    try {
      return super.logout();
    } finally {
      _$AuthBaseActionController.endAction(_$actionInfo);
    }
  }

  @override
  String toString() {
    return '''
hasModeratorScopes: ${hasModeratorScopes},
headersTwitch: ${headersTwitch}
    ''';
  }
}
