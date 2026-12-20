// Where readers who agreed («ساهم بتسجيلاتك») send a recital: the sound and what the app marked.
// PUT /v1/<install>/<name>.m4a|.wav|.json keeps a file; DELETE /v1/<install> removes all of one
// install's files. <install> is a random id made on the phone, tied to no name or account, and
// knowing it is the only right to delete.
// shortcut: anyone who reads the app can upload, bounded only by MAX per file; add a per-install
// cap or the reader's sign-in if junk ever arrives.
const MAX = 25 * 1024 * 1024
const INSTALL = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/
const NAME = /^[0-9_-]{1,40}\.(m4a|wav|json)$/

export default {
  async fetch(req, env) {
    const url = new URL(req.url)
    const [, v, install, name, more] = url.pathname.split('/')
    // The owner's own door (pull.mjs): what has arrived, and each file. Closed while no key is set.
    if (v === 'owner') {
      if (!env.OWNER_KEY || !['GET', 'DELETE'].includes(req.method) || req.headers.get('authorization') !== 'Bearer ' + env.OWNER_KEY) return new Response('', { status: 404 })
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
      await env.BUCKET.put(`${install}/${name}`, req.body)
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
