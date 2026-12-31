// The locked copies: PUT /<name>.bak with the upload key adds one, and nothing here replaces,
// reads or deletes. The bucket's own lock (30 days) holds even against this worker.
// GET /status is open and says only whether all is well; a GitHub check asks it each day
// (.github/workflows/backup-check.yml) and GitHub writes to the owner when it is not.
const NAME = /^\d{4}-[0-9TZ.-]{10,30}\.bak$/
const MAX = 90 * 1024 * 1024
const LATE = 36 * 3_600_000

const digest = async s => new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(s))).join()

export default {
  async fetch(req, env) {
    const name = new URL(req.url).pathname.slice(1)
    if (req.method === 'GET' && name === 'status') {
      // (Each asking lists the bucket, which is counted against the free allowance.)
      if (env.LIMIT && !(await env.LIMIT.limit({ key: req.headers.get('cf-connecting-ip') || '' })).success) return new Response('', { status: 429 })
      let last, cursor
      do {
        const l = await env.BUCKET.list({ cursor, include: ['customMetadata'] })
        for (const o of l.objects) if (!last || o.uploaded > last.uploaded) last = o
        cursor = l.truncated ? l.cursor : undefined
      } while (cursor)
      if (!last || Date.now() - last.uploaded > LATE) return new Response('no copy in 36 hours', { status: 503 })
      if (last.customMetadata?.alert === '1') return new Response('much was deleted since the copy before', { status: 503 })
      return new Response('ok')
    }
    const mine = !!env.UPLOAD_KEY && await digest(req.headers.get('authorization') || '') === await digest('Bearer ' + env.UPLOAD_KEY)
    if (!mine || req.method !== 'PUT' || !NAME.test(name)) return new Response('', { status: 404 })
    const size = Number(req.headers.get('content-length'))
    if (!(size > 0 && size <= MAX)) return new Response('', { status: 413 })
    if (await env.BUCKET.head(name)) return new Response('', { status: 409 })
    await env.BUCKET.put(name, req.body, { customMetadata: { alert: req.headers.get('x-alert') === '1' ? '1' : '0' } })
    return new Response('', { status: 201 })
  },
}
