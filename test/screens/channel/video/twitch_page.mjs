// A made-up Twitch player page, so the scripts the app sends it can be run for
// real. It has just enough of a browser for those scripts, and a clock that
// only moves when told to.
//
// It reads one JSON command per line and answers each with one line:
//   {"open": {...}}      a fresh page, see `Page` for what it can hold
//   {"run": "script"}    runs a script the way the phone's web view does
//   {"advance": 1500}    lets this many milliseconds pass
//   {"do": "..."}        something Twitch or the person does, see `Page.do`
// An answer holds what the page posted to the app since the last one, each
// with the time, and how the page looks now.
import { createInterface } from 'node:readline';
import vm from 'node:vm';

// ── A small browser ──

class Element extends EventTarget {
  constructor(page, tag, attributes = {}, children = []) {
    super();
    this.page = page;
    this.tag = tag;
    this.attributes = attributes;
    this.children = [];
    this.parent = null;
    this.text = '';
    this.add(...children);
  }
  add(...children) {
    for (const child of children) {
      child.parent = this;
      this.children.push(child);
    }
    this.page.changed();
    return this;
  }
  appendChild(child) {
    this.add(child);
    return child;
  }
  remove() {
    if (!this.parent) return;
    this.parent.children = this.parent.children.filter((c) => c !== this);
    this.parent = null;
    this.page.changed();
  }
  click() {
    this.dispatchEvent(new Event('click'));
  }
  get id() {
    return this.attributes.id ?? '';
  }
  set id(value) {
    this.attributes.id = value;
  }
  get textContent() {
    return this.text + this.children.map((c) => c.textContent).join('');
  }
  set textContent(value) {
    this.text = value;
  }
  *all() {
    for (const child of this.children) {
      yield child;
      yield* child.all();
    }
  }
}

