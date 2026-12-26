// Starts the pretend Twitch and walks through the app on a phone with Maestro.
// The phone needs a test build of the app: docs/pretend-twitch.md has how.
//
//   bun pretend-twitch/walks.ts                          every walk, once
//   bun pretend-twitch/walks.ts --times 10 sign-in       one walk, ten times in a row
//   bun pretend-twitch/walks.ts --touched origin/main    what this branch could have changed
//   bun pretend-twitch/walks.ts --part 1/2               half of the walks, for the first of two phones
//   bun pretend-twitch/walks.ts --app new.apk --old-app old.apk
//       the same pictures of an older app first, then an update over it
//
// --list only says which walks that would be. MAESTRO names the program when it
// isn't on the PATH, and DEVICE the phone when there are more. Pictures, and what
// was on screen when a walk failed, land in build/walks. report.ts makes one page
// of them.
import { Glob } from 'bun';
import { appendFileSync, existsSync, rmSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { parseArgs } from 'node:util';
import changes from '../.maestro/changes.json';
import oldWords from './old-words.json';
import type { Plan, Result, Saved } from './report.ts';
import { start } from './server.ts';
import { allWalks, changedSince, exists, pathOf, root, share, touchedBy, writeOldWalks } from './walk-files.ts';

const { values, positionals } = parseArgs({
  args: Bun.argv.slice(2),
  options: {
    times: { type: 'string', default: '1' },
    part: { type: 'string', default: '1/1' },
    touched: { type: 'string' },
    app: { type: 'string' },
    'old-app': { type: 'string' },
    list: { type: 'boolean' },
  },
  allowPositionals: true,
});
const times = Number(values.times);
if (!Number.isInteger(times) || times < 1) throw new Error(`--times is not a number: ${values.times}`);
if (values['old-app'] && !values.app) throw new Error('--old-app needs --app too, the one that goes over it');

const asked = positionals.flatMap((names) => names.split(/[\s,]+/)).filter(Boolean);
for (const walk of asked) {
  if (!exists(walk)) throw new Error(`There is no walk ${walk}. There are: ${allWalks.join(', ')}`);
}
const wanted = asked.length ? asked : values.touched ? touchedBy(changedSince(values.touched), changes.touches) : allWalks;
const [part, parts] = values.part.split('/').map(Number);
const walks = share(wanted, parts)[part - 1];
if (values.list || !walks.length) {
  console.log(walks.join(' ') || 'There is nothing to walk.');
  process.exit(0);
}

const output = join(root, 'build/walks');
const isAndroid = values.app?.endsWith('.apk') ?? false;
/** The walks that need things to move, which the others go without to be faster. */
const moving = new Set<string>();
for (const it of walks) {
  if ((await Bun.file(pathOf(it)).text()).includes('\ntags: [motion]\n')) moving.add(it);
}
const results: Result[] = [];
const server = start();

/** Puts the app at [path] on the phone, over the one that is there. */
function install(path: string) {
  const { DEVICE = 'booted', ADB = 'adb' } = process.env;
  const command = path.endsWith('.apk') ? [ADB, 'install', '-r', path] : ['xcrun', 'simctl', 'install', DEVICE, path];
  const { success, stderr } = Bun.spawnSync(command, { stdout: 'inherit', stderr: 'pipe' });
  if (!success) throw new Error(`${command.join(' ')}: ${stderr}`);
  if (path.endsWith('.apk')) {
    // Links to Twitch open in Frosty, as if somebody allowed it in the phone's
    // settings. A real phone does that by itself for the app from the store.
    adb('shell', 'pm set-app-links-allowed --user 0 --package com.tommychow.frosty true');
    adb('shell', 'pm set-app-links-user-selection --user 0 --package com.tommychow.frosty true all');
    // The phone's own hint about full screen lies on top of the first one.
    adb('shell', 'settings put secure immersive_mode_confirmations confirmed');
    // Chrome welcomes somebody before it shows its first page. It reads this file only
    // while it's the app to debug, which is nothing to change on somebody's own phone.
    if (adb('shell', 'getprop ro.boot.qemu').trim() === '1') {
      adb('shell', 'am set-debug-app --persistent com.android.chrome');
      adb('shell', "echo 'chrome --disable-fre --no-first-run' > /data/local/tmp/chrome-command-line");
    }
  }
}

function adb(...command: string[]) {
  const { stdout, stderr } = Bun.spawnSync([process.env.ADB ?? 'adb', ...command]);
  return `${stdout}${stderr}`;
}

/** Prints the words that were on screen when a walk failed, for the log. */
async function tellWhatWasOnScreen(folder: string) {
  type Element = { attributes?: Record<string, string>; children?: Element[] };
  const wordsIn = ({ attributes = {}, children = [] }: Element): string[] => [
    ...new Set([attributes.text, attributes.accessibilityText, attributes.hintText].filter(Boolean)),
    ...children.flatMap(wordsIn),
  ] as string[];
  // Maestro says what a script threw only in its log. Scrolling until something
  // is there leaves "not found" lines too, also when it works.
  for (const file of new Glob('**/maestro.log').scanSync(folder)) {
    const thrown = (await Bun.file(join(folder, file)).text()).match(/Error: (?!.*ElementNotFound).{0,600}/g);
    if (thrown) console.log(`Errors in ${file}:\n${[...new Set(thrown)].slice(0, 8).map((it) => `  ${it}`).join('\n')}`);
  }
  // Maestro keeps the screen only for a step that failed.
  for (const file of new Glob('**/screen-hierarchy/*.json').scanSync(folder)) {
    const words = wordsIn(await Bun.file(join(folder, file)).json());
    console.log(`On screen at ${file}:\n${words.map((it) => `  ${JSON.stringify(it)}`).join('\n')}`);
    const said = logUntil(statSync(join(folder, file)).mtimeMs / 1000);
    console.log(`Its log before that:\n${said.slice(-60).map((it) => `  ${it.slice(0, 200)}`).join('\n')}`);
  }
}

/** What the app and the phone said in the two minutes before [end], in seconds since 1970. */
function logUntil(end: number): string[] {
  if (isAndroid) {
    return adb('logcat', '-d', '-v', 'epoch', '-T', `${end - 120}`, '-s', 'flutter:V', 'ActivityManager:I', 'AndroidRuntime:E', 'ActivityTaskManager:I')
      .split('\n')
      .filter((line) => Number(line.trim().split(/\s/)[0]) < end);
  }
  // Without --app this may be an Android phone, and only a Mac has an iPhone's log.
  if (process.platform !== 'darwin') return [];
  // Runner is the app. Only Flutter and the video player say what matters here.
  const { stdout, stderr } = Bun.spawnSync([
    'xcrun', 'simctl', 'spawn', process.env.DEVICE ?? 'booted', 'log', 'show', '--style', 'compact',
    '--start', `@${Math.floor(end - 120)}`, '--end', `@${Math.floor(end)}`,
    '--predicate', 'process == "Runner" AND (eventMessage CONTAINS "flutter:" OR eventMessage CONTAINS "[VideoPlayer]" OR eventMessage CONTAINS "NativeVideoStore")',
  ]);
  return `${stdout}${stderr}`.split('\n').filter((line) => line && !/#\d+ |asynchronous suspension/.test(line));
}

/** Runs the flows at [files], with everything they save in [name] of build/walks. */
async function walk(name: string, files: Record<string, string>) {
  const folder = join(output, name);
  const report = join(folder, 'report.xml');
  const device = process.env.DEVICE ? ['--device', process.env.DEVICE] : [];
  // An older report would count for a walk that never ran.
  rmSync(folder, { recursive: true, force: true });
  const maestro = Bun.spawn(
    [
      process.env.MAESTRO ?? 'maestro',
      ...device,
      'test',
      ...['--format', 'junit', '--output', report, '--test-output-dir', folder],
      ...Object.values(files),
    ],
    { cwd: root, stdio: ['ignore', 'inherit', 'inherit'] },
  );
  await maestro.exited;

  // Only what the report says passed counts, so a walk that never ran fails.
  const cases = existsSync(report)
    ? [...(await Bun.file(report).text()).matchAll(/<testcase ([^>]*)>(?:\s*<failure>([^<]*))?/g)]
    : [];
  for (const walk of Object.keys(files)) {
    const [, found, message] = cases.find(([, tag]) => tag.includes(` name="${walk}"`)) ?? [];
    results.push({
      walk,
      run: name,
      passed: found?.includes(' status="SUCCESS"') ?? false,
      seconds: Math.round(Number(found?.match(/ time="([\d.]+)"/)?.[1] ?? 0)),
      ...(message ? { message: message.trim() } : {}),
    });
  }
  // After each, since a run that takes too long is stopped.
  await Bun.write(join(output, 'results.json'), JSON.stringify({ walks: results, unknown: [...server.unknown] } satisfies Saved, null, 1));
  return folder;
}

if (values['old-app']) {
  const plan: Plan = changes;
  const shown = plan.changes.flatMap(({ tries }) => tries.filter((it) => it.before));
  const pictured = new Set(shown.map((it) => it.walk));
  const before = walks.filter((it) => pictured.has(it));
  const oldFolder = await writeOldWalks(oldWords, Object.fromEntries(shown.map((it) => [it.before!, it.beforeShows!])));
  const oldPath = (it: string) => join(oldFolder, `${it}.yaml`);
  install(values['old-app']);
  console.log('\nThe older app');
  // It only takes pictures. One that stops on a wrong screen is missing in the
  // report, which says so, and that doesn't count against the new app.
  if (before.length) await walk('before', Object.fromEntries(before.map((it) => [it, oldPath(it)])));
  if (part === 1) await walk('sign-in-before', { 'signed-in': oldPath('parts/signed-in') });
  // Only what the new app asks for has to be known.
  server.unknown.clear();
}
if (values.app) {
  install(values.app);
  if (values['old-app'] && part === 1) {
    console.log('\nThe new app over the older one');
    await tellWhatWasOnScreen(await walk('update', { update: join(root, '.maestro/update.yaml') }));
  }
}
for (let time = 1; time <= times; time++) {
  console.log(`\nTime ${time} of ${times}`);
  for (const isMoving of [false, true]) {
    const some = walks.filter((it) => moving.has(it) === isMoving);
    if (!some.length) continue;
    // An Android phone without animations also holds emotes still.
    if (isAndroid) adb('shell', `settings put global transition_animation_scale ${isMoving ? 1 : 0}`);
    const run = `${time}${isMoving ? '-moving' : ''}`;
    await tellWhatWasOnScreen(await walk(run, Object.fromEntries(some.map((it) => [it, pathOf(it)]))));
  }
}
await server.stop();

const counted = results.filter(({ run }) => !run.includes('before'));
const lines = ['| Walk | Passed | Seconds |', '| --- | --- | --- |'];
for (const [walk, runs] of Map.groupBy(counted, (it) => it.walk)) {
  const passed = runs.filter((run) => run.passed).length;
  lines.push(`| ${walk} | ${passed} of ${runs.length} | ${runs.map((run) => run.seconds).join(', ')} |`);
}
// An app that asks for something new would otherwise carry on without it.
if (server.unknown.size) {
  lines.push('', 'The app asked for things the pretend Twitch has no answer for:', '');
  lines.push(...[...server.unknown].map((it) => `- \`${it}\``));
}
const summary = `${lines.join('\n')}\n`;
console.log(`\n${summary}`);
if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, summary);

process.exit(counted.some((run) => !run.passed) || server.unknown.size ? 1 : 0);
