// Starts the pretend Twitch and walks through the app on a phone with Maestro.
// The phone needs a test build of the app: docs/pretend-twitch.md has how.
//
//   bun pretend-twitch/walks.ts                       every walk, once
//   bun pretend-twitch/walks.ts --times 10 sign-in    one walk, ten times in a row
//   bun pretend-twitch/walks.ts --part 1/2            every second walk
//
// MAESTRO names the program when it isn't on the PATH, and DEVICE the phone when
// there are more. Pictures, and what was on screen when a walk failed, land in
// build/walks.
import { Glob } from 'bun';
import { appendFileSync, existsSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { parseArgs } from 'node:util';
import { start } from './server.ts';

const root = join(import.meta.dir, '..');
const folder = join(root, '.maestro/walks');

const { values, positionals } = parseArgs({
  args: Bun.argv.slice(2),
  options: { times: { type: 'string', default: '1' }, part: { type: 'string', default: '1/1' } },
  allowPositionals: true,
});
const times = Number(values.times);
if (!Number.isInteger(times) || times < 1) throw new Error(`--times is not a number: ${values.times}`);

const all = [...new Glob('*.yaml').scanSync(folder)].map((file) => file.replace('.yaml', '')).sort();
const asked = positionals.flatMap((names) => names.split(/[\s,]+/)).filter(Boolean);
for (const walk of asked) {
  if (!all.includes(walk)) throw new Error(`There is no walk ${walk}. There are: ${all.join(', ')}`);
}
const [part, parts] = values.part.split('/').map(Number);
const walks = (asked.length ? asked : all).filter((_, index) => index % parts === part - 1);
if (!walks.length) throw new Error(`Part ${values.part} has no walks`);

/** Prints the words that were on screen when a walk failed, for the log. */
async function tellWhatWasOnScreen(output: string) {
  type Element = { attributes?: Record<string, string>; children?: Element[] };
  const wordsIn = ({ attributes = {}, children = [] }: Element): string[] => [
    ...new Set([attributes.text, attributes.accessibilityText, attributes.hintText].filter(Boolean)),
    ...children.flatMap(wordsIn),
  ] as string[];
  // Maestro keeps the screen only for a step that failed.
  for (const file of new Glob('**/screen-hierarchy/*.json').scanSync(output)) {
    const words = wordsIn(await Bun.file(join(output, file)).json());
    console.log(`On screen at ${file}:\n${words.map((it) => `  ${JSON.stringify(it)}`).join('\n')}`);
  }
}

const results = new Map(walks.map((walk) => [walk, [] as { passed: boolean; seconds: number }[]]));
const server = start();

for (let time = 1; time <= times; time++) {
  const output = join(root, 'build/walks', `${time}`);
  const report = join(output, 'report.xml');
  const device = process.env.DEVICE ? ['--device', process.env.DEVICE] : [];
  console.log(`\nTime ${time} of ${times}`);
  // An older report would count for a walk that never ran.
  rmSync(output, { recursive: true, force: true });
  const maestro = Bun.spawn(
    [
      process.env.MAESTRO ?? 'maestro',
      ...device,
      'test',
      ...['--format', 'junit', '--output', report, '--test-output-dir', output],
      ...walks.map((walk) => join(folder, `${walk}.yaml`)),
    ],
    { cwd: root, stdio: ['ignore', 'inherit', 'inherit'] },
  );
  await maestro.exited;

  // Only what the report says passed counts, so a walk that never ran fails.
  const hasRun = existsSync(report);
  if (hasRun) await tellWhatWasOnScreen(output);
  const cases = hasRun ? [...(await Bun.file(report).text()).matchAll(/<testcase [^>]*>/g)] : [];
  for (const [walk, runs] of results) {
    const [found] = cases.find(([tag]) => tag.includes(` name="${walk}"`)) ?? [];
    runs.push({
      passed: found?.includes(' status="SUCCESS"') ?? false,
      seconds: Math.round(Number(found?.match(/ time="([\d.]+)"/)?.[1] ?? 0)),
    });
  }
}
await server.stop();

const lines = ['| Walk | Passed | Seconds |', '| --- | --- | --- |'];
for (const [walk, runs] of results) {
  const passed = runs.filter((run) => run.passed).length;
  lines.push(`| ${walk} | ${passed} of ${times} | ${runs.map((run) => run.seconds).join(', ')} |`);
}
// An app that asks for something new would otherwise carry on without it.
if (server.unknown.size) {
  lines.push('', 'The app asked for things the pretend Twitch has no answer for:', '');
  lines.push(...[...server.unknown].map((it) => `- \`${it}\``));
}
const summary = `${lines.join('\n')}\n`;
console.log(`\n${summary}`);
if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, summary);

const failed = [...results.values()].flat().some((run) => !run.passed);
process.exit(failed || server.unknown.size ? 1 : 0);
