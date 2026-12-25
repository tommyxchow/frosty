// What can be checked about the walks without a phone.
import { describe, expect, test } from 'bun:test';
import { Glob } from 'bun';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import plan from '../.maestro/changes.json';
import { filesInLog } from './from-log.ts';
import { pointAt, realAddresses } from './point-at-server.ts';
import { filesIn, phonesIn, writeReport, type Plan, type Result } from './report.ts';
import { allWalks, forOlderApp, pathOf, root, touchedBy } from './walk-files.ts';

describe('which walks a change touches', () => {
  const touches = { 'lib/chat/': ['a', 'b'], 'lib/chat/menu/': ['c'], 'lib/tool': [] };
  const all = ['a', 'b', 'c', 'd'];
  const touched = (...files: string[]) => touchedBy(files, touches, all);

  test('the longest start that fits a file counts', () => {
    expect(touched('lib/chat/list.dart')).toEqual(['a', 'b']);
    expect(touched('lib/chat/menu/tab.dart')).toEqual(['c']);
    expect(touched('lib/chat/list.dart', 'lib/chat/menu/tab.dart')).toEqual(['a', 'b', 'c']);
  });

  test('a walk that changed is one of them', () => {
    expect(touched('.maestro/walks/d.yaml')).toEqual(['d']);
  });

  test('something in the app that nobody listed could be anything', () => {
    expect(touched('lib/theme.dart')).toEqual(all);
    expect(touched('pubspec.yaml')).toEqual(all);
  });

  test('what is not in the app touches none', () => {
    expect(touched('docs/running.md', 'web/index.html', 'test/a_test.dart', 'lib/tool.dart')).toEqual([]);
  });
});

describe('changes.json', () => {
  test('it only names walks that are there, and shows every walk', () => {
    const named = plan.changes.flatMap(({ tries }) => tries.map((it) => it.walk));
    expect(new Set(named).difference(new Set([...allWalks, 'update']))).toBeEmpty();
    expect(new Set(allWalks).difference(new Set(named))).toBeEmpty();
    expect(new Set(Object.values(plan.touches).flat()).difference(new Set(allWalks))).toBeEmpty();
  });

  test('every walk is touched by something, and every path is there', async () => {
    const touched = new Set<string>(Object.values(plan.touches).flat());
    expect(new Set(allWalks).difference(touched)).toBeEmpty();
    for (const start of Object.keys(plan.touches)) {
      const files = [...new Glob(`${start}*`).scanSync({ cwd: root, dot: true }), ...new Glob(`${start}**/*`).scanSync({ cwd: root, dot: true })];
      expect(files, start).not.toBeEmpty();
    }
  });

  test('every picture and recording is one that its walk takes', async () => {
    for (const it of plan.changes.flatMap(({ tries }) => tries) as Plan['changes'][number]['tries']) {
      const walk = await Bun.file(it.walk === 'update' ? join(root, '.maestro/update.yaml') : pathOf(it.walk)).text();
      const saved = [
        ...[...walk.matchAll(/(?:takeScreenshot|startRecording): (\S+)/g)].map(([, name]) => name),
        ...[...walk.matchAll(/NAME: (\S+)/g)].flatMap(([, name]) => [`${name}-light`, `${name}-dark`]),
      ];
      for (const name of [...(it.pictures ?? []), it.before, it.video]) if (name) expect(saved, it.what).toContain(name);
    }
  });
});

describe('an older app', () => {
  const words = { Chat: 'Talk', 'Chat menu': 'Old menu' };

  test('it has the words of then, and a longer text wins over a piece of it', () => {
    expect(forOlderApp([{ tapOn: 'Chat menu' }, { tapOn: { text: 'Chat', index: 1 } }], words)).toEqual([
      { tapOn: { text: 'Old menu', optional: true } },
      { tapOn: { text: 'Talk', index: 1, optional: true } },
    ]);
  });

  test('nothing is checked, also inside of a condition, and the pictures stay', () => {
    const steps = [
      { assertVisible: 'Chat' },
      { runScript: { file: 'parts/heard.js' } },
      { runFlow: { when: { visible: 'Chat' }, commands: [{ assertVisible: 'Chat' }, { tapOn: 'Chat' }] } },
      { takeScreenshot: 'Chat-menu' },
      'back',
    ];
    expect(forOlderApp(steps, words)).toEqual([
      { runFlow: { when: { visible: 'Talk' }, commands: [{ tapOn: { text: 'Talk', optional: true } }] } },
      { takeScreenshot: 'Chat-menu' },
      'back',
    ]);
  });

  test('its code asks the server for everything, also for the login page', () => {
    const code = [
      "super(dio, 'https://api.twitch.tv/helix')",
      "Uri.parse('wss://irc-ws.chat.twitch.tv:443')",
      "Uri(scheme: 'https', host: 'id.twitch.tv', path: '/oauth2/authorize')",
      "file != null ? 'https:$url/${file.name}' : ''",
      "text: 'https://recent-messages.robotty.de/'",
    ].join('\n');
    expect(realAddresses(code)).toHaveLength(4);
    const pointed = pointAt('10.0.2.2:4000', code);
    expect(realAddresses(pointed)).toEqual([]);
    expect(pointed).toContain("'ws://10.0.2.2:4000/irc-ws.chat.twitch.tv:443'");
    expect(pointed).toContain("scheme: 'http', host: '10.0.2.2', port: 4000, path: '/id.twitch.tv/oauth2/authorize'");
    expect(pointed).toContain("'https://recent-messages.robotty.de/'");
  });
});

