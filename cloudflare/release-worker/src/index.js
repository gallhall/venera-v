const REPOSITORY = 'gallhall/venera-v';
const RELEASE_PATH_RE = /^\/releases\/download\/(v\d+\.\d+\.\d+)\/([^/]+)$/;
const ASSET_NAME_RE = /^[A-Za-z0-9_.+-]+$/;
const USER_AGENT = 'venera-v-release-mirror';

const SOURCE_HOST = 'sources.ggmorning.top';
const SOURCE_REPO = 'gallhall/venerav-configs';
const SOURCE_FILE = /^\/sources\/([0-9a-f]{40})\/([a-zA-Z0-9_-]+\.js|animeko_bt\.json)$/;

function resolveSource(pathname) {
  if (pathname === '/sources/index.json') {
    return {
      url: `https://github.com/${SOURCE_REPO}/releases/download/source-index/index.json`,
      name: 'index.json',
      cacheControl: 'no-store',
    };
  }
  const match = SOURCE_FILE.exec(pathname);
  if (!match) return null;
  const [, revision, name] = match;
  return {
    url: `https://raw.githubusercontent.com/${SOURCE_REPO}/${revision}/${name}`,
    name,
    cacheTtl: 31536000,
    cacheControl: 'public, max-age=31536000, immutable',
  };
}

const CONTENT_TYPES = {
  '.apk': 'application/vnd.android.package-archive',
  '.deb': 'application/vnd.debian.binary-package',
  '.dmg': 'application/x-apple-diskimage',
  '.exe': 'application/vnd.microsoft.portable-executable',
  '.ipa': 'application/octet-stream',
  '.js': 'text/plain; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.zip': 'application/zip',
  '.zst': 'application/zstd',
};

const PASS_REQUEST_HEADERS = [
  'Range',
  'If-None-Match',
  'If-Modified-Since',
  'If-Range',
];

const PASS_RESPONSE_HEADERS = [
  'Content-Type',
  'Content-Length',
  'Content-Range',
  'Accept-Ranges',
  'ETag',
  'Last-Modified',
  'Content-Disposition',
];

function contentTypeFor(name) {
  const dot = name.lastIndexOf('.');
  if (dot < 0) return 'application/octet-stream';
  return CONTENT_TYPES[name.slice(dot).toLowerCase()] ?? 'application/octet-stream';
}

function resolveUpstream(pathname) {
  if (pathname === '/update.json') {
    return {
      url: `https://github.com/${REPOSITORY}/releases/latest/download/update.json`,
      name: 'update.json',
      cacheControl: 'no-store',
      attachment: false,
    };
  }
  const match = RELEASE_PATH_RE.exec(pathname);
  if (!match) return null;
  let name;
  try {
    name = decodeURIComponent(match[2]);
  } catch {
    return null;
  }
  if (!ASSET_NAME_RE.test(name) || name === '.' || name === '..') {
    return null;
  }
  return {
    url: `https://github.com/${REPOSITORY}/releases/download/${match[1]}/${encodeURIComponent(name)}`,
    name,
    cacheTtl: 31536000,
    cacheControl: 'public, max-age=31536000, immutable',
    attachment: true,
  };
}

function buildUpstreamHeaders(request) {
  const headers = new Headers();
  headers.set('User-Agent', USER_AGENT);
  for (const name of PASS_REQUEST_HEADERS) {
    const value = request.headers.get(name);
    if (value) headers.set(name, value);
  }
  return headers;
}

function buildResponseHeaders(upstream, target) {
  const headers = new Headers();
  for (const name of PASS_RESPONSE_HEADERS) {
    const value = upstream.headers.get(name);
    if (value) headers.set(name, value);
  }
  if (upstream.status === 200 || upstream.status === 206 || upstream.status === 304) {
    if (!target.attachment || !headers.has('Content-Type')) {
      headers.set('Content-Type', contentTypeFor(target.name));
    }
    if (!headers.has('Accept-Ranges')) {
      headers.set('Accept-Ranges', 'bytes');
    }
    if (target.attachment && !headers.has('Content-Disposition')) {
      headers.set('Content-Disposition', `attachment; filename="${target.name}"`);
    }
    headers.set('Cache-Control', target.cacheControl);
  } else {
    headers.set('Cache-Control', 'no-store');
  }
  headers.set('X-Content-Type-Options', 'nosniff');
  return headers;
}

export default {
  async fetch(request, _env, ctx) {
    if (request.method !== 'GET' && request.method !== 'HEAD') {
      return new Response('Method Not Allowed', {
        status: 405,
        headers: { Allow: 'GET, HEAD' },
      });
    }

    const url = new URL(request.url);
    const dev = url.hostname.endsWith('.workers.dev');
    const source = url.hostname === SOURCE_HOST || (dev && url.pathname.startsWith('/sources/'));
    const target = source ? resolveSource(url.pathname) : resolveUpstream(url.pathname);
    if (!target || (dev && target.attachment)) {
      return new Response('Not Found', { status: 404 });
    }

    const rangeHeader = request.headers.get('Range');
    const conditional =
      request.headers.has('If-None-Match') ||
      request.headers.has('If-Modified-Since');

    // Normalize cache key without query strings so ?random=... cannot bypass cache.
    const cache = target.cacheTtl && typeof caches !== 'undefined' ? caches.default : null;
    const cacheKey = new Request(`${url.origin}${url.pathname}`, {
      method: 'GET',
    });

    if (cache && request.method === 'GET' && !rangeHeader && !conditional) {
      const cached = await cache.match(cacheKey);
      if (cached) {
        return cached;
      }
    }

    const upstream = await fetch(target.url, {
      method: request.method,
      headers: buildUpstreamHeaders(request),
      redirect: 'follow',
      ...(target.cacheTtl
        ? { cf: {
            cacheEverything: true,
            ...(source
              ? { cacheTtlByStatus: { 200: target.cacheTtl, '400-599': -1 } }
              : { cacheTtl: target.cacheTtl }),
          } }
        : { cache: 'no-store' }),
    });

    const headers = buildResponseHeaders(upstream, target);
    const body = request.method === 'HEAD' || upstream.status === 304
      ? null
      : upstream.body;
    const response = new Response(body, {
      status: upstream.status,
      headers,
    });

    if (
      cache &&
      request.method === 'GET' &&
      upstream.status === 200 &&
      !rangeHeader &&
      !conditional
    ) {
      const put = cache.put(cacheKey, response.clone()).catch(() => {});
      if (ctx?.waitUntil) {
        ctx.waitUntil(put);
      }
    }
    return response;
  },
};
