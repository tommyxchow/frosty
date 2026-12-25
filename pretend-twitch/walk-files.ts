// Which walks there are, which ones a change touches, and how a walk goes through
// an older app that had other words. Nothing here needs a phone.
import { Glob } from 'bun';
import { existsSync, rmSync } from 'node:fs';
import { dirname, join } from 'node:path';

export const root = join(import.meta.dir, '..');
const flows = join(root, '.maestro');
const folder = join(flows, 'walks');

/** Every walk by name, without the ones that need more than the new app. */
export const allWalks = [...new Glob('*.yaml').scanSync(folder)].map((file) => file.replace('.yaml', '')).sort();

type Touches = Record<string, string[]>;

/**
 * The walks that go through what [files] change. [touches] names them for the
 * start of a path, and the longest start that fits a file counts. A file of the
 * app that none fits could change anything, so that means every walk.
 */
export function touchedBy(files: string[], touches: Touches, walks = allWalks): string[] {
  const found = new Set<string>();
  for (const file of files) {
    const own = file.match(/^\.maestro\/walks\/([\w-]+)\.yaml$/)?.[1];
    const start = Object.keys(touches)
      .filter((it) => file.startsWith(it))
      .sort((a, b) => b.length - a.length)[0];
    const names = own ? [own] : start ? touches[start] : isInTheApp(file) ? walks : [];
    for (const name of names) found.add(name);
  }
  return walks.filter((it) => found.has(it));
}

const isInTheApp = (file: string) => /^(lib|assets|android|ios|pretend-twitch|\.maestro)\/|^pubspec\./.test(file);

type Command = string | Record<string, any>;

/**
 * [commands] for an older app, which only has to get to the pictures. So the new
 * words turn into the ones of then, nothing is checked, and a step that can't be
 * done there is passed over.
 */
export function forOlderApp(commands: Command[], oldWords: Record<string, string>, isPart = false): Command[] {
  // The longest first, since a short one can be a piece of it.
  const words = Object.entries(oldWords).sort(([a], [b]) => b.length - a.length);
  const old = (value: any): any => {
    if (typeof value === 'string') return words.reduce((text, [now, then]) => text.replaceAll(now, then), value);
    if (Array.isArray(value)) return value.map(old);
    if (value && typeof value === 'object') {
      return Object.fromEntries(Object.entries(value).map(([key, it]) => [key, old(it)]));
    }
    return value;
  };
  const checks = ['heard.js', 'moderated.js', 'near-live.js'];

  return commands.flatMap((command): Command[] => {
    if (typeof command === 'string') return command === 'stopRecording' ? [] : [command];
    const [[name, value]] = Object.entries(command);
    if (name === 'assertScreenshot' || (name === 'runScript' && checks.some((it) => value.file?.endsWith(it)))) return [];
    if (value?.commands) return [{ [name]: { ...old(value), commands: forOlderApp(value.commands, oldWords, isPart) } }];
    if (name === 'startRecording') return [];
    if (name === 'runScript' || name === 'runFlow' || name === 'takeScreenshot') return [command];
    if (isPart) return [{ [name]: old(value) }];
    if (name.startsWith('assert')) return [];
    if (name === 'extendedWaitUntil') {
      return [{ [name]: { ...old(value), timeout: Math.min(value.timeout, 10_000), optional: true } }];
    }
    if (['tapOn', 'longPressOn', 'scrollUntilVisible', 'copyTextFrom'].includes(name)) {
      const selector = typeof value === 'string' ? { text: value } : value;
      return [{ [name]: { ...old(selector), optional: true } }];
    }
    return [{ [name]: old(value) }];
  });
}

/** Writes the walks for an older app to build/old-walks, and gives back their folder. */
export async function writeOldWalks(oldWords: Record<string, string>): Promise<string> {
  const copy = join(root, 'build/old-walks');
  rmSync(copy, { recursive: true, force: true });
  for (const file of new Glob('**/*').scanSync(flows)) {
    const source = Bun.file(join(flows, file));
    if (!file.endsWith('.yaml')) {
      await Bun.write(join(copy, file), source);
      continue;
    }
    const [head, body] = (await source.text()).split(/^---$/m);
    const commands = forOlderApp(Bun.YAML.parse(body) as Command[], oldWords, dirname(file) !== 'walks');
    // Maestro reads JSON too, which is a kind of YAML.
    await Bun.write(join(copy, file), `${head}---\n${JSON.stringify(commands, null, 1)}\n`);
  }
  return join(copy, 'walks');
}

/** The files that differ from [ref], with what isn't committed yet. */
export function changedSince(ref: string): string[] {
  const git = (...args: string[]) => {
    const { success, stdout, stderr } = Bun.spawnSync(['git', ...args], { cwd: root });
    if (!success) throw new Error(`git ${args.join(' ')}: ${stderr}`);
    return `${stdout}`.split('\n').filter(Boolean);
  };
  const [base] = git('merge-base', ref, 'HEAD');
  return [...new Set([...git('diff', '--name-only', base), ...git('ls-files', '--others', '--exclude-standard')])];
}

export const pathOf = (walk: string) => join(folder, `${walk}.yaml`);
export const exists = (walk: string) => existsSync(pathOf(walk));
