// The live video of the pretend Twitch: twenty seconds with a counter in the
// picture, over and over. video/ holds it cut in ten parts, those again with only
// the sound, and once in one piece.
import { join } from 'node:path';

const parts = 10;
const secondsEach = 2;
const file = (name: string) => new Response(Bun.file(join(import.meta.dir, 'video', name)));
const playlist = (lines: string[]) =>
  new Response(`${lines.join('\n')}\n`, {
    headers: { 'content-type': 'application/vnd.apple.mpegurl', 'cache-control': 'no-store' },
  });

/** The number of the newest part at [now]. It counts from 1970, so every start of the server agrees. */
export const newest = (now: number) => Math.floor(now / 1000 / secondsEach) - 1;

/** What Twitch calls a quality, all with the same picture here. */
const qualities = [
  { name: '720p60', size: '1280x720', rate: 60, bandwidth: 3_000_000 },
  { name: '480p30', size: '852x480', rate: 30, bandwidth: 1_400_000 },
  { name: '160p30', size: '284x160', rate: 30, bandwidth: 230_000 },
];

/** The list of qualities. Its shape is the one the player's own tests read. */
export const listQualities = (address: string) =>
  playlist([
    '#EXTM3U',
    ...qualities.flatMap(({ name, size, rate, bandwidth }) => [
      `#EXT-X-STREAM-INF:BANDWIDTH=${bandwidth},RESOLUTION=${size},CODECS="avc1.42C01E,mp4a.40.2",FRAME-RATE=${rate}.000`,
      `${address}/${name}.m3u8`,
    ]),
    // Only the sound, which has no size.
    '#EXT-X-STREAM-INF:BANDWIDTH=160000,CODECS="mp4a.40.2"',
    `${address}/audio_only.m3u8`,
  ]);

/** The last half minute of the stream, which players ask for again and again. */
export function listParts(now = Date.now(), kind = '') {
  const last = newest(now);
  const first = last - 14;
  return playlist([
    '#EXTM3U',
    '#EXT-X-VERSION:3',
    `#EXT-X-TARGETDURATION:${secondsEach}`,
    `#EXT-X-MEDIA-SEQUENCE:${first}`,
    `#EXT-X-DISCONTINUITY-SEQUENCE:${Math.floor(first / parts)}`,
    ...Array.from({ length: last - first + 1 }, (_, index) => first + index).flatMap((part) => [
      // The counter starts again here.
      ...(part % parts === 0 && part !== first ? ['#EXT-X-DISCONTINUITY'] : []),
      `#EXT-X-PROGRAM-DATE-TIME:${new Date(part * secondsEach * 1000).toISOString()}`,
      `#EXTINF:${secondsEach}.000,live`,
      `${part}${kind}.ts`,
    ]),
  ]);
}

/**
 * Answers for everything under [path] of the stream's own address. The parts from
 * [brokenFrom] on have the right length and nothing in them that a player knows.
 */
export function streamFile(path: string, brokenFrom = Infinity): Response {
  if (path.endsWith('.m3u8')) return listParts(Date.now(), path.endsWith('/audio_only.m3u8') ? '-sound' : '');
  const [, number, kind = ''] = path.match(/(\d+)(-sound)?\.ts$/) ?? [];
  const part = Number(number);
  if (path.endsWith('/clip.mp4')) return file('clip.mp4');
  if (part >= brokenFrom) return new Response(new Uint8Array(188 * 64).fill(0x2a));
  return Number.isInteger(part) ? file(`${part % parts}${kind}.ts`) : new Response(null, { status: 404 });
}

/**
 * Twitch's own player, as far as the app touches it: the names it gives its
 * buttons, from `video_store.dart`. The play button goes away while it plays.
 */
export const webPlayer = (address: string) =>
  new Response(
    `<!doctype html><meta name="viewport" content="width=device-width, initial-scale=1"><title>Pretend player</title>
    <style>
      body { margin: 0; background: #000; color: #fff; font: 16px system-ui }
      video { width: 100vw; height: 100vh; object-fit: contain }
      [data-a-target="player-overlay-play-button"] {
        position: fixed; inset: 0; margin: auto; width: 96px; height: 56px;
        border: 0; border-radius: 8px; background: #a970ff; color: #fff; font-size: 28px;
      }
      .player-controls { position: fixed; bottom: 0; left: 0; right: 0; padding: 8px; background: #0008 }
    </style>
    <div class="video-player">
      <video playsinline autoplay loop src="${address}/clip.mp4"></video>
      <button data-a-target="player-overlay-play-button" aria-label="Twitch's own play button">&#9654;</button>
      <div class="player-controls">Twitch's own controls</div>
    </div>
    <script>
      const video = document.querySelector('video');
      const play = document.querySelector('button');
      const show = () => { play.style.display = video.paused ? '' : 'none'; };
      play.onclick = () => video.play();
      for (const it of ['play', 'playing', 'pause']) video.addEventListener(it, show);
      show();
    </script>`,
    { headers: { 'content-type': 'text/html; charset=utf-8' } },
  );
