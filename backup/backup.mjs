// The nightly copy of the Firebase database and its accounts, and the way back from it.
//   node backup.mjs                       copy everything, encrypted, to this Mac, the disk and the locked bucket
//   node backup.mjs restore FILE PROJECT  put a copy into another project, then read it back and compare
// Two files beside the owner's home, never in git:
//   ~/.tasmee3-backup-key.json   a service account that can only read (roles: datastore.viewer, firebaseauth.viewer)
//   ~/.tasmee3-backup-secret     what the copies are locked with. Keep it in a password manager too: without it no copy opens
// and, once the bucket exists, ~/.tasmee3-backup-upload { "url", "key" } (worker.js).
// Runs by itself each night (nightly.plist). README.md says how to bring the app back.
import crypto from 'node:crypto'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import zlib from 'node:zlib'
import { execFileSync } from 'node:child_process'
import { fileURLToPath } from 'node:url'

export const LIVE = 'tasmee3-4541c'
const home = f => path.join(os.homedir(), f)
const dir = process.env.BACKUP_DIR || home('tasmee3-backups')
const disk = process.env.BACKUP_DISK || '/Volumes/PortableSSD'
const emulator = process.env.FIRESTORE_EMULATOR
const base = emulator ? `http://${emulator}/v1` : 'https://firestore.googleapis.com/v1'
const KEEP = 30 * 86_400_000
/** The rules let nobody delete these, so one missing is always worth a word. */
const KEPT = new Set(['published', 'drafts', 'history', 'bodies', 'log', 'admins', 'reports'])
const MANY = 10

// ---------- asking Google

const b64 = o => Buffer.from(typeof o === 'string' ? o : JSON.stringify(o)).toString('base64url')
async function tokenFrom(file) {
  if (emulator) return 'owner'
  const k = JSON.parse(fs.readFileSync(file, 'utf8')), now = Math.floor(Date.now() / 1000)
  const body = b64({ alg: 'RS256', typ: 'JWT' }) + '.' + b64({ iss: k.client_email, scope: 'https://www.googleapis.com/auth/cloud-platform', aud: 'https://oauth2.googleapis.com/token', iat: now, exp: now + 3600 })
  const assertion = body + '.' + crypto.sign('RSA-SHA256', Buffer.from(body), k.private_key).toString('base64url')
  const r = await fetch('https://oauth2.googleapis.com/token', { method: 'POST', body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion }) })
  if (!r.ok) throw new Error(`token: ${r.status}`)
  return (await r.json()).access_token
}
async function ask(url, token, body) {
  const r = await fetch(url, { method: body ? 'POST' : 'GET', headers: { authorization: 'Bearer ' + token, 'content-type': 'application/json' }, body: body && JSON.stringify(body) })
  if (!r.ok) throw new Error(`${new URL(url).pathname}: ${r.status}`)
  return r.json()
}

/** Every document, by its path. Any page that fails fails the whole copy: half a copy is none. */
export async function readAll(project, token) {
  const root = `projects/${project}/databases/(default)/documents`, docs = {}
  const walk = async at => {
    const ids = []
    let pageToken
    do {
      const l = await ask(`${base}/${at}:listCollectionIds`, token, { pageSize: 100, pageToken })
      ids.push(...(l.collectionIds ?? [])); pageToken = l.nextPageToken
    } while (pageToken)
    for (const id of ids) {
      let page = ''
      do {
        // showMissing: users/{uid} is no document itself, only what is under it.
        const l = await ask(`${base}/${at}/${encodeURIComponent(id)}?pageSize=300&showMissing=true${page && '&pageToken=' + encodeURIComponent(page)}`, token)
        for (const d of l.documents ?? []) {
          if (d.createTime) docs[d.name.slice(root.length + 1)] = d.fields ?? {}
          // (Only readers' documents hold others: asking under each of the rest would cost a request apiece.)
          if (id === 'users' || !d.createTime) await walk(d.name.split('/').map(encodeURIComponent).join('/').replaceAll('%28', '(').replaceAll('%29', ')'))
        }
        page = l.nextPageToken ?? ''
      } while (page)
    }
  }
  await walk(root)
  return docs
}

