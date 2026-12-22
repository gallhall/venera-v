import assert from 'node:assert/strict';
import test from 'node:test';

import worker from '../src/index.js';

const originalFetch = globalThis.fetch;

test.afterEach(() => {
  globalThis.fetch = originalFetch;
});

test('proxies Apple installer with encoded plus sign and ignores query strings', async () => {
  let captured = null;
  globalThis.fetch = async (url, init) => {
    captured = { url, init };
    return new Response('abcdef', {
      status: 200,
      headers: {
        'Content-Type': 'application/octet-stream',
        'Content-Length': '6',
      },
    });
  };

  const res = await worker.fetch(
    new Request('https://github.ggmorning.top/releases/download/v3.6.4/venera-v-3.6.4%2B364.dmg?bust=1'),
    {},
    {},
  );
  assert.equal(
    captured.url,
    'https://github.com/gallhall/venera-v/releases/download/v3.6.4/venera-v-3.6.4%2B364.dmg',
  );
  assert.equal(captured.init.redirect, 'follow');
  assert.equal(res.status, 200);
  assert.equal(res.headers.get('Content-Length'), '6');
  assert.equal(res.headers.get('Cache-Control'), 'public, max-age=31536000, immutable');
  assert.equal(await res.text(), 'abcdef');
});

test('proxies update.json with json content type and no cache', async (t) => {
  let capturedUrl = null;
  const previous = globalThis.caches;
  globalThis.caches = { default: {
    match: () => assert.fail('stale cache lookup'),
    put: () => assert.fail('metadata cached'),
  } };
  t.after(() => { globalThis.caches = previous; });
  globalThis.fetch = async (url, init) => {
    assert.equal(init.cache, 'no-store');
    assert.equal(init.cf, undefined);
    capturedUrl = url;
    return new Response('{"tag_name":"v3.6.4"}', {
      status: 200,
      headers: { 'Content-Type': 'text/plain; charset=utf-8' },
    });
  };

  const res = await worker.fetch(
    new Request('https://github.ggmorning.top/update.json?x=1'),
    {},
    {},
  );
  assert.equal(
    capturedUrl,
    'https://github.com/gallhall/venera-v/releases/latest/download/update.json',
  );
  assert.equal(res.status, 200);
  assert.equal(res.headers.get('Content-Type'), 'application/json; charset=utf-8');
  assert.equal(res.headers.get('Cache-Control'), 'no-store');
});

test('forwards Range header and preserves 206 partial content', async () => {
  let sentRange = null;
  globalThis.fetch = async (_url, init) => {
    sentRange = init.headers.get('Range');
    return new Response('abc', {
      status: 206,
      headers: {
        'Content-Range': 'bytes 0-2/6',
        'Content-Length': '3',
      },
    });
  };

  const res = await worker.fetch(
    new Request('https://github.ggmorning.top/releases/download/v3.6.4/venera-v-3.6.4.apk', {
      headers: { Range: 'bytes=0-2' },
    }),
    {},
    {},
  );
  assert.equal(sentRange, 'bytes=0-2');
  assert.equal(res.status, 206);
  assert.equal(res.headers.get('Content-Range'), 'bytes 0-2/6');
  assert.equal(await res.text(), 'abc');
});

test('blocks traversal, arbitrary paths, and non-GET methods', async () => {
  globalThis.fetch = async () => {
    throw new Error('upstream should not be called');
  };
  for (const url of [
    'https://github.ggmorning.top/releases/download/v3.6.4/..%2Fsecret',
    'https://mirror.example.workers.dev/releases/download/v3.6.4/file.apk',
    'https://github.ggmorning.top/other/repo/releases/download/v1.0.0/a.apk',
    'https://github.ggmorning.top/releases/download/latest/file.apk',
  ]) {
    const res = await worker.fetch(new Request(url), {}, {});
    assert.equal(res.status, 404);
  }
  const post = await worker.fetch(
    new Request('https://github.ggmorning.top/update.json', { method: 'POST' }),
    {},
    {},
  );
  assert.equal(post.status, 405);
});

test('does not cache upstream errors and returns 404 for root', async () => {
  globalThis.fetch = async () => new Response('missing', { status: 404 });
  const miss = await worker.fetch(
    new Request('https://github.ggmorning.top/releases/download/v3.6.4/missing.apk'),
    {},
    {},
  );
  assert.equal(miss.status, 404);
  assert.equal(miss.headers.get('Cache-Control'), 'no-store');

  const root = await worker.fetch(new Request('https://github.ggmorning.top/'), {}, {});
  assert.equal(root.status, 404);
});

test('isolates source traffic and only caches commit-pinned files', async () => {
  const rev = 'a'.repeat(40);
  const request = (host, path) => worker.fetch(new Request(`https://${host}/${path}`), {}, {});
  const host = 'sources.ggmorning.top';
  const hits = [];
  globalThis.fetch = async (url, options) => {
    hits.push([url, options]);
    return new Response('ok');
  };
  for (const path of ['sources/main/a.js', 'sources/bad.js', 'sources/' + rev + '/x%2Fy.js',
                      'update.json', 'releases/download/v3.7.2/file.apk']) {
    assert.equal((await request(host, path)).status, 404);
  }
  assert.equal((await request('github.ggmorning.top', 'sources/index.json')).status, 404);
  assert.equal(hits.length, 0);
  const index = await request(host, 'sources/index.json');
  assert.equal(index.headers.get('Cache-Control'), 'no-store');
  assert.equal(hits[0][0], 'https://github.com/gallhall/venerav-configs/releases/download/source-index/index.json');
  assert.equal(hits[0][1].cache, 'no-store');
  const script = await request('example.workers.dev', `sources/${rev}/a.js`);
  assert.match(script.headers.get('Cache-Control'), /immutable/);
  assert.equal(hits[1][0], `https://raw.githubusercontent.com/gallhall/venerav-configs/${rev}/a.js`);
  assert.equal(hits[1][1].cf.cacheTtlByStatus[200], 31536000);
  assert.equal((await request(host, `sources/${rev}/animeko_bt.json`)).status, 200);
});
