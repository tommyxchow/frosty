// Makes one page of what the walks did, for somebody who has two minutes: what
// was tried for each change, whether it worked, and its pictures. What belongs to
// which change is in .maestro/changes.json.
//
//   bun pretend-twitch/report.ts build/walks               to build/report
//   bun pretend-twitch/report.ts walked --phone iPhone --print
//
// Give it what one phone saved, or a folder with one for each phone. --expect has
// the names of all the walks, so none can go missing unseen. report.md and
// its files all lie next to each other, so the folder can go anywhere. --print
// also writes the pictures to the log, small and as text, since not everybody who
// can read a run's log can download its files. from-log.ts turns
// them back.
import { Glob } from 'bun';
import { mkdirSync, readdirSync, rmSync } from 'node:fs';
import { basename, join } from 'node:path';
import { parseArgs } from 'node:util';
import plan from '../.maestro/changes.json';
import { root } from './walk-files.ts';

export type Result = { walk: string; run: string; passed: boolean; seconds: number; message?: string };

/** What walks.ts leaves behind: how each walk went, and what the app asked for that has no answer. */
export type Saved = { walks: Result[]; unknown: string[] };

/**
 * One thing that was tried. `before` is a picture to have of the older app too,
 * and `beforeShows` the words that are on it there. `look` is what the walk can't
 * check, so somebody has to look at the picture, and `note` what else to know.
 */
type Try = {
  what: string;
  walk: string;
  pictures?: string[];
  before?: string;
  beforeShows?: string;
  video?: string;
  look?: string;
  note?: string;
  androidOnly?: boolean;
};
type Change = { title: string; pull?: number; tries: Try[] };
export type Plan = { changes: Change[]; left: { what: string; pull?: number }[] };

/** Where each picture and recording is, by its name, with `before/` for the older app. */
export type Files = Map<string, string>;

const pullLink = (pull: number) => `[#${pull}](https://github.com/tommyxchow/frosty/pull/${pull})`;

type Walked = { plan: Plan; results: Result[]; files: Files; phone: string; expected?: string[]; unknown?: string[] };

/** The page, and the files it shows. A walk in [expected] without a result counts as one that failed. */
export function writeReport({ plan, results: found, files, phone, expected = [], unknown = [] }: Walked) {
  const missing = expected.filter((walk) => !found.some((it) => it.walk === walk && !it.run.includes('before')));
  const results = [...found, ...missing.map((walk) => ({ walk, run: 'none', passed: false, seconds: 0 }) as Result)];
  const shown = new Map<string, string>();
  let missed: string[] = [];
  const show = (name: string, text: string, end: string, prefix = '') => {
    const path = files.get(prefix + name);
    if (!path) return void missed.push(`\`${prefix}${name}\``);
    const file = `${prefix.replace('/', '-')}${name}.${end}`;
    shown.set(file, path);
    return `![${text}](${file})`;
  };
  const runsOf = (walk: string) => results.filter((it) => it.walk === walk && !it.run.includes('before'));
  const worked = ({ walk }: Try) => runsOf(walk).length > 0 && runsOf(walk).every((it) => it.passed);
  const isOther = ({ androidOnly }: Try) => androidOnly && /iphone/i.test(phone);
  const ran = (it: Try) => runsOf(it.walk).length > 0 && !isOther(it);
  const hasOlder = (walk: string) => results.some((it) => it.walk === walk && it.run === 'before');

  const changes = plan.changes.filter(({ tries }) => tries.some(ran));
  const overview = changes.map(({ title, pull, tries }) => {
    const done = tries.filter(ran);
    const good = done.filter(worked).length;
    const count = good === done.length ? `all ${done.length} worked` : `**${good} of ${done.length} worked**`;
    return `- ${pull ? `${pullLink(pull)} ` : ''}${title}: ${count}.`;
  });

  const sections = changes.map(({ title, pull, tries }) => {
    const parts = tries.filter(ran).map((it) => {
      const failure = runsOf(it.walk).find((run) => !run.passed);
      const lines = [`**${worked(it) ? 'Worked' : 'Did not work'}:** ${it.what}`];
      missed = [];
      if (it.look && worked(it)) lines.push(`**Look yourself, the robot can't tell:** ${it.look}`);
      if (it.note) lines.push(it.note);
      if (failure) lines.push(`The walk \`${it.walk}\` stopped at: ${failure.message ?? 'it never ran'}`);
      const pictures = it.pictures ?? [];
      if (it.before) {
        const old = files.has(`before/${it.before}`) || hasOlder(it.walk)
          ? show(it.before, 'Before: the app on main', 'png', 'before/')
          : undefined;
        const now = show(it.before, 'After: with this change', 'png');
        lines.push([old, now].filter(Boolean).join(' '));
      }
      const rest = pictures.map((name) => show(name, name.replace(`${it.walk}-`, '').replaceAll('-', ' '), 'png'));
      if (it.video) rest.push(show(it.video, `${it.what} (recording)`, 'mp4'));
      lines.push(rest.filter(Boolean).join('\n'));
      // A walk that stopped takes no more pictures, and says so already.
      if (missed.length && worked(it)) lines.push(`Missing: ${missed.join(', ')}.`);
      return lines.filter(Boolean).join('\n\n');
    });
    for (const it of tries.filter(isOther)) parts.push(`**Not tried here, only on Android:** ${it.what}`);
    return [`## ${title}${pull ? ` (${pullLink(pull)})` : ''}`, ...parts].join('\n\n');
  });

  const tries = changes.flatMap((it) => it.tries.filter(ran));
  const broken = tries.filter((it) => !worked(it)).length;
  const verdict = broken
    ? `Verdict: ${broken} of ${tries.length} things tried didn't work, see below`
    : unknown.length
      ? "Verdict: everything tried worked, but the app asked for something that the pretend Twitch doesn't know, see the end"
      : `Verdict: good, all ${tries.length} things tried worked`;
  const counted = results.filter((it) => !it.run.includes('before'));

  const page = [
    `# Frosty's changes, tried on ${phone}`,
    verdict,
    'A robot used the app the way a person does, signed in as the made-up Willow on a pretend Twitch. Nobody and nothing in these pictures is real. Only the walks about video have one, so the others say that the video stopped.',
    overview.join('\n'),
    ...sections,
    '## What is left for a person',
    'Nothing here tried these. Most need a real phone or the real Twitch:',
    plan.left.map(({ what, pull }) => `- ${what}${pull ? ` (${pullLink(pull)})` : ''}`).join('\n'),
    '## Details',
    ['| Walk | Passed | Seconds |', '| --- | --- | --- |']
      .concat(
        [...Map.groupBy(counted, (it) => it.walk)].map(
          ([walk, runs]) =>
            `| ${walk} | ${runs.filter((it) => it.passed).length} of ${runs.length} | ${runs.map((it) => it.seconds).join(', ')} |`,
        ),
      )
      .join('\n'),
    ...(unknown.length
      ? ['The app asked for these, and the pretend Twitch has no answer:', unknown.map((it) => `- \`${it}\``).join('\n')]
      : []),
  ].join('\n\n');
  return { page: `${page}\n`, shown };
}

