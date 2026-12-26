// What the pretend Twitch promises, and that it says what the shared cases in
// test/cases say, so that a fact about Twitch is only ever changed in one place.
import { afterAll, beforeEach, describe, expect, test } from 'bun:test';
import { Glob } from 'bun';
import { join } from 'node:path';
import { start } from './server.ts';
import { listParts } from './stream.ts';

const cases = join(import.meta.dir, '../test/cases');
const read = (file: string) => Bun.file(join(cases, file)).json();

const server = start({ port: 0 });
const host = `localhost:${server.port}`;
const at = (real: string) => real.replace(/^(http|ws)s?:\//, `$1://${host}`);
const tell = (order: object) =>
  fetch(`http://localhost:${server.controlPort}/pretend`, { method: 'POST', body: JSON.stringify(order) });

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
    const { heard } = (await (await fetch(`http://localhost:${server.controlPort}/pretend`)).json()) as any;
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

  test('a stream can end, and somebody can be blocked and unblocked', async () => {
    const token = (await signIn()).get('access_token');
    const names = async (url: string, field: string) =>
      (await (await get(url, token)).json()).data.map((it: any) => it[field]);
    const streams = 'https://api.twitch.tv/helix/streams';
    expect(await names(streams, 'user_login')).toContain('birch');
    await tell({ do: 'end stream', channel: 'birch' });
    expect(await names(streams, 'user_login')).not.toContain('birch');

    const list = 'https://api.twitch.tv/helix/users/blocks';
    await get(`${list}?target_user_id=1002`, token, { method: 'PUT' });
    expect(await names(`${list}?broadcaster_id=9001`, 'display_name')).toEqual(['Hazel', 'Nettle']);
    await get(`${list}?target_user_id=1002`, token, { method: 'DELETE' });
    expect(await names(`${list}?broadcaster_id=9001`, 'display_name')).toEqual(['Nettle']);
  });

  test("an emote's page is there for each service", async () => {
    for (const address of ['7tv.app/emotes', 'betterttv.com/emotes', 'www.frankerfacez.com/emoticon']) {
      expect(await (await get(`https://${address}/77`)).text()).toContain('The page of emote 77');
    }
  });

  test('somebody can be made to talk', async () => {
    const chat = await openChat('', 'justinfan888');
    await chat.settle();
    await tell({ do: 'say', channel: 'mapletree', from: 'Rowan', text: 'Still here' });
    expect((await chat.settle()).at(-2)).toEndWith('PRIVMSG #mapletree :Still here');
  });

  test('offline, nothing answers and chat is gone, until it comes back at the same address', async () => {
    const chat = await openChat('', 'justinfan888');
    await tell({ do: 'go offline' });
    await chat.closed;
    await expect(get('https://api.betterttv.net/3/cached/badges')).rejects.toBeDefined();
    await tell({ do: 'go online' });
    expect((await get('https://api.betterttv.net/3/cached/badges')).status).toBe(200);
  });

  test('on hotel wifi every answer is a page, and chat does not open', async () => {
    await tell({ do: 'be a hotel' });
    const answer = await get('https://api.twitch.tv/helix/users');
    expect(answer.status).toBe(200);
    expect(await answer.text()).toContain('Agree to our terms');
    await expect(openChat('', 'justinfan888')).rejects.toBeDefined();
    await tell({ do: 'be a hotel', stop: true });
    expect((await get('https://api.betterttv.net/3/cached/badges')).headers.get('content-type')).toContain('json');
  });

  test('a sign-in can miss a permission, and the next one has it', async () => {
    const emotes = 'https://api.twitch.tv/helix/chat/emotes/user?user_id=9001';
    await tell({ do: 'leave out', permission: 'user:read:emotes' });
    const before = (await signIn()).get('access_token');
    await tell({ do: 'behave' });
    const after = (await signIn()).get('access_token');
    expect((await get(emotes, before)).status).toBe(401);
    expect((await get(emotes, after)).status).toBe(200);
  });

  test('a channel adds the emotes for following it to your own', async () => {
    const emotes = 'https://api.twitch.tv/helix/chat/emotes/user?user_id=9001';
    const token = (await signIn()).get('access_token');
    const namesAt = async (url: string) => {
      const { data } = await (await get(url, token)).json();
      return data.map((it: { name: string }) => it.name);
    };
    expect(await namesAt(emotes)).toEqual(['treeWave', 'rowanLove', 'rowanHype']);
    expect(await namesAt(`${emotes}&broadcaster_id=2002`)).toEqual(['treeWave', 'rowanLove', 'rowanHype', 'mapleHi']);
    expect(await namesAt(`${emotes}&broadcaster_id=1001`)).toEqual(['treeWave', 'rowanLove', 'rowanHype', 'rowanHi']);
    expect(await namesAt(`${emotes}&broadcaster_id=1002`)).toEqual(['treeWave', 'rowanLove', 'rowanHype']);
  });

  test('a channel that is not followed anymore is gone from both lists', async () => {
    const token = (await signIn()).get('access_token');
    const lists = ['streams/followed?user_id=9001', 'channels/followed?user_id=9001'];
    const isIn = async (list: string) => {
      const { data } = await (await get(`https://api.twitch.tv/helix/${list}`, token)).json();
      return data.some((it: Record<string, string>) => (it.user_login ?? it.broadcaster_login) === 'rowan');
    };
    expect(await Promise.all(lists.map(isIn))).toEqual([true, true]);
    await tell({ do: 'unfollow', channel: 'rowan' });
    expect(await Promise.all(lists.map(isIn))).toEqual([false, false]);
  });

  test('everything that was wrong is right again after behave, and who is signed in stays', async () => {
    const token = (await signIn()).get('access_token');
    await tell({ do: 'fail', call: 'helix' });
    await tell({ do: 'behave' });
    expect((await get('https://api.twitch.tv/helix/users', token)).status).toBe(200);
  });

  test('an order it does not know is refused', async () => {
    expect((await tell({ do: 'explode' })).status).toBe(400);
  });
});

