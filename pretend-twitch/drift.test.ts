import { describe, expect, test } from 'bun:test';
import { compareTags, compareWithPage, compareWithReal, compareWithReference, readSection } from './drift.ts';
import type { Answer } from './server.ts';

// The way Twitch's reference writes a call, cut down to one made-up call.
const reference = `# Trees

## Get Oaks {#get-oaks}

### Endpoint

\`GET https://api.twitch.tv/helix/oaks\`

### Authorization

- A [user access token](https://dev.twitch.tv/docs/authentication.md) that includes the **user:read:oaks** scope.

### Query Parameters

- \`user_id\` — String, **Required**. Whose oaks.
- \`first\` — Integer. How many.

### Response Body

- \`data\` — Object[]. The oaks.
  - \`data.id\` — String. Which one.
  - \`data.height\` — Integer. In meters.
  - \`data.tags\` — String[], Nullable. What people call it.
  - \`data.planter\` — Object. Who planted it.
    - \`data.planter.name\` — String. Their name.

### Response Codes

- **200 OK** — Here they are.

## Get Elms {#get-elms}

### Endpoint

\`GET https://api.twitch.tv/helix/elms\`
`;

const answer: Answer = {
  call: 'GET https://api.twitch.tv/helix/oaks',
  source: '',
  scope: 'user:read:oaks',
  needs: ['user_id'],
  body: { data: [{ id: '1', height: 12, tags: null, planter: { name: 'Rowan' } }] },
};
const changes = (from: string, to: string, ours = answer, anchor = 'get-oaks') =>
  compareWithReference(ours, readSection(reference.replace(from, to), anchor));

describe("Twitch's reference", () => {
  test('an answer that still fits has no changes', () => {
    expect(changes('', '')).toEqual([]);
  });

  test.each([
    ['a field that went', '`data.planter.name`', '`data.planter.login`', 'no longer has data.planter.name'],
    ['a field of another type', '`data.height` — Integer', '`data.height` — String', 'has data.height as String, not Integer'],
    ['a field that is never null now', 'String[], Nullable', 'String[]', 'has data.tags as String[], not null'],
    ['another address', 'helix/oaks`', 'helix/trees`', 'is now GET https://api.twitch.tv/helix/trees'],
    ['another permission', '**user:read:oaks**', '**user:read:trees**', 'no longer goes by user:read:oaks, but by user:read:trees'],
    ['something new it must be told', '`first` — Integer', '`first` — Integer, **Required**', 'now needs ?first='],
    ['something it no longer takes', '`user_id` — String', '`person` — String', 'now needs ?person='],
    ['a call that went', '{#get-oaks}', '{#get-trees}', 'is gone from the reference'],
  ])('%s is told', (_, from, to, told) => {
    expect(changes(from, to)).toContain(told);
  });

  test('a permission that is new is told', () => {
    const open = { ...answer, scope: undefined };
    expect(changes('', '', open)).toEqual(['now needs user:read:oaks']);
  });

  test('a new field is no change, since nothing reads it yet', () => {
    expect(changes('  - `data.height`', '  - `data.age` — Integer. In years.\n  - `data.height`')).toEqual([]);
  });
});

describe('a real answer', () => {
  const ours = { sets: { '3': [{ id: 'a', owner: { name: 'Rowan' }, artist: null }] } };

  test('may have more than ours, and other values and ids', () => {
    expect(compareWithReal(ours, { sets: { '9': [{ id: 'b', owner: { name: 'x', id: 2 }, artist: 'y' }] }, more: 1 })).toEqual([]);
  });

  test('that lost a field is told', () => {
    expect(compareWithReal(ours, { sets: { '9': [{ id: 'b', owner: {}, artist: null }] } })).toEqual(['no longer has sets.*.owner.name']);
  });

  test('with a field of another type is told', () => {
    expect(compareWithReal(ours, { sets: { '9': [{ id: 5, owner: { name: 'x' }, artist: null }] } })).toEqual([
      'has sets.*.id as Integer, not String',
    ]);
  });

  test('with nothing but null in a field is told, and with null now and then is not', () => {
    expect(compareWithReal([{ id: 'a' }], [{ id: null }])).toEqual(['has id as null, not String']);
    expect(compareWithReal([{ id: 'a' }], [{ id: null }, { id: 'b' }])).toEqual([]);
  });

  test('that is something else altogether is told', () => {
    expect(compareWithReal(ours, undefined)).toContain('has the whole answer as Undefined, not Object');
    expect(compareWithReal([{ id: 'a' }], { message: 'gone' })).toContain('has the whole answer as Object, not Object[]');
  });
});

test('a field that a page about signing in no longer names is told', () => {
  const page = '# Tokens\n\n## One Flow\n\n```json\n{\n  "access_token": "a",\n  "scope": []\n}\n```\n\n## Another Flow\n\n| Field |\n| --- |\n| expires\\_in |\n';
  const token = { call: '', source: 'https://x/page.md#one-flow', body: { access_token: 'a', expires_in: 1 } };
  expect(compareWithPage(token, page)).toEqual(['no longer has expires_in']);
  expect(compareWithPage({ ...token, source: 'https://x/page.md' }, page)).toEqual([]);
  expect(compareWithPage({ ...token, source: 'https://x/page.md#gone' }, page)).toEqual(['is gone from its page']);
});

test('a tag that chat no longer has is told', () => {
  const page = '# IRC\n\n### USERSTATE Tags\n\n| Tag | Description |\n| - | - |\n| color | Of the name. |\n\n### Other\n\n| id | No. |\n';
  expect(compareTags('@color=;id=1 :tmi.twitch.tv USERSTATE #mapletree', page)).toEqual(['no longer has the tag id']);
});
