// Compares what the pretend Twitch says with the real one, and names each call
// that changed. .github/workflows/twitch-drift.yml runs it once a month.
//
//   bun pretend-twitch/drift.ts
//
// Twitch's API is compared with its reference, since asking it needs an account.
// Everything that answers a guest is asked for real. What the app needs of each
// answer is its entry in data/, so nothing is listed here twice.
import chat from './data/chat.json';
import { answers, eventsHello, type Answer } from './server.ts';

type Fields = Map<string, { type: string; isNullable: boolean }>;
export type Section = { call: string; scopes: string[]; needs: string[]; params: string[]; fields: Fields };

const docs = 'https://dev.twitch.tv/docs/';

/** One call in a page of Twitch's reference. Its pages are Markdown when asked for with .md. */
export function readSection(markdown: string, anchor: string): Section | undefined {
  const text = markdown.split(/\n(?=## )/).find((it) => it.split('\n')[0].endsWith(`{#${anchor}}`));
  if (!text) return undefined;
  const part = (name: string) => text.split(`\n### ${name}\n`)[1]?.split('\n### ')[0] ?? '';
  const params = [...part('Query Parameters').matchAll(/^- `(\w+)` — \w+(, \*\*Required\*\*)?/gm)];
  return {
    call: part('Endpoint').match(/`([A-Z]+ https:\S+)`/)?.[1] ?? 'nothing',
    scopes: [...part('Authorization').matchAll(/\*\*([a-z_]+(?::[a-z_]+)+)\*\*/g)].map(([, scope]) => scope),
    needs: params.filter(([, , required]) => required).map(([, name]) => name),
    params: params.map(([, name]) => name),
    fields: new Map(
      [...part('Response Body').matchAll(/^ *- `([\w.]+)` — ([\w[\]]+)(, Nullable)?/gm)].map(([, name, type, nullable]) => [
        name,
        { type, isNullable: Boolean(nullable) },
      ]),
    ),
  };
}

/** The type of [value] in the words of Twitch's reference. */
function typeOf(value: unknown): string {
  if (Array.isArray(value)) return `${value.length ? typeOf(value[0]) : ''}[]`;
  if (value === null) return 'null';
  if (typeof value === 'number') return Number.isInteger(value) ? 'Integer' : 'Float';
  const name = typeof value;
  return name[0].toUpperCase() + name.slice(1);
}

/** FrankerFaceZ gives these as an object with an id for each name. */
const namedById = /(^|\.)(sets|users)$/;

/** Every field inside [value]. A list stands for what is in it, and `*` for a name that is an id. */
function* fieldsOf(value: unknown, path = ''): Generator<[path: string, type: string]> {
  if (path) yield [path, typeOf(value)];
  if (Array.isArray(value)) for (const it of value) yield* fieldsOf(it, path).filter(([inner]) => inner !== path);
  else if (value && typeof value === 'object') {
    for (const [name, inner] of Object.entries(value)) {
      const key = namedById.test(path) ? '*' : name;
      yield* fieldsOf(inner, path ? `${path}.${key}` : key);
    }
  }
}

/** What of [answer] Twitch's reference no longer says. */
export function compareWithReference(answer: Answer, section: Section | undefined): string[] {
  if (!section) return ['is gone from the reference'];
  const changes: string[] = [];
  if (section.call !== answer.call) changes.push(`is now ${section.call}`);
  if (answer.scope && !section.scopes.includes(answer.scope)) {
    changes.push(`no longer goes by ${answer.scope}, but by ${section.scopes.join(' or ') || 'nothing'}`);
  }
  if (!answer.scope && section.scopes.length) changes.push(`now needs ${section.scopes.join(' or ')}`);
  for (const name of section.needs) if (!answer.needs?.includes(name)) changes.push(`now needs ?${name}=`);
  for (const name of [...(answer.needs ?? []), ...Object.keys(answer.filter ?? {})]) {
    if (!section.params.includes(name)) changes.push(`no longer takes ?${name}=`);
  }
  const told = new Set<string>();
  for (const [path, type] of fieldsOf(answer.body)) {
    if (told.has(path)) continue;
    const field = section.fields.get(path);
    if (!field) changes.push(`no longer has ${path}`);
    else if (type === 'null' ? !field.isNullable && !mayBeNull.has(path) : !sameType(type, field.type)) {
      changes.push(`has ${path} as ${field.type}, not ${type}`);
    } else continue;
    told.add(path);
  }
  return changes;
}

/** A field whose text says it can be null, while its type doesn't. */
const mayBeNull = new Set(['data.end_time']);

const sameType = (ours: string, theirs: string) =>
  ours === theirs || (ours === '[]' && theirs.endsWith('[]')) || (ours === 'Integer' && theirs === 'Float');

/** Which fields of [ours] are missing from [real], or are of another type there. */
export function compareWithReal(ours: unknown, real: unknown): string[] {
  const theirs = new Map<string, Set<string>>();
  for (const [path, type] of fieldsOf(real, '(all)')) {
    theirs.set(path, (theirs.get(path) ?? new Set()).add(type));
  }
  const changes: string[] = [];
  const told = new Set<string>();
  for (const [path, type] of fieldsOf(ours, '(all)')) {
    if (told.has(path)) continue;
    told.add(path);
    const types = [...(theirs.get(path) ?? [])];
    const name = path.replace(/^\(all\)\.?/, '') || 'the whole answer';
    if (!types.length) changes.push(`no longer has ${name}`);
    else if (type !== 'null' && !types.some((it) => sameType(type, it) || sameType(it, type))) {
      changes.push(`has ${name} as ${types.join(' or ')}, not ${type}`);
    }
  }
  return changes;
}

/** Twitch's pages about signing in name each field in a table or in an example. */
export function compareWithPage(answer: Answer, markdown: string): string[] {
  const [, anchor] = answer.source.split('#');
  const parts = markdown.replaceAll('\\_', '_').split(/^(?=## )/m);
  const anchorOf = (part: string) => part.match(/^## (.*)/)?.[1].toLowerCase().replaceAll(' ', '-');
  const part = anchor ? parts.find((it) => anchorOf(it) === anchor) : parts.join('');
  if (!part) return ['is gone from its page'];
  return Object.keys(answer.body)
    .filter((name) => !part.includes(`| ${name} |`) && !part.includes(`"${name}":`))
    .map((name) => `no longer has ${name}`);
}

/** The tags that Twitch's page about chat lists for [command]. */
export function readTags(markdown: string, command: string): string[] {
  const part = markdown.split(`\n### ${command} Tags\n`)[1]?.split('\n### ')[0] ?? '';
  return [...part.matchAll(/^\| ([a-z][\w-]*) \|/gm)].map(([, tag]) => tag);
}

export function compareTags(line: string, markdown: string): string[] {
  const [tags, , command] = line.split(' ');
  const known = readTags(markdown, command);
  return tags
    .slice(1)
    .split(';')
    .map((tag) => tag.split('=')[0])
    .filter((tag) => !known.includes(tag))
    .map((tag) => `no longer has the tag ${tag}`);
}

// ── Asking the real ones ──

const agent = { 'user-agent': 'Frosty drift check' };

async function page(url: string): Promise<string> {
  const response = await fetch(url, { headers: agent });
  if (!response.ok) throw new Error(`${url} answered ${response.status}`);
  return response.text();
}

async function ask(answer: Answer): Promise<string[]> {
  const [method, url] = (answer.realCall ?? answer.call).split(' ');
  const response = await fetch(url, { method, headers: agent });
  const changes = [];
  if (response.status !== (answer.status ?? 200)) changes.push(`answers ${response.status}, not ${answer.status ?? 200}`);
  const real = await response.json().catch(() => undefined);
  return changes.concat(compareWithReal(answer.body, real));
}

/** Reads a real chat as a guest, and compares the first lines with ours. */
async function askChat(): Promise<string[]> {
  const socket = new WebSocket('wss://irc-ws.chat.twitch.tv:443');
  const shape = (line: string) => line.replaceAll('justinfan888', '{login}').replaceAll('#twitch', '#{channel}');
  const wanted = [
    ...chat.capabilities.lines.map((it) => it.replace('{capabilities}', 'twitch.tv/tags twitch.tv/commands')),
    ...chat.welcome.lines,
    ...chat.joined.lines,
    ...chat.pong.lines.map((it) => it.replace('{text}', 'sent-1')),
  ];
  const got: string[] = [];
  await new Promise<void>((done, fail) => {
    const timer = setTimeout(done, 15_000);
    socket.onerror = () => fail(new Error('chat took no connection'));
    socket.onopen = () => {
      for (const line of ['CAP REQ :twitch.tv/tags twitch.tv/commands', 'PASS guest', 'NICK justinfan888', 'JOIN #twitch', 'PING :sent-1']) {
        socket.send(line);
      }
    };
    socket.onmessage = ({ data }) => {
      got.push(...`${data}`.split('\r\n').filter(Boolean).map(shape));
      if (wanted.every((line) => got.includes(line))) {
        clearTimeout(timer);
        done();
      }
    };
  });
  socket.close();
  return wanted.filter((line) => !got.includes(line)).map((line) => `no longer says \`${line}\``);
}

/** The first thing 7TV says to anybody who wants its live updates. */
async function askForEvents(): Promise<string[]> {
  const socket = new WebSocket('wss://events.7tv.io/v3');
  const hello = await new Promise<string>((done, fail) => {
    setTimeout(() => fail(new Error('it said nothing')), 15_000).unref();
    socket.onerror = () => fail(new Error('it took no connection'));
    socket.onmessage = ({ data }) => done(`${data}`);
  });
  socket.close();
  return compareWithReal(eventsHello, JSON.parse(hello));
}

/** The same question the app asks a live channel's video. No public page has it. */
async function askForVideo(): Promise<string[]> {
  const response = await fetch('https://gql.twitch.tv/gql', {
    method: 'POST',
    // The web page's own id, which is in lib/constants.dart too.
    headers: { 'client-id': 'kimne78kx3ncx6brgo4mv6wki5h1ko' },
    body: JSON.stringify({
      operationName: 'PlaybackAccessToken',
      extensions: {
        persistedQuery: { version: 1, sha256Hash: 'ed230aa1e33e07eebb8928504583da78a5173989fadfb1ac94be06a04f3cdbe9' },
      },
      variables: { isLive: true, login: 'twitch', isVod: false, vodID: '', playerType: 'site', platform: 'web' },
    }),
  });
  const ours = { data: { streamPlaybackAccessToken: { value: '', signature: '' } } };
  return compareWithReal(ours, await response.json());
}

async function main() {
  const checks: [name: string, check: () => Promise<string[]>][] = [];
  const pages = new Map<string, Promise<string>>();
  const doc = (url: string) => pages.get(url) ?? pages.set(url, page(url)).get(url)!;

  for (const answer of answers) {
    const [url, anchor] = answer.source.split('#');
    if (url.startsWith(`${docs}api/reference/`)) {
      checks.push([answer.call, async () => compareWithReference(answer, readSection(await doc(url), anchor))]);
    } else if (url.startsWith(docs)) {
      checks.push([answer.call, async () => compareWithPage(answer, await doc(url))]);
    } else {
      checks.push([answer.call, () => ask(answer)]);
    }
  }

  checks.push([
    'GET https://id.twitch.tv/oauth2/validate without a sign-in',
    () =>
      ask({
        call: 'GET https://id.twitch.tv/oauth2/validate',
        source: '',
        status: 401,
        body: { status: 401, message: '' },
      }),
  ]);
  checks.push([
    'GET https://api.twitch.tv/helix/users without a sign-in',
    () =>
      ask({
        call: 'GET https://api.twitch.tv/helix/users',
        source: '',
        status: 401,
        body: { error: '', status: 401, message: '' },
      }),
  ]);
  for (const name of [
    'whoYouAre',
    'youInTheChannel',
    'theChannel',
    'message',
    'messageArrived',
    'deleted',
    'timedOut',
    'banned',
  ] as const) {
    const [url] = chat[name].source.split('#');
    checks.push([`chat, ${chat[name].lines[0].split(' ')[2]}`, async () => compareTags(chat[name].lines[0], await doc(url))]);
  }
  checks.push(['chat as a guest', askChat]);
  checks.push(['wss://events.7tv.io/v3', askForEvents]);
  checks.push(["POST https://gql.twitch.tv/gql (Twitch has no page about it)", askForVideo]);

  const results = await Promise.all(
    checks.map(async ([name, check]) => {
      const changes = await check().catch((error) => [`could not be checked: ${error.message}`]);
      return { name, changes: [...new Set(changes)] };
    }),
  );
  const changed = results.filter(({ changes }) => changes.length);
  const lines = [`Checked ${results.length} calls, and ${changed.length || 'none'} changed.`];
  for (const { name, changes } of changed) lines.push('', name, ...changes.map((change) => `- ${change}`));
  const text = lines.join('\n');
  console.log(text);
  if (process.env.GITHUB_STEP_SUMMARY) await Bun.write(process.env.GITHUB_STEP_SUMMARY, `${text}\n`);
  if (changed.length) process.exit(1);
}

if (import.meta.main) await main();
