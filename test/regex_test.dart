import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/constants.dart';
import 'package:frosty/models/irc.dart';
import 'package:frosty/utils.dart';

import 'support/cases.dart';

void main() {
  runCases('chat/links', (c) {
    expect(regexLink.hasMatch(c.given['word']), c.then['isLink']);
  });

  runCases('chat/emoji', (c) {
    expect(regexEmoji.hasMatch(c.given['character']), c.then['isEmoji']);
  });

  runCases('chat/names', (c) {
    expect(
      getReadableName(c.given['displayName'], c.given['login']),
      c.then['shown'],
    );
  });

  // The color picker looks up every name and would crash on a missing one.
  test('every chat color on offer has a color to show', () {
    expect(chatColorValues.keys, containsAll(chatColorNames));
  });
}