async function readAccounts(project, token) {
  if (emulator) return []
  const out = []
  let next = ''
  do {
    const l = await ask(`https://identitytoolkit.googleapis.com/v1/projects/${project}/accounts:batchGet?maxResults=500${next && '&nextPageToken=' + encodeURIComponent(next)}`, token)
    out.push(...(l.users ?? []))
    // (The last page repeats a token with no users.)
    next = l.users?.length ? l.nextPageToken ?? '' : ''
  } while (next)
  return out
}

// ---------- the file: gzip, then AES-256-GCM

export function seal(o, secret) {
  const iv = crypto.randomBytes(12), c = crypto.createCipheriv('aes-256-gcm', crypto.createHash('sha256').update(secret).digest(), iv)
  const body = Buffer.concat([c.update(zlib.gzipSync(JSON.stringify(o))), c.final()])
  return Buffer.concat([iv, c.getAuthTag(), body])
}
export function open(b, secret) {
  const d = crypto.createDecipheriv('aes-256-gcm', crypto.createHash('sha256').update(secret).digest(), b.subarray(0, 12))
  d.setAuthTag(b.subarray(12, 28))
  return JSON.parse(zlib.gunzipSync(Buffer.concat([d.update(b.subarray(28)), d.final()])))
}
const secret = () => {
  const s = (process.env.BACKUP_SECRET || fs.readFileSync(home('.tasmee3-backup-secret'), 'utf8')).trim()
  if (s.length < 32) throw new Error('the secret is too short')
  return s
}

/** The bucket's door takes this much (worker.js). */
export const MAX = 90 * 1024 * 1024
/** Anyone can send a report with a long text in it: if a flood of them makes the copy too big
 *  for the bucket, the bucket's copy goes without those texts, so the rest still gets there. */
export function fit(o, key, max = MAX) {
  const all = seal(o, key)
  if (all.length <= max) return all
  const docs = Object.fromEntries(Object.entries(o.docs).map(([p, d]) => {
    if (!p.startsWith('reports/') || !d.body) return [p, d]
    const { body, ...rest } = d
    return [p, rest]
  }))
  return seal({ ...o, docs }, key)
}

// ---------- what went since the last copy

const group = p => { const s = p.split('/'); return s.filter((_, i) => i % 2 === 0).join('/') }
/** How many went from each collection, and whether that is worth an alert. No reader is named. */
export function gone(before, after) {
  const n = {}
  for (const p of Object.keys(before)) if (!(p in after)) n[group(p)] = (n[group(p)] ?? 0) + 1
  const total = Object.values(n).reduce((a, b) => a + b, 0)
  return { n, alert: total >= MANY || Object.keys(n).some(g => KEPT.has(g)) }
}

const tell = text => {
  console.error(text)
  if (!emulator && process.platform === 'darwin') try { execFileSync('osascript', ['-e', 'on run a', '-e', 'display notification (item 1 of a) with title "تسميع: النسخ الاحتياطي"', '-e', 'end run', text]) } catch {}
}
const copies = d => fs.existsSync(d) ? fs.readdirSync(d).filter(n => /^\d{4}-.*\.bak$/.test(n)).sort() : []

