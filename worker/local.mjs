// The worker on this machine with a folder for a bucket: `node local.mjs [port]` to try the apps
// against it, `node local.mjs test` for its own checks.
import w from './worker.js'
import http from 'node:http'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import assert from 'node:assert'

const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'tasmee3-rec-'))
const file = k => path.join(dir, encodeURIComponent(k))
const env = { BUCKET: {
  async put(k, body) { fs.writeFileSync(file(k), Buffer.from(await new Response(body).arrayBuffer())) },
  async list({ prefix = '' }) {
    return { truncated: false, objects: fs.readdirSync(dir).map(decodeURIComponent).filter(k => k.startsWith(prefix)).map(key => ({ key, size: fs.statSync(file(key)).size, uploaded: fs.statSync(file(key)).mtime })) }
  },
  async delete(keys) { [].concat(keys).forEach(k => fs.rmSync(file(k), { force: true })) },
  async head(k) { return fs.existsSync(file(k)) ? {} : null },
  async get(k) { return fs.existsSync(file(k)) && k ? { body: fs.readFileSync(file(k)) } : null },
} }

if (process.argv[2] === 'test') {
  const a = '11111111-2222-3333-4444-555555555555', b = a.replace(/1/g, '9')
  const ask = (m, p, body) => w.fetch(new Request('http://x' + p, { method: m, body, headers: body ? { 'content-length': String(body.length) } : {} }), env)
  assert.equal((await ask('PUT', `/v1/${a}/2026-12-20_10-00-00.m4a`, '\0\0\0 ftypM4A ')).status, 200)
  assert.equal((await ask('PUT', `/v1/${a}/2026-12-20_10-00-00.json`, '{}')).status, 200)
  assert.equal((await ask('PUT', `/v1/${b}/1.wav`, 'RIFF other')).status, 200)
  // Not what the name says: not kept.
  assert.equal((await ask('PUT', `/v1/${a}/2.m4a`, '<html>')).status, 415)
  assert.equal((await ask('PUT', `/v1/${a}/2.wav`, 'MZ...')).status, 415)
  assert.equal((await ask('PUT', `/v1/${a}/2.json`, '[1]')).status, 415)
  assert.equal((await ask('PUT', `/v1/${a}/x.exe`, 'no')).status, 404)
  assert.equal((await ask('PUT', `/v1/not-an-id/1.m4a`, 'no')).status, 404)
  assert.equal((await ask('PUT', `/v1/${a}/1.m4a/more`, 'no')).status, 404)
  assert.equal((await ask('PUT', `/v1/${a}/1.m4a`)).status, 413)
  assert.equal((await w.fetch(new Request(`http://x/v1/${a}/1.m4a`, { method: 'PUT', body: 'x', headers: { 'content-length': String(26 * 1024 * 1024) } }), env)).status, 413)
  assert.equal((await ask('GET', `/v1/${a}/2026-12-20_10-00-00.m4a`)).status, 404)
  assert.equal(fs.readdirSync(dir).length, 3)
  assert.equal((await ask('DELETE', `/v1/${a}`)).status, 200)
  assert.deepEqual(fs.readdirSync(dir).map(decodeURIComponent).sort(), [`${b}/1.wav`, `deleted/${a}`].sort())
  const own = (p, key) => w.fetch(new Request('http://x' + p, { headers: key ? { authorization: 'Bearer ' + key } : {} }), { ...env, OWNER_KEY: 'k' })
  assert.equal((await own('/owner/list')).status, 404)
  assert.equal((await own('/owner/list', 'wrong')).status, 404)
  assert.equal((await w.fetch(new Request('http://x/owner/list', { headers: { authorization: 'Bearer undefined' } }), env)).status, 404)
  assert.deepEqual((await (await own('/owner/list', 'k')).json()).files.map(f => f.key).sort(), [`${b}/1.wav`, `deleted/${a}`].sort())
  assert.equal(await (await own('/owner/file?key=' + encodeURIComponent(`${b}/1.wav`), 'k')).text(), 'RIFF other')
  assert.equal((await own('/owner/file?key=nothing', 'k')).status, 404)
  const gone = (p, key) => w.fetch(new Request('http://x' + p, { method: 'DELETE', headers: { authorization: 'Bearer ' + key } }), { ...env, OWNER_KEY: 'k' })
  assert.equal((await gone('/owner/file?key=' + encodeURIComponent(`${b}/1.wav`), 'wrong')).status, 404)
  assert.equal(fs.readdirSync(dir).length, 2)
  assert.equal((await gone('/owner/file?key=' + encodeURIComponent(`${b}/1.wav`), 'k')).status, 200)
  assert.deepEqual(fs.readdirSync(dir).map(decodeURIComponent), [`deleted/${a}`])
  // Plain HTTP and old TLS, an address that asks too often, and a full bucket.
  const from = (cf, e = env, u = `https://x/v1/${a}/3.json`) => { const r = new Request(u, { method: 'PUT', body: '{}', headers: { 'content-length': '2' } }); Object.defineProperty(r, 'cf', { value: cf }); return w.fetch(r, e) }
  assert.equal((await from({ tlsVersion: 'TLSv1.3' })).status, 200)
  assert.equal((await from({ tlsVersion: 'TLSv1.1' })).status, 403)
  assert.equal((await from({ tlsVersion: 'TLSv1' })).status, 403)
  assert.equal((await from({ tlsVersion: '' }, env, `http://x/v1/${a}/3.json`)).status, 403)
  let left = 2
  const few = { ...env, LIMIT: { limit: async () => ({ success: left-- > 0 }) } }
  assert.deepEqual([(await from({}, few)).status, (await from({}, few)).status, (await from({}, few)).status], [200, 200, 429])
  // The owner is never kept waiting; a wrong key is.
  const none = { ...env, OWNER_KEY: 'k', LIMIT: { limit: async () => ({ success: false }) } }
  const list = key => w.fetch(new Request('http://x/owner/list', { headers: { authorization: 'Bearer ' + key } }), none)
  assert.deepEqual([(await list('k')).status, (await list('no')).status], [200, 429])
  const big = { ...env, BUCKET: { ...env.BUCKET, list: async () => ({ truncated: false, objects: [{ size: 9 * 1024 ** 3 }] }) } }
  await w.scheduled({}, big)
  assert.equal((await from({})).status, 507)
  await w.scheduled({}, env)
  assert.equal((await from({})).status, 200)
  console.log('ok')
} else {
  http.createServer(async (q, s) => {
    const chunks = []
    for await (const c of q) chunks.push(c)
    const r = await w.fetch(new Request('http://x' + q.url, { method: q.method, headers: q.headers, body: chunks.length ? Buffer.concat(chunks) : undefined }), { ...env, OWNER_KEY: process.env.OWNER_KEY })
    console.log(q.method, q.url, r.status)
    s.writeHead(r.status).end(Buffer.from(await r.arrayBuffer()))
  }).listen(Number(process.argv[2] || 8787), () => console.log(dir))
}
