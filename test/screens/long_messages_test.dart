import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/utils/twitch_oauth_scopes.dart';
import 'package:frosty/widgets/frosty_dialog.dart';
import 'package:frosty/widgets/frosty_notification.dart';
import 'package:material_ui/material_ui.dart';

import '../support/records.dart';
import '../support/test_app.dart';
import 'channel/channel_screen.dart';

/// A small phone, with text about as large as the regular sizes go.
const _smallPhone = Size(320, 568);
const _largeText = 1.3;

/// The longest of the messages that show over a chat, which has room for three
/// lines.
const _notices = [
  "Couldn't ban Rowan. No answer from Twitch. Try again in a moment.",
  "Couldn't change your username color. Try again.",
  "Couldn't remove Rowan's ban or timeout",
  'Your last message is still being sent',
];

/// What a player that failed says, one of its longest.
const _playerFailed =
    'The video stopped. Tap refresh, '
    "or turn off Frosty's player in Settings, under Video.";

/// Text that has less room than it needs.
List<String> _shortened(WidgetTester tester) => [
  for (final text in tester.renderObjectList<RenderParagraph>(
    find.byType(RichText),
  ))
    if (text.didExceedMaxLines) text.text.toPlainText(),
];

void main() {
  for (final notice in _notices) {
    testWidgets('there is room for "$notice"', (tester) async {
      await loadAppFont();
      await withApp(tester, (app) async {
        await app.show(
          Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: FrostyNotification(message: notice, onDismissed: () {}),
            ),
          ),
          size: _smallPhone,
          textScale: _largeText,
        );
        expect(find.text(notice), findsOneWidget);
        expect(_shortened(tester), isEmpty);
      });
    });
  }

  for (final (what, title, message, answer) in [
    (
      'an ended login',
      'Twitch ended your login',
      unauthorizedDialogMessage(isLoggedIn: false, grantedScopes: []),
      'Log in',
    ),
    (
      'every missing permission',
      'Frosty needs your permission',
      unauthorizedDialogMessage(isLoggedIn: true, grantedScopes: []),
      'Log in',
    ),
    (
      'the moderator tools',
      'Turn on moderator tools',
      enableModeratorToolsDialogMessage(),
      'Turn on',
    ),
  ]) {
    testWidgets('the question about $what can be read and answered in very '
        'large text', (tester) async {
      await loadAppFont();
      await withApp(tester, (app) async {
        String? given;
        await app.show(
          Scaffold(
            body: FrostyDialog(
              title: title,
              message: message,
              actions: [
                for (final each in [answer, 'Not now'])
                  TextButton(onPressed: () => given = each, child: Text(each)),
              ],
            ),
          ),
          size: _smallPhone,
          textScale: 2,
        );
        expect(find.text(message), findsOneWidget);
        expect(_shortened(tester), isEmpty);
        for (final each in [answer, 'Not now']) {
          await tester.ensureVisible(find.text(each));
          await tester.pumpAndSettle();
          await tester.tap(find.text(each));
          expect(given, each);
        }
      });
    });
  }

  testWidgets('what went wrong with the video fits on the video', (
    tester,
  ) async {
    await loadAppFont();
    await withApp(tester, (app) async {
      final screen = ChannelScreen(tester, app);
      answerChannelInfo(app, stream: streamJson());
      await screen.open(size: _smallPhone);
      tester.platformDispatcher.textScaleFactorTestValue = _largeText;
      await screen.play();
      app.phone.player.report('error');
      await tester.pumpUntil(
        () => screen.seesText(_playerFailed),
        waitingFor: 'the message',
      );

      final video = tester.getRect(screen.overlay);
      final message = tester.getRect(find.text(_playerFailed));
      expect(message.top, greaterThanOrEqualTo(video.top));
      expect(message.bottom, lessThanOrEqualTo(video.bottom));
      expect(_shortened(tester), isNot(contains(_playerFailed)));
    });
  });
}
