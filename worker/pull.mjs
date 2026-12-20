// The owner's tool: keeps three copies of what readers gave.
//   1. the bucket itself, until it holds LIMIT (8 GB of its 10 free): then the oldest files that
//      are already on this Mac leave it;
//   2. this Mac: ~/tasmee3-recordings/<install>/<name>.m4a|.wav|.json, each file brought once;
//   3. the external disk, whenever it is plugged in: the same folder on it.
// A reader who pressed «احذف ما ساهمتُ به» is gone from the bucket at once and leaves a note
// `deleted/<install>` there: their folder is removed here, and on the disk when it is next in.
// The key is in ~/.tasmee3-recordings-key (never in git). Runs by itself each night (see
// nightly.plist); the copy that runs is in ~/Library/Application Support/tasmee3/, so copy this
// file there after changing it.
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'

const base = process.env.REC_BASE || 'https://tasmee3-recordings.ahmadalatiyah.workers.dev'
const key = fs.readFileSync(path.join(os.homedir(), '.tasmee3-recordings-key'), 'utf8').trim()
const dir = process.env.REC_DIR || path.join(os.homedir(), 'tasmee3-recordings')
const disk = process.env.REC_DISK || '/Volumes/PortableSSD'
const limit = Number(process.env.REC_LIMIT || 8 * 1024 ** 3)
const INSTALL = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/
const NAME = /^[0-9_-]{1,40}\.(m4a|wav|json)$/
// Readers whose folder still has to leave the disk, which was not plugged in when they asked.
const owed = path.join(dir, '.forget')

const ask = async (p, method = 'GET') => {
  const r = await fetch(base + '/owner' + p, { method, headers: { authorization: 'Bearer ' + key } })
  if (!r.ok) throw new Error(`${method} ${p}: ${r.status}`)
  return r
}
const file = k => '/file?key=' + encodeURIComponent(k)
const whole = (p, size) => fs.existsSync(p) && fs.statSync(p).size === size

const all = []
let cursor = ''
do {
  const l = await (await ask('/list' + (cursor ? '?cursor=' + encodeURIComponent(cursor) : ''))).json()
  all.push(...l.files)
  cursor = l.next
} while (cursor)
fs.mkdirSync(dir, { recursive: true })

// Delete requests first: what the reader sends after one is theirs to give again.
let forgot = 0
for (const f of all) {
  const [d, install, more] = f.key.split('/')
  if (d !== 'deleted' || !INSTALL.test(install || '') || more !== undefined) continue
  fs.rmSync(path.join(dir, install), { recursive: true, force: true })
  fs.appendFileSync(owed, install + '\n')
  await ask(file(f.key), 'DELETE')
  forgot++
}

// Names come from the worker's own checks; anything else is no path of ours.
const recs = all.filter(f => { const [i, n, more] = f.key.split('/'); return INSTALL.test(i) && NAME.test(n || '') && more === undefined })
let fresh = 0
for (const f of recs) {
  const to = path.join(dir, f.key)
  if (whole(to, f.size)) continue
  fs.mkdirSync(path.dirname(to), { recursive: true })
  fs.writeFileSync(to, Buffer.from(await (await ask(file(f.key))).arrayBuffer()))
  fresh++
}

// Room in the bucket: the oldest go first, and only what is whole on this Mac.
let held = recs.reduce((n, f) => n + f.size, 0), freed = 0
for (const f of [...recs].sort((a, b) => a.at - b.at)) {
  if (held <= limit) break
  if (!whole(path.join(dir, f.key), f.size)) continue
  await ask(file(f.key), 'DELETE')
  held -= f.size; freed++
}

// The disk, when it is in: first what readers asked to be gone, then whatever it lacks.
const folders = () => fs.readdirSync(dir).filter(n => INSTALL.test(n))
let copied = 0, onDisk = 'not plugged in'
if (fs.existsSync(disk)) {
  const there = path.join(disk, 'tasmee3-recordings')
  fs.mkdirSync(there, { recursive: true })
  if (fs.existsSync(owed)) {
    for (const i of fs.readFileSync(owed, 'utf8').split('\n')) if (INSTALL.test(i)) fs.rmSync(path.join(there, i), { recursive: true, force: true })
    fs.rmSync(owed)
  }
  for (const i of folders()) for (const n of fs.readdirSync(path.join(dir, i))) {
    const from = path.join(dir, i, n), to = path.join(there, i, n)
    if (!NAME.test(n) || whole(to, fs.statSync(from).size)) continue
    fs.mkdirSync(path.dirname(to), { recursive: true })
    fs.copyFileSync(from, to)
    copied++
  }
  onDisk = `${copied} copied`
}
console.log(`${new Date().toISOString()}  new: ${fresh}; phones on this Mac: ${folders().length}; bucket: ${(held / 1048576).toFixed(1)} MB (${freed} old files freed); readers' delete requests: ${forgot}; disk: ${onDisk}`)
