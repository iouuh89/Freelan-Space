import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createHandler } from './handler.mjs';

const url = 'https://project.supabase.co/functions/v1/referral-landing';

test('existing referral URLs redirect to the configured HTTPS APK without forwarding the code', async () => {
  const apk = 'https://updates.example.test/releases/app.apk?a=1&b=2';
  const handler = createHandler({ readDownload: async () => apk });
  for (const method of ['GET', 'HEAD']) {
    const response = await handler(new Request(`${url}?code=abcd123&url=https://other.example.test`, { method }));
    assert.equal(response.status, 302);
    assert.equal(response.headers.get('location'), apk);
    assert.equal(response.headers.get('cache-control'), 'no-store');
    assert.equal(await response.text(), '');
  }
});

test('rejects invalid or repeated codes before loading release settings', async () => {
  const handler = createHandler({ readDownload: async () => assert.fail('Unexpected lookup') });
  for (const query of ['code=x', 'code=ABCD123&code=EFGH456', 'code=%C3%9FBC123', 'code=ABCD123%0A']) {
    assert.equal((await handler(new Request(`${url}?${query}`))).status, 400);
  }
  const response = await handler(new Request(`${url}?code=ABCD123`, { method: 'POST' }));
  assert.equal(response.status, 405);
  assert.equal(response.headers.get('allow'), 'GET, HEAD');
});

test('unavailable, unsafe or self-referential settings show the existing code and never redirect', async () => {
  for (const value of [null, 'javascript:alert(1)', 'https://user:pass@example.test/app.apk',
    'https://example.test/a b.apk', `${url}?code=ABCD123`, new Error('offline')]) {
    const handler = createHandler({
      readDownload: async () => {
        if (value instanceof Error) throw value;
        return value;
      },
    });
    const response = await handler(new Request(`${url}?code=abcd123`));
    assert.equal(response.status, 503);
    assert.equal(response.headers.get('location'), null);
    const body = await response.text();
    assert.match(body, /Referral code: ABCD123/);
    assert.match(body, /Enter a referral code/);
    assert.doesNotMatch(body, /javascript:|user:pass|offline/);
    const head = await handler(new Request(`${url}?code=abcd123`, { method: 'HEAD' }));
    assert.equal(head.status, 503);
    assert.equal(await head.text(), '');
  }
});
