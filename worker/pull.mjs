// The owner's tool: brings every recording that has arrived down to this Mac, once each.
// `node worker/pull.mjs` → ~/tasmee3-recordings/<install>/<name>.m4a|.wav|.json
// The key is in ~/.tasmee3-recordings-key (made when the worker was set up; never in git).
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'

const base = 'https://tasmee3-recordings.ahmadalatiyah.workers.dev/owner'
const key = fs.readFileSync(path.join(os.homedir(), '.tasmee3-recordings-key'), 'utf8').trim()
const dir = path.join(os.homedir(), 'tasmee3-recordings')
const ask = async p => {
  const r = await fetch(base + p, { headers: { authorization: 'Bearer ' + key } })
  if (!r.ok) throw new Error(`${p}: ${r.status}`)
  return r
}

let cursor = '', all = 0, fresh = 0, bytes = 0
const installs = new Set()
do {
  const l = await (await ask('/list' + (cursor ? '?cursor=' + encodeURIComponent(cursor) : ''))).json()
  for (const f of l.files) {
    // Names come from the worker's own checks (uuid/digits.ext); refuse anything else as a path.
    if (!/^[0-9a-f-]{36}\/[0-9_-]{1,40}\.(m4a|wav|json)$/.test(f.key)) continue
    all++; bytes += f.size; installs.add(f.key.slice(0, 36))
    const to = path.join(dir, f.key)
    if (fs.existsSync(to) && fs.statSync(to).size === f.size) continue
    fs.mkdirSync(path.dirname(to), { recursive: true })
    fs.writeFileSync(to, Buffer.from(await (await ask('/file?key=' + encodeURIComponent(f.key))).arrayBuffer()))
    fresh++
  }
  cursor = l.next
} while (cursor)
console.log(`${all} files from ${installs.size} phones, ${(bytes / 1048576).toFixed(1)} MB in all; ${fresh} new → ${dir}`)
