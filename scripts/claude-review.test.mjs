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
  assert.deepEqual(pick({ since: { status: 'ahead', files: [auth, other] } }), [
    'lib/auth.dart',
  ]);
  // After a rebase the comparison can't be trusted, so it's the whole PR.
  assert.deepEqual(
    pick({ since: { status: 'diverged', files: [docs] } }),
    names([chat, auth]),
  );
  // GitHub stops the comparison at 300 files, so this PR's may be missing.
  const cut = { status: 'ahead', files: Array(300).fill(other) };
  assert.deepEqual(pick({ since: cut }), names([chat, auth]));
});

const finding = (line, changes) => ({
  path: 'lib/chat.dart',
  line,
  blocks: true,
  notice: 'Chat stops.',
  when: 'After a reconnect.',
  fix: 'Listen again.',
  ...changes,
});
const build = (findings, options) =>
  buildReview({
    findings,
    files: [chat],
    head: 'abcdef1234',
    points: [],
    ...options,
  });

test('comments on lines in the diff and keeps the rest in the body', () => {
  const review = build([finding(12), finding(99, { notice: 'Video stops.' })]);
  assert.equal(review.event, 'COMMENT');
  assert.equal(review.commit_id, 'abcdef1234');
  assert.deepEqual(review.comments, [
    {
      path: 'lib/chat.dart',
      line: 12,
      side: 'RIGHT',
      body: '**Chat stops.**\n\nAfter a reconnect.\n\nFix: Listen again.',
    },
  ]);
  // The verdict, then a line each. Only what has no comment is written out.
  assert.equal(
    review.body.split('\n').slice(1).join('\n'),
    `Don't merge abcdef1 yet: 2 problems to fix first.

- Chat stops.
- **Video stops.** After a reconnect. Fix: Listen again. (\`lib/chat.dart:99\`)`,
  );

  assert.equal(build(Array(30).fill(finding(12))).comments.length, 20);
  assert.match(build([]).body, /\nNo problems found in abcdef1\.$/);
  const later = build([], { points: [{ body: 'Breaks.' }] });
  assert.match(later.body, /\nNothing new found in abcdef1\.$/);
});

test('says whether to merge and lists the two levels apart', () => {
  const text = (findings, points = []) =>
    build(findings, { points }).body.split('\n').slice(1).join('\n');
  const small = finding(11, { blocks: false, notice: 'Icon is off.' });
  assert.equal(
    text([small, finding(12)]),
    `Don't merge abcdef1 yet: 1 problem to fix first, and 1 worth a look.

Fix before merging:

- Chat stops.

Worth a look:

- Icon is off.`,
  );
  assert.equal(
    text([small]),
    'Nothing blocks merging abcdef1, but 1 problem is worth a look.\n\n- Icon is off.',
  );
  // The cap never costs a problem that should hold the merge.
  assert.match(text([...Array(20).fill(small), finding(12)]), /Chat stops/);
  assert.match(
    text([small, small], [{ body: 'Breaks.' }]),
    /^Nothing new blocks merging abcdef1, but 2 problems are worth a look\.\n/,
  );
});