/** The folder of each phone in [folder], as GitHub downloads them. For a single one it makes no folder. */
export function phonesIn(folder: string): string[] {
  const phones = readdirSync(folder).filter((it) => it.startsWith('walks'));
  return phones.length ? phones.map((it) => join(folder, it)) : [folder];
}

/** What the walks in [folder] saved. A later time in a row counts, and never the older app's as the new one's. */
export function filesIn(folder: string): Files {
  const found: Files = new Map();
  for (const file of [...new Glob('**/{takeScreenshot,startRecording}/**/*.{png,mp4}').scanSync(folder)].sort()) {
    const name = basename(file).replace(/\.\w+$/, '');
    found.set(file.startsWith('before/') ? `before/${name}` : name, join(folder, file));
  }
  return found;
}

/** Prints [path] to the log as text, small enough for one. */
export async function printFile(name: string, path: string) {
  const bytes = path.endsWith('.png')
    ? await new Bun.Image(path).resize(420, undefined, { withoutEnlargement: true }).webp({ quality: 70 }).buffer()
    : await Bun.file(path).bytes();
  const text = Buffer.from(bytes).toString('base64');
  console.log(`::group::${name}`);
  console.log(`<file ${name.replace(/\.png$/, '.webp')}>\n${text.match(/.{1,4000}/g)!.join('\n')}\n</file>`);
  console.log('::endgroup::');
}

if (import.meta.main) {
  const { values, positionals } = parseArgs({
    args: Bun.argv.slice(2),
    options: {
      phone: { type: 'string', default: 'a phone' },
      expect: { type: 'string', default: '' },
      out: { type: 'string', default: join(root, 'build/report') },
      print: { type: 'boolean' },
    },
    allowPositionals: true,
  });
  const folders = positionals.flatMap(phonesIn);
  const results: Result[] = [];
  const unknown = new Set<string>();
  const files: Files = new Map();
  for (const folder of folders) {
    const saved = Bun.file(join(folder, 'results.json'));
    // A phone that broke down saved none, and --expect says what it should have walked.
    if (await saved.exists()) {
      const { walks, unknown: asked }: Saved = await saved.json();
      results.push(...walks);
      for (const it of asked) unknown.add(it);
    }
    for (const [name, path] of filesIn(folder)) files.set(name, path);
  }
  // A walk that stops while it records leaves half a file, which no player opens.
  for (const [name, path] of files) {
    if (path.endsWith('.mp4') && Bun.which('ffmpeg') && !Bun.spawnSync(['ffmpeg', '-v', 'error', '-i', path, '-f', 'null', '-']).success) {
      files.delete(name);
    }
  }
  const { page, shown } = writeReport({
    plan,
    results,
    files,
    phone: values.phone,
    unknown: [...unknown],
    expected: values.expect.split(/\s+/).filter(Boolean),
  });
  rmSync(values.out, { recursive: true, force: true });
  mkdirSync(values.out, { recursive: true });
  await Bun.write(join(values.out, 'report.md'), page);
  for (const [name, path] of shown) {
    const to = join(values.out, name);
    // A phone's own recording is far bigger than a page needs.
    const isSmaller =
      name.endsWith('.mp4') &&
      Bun.which('ffmpeg') &&
      Bun.spawnSync(['ffmpeg', '-v', 'error', '-i', path, '-an', '-vf', 'scale=480:-2,fps=30', '-crf', '30', to]).success;
    if (!isSmaller) await Bun.write(to, Bun.file(path));
    if (values.print) await printFile(name, to);
  }
  if (values.print) {
    for (const folder of folders) {
      // What was on screen where a walk stopped.
      for (const file of new Glob('*/**/screenshots/*.png').scanSync(folder)) {
        const failed = results.find((it) => !it.passed && !it.run.includes('before') && file.startsWith(`${it.run}/`) && file.includes(it.walk));
        if (failed) await printFile(`stopped-${failed.walk}-${basename(file)}`, join(folder, file));
      }
    }
  }
  console.log(page);
}