describe('the report', () => {
  const plan: Plan = {
    changes: [
      { title: 'Emotes', pull: 7, tries: [{ what: 'Opening the menu.', walk: 'menu', pictures: ['menu-open'], before: 'menu-old' }] },
      { title: 'Chat', tries: [{ what: 'Reading.', walk: 'read' }, { what: 'Never tried.', walk: 'other' }] },
    ],
    left: [{ what: 'Sound.', pull: 7 }],
  };
  const files = new Map([
    ['menu-open', '/a/menu-open.png'],
    ['menu-old', '/a/menu-old.png'],
    ['before/menu-old', '/b/menu-old.png'],
  ]);
  const passed = (walk: string): Result => ({ walk, run: '1', passed: true, seconds: 30 });
  const write = (results: Result[]) => writeReport({ plan, results, files, phone: 'an iPhone' });

  test('it says at the top whether everything worked, and counts for each change', () => {
    const { page, shown } = write([passed('menu'), passed('read')]);
    expect(page).toContain('Verdict: good, all 2 things tried worked');
    expect(page).toContain('- [#7](https://github.com/tommyxchow/frosty/pull/7) Emotes: all 1 worked.');
    expect(page).toContain('![Before: the app on main](before-menu-old.png) ![After: with this change](menu-old.png)');
    expect(Object.fromEntries(shown)).toEqual({
      'menu-open.png': '/a/menu-open.png',
      'menu-old.png': '/a/menu-old.png',
      'before-menu-old.png': '/b/menu-old.png',
    });
    expect(page).toContain('- Sound. ([#7]');
  });

  test('a walk that stopped says where, and one that never ran is left out', () => {
    const { page } = write([passed('read'), { walk: 'menu', run: '1', passed: false, seconds: 9, message: 'No button' }]);
    expect(page).toContain("Verdict: 1 of 2 things tried didn't work");
    expect(page).toContain('**Did not work:** Opening the menu.');
    expect(page).toContain('The walk `menu` stopped at: No button');
    expect(page).not.toContain('Never tried');
  });

  test('a walk that should have run and has no result did not work', () => {
    const { page } = writeReport({ plan, results: [passed('read')], files, phone: 'an iPhone', expected: ['read', 'menu'] });
    expect(page).toContain("Verdict: 1 of 2 things tried didn't work");
    expect(page).toContain('The walk `menu` stopped at: it never ran');
    expect(page).toContain('| menu | 0 of 1 |');
  });

  test("one failure in ten counts, and the older app's doesn't", () => {
    const failed = { ...passed('menu'), passed: false };
    expect(write([passed('menu'), failed]).page).toContain('**0 of 1 worked**');
    expect(write([passed('menu'), { ...failed, run: 'before' }]).page).toContain('all 1 worked');
  });

  test("the older app's pictures are never taken for the new one's", async () => {
    const folder = mkdtempSync(join(tmpdir(), 'walks-'));
    for (const run of ['1', 'before']) await Bun.write(join(folder, run, 'x/menu/takeScreenshot/menu-old.png'), run);
    const found = filesIn(folder);
    expect(await Bun.file(found.get('menu-old')!).text()).toBe('1');
    expect(await Bun.file(found.get('before/menu-old')!).text()).toBe('before');
  });

  test('the results are found for one phone and for more', async () => {
    const one = mkdtempSync(join(tmpdir(), 'walks-'));
    for (const file of ['results.json', '1/x', 'before/x']) await Bun.write(join(one, file), '');
    expect(phonesIn(one)).toEqual([one]);
    const more = mkdtempSync(join(tmpdir(), 'walks-'));
    for (const phone of ['walks-1', 'walks-2']) await Bun.write(join(more, phone, 'results.json'), '');
    expect(phonesIn(more).sort()).toEqual([join(more, 'walks-1'), join(more, 'walks-2')]);
  });

  test('a picture comes back out of a log', () => {
    const at = '2026-12-25T21:51:45.1234567Z ';
    // GitHub joins a log from pieces, and each piece starts with an invisible mark.
    const log = `${at}##[group]a\n${at}<file a.webp>\n${at}aGVs\n\uFEFF${at}bG8=\n${at}</file>\n${at}##[endgroup]\n`;
    expect(filesInLog(log)).toEqual([{ name: 'a.webp', bytes: Buffer.from('hello') }]);
  });
});
