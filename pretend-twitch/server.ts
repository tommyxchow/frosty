// A pretend Twitch for a test build of Frosty. It knows only made-up people, and
// answers what data/ says. docs/pretend-twitch.md has how to run it and why.
//
//   bun pretend-twitch/server.ts            on port 4000, and told what to do on 4001
//
// Every service is behind this one address, with its real host first in the path:
// https://api.twitch.tv/helix/users is http://localhost:4000/api.twitch.tv/helix/users.
import type { ServerWebSocket } from 'bun';
import { join } from 'node:path';
import { deflateSync } from 'node:zlib';
import chat from './data/chat.json';
import otherServices from './data/other-services.json';
import signIn from './data/sign-in.json';
import twitchApi from './data/twitch-api.json';
import { listQualities, newest, streamFile, webPlayer } from './stream.ts';

type Json = Record<string, any>;

/** One entry of a file in data/. docs/pretend-twitch.md explains each field. */
export type Answer = {
  call: string;
  source: string;
  scope?: string;
  needs?: string[];
  filter?: Record<string, string | undefined>;
  orWhoseTokenItIs?: string;
  search?: string[];
  only?: Record<string, string | undefined>;
  realCall?: string;
  status?: number;
  body?: any;
};

export const answers: Answer[] = [...twitchApi, ...signIn, ...otherServices];

const helix = 'https://api.twitch.tv/helix/';
const bodyOf = (call: string): Json[] => twitchApi.find((it) => it.call.endsWith(call))!.body!.data as Json[];
const people = bodyOf('helix/users');
const channels = bodyOf('helix/channels');
/** Where Willow is a moderator. */
const moderated = new Set(bodyOf('moderation/channels').map((it) => it.broadcaster_login));
const blockedAtFirst = bodyOf('helix/users/blocks');
const willow = people.find((it) => it.login === 'willow')!;

/** Somebody of a crowd too big to write down, like Acorn7. Their address has the number too. */
function acorn(number: number): Json {
  const picture = 'https://static-cdn.jtvnw.net/jtv_user_pictures/acorn-profile_image-300x300.png';
  return {
    ...willow,
    id: `${70_000 + number}`,
    login: `acorn${number}`,
    display_name: `Acorn${number}`,
    profile_image_url: picture,
  };
}
const crowd = Array.from({ length: 300 }, (_, index) => acorn(index + 1));
const everybody = [...people, ...crowd];

/** What the pretend Twitch can be told to do wrong, all off until asked. */
const wellBehaved = {
  /** Chat takes no connections before this moment, and drops the ones it has. */
  chatDownUntil: 0,
  /** Chat takes the next message and never says anything again on that connection. */
  losesNextMessage: false,
  /** Calls whose address has `call` in it get `status`, or wait `seconds`. */
  trouble: [] as { call: string; status?: number; seconds?: number }[],
  /** Every answer is a page of its own, like on hotel wifi before somebody agreed to it. */
  isHotel: false,
  /** A permission the next sign-ins don't get, like one from an older Frosty. */
  leavesOut: '',
  /** A live channel has a video. Without one it looks like a stream that just ended. */
  hasVideo: false,
  /** How many more streams break after a few seconds, the one that plays included. */
  breaksLeft: 0,
  /** Channels whose stream is over, by login. */
  ended: [] as string[],
  /** Channels that Willow doesn't follow anymore, by login. */
  unfollowed: [] as string[],
  /** How many emotes MapleTree has on 7TV, in place of the one in data/. */
  emoteCount: 0,
};

type Connection = {
  events: boolean;
  /** The 7TV emote sets this one wants to hear about. */
  emoteSets: Set<string>;
  isLost: boolean;
  login?: string;
  token?: string;
  channels: Set<string>;
};
type Socket = ServerWebSocket<Connection>;

