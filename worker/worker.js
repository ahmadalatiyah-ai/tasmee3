// Where readers who agreed («ساهم بتسجيلاتك») send a recital: the sound and what the app marked.
// PUT /v1/<install>/<name>.m4a|.wav|.json keeps a file; DELETE /v1/<install> removes all of one
// install's files. <install> is a random id made on the phone, tied to no name or account, and
// knowing it is the only right to delete.
// Anyone who reads the app can upload, so what one address and the whole bucket may take is bounded:
// LIMIT (wrangler.toml) requests a minute from an address, and nothing once the bucket holds FULL
// (summed by the scheduled run; pull.mjs frees it at 8 GB, and the free room is 10).
// shortcut: no sign-in is asked for; ask for it if junk ever arrives.
const FULL = 9 * 1024 ** 3
const MAX = 25 * 1024 * 1024
const INSTALL = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/
const NAME = /^[0-9_-]{1,40}\.(m4a|wav|json)$/

const digest = async s => new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s))).join()
/** The file is what its name says, by how it begins. */
const real = (b, name) => {
  const t = new TextDecoder('latin1').decode(b)
  return name.endsWith('.m4a') ? t.slice(4, 8) === 'ftyp' : name.endsWith('.wav') ? t.startsWith('RIFF') : t.trimStart().startsWith('{')
}

export default {
  async scheduled(event, env) {
    let sum = 0, cursor
    do {
      const l = await env.BUCKET.list({ cursor })
      for (const o of l.objects) sum += o.size
      cursor = l.truncated ? l.cursor : undefined
    } while (cursor)
    if (sum >= FULL) { console.warn('bucket full', sum); await env.BUCKET.put('full', '') }
    else if (await env.BUCKET.head('full')) await env.BUCKET.delete('full')
  },

  async fetch(req, env) {
    const url = new URL(req.url)
    // (req.cf: Cloudflare's own account of the connection; absent in local.mjs.)
    if (req.cf && (url.protocol !== 'https:' || /^TLSv1(\.1)?$/.test(req.cf.tlsVersion))) return new Response('', { status: 403 })
    const [, v, install, name, more] = url.pathname.split('/')
    const owner = v === 'owner' && !!env.OWNER_KEY && await digest(req.headers.get('authorization') || '') === await digest('Bearer ' + env.OWNER_KEY)
    // (Not the owner: pull.mjs takes the night's files one after another.)
    if (!owner && env.LIMIT && !(await env.LIMIT.limit({ key: req.headers.get('cf-connecting-ip') || '' })).success) return new Response('', { status: 429 })
    // The owner's own door (pull.mjs): what has arrived, and each file. Closed while no key is set.
    if (v === 'owner') {
      if (!owner || !['GET', 'DELETE'].includes(req.method)) {
        console.warn('owner door refused', req.method, req.headers.get('cf-connecting-ip'))
        return new Response('', { status: 404 })
      }
      if (install === 'list') {
        const l = await env.BUCKET.list({ cursor: url.searchParams.get('cursor') || undefined })
        return Response.json({ files: l.objects.map(o => ({ key: o.key, size: o.size, at: +o.uploaded })), next: l.truncated ? l.cursor : null })
      }
      if (install !== 'file') return new Response('', { status: 404 })
      // The owner's tool removes the oldest it already holds when the bucket nears its free room.
      if (req.method === 'DELETE') { await env.BUCKET.delete(url.searchParams.get('key') || ''); return new Response('', { status: 200 }) }
      const o = await env.BUCKET.get(url.searchParams.get('key') || '')
      return o ? new Response(o.body) : new Response('', { status: 404 })
    }
    if (v !== 'v1' || !INSTALL.test(install || '') || more !== undefined) return new Response('', { status: 404 })
    if (req.method === 'PUT' && NAME.test(name || '')) {
      const size = Number(req.headers.get('content-length'))
      if (!(size > 0 && size <= MAX)) return new Response('', { status: 413 })
      if (await env.BUCKET.head('full')) return new Response('', { status: 507 })
      const key = `${install}/${name}`
      await env.BUCKET.put(key, req.body)
      const o = await env.BUCKET.get(key, { range: { offset: 0, length: 16 } })
      if (!o || !real(await new Response(o.body).arrayBuffer(), name)) { await env.BUCKET.delete(key); return new Response('', { status: 415 }) }
      return new Response('', { status: 200 })
    }
    if (req.method === 'DELETE' && name === undefined) {
      for (;;) {
        const l = await env.BUCKET.list({ prefix: install + '/' })
        if (l.objects.length) await env.BUCKET.delete(l.objects.map(o => o.key))
        if (!l.truncated) break
      }
      // What was already taken down to the owner's machine must go too: pull.mjs reads this note.
      await env.BUCKET.put('deleted/' + install, '')
      return new Response('', { status: 200 })
    }
    return new Response('', { status: 404 })
  },
}
