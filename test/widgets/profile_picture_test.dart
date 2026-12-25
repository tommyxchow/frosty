import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/widgets/profile_picture.dart';
import 'package:material_ui/material_ui.dart';

import '../support/records.dart';
import '../support/test_app.dart';
import 'fake_images.dart';

const _users = 'https://api.twitch.tv/helix/users';

// The app remembers pictures until it closes, so each test has its own people.
void _hasUser(TestApp app, String login, {Duration? after}) {
  app.http.mock.onGet(
    _users,
    queryParameters: {'login': login},
    (server) => server.reply(
      200,
      reply([userJson(id: 'picture-of-$login', name: login)]),
      delay: after,
    ),
  );
}

Widget _pictures(List<String> logins) => Scaffold(
  body: Column(
    children: [for (final login in logins) ProfilePicture(userLogin: login)],
  ),
);

void main() {
  testWidgets('a picture shows once Twitch says where it is', (tester) async {
    await withImages(tester, (app, images) async {
      _hasUser(app, 'aspen');
      await app.show(_pictures(['aspen']));
      expect(FakeImages.shown, findsNothing);
      await images.waitFor(1);
      expect(images.downloads, ['https://example.com/picture-of-aspen.png']);
    });
  });

  testWidgets('a person shown in many places is looked up once', (
    tester,
  ) async {
    await withImages(tester, (app, images) async {
      _hasUser(app, 'birch');
      await app.show(_pictures(['birch', 'birch', 'birch']));
      await images.waitFor(3);
      expect(app.http.requestsTo(_users), hasLength(1));

      // Later, on another screen.
      await app.show(const Scaffold());
      await app.show(_pictures(['birch']));
      await images.waitFor(1);
      expect(app.http.requestsTo(_users), hasLength(1));
    });
  });

  testWidgets('a person who cannot be looked up has no picture, and is looked '
      'up again next time', (tester) async {
    await withImages(tester, (app, images) async {
      app.http.mock.onGet(
        _users,
        queryParameters: {'login': 'cedar'},
        (server) => server.reply(200, reply([])),
      );
      await app.show(_pictures(['cedar']));
      await tester.pumpUntil(
        () => app.http.requestsTo(_users).isNotEmpty,
        waitingFor: 'the look-up',
      );
      await tester.pump(const Duration(seconds: 1));
      expect(FakeImages.shown, findsNothing);
      expect(images.downloads, isEmpty);

      _hasUser(app, 'cedar');
      await app.show(const Scaffold());
      await app.show(_pictures(['cedar']));
      await images.waitFor(1);
    });
  });

  testWidgets('when the person changes, the old picture goes before the new '
      'person is found', (tester) async {
    await withImages(tester, (app, images) async {
      _hasUser(app, 'hazel');
      _hasUser(app, 'linden', after: const Duration(seconds: 3));
      await app.show(_pictures(['hazel']));
      await images.waitFor(1);

      await app.show(_pictures(['linden']));
      await tester.pump(const Duration(seconds: 2));
      expect(FakeImages.shown, findsNothing);
      expect(images.downloads, ['https://example.com/picture-of-hazel.png']);

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpUntil(
        () => images.downloads.length == 2,
        waitingFor: 'the new picture',
      );
      expect(images.downloads.last, contains('picture-of-linden'));
    });
  });

  testWidgets('people shown together are looked up in one request, and one who '
      'is gone has no picture', (tester) async {
    await withImages(tester, (app, images) async {
      app.http.mock.onGet(
        _users,
        queryParameters: {
          'login': ['maple', 'nobody', 'willow'],
        },
        (server) => server.reply(
          200,
          reply([
            userJson(id: 'picture-of-willow', name: 'willow'),
            userJson(id: 'picture-of-maple', name: 'maple'),
          ]),
        ),
      );
      await app.show(_pictures(['maple', 'nobody', 'willow']));
      await images.waitFor(2);
      expect(app.http.requestsTo(_users), hasLength(1));
      expect(images.downloads, [
        'https://example.com/picture-of-maple.png',
        'https://example.com/picture-of-willow.png',
      ]);
    });
  });
}
