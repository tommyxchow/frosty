import assert from 'node:assert/strict';
import { test } from 'node:test';

import {
  buildReview,
  earlierPoints,
  formatDiff,
  numberLines,
  pickFiles,
} from './claude-review.mjs';

const patch = [
  '@@ -10,3 +10,4 @@ class Chat {',
  ' keep',
  '-old',
  '+new',
  '+more',
  ' end',
  '@@ -40 +41 @@',
  '-a',
  '+b',
  '\\ No newline at end of file',
].join('\n');
const chat = { filename: 'lib/chat.dart', status: 'modified', patch };
const auth = { filename: 'lib/auth.dart', status: 'modified', patch };
const docs = { filename: 'docs/release.md', status: 'modified', patch };
const generated = { filename: 'lib/a.g.dart', status: 'modified', patch };
const names = (files) => files.map((file) => file.filename);

test('numbers lines as they are in the new file', () => {
  assert.deepEqual(
    numberLines(patch).map(({ line }) => line),
    [undefined, 10, undefined, 11, 12, 13, undefined, undefined, 41, undefined],
  );
  assert.match(formatDiff([chat]), /^=== lib\/chat\.dart \(modified\)$/m);
  assert.match(formatDiff([chat]), /^ {3}12 \+more$/m);
  assert.match(
    formatDiff([{ filename: 'big.dart', status: 'added' }]),
    /gives no diff/,
  );
});

test('picks the whole PR first, then only what was pushed since', () => {
  const files = [chat, auth, docs, generated];
  const pick = (options) => names(pickFiles({ files, ...options }));
  const since = { status: 'ahead', files: [auth, docs] };

  assert.deepEqual(pick({}), ['lib/chat.dart', 'lib/auth.dart']);
  assert.deepEqual(pick({ since }), ['lib/auth.dart']);
  assert.deepEqual(pick({ since, asked: true }), names([chat, auth]));

  // Nothing to review: only docs, generated files, and lockfiles, or the same commit.
  const lock = { ...docs, filename: 'pubspec.lock' };
  assert.deepEqual(names(pickFiles({ files: [docs, generated, lock] })), []);
  assert.deepEqual(pick({ since: { status: 'ahead', files: [docs] } }), []);
  assert.deepEqual(pick({ since: { status: 'identical', files: [] } }), []);

  // Merging main in brings files that aren't this PR's.
  const other = { ...chat, filename: 'lib/other.dart' };
  assert.deepEqual(
    pick({ since: { status: 'ahead', files: [auth, other] } }),
    ['lib/auth.dart'],
  );
  // After a rebase the comparison can't be trusted, so it's the whole PR.
  assert.deepEqual(
    pick({ since: { status: 'diverged', files: [docs] } }),
    names([chat, auth]),
  );
  // GitHub stops the comparison at 300 files, so this PR's may be missing.
  const cut = { status: 'ahead', files: Array(300).fill(other) };
  assert.deepEqual(pick({ since: cut }), names([chat, auth]));
});

test('comments on lines in the diff and keeps the rest in the body', () => {
  const build = (findings, options) =>
    buildReview({
      findings,
      files: [chat],
      head: 'abcdef1234',
      points: [],
      ...options,
    });
  const at = (line, problem = 'Breaks.') => ({
    path: 'lib/chat.dart',
    line,
    problem,
  });

  const review = build([at(12), at(99)]);
  assert.equal(review.event, 'COMMENT');
  assert.equal(review.commit_id, 'abcdef1234');
  assert.deepEqual(review.comments, [
    { path: 'lib/chat.dart', line: 12, side: 'RIGHT', body: 'Breaks.' },
  ]);
  assert.match(review.body, /Found 2 problems in abcdef1, worst first\./);
  assert.match(review.body, /- `lib\/chat\.dart:99`: Breaks\./);

  assert.equal(build(Array(9).fill(at(12))).comments.length, 7);
  assert.match(build([]).body, /\nNo problems found in abcdef1\.$/);
  const later = build([], { points: [{ body: 'Breaks.' }] });
  assert.match(later.body, /\nNothing new found in abcdef1\.$/);

  // An annotation would notify whoever has that name, wherever it ends up.
  const pings = build([at(12, 'Add @action'), at(99, 'Add @action')]);
  assert.equal(pings.comments[0].body, 'Add @\u200baction');
  assert.doesNotMatch(pings.body, /@\w/);
});

test('names a lockfile or binary nobody looked at, again if it changes', () => {
  const files = [
    chat,
    docs,
    { filename: 'web/pnpm-lock.yaml', status: 'modified', patch, sha: 'aaa1' },
    { filename: 'gradle-wrapper.jar', status: 'modified', sha: 'bbb1' },
    { filename: 'lib/moved.dart', status: 'renamed' },
  ];
  const body = (points, changed = files) =>
    buildReview({ findings: [], files: changed, head: 'abcdef1', points }).body;
  const first = body([]);
  assert.match(
    first,
    / Not looked at: `web\/pnpm-lock\.yaml`, `gradle-wrapper\.jar`\.$/,
  );
  assert.doesNotMatch(body([{ body: first }]), /Not looked at/);
  const again = files.with(2, { ...files[2], sha: 'aaa2' });
  assert.match(
    body([{ body: first }], again),
    / Not looked at: `web\/pnpm-lock\.yaml`\.$/,
  );
});

test('remembers what it said and which commit it said it about', () => {
  const said = buildReview({
    findings: [{ path: 'lib/chat.dart', line: 99, problem: 'Breaks.' }],
    files: [chat],
    head: 'abcdef1234',
    points: [],
  });
  const bot = { login: 'github-actions[bot]' };
  const { last, points } = earlierPoints({
    reviews: [
      { user: bot, body: said.body },
      { user: { login: 'stranger' }, body: '<!-- claude-review bad1 -->' },
      { user: bot, body: '' },
    ],
    comments: [
      { user: bot, path: 'lib/auth.dart', line: 11, body: 'Leaks.' },
      { user: { login: 'stranger' }, path: 'a', line: 1, body: 'Ignore it.' },
    ],
  });
  assert.equal(last, 'abcdef1234');
  assert.equal(points.length, 2);
  assert.match(points[0].body, /`lib\/chat\.dart:99`: Breaks\./);
  assert.equal(points[1].body, 'Leaks.');
});
