import assert from 'node:assert/strict';
import { afterEach, test } from 'node:test';

import worker from '../src/index.js';

const realFetch = globalThis.fetch;
afterEach(() => (globalThis.fetch = realFetch));

const call = (path, init) => worker.fetch(new Request(`https://proxy.example${path}`, init));

test('forwards a feed with CORS', async () => {
  let asked;
  globalThis.fetch = async (url) => ((asked = url), new Response(new Uint8Array([1, 2, 3])));
  const res = await call('/auvasa/tripupdate');
  assert.equal(res.status, 200);
  assert.match(asked, /\/tripupdate$/);
  assert.equal(res.headers.get('access-control-allow-origin'), '*');
  assert.deepEqual([...new Uint8Array(await res.arrayBuffer())], [1, 2, 3]);
});

test("forwards only Renfe's feeds in use", async () => {
  const asked = [];
  globalThis.fetch = async (url) => (asked.push(url), new Response(new Uint8Array([1])));
  for (const file of ['trip_updates.pb', 'trip_updates_LD.pb', 'alerts.pb']) {
    assert.equal((await call(`/renfe/${file}`)).status, 200);
  }
  assert.deepEqual(asked, [
    'https://gtfsrt.renfe.com/trip_updates.pb',
    'https://gtfsrt.renfe.com/trip_updates_LD.pb',
    'https://gtfsrt.renfe.com/alerts.pb',
  ]);
  assert.equal((await call('/renfe/vehicle_positions.pb')).status, 404);
});

test('anything else is refused without contacting AUVASA', async () => {
  globalThis.fetch = () => assert.fail('must not fetch');
  for (const path of ['/', '/auvasa/GTFSFile', '/constructor', '/?url=http://example.com']) {
    assert.equal((await call(path)).status, 404);
  }
  assert.equal((await call('/auvasa/alert', { method: 'POST' })).status, 405);
});

test('asks Burgos only for the given stop', async () => {
  let asked;
  globalThis.fetch = async (url) => ((asked = new URL(url)), new Response('[]'));
  const res = await call('/burgos/estimations?stop=402&other=1');
  assert.equal(res.status, 200);
  assert.match(res.headers.get('content-type'), /^application\/json/);
  assert.equal(asked.host, 'movilidad.aytoburgos.es');
  assert.equal(asked.searchParams.get('_as_asac_isaenext_IsaenextWebPortlet_nodoIds'), '402,');
  assert.equal(asked.searchParams.has('other'), false);
});

test('an invalid stop is refused without contacting Burgos', async () => {
  globalThis.fetch = () => assert.fail('must not fetch');
  for (const query of ['', '?stop=', '?stop=PA00402', '?stop=1,2', '?stop=123456', '?stop=1%0A']) {
    assert.equal((await call(`/burgos/estimations${query}`)).status, 400);
  }
});

test('asks Salamanca only for the given stop, with a user agent', async () => {
  let asked, headers;
  globalThis.fetch = async (url, init) => ((asked = url), (headers = init.headers), new Response('{"data":[]}'));
  const res = await call('/salamanca/arrivals?stop=45&other=1');
  assert.equal(res.status, 200);
  assert.equal(asked, 'https://salamancadetransportes.com/api/siri/arrivals?stop=45');
  assert.ok(headers['User-Agent']);

  globalThis.fetch = () => assert.fail('must not fetch');
  for (const query of ['', '?stop=', '?stop=1%262', '?stop=123456']) {
    assert.equal((await call(`/salamanca/arrivals${query}`)).status, 400);
  }
});

test('asks PALBUS for the given stop with a SOAP POST and the app user agent', async () => {
  let asked, init;
  globalThis.fetch = async (url, opts) => ((asked = url), (init = opts), new Response('<x/>'));
  const res = await call('/palencia/monitoring?stop=11&other=1');
  assert.equal(res.status, 200);
  assert.match(res.headers.get('content-type'), /^text\/xml/);
  assert.equal(asked, 'https://www.palbus.es/Siri/SiriWS.asmx');
  assert.equal(init.method, 'POST');
  assert.equal(init.headers['User-Agent'], 'ksoap2-android/2.6.0+');
  assert.equal(init.headers.SOAPAction, '"http://tempuri.org/GetStopMonitoring"');
  assert.match(init.body, /<s:MonitoringRef>11<\/s:MonitoringRef>/);

  globalThis.fetch = () => assert.fail('must not fetch');
  for (const query of ['', '?stop=', '?stop=1%262', '?stop=123456', '?stop=11%0A']) {
    assert.equal((await call(`/palencia/monitoring${query}`)).status, 400);
  }
});

test("asks Avanza's service of each city, with its own account", async () => {
  for (const [city, service, account] of [
    ['avila', 'Siriv2_Avilabus', 'avilabus'],
    ['soria', 'Siriv2', 'soria'],
    ['segovia', 'Siriv2', 'SegoviaGeo'],
  ]) {
    let asked, init;
    globalThis.fetch = async (url, opts) => ((asked = url), (init = opts), new Response('<x/>'));
    assert.equal((await call(`/${city}/monitoring?stop=1`)).status, 200);
    assert.equal(asked, `https://sirigmv.avanzagrupo.com/${service}/SiriWS.asmx`);
    assert.match(init.body, new RegExp(`<s:AccountId>${account}</s:AccountId>`));
    assert.match(init.body, /<s:MonitoringRef>1<\/s:MonitoringRef>/);

    globalThis.fetch = () => assert.fail('must not fetch');
    assert.equal((await call(`/${city}/monitoring?stop=1%3C`)).status, 400);
  }
});

test('forwards the Burgos GTFS zip', async () => {
  let asked;
  globalThis.fetch = async (url) => ((asked = url), new Response(new Uint8Array([80, 75, 3, 4])));
  const res = await call('/burgos/gtfs?url=http://example.com');
  assert.equal(res.status, 200);
  assert.equal(res.headers.get('content-type'), 'application/zip');
  assert.equal(asked, 'https://www.aytoburgos.es/GTFS/Google_transit.zip');
  assert.deepEqual([...new Uint8Array(await res.arrayBuffer())], [80, 75, 3, 4]);
});

test('upstream errors become an uncached 502', async () => {
  for (const fake of [async () => new Response('', { status: 500 }), async () => { throw new Error('down'); }]) {
    globalThis.fetch = fake;
    const res = await call('/auvasa/alert');
    assert.equal(res.status, 502);
    assert.equal(res.headers.get('cache-control'), 'no-store');
  }
});
