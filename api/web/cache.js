const db = new Promise((resolve, reject) => {
  const req = indexedDB.open('remote-web', 1)
  req.onupgradeneeded = () => req.result.createObjectStore('session')
  req.onsuccess = () => resolve(req.result)
  req.onerror = () => reject(req.error)
})
async function access(method, ...args) {
  const store = (await db).transaction('session', 'readwrite').objectStore('session')
  return new Promise((ok, fail) => {
    const req = store[method](...args)
    req.onsuccess = () => ok(req.result)
    req.onerror = () => fail(req.error)
  })
}
export const load = () => access('get', 'state').catch(() => null)
export const save = (value) => access('put', value, 'state')
export const draft = (value) => access('put', value, 'draft')
export const readDraft = () => access('get', 'draft').catch(() => '')
const bucket = 'remote-media-v1'
export const clean = () => caches.delete(bucket)
export async function forget() {
  await Promise.all([access('clear'), clean()])
}
const key = (id) => new URL('private/' + encodeURIComponent(id), document.baseURI).href
export async function read(id) {
  const res = await (await caches.open(bucket)).match(key(id))
  return res?.blob()
}
export async function trim(mb, extra = 0) {
  const store = await caches.open(bucket)
  const files = await store.keys()
  let size = extra
  for (const file of files.reverse()) {
    const res = await store.match(file)
    if (!res) continue
    const n = Number(res.headers.get('X-Size'))
    if (size + n > mb * 1048576) await store.delete(file)
    else size += n
  }
}
export async function put(id, blob, mb) {
  if (!mb || blob.size > mb * 1048576) return
  await trim(mb, blob.size)
  await (
    await caches.open(bucket)
  ).put(key(id), new Response(blob, { headers: { 'X-Size': String(blob.size) } }))
}
