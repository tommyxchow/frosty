import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'cases.dart';

void main() {
  void rejects(String what, String json, String because) {
    test('a case file with $what is rejected', () {
      expect(
        () => parseCases(json, file: 'chat/some.json'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(startsWith('chat/some.json: '), contains(because)),
          ),
        ),
      );
    });
  }

  rejects('broken JSON', '[', 'not valid JSON');
  rejects('no list', '{}', 'must be a list');
  rejects('no cases', '[]', 'no cases');
  rejects('a case that is not an object', '[1]', 'case 0 is not an object');
  rejects('an unnamed case', '[{"given": 1, "then": 1}]', 'case 0 has no name');
  rejects(
    'a blank name',
    '[{"name": " ", "given": 1, "then": 1}]',
    'case 0 has no name',
  );
  rejects(
    'two cases of one name',
    '[{"name": "a", "given": 1, "then": 1}, {"name": "a", "given": 2, "then": 2}]',
    'two cases named "a"',
  );
  rejects('no given', '[{"name": "a", "then": 1}]', '"a" has no "given"');
  rejects('no then', '[{"name": "a", "given": 1}]', '"a" has no "then"');
  rejects(
    'an unknown field',
    '[{"name": "a", "given": 1, "then": 1, "than": 1}]',
    'unknown field "than"',
  );
  rejects(
    'a when that is not a list',
    '[{"name": "a", "given": 1, "when": 1, "then": 1}]',
    '"when" that is not a list',
  );
  rejects(
    'a bug that is not text',
    '[{"name": "a", "given": 1, "then": 1, "bug": true}]',
    '"bug" that is not text',
  );

  test('a case keeps everything written in it', () {
    final [full, short] = parseCases('''
      [
        {"name": "a", "given": 1, "when": [2], "then": 3, "note": "n", "bug": "b"},
        {"name": "b", "given": null, "then": null}
      ]''', file: 'chat/some.json');

    expect(
      [full.name, full.given, full.when, full.then, full.note, full.bug],
      [
        'a',
        1,
        [2],
        3,
        'n',
        'b',
      ],
    );
    expect([short.when, short.note, short.bug], [isEmpty, isNull, isNull]);
  });

  test('a failing case says its file, its name and its known bug', () async {
    final [c] = parseCases(
      '[{"name": "a", "given": 1, "then": 1, "bug": "should be 2"}]',
      file: 'chat/some.json',
    );

    for (final failure in [TestFailure('Expected: 2'), StateError('Boom')]) {
      await expectLater(
        naming(c, () => throw failure),
        throwsA(
          isA<TestFailure>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('chat/some.json: "a"'),
              contains('should be 2'),
              anyOf(contains('Expected: 2'), contains('Boom')),
            ),
          ),
        ),
      );
    }
  });

  test('every case file is run by some test', () {
    final tests = [
      for (final file in Directory('test').listSync(recursive: true))
        if (file is File && file.path.endsWith('_test.dart'))
          file.readAsStringSync(),
    ].join();

    final forgotten = [
      for (final file in Directory('test/cases').listSync(recursive: true))
        if (file is File && file.path.endsWith('.json'))
          if (file.path
                  .replaceAll(r'\', '/')
                  .replaceFirst('test/cases/', '')
                  .replaceFirst('.json', '')
              case final path when !tests.contains("'$path'"))
            path,
    ];
    expect(forgotten, isEmpty);
  });

  test('every known bug on a screen is acted out by some test', () {
    final acted = [
      for (final file in Directory('test').listSync(recursive: true))
        if (file is File && file.path.endsWith('_test.dart'))
          // A long name is written in pieces.
          file.readAsStringSync().replaceAll(RegExp(r"'\s*\n\s*'"), ''),
    ].join();

    for (final file in Directory('test/cases').listSync(recursive: true)) {
      if (!file.path.endsWith('known-bugs.json')) continue;
      final area = file.parent.uri.pathSegments.reversed.skip(1).first;
      for (final c in loadCases('$area/known-bugs')) {
        expect(c.bug, isNotNull, reason: '${c.file}: "${c.name}"');
        expect(acted, contains("'${c.name.replaceAll("'", r"\'")}'"));
      }
    }
  });
}
