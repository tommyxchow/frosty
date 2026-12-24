// The parts of .github/workflows/claude-review.yml that aren't Claude: `prepare`
// writes the files it reads, and `post` puts what it found on the PR.
import { execFileSync } from 'node:child_process';
import { appendFileSync, mkdirSync, writeFileSync } from 'node:fs';

const MAX_FINDINGS = 7;
const COMPARE_LIMIT = 300; // GitHub leaves out any files past this.
const BOT = 'github-actions[bot]';

// Hidden in each review: the commit it's about, then the contents it named as
// not looked at.
const marker = (ids) => `<!-- claude-review ${ids.join(' ')} -->`;
const MARKER = /^<!-- claude-review (\w+)[\w ]* -->/;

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

// An annotation like @observable would notify whoever has that name. In code
// too, since the text can be shaped so that GitHub doesn't see it as code.
const withoutMentions = (text) => text.replace(/@(?=\w)/g, '@\u200b');

/**
 * Builds the review GitHub is sent. Lines it would refuse go in the body.
 * `points` is what earlier reviews said.
 */
export function buildReview({ findings, files, head, points }) {
  const inDiff = new Set(
    files.flatMap((file) =>
      numberLines(file.patch).map(({ line }) => `${file.filename}:${line}`),
    ),
  );
  const kept = findings.slice(0, MAX_FINDINGS);
  const isInline = ({ path, line }) => inDiff.has(`${path}:${line}`);

  const commit = head.slice(0, 7);
  const count = `${kept.length} problem${kept.length === 1 ? '' : 's'}`;
  const summary = kept.length
    ? `Found ${count} in ${commit}${kept.length > 1 ? ', worst first' : ''}.`
    : `${points.length ? 'Nothing new' : 'No problems'} found in ${commit}.`;
  const unseen = files
    .filter(isUnseen)
    .filter(({ sha }) => !points.some(({ body }) => body.includes(sha)));
  const unseenNames = unseen.map(({ filename }) => `\`${filename}\``);
  const note = unseen.length ? ` Not looked at: ${unseenNames.join(', ')}.` : '';
  const rest = kept
    .filter((finding) => !isInline(finding))
    .map(({ path, line, problem }) => `- \`${path}:${line}\`: ${problem}`);
  const lines = [summary + note, ...(rest.length ? ['', ...rest] : [])];

  return {
    commit_id: head,
    event: 'COMMENT',
    body: `${marker([head, ...unseen.map(({ sha }) => sha)])}\n${withoutMentions(lines.join('\n'))}`,
    comments: kept.filter(isInline).map(({ path, line, problem }) => ({
      path,
      line,
      side: 'RIGHT',
      body: withoutMentions(problem),
    })),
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
  appendFileSync(process.env.GITHUB_OUTPUT, `head=${head}\n`);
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
