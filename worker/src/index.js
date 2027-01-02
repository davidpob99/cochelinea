// Lets the web app read the live data of AUVASA (plain HTTP), Burgos, Salamanca, Palencia, Ávila,
// Soria, Segovia and Renfe, which lack CORS, and .github/workflows/gtfs.yml download Burgos' GTFS,
// whose server does not answer GitHub. Only these paths are forwarded.

// By host name: Workers cannot fetch an IP address (this is the reverse DNS of 212.170.201.204).
const AUVASA = 'http://204.red-212-170-201.staticip.rima-tde.net:50080/GTFSRTapi/api';

// Same query as lib/sources/burgos_source.dart.
const BURGOS_PORTLET = 'as_asac_isaenext_IsaenextWebPortlet';
const burgosEstimations = (stop) =>
  'https://movilidad.aytoburgos.es/rutas-en-directo?' +
  new URLSearchParams({
    p_p_id: BURGOS_PORTLET,
    p_p_lifecycle: '2',
    p_p_resource_id: 'resourceEstimations',
    p_p_cacheability: 'cacheLevelPage',
    [`_${BURGOS_PORTLET}_tipo`]: '1',
    [`_${BURGOS_PORTLET}_nodoIds`]: `${stop},`,
  });

const BURGOS_GTFS = 'https://www.aytoburgos.es/GTFS/Google_transit.zip';

// Its website refuses requests without a user agent, and Workers send none.
const USER_AGENT = 'bus-times-proxy/1.0';

const PROTOBUF = 'application/x-protobuf';

const RENFE = 'https://gtfsrt.renfe.com';

// The live times of these cities come by SIRI (SOAP), so a GET here becomes a POST there. Same
// services and request as lib/sources/siri.dart; the `Request`/`ServiceRequestInfo` wrappers must be
// unqualified (xmlns=""), or the service answers "Empty request".
const siriMonitoring = ({ url, account, key, requestor, userAgent = USER_AGENT }) => ({
  type: 'text/xml; charset=utf-8',
  url: (params) => (/^[0-9]{1,5}$/.test(params.get('stop') ?? '') ? url : null),
  request: (params) => {
    const now = `<s:RequestTimestamp>${new Date().toISOString()}</s:RequestTimestamp>`;
    return {
      method: 'POST',
      headers: {
        'User-Agent': userAgent,
        'Content-Type': 'text/xml; charset=utf-8',
        SOAPAction: '"http://tempuri.org/GetStopMonitoring"',
      },
      body:
        '<?xml version="1.0" encoding="UTF-8"?>' +
        '<soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/"><soap:Body>' +
        '<GetStopMonitoring xmlns="http://tempuri.org/"><request>' +
        `<ServiceRequestInfo xmlns="" xmlns:s="http://www.siri.org.uk/siri">${now}` +
        `<s:AccountId>${account}</s:AccountId><s:AccountKey>${key}</s:AccountKey>` +
        (requestor ? `<s:RequestorRef>${requestor}</s:RequestorRef>` : '') +
        '</ServiceRequestInfo>' +
        `<Request xmlns="" xmlns:s="http://www.siri.org.uk/siri" version="2.0">${now}` +
        `<s:MonitoringRef>${params.get('stop')}</s:MonitoringRef></Request>` +
        '</request></GetStopMonitoring></soap:Body></soap:Envelope>',
    };
  },
});

// PALBUS' server is behind an Imperva/Incapsula WAF that only lets the app's user agent through.
const PALBUS = {
  url: 'https://www.palbus.es/Siri/SiriWS.asmx',
  account: 'siripalbus',
  key: 'siri1palbus*',
  requestor: 'cochelinea',
  userAgent: 'ksoap2-android/2.6.0+',
};

const avanza = (service, account) => ({
  url: `https://sirigmv.avanzagrupo.com/${service}/SiriWS.asmx`,
  account,
  key: account,
});

// Each path's content type and upstream URL; no URL if the parameters are not valid.
// `timeout` in ms, if it needs more than the default. `headers` for the upstream, if any.
const FEEDS = {
  '/auvasa/tripupdate': { type: PROTOBUF, url: () => `${AUVASA}/tripupdate` },
  '/auvasa/alert': { type: PROTOBUF, url: () => `${AUVASA}/alert` },
  '/renfe/trip_updates.pb': { type: PROTOBUF, url: () => `${RENFE}/trip_updates.pb` },
  '/renfe/trip_updates_LD.pb': { type: PROTOBUF, url: () => `${RENFE}/trip_updates_LD.pb` },
  '/renfe/alerts.pb': { type: PROTOBUF, url: () => `${RENFE}/alerts.pb` },
  '/burgos/estimations': {
    type: 'application/json; charset=utf-8',
    url: (params) => {
      const stop = params.get('stop') ?? '';
      return /^[0-9]{1,5}$/.test(stop) ? burgosEstimations(stop) : null;
    },
  },
  '/salamanca/arrivals': {
    type: 'application/json; charset=utf-8',
    headers: { 'User-Agent': USER_AGENT },
    url: (params) => {
      const stop = params.get('stop') ?? '';
      return /^[0-9]{1,5}$/.test(stop) ? `https://salamancadetransportes.com/api/siri/arrivals?stop=${stop}` : null;
    },
  },
  '/palencia/monitoring': siriMonitoring(PALBUS),
  '/avila/monitoring': siriMonitoring(avanza('Siriv2_Avilabus', 'avilabus')),
  '/soria/monitoring': siriMonitoring(avanza('Siriv2', 'soria')),
  '/segovia/monitoring': siriMonitoring(avanza('Siriv2', 'SegoviaGeo')),
  '/burgos/gtfs': { type: 'application/zip', url: () => BURGOS_GTFS, timeout: 30000 },
};

const TIMEOUT = 8000;
const CACHE_SECONDS = 20;
const CORS = { 'Access-Control-Allow-Origin': '*' };

const failure = (status, text, headers = {}) =>
  new Response(text, { status, headers: { ...CORS, 'Cache-Control': 'no-store', ...headers } });

export default {
  async fetch(request) {
    const { pathname, searchParams } = new URL(request.url);
    const feed = Object.hasOwn(FEEDS, pathname) ? FEEDS[pathname] : null;
    if (!feed) return failure(404, 'Not found');
    if (request.method !== 'GET') return failure(405, 'Method not allowed', { Allow: 'GET' });
    const url = feed.url(searchParams);
    if (!url) return failure(400, 'Bad request');
    const { method = 'GET', body, headers = feed.headers } = feed.request ? feed.request(searchParams) : {};

    try {
      // Nothing else from the visitor's request is passed on.
      const upstream = await fetch(url, {
        method,
        body,
        headers,
        signal: AbortSignal.timeout(feed.timeout ?? TIMEOUT),
        // The SOAP services have one URL for every stop, and some for several cities.
        ...(method === 'GET' && {
          cf: { cacheEverything: true, cacheTtlByStatus: { '200-299': CACHE_SECONDS, '300-599': 0 } },
        }),
      });
      if (!upstream.ok) return failure(502, `Upstream HTTP ${upstream.status}`);
      return new Response(upstream.body, {
        headers: {
          ...CORS,
          'Content-Type': feed.type,
          'Cache-Control': `public, max-age=${CACHE_SECONDS}`,
          'X-Content-Type-Options': 'nosniff',
        },
      });
    } catch {
      return failure(502, 'Upstream unavailable');
    }
  },
};
