// A pretend Twitch for a test build of Frosty. It knows only made-up people, and
// answers what data/ says. docs/pretend-twitch.md has how to run it and why.
//
//   bun pretend-twitch/server.ts            on port 4000
//
// Every service is behind this one address, with its real host first in the path:
// https://api.twitch.tv/helix/users is http://localhost:4000/api.twitch.tv/helix/users.
import type { ServerWebSocket } from 'bun';
import { deflateSync } from 'node:zlib';
import chat from './data/chat.json';
import otherServices from './data/other-services.json';
import signIn from './data/sign-in.json';
import twitchApi from './data/twitch-api.json';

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
const me = { id: '9001', login: 'willow', name: 'Willow' };
const channels: Json[] = twitchApi.find((it) => it.call.endsWith('helix/channels'))!.body!.data;

/** What the pretend Twitch can be told to do wrong, all off until asked. */
const wellBehaved = {
  /** Chat takes no connections before this moment, and drops the ones it has. */
  chatDownUntil: 0,
  /** Chat takes the next message and never says anything again on that connection. */
  losesNextMessage: false,
  /** Calls whose address has `call` in it get `status`, or wait `seconds`. */
  trouble: [] as { call: string; status?: number; seconds?: number }[],
};

type Connection = {
  events: boolean;
  isLost: boolean;
  login?: string;
  token?: string;
  channels: Set<string>;
};
type Socket = ServerWebSocket<Connection>;

