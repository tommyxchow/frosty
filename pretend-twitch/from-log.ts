// Turns the pictures that report.ts printed in a run's log back into files, for
// somebody who can read the log but not download the run's files.
//
//   gh api repos/tommyxchow/frosty/actions/jobs/<id>/logs | bun pretend-twitch/from-log.ts build/from-log
import { basename, join } from 'node:path';

/** The files in [log], whose lines may start with the moment GitHub got them. */
export function filesInLog(log: string): { name: string; bytes: Buffer }[] {
  const text = log.replace(/^\uFEFF?\d{4}-\d\d-\d\dT[\d:.]+Z /gm, '').replaceAll('\r', '');
  return [...text.matchAll(/^<file ([^>\n]+)>\n([\s\S]*?)\n<\/file>$/gm)].map(([, name, lines]) => ({
    name: basename(name),
    bytes: Buffer.from(lines, 'base64'),
  }));
}

if (import.meta.main) {
  const folder = Bun.argv[2] ?? 'build/from-log';
  for (const { name, bytes } of filesInLog(await Bun.stdin.text())) {
    await Bun.write(join(folder, name), bytes);
    console.log(join(folder, name));
  }
}
