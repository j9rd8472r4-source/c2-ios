// A pretend laptop with one plain page, enough to try the app: node test/pretend.mjs
import { createServer } from 'node:http'

const page = `<!doctype html><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover"><title>C2</title>
<style>html,body{height:100%;margin:0}body{box-sizing:border-box;display:flex;flex-direction:column;gap:16px;padding:env(safe-area-inset-top) 20px max(12px,env(safe-area-inset-bottom));font:18px sans-serif;background:light-dark(#F6F8F8,#15191A);color:light-dark(#17201F,#E6EAE8);color-scheme:light dark}main{flex:1;overflow:auto}textarea{font:inherit;height:48px}button{font:inherit;min-height:44px}</style>
<main><h1>Pretend laptop</h1><p id="count"></p><button id="yes">Yes</button><a href="https://example.com">Elsewhere</a></main><textarea aria-label="Message"></textarea>
<script>
const tell = (kind, more) => webkit.messageHandlers.c2.postMessage({ kind, ...more })
const post = (path) => fetch(path, { method: 'POST', headers: { 'x-c2': '1' } })
let lost = false
async function look() {
  try { const r = await fetch('/api/view', { signal: AbortSignal.timeout(2000) }); if (r.status === 401) return tell('unpaired'); count.textContent = 'Pressed ' + (await r.json()).pressed; if (lost) { lost = false; tell('back') } }
  catch { if (!lost) { lost = true; tell('lost') } }
}
yes.onclick = () => post('/api/do').then(look)
look().then(() => tell('ready')); setInterval(look, 1000)
</script>`
let pressed = 0
const server = createServer(async (q, r) => {
  const { pathname } = new URL(q.url, 'http://x')
  const json = (o, s = 200) => { r.writeHead(s, { 'content-type': 'application/json' }); r.end(JSON.stringify(o)) }
  if (pathname === '/away') { json({}); setTimeout(() => { server.close(); server.closeAllConnections(); setTimeout(() => server.listen(8022, '127.0.0.1'), 12_000) }, 200); return }
  if (q.method === 'POST' && q.headers['x-c2'] !== '1') return json({}, 403)
  if (pathname === '/pair') { let b = ''; for await (const c of q) b += c; return JSON.parse(b).code === '123456' ? json({ key: 'key' }) : json({ error: 'That code is old. Show a new one on your laptop.' }, 403) }
  if (!(q.headers.cookie ?? '').split('; ').includes('c2=key')) return json({}, 401)
  if (pathname === '/api/do') { pressed++; return json({ error: null }) }
  if (pathname === '/api/view') return json({ pressed })
  if (pathname !== '/') return json({}, 404)
  r.writeHead(200, { 'content-type': 'text/html' }); r.end(page)
})
server.listen(8022, '127.0.0.1')
