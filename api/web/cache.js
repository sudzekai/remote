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
clean().catch(()=>{})
