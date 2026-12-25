import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/events.dart';

import '../support/cases.dart';

void main() {
  runCases('records/seven-tv-events', (c) {
    final change = SevenTVEvent.fromJson(c.given['message']).d;
    expect({
      'kind': change.type,
      'by': change.body?.actor?.displayName,
      'added': change.body?.pushed?.map((each) => each.value?.name),
      'removed': change.body?.pulled?.map((each) => each.oldValue?.name),
      if (change.body?.renames case final renamed? when renamed.isNotEmpty)
        'renamed': {for (final each in renamed) each.from: each.to},
    }, c.then);
  });

  runCases('records/seven-tv-subscriptions', (c) {
    final message = SevenTVEvent(
      op: 35,
      d: SevenTVEventData(
        type: 'emote_set.update',
        condition: {'object_id': c.given['emoteSet']},
      ),
    );
    // Exactly this message, without empty extra fields.
    expect(jsonDecode(jsonEncode(message)), c.then['sent']);
  });
}
