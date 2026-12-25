// What the pretend Twitch promises, and that it says what the shared cases in
// test/cases say, so that a fact about Twitch is only ever changed in one place.
import { afterAll, beforeEach, describe, expect, test } from 'bun:test';
import { Glob } from 'bun';
import { join } from 'node:path';
import { start } from './server.ts';

const cases = join(import.meta.dir, '../test/cases');
const read = (file: string) => Bun.file(join(cases, file)).json();

const server = start({ port: 0 });
const host = `localhost:${server.port}`;
const at = (real: string) => real.replace(/^(http|ws)s?:\//, `$1://${host}`);
const tell = (order: object) =>
  fetch(`http://${host}/pretend`, { method: 'POST', body: JSON.stringify(order) });

beforeEach(async () => {
  await tell({ do: 'reset' });
  server.unknown.clear();
});
afterAll(() => server.stop());

const scopes =
  'chat:read chat:edit user:read:follows user:read:blocked_users user:manage:blocked_users ' +
  'user:manage:chat_color user:read:emotes user:read:moderated_channels moderator:manage:chat_messages ' +
  'moderator:manage:banned_users';

/** Goes through the login page the way a person does. */
async function signIn(answer = 'Authorize', scope = scopes) {
  const back = `http://${host}/twitch.tv/login`;
  const ask = { client_id: 'frosty', redirect_uri: back, response_type: 'token', scope, force_verify: 'true' };
  const url = at(`https://id.twitch.tv/oauth2/authorize?${new URLSearchParams(ask)}`);
  const page = await (await fetch(url)).text();
  const [, href] = page.match(new RegExp(`<a href="([^"]*)">${answer}</a>`))!;
  const answered = await fetch(new URL(href.replaceAll('&amp;', '&'), url), { redirect: 'manual' });
  const location = answered.headers.get('location')!;
  expect(location).toStartWith(back);
  return new URLSearchParams(location.slice(back.length + 1));
}

const get = (real: string, token?: string | null, init: RequestInit = {}) =>
  fetch(at(real), {
    ...init,
    headers: token ? { authorization: `Bearer ${token}`, 'client-id': 'frosty' } : {},
  });

/** Joins chat and gives back a way to talk and to wait for a line. */
async function openChat(token: string, login = 'willow', channel = 'mapletree') {
  const socket = new WebSocket(at('wss://irc-ws.chat.twitch.tv:443'));
  const lines: string[] = [];
  const closed = new Promise((done) => socket.addEventListener('close', done));
  socket.addEventListener('message', ({ data }) => {
    lines.push(...`${data}`.split('\r\n').filter(Boolean));
  });
  await new Promise((done, fail) => {
    socket.addEventListener('open', done);
    socket.addEventListener('error', fail);
  });
  const send = (line: string) => socket.send(line);
  send('CAP REQ :twitch.tv/tags twitch.tv/commands');
  send(`PASS oauth:${token}`);
  send(`NICK ${login}`);
  send(`JOIN #${channel}`);
  /** Waits for the server to have answered everything sent so far. */
  const settle = async () => {
    const id = `settled-${Math.random()}`;
    send(`PING :${id}`);
    while (!lines.some((line) => line.endsWith(id))) await Bun.sleep(1);
    return lines;
  };
  return { send, settle, lines, closed };
}

describe('signing in', () => {
  test('the login page hands out a token that says who it is and what it may do', async () => {
    const token = (await signIn()).get('access_token');
    const answer = await get('https://id.twitch.tv/oauth2/validate', token);
    expect(await answer.json()).toMatchObject({ user_id: '9001', login: 'willow', scopes: scopes.split(' ') });
  });

  test('refusing on the login page sends back an error and no token', async () => {
    const answer = await signIn('Refuse');
    expect(answer.get('error')).toBe('access_denied');
    expect(answer.has('access_token')).toBeFalse();
  });

  test('a page asked to send the sign-in somewhere else refuses', async () => {
    const ask = { client_id: 'frosty', redirect_uri: 'https://example.com', response_type: 'token', scope: 'chat:read' };
    const answer = await get(`https://id.twitch.tv/oauth2/authorize?${new URLSearchParams(ask)}`);
    expect(answer.status).toBe(400);
  });

  test("a guest's token belongs to nobody", async () => {
    const answer = await get('https://id.twitch.tv/oauth2/token?client_id=frosty', null, { method: 'POST' });
    const { access_token } = (await answer.json()) as { access_token: string };
    const checked = await (await get('https://id.twitch.tv/oauth2/validate', access_token)).json();
    expect(checked).toMatchObject({ scopes: null });
    expect(checked).not.toHaveProperty('user_id');
  });

  test('a sign-in that expired is refused the way the shared cases say', async () => {
    const token = (await signIn()).get('access_token');
    await tell({ do: 'expire sign-ins' });
    const refusal = (await read('api/signing_in.json')).find(
      (it: any) => it.name === 'a token Twitch no longer accepts',
    ).given.servers[0];
    const answer = await get('https://id.twitch.tv/oauth2/validate', token);
    expect({ status: answer.status, body: await answer.json() }).toEqual(refusal);
    expect((await get('https://api.twitch.tv/helix/users', token)).status).toBe(401);
  });
});

describe('the API', () => {
  test('everything the shared cases have the app ask for has an answer', async () => {
    const token = (await signIn()).get('access_token');
    const asked = new Map<string, string>();
    for await (const file of new Glob('api/*.json').scan(cases)) {
      for (const { then } of await read(file)) {
        for (const { method, url, query } of then.requests ?? []) {
          if (!url.startsWith('https:') || url.includes('example.com')) continue;
          asked.set(`${url}?${new URLSearchParams(query)}`, method);
        }
      }
    }
    expect(asked.size).toBeGreaterThan(30);
    for (const [url, method] of asked) {
      expect((await get(url, token, { method })).status, `${method} ${url}`).not.toBe(400);
    }
    expect([...server.unknown]).toEqual([]);
  });

  /** Where the pretend Twitch has each record the app reads. */
  const records: Record<string, [url: string, inside?: string]> = {
    user: ['https://api.twitch.tv/helix/users', 'data.0'],
    'blocked user': ['https://api.twitch.tv/helix/users/blocks?broadcaster_id=9001', 'data.0'],
    streams: ['https://api.twitch.tv/helix/streams'],
    channel: ['https://api.twitch.tv/helix/channels?broadcaster_id=2002', 'data.0'],
    'found channel': ['https://api.twitch.tv/helix/search/channels?query=maple', 'data.0'],
    'followed channels': ['https://api.twitch.tv/helix/channels/followed?user_id=9001'],
    categories: ['https://api.twitch.tv/helix/games/top'],
    'shared chat': ['https://api.twitch.tv/helix/shared_chat/session?broadcaster_id=5005', 'data.0'],
    'Twitch emote': ['https://api.twitch.tv/helix/chat/emotes?broadcaster_id=2002', 'data.0'],
    'Twitch badge': ['https://api.twitch.tv/helix/chat/badges/global', 'data.0.versions.0'],
    'BTTV emote': ['https://api.betterttv.net/3/cached/emotes/global', '0'],
    'BTTV channel': ['https://api.betterttv.net/3/cached/users/twitch/2002'],
    'BTTV badge': ['https://api.betterttv.net/3/cached/badges', '0'],
    'FFZ emote': ['https://api.frankerfacez.com/v1/set/global', 'sets.3.emoticons.0'],
    'FFZ badge': ['https://api.frankerfacez.com/v1/badges/ids', 'badges.0'],
    'FFZ room': ['https://api.frankerfacez.com/v1/room/id/2002', 'room'],
    '7TV emote': ['https://7tv.io/v3/emote-sets/global', 'emotes.0'],
    'stream token': ['https://gql.twitch.tv/gql'],
  };
  const inside = (value: any, path = '') =>
    path.split('.').filter(Boolean).reduce((it, key) => it?.[key], value);

  test('each record has every field the app reads', async () => {
    const token = (await signIn()).get('access_token');
    const cases = await read('records/required-fields.json');
    for (const { given, then } of cases) {
      // The app keeps one of these itself, and the other tells of a live change.
      if (['saved emote', '7TV event'].includes(given.record)) continue;
      const [url, path] = records[given.record];
      const record = inside(await (await get(url, token)).json(), path);
      for (const field of then.required) {
        const parent = field.split('.').slice(0, -1).join('.');
        if (then.optional.includes(parent) && !inside(record, parent)) continue;
        expect(inside(record, field), `${given.record}: ${field}`).toBeDefined();
      }
    }
  });

  test('a call needs the permission that Twitch asks for', async () => {
    const token = (await signIn('Authorize', 'chat:read')).get('access_token');
    const url = 'https://api.twitch.tv/helix/streams/followed?user_id=9001';
    expect((await get(url, token)).status).toBe(401);
  });

  test('only the people and channels that were asked for come back', async () => {
    const token = (await signIn()).get('access_token');
    const names = async (path: string, field: string) =>
      ((await (await get(`https://api.twitch.tv/helix/${path}`, token)).json()) as any).data.map((it: any) => it[field]);

    expect(await names('users', 'login')).toEqual(['willow']);
    expect(await names('users?login=rowan&login=nobody', 'login')).toEqual(['rowan']);
    expect(await names('streams?user_login=hazel', 'user_login')).toEqual([]);
    expect(await names('streams?game_id=502', 'user_login')).toEqual(['mapletree']);
    expect(await names('search/channels?query=MAPLE', 'display_name')).toEqual(['MapleTree']);
    expect(await names('chat/emotes?broadcaster_id=1001', 'name')).toEqual([]);
  });

  test('pictures and moments are ready to use', async () => {
    const token = (await signIn()).get('access_token');
    const { data } = (await (await get('https://api.twitch.tv/helix/streams?user_login=rowan', token)).json()) as any;
    expect(Date.now() - Date.parse(data[0].started_at)).toBeWithin(7_190_000, 7_210_000);
    const picture = await fetch(data[0].thumbnail_url.replace('{width}x{height}', '440x248'));
    expect(picture.headers.get('content-type')).toBe('image/png');
    const sevenTV = (await (await get('https://7tv.io/v3/emote-sets/global')).json()) as any;
    expect(sevenTV.emotes[0].data.host.url).toStartWith(`//${host}/cdn.7tv.app/`);
  });
});

describe('chat', () => {
  test('someone signed in is welcomed with the lines of the shared cases', async () => {
    const chat = await openChat((await signIn()).get('access_token')!);
    const lines = await chat.settle();
    const [welcome] = (await read('chat/connecting.json')).find(
      (it: any) => it.name === 'chat is connected once the server says welcome',
    ).when;
    expect(lines).toContain(welcome.server);
    expect(lines.filter((line) => line.includes(' USERSTATE #mapletree'))).toHaveLength(1);
    expect(lines.filter((line) => line.includes(' PRIVMSG #mapletree '))).not.toBeEmpty();
  });

  test('a line has every tag that the shared cases count on', async () => {
    const chat = await openChat((await signIn()).get('access_token')!);
    chat.send('PRIVMSG #mapletree :Hello');
    const tags = (line: string) => line.split(' ')[0].slice(1).split(';').map((tag) => tag.split('=')[0]);
    const command = (line: string) => line.split(' ')[2];
    const sent = await chat.settle();
    let checked = 0;
    for (const file of ['sending', 'replies']) {
      for (const { when = [] } of await read(`chat/${file}.json`)) {
        for (const line of when.flatMap((it: any) => it.server ?? [])) {
          if (!['PRIVMSG', 'USERSTATE'].includes(command(line))) continue;
          const ours = sent.filter((it) => command(it) === command(line)).flatMap(tags);
          expect(ours).toContainValues(tags(line).filter((tag: string) => !tag.startsWith('reply-')));
          checked++;
        }
      }
    }
    expect(checked).toBeGreaterThan(20);
  });

  test('a guest may read, and is never told they can write', async () => {
    const chat = await openChat('anything', 'justinfan888');
    const lines = await chat.settle();
    expect(lines.some((line) => line.includes(' PRIVMSG '))).toBeTrue();
    expect(lines.some((line) => line.includes('USERSTATE'))).toBeFalse();
  });

  test('a sign-in that expired is turned away', async () => {
    const token = (await signIn()).get('access_token')!;
    await tell({ do: 'expire sign-ins' });
    const chat = await openChat(token);
    await chat.closed;
    expect(chat.lines).toContain(':tmi.twitch.tv NOTICE * :Login authentication failed');
  });

  test('a message is confirmed to its writer and shown to everyone else', async () => {
    const token = (await signIn()).get('access_token')!;
    const [willow, guest] = [await openChat(token), await openChat('', 'justinfan888')];
    await guest.settle();
    willow.send('@reply-parent-msg-id=m1 PRIVMSG #mapletree :Hello');
    const confirmed = (await willow.settle()).filter((line) => /;id=[^;]+;.* USERSTATE /.test(line));
    expect(confirmed).toHaveLength(1);
    expect((await guest.settle()).at(-2)).toEndWith('PRIVMSG #mapletree :Hello');
    const { heard } = (await (await fetch(`http://${host}/pretend`)).json()) as any;
    expect(heard).toEqual(['@reply-parent-msg-id=m1 PRIVMSG #mapletree :Hello']);
  });

  test('it says nothing about a channel that does not exist', async () => {
    const chat = await openChat('', 'justinfan888', 'nowhere');
    expect((await chat.settle()).some((line) => line.includes('#nowhere'))).toBeFalse();
  });
});

describe('misbehaving', () => {
  test('dropped chat stays away as long as it was told to', async () => {
    const chat = await openChat('', 'justinfan888');
    await chat.settle();
    await tell({ do: 'drop chat', seconds: 0.2 });
    await chat.closed;
    expect(openChat('', 'justinfan888')).rejects.toBeDefined();
    await Bun.sleep(250);
    expect((await (await openChat('', 'justinfan888')).settle()).length).toBeGreaterThan(5);
  });

  test('a lost message gets no answer, and nothing after it on that line does either', async () => {
    const chat = await openChat((await signIn()).get('access_token')!);
    const before = (await chat.settle()).length;
    await tell({ do: 'lose a message' });
    chat.send('PRIVMSG #mapletree :Hello');
    chat.send('PING :anyone');
    await Bun.sleep(100);
    expect(chat.lines).toHaveLength(before);

    const again = await openChat((await signIn()).get('access_token')!);
    again.send('PRIVMSG #mapletree :Hello');
    expect((await again.settle()).at(-2)).toEndWith('USERSTATE #mapletree');
  });

  test('it says when somebody is back in chat after a lost message', async () => {
    const token = (await signIn()).get('access_token')!;
    const chat = await openChat(token);
    await tell({ do: 'lose a message' });
    let isBack = false;
    const back = tell({ do: 'wait for chat' }).then(() => (isBack = true));
    await Bun.sleep(150);
    chat.send('PRIVMSG #mapletree :Hello');
    await Bun.sleep(150);
    expect(isBack).toBeFalse();

    await openChat(token);
    await back;
    expect(isBack).toBeTrue();
  });

  test('waiting for chat ends with a failure when nobody comes', async () => {
    const answer = await tell({ do: 'wait for chat', seconds: 0.2 });
    expect(answer.status).toBe(504);
  });

  test('what somebody wrote before the app came in has the same id each time', async () => {
    const ids = [];
    for (const _ of ['before', 'after']) {
      const lines = await (await openChat('', 'justinfan888')).settle();
      ids.push(lines.find((line) => line.endsWith('rake?'))!.match(/;id=([^;]+)/)![1]);
    }
    expect(ids).toEqual(['who-wants-to-help', 'who-wants-to-help']);
  });

  test('a call can be told to fail or to wait, and only that one', async () => {
    await tell({ do: 'fail', call: 'emotes/global', status: 503 });
    await tell({ do: 'be slow', call: 'badges', seconds: 0.2 });
    const from = Date.now();
    expect((await get('https://api.betterttv.net/3/cached/emotes/global')).status).toBe(503);
    expect(Date.now() - from).toBeLessThan(150);
    expect((await get('https://api.betterttv.net/3/cached/badges')).status).toBe(200);
    expect(Date.now() - from).toBeGreaterThanOrEqual(200);
  });

  test('somebody can be made to talk', async () => {
    const chat = await openChat('', 'justinfan888');
    await chat.settle();
    await tell({ do: 'say', channel: 'mapletree', from: 'Rowan', text: 'Still here' });
    expect((await chat.settle()).at(-2)).toEndWith('PRIVMSG #mapletree :Still here');
  });

  test('an order it does not know is refused', async () => {
    expect((await tell({ do: 'explode' })).status).toBe(400);
  });
});