export async function backup(project) {
  const key = secret(), token = await tokenFrom(home('.tasmee3-backup-key.json'))
  const docs = await readAll(project, token), accounts = await readAccounts(project, token)
  fs.mkdirSync(dir, { recursive: true, mode: 0o700 })
  const last = copies(dir).at(-1)
  const went = last ? gone(open(fs.readFileSync(path.join(dir, last)), key).docs, docs) : { n: {}, alert: false }
  const at = new Date().toISOString(), name = at.replaceAll(':', '-') + '.bak', file = path.join(dir, name)
  const sealed = seal({ project, at, docs, accounts }, key)
  fs.writeFileSync(file, sealed, { mode: 0o600 })
  // Read back from the disk before anything older is let go.
  if (Object.keys(open(fs.readFileSync(file), key).docs).length !== Object.keys(docs).length) throw new Error('the copy does not read back')

  const where = ['Mac']
  if (fs.existsSync(disk)) {
    const there = path.join(disk, 'tasmee3-backups')
    fs.mkdirSync(there, { recursive: true })
    fs.copyFileSync(file, path.join(there, name)); where.push('disk')
    prune(there)
  }
  const up = home('.tasmee3-backup-upload')
  if (!emulator && fs.existsSync(up)) {
    const u = JSON.parse(fs.readFileSync(up, 'utf8'))
    const small = fit({ project, at, docs, accounts }, key)
    if (small.length < sealed.length) tell('النسخة أكبر من حد المخزن: رُفعت بلا نصوص البلاغات. راجع البلاغات، قد تكون إغراقًا.')
    const r = await fetch(`${u.url}/${name}`, { method: 'PUT', body: small, headers: { authorization: 'Bearer ' + u.key, 'x-alert': went.alert ? '1' : '0' } })
    if (!r.ok) throw new Error(`upload: ${r.status}`)
    where.push('locked bucket')
  }
  prune(dir)
  const what = Object.entries(went.n).map(([g, n]) => `${g} ${n}`).join(', ')
  if (what) fs.appendFileSync(path.join(dir, 'deletions.log'), `${at}  ${what}\n`)
  if (went.alert) tell(`حُذفت بيانات منذ آخر نسخة: ${what}`)
  console.log(`${at}  documents: ${Object.keys(docs).length}; accounts: ${accounts.length}; gone: ${what || 'none'}; kept on: ${where.join(', ')}`)
  return file
}
/** Older than 30 days goes, but never the last seven copies, whatever their age. */
function prune(d) {
  for (const n of copies(d).slice(0, -7)) if (Date.now() - fs.statSync(path.join(d, n)).mtimeMs > KEEP) fs.rmSync(path.join(d, n))
}

// ---------- the way back

export async function restore(file, project) {
  const b = open(fs.readFileSync(file), secret()), names = Object.keys(b.docs)
  console.log(`${names.length} documents from ${b.at} (${b.project}) into ${project}`)
  if (project === LIVE && process.env.RESTORE_LIVE !== `${LIVE} ${names.length}`)
    throw new Error(`This is the real database: ${names.length} documents would be written over. With the owner's word, set RESTORE_LIVE="${LIVE} ${names.length}"`)
  const token = await tokenFrom(process.env.RESTORE_KEY), root = `projects/${project}/databases/(default)/documents`
  const began = Date.now()
  let writes = [], size = 0
  const send = async () => { if (writes.length) await ask(`${base}/${root}:commit`, token, { writes }); writes = []; size = 0 }
  for (const n of names) {
    const w = { update: { name: `${root}/${n}`, fields: b.docs[n] } }, len = Buffer.byteLength(JSON.stringify(w))
    if (writes.length === 400 || size + len > 5e6) await send()
    writes.push(w); size += len
  }
  await send()
  const back = await readAll(project, token)
  const flat = o => Array.isArray(o) ? o.map(flat) : o && typeof o === 'object' ? Object.fromEntries(Object.keys(o).sort().map(k => [k, flat(o[k])])) : o
  const wrong = names.filter(n => JSON.stringify(flat(back[n])) !== JSON.stringify(flat(b.docs[n])))
  if (wrong.length) throw new Error(`${wrong.length} documents did not come back as they were`)
  console.log(`All ${names.length} read back the same, in ${((Date.now() - began) / 1000).toFixed(1)} s. Sign-in accounts in the copy: ${b.accounts.length} (not restored here: README.md)`)
}

if (process.argv[1] && fs.realpathSync(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [what, file, project] = process.argv.slice(2)
  try {
    if (what === 'restore' && file && project) await restore(file, project)
    else if (!what) await backup(process.env.BACKUP_PROJECT || LIVE)
    else throw new Error('node backup.mjs  |  node backup.mjs restore FILE PROJECT')
  } catch (e) { if (what) console.error(e.message); else tell(`فشل النسخ الاحتياطي: ${e.message}`); process.exit(1) }
}