// Reads the selectors the scripts use: tag, #id, .class, [attribute="value"],
// [attribute*="part"], inside of, and right after.
function parseSelector(selector) {
  const steps = [];
  let joinedBy = ' ';
  for (const token of selector.match(/\+|(?:\[[^\]]*\]|[^\s+[])+/g)) {
    if (token === '+') {
      joinedBy = '+';
      continue;
    }
    const parts = token.match(/\[[^\]]*\]|[#.]?[\w-]+/g);
    if (parts.join('') !== token) throw new Error(`Can't read ${selector}`);
    steps.push({ joinedBy, parts });
    joinedBy = ' ';
  }
  return steps;
}

function fits(element, parts) {
  return parts.every((part) => {
    if (part[0] === '#') return element.id === part.slice(1);
    if (part[0] === '.') {
      return (element.attributes.class ?? '').split(' ').includes(part.slice(1));
    }
    if (part[0] !== '[') return element.tag === part;
    const match = part.match(/^\[([\w-]+)(\*?=)"([^"]*)"\]$/);
    if (!match) throw new Error(`Can't read ${part}`);
    const value = element.attributes[match[1]];
    if (value === undefined) return false;
    return match[2] === '=' ? value === match[3] : value.includes(match[3]);
  });
}

function matches(element, steps) {
  const { joinedBy, parts } = steps.at(-1);
  if (!fits(element, parts)) return false;
  const rest = steps.slice(0, -1);
  if (rest.length === 0) return true;
  if (joinedBy === '+') {
    const siblings = element.parent?.children ?? [];
    const before = siblings[siblings.indexOf(element) - 1];
    return before !== undefined && matches(before, rest);
  }
  for (let up = element.parent; up; up = up.parent) {
    if (matches(up, rest)) return true;
  }
  return false;
}

// ── The page ──

// What Twitch draws over the video, and how the app's styles name it.
const twitchControls = {
  'top bar': { class: 'top-bar' },
  'player controls': { class: 'player-controls' },
  disclosures: { id: 'channel-player-disclosures' },
  'preview background': {
    'data-a-target': 'player-overlay-preview-background',
  },
  'play button': { 'data-a-target': 'player-overlay-play-button' },
};

class Page {
  // `video`: playing, paused, blocked (won't play without a tap), or missing.
  // `qualities`: the quality menu, or null when the player has none.
  // `latency`: what the stats panel says, or null for no such line.
  // `captions`, `muted`: how the video starts.
  // `warning`: a content warning covers the player.
  // `menu`: false when the settings button never appears.
  // `advanced`: false when the settings have no advanced page.
  // `stats`: Twitch's stats are already on.
  constructor({
    video = 'playing',
    qualities = ['Auto', '1080p60 (Source)', '720p60', '480p'],
    latency = '4.69 sec.',
    captions = false,
    muted = false,
    warning = false,
    menu = true,
    advanced = true,
    stats = false,
  } = {}) {
    this.now = 0;
    this.timers = [];
    this.lastTimer = 0;
    this.observers = new Set();
    this.posted = [];
    this.warnings = [];
    this.qualities = qualities;
    this.quality = 0;
    this.latency = latency;
    this.advanced = advanced;
    this.menuOpened = 0;
    this.statsOpened = 0;
    this.pip = null;

    this.head = new Element(this, 'head');
    this.body = new Element(this, 'body');
    for (const attributes of Object.values(twitchControls)) {
      this.body.add(new Element(this, 'div', attributes));
    }
    this.root = new Element(this, 'html', {}, [this.head, this.body]);

    this.captions = captions;
    this.muted = muted;
    if (video !== 'missing') this.addVideo(video);
    if (menu) this.addSettings();
    if (warning) this.addWarning();
    this.showStats(stats);
    this.makeWindow();
  }

  makeWindow() {
    const page = this;
    const channel = (name) => ({
      postMessage(message) {
        if (typeof message !== 'string') throw new TypeError('Not text');
        page.posted.push({ at: page.now, channel: name, message });
      },
    });
    const document = {
      head: this.head,
      body: this.body,
      get pictureInPictureElement() {
        return page.pip;
      },
      exitPictureInPicture: async () => this.leavePip(),
      createElement: (tag) => new Element(this, tag),
      getElementById: (id) => this.find(`#${id}`)[0] ?? null,
      getElementsByTagName: (tag) => this.find(tag),
      querySelector: (selector) => this.find(selector)[0] ?? null,
      querySelectorAll: (selector) => this.find(selector),
    };
    class MutationObserver {
      constructor(callback) {
        this.callback = callback;
      }
      observe() {
        page.observers.add(this);
      }
      disconnect() {
        page.observers.delete(this);
      }
    }
    class PageDate extends Date {
      static now() {
        return page.now;
      }
    }
    const window = {
      document,
      MutationObserver,
      Date: PageDate,
      setTimeout: (callback, delay = 0) => {
        const id = ++this.lastTimer;
        this.timers.push({ id, at: this.now + Math.max(0, delay), callback });
        return id;
      },
      clearTimeout: (id) => {
        this.timers = this.timers.filter((timer) => timer.id !== id);
      },
      console: { warn: (...words) => this.warnings.push(words.join(' ')) },
      Latency: channel('Latency'),
      StreamQualities: channel('StreamQualities'),
      VideoPause: channel('VideoPause'),
      VideoPlaying: channel('VideoPlaying'),
      PipEntered: channel('PipEntered'),
      PipExited: channel('PipExited'),
    };
    window.window = window;
    this.window = vm.createContext(window);
  }

  find(selector) {
    const steps = parseSelector(selector);
    return [...this.root.all()].filter((element) => matches(element, steps));
  }

  changed() {
    if (!this.observers) return;
    for (const observer of this.observers) {
      queueMicrotask(() => {
        if (this.observers.has(observer)) observer.callback();
      });
    }
  }

  addVideo(state) {
    const video = new Element(this, 'video');
    Object.assign(video, {
      paused: state !== 'playing',
      muted: this.muted,
      volume: this.muted ? 0 : 1,
      currentTime: 100,
      textTracks: this.captions ? [{ mode: 'showing' }] : [],
      buffered: { length: 1, end: () => 150 },
      play: async () => {
        if (this.blocked) throw new Error('NotAllowedError');
        if (!video.paused) return;
        video.paused = false;
        video.dispatchEvent(new Event('playing'));
      },
      pause: () => {
        if (video.paused) return;
        video.paused = true;
        video.dispatchEvent(new Event('pause'));
      },
      requestPictureInPicture: async () => {
        this.pip = video;
        video.dispatchEvent(new Event('enterpictureinpicture'));
      },
    });
    this.blocked = state === 'blocked';
    this.video = video;
    this.body.add(video);
  }

  leavePip() {
    if (!this.pip) throw new Error('InvalidStateError');
    this.pip = null;
    this.video.dispatchEvent(new Event('leavepictureinpicture'));
  }

  addWarning() {
    const button = new Element(this, 'button', {
      'data-a-target': 'content-classification-gate-overlay-start-watching',
    });
    button.addEventListener('click', () => button.remove());
    this.body.add(button);
    this.warning = button;
  }

  // Twitch's settings menu: a button that opens it, then one page at a time.
  addSettings() {
    const target = (name) => ({ 'data-a-target': `player-settings-${name}` });
    const button = new Element(this, 'button', target('button'));
    button.addEventListener('click', () => {
      if (this.menu) {
        this.menu.remove();
        this.menu = null;
        return;
      }
      this.menuOpened++;
      const quality = new Element(this, 'button', target('menu-item-quality'));
      const advanced = new Element(this, 'button', target('menu-item-advanced'));
      this.menu = new Element(this, 'div', target('menu'), [
        ...(this.qualities ? [quality] : []),
        ...(this.advanced ? [advanced] : []),
      ]);
      const show = (...rows) => {
        for (const child of [...this.menu.children]) child.remove();
        this.menu.add(...rows);
      };
      quality.addEventListener('click', () => {
        show(...this.qualities.map((name, index) => {
          const input = new Element(this, 'input', {
            name: 'player-settings-submenu-quality-option',
          });
          input.addEventListener('click', () => (this.quality = index));
          const label = new Element(this, 'label');
          label.textContent = name;
          return new Element(this, 'div', target('submenu-quality-option'), [
            input,
            label,
          ]);
        }));
      });
      advanced.addEventListener('click', () => {
        const checkbox = new Element(this, 'input');
        checkbox.checked = this.stats;
        checkbox.addEventListener('click', () => {
          checkbox.checked = !checkbox.checked;
          this.showStats(checkbox.checked);
        });
        show(
          new Element(this, 'div', target('submenu-advanced-video-stats'), [
            checkbox,
          ]),
        );
      });
      this.body.add(this.menu);
    });
    this.body.add(button);
  }

  showStats(on) {
    this.stats = on;
    this.statsPanel?.remove();
    this.statsPanel = null;
    if (!on) return;
    this.statsOpened++;
    this.statsPanel = new Element(this, 'div', {
      'data-a-target': 'player-overlay-video-stats',
    });
    if (this.latency !== null) {
      const line = new Element(this, 'p', {
        'aria-label': 'Latency To Broadcaster',
      });
      line.textContent = this.latency;
      this.statsPanel.add(line);
    }
    this.body.add(this.statsPanel);
  }

  do(what) {
    const [action, value] = Object.entries(what)[0];
    switch (action) {
      case 'video appears':
        return this.addVideo(value);
      case 'video pauses':
        return this.video.pause();
      case 'video plays':
        return this.video.play();
      case 'person taps the play button':
        if (this.styled(this.playButton, /pointer-events:\s*none|display:\s*none/)) {
          return;
        }
        this.blocked = false;
        return this.video.play();
      case 'person mutes':
        return Object.assign(this.video, { muted: true, volume: 0 });
      case 'captions turn on':
        this.video.textTracks[0].mode = 'showing';
        return;
      case 'latency becomes':
        this.latency = value;
        return;
      case 'warning appears':
        return this.addWarning();
      case 'picture-in-picture window closes':
        return this.leavePip();
      case 'menu disappears':
        this.find('[data-a-target="player-settings-button"]')[0].remove();
        return;
      default:
        throw new Error(`The page can't do "${action}"`);
    }
  }

  get playButton() {
    return this.find('[data-a-target="player-overlay-play-button"]')[0];
  }

  // Whether any style on the page hides [element].
  hides(element) {
    return this.styled(element, /display:\s*none|opacity:\s*0/);
  }

  // Whether a style on the page gives [element] a rule like [wanted].
  styled(element, wanted) {
    return this.find('style').some((style) =>
      [...style.textContent.matchAll(/([^{}]+)\{([^}]*)\}/g)].some(
        ([, selectors, rules]) =>
          wanted.test(rules) &&
          selectors
            .split(',')
            .some((one) => matches(element, parseSelector(one.trim()))),
      ),
    );
  }

  look() {
    const { video } = this;
    const stats = this.statsPanel;
    return {
      ...(video && {
        playing: !video.paused,
        muted: video.muted,
        volume: video.volume,
        captions: video.textTracks.some((track) => track.mode === 'showing'),
        position: video.currentTime,
      }),
      quality: this.qualities?.[this.quality],
      'Twitch controls': Object.entries(twitchControls)
        .filter(([, attributes]) => {
          const [element] = [...this.body.children].filter((child) =>
            Object.entries(attributes).every(
              ([name, value]) => child.attributes[name] === value,
            ),
          );
          return !this.hides(element);
        })
        .map(([name]) => name),
      'style sheets': this.find('style').length,
      'content warning': Boolean(this.warning?.parent),
      'settings menu open': Boolean(this.menu),
      'settings menu opened': this.menuOpened,
      'stats on': this.stats,
      'stats in the way': Boolean(stats) && !this.hides(stats),
      'stats opened': this.statsOpened,
      'picture-in-picture': Boolean(this.pip),
      'looking for something': this.observers.size > 0,
      warnings: this.warnings,
    };
  }

  async advance(milliseconds) {
    const end = this.now + milliseconds;
    for (;;) {
      const next = this.timers
        .filter((timer) => timer.at <= end)
        .sort((a, b) => a.at - b.at || a.id - b.id)[0];
      if (!next) break;
      this.timers = this.timers.filter((timer) => timer !== next);
      this.now = next.at;
      next.callback();
      await settle();
      // Hand over to the app as soon as the page says something, since what
      // the app does next may change what the page does.
      if (this.posted.length > 0) return;
    }
    this.now = end;
  }
}

// Everything the scripts await is a promise, so this lets all of them finish.
const settle = () => new Promise((resolve) => setImmediate(resolve));

// ── Commands ──

let page;
const uncaught = [];
process.on('unhandledRejection', (error) => uncaught.push(String(error)));

async function answer(command) {
  let error = null;
  if (command.open) page = new Page(command.open);
  if (command.do) await page.do(command.do);
  if (command.advance !== undefined) await page.advance(command.advance);
  if (command.run !== undefined) {
    try {
      vm.runInContext(command.run, page.window);
    } catch (e) {
      error = String(e);
    }
  }
  await settle();
  return {
    now: page.now,
    posted: page.posted.splice(0),
    looks: page.look(),
    timers: page.timers.length,
    error,
    uncaught: uncaught.splice(0),
  };
}

for await (const line of createInterface({ input: process.stdin })) {
  let reply;
  try {
    reply = await answer(JSON.parse(line));
  } catch (e) {
    reply = { broke: String(e.stack ?? e) };
  }
  process.stdout.write(`${JSON.stringify(reply)}\n`);
}