export function start({ port = 4000 } = {}) {
  /** What each token may do. A guest's token has no scopes and no person. */
  let tokens = new Map<string, { scopes: string[]; clientId: string; isGuest: boolean }>();
  let mood = structuredClone(wellBehaved);
  /** Every chat message people sent, as the line that came in. */
  let heard: string[] = [];
  /** What the app asked for that nothing here knows. */
  const unknown = new Set<string>();
  const sockets = new Set<Socket>();
  let count = 0;

  const newToken = (scopes: string[], clientId: string, isGuest: boolean) => {
    const token = `pretend-${isGuest ? 'guest' : 'willow'}-${++count}`;
    tokens.set(token, { scopes, clientId, isGuest });
    return token;
  };

  // ── Twitch's API and the emote services ──

  function answer(request: Request, url: URL, real: string): Response {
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
      const { clientId: client_id, scopes, isGuest } = token;
      // A guest's token belongs to nobody, and Twitch leaves those two out.
      const { login, user_id, ...rest } = found.body;
      return Response.json(
        isGuest
          ? { ...rest, client_id, scopes: null }
          : { ...rest, login, user_id, client_id, scopes },
      );
    }
    if (found.call.endsWith('/token')) {
      const access_token = newToken([], query.get('client_id') ?? '', true);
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
    }

    if (found.body === undefined) return new Response(null, { status: found.status });
    return Response.json(pick(found, query), { status: found.status });
  }

  /** The records of [found] that [query] asks for. */
  function pick(found: Answer, query: URLSearchParams) {
    const { filter = {}, only = {}, search, body } = found;
    let data = body.data as Json[];
    if (!Array.isArray(data)) return body;
    const asked = Object.entries(filter).filter(([name]) => query.has(name));
    if (asked.length) {
      data = data.filter((it) => asked.some(([name, field]) => query.getAll(name).includes(it[field!])));
    } else if (found.orWhoseTokenItIs) {
      data = data.filter((it) => it[found.orWhoseTokenItIs!] === me.id);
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
  function authorize(url: URL): Response {
    const ask = url.searchParams;
    const back = ask.get('redirect_uri');
    for (const name of ['client_id', 'redirect_uri', 'response_type', 'scope']) {
      if (!ask.has(name)) return Response.json({ status: 400, message: `missing ${name}` }, { status: 400 });
    }
    if (ask.get('response_type') !== 'token' || back !== `${url.origin}/twitch.tv/login`) {
      return Response.json({ status: 400, message: 'invalid redirect_uri or response_type' }, { status: 400 });
    }
    if (ask.has('answer')) {
      const scope = ask.get('scope')!;
      const fields = new URLSearchParams(
        ask.get('answer') === 'yes'
          ? { access_token: newToken(scope.split(' '), ask.get('client_id')!, false), scope, token_type: 'bearer' }
          : { error: 'access_denied', error_description: 'The user denied you access' },
      );
      // Twitch puts a sign-in after a #, and a refusal after a ?.
      const mark = ask.get('answer') === 'yes' ? '#' : '?';
      return new Response(null, { status: 302, headers: { location: `${back}${mark}${fields}` } });
    }
    const link = (answer: string) => `?${new URLSearchParams([...ask, ['answer', answer]])}`;
    return page(`<h1>Pretend Twitch</h1>
      <p>A test build of Frosty wants to use the account Willow. Nobody here is real.</p>
      <a href="${Bun.escapeHTML(link('yes'))}">Authorize</a>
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

  const people: Json[] = twitchApi.find((it) => it.call.endsWith('helix/users'))!.body!.data;

  type Said = { from: string; text: string; color?: string; badges?: string; emotes?: string; messageId?: string };

  function messageLines(channel: string, { from, ...rest }: Said) {
    const person = people.find((it) => it.display_name === from);
    if (!person) throw new Error(`Nobody here is called ${from}`);
    return lines('message', {
      messageId: `message-${++count}`,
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

  /** Makes somebody write in [channel], for everyone there but [except]. */
  function say(channel: string, said: Said, except?: Socket) {
    for (const socket of sockets) {
      if (socket !== except && socket.data.channels.has(channel)) {
        send(socket, ...messageLines(channel, said));
      }
    }
  }

  function hear(socket: Socket, line: string) {
    const { data } = socket;
    const [, , command, rest] = line.match(/^(@\S+ )?(\S+) ?(.*)$/)!;
    if (command === 'NICK') data.login = rest;
    const isGuest = data.login?.startsWith('justinfan') ?? true;
    const values = { ...me, login: data.login ?? '' };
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
          if (rest !== me.login || token?.isGuest !== false || !token.scopes.includes('chat:read')) {
            send(socket, ...lines('refused', {}));
            return socket.close();
          }
          return send(socket, ...lines('welcome', values), ...lines('whoYouAre', values));
        }
        return send(socket, ...lines('welcome', values));
      }
      case 'JOIN': {
        const channel = rest.slice(1);
        const place = { ...values, channel, channelId: channelId(channel) };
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
        send(socket, ...lines('messageArrived', { ...values, channel, messageId }));
        return say(channel, { from: me.name, color: '#1E90FF', text, messageId }, socket);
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
      for (const socket of sockets) socket.terminate();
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
      say(channel, { from, text });
    },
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
      for (const [token, { isGuest }] of tokens) if (!isGuest) tokens.delete(token);
    },
  };

  async function obey(request: Request): Promise<Response> {
    if (request.method === 'GET') return Response.json({ heard, unknown: [...unknown] });
    const order = (await request.json()) as Json;
    if (!Object.hasOwn(orders, order.do)) return Response.json({ ok: false }, { status: 400 });
    return (await orders[order.do](order)) ?? Response.json({ ok: true });
  }

  const server = Bun.serve<Connection>({
    port,
    // A slow answer or a wait would otherwise be cut off after 10 seconds.
    idleTimeout: 120,
    async fetch(request, server) {
      const url = new URL(request.url);
      if (url.pathname === '/pretend') return obey(request);

      const real = `https:/${url.pathname}`;
      const { hostname: host, pathname: path } = new URL(real);
      // A browser asks for it by itself.
      if (host === 'favicon.ico') return new Response(null, { status: 404 });
      if (request.headers.get('upgrade') === 'websocket') {
        const events = host === 'events.7tv.io';
        if (!events && Date.now() < mood.chatDownUntil) return new Response(null, { status: 503 });
        const data = { events, isLost: false, channels: new Set<string>() };
        return server.upgrade(request, { data }) ? (undefined as never) : new Response(null, { status: 400 });
      }

      const trouble = mood.trouble.filter(({ call }) => real.includes(call));
      for (const { seconds, status } of trouble) {
        if (seconds) await Bun.sleep(seconds * 1000);
        if (status) return error(status, 'Trouble', 'The pretend Twitch was told to fail');
      }

      if (host === 'id.twitch.tv' && path === '/oauth2/authorize') return authorize(url);
      // Twitch's own pages after a login. The first one goes to the second, which
      // is the page that Frosty's login screen waits for.
      if (host === 'twitch.tv' && path === '/login') {
        return page(`<p>Signed in</p><script>location.replace('/www.twitch.tv/?no-reload=true')</script>`);
      }
      if (host === 'www.twitch.tv') return page('<p>Home</p>');
      if (/^(static-cdn\.jtvnw\.net|cdn\.)/.test(host)) return picture(path);
      // There is no video here, which looks like a stream that just ended.
      if (host === 'gql.twitch.tv') return Response.json(noVideo);
      // Nothing public says what this one answers. The app only looks at the status.
      if (host === 'usher.ttvnw.net') return error(404, 'Not Found', 'Can not find channel');

      return pointedHere(answer(request, url, real), url.host);
    },
    websocket: {
      open(socket) {
        sockets.add(socket);
        if (socket.data.events) socket.send(JSON.stringify({ ...eventsHello, t: Date.now() }));
      },
      message(socket, message) {
        if (socket.data.events) return;
        for (const line of `${message}`.split('\r\n')) if (line) hear(socket, line);
      },
      close(socket) {
        sockets.delete(socket);
      },
    },
  });

  return { port: server.port!, unknown, stop: () => server.stop(true) };
}

/** What 7TV's live updates start with: https://github.com/SevenTV/EventAPI. */
export const eventsHello = {
  op: 1,
  t: 0,
  d: { heartbeat_interval: 45000, session_id: 'pretend', subscription_limit: 500 },
};

// Twitch has no public page about this one. The shape is a real answer to a guest
// on 12/25/2026, without what the app doesn't read.
const noVideo = {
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
  if (path.endsWith('.svg')) {
    return new Response('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1 1"><rect width="1" height="1"/></svg>', {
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
  const { port } = start();
  console.log(`The pretend Twitch is at http://localhost:${port}`);
}