describe('a second account', () => {
  test('it signs in as somebody else, who is told so everywhere', async () => {
    const token = (await signIn("Use Hazel's account")).get('access_token')!;
    const answer = await (await get('https://id.twitch.tv/oauth2/validate', token)).json();
    expect(answer).toMatchObject({ user_id: '1002', login: 'hazel' });
    const users = await (await get('https://api.twitch.tv/helix/users', token)).json();
    expect(users.data.map((it: any) => it.login)).toEqual(['hazel']);
    expect((await (await openChat(token, 'hazel')).settle()).join()).toContain('display-name=Hazel');
  });
});

describe('moderating', () => {
  const ban = (token: string, data: object) =>
    fetch(at('https://api.twitch.tv/helix/moderation/bans?broadcaster_id=1001&moderator_id=9001'), {
      method: 'POST',
      headers: { authorization: `Bearer ${token}`, 'client-id': 'frosty' },
      body: JSON.stringify({ data }),
    });

  test('Willow moderates Rowan and nobody else', async () => {
    const token = (await signIn()).get('access_token')!;
    const role = async (channel: string) =>
      (await (await openChat(token, 'willow', channel)).settle()).find((it) => it.includes(' USERSTATE '))!;
    expect(await role('rowan')).toContain('mod=1');
    expect(await role('mapletree')).toContain('mod=0');
  });

  test('chat hears about a deleted message, a timeout and a ban, and it is all written down', async () => {
    const token = (await signIn()).get('access_token')!;
    const chat = await openChat(token, 'willow', 'rowan');
    const line = (await chat.settle()).find((it) => it.endsWith('Buy my seeds, very cheap'))!;
    const id = line.match(/;id=([^;]+)/)![1];
    const call = `https://api.twitch.tv/helix/moderation/chat?broadcaster_id=1001&moderator_id=9001&message_id=${id}`;
    expect((await get(call, token, { method: 'DELETE' })).status).toBe(204);
    await ban(token, { user_id: '1003', duration: 600 });
    await ban(token, { user_id: '1003' });
    const heard = (await chat.settle()).slice(-4, -1);
    expect(heard[0]).toMatch(new RegExp(`target-msg-id=${id};.* CLEARMSG #rowan :Buy my seeds, very cheap$`));
    expect(heard[1]).toMatch(/ban-duration=600;.*target-user-id=1003;.* CLEARCHAT #rowan :aspen$/);
    expect(heard[2]).toMatch(/^@room-id=1001;target-user-id=1003;.* CLEARCHAT #rowan :aspen$/);
    const { moderation } = await (await fetch(`http://localhost:${server.controlPort}/pretend`)).json();
    expect(moderation).toEqual(['delete Buy my seeds, very cheap', 'time out Aspen', 'ban Aspen']);
  });

  test('a room that goes to emotes only says so, and only there', async () => {
    const mapletree = await openChat('', 'justinfan888');
    const rowan = await openChat('', 'justinfan777', 'rowan');
    await Promise.all([mapletree.settle(), rowan.settle()]);
    expect((await tell({ do: 'allow only emotes', channel: 'rowan' })).status).toBe(200);
    expect((await rowan.settle()).slice(-3, -1)).toEqual([
      '@msg-id=emote_only_on :tmi.twitch.tv NOTICE #rowan :This room is now in emote-only mode.',
      '@emote-only=1;room-id=1001 :tmi.twitch.tv ROOMSTATE #rowan',
    ]);
    expect((await mapletree.settle()).join()).not.toContain('NOTICE');
  });

  test('somebody else can delete a message, and it says when there is none', async () => {
    const chat = await openChat('', 'justinfan888');
    await chat.settle();
    expect((await tell({ do: 'delete', text: 'Good morning' })).status).toBe(200);
    expect((await chat.settle()).at(-2)).toEndWith('CLEARMSG #mapletree :Good morning everyone');
    expect((await tell({ do: 'delete', text: 'Nobody said this' })).status).toBe(404);
  });
});

describe('a crowd', () => {
  test('it writes until it is told to be quiet', async () => {
    const chat = await openChat('', 'justinfan888');
    const before = (await chat.settle()).length;
    await tell({ do: 'talk a lot', channel: 'mapletree', perSecond: 100 });
    await Bun.sleep(300);
    await tell({ do: 'be quiet' });
    const after = (await chat.settle()).length;
    expect(after - before).toBeGreaterThan(10);
    expect(chat.lines.at(-2)).toContain('display-name=Acorn');
    await Bun.sleep(50);
    expect((await chat.settle()).length).toBe(after + 1);
  });

  test('a part of it can be timed out at once', async () => {
    const chat = await openChat('', 'justinfan888');
    await chat.settle();
    expect((await tell({ do: 'silence the crowd', channel: 'mapletree', first: 7, last: 9 })).status).toBe(200);
    const heard = (await chat.settle()).filter((it) => it.includes(' CLEARCHAT '));
    expect(heard.map((it) => it.split(' :').at(-1))).toEqual(['acorn7', 'acorn8', 'acorn9']);
    expect(heard[0]).toContain('ban-duration=600;');
  });

  test('everybody in it has a profile', async () => {
    const token = (await signIn()).get('access_token');
    const { data } = await (await get('https://api.twitch.tv/helix/users?id=70001&id=70300', token)).json();
    expect(data.map((it: any) => it.display_name)).toEqual(['Acorn1', 'Acorn300']);
  });
});

describe('emotes', () => {
  test('MapleTree can have as many as somebody asks for, each with its own name and picture', async () => {
    const url = 'https://7tv.io/v3/users/twitch/2002';
    await tell({ do: 'have emotes', count: 200 });
    const { emote_set } = await (await get(url)).json();
    expect(emote_set.emotes).toHaveLength(200);
    expect(new Set(emote_set.emotes.map((it: any) => it.name + it.id)).size).toBe(200);
    expect(emote_set.emotes[199].data.host.url).toEndWith(`${emote_set.emotes[199].id}`);
  });

  test('a new one is told like the shared record of it, with and without who added it', async () => {
    const [record] = (await read('records/seven-tv-events.json')).filter(
      (it: any) => JSON.stringify(it).includes('emote_set.update') && JSON.stringify(it).includes('pushed'),
    );
    expect(record).toBeDefined();
    const events = new WebSocket(at('wss://events.7tv.io/v3'));
    const heard: any[] = [];
    events.addEventListener('message', ({ data }) => heard.push(JSON.parse(`${data}`)));
    await new Promise((done) => events.addEventListener('open', done));
    const object_id = '01J0000000000000000MAP1E00';
    events.send(JSON.stringify({ op: 35, d: { type: 'emote_set.update', condition: { object_id } } }));
    await Bun.sleep(50);
    await tell({ do: 'add an emote', name: 'newLeaf', by: 'Rowan' });
    await tell({ do: 'add an emote', name: 'oldLeaf' });
    await Bun.sleep(50);
    const [, known, unknown] = heard;
    expect(known.d.body).toMatchObject({ id: object_id, actor: { display_name: 'Rowan' } });
    expect(known.d.body.pushed[0].value).toMatchObject({ name: 'newLeaf', data: { name: 'newLeaf' } });
    expect(unknown.d.body).not.toHaveProperty('actor');
  });

  test('one emote moves', async () => {
    const answer = await get('https://cdn.betterttv.net/emote/5b0000000000000000000103/3x');
    expect(Buffer.from(await answer.arrayBuffer()).toString('latin1', 0, 6)).toBe('GIF89a');
  });
});

/** The kinds of stream in a part of an MPEG-TS video, from its program map. */
function kindsIn(part: Uint8Array): number[] {
  for (let at = 0; at < part.length; at += 188) {
    const id = ((part[at + 1] & 0x1f) << 8) | part[at + 2];
    if (id !== 0x1000) continue;
    const table = at + 5 + part[at + 4];
    const end = table + 3 + (((part[table + 1] & 0x0f) << 8) | part[table + 2]) - 4;
    const kinds: number[] = [];
    let entry = table + 12 + (((part[table + 10] & 0x0f) << 8) | part[table + 11]);
    for (; entry < end; entry += 5 + (((part[entry + 3] & 0x0f) << 8) | part[entry + 4])) kinds.push(part[entry]);
    return kinds;
  }
  return [];
}

describe('the video', () => {
  const playlist = (channel: string) => get(`https://usher.ttvnw.net/api/channel/hls/${channel}.m3u8`);

  test('there is none until somebody asks, and then only for live channels', async () => {
    expect((await playlist('mapletree')).status).toBe(404);
    await tell({ do: 'show video' });
    expect((await playlist('mapletree')).status).toBe(200);
    expect((await playlist('hazel')).status).toBe(404);
  });

  test('each quality lists parts that are there', async () => {
    await tell({ do: 'show video' });
    const list = await (await playlist('mapletree')).text();
    const qualities = list.split('\n').filter((it) => it.startsWith('http'));
    expect(qualities).toHaveLength(4);
    const parts = await (await fetch(qualities[0])).text();
    const names = parts.split('\n').filter((it) => it.endsWith('.ts'));
    expect(names).toHaveLength(15);
    for (const name of [names[0], names[14]]) {
      const part = await fetch(new URL(name, qualities[0]));
      expect(new Uint8Array(await part.arrayBuffer())[0]).toBe(0x47);
    }
  });

  test('a video breaks as often as it is told to, each time after a few good seconds', async () => {
    await tell({ do: 'show video' });
    const load = async () => (await (await playlist('mapletree')).text()).split('\n').find((it) => it.startsWith('http'))!;
    const breaks = async (address: string) => {
      const names = (await (await fetch(address)).text()).split('\n').filter((it) => it.endsWith('.ts'));
      const next = `${Number(names.at(-1)!.match(/\d+/)![0]) + 1}.ts`;
      const starts = [names.at(-1)!, next].map(async (name) =>
        new Uint8Array(await (await fetch(new URL(name, address))).arrayBuffer())[0] === 0x47);
      const [now, soon] = await Promise.all(starts);
      expect(now).toBeTrue();
      return !soon;
    };
    const first = await load();
    expect(await breaks(first)).toBeFalse();
    await tell({ do: 'break video', times: 2 });
    expect(await breaks(first)).toBeTrue();
    expect(await breaks(await load())).toBeTrue();
    expect(await breaks(await load())).toBeFalse();

    await tell({ do: 'break video', times: 9 });
    await tell({ do: 'behave' });
    expect(await breaks(await load())).toBeFalse();
  });

  // The app's player asks twice, once to play it and once for the list of qualities.
  test('asking twice for one video gives the same one, and it breaks', async () => {
    await tell({ do: 'show video' });
    const address = 'https://usher.ttvnw.net/api/v2/channel/hls/mapletree.m3u8?p=';
    const ask = async (p: number) => (await get(`${address}${p}`)).text();
    const first = await ask(1);
    expect(await ask(1)).toBe(first);
    await tell({ do: 'break video', times: 2 });
    const waiting = tell({ do: 'wait for a new video' });
    expect((await tell({ do: 'wait for a new video', seconds: 0 })).status).toBe(504);
    const second = await ask(2);
    expect((await waiting).status).toBe(200);
    expect(second).not.toBe(first);
    expect(await ask(2)).toBe(second);
    const breaks = async (list: string) => {
      const quality = list.split('\n').find((it) => it.startsWith('http'))!;
      const last = (await (await fetch(quality)).text()).match(/(\d+)\.ts\n*$/)![1];
      const next = await fetch(new URL(`${Number(last) + 1}.ts`, quality));
      return new Uint8Array(await next.arrayBuffer())[0] !== 0x47;
    };
    expect(await breaks(second)).toBeTrue();
    expect(await breaks(await ask(3))).toBeFalse();
  });

  // An iPhone stops at a quality that says it's only sound and then has a picture,
  // or that names a group nobody described.
  test('the quality with only the sound has no picture in it', async () => {
    await tell({ do: 'show video' });
    const list = await (await playlist('mapletree')).text();
    expect(list).not.toContain('VIDEO=');
    const address = list.trim().split('\n').at(-1)!;
    expect(address).toEndWith('/audio_only.m3u8');
    const names = (await (await fetch(address)).text()).split('\n').filter((it) => it.endsWith('.ts'));
    expect(names).toHaveLength(15);
    for (const name of names) {
      const part = new Uint8Array(await (await fetch(new URL(name, address))).arrayBuffer());
      // 0x1B would be a picture, and 0x0F is sound.
      expect(kindsIn(part), name).toEqual([0x0f]);
    }
  });

  test('the list moves on by one part each two seconds, and says where the picture starts over', () => {
    const at = (seconds: number) => listParts(seconds * 1000).text();
    const number = (list: string, name: string) => Number(list.match(new RegExp(`${name}:(\\d+)`))![1]);
    return Promise.all([at(100_000), at(100_002), at(100_020)]).then(([now, next, later]) => {
      expect(number(next, 'MEDIA-SEQUENCE')).toBe(number(now, 'MEDIA-SEQUENCE') + 1);
      expect(number(later, 'DISCONTINUITY-SEQUENCE')).toBe(number(now, 'DISCONTINUITY-SEQUENCE') + 1);
      expect(now).toMatch(/9\.ts\n#EXT-X-DISCONTINUITY\n#EXT-X-PROGRAM-DATE-TIME:\S+\n#EXTINF:2\.000,live\n\d*0\.ts/);
    });
  });

  test("Twitch's own player has the button the app hides", async () => {
    const page = await (await get('https://player.twitch.tv/?channel=mapletree')).text();
    expect(page).toContain('data-a-target="player-overlay-play-button"');
  });
});
