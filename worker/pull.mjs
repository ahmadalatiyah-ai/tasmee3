// The owner's tool: brings every recording that has arrived down to this Mac, then removes it
// from the bucket (so the bucket stays inside its free room and nothing comes down twice).
// `node pull.mjs` → ~/tasmee3-recordings/<install>/<name>.m4a|.wav|.json
// A reader who pressed «احذف ما ساهمتُ به» leaves a note `deleted/<install>`: their folder here
// is removed too. The key is in ~/.tasmee3-recordings-key (never in git).
// Runs by itself each night (see nightly.plist); the copy that runs is in
// ~/Library/Application Support/tasmee3/, so copy this file there after changing it.
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'

const base = process.env.REC_BASE || 'https://tasmee3-recordings.ahmadalatiyah.workers.dev'
const key = fs.readFileSync(path.join(os.homedir(), '.tasmee3-recordings-key'), 'utf8').trim()
const dir = process.env.REC_DIR || path.join(os.homedir(), 'tasmee3-recordings')
const ask = async (p, method = 'GET') => {
  const r = await fetch(base + '/owner' + p, { method, headers: { authorization: 'Bearer ' + key } })
  if (!r.ok) throw new Error(`${method} ${p}: ${r.status}`)
  return r
}
const file = k => '/file?key=' + encodeURIComponent(k)

const all = []
let cursor = ''
do {
  const l = await (await ask('/list' + (cursor ? '?cursor=' + encodeURIComponent(cursor) : ''))).json()
  all.push(...l.files)
  cursor = l.next
} while (cursor)

// Delete requests first: what the reader sends after one is theirs to give again.
let forgot = 0
for (const f of all) {
  const m = /^deleted\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})$/.exec(f.key)
  if (!m) continue
  const d = path.join(dir, m[1])
  if (fs.existsSync(d)) { fs.rmSync(d, { recursive: true }); forgot++ }
  await ask(file(f.key), 'DELETE')
}

let fresh = 0, bytes = 0
for (const f of all) {
  // Names come from the worker's own checks (uuid/digits.ext); anything else is no path of ours.
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\/[0-9_-]{1,40}\.(m4a|wav|json)$/.test(f.key)) continue
  const to = path.join(dir, f.key)
  fs.mkdirSync(path.dirname(to), { recursive: true })
  fs.writeFileSync(to, Buffer.from(await (await ask(file(f.key))).arrayBuffer()))
  // Only what is whole on this disk leaves the bucket.
  if (fs.statSync(to).size !== f.size) throw new Error(`${f.key}: came down short, left in the bucket`)
  await ask(file(f.key), 'DELETE')
  fresh++; bytes += f.size
}
const kept = fs.existsSync(dir) ? fs.readdirSync(dir).filter(n => n.length === 36).length : 0
console.log(`${new Date().toISOString()}  ${fresh} new files (${(bytes / 1048576).toFixed(1)} MB), ${forgot} readers' folders removed on their request; ${kept} phones in ${dir}`)
