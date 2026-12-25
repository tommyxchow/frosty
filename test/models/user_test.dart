import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/user.dart';

import '../support/cases.dart';

void main() {
  runCases('records/users', (c) {
    final user = UserTwitch.fromJson(c.given['reply']);
    expect({
      'id': user.id,
      'login': user.login,
      'displayName': user.displayName,
      'picture': user.profileImageUrl,
    }, c.then);
  });

  runCases('records/blocked-users', (c) {
    final user = UserBlockedTwitch.fromJson(c.given['reply']);
    expect({
      'id': user.userId,
      'login': user.userLogin,
      'displayName': user.displayName,
    }, c.then);
  });
}
