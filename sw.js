// Static assets only. Logs and measurements stay in the local journal.
const current = 'fitness-five-shell-1'
const audioCache = 'fitness-five-audio-v1'
const shell = ['./','index.html','manifest.webmanifest','web/mark.svg','web/icon-180.png','web/icon-192.png',
  'web/icon-512.png','web/app.css','web/app.js','web/core.mjs','web/art.js','web/motion.js','web/content.json',
  'web/motion.json','docs-site/src/components/figure3d.js','ios/Fitness/Earward/feed.json']
const files = new Set(shell.map(p=>new URL(p,self.registration.scope).href))
const clips = new Set(['sounds','after','weight'].map(name=>new URL('ios/Fitness/Earward/'+name+'.m4a',self.registration.scope).href))

self.addEventListener('install',event=>{
  event.waitUntil(caches.open(current).then(cache=>cache.addAll(shell.map(p=>new Request(p,{cache:'reload'})))))
})
self.addEventListener('activate',event=>{
  event.waitUntil((async()=>{
    for (const name of await caches.keys()) {
      if (name.startsWith('fitness-five-shell-') && name !== current) await caches.delete(name)
    }
    await self.clients.claim()
  })())
})
async function recording(request) {
  const cache=await caches.open(audioCache)
  const copy=await cache.match(request.url)
  if (!copy) return fetch(request)
  const range=request.headers.get('Range')
  if (!range) return copy
  // Safari probes the first two bytes before seeking into an offline clip.
  const match=range.match(/^bytes=(\d*)-(\d*)$/)
  const bytes=await copy.arrayBuffer()
  const n=bytes.byteLength
  const start=match?.[1]?Number(match[1]):Math.max(0,n-Number(match?.[2]))
  const end=match?.[1] && match[2]?Math.min(n-1,Number(match[2])):n-1
  if (!match || start>end || start<0 || !Number.isSafeInteger(start)) {
    return new Response(null,{status:416,headers:{'Content-Range':'bytes */'+n}})
  }
  return new Response(bytes.slice(start,end+1),{status:206,headers:{
    'Accept-Ranges':'bytes','Content-Type':'audio/mp4','Content-Length':String(end-start+1),
    'Content-Range':`bytes ${start}-${end}/${n}`}})
}
self.addEventListener('fetch',event=>{
  const request=event.request
  if (request.method!=='GET') return
  const url=new URL(request.url)
  if (url.origin!==self.location.origin) return
  // A navigation such as #pause is the same offline document.
  url.hash=''
  if (clips.has(url.href)) { event.respondWith(recording(request)); return }
  if (request.mode==='navigate') url.search=''
  if (files.has(url.href)) {
    event.respondWith(caches.open(current).then(cache=>cache.match(url.href)).then(res=>res||fetch(request)))
  }
})
