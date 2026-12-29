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

test('upstream errors become an uncached 502', async () => {
  for (const fake of [async () => new Response('', { status: 500 }), async () => { throw new Error('down'); }]) {
    globalThis.fetch = fake;
    const res = await call('/auvasa/alert');
    assert.equal(res.status, 502);
    assert.equal(res.headers.get('cache-control'), 'no-store');
  }
});