test('keeps the words from pinging anyone or changing the layout', () => {
  const words = {
    notice: 'Add @action **now',
    when: '``~~~`\n<!-- @observable List<String>',
    fix: '~~~\n@tommyxchow <details>',
  };
  const { body, comments } = build(
    [finding(12, words), finding(99, { ...words, path: 'lib/@action.dart' })],
    { files: [chat, { ...chat, filename: '@evil/x.lock', sha: 'aaa1' }] },
  );
  assert.match(body, /Not looked at/);
  for (const text of [comments[0].body, body.slice(body.indexOf('\n'))]) {
    assert.doesNotMatch(text, /@\w|<[a-z!/]|```|~~~/i);
  }
  assert.equal(comments[0].body.split('\n').length, 5);
  assert.match(comments[0].body, /^\*\*Add @\u200baction now\*\*\n/);

  // What GitHub would only turn into a name, a heading, or nothing later on.
  const say = (when) =>
    build([finding(12, { when })]).comments[0].body.split('\n\n')[1];
  for (const entity of ['&#64;', '&#x40;', '&commat;']) {
    assert.ok(say(`Hi ${entity}tommyxchow`).startsWith('Hi &\u200b'));
  }
  for (const split of ['&**#64;tommyxchow', '<**!-- gone -->']) {
    const { body } = build([finding(12, { notice: split })]).comments[0];
    assert.doesNotMatch(body, /&#|<!/);
  }
  assert.ok(say('@&#116;ommyxchow').startsWith('@\u200b&\u200b#'));
  for (const start of ['# Big', '[//]: # (gone)', '- a', '1. a', '> a']) {
    assert.equal(say(start), `\u200b${start}`);
  }
  assert.equal(say('a\n\nb\u202e\u200b'), 'a b');
  assert.equal(say('``\u200b` hides the fix'), 'hides the fix');
  assert.equal(
    say('Skips `android/**` when a && b.'),
    'Skips `android/**` when a && b.',
  );
});

test('offers a suggestion for exactly the lines it names', () => {
  const comment = (line, old, fresh) =>
    build([finding(line, { suggestion: { old, new: fresh } })]).comments[0];

  const one = comment(12, 'more', '  less');
  assert.match(one.body, /\n\n```suggestion\n {2}less\n```$/);
  assert.equal(one.line, 12);
  assert.equal(one.start_line, undefined);

  const two = comment(11, 'new\nmore\n', 'both\n');
  assert.match(two.body, /\n\n```suggestion\nboth\n```$/);
  assert.deepEqual(
    [two.start_line, two.start_side, two.line],
    [11, 'RIGHT', 12],
  );
  // Nothing in place of the lines deletes them.
  assert.match(comment(12, 'more', '').body, /\n\n```suggestion\n```$/);

  const wordsOnly = finding(12);
  const plainBody = build([wordsOnly]).comments[0].body;
  for (const [line, old, fresh] of [
    [12, 'mroe', 'less'], // not what the diff says
    [12, 'new', 'less'], // not where the comment is
    [11, 'keep\nnew', 'less'], // a removed line in between
    [11, 'keep\nold\nnew', 'less'], // the same, naming the removed line
    [13, 'end\nb', 'less'], // across a gap in the diff
    [12, 'more', 'more'], // no change
    [12, 'more', Array(11).fill('a').join('\n')], // not small
  ]) {
    const { body, start_line } = comment(line, old, fresh);
    assert.equal(body, plainBody, `${old} -> ${fresh}`);
    assert.equal(start_line, undefined);
  }
});

test('drops a suggestion when repeated lines fit in two places', () => {
  const lines = ['x', 'y', 'x', 'y', 'x'].map((text) => `+${text}`);
  const twice = { ...chat, patch: ['@@ -0,0 +1,5 @@', ...lines].join('\n') };
  const suggestion = { old: 'x\ny\nx', new: 'z' };
  const at = (line) =>
    build([finding(line, { suggestion })], { files: [twice] }).comments[0];
  assert.match(at(3).body, /Fix: Listen again\.$/);
  assert.deepEqual([at(1).start_line, at(1).line], [1, 3]);
});

test('drops a suggestion that runs past the end of the diff', () => {
  const cut = { ...chat, patch: '@@ -1 +1 @@\n-old\n+new' };
  const suggestion = { old: 'new\nmore', new: 'less' };
  const review = build([finding(1, { suggestion })], { files: [cut] });
  assert.match(review.comments[0].body, /Fix: Listen again\.$/);
});

test('drops a suggestion that could end its block, ping, or hide something', () => {
  for (const fresh of [
    'a\n```\nHi',
    '   ````',
    '/// ```dart',
    '@tommyxchow',
    '  @override',
    'less\r```',
    'admin\u202e',
    'le\u200bss',
    'le\u3164ss',
    'less\u0007',
    '\u00a0less',
    'le\u2800ss',
  ]) {
    const { body } = build([
      finding(12, { suggestion: { old: 'more', new: fresh } }),
    ]).comments[0];
    assert.match(body, /Fix: Listen again\.$/, JSON.stringify(fresh));
  }
  // An @ that names nobody, and a tab, are ordinary code.
  const { body } = build([
    finding(12, { suggestion: { old: 'more', new: "\tsplit('@')" } }),
  ]).comments[0];
  assert.match(body, /```suggestion\n\tsplit\('@'\)\n```$/);
});

test('names a lockfile or binary nobody looked at, again if it changes', () => {
  const files = [
    chat,
    docs,
    { filename: 'web/pnpm-lock.yaml', status: 'modified', patch, sha: 'aaa1' },
    { filename: 'web/bun.lock', status: 'modified', patch, sha: 'ccc1' },
    { filename: 'gradle-wrapper.jar', status: 'modified', sha: 'bbb1' },
    { filename: 'lib/moved.dart', status: 'renamed' },
  ];
  const body = (points, changed = files) =>
    buildReview({ findings: [], files: changed, head: 'abcdef1', points }).body;
  const first = body([]);
  assert.match(
    first,
    / Not looked at: `web\/pnpm-lock\.yaml`, `web\/bun\.lock`, `gradle-wrapper\.jar`\.$/,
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
    findings: [finding(99)],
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
  assert.match(points[0].body, /Chat stops\.\*\* .*`lib\/chat\.dart:99`/);
  assert.equal(points[1].body, 'Leaks.');
});
