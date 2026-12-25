// The parts of .github/workflows/claude-review.yml that aren't Claude: `prepare`
// writes the files it reads, and `post` puts what it found on the PR.
import { execFileSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import {
  appendFileSync,
  mkdirSync,
  readFileSync,
  writeFileSync,
} from 'node:fs';

// Only a backstop. How many to report is set in .github/claude-review.md.
const MAX_FINDINGS = 20;
const MAX_SUGGESTION_LINES = 10;
const COMPARE_LIMIT = 300; // GitHub leaves out any files past this.
const BOT = 'github-actions[bot]';

// Hidden in each review: the commit it's about, then the contents it named as
// not looked at.
const marker = (ids) => `<!-- claude-review ${ids.join(' ')} -->`;
const MARKER = /^<!-- claude-review (\w+)[\w ]* -->/;

// `.lock` covers bun.lock. Older PRs still have a pnpm-lock.yaml.
const LOCKFILE = /(\.(lock|resolved)|(^|\/)pnpm-lock\.yaml)$/;
// Docs, generated files, and images.
const NOTHING_TO_REVIEW =
  /(\.(md|txt|g\.dart|png|jpe?g|gif|webp|webm|svg|ico|ttf|otf)|(^|\/)LICENSE)$/;

const isReviewable = ({ filename }) =>
  !LOCKFILE.test(filename) && !NOTHING_TO_REVIEW.test(filename);
export const reviewable = (files) => files.filter(isReviewable);

// What could hide something and Claude never saw: lockfiles, and files GitHub
// gives no diff for, like a binary.
const isUnseen = (file) =>
  LOCKFILE.test(file.filename) ||
  (isReviewable(file) && !file.patch && file.status !== 'renamed');

/** Splits a patch into its lines, with each one's number in the new file. */
export function numberLines(patch = '') {
  let next = 0;
  return patch.split('\n').map((text) => {
    const hunk = text.match(/^@@ -\S+ \+(\d+)/);
    if (hunk) next = Number(hunk[1]);
    return { text, line: /^[+ ]/.test(text) ? next++ : undefined };
  });
}

export const formatDiff = (files) =>
  files
    .map(({ filename, status, patch }) => {
      const lines = patch
        ? numberLines(patch).map(
            ({ line, text }) => `${String(line ?? '').padStart(5)} ${text}`,
          )
        : ['(GitHub gives no diff for this file)'];
      return [`=== ${filename} (${status})`, ...lines].join('\n');
    })
    .join('\n\n');

/**
 * Picks what this run reviews: the whole PR when someone asked or it's the
 * first time, otherwise only what was pushed since the last review.
 * `since` is GitHub's comparison of that review's commit with the head.
 */
export function pickFiles({ files, asked, since }) {
  if (asked || since?.status === 'identical') {
    return asked ? reviewable(files) : [];
  }
  // A rebase makes the comparison include other people's work.
  if (since?.status !== 'ahead' || since.files.length >= COMPARE_LIMIT) {
    return reviewable(files);
  }
  const inPr = new Set(files.map((file) => file.filename));
  return reviewable(since.files).filter((file) => inPr.has(file.filename));
}

/** Finds what earlier reviews said, and the commit the last one was about. */
export function earlierPoints({ reviews, comments }) {
  const isOurs = ({ user }) => user?.login === BOT;
  const past = reviews.filter((r) => isOurs(r) && MARKER.test(r.body));
  return {
    last: past.at(-1)?.body.match(MARKER)[1],
    points: [
      ...past.map(({ body }) => ({ body })),
      ...comments
        .filter(isOurs)
        .map(({ path, line, body }) => ({ path, line, body })),
    ],
  };
}

const HIDDEN = '\\p{C}\\p{Default_Ignorable_Code_Point}\\u2800';

/**
 * Makes one plain paragraph of the model's words. An invisible space after each
 * @ keeps an annotation like @observable from notifying whoever has that name,
 * and does the same to HTML, to entities (&#64; is an @), and to a heading or
 * list at the start. It goes in code too, since the text can be shaped so that
 * GitHub doesn't see it as code.
 */
const plain = (text) =>
  text
    .replace(/\s+/g, ' ')
    .replace(new RegExp(`[${HIDDEN}]`, 'gu'), '')
    .replace(/(`|~)\1{2,}/g, ' ') // A gap, so what's left can't join up.
    .trim()
    .replace(/@|<(?=[a-z!/?])|&(?=[a-z#])/gi, '$&\u200b')
    .replace(/^(?=[#>\-+*[]|\d+[.)])/, '\u200b');

// Its own ** goes first, so that nothing joins up after the escaping.
const bold = (text) => `**${plain(text.replaceAll('**', ' '))}**`;

// What a suggestion can't hold, since it goes into the code as it is: a fence,
// which would end the block early, an @name, and characters nobody can see.
const UNSAFE = new RegExp(`\`\`\`|@\\w|(?![\\n\\t ])[${HIDDEN}\\p{Z}]`, 'u');

/**
 * Finds the lines a suggestion replaces, or nothing when it isn't safe to
 * offer. `old` has to match the diff exactly, or pressing the button would
 * replace something other than what Claude meant.
 */
export function placeSuggestion({ line, suggestion }, patch) {
  if (!suggestion || UNSAFE.test(suggestion.new)) return undefined;
  const [before, after] = [suggestion.old, suggestion.new].map((text) =>
    text.replace(/\n$/, ''),
  );
  const old = before.split('\n');
  const longest = Math.max(old.length, after.split('\n').length);
  if (before === after || longest > MAX_SUGGESTION_LINES) return undefined;

  const lines = numberLines(patch);
  const starts = [...lines.keys()].filter((i) => {
    const range = lines.slice(i, i + old.length);
    return (
      range.length === old.length &&
      range.some((entry) => entry.line === line) &&
      range.every(
        (entry, j) =>
          entry.line !== undefined && entry.text.slice(1) === old[j],
      )
    );
  });
  // With repeated lines there's no telling which ones it meant.
  if (starts.length !== 1) return undefined;
  const from = lines[starts[0]].line;
  return {
    from,
    to: from + old.length - 1,
    block: ['```suggestion', ...(after ? [after] : []), '```'].join('\n'),
  };
}

function buildComment(finding, patch) {
  const { path, line, notice, when, fix } = finding;
  const words = [bold(notice), plain(when), `Fix: ${plain(fix)}`];
  const placed = placeSuggestion(finding, patch);
  return {
    path,
    ...(placed && placed.from < placed.to
      ? { start_line: placed.from, start_side: 'RIGHT' }
      : {}),
    line: placed?.to ?? line,
    side: 'RIGHT',
    body: [...words, ...(placed ? [placed.block] : [])].join('\n\n'),
  };
}

const problems = (count) => `${count} problem${count === 1 ? '' : 's'}`;

/** Says in one sentence whether to merge. `again` is for a later review. */
function verdict({ first, later, commit, again }) {
  if (first) {
    const rest = later ? `, and ${later} worth a look` : '';
    return `Don't merge ${commit} yet: ${problems(first)} to fix first${rest}.`;
  }
  const nothing = again ? 'Nothing new' : 'Nothing';
  if (later) {
    const them = `${problems(later)} ${later === 1 ? 'is' : 'are'}`;
    return `${nothing} blocks merging ${commit}, but ${them} worth a look.`;
  }
  return `${again ? nothing : 'No problems'} found in ${commit}.`;
}

/**
 * Builds the review GitHub is sent. A finding on a line GitHub would refuse is
 * written out in the body. `points` is what earlier reviews said.
 */
export function buildReview({ findings, files, head, points }) {
  const patches = new Map(files.map((file) => [file.filename, file.patch]));
  const isInline = ({ path, line }) =>
    numberLines(patches.get(path)).some((entry) => entry.line === line);

  // Claude gives them worst first, and that order holds within each level.
  const kept = [...findings]
    .sort((a, b) => Number(b.blocks) - Number(a.blocks))
    .slice(0, MAX_FINDINGS);
  const first = kept.filter(({ blocks }) => blocks);
  const later = kept.filter(({ blocks }) => !blocks);
  const list = (some) =>
    some
      .map((finding) => {
        const { path, line, notice, when, fix } = finding;
        if (isInline(finding)) return `- ${plain(notice)}`;
        return `- ${bold(notice)} ${plain(when)} Fix: ${plain(fix)} (\`${plain(path)}:${line}\`)`;
      })
      .join('\n');
  const lists =
    first.length && later.length
      ? ['Fix before merging:', list(first), 'Worth a look:', list(later)]
      : [list(kept)];
  const unseen = files
    .filter(isUnseen)
    .filter(({ sha }) => !points.some(({ body }) => body.includes(sha)));
  const unseenNames = unseen.map(({ filename }) => `\`${plain(filename)}\``);
  const note = unseen.length ? `Not looked at: ${unseenNames.join(', ')}.` : '';
  const opening = verdict({
    first: first.length,
    later: later.length,
    commit: head.slice(0, 7),
    again: points.length > 0,
  });
  const body = kept.length
    ? [opening, ...lists, ...(note ? [note] : [])].join('\n\n')
    : [opening, note].join(' ').trim();

  return {
    commit_id: head,
    event: 'COMMENT',
    body: `${marker([head, ...unseen.map(({ sha }) => sha)])}\n${body}`,
    comments: kept
      .filter(isInline)
      .map((finding) => buildComment(finding, patches.get(finding.path))),
  };
}

function gh(path, { args = [], input } = {}) {
  const url = `repos/${process.env.GITHUB_REPOSITORY}/${path}`;
  const output = execFileSync('gh', ['api', url, ...args], {
    input,
    encoding: 'utf8',
    maxBuffer: 2 ** 28,
  });
  return JSON.parse(output);
}

const list = (path) =>
  gh(`${path}?per_page=100`, { args: ['--paginate', '--slurp'] }).flat();

const readEarlier = (pr) =>
  earlierPoints({
    reviews: list(`${pr}/reviews`),
    comments: list(`${pr}/comments`),
  });

function compare(from, to) {
  try {
    return gh(`compare/${from}...${to}`);
  } catch {
    return undefined; // A force push can remove the commit we reviewed.
  }
}

function prepare() {
  const skip = (why) => console.log(`::notice::Claude review skipped: ${why}`);
  if (process.env.HAS_CLAUDE_TOKEN !== 'true') {
    return skip("the CLAUDE_CODE_OAUTH_TOKEN secret isn't set.");
  }

  const pr = `pulls/${process.env.PR}`;
  const head = gh(pr).head.sha;
  const { last, points } = readEarlier(pr);
  const files = pickFiles({
    files: list(`${pr}/files`),
    asked: process.env.GITHUB_EVENT_NAME === 'issue_comment',
    since: last && compare(last, head),
  });
  if (!files.length) return skip('nothing to review in this change.');

  mkdirSync('review-input', { recursive: true });
  writeFileSync('review-input/diff.txt', formatDiff(files));
  writeFileSync('review-input/earlier.json', JSON.stringify(points, null, 2));
  // The end marker is random so that no line of the file can pass for it.
  const instructions = readFileSync('.github/claude-review.md', 'utf8');
  const end = randomUUID();
  appendFileSync(
    process.env.GITHUB_OUTPUT,
    `head=${head}\ninstructions<<${end}\n${instructions}\n${end}\n`,
  );
}

function post() {
  const pr = `pulls/${process.env.PR}`;
  const { findings } = JSON.parse(process.env.FINDINGS);
  const { points } = readEarlier(pr);
  const build = (files) =>
    buildReview({ findings, files, head: process.env.HEAD, points });
  const send = (review) =>
    gh(`${pr}/reviews`, {
      args: ['--input', '-'],
      input: JSON.stringify(review),
    });
  try {
    send(build(list(`${pr}/files`)));
  } catch {
    // The PR moved on, so GitHub refused a line or the commit. Keep the words.
    send({ ...build([]), commit_id: undefined });
  }
}

const command = { prepare, post }[process.argv[2]];
if (command) command();
