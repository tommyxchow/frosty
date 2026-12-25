import 'package:flutter_test/flutter_test.dart';

import '../../../support/fake_web_view.dart';
import '../../../support/records.dart';
import '../../../support/test_app.dart';
import '../channel_screen.dart';

const _page =
    'https://player.twitch.tv/?channel=rowan&muted=false&parent=frosty';

void main() {
  List<String> pages(TestApp app) => [
    for (final page in app.phone.webViews.latest.loaded) '$page',
  ];

  testWidgets("the web player opens Twitch's page for the channel, and blanks "
      'it on the way out so the sound stops', (tester) async {
    await withApp(tester, settings: webPlayer, (app) async {
      final screen = ChannelScreen(tester, app);
      answerChannelInfo(app, stream: streamJson());
      await screen.open();
      expect(findWebView(), findsOneWidget);
      expect(pages(app), [_page]);

      await screen.goBack();
      expect(pages(app), [_page, 'about:blank']);
    });
  });

  testWidgets('with the video off the web player loads nothing until it is '
      'turned on', (tester) async {
    await withApp(tester, settings: {...webPlayer, 'showVideo': false}, (
      app,
    ) async {
      final screen = ChannelScreen(tester, app);
      answerChannelInfo(app, stream: streamJson());
      await screen.open();
      expect(findWebView(), findsNothing);
      expect(pages(app), isEmpty);

      app.settings.showVideo = true;
      await screen.settle();
      expect(findWebView(), findsOneWidget);
      expect(pages(app), [_page]);
    });
  });

  testWidgets('turning the video off blanks the page, and on loads it again', (
    tester,
  ) async {
    await withApp(tester, settings: webPlayer, (app) async {
      final screen = ChannelScreen(tester, app);
      answerChannelInfo(app, stream: streamJson());
      await screen.open();
      await screen.play();

      app.settings.showVideo = false;
      await screen.settle();
      expect(findWebView(), findsNothing);
      expect(pages(app), [_page, 'about:blank']);

      app.settings.showVideo = true;
      await screen.settle();
      expect(pages(app), [_page, 'about:blank', _page]);
    });
  });
}