export function start({ port = 4000, controlPort = port && port + 1 } = {}) {
  /** What each token may do. A guest's token has no scopes and no person. */
  let tokens = new Map<string, { scopes: string[]; clientId: string; person?: Json }>();
  let mood = structuredClone(wellBehaved);
  /** Every chat message people sent, as the line that came in. */
  let heard: string[] = [];
  /** What a moderator did, as the call with who or what it was about. */
  let moderation: string[] = [];
  /** Whom Willow blocks, like Twitch lists them. */
  let blocks = [...blockedAtFirst];
  /** Every message in chat by its id, so that it can be deleted. */
  let said = new Map<string, { channel: string; login: string; text: string }>();
  /** The browser that opened the login page, as it named itself. */
  let loginBrowser = '';
  const talking = new Set<Timer>();
  /** What the app asked for that nothing here knows. */
  const unknown = new Set<string>();
  const sockets = new Set<Socket>();
  let count = 0;
  /** From which part on each video that was handed out is broken, by its number. */
  let brokenFrom: number[] = [];
  /** Which number a list of qualities has, by its address. The app asks for each twice. */
  let videoAt = new Map<string, number>();
  /** How many videos were handed out when the one that played was last told to break. */
  let videosBefore = 0;

  const newToken = (scopes: string[], clientId: string, person?: Json) => {
    const token = `pretend-${person?.login ?? 'guest'}-${++count}`;
    tokens.set(token, { scopes: scopes.filter((it) => it !== mood.leavesOut), clientId, person });
    return token;
  };

  // ── Twitch's API and the emote services ──

  async function answer(request: Request, url: URL, real: string): Promise<Response> {
    const query = url.searchParams;
    const said = `${request.method} ${real}`;
    const found = answers.find(({ call }) =>
      call.endsWith('*') ? said.startsWith(call.slice(0, -1)) : said === call,
    );
    if (!found) {
      unknown.add(said);
      return error(404, 'Not Found', `The pretend Twitch has no answer for ${said}`);
    }

    const header = request.headers.get('authorization') ?? '';
    const token = tokens.get(header.replace(/^(Bearer|OAuth) /, ''));

    if (found.call.endsWith('/validate')) {
      if (!token) {
        const message = header ? 'invalid access token' : 'missing authorization token';
        return Response.json({ status: 401, message }, { status: 401 });
      }
      const { clientId: client_id, scopes, person } = token;
      // A guest's token belongs to nobody, and Twitch leaves those two out.
      const { login: _, user_id: __, ...rest } = found.body;
      return Response.json(
        person
          ? { ...rest, login: person.login, user_id: person.id, client_id, scopes }
          : { ...rest, client_id, scopes: null },
      );
    }
    if (found.call.endsWith('/token')) {
      const access_token = newToken([], query.get('client_id') ?? '');
      return Response.json({ ...found.body, access_token });
    }

    if (real.startsWith(helix)) {
      const refuse = (message: string) => error(401, 'Unauthorized', message);
      if (!header) return refuse('OAuth token is missing');
      if (!token) return refuse('Invalid OAuth token');
      if ((request.headers.get('client-id') ?? '') !== token.clientId) {
        return refuse('Client ID and OAuth token do not match');
      }
      if (found.scope && !token.scopes.includes(found.scope)) {
        return refuse(`Missing scope: ${found.scope}`);
      }
      const missing = found.needs?.find((name) => !query.has(name));
      if (missing) return error(400, 'Bad Request', `Missing required parameter "${missing}"`);
      if (real === `${helix}users/blocks` && request.method !== 'GET') block(request.method, query.get('target_user_id')!);
      if (real.startsWith(`${helix}moderation/`) && request.method !== 'GET') await moderate(request, real, query);
    }

    if (found.body === undefined) return new Response(null, { status: found.status });
    if (real === 'https://7tv.io/v3/users/twitch/2002' && mood.emoteCount) {
      return Response.json(withManyEmotes(found.body));
    }
    return Response.json(pick(found, query, token?.person), { status: found.status });
  }

  /** The same emote [mood.emoteCount] times, each with a name and a picture of its own. */
  function withManyEmotes(user: Json) {
    const [emote] = user.emote_set.emotes;
    const emotes = Array.from({ length: mood.emoteCount }, (_, index) => {
      const own = JSON.stringify(emote).replaceAll(emote.id, `${emote.id}${index + 1}`);
      return JSON.parse(own.replaceAll(`"${emote.name}"`, `"fox${index + 1}"`));
    });
    return { ...user, emote_set: { ...user.emote_set, emotes, emote_count: emotes.length } };
  }

  function block(method: string, id: string) {
    blocks = blocks.filter((it) => it.user_id !== id);
    const person = everybody.find((it) => it.id === id);
    if (method === 'PUT' && person) {
      blocks.unshift({ user_id: id, user_login: person.login, display_name: person.display_name });
    }
  }

  /** Twitch tells everybody in the channel what a moderator did, and so does this. */
  async function moderate(request: Request, real: string, query: URLSearchParams) {
    const channel = channels.find((it) => it.broadcaster_id === query.get('broadcaster_id'))?.broadcaster_login;
    if (!channel) return;
    if (real.endsWith('/chat')) {
      moderation.push(`delete ${said.get(query.get('message_id')!)?.text}`);
      remove(query.get('message_id')!);
      return;
    }
    const { data = {} } = (await request.json().catch(() => ({}))) as Json;
    const id = data.user_id ?? query.get('user_id');
    const person = everybody.find((it) => it.id === id);
    const what = request.method === 'DELETE' ? 'forgive' : data.duration ? 'time out' : 'ban';
    moderation.push(`${what} ${person?.display_name}`);
    if (person && what !== 'forgive') silence(channel, person, data.duration);
  }

  /** The records of [found] that [query] asks for. */
  function pick(found: Answer, query: URLSearchParams, person: Json = willow) {
    const { filter = {}, only = {}, search, body } = found;
    let data = body.data as Json[];
    if (!Array.isArray(data)) return body;
    if (found.call === `GET ${helix}users`) data = everybody;
    if (found.call === `GET ${helix}users/blocks`) data = blocks;
    // With a channel, Twitch adds the emotes somebody has for following it.
    if (found.call === `GET ${helix}chat/emotes/user`) {
      const [mapleHi] = answers.find((it) => it.call === `GET ${helix}chat/emotes`)!.body.data;
      const id = query.get('broadcaster_id');
      if (id === '2002') data = [...data, { ...mapleHi, owner_id: id }];
      if (id === '1001') data = [...data, { ...mapleHi, id: '32', name: 'rowanHi', emote_set_id: '603', owner_id: id }];
    }
    if (found.call.startsWith(`GET ${helix}streams`)) data = data.filter((it) => !mood.ended.includes(it.user_login));
    if (found.call.endsWith('/followed')) {
      data = data.filter((it) => !mood.unfollowed.includes(it.user_login ?? it.broadcaster_login));
    }
    const asked = Object.entries(filter).filter(([name]) => query.has(name));
    if (asked.length) {
      data = data.filter((it) => asked.some(([name, field]) => query.getAll(name).includes(it[field!])));
    } else if (found.orWhoseTokenItIs) {
      data = data.filter((it) => it[found.orWhoseTokenItIs!] === person.id);
    }
    if (search) {
      const words = query.get('query')!.toLowerCase();
      data = data.filter((it) => search.some((field) => it[field].toLowerCase().includes(words)));
    }
    if (Object.entries(only).some(([name, value]) => query.get(name) !== value)) data = [];
    return { ...body, data };
  }

  const error = (status: number, name: string, message: string) =>
    Response.json({ error: name, status, message }, { status });

  // ── The login page ──

  /** https://dev.twitch.tv/docs/authentication/getting-tokens-oauth.md#implicit-grant-flow */
  function authorize(request: Request, url: URL): Response {
    const ask = url.searchParams;
    loginBrowser = request.headers.get('user-agent') ?? '';
    const back = ask.get('redirect_uri');
    for (const name of ['client_id', 'redirect_uri', 'response_type', 'scope']) {
      if (!ask.has(name)) return Response.json({ status: 400, message: `missing ${name}` }, { status: 400 });
    }
    if (ask.get('response_type') !== 'token' || back !== `${url.origin}/twitch.tv/login`) {
      return Response.json({ status: 400, message: 'invalid redirect_uri or response_type' }, { status: 400 });
    }
    if (ask.has('answer')) {
      const scope = ask.get('scope')!;
      const person = people.find((it) => it.login === ask.get('answer'));
      const fields = new URLSearchParams(
        person
          ? { access_token: newToken(scope.split(' '), ask.get('client_id')!, person), scope, token_type: 'bearer' }
          : { error: 'access_denied', error_description: 'The user denied you access' },
      );
      // Twitch puts a sign-in after a #, and a refusal after a ?.
      const mark = person ? '#' : '?';
      return new Response(null, { status: 302, headers: { location: `${back}${mark}${fields}` } });
    }
    const link = (answer: string) => `?${new URLSearchParams([...ask, ['answer', answer]])}`;
    return page(`<h1>Pretend Twitch</h1>
      <p>A test build of Frosty wants to use the account Willow. Nobody here is real.</p>
      <a href="${Bun.escapeHTML(link('willow'))}">Authorize</a>
      <a href="${Bun.escapeHTML(link('hazel'))}">Use Hazel's account</a>
      <a href="${Bun.escapeHTML(link('no'))}">Refuse</a>`);
  }

  const page = (body: string) =>
    new Response(
      `<!doctype html><meta name="viewport" content="width=device-width, initial-scale=1">
      <title>Pretend Twitch</title>
      <style>body { font: 18px system-ui; padding: 24px } a { display: block; padding: 24px 0 }</style>${body}`,
      { headers: { 'content-type': 'text/html; charset=utf-8' } },
    );

  // ── Chat ──

  type Values = Record<string, string>;
  const lines = (what: Exclude<keyof typeof chat, 'talk'>, values: Values) =>
    chat[what].lines.map((line) => line.replace(/\{(\w+)\}/g, (_, name) => values[name] ?? ''));

  function send(socket: Socket, ...sent: string[]) {
    if (!socket.data.isLost) socket.send(sent.map((line) => `${line}\r\n`).join(''));
  }

  type Said = { from: string; text: string; color?: string; badges?: string; emotes?: string; messageId?: string };

  function messageLines(channel: string, { from, messageId = `message-${++count}`, ...rest }: Said) {
    const person = everybody.find((it) => it.display_name === from);
    if (!person) throw new Error(`Nobody here is called ${from}`);
    said.set(messageId, { channel, login: person.login, text: rest.text });
    return lines('message', {
      messageId,
      now: `${Date.now()}`,
      name: from,
      login: person.login,
      id: person.id,
      channel,
      channelId: channelId(channel),
      ...rest,
    });
  }

  const channelId = (login: string): string =>
    channels.find((it) => it.broadcaster_login === login)?.broadcaster_id;

  /** Sends [sent] to everyone in [channel] but [except]. */
  function tellEveryone(channel: string, sent: string[], except?: Socket) {
    for (const socket of sockets) {
      if (socket !== except && socket.data.channels.has(channel)) send(socket, ...sent);
    }
  }

  /** Makes somebody write in [channel], for everyone there but [except]. */
  const say = (channel: string, it: Said, except?: Socket) =>
    tellEveryone(channel, messageLines(channel, it), except);

  /** Takes the message [id] out of chat. */
  function remove(id: string) {
    const message = said.get(id);
    if (!message) return false;
    const { channel } = message;
    tellEveryone(channel, lines('deleted', { ...message, id, channelId: channelId(channel), now: `${Date.now()}` }));
    return true;
  }

  /** Times [person] out for [seconds], or bans them, and takes away what they said. */
  function silence(channel: string, { id, login }: Json, seconds?: number) {
    const values = { channel, channelId: channelId(channel), id, login, seconds: `${seconds}`, now: `${Date.now()}` };
    tellEveryone(channel, lines(seconds ? 'timedOut' : 'banned', values));
  }

  function hear(socket: Socket, line: string) {
    const { data } = socket;
    const [, , command, rest] = line.match(/^(@\S+ )?(\S+) ?(.*)$/)!;
    if (command === 'NICK') data.login = rest;
    const isGuest = data.login?.startsWith('justinfan') ?? true;
    const person = tokens.get(data.token ?? '')?.person;
    const values = { id: person?.id ?? '', name: person?.display_name ?? '', login: data.login ?? '' };
    const roleIn = (channel: string) =>
      moderated.has(channel) ? { mod: '1', type: 'mod', badges: 'moderator/1' } : { mod: '0', type: '', badges: '' };
    switch (command) {
      case 'CAP':
        return send(socket, ...lines('capabilities', { capabilities: rest.replace('REQ :', '') }));
      case 'PASS':
        data.token = rest.replace('oauth:', '');
        return;
      case 'NICK': {
        // Anybody may read along as justinfan, whatever they give as a password.
        if (!isGuest) {
          const token = tokens.get(data.token ?? '');
          if (rest !== token?.person?.login || !token?.scopes.includes('chat:read')) {
            send(socket, ...lines('refused', {}));
            return socket.close();
          }
          return send(socket, ...lines('welcome', values), ...lines('whoYouAre', values));
        }
        return send(socket, ...lines('welcome', values));
      }
      case 'JOIN': {
        const channel = rest.slice(1);
        const place = { ...values, ...roleIn(channel), channel, channelId: channelId(channel) };
        // Twitch says nothing about a channel that doesn't exist.
        if (!place.channelId) return;
        data.channels.add(channel);
        send(
          socket,
          ...lines('joined', place),
          ...(isGuest ? [] : lines('youInTheChannel', place)),
          ...lines('theChannel', place),
        );
        const talk: Said[] = (chat.talk as Record<string, Said[]>)[channel] ?? [];
        send(socket, ...talk.flatMap((it) => messageLines(channel, it)));
        return;
      }
      case 'PART':
        data.channels.delete(rest.slice(1));
        return;
      case 'PRIVMSG': {
        heard.push(line);
        if (mood.losesNextMessage) data.isLost = true;
        mood.losesNextMessage = false;
        const [, channel, text] = rest.match(/^#(\S+) :(.*)$/)!;
        if (isGuest || data.isLost || !data.channels.has(channel)) return;
        const messageId = `message-${++count}`;
        send(socket, ...lines('messageArrived', { ...values, ...roleIn(channel), channel, messageId }));
        return say(channel, { from: values.name, color: '#1E90FF', text, messageId }, socket);
      }
      case 'PING':
        return send(socket, ...lines('pong', { text: rest.slice(1) }));
      case 'PONG':
        return;
      default:
        unknown.add(`chat: ${command}`);
    }
  }

  // ── What a walk can tell it ──

  /** `POST /pretend` with one of these as `do`. `reset` puts everything back. */
  const orders: Record<string, (order: Json) => void | Promise<Response | void>> = {
    reset() {
      tokens = new Map();
      mood = structuredClone(wellBehaved);
      heard = [];
      moderation = [];
      blocks = [...blockedAtFirst];
      said = new Map();
      brokenFrom = [];
      videoAt = new Map();
      videosBefore = 0;
      stopTalking();
      goOnline();
      for (const socket of sockets) socket.terminate();
    },
    /** Nothing answers at all, like a phone in a tunnel, until `go online`. */
    'go offline'() {
      app?.stop(true);
      app = undefined;
    },
    'go online': goOnline,
    'be a hotel'({ stop = false }) {
      mood.isHotel = !stop;
    },
    /** Signs people in without `permission`, like a Frosty that didn't ask for it yet. */
    'leave out'({ permission = '' }) {
      mood.leavesOut = permission;
    },
    'show video'() {
      mood.hasVideo = true;
    },
    /**
     * The video that plays breaks, and so do the next ones until it was `times`. What is
     * already there still plays, so each of them has a picture first.
     */
    'break video'({ times = 1 }) {
      mood.breaksLeft = Number(times) - 1;
      videosBefore = brokenFrom.length;
      if (brokenFrom.length > 0) brokenFrom[brokenFrom.length - 1] = newest(Date.now()) + 1;
    },
    /** Answers once the app has asked for a video again after `break video`. */
    async 'wait for a new video'({ seconds = 60 }) {
      const end = Date.now() + seconds * 1000;
      while (brokenFrom.length === videosBefore) {
        if (Date.now() > end) return Response.json({ ok: false }, { status: 504 });
        await Bun.sleep(100);
      }
    },
    /** Like Willow did it on another device, since Frosty can't. */
    unfollow({ channel }) {
      mood.unfollowed.push(channel);
    },
    'end stream'({ channel }) {
      mood.ended.push(channel);
    },
    'have emotes'({ count }) {
      mood.emoteCount = Number(count);
    },
    'drop chat'({ seconds = 0 }) {
      mood.chatDownUntil = Date.now() + seconds * 1000;
      // Without a goodbye, like a phone that loses its signal.
      for (const socket of sockets) if (!socket.data.events) socket.terminate();
    },
    'lose a message'() {
      mood.losesNextMessage = true;
    },
    say({ channel, from, text }) {
      say(channel, { from, text, color: colorsOf[from] });
    },
    /**
     * A crowd that writes `perSecond` lines, until it is quiet or `seconds` are over. It
     * takes turns, beginning after the first `startAt` people.
     */
    'talk a lot'({ channel, perSecond = 10, seconds = 60, people = crowd.length, startAt = 0 }) {
      let line = startAt;
      const end = Date.now() + seconds * 1000;
      const talk = setInterval(() => {
        if (Date.now() > end) return stopTalking();
        const words = smallTalk[line % smallTalk.length];
        const { display_name: from } = crowd[line % Math.min(people, crowd.length)];
        say(channel, { from, text: `${words} ${++line}`, color: colors[line % colors.length] });
      }, 1000 / perSecond);
      talking.add(talk);
    },
    'be quiet': stopTalking,
    /** Deletes the last message that has `text` in it. */
    delete({ text }) {
      const [id] = [...said].findLast(([, it]) => it.text.includes(text)) ?? [];
      if (!id || !remove(id)) return Response.json({ ok: false }, { status: 404 });
    },
    /** Times `from` out for `seconds`, or bans them without any. */
    silence({ channel, from, seconds }) {
      silence(channel, everybody.find((it) => it.display_name === from)!, seconds);
    },
    /** Times out the people of the crowd from number `first` to `last`, one after the other. */
    'silence the crowd'({ channel, first, last, seconds = 600 }) {
      for (const person of crowd.slice(first - 1, last)) silence(channel, person, seconds);
    },
    /** A moderator lets people send only emotes in [channel]. */
    'allow only emotes'({ channel }) {
      tellEveryone(channel, lines('emotesOnly', { channel, channelId: channelId(channel) }));
    },
    /** MapleTree gets a new 7TV emote, and 7TV doesn't always say who added it. */
    'add an emote'({ name, by }) {
      const emoteSet = sevenTV.emote_set_id;
      const event = JSON.stringify(emoteAdded({ name, by, emoteSet, address: host() }));
      for (const socket of sockets) if (socket.data.emoteSets.has(emoteSet)) socket.send(event);
    },
    /** Answers after `seconds`, since Maestro has no command to just wait. */
    wait: ({ seconds }) => Bun.sleep(seconds * 1000),
    /** Answers once somebody is in a channel on a line that works. */
    async 'wait for chat'({ seconds = 60 }) {
      const end = Date.now() + seconds * 1000;
      const isBack = () =>
        !mood.losesNextMessage && [...sockets].some(({ data }) => !data.isLost && data.channels.size > 0);
      while (!isBack()) {
        if (Date.now() > end) return Response.json({ ok: false }, { status: 504 });
        await Bun.sleep(100);
      }
    },
    'be slow'({ call = '', seconds }) {
      mood.trouble.push({ call, seconds: Number(seconds) });
    },
    fail({ call = '', status = 500 }) {
      mood.trouble.push({ call, status: Number(status) });
    },
    'expire sign-ins'() {
      for (const [token, { person }] of tokens) if (person) tokens.delete(token);
    },
    /** Does everything right again, and keeps the sign-ins and the chats. */
    behave() {
      mood = { ...mood, trouble: [], isHotel: false, leavesOut: '', breaksLeft: 0 };
    },
  };

  function stopTalking() {
    for (const talk of talking) clearInterval(talk);
    talking.clear();
  }

  async function obey(request: Request): Promise<Response> {
    if (request.method === 'GET') return Response.json({ heard, moderation, loginBrowser, unknown: [...unknown] });
    const order = (await request.json()) as Json;
    if (!Object.hasOwn(orders, order.do)) return Response.json({ ok: false }, { status: 400 });
    return (await orders[order.do](order)) ?? Response.json({ ok: true });
  }

  // It has an address of its own, so that it can still be told to come back.
  const control = Bun.serve({
    port: controlPort,
    idleTimeout: 120,
    fetch: (request) => (new URL(request.url).pathname === '/pretend' ? obey(request) : new Response(null, { status: 404 })),
  });

  let app: ReturnType<typeof listen> | undefined;
  let appPort = port;
  let lastHost = '';
  const host = () => lastHost || `localhost:${appPort}`;

  function goOnline() {
    app ??= listen();
    appPort = app.port!;
  }

  const listen = () => Bun.serve<Connection>({
    port: appPort,
    // A slow answer or a wait would otherwise be cut off after 10 seconds.
    idleTimeout: 120,
    async fetch(request, server) {
      const url = new URL(request.url);
      // An Android emulator has another name for this computer than the iPhone's.
      lastHost = url.host;

      const real = `https:/${url.pathname}`;
      const { hostname: host, pathname: path } = new URL(real);
      // A browser asks for it by itself.
      if (host === 'favicon.ico') return new Response(null, { status: 404 });
      if (request.headers.get('upgrade') === 'websocket') {
        const events = host === 'events.7tv.io';
        if (!events && Date.now() < mood.chatDownUntil) return new Response(null, { status: 503 });
        if (mood.isHotel) return hotelPage();
        const data = { events, emoteSets: new Set<string>(), isLost: false, channels: new Set<string>() };
        return server.upgrade(request, { data }) ? (undefined as never) : new Response(null, { status: 400 });
      }

      if (mood.isHotel) return hotelPage();
      const trouble = mood.trouble.filter(({ call }) => real.includes(call));
      for (const { seconds, status } of trouble) {
        if (seconds) await Bun.sleep(seconds * 1000);
        if (status) return error(status, 'Trouble', 'The pretend Twitch was told to fail');
      }

      if (host === 'id.twitch.tv' && path === '/oauth2/authorize') return authorize(request, url);
      // Twitch's own pages after a login. The first one goes to the second, which
      // is the page that Frosty's login screen waits for.
      if (host === 'twitch.tv' && path === '/login') {
        return page(`<p>Signed in</p><script>location.replace('/www.twitch.tv/?no-reload=true')</script>`);
      }
      if (host === 'www.twitch.tv') return page(path.endsWith('/report') ? '<p>Report somebody</p>' : '<p>Home</p>');
      // What "Open in browser" opens, with the emote's id at the end.
      const emotePage = emotePages[host];
      if (emotePage) return page(`<h1>${emotePage}</h1><p>The page of emote ${Bun.escapeHTML(path.split('/').pop()!)}</p>`);
      if (/^(static-cdn\.jtvnw\.net|cdn\.)/.test(host)) return picture(path);
      if (host === 'gql.twitch.tv') return Response.json(playbackToken);
      // Without a video a live channel looks like a stream that just ended. Nothing
      // public says what this one answers then. The app only looks at the status.
      if (host === 'usher.ttvnw.net') {
        const isLive = mood.hasVideo && streams.some((it) => path.endsWith(`/${it.user_login}.m3u8`));
        if (!isLive) return error(404, 'Not Found', 'Can not find channel');
        // Each video has a number, so that one can break and the next one plays.
        // Each load of the app has a random `p`, and without one every request is a load.
        const asked = url.searchParams.has('p') ? path + url.search : '';
        let number = videoAt.get(asked);
        if (number === undefined) {
          number = brokenFrom.push(mood.breaksLeft > 0 ? newest(Date.now()) + 1 : Infinity) - 1;
          if (mood.breaksLeft > 0) {
            mood.breaksLeft--;
            // In the log of a walk, this tells how soon the app asks for the next one.
            console.log(`${new Date().toISOString()} Video ${number} is asked for, and will break.`);
          }
          if (asked) videoAt.set(asked, number);
        }
        return listQualities(`http://${url.host}/${video}/${number}`);
      }
      if (host === video) return streamFile(path, brokenFrom[Number(path.split('/')[1])]);
      if (host === 'player.twitch.tv') return webPlayer(`/${video}`);

      return pointedHere(await answer(request, url, real), url.host);
    },
    websocket: {
      open(socket) {
        sockets.add(socket);
        if (socket.data.events) socket.send(JSON.stringify({ ...eventsHello, t: Date.now() }));
      },
      message(socket, message) {
        if (socket.data.events) {
          const { d } = JSON.parse(`${message}`) as Json;
          if (d?.condition?.object_id) socket.data.emoteSets.add(d.condition.object_id);
          return;
        }
        for (const line of `${message}`.split('\r\n')) if (line) hear(socket, line);
      },
      close(socket) {
        sockets.delete(socket);
      },
    },
  });

  goOnline();
  return {
    port: appPort,
    controlPort: control.port!,
    unknown,
    async stop() {
      stopTalking();
      await Promise.all([app?.stop(true), control.stop(true)]);
    },
  };
}

const streams = bodyOf('helix/streams');
const sevenTV = otherServices.find((it) => it.call === 'GET https://7tv.io/v3/users/twitch/2002')!.body as Json;

/** leafSpin, the one emote here that moves: it goes through four colors in a second. */
const movingEmote = '5b0000000000000000000103';

const emotePages: Record<string, string> = {
  '7tv.app': 'Pretend 7TV',
  'betterttv.com': 'Pretend BetterTTV',
  'www.frankerfacez.com': 'Pretend FrankerFaceZ',
};

/** Not a service of Twitch's, whose video comes from a different address each time. */
const video = 'video.pretend';

/** The same as in what they already said, in data/. */
const colorsOf: Record<string, string> = { Rowan: '#B22222', Hazel: '#2E8B57', Aspen: '#8A2BE2' };

const colors = ['#B22222', '#2E8B57', '#8A2BE2', '#1E90FF', '#FF7F50', '#5F9EA0'];
const smallTalk = [
  'foxHello from the garden',
  'What a day for raking',
  'birdWave birdWave birdWave',
  'Is that an oak or a maple? oakNod',
  'pineDance',
  'I planted three trees this morning, and the smallest one already has a bird in it mapleDance',
];

/** What 7TV says when somebody adds an emote, with the shape of `cases/records/seven-tv-events.json`. */
export function emoteAdded({ name, by, emoteSet, address }: { name: string; by?: string; emoteSet: string; address: string }) {
  const emote = JSON.stringify(sevenTV.emote_set.emotes[0]);
  const value = JSON.parse(emote.replaceAll('//cdn.', `//${address}/cdn.`));
  value.data.name = value.name = name;
  return {
    op: 0,
    t: Date.now(),
    d: {
      type: 'emote_set.update',
      body: {
        id: emoteSet,
        kind: 3,
        ...(by ? { actor: { id: by, username: by.toLowerCase(), display_name: by } } : {}),
        pushed: [{ key: 'emotes', index: 1, type: 'object', old_value: null, value }],
      },
    },
  };
}

const hotelPage = () =>
  new Response('<!doctype html><title>Hotel wifi</title><p>Agree to our terms to go online.</p>', {
    headers: { 'content-type': 'text/html; charset=utf-8' },
  });

/** What 7TV's live updates start with: https://github.com/SevenTV/EventAPI. */
export const eventsHello = {
  op: 1,
  t: 0,
  d: { heartbeat_interval: 45000, session_id: 'pretend', subscription_limit: 500 },
};

// Twitch has no public page about this one. The shape is a real answer to a guest
// on 12/25/2026, without what the app doesn't read.
const playbackToken = {
  data: {
    streamPlaybackAccessToken: { value: '{"expires":0}', signature: 'pretend', __typename: 'PlaybackAccessToken' },
  },
};

/** Fills in the moments in [response], and has its pictures come from here. */
async function pointedHere(response: Response, host: string): Promise<Response> {
  if (!response.body) return response;
  const text = (await response.text())
    .replace(/"\{(\d+) hours ago\}"/g, (_, hours) =>
      JSON.stringify(new Date(Date.now() - hours * 3_600_000).toISOString().replace(/\.\d+/, '')),
    )
    .replace(/(https:)?\/\/(?=static-cdn\.jtvnw\.net|cdn\.)/g, (_, scheme) => `${scheme ? 'http:' : ''}//${host}/`);
  return new Response(text, { status: response.status, headers: response.headers });
}

/** A plain square in a color of its own, so two pictures can be told apart. */
function picture(path: string): Response {
  if (path.includes(movingEmote)) return new Response(Bun.file(join(import.meta.dir, 'pictures/moving.gif')));
  if (path.endsWith('.svg')) {
    return new Response('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1 1"><rect width="1" height="1" fill="#C77D0A"/></svg>', {
      headers: { 'content-type': 'image/svg+xml' },
    });
  }
  const size = 36;
  const color = Bun.color(`hsl(${Bun.hash.crc32(path) % 360} 60% 60%)`, '[rgb]')!;
  const row = [0, ...Array(size).fill(color).flat()];
  const chunk = (name: string, data: Uint8Array) => {
    const named = Buffer.concat([Buffer.from(name), data]);
    const [length, sum] = [Buffer.alloc(4), Buffer.alloc(4)];
    length.writeUInt32BE(data.length);
    sum.writeUInt32BE(Bun.hash.crc32(named));
    return Buffer.concat([length, named, sum]);
  };
  const header = Buffer.from([0, 0, 0, size, 0, 0, 0, size, 8, 2, 0, 0, 0]);
  const png = Buffer.concat([
    Buffer.from('\x89PNG\r\n\x1a\n', 'latin1'),
    chunk('IHDR', header),
    chunk('IDAT', deflateSync(Buffer.from(Array(size).fill(row).flat()))),
    chunk('IEND', Buffer.alloc(0)),
  ]);
  return new Response(png, { headers: { 'content-type': 'image/png' } });
}

if (import.meta.main) {
  const { port, controlPort } = start();
  console.log(`The pretend Twitch is at http://localhost:${port}, and listens at http://localhost:${controlPort}/pretend`);
}
