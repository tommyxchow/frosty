import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/screens/home/stream_list/stream_list_store.dart';
import 'package:frosty/screens/home/top/categories/categories_store.dart';

import '../../support/cases.dart';
import '../../support/records.dart';
import '../../support/test_app.dart';
import 'home_support.dart';

void main() {
  runWidgetCases('home/lists', (tester, c) async {
    await _play(tester, c, (list, app) {
      return {
        'shown': list.shown,
        'message': list.message,
        'loading': list.loading,
        'more': list.more,
        'asked': app.asked,
      };
    });
  });

  runWidgetCases('home/followed', (tester, c) async {
    await _play(tester, c, (list, app) {
      final streams = list.streams!;
      return {
        'live': list.shown,
        'pinned': [for (final it in streams.allPinnedChannels) it.userName],
        'offline': [
          for (final it in streams.offlineChannels) it.broadcasterName,
        ],
        if (c.then['notFollowed'] != null)
          'notFollowed': [
            for (final it in streams.offlineChannels)
              if (it.followedAt == null) it.broadcasterName,
          ],
        'message': list.message,
        'loading': list.loading,
        'asked': app.asked,
      };
    });
  });

  testWidgets('a followed list that was closed asks for nothing more', (
    tester,
  ) async {
    await withApp(tester, (app) async {
      await app.signIn();
      app.twitchAnswers([
        {
          'asked': '/streams/followed?user_id=9001',
          'gives': <String, Object>{},
        },
      ]);
      final list = _List.open('followed', app).streams!;
      await tester.settle();
      list.dispose();

      app.settings.pinnedChannelIds = ['maple'];
      list.isOfflineChannelsExpanded = true;
      await tester.settle();
      expect(app.asked, ['/streams/followed?user_id=9001']);
    });
  });
}

/// Opens the list a case is about, does each step, and compares the outcome.
Future<void> _play(
  WidgetTester tester,
  Case c,
  Json Function(_List list, TestApp app) outcome,
) async {
  final given = c.given as Json;
  final name = given['list'] as String? ?? 'followed';
  await withApp(
    tester,
    settings: {'pinnedChannelIds': given['pinned'] ?? <String>[]},
    (app) async {
      final blocked = given['blocked'] as List? ?? [];
      if (name == 'followed' || blocked.isNotEmpty) {
        await app.signIn(
          blocked: [for (final it in blocked) blockedJson(it as String)],
        );
      }
      app.twitchAnswers(given['server'] as List);

      // An error nobody handles would end the test on the spot.
      final unhandled = <Object>[];
      final list = runZonedGuarded(
        () => _List.open(name, app),
        (error, _) => unhandled.add(error),
      )!;
      await tester.settle();

      for (final step in c.when.cast<Json>()) {
        if (step['after'] case final num time) await tester.after(time);
        if (step['server'] case final List<dynamic> answers) {
          app.twitchAnswers(answers);
        }
        if (step['do'] case final String action) list.perform(action);
        if (step['pins'] case final List<dynamic> pins) {
          app.settings.pinnedChannelIds = pins.cast<String>();
        }
        await tester.settle();
      }

      expect({
        ...outcome(list, app),
        if (unhandled.isNotEmpty) 'uncaught': unhandled.length,
      }, c.then);
    },
  );
}

/// The four lists of the home screen, spoken to in the same words.
class _List {
  _List._({this.streams, this.categories});

  factory _List.open(String name, TestApp app) {
    if (name == 'categories') {
      return _List._(
        categories: CategoriesStore(
          authStore: app.auth,
          twitchApi: app.twitchApi,
        ),
      );
    }
    final streams = ListStore(
      authStore: app.auth,
      settingsStore: app.settings,
      twitchApi: app.twitchApi,
      listType: switch (name) {
        'followed' => ListType.followed,
        'top' => ListType.top,
        'category' => ListType.category,
        _ => unknown(name),
      },
      categoryId: name == 'category' ? 'gardening' : null,
    );
    app.onClose(streams.dispose);
    return _List._(streams: streams);
  }

  final ListStore? streams;
  final CategoriesStore? categories;

  List<String> get shown => streams == null
      ? [for (final it in categories!.categories) it.name]
      : [for (final it in streams!.streams) it.userName];
  String? get message => streams == null ? categories!.error : streams!.error;
  bool get loading =>
      streams == null ? categories!.isLoading : streams!.isLoading;
  bool get more => streams == null ? categories!.hasMore : streams!.hasMore;

  void perform(String action) => switch (action) {
    'load more' => streams?.getStreams() ?? categories!.getCategories(),
    'refresh' => streams?.refreshStreams() ?? categories!.refreshCategories(),
    'open the offline channels' => streams!.isOfflineChannelsExpanded = true,
    'close the offline channels' => streams!.isOfflineChannelsExpanded = false,
    'load more offline channels' => streams!.getOfflineChannels(),
    _ => unknown(action),
  };
}
