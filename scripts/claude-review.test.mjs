import assert from 'node:assert/strict';
import { test } from 'node:test';

import {
  buildReview,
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

  // Nothing to review: only docs and generated files, or the same commit.
  assert.deepEqual(names(pickFiles({ files: [docs, generated] })), []);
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
});

test('comments on lines in the diff and keeps the rest in the body', () => {
  const build = (findings, isFirst = true) =>
    buildReview({ findings, files: [chat], head: 'abcdef1234', isFirst });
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
  assert.match(build([], false).body, /\nNothing new found in abcdef1\.$/);

  // An annotation outside code would notify whoever has that name.
  const [comment] = build([at(12, 'Add `@action` to it, @observable')]).comments;
  assert.equal(comment.body, 'Add `@action` to it, @\u200bobservable');
});
