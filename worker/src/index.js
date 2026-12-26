// Lets the web app read AUVASA's live feeds, which are plain HTTP without CORS.
// Only these two paths are forwarded.

// By host name: Workers cannot fetch an IP address (this is the reverse DNS of 212.170.201.204).
const AUVASA = 'http://204.red-212-170-201.staticip.rima-tde.net:50080/GTFSRTapi/api';

const FEEDS = {
  '/auvasa/tripupdate': `${AUVASA}/tripupdate`,
  '/auvasa/alert': `${AUVASA}/alert`,
};

const CACHE_SECONDS = 20;
const CORS = { 'Access-Control-Allow-Origin': '*' };

const failure = (status, text, headers = {}) =>
  new Response(text, { status, headers: { ...CORS, 'Cache-Control': 'no-store', ...headers } });

export default {
  async fetch(request) {
    const { pathname } = new URL(request.url);
    const feed = Object.hasOwn(FEEDS, pathname) ? FEEDS[pathname] : null;
    if (!feed) return failure(404, 'Not found');
    if (request.method !== 'GET') return failure(405, 'Method not allowed', { Allow: 'GET' });

    try {
      // Nothing from the visitor's request is passed on.
      const upstream = await fetch(feed, {
        signal: AbortSignal.timeout(8000),
        cf: { cacheEverything: true, cacheTtlByStatus: { '200-299': CACHE_SECONDS, '300-599': 0 } },
      });
      if (!upstream.ok) return failure(502, `Upstream HTTP ${upstream.status}`);
      return new Response(upstream.body, {
        headers: {
          ...CORS,
          'Content-Type': 'application/x-protobuf',
          'Cache-Control': `public, max-age=${CACHE_SECONDS}`,
          'X-Content-Type-Options': 'nosniff',
        },
      });
    } catch {
      return failure(502, 'Upstream unavailable');
    }
  },
};
