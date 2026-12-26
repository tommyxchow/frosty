// Has a copy of an older Frosty ask the pretend Twitch, so that a walk can take
// the same picture of it as of the new one. The new one has lib/addresses.dart
// for that, and is left as it is. An older one has its addresses all over the
// place, as plain text. Build either with TEST_SERVER, which an older one ignores.
//
//   bun pretend-twitch/point-at-server.ts <folder of the copy> 10.0.2.2:4000
//
// Only ever run it on a copy that is thrown away: it changes lib/ and android/.
import { Glob } from 'bun';
import { join } from 'node:path';

/** Every service the app asks. Pages that only a person opens aren't here. */
const services = [
  'api.twitch.tv/',
  'id.twitch.tv/',
  'gql.twitch.tv',
  'usher.ttvnw.net/',
  'player.twitch.tv',
  'irc-ws.chat.twitch.tv',
  'www.twitch.tv/',
  'twitch.tv/login',
  'static-cdn.jtvnw.net/',
  'recent-messages.robotty.de/api',
  'api.betterttv.net/',
  'cdn.betterttv.net/',
  'api.frankerfacez.com/',
  '7tv.io/',
  'events.7tv.io/',
];
const names = services.map((it) => it.replaceAll('.', '\\.')).join('|');

/** The code of [file], asking [server] in place of every real service. */
export function pointAt(server: string, code: string): string {
  return code
    .replace(new RegExp(`\\b(http|ws)s://(?=${names})`, 'g'), `$1://${server}/`)
    // The login page's address comes in parts.
    .replace(
      /scheme: 'https',(\s*)host: '([\w.]+)',(\s*)path: '/g,
      (_, space, host, more) => {
        const [name, port] = server.split(':');
        return `scheme: 'http',${space}host: '${name}',${more}port: ${port},${more}path: '/${host}`;
      },
    )
    // 7TV gives the address of a picture without its start.
    .replace("'https:$url/", "'http:$url/");
}

/** What in [code] still asks a real service. */
export const realAddresses = (code: string) =>
  code
    .split('\n')
    .filter((line) => !line.trimStart().startsWith('//'))
    .filter((line) => new RegExp(`(https|wss)://(${names})|host: '[a-z.]+\\.(tv|net|com|io)'|'https:\\$`).test(line))
    .map((line) => line.trim());

/** Has the app in [folder] ask [server], and gives the files that took. */
export async function pointFolderAt(server: string, folder: string): Promise<string[]> {
  // This one has a setting for it, TEST_SERVER, which the build gives it.
  const addresses = Bun.file(join(folder, 'lib/addresses.dart'));
  if ((await addresses.exists()) && (await addresses.text()).includes("fromEnvironment('TEST_SERVER')")) return [];

  const changed: string[] = [];
  const left: string[] = [];
  for (const file of new Glob('lib/**/*.dart').scanSync(folder)) {
    const path = join(folder, file);
    const code = await Bun.file(path).text();
    const pointed = pointAt(server, code);
    left.push(...realAddresses(pointed).map((line) => `${file}: ${line}`));
    if (pointed === code) continue;
    await Bun.write(path, pointed);
    changed.push(file);
  }
  // Nothing may reach the real Twitch, so one that is left stops the build.
  if (left.length) throw new Error(`These would still ask the real one:\n${left.join('\n')}`);
  if (!changed.length) throw new Error(`No code in ${folder} asks Twitch for anything`);
  return changed;
}

if (import.meta.main) {
  const [folder, server] = Bun.argv.slice(2);
  if (!folder || !/^[\w.]+:\d+$/.test(server ?? '')) throw new Error('Name a folder and a server, like 10.0.2.2:4000');
  const changed = await pointFolderAt(server, folder);
  // The pretend Twitch has no https, which Android refuses unless told.
  await Bun.write(
    join(folder, 'android/app/src/debug/AndroidManifest.xml'),
    Bun.file(join(import.meta.dir, '../android/app/src/debug/AndroidManifest.xml')),
  );
  console.log(changed.length ? `${changed.length} files now ask ${server}` : 'This one has TEST_SERVER for that');
}
