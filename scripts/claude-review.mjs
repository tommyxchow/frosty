// The parts of .github/workflows/claude-review.yml that aren't Claude: `prepare`
// writes the files it reads, and `post` puts what it found on the PR.
import { execFileSync } from 'node:child_process';
import { appendFileSync, mkdirSync, writeFileSync } from 'node:fs';

const MAX_FINDINGS = 7;
const MARKER = '<!-- claude-review -->';
const BOT = 'github-actions[bot]';

// Docs, generated files, lockfiles, and binaries.
const NOTHING_TO_REVIEW =
  /(\.(md|txt|g\.dart|lock|resolved|png|jpe?g|gif|webp|webm|svg|ico|ttf|otf)|(^|\/)(LICENSE|pnpm-lock\.yaml))$/;

export const reviewable = (files) =>
  files.filter((file) => !NOTHING_TO_REVIEW.test(file.filename));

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
  if (since?.status !== 'ahead') return reviewable(files);
  const inPr = new Set(files.map((file) => file.filename));
  return reviewable(since.files).filter((file) => inPr.has(file.filename));
}

// An @ in code, like @observable, would notify whoever has that name.
const withoutMentions = (text) =>
  text.replace(/(`+)[\s\S]*?\1|@(?=\w)/g, (match) =>
    match === '@' ? '@\u200b' : match,
  );

/** Builds the review GitHub is sent. Lines it would refuse go in the body. */
export function buildReview({ findings, files, head, isFirst }) {
  const inDiff = new Set(
    files.flatMap((file) =>
      numberLines(file.patch).map(({ line }) => `${file.filename}:${line}`),
    ),
  );
  const kept = findings
    .slice(0, MAX_FINDINGS)
    .map((finding) => ({ ...finding, body: withoutMentions(finding.problem) }));
  const isInline = ({ path, line }) => inDiff.has(`${path}:${line}`);

  const commit = head.slice(0, 7);
  const count = `${kept.length} problem${kept.length === 1 ? '' : 's'}`;
  const summary = kept.length
    ? `Found ${count} in ${commit}${kept.length > 1 ? ', worst first' : ''}.`
    : `${isFirst ? 'No problems' : 'Nothing new'} found in ${commit}.`;
  const rest = kept
    .filter((finding) => !isInline(finding))
    .map(({ path, line, body }) => `- \`${path}:${line}\`: ${body}`);

  return {
    commit_id: head,
    event: 'COMMENT',
    body: [MARKER, summary, ...(rest.length ? ['', ...rest] : [])].join('\n'),
    comments: kept
      .filter(isInline)
      .map(({ path, line, body }) => ({ path, line, side: 'RIGHT', body })),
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

const pastReviews = (pr) =>
  list(`${pr}/reviews`).filter(
    ({ user, body }) => user?.login === BOT && body.includes(MARKER),
  );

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
  const last = pastReviews(pr).at(-1)?.commit_id;
  const files = pickFiles({
    files: list(`${pr}/files`),
    asked: process.env.GITHUB_EVENT_NAME === 'issue_comment',
    since: last && compare(last, head),
  });
  if (!files.length) return skip('nothing to review in this change.');

  const earlier = list(`${pr}/comments`)
    .filter(({ user }) => user?.login === BOT)
    .map(({ path, line, body }) => ({ path, line, body }));
  mkdirSync('review-input', { recursive: true });
  writeFileSync('review-input/diff.txt', formatDiff(files));
  writeFileSync('review-input/earlier.json', JSON.stringify(earlier, null, 2));
  appendFileSync(process.env.GITHUB_OUTPUT, `head=${head}\n`);
}

function post() {
  const pr = `pulls/${process.env.PR}`;
  const { findings } = JSON.parse(process.env.FINDINGS);
  const send = (files) => {
    const isFirst = !pastReviews(pr).length;
    const review = buildReview({
      findings,
      files,
      head: process.env.HEAD,
      isFirst,
    });
    gh(`${pr}/reviews`, {
      args: ['--input', '-'],
      input: JSON.stringify(review),
    });
  };
  try {
    send(list(`${pr}/files`));
  } catch {
    send([]); // The PR moved on, so GitHub refused a line. Keep the words.
  }
}

const command = { prepare, post }[process.argv[2]];
if (command) command();
