// node test.mjs, with the Firestore emulator on 127.0.0.1:8180: copies, wipes, brings back, compares.
import assert from 'node:assert'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'

const E = '127.0.0.1:8180', tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'bak-'))
Object.assign(process.env, { FIRESTORE_EMULATOR: E, BACKUP_DIR: path.join(tmp, 'mac'), BACKUP_DISK: path.join(tmp, 'none'), BACKUP_SECRET: 'x'.repeat(40) })
const { backup, restore, gone, readAll, LIVE, fit, open } = await import('./backup.mjs')
const w = (await import('./worker.js')).default
const url = (p, d) => `http://${E}/v1/projects/${p}/databases/(default)/documents/${d}`
const auth = { authorization: 'Bearer owner', 'content-type': 'application/json' }
const put = async (p, d, fields) => assert((await fetch(url(p, d), { method: 'PATCH', headers: auth, body: JSON.stringify({ fields }) })).ok)
const wipe = p => fetch(`http://${E}/emulator/v1/projects/${p}/databases/(default)/documents`, { method: 'DELETE' })

const A = 'demo-bak-a', B = 'demo-bak-b'
await wipe(A); await wipe(B)
for (let i = 0; i < 650; i++) await put(A, `reports/r${i}`, { note: { stringValue: 'بلاغ ' + i }, at: { integerValue: String(i) }, done: { booleanValue: i % 2 === 0 } })
for (let i = 0; i < 12; i++) { await put(A, `users/u${i}/data/progress`, { json: { stringValue: '{"p":{}}' } }); await put(A, `accounts/u${i}`, { email: { stringValue: `u${i}@x.com` } }) }
await put(A, 'helpers/h@x.com', { at: { integerValue: '1' }, can: { arrayValue: { values: [{ stringValue: 'texts' }] } } })
await put(A, 'bodies/big', { text: { stringValue: 'ن'.repeat(400_000) } })
await put(A, 'published/current', { json: { stringValue: '{"v":1}' } })

const file = await backup(A)
assert(!fs.readFileSync(file).includes('u1@x.com'), 'sealed')
await restore(file, B)
assert.equal(Object.keys(await readAll(B, 'owner')).length, 650 + 24 + 3)
await assert.rejects(restore(file, LIVE), /real database/)
process.env.BACKUP_SECRET = 'y'.repeat(40)
await assert.rejects(restore(file, B))
process.env.BACKUP_SECRET = 'x'.repeat(40)

// A total wipe is noticed, and the copy from before it is still there to bring back.
await wipe(A)
await backup(A)
assert.match(fs.readFileSync(path.join(tmp, 'mac', 'deletions.log'), 'utf8'), /reports 650/)
await restore(file, A)
assert.deepEqual(gone({ 'accounts/a': 1, 'users/a/data/texts': 1 }, {}), { n: { accounts: 1, 'users/data': 1 }, alert: false })
assert.equal(gone({ 'published/current': 1 }, {}).alert, true)

// A flood of long reports leaves the bucket's copy without their texts, not without the rest.
const junk = { docs: { 'reports/a': { body: { stringValue: Array.from({ length: 5000 }, Math.random).join() }, note: { stringValue: 'n' } }, 'published/current': { json: { stringValue: '1' } } } }
assert.deepEqual(open(fit(junk, 'k'), 'k'), junk)
assert.deepEqual(open(fit(junk, 'k', 1000), 'k').docs, { 'reports/a': { note: { stringValue: 'n' } }, 'published/current': junk.docs['published/current'] })

// The locked bucket's door.
const held = new Map()
const env = { UPLOAD_KEY: 'k', BUCKET: { head: async k => held.get(k) ?? null, put: async (k, b, o) => held.set(k, { key: k, uploaded: new Date(), ...o }), list: async () => ({ objects: [...held.values()], truncated: false }) } }
const go = async (m, p, h = {}) => (await w.fetch(new Request('http://x/' + p, { method: m, headers: h, ...(m === 'PUT' ? { body: 'abc' } : {}) }), env)).status
const k = { authorization: 'Bearer k', 'content-length': '3' }, n = '2026-12-27T00-30-00.000Z.bak'
assert.equal(await go('GET', 'status'), 503)
assert.equal(await go('PUT', n, { 'content-length': '3' }), 404)
assert.equal(await go('PUT', n, k), 201)
assert.equal(await go('PUT', n, k), 409)
assert.equal(await go('DELETE', n, k), 404)
assert.equal(await go('GET', n, k), 404)
assert.equal(await go('GET', 'status'), 200)
await go('PUT', '2026-12-28T00-30-00.000Z.bak', { ...k, 'x-alert': '1' })
held.get(n).uploaded = new Date(0)
assert.equal(await go('GET', 'status'), 503)
fs.rmSync(tmp, { recursive: true })
console.log('ok')
