import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/utils/twitch_oauth_scopes.dart';

import '../support/cases.dart';

void main() {
  runCases('sign-in/permissions', (c) {
    final permissions = [...c.given['permissions'] as List].cast<String>();
    expect(
      missingTwitchScopes(
        granted: permissions,
        required: TwitchFeature.moderatorTools.scopes,
      ).isEmpty,
      c.then['moderatorTools'],
    );
    expect(
      unauthorizedDialogMessage(
        isLoggedIn: c.given['signedIn'] as bool,
        grantedScopes: permissions,
      ),
      c.then['message'],
    );
  });

  test('turning on moderator tools says what each permission is for', () {
    expect(
      enableModeratorToolsDialogMessage(),
      'Enable moderator tools to manage chat in channels you moderate:\n\n'
      '• View channels you moderate\n'
      '• Delete chat messages as a moderator\n'
      '• Timeout and ban users as a moderator\n\n'
      'You will be asked to authorize these permissions with Twitch.',
    );
  });
}
