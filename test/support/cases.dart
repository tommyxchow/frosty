/// Runs the shared cases in `test/cases/`. See `test/README.md`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// One shared case: what is given, what happens, and what follows from it.
class Case {
  Case._(this.file, Map<String, dynamic> json)
    : name = json['name'] as String,
      given = json['given'],
      when = json['when'] as List<dynamic>? ?? const [],
      then = json['then'],
      note = json['note'] as String?,
      bug = json['bug'] as String?;

  /// The file it came from, like `test/cases/chat/links.json`.
  final String file;
  final String name;
  final dynamic given;

  /// The ordered events or calls, or empty when the case has none.
  final List<dynamic> when;
  final dynamic then;
  final String? note;

  /// Set when the case records what the app does today although it looks wrong.
  final String? bug;

  String get _failureLabel =>
      '$file: "$name"${bug == null ? '' : '\nKnown bug, pinned as is: $bug'}';
}

/// Runs one test per case in `test/cases/[path].json`, named after the case.
void runCases(String path, FutureOr<void> Function(Case c) body) {
  group(path, () {
    for (final c in loadCases(path)) {
      test(c.name, () => naming(c, () => body(c)));
    }
  });
}

/// Like [runCases], for cases that need a widget tester or its fake clock.
void runWidgetCases(
  String path,
  Future<void> Function(WidgetTester tester, Case c) body,
) {
  group(path, () {
    for (final c in loadCases(path)) {
      testWidgets(c.name, (tester) => naming(c, () => body(tester, c)));
    }
  });
}

/// Runs the one case called [name] in `test/cases/[path].json`, for a story the
/// file tells in words and only [body] can act out.
void runWidgetCase(
  String path,
  String name,
  Future<void> Function(WidgetTester tester, Case c) body,
) {
  final c = loadCases(path).singleWhere(
    (c) => c.name == name,
    orElse: () => throw ArgumentError('$path has no case "$name"'),
  );
  testWidgets(name, (tester) => naming(c, () => body(tester, c)));
}

/// Reads and checks `test/cases/[path].json`.
List<Case> loadCases(String path) {
  final file = 'test/cases/$path.json';
  return parseCases(File(file).readAsStringSync(), file: file);
}

const _required = {'name', 'given', 'then'};
const _optional = {'when', 'note', 'bug'};

/// Parses the text of a case file, or throws a [FormatException] that says
/// which file and which case is wrong.
List<Case> parseCases(String text, {required String file}) {
  Never fail(String why) => throw FormatException('$file: $why');

  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException catch (e) {
    fail('is not valid JSON: ${e.message}');
  }
  if (json is! List) fail('must be a list of cases');
  if (json.isEmpty) fail('has no cases');

  final names = <String>{};
  return [
    for (final (index, entry) in json.indexed)
      () {
        if (entry is! Map<String, dynamic>) {
          fail('case $index is not an object');
        }
        final name = entry['name'];
        if (name is! String || name.trim().isEmpty) {
          fail('case $index has no name');
        }
        if (!names.add(name)) fail('has two cases named "$name"');

        for (final field in _required) {
          if (!entry.containsKey(field)) fail('"$name" has no "$field"');
        }
        for (final field in entry.keys) {
          if (!_required.contains(field) && !_optional.contains(field)) {
            fail('"$name" has an unknown field "$field"');
          }
        }
        if (entry.containsKey('when') && entry['when'] is! List) {
          fail('"$name" has a "when" that is not a list');
        }
        for (final field in ['note', 'bug']) {
          if (entry.containsKey(field) && entry[field] is! String) {
            fail('"$name" has a "$field" that is not text');
          }
        }
        return Case._(file, entry);
      }(),
  ];
}

/// Puts the file and the case at the top of whatever [body] throws.
Future<void> naming(Case c, FutureOr<void> Function() body) async {
  // Covers errors that never pass through here, like one from a timer.
  printOnFailure(c._failureLabel);
  try {
    await body();
  } on TestFailure catch (e, stack) {
    Error.throwWithStackTrace(
      TestFailure('${c._failureLabel}\n${e.message}'),
      stack,
    );
  } catch (e, stack) {
    Error.throwWithStackTrace(TestFailure('${c._failureLabel}\n$e'), stack);
  }
}
