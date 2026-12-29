import * as cache from './cache.js'
import { voice } from './voice.js'
const $ = (id) => document.getElementById(id)
function el(tag, cls, text) {
  const node = document.createElement(tag)
  node.className = cls || ''
  if (text != null) node.textContent = text
  return node
}
const feed = $('feed'),
  draft = $('draft'),
  form = $('auth'),
  status = $('status')
let state = null,
  ws,
  online = false,
  register = false,
  reply,
  upload,
  download,
  retry,
  saveTimer,
  infoTimer,
  installPrompt,
  closing = false
let typing = {},
  lastType = 0
const md = window.markdownit({ breaks: true, linkify: true, html: false }).disable(['image'])
md.validateLink = (url) => /^https?:\/\//i.test(url)
md.renderer.rules.link_open = (tokens, i, options, env, renderer) => {
  tokens[i].attrSet('target', '_blank')
  tokens[i].attrSet('rel', 'noopener noreferrer')
  return renderer.renderToken(tokens, i, options)
}
for (let i = 0; i < 53; i++) {
  const bar = el('b')
  bar.style.height =
    2 + Math.abs(Math.sin(i * 0.8) * Math.sin(i * 0.26) * 32) + Math.abs(Math.sin(i * 1.4) * 7) + '%'
  $('wave').append(bar)
}
if ('serviceWorker' in navigator) navigator.serviceWorker.register('./sw.js').catch(() => {})
window.addEventListener('beforeinstallprompt', (e) => {
  e.preventDefault()
  installPrompt = e
  document.querySelectorAll('.install').forEach((b) => (b.hidden = false))
})
for (const b of document.querySelectorAll('.install'))
  b.onclick = async () => {
    if (!installPrompt) return
    await installPrompt.prompt()
    installPrompt = null
    document.querySelectorAll('.install').forEach((x) => (x.hidden = true))
  }
function info(msg) {
  clearTimeout(infoTimer)
  const node = $('info')
  node.textContent = msg
  node.hidden = false
  if ($('settings').open) $('settings').prepend(node)
  else document.body.append(node)
  infoTimer = setTimeout(() => (node.hidden = true), 4000)
}
function save() {
  clearTimeout(saveTimer)
  saveTimer = setTimeout(() => {
    if (state) cache.save(state).catch(() => info('Не удалось сохранить историю на устройстве'))
  }, 200)
}
function send(op, data = {}) {
  if (ws?.readyState !== 1 || !online) return false
  ws.send(JSON.stringify({ op, ...data }))
  return true
}
const audio = voice(send, info)
function connected(value) {
  online = value
  status.hidden = value
  status.textContent = navigator.onLine
    ? 'Связь прервана · Подключиться снова'
    : 'Нет сети · Сохранённая копия'
  for (const id of ['join', 'call', 'attach', 'send', 'rename', 'nickname', 'avatar'])
    $(id).disabled = !value
  $('credentials').querySelector('button').disabled = !value
}
function panel(id) {
  $('shade').hidden = !id
  for (const x of ['left', 'right']) $(x).classList.toggle('open', x === id)
}
$('menu').onclick = () => panel('left')
$('members').onclick = () => panel('right')
for (const x of document.querySelectorAll('.close,#shade')) x.onclick = () => panel()
for (const x of document.querySelectorAll('.dismiss')) x.onclick = () => x.closest('dialog').close()
$('find').onclick = () => {
  $('search').hidden = !$('search').hidden
  if (!$('search').hidden) $('search').focus()
  else {
    $('search').value = ''
    history()
  }
}
$('search').oninput = () => history()
$('switch').onclick = () => {
  register = !register
  form.querySelector('h1').textContent = register ? 'Регистрация' : 'Вход в Remote'
  form.querySelector('p').textContent = register
    ? 'Создайте аккаунт на своём сервере'
    : 'Используйте аккаунт своего сервера'
  form.querySelectorAll('.registration').forEach((e) => (e.hidden = !register))
  form.elements.name.required = register
  form.elements.password.autocomplete = register ? 'new-password' : 'current-password'
  $('submit').textContent = register ? 'Создать аккаунт' : 'Войти'
  $('switch').textContent = register ? 'Уже есть аккаунт' : 'Создать аккаунт'
  $('error').textContent = ''
}
const sessions = new BroadcastChannel('remote-account')
sessions.onmessage = () => {
  closing = true
  disconnect()
  state = null
  draft.value = ''
  feed.replaceChildren()
  if ($('settings').open) $('settings').close()
  if ($('viewer').open) $('viewer').close()
  $('room').hidden = true
  $('gate').hidden = false
  $('error').textContent = 'Аккаунт изменён в другой вкладке. Обновите страницу для входа.'
  $('submit').disabled = true
}
function disconnect() {
  clearTimeout(retry)
  clearTimeout(saveTimer)
  audio.leave()
  if (ws) {
    ws.onclose = ws.onmessage = null
    ws.close()
    ws = null
  }
  online = false
}
async function logout(expired = false) {
  closing = true
  disconnect()
  state = null
  form.reset()
  draft.value = ''
  delete localStorage.device
  if (!expired) {
    localStorage.signedOut = '1'
    try {
      const r = await fetch('session', { method: 'DELETE' })
      if (r.ok) delete localStorage.signedOut
    } catch {}
  }
  await cache.forget().catch(() => {})
  sessions.postMessage('logout')
  location.reload()
}
$('logout').onclick = () => logout()
form.onsubmit = async (e) => {
  e.preventDefault()
  $('error').textContent = ''
  $('submit').disabled = true
  const fields = Object.fromEntries(new FormData(form))
  try {
    const r = await fetch('session', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ ...fields, op: register ? 'register' : 'login' }),
    })
    if (!r.ok) {
      $('error').textContent = (await r.text()).slice(0, 200)
      return
    }
    delete localStorage.signedOut
    form.reset()
    await cache.forget().catch(() => {})
    draft.value = ''
    sessions.postMessage('switch')
    connect()
  } catch {
    $('error').textContent = 'Нет связи с сервером'
  } finally {
    $('submit').disabled = false
  }
}
function fillAvatar(node, name, data) {
  node.textContent = Array.from(name || '?')[0].toUpperCase()
  if (!data) return
  const image = el('img')
  image.alt = ''
  image.src = 'data:image/jpeg;base64,' + data
  node.append(image)
}
function renderServer() {
  $('server').textContent = state.name
  $('server').title = state.name
  $('menu').setAttribute('aria-label', 'Меню сервера «' + state.name + '»')
  for (const icon of document.querySelectorAll('.serverIcon')) {
    fillAvatar(icon, state.name, state.icon)
  }
  const banner = $('serverBanner')
  banner.hidden = !state.banner
  if (state.banner) banner.src = 'data:image/jpeg;base64,' + state.banner
  else banner.removeAttribute('src')
}
function display() {
  $('gate').hidden = true
  $('room').hidden = false
  renderServer()
  members()
  history()
}
function connect() {
  if (closing) return
  disconnect()
  ws = new WebSocket('wss://' + location.host + '/web/socket')
  let welcomed = false
  ws.onmessage = (e) => {
    const m = JSON.parse(e.data)
    if (m.op === 'welcome') {
      welcomed = true
      connected(true)
      state = {
        me: m.id,
        serverId: m.serverId,
        name: m.name,
        history: m.history || [],
        list: [],
        away: [],
        avatars: {},
      }
      display()
      save()
    } else if (welcomed) event(m)
  }
  ws.onclose = (ev) => {
    ws = null
    audio.leave()
    upload = download = null
    $('transfer').textContent = ''
    if (!state) {
      $('error').textContent = 'Не удалось открыть сессию'
      return
    }
    connected(false)
    members()
    if (ev.code !== 4001) retry = setTimeout(resume, 3500)
    else {
      status.textContent = 'Аккаунт открыт на другом устройстве · Вернуться'
    }
  }
}
async function resume() {
  if (closing || online || ws) return
  clearTimeout(retry)
  try {
    if (localStorage.signedOut) {
      await fetch('session', { method: 'DELETE' })
      return
    }
    const r = await fetch('session', { method: 'PUT' })
    if (r.ok) {
      connect()
      return
    }
    if (r.status === 401) {
      if (state) await logout(true)
      return
    }
  } catch {}
  if (state) {
    connected(false)
    retry = setTimeout(resume, 5000)
  }
}
status.onclick = () => resume()
window.addEventListener('online', () => resume())
window.addEventListener('offline', () => {
  if (state) {
    disconnect()
    connected(false)
    members()
  }
})
window.addEventListener('pagehide', () => {
  if (state && !closing) {
    cache.save(state)
    disconnect()
  }
})
window.addEventListener('pageshow', (e) => {
  if (e.persisted) resume()
})
setInterval(() => send('ping'), 18000)
const colors = [
  '#b69aff',
  '#91b7ff',
  '#61d8e7',
  '#5bdfb8',
  '#a0d96b',
  '#f3d16f',
  '#ffab75',
  '#ff8998',
  '#f59dda',
  '#c2cbe1',
]
colors.forEach((v, i) => {
  const b = el('button')
  b.style.background = v
  b.title = 'Цвет ' + (i + 1)
  b.onclick = () => send('color', { color: i + 1 })
  $('palette').append(b)
})
function person(id) {
  return state.list.concat(state.away).find((p) => p.id === id)
}
function color(p) {
  return colors[(p?.colorIndex || 1) - 1] || colors[0]
}
function avatar(p, active = false) {
  const a = el('div', 'avatar' + (active ? ' online' : ''))
  a.style.color = color(p)
  const src = Object.hasOwn(state.avatars, p.id) && state.avatars[p.id]
  fillAvatar(a, p.name, src)
  return a
}
function row(p, active, voice = false) {
  const r = el('div', 'person' + (active ? '' : ' off'))
  const name = el('span', '', p.name + (p.creator ? ' ♛' : ''))
  if (voice)
    name.append(
      el(
        'small',
        '',
        p.deaf
          ? 'Звук выключен'
          : p.mute
            ? 'Микрофон выключен'
            : p.camera
              ? 'Камера включена'
              : 'В голосовом',
      ),
    )
  r.append(avatar(p, active), name)
  return r
}
function members() {
  const here = online ? state.list : [],
    away = online ? state.away : state.list.concat(state.away)
  const calls = here.filter((p) => p.voice)
  $('users').replaceChildren()
  for (const [list, title] of [
    [here, 'В сети'],
    [away, online ? 'Не в сети' : 'Участники'],
  ]) {
    if (list.length)
      $('users').append(
        el('h3', '', title + ' · ' + list.length),
        ...list.map((p) => row(p, list === here)),
      )
  }
  $('speakers').replaceChildren(...calls.map((p) => row(p, true, true)))
  if (!calls.length) $('speakers').append(el('div', 'muted', 'Здесь пока никого нет'))
  const self = person(state.me) || { name: state.me, id: state.me }
  Array.from($('palette').children).forEach((b, i) => {
    b.disabled = !online
    b.setAttribute('aria-pressed', String((self.colorIndex || 1) === i + 1))
  })
  $('self').replaceChildren(avatar(self, online), el('span', '', self.name), el('i', '', '\uf3e2'))
}
function quote(m) {
  const b = el('button', 'quote', m.name + ' · ' + (m.text || m.filename || '').slice(0, 68))
  b.onclick = () => document.getElementById('msg-' + m.mid)?.scrollIntoView({ block: 'center' })
  return b
}
function message(m) {
  const p = person(m.id) || m
  const node = el('article')
  node.id = 'msg-' + m.mid
  const body = el('section'),
    name = el('strong', '', m.name)
  name.style.color = color(p)
  const answer = el('button', 'answer')
  answer.title = 'Ответить'
  answer.append(el('i', '', '\uf51f'))
  answer.onclick = () => {
    reply = m.mid
    $('reply').hidden = false
    $('reply').textContent = '×  ' + m.name + ' · ' + (m.text || m.filename).slice(0, 65)
    draft.focus()
  }
  body.append(
    answer,
    name,
    el(
      'time',
      '',
      new Date(m.time).toLocaleString('ru', {
        day: 'numeric',
        month: 'short',
        hour: '2-digit',
        minute: '2-digit',
      }),
    ),
  )
  const original = m.reply && state.history.find((x) => x.mid === m.reply)
  if (original) body.append(quote(original))
  if (m.text) {
    const text = el('div', 'body')
    text.innerHTML = md.render(m.text)
    const walker = document.createTreeWalker(text, NodeFilter.SHOW_TEXT)
    const nodes = []
    while (walker.nextNode())
      if (walker.currentNode.data.includes('@') && !walker.currentNode.parentElement.closest('code,a'))
        nodes.push(walker.currentNode)
    for (const n of nodes) {
      const parts = n.data.split(/(@[\p{L}\p{N}_.-]+)/gu)
      n.replaceWith(
        ...parts.map((x) => {
          if (!x.startsWith('@')) return x
          const u = state.list
            .concat(state.away)
            .find((p) => [p.id, p.name].some((v) => v.toLowerCase() === x.slice(1).toLowerCase()))
          if (!u) return x
          const tag = el('span', 'mention', x)
          tag.style.color = color(u)
          tag.style.background = color(u) + '25'
          return tag
        }),
      )
    }
    body.append(text)
  }
  if (m.file) {
    const a = el('button', '', m.filename + ' · ' + Math.max(1, Math.round(m.size / 1024)) + ' КБ')
    if (m.thumb) {
      const img = el('img', 'thumb')
      img.src = 'data:image/jpeg;base64,' + m.thumb
      a.style.flexDirection = 'column'
      a.prepend(img)
    }
    a.onclick = () => attachment(m)
    body.append(a)
  }
  node.append(avatar(p), body)
  return node
}
function bottom() {
  feed.scrollTop = feed.scrollHeight
}
function history() {
  const query = $('search').value.trim().toLowerCase()
  const items = state.history.filter((m) =>
    [m.text, m.filename, m.name, m.id].join(' ').toLowerCase().includes(query),
  )
  feed.replaceChildren(...items.map(message))
  if (!items.length)
    feed.append(el('p', 'muted', query ? 'Ничего не найдено' : 'Здесь пока нет сообщений'))
  if (!query) bottom()
}
$('reply').onclick = () => {
  reply = null
  $('reply').hidden = true
}
$('composer').onsubmit = (e) => {
  e.preventDefault()
  if (!draft.value.trim() || !send('chat', { text: draft.value, reply })) return
  draft.value = ''
  draft.oninput()
  $('reply').click()
  if (!$('search').hidden) $('find').click()
  draft.focus()
}
draft.onkeydown = (e) => {
  if (e.key === 'Enter' && !e.shiftKey && !e.isComposing && !matchMedia('(pointer:coarse)').matches) {
    e.preventDefault()
    $('composer').requestSubmit()
  }
}
draft.oninput = () => {
  cache.draft(draft.value).catch(() => {})
  draft.style.height = 'auto'
  draft.style.height = draft.scrollHeight + 'px'
  if ((!draft.value && lastType) || Date.now() - lastType > 2200) {
    send('typing', { value: !!draft.value })
    lastType = Date.now()
  }
  const part = draft.value.match(/(?:^|\s)@([^\s]*)$/u),
    list = $('suggest')
  list.replaceChildren()
  if (part)
    for (const p of state.list
      .concat(state.away)
      .filter((p) => p.name.toLowerCase().startsWith(part[1].toLowerCase()))
      .slice(0, 6)) {
      const b = el('button', '', p.name)
      b.onclick = () => {
        draft.value = draft.value.slice(0, -part[1].length - 1) + '@' + p.name + ' '
        draft.oninput()
        draft.focus()
      }
      list.append(b)
    }
  list.hidden = !list.childElementCount
}
setInterval(() => {
  if (!state) return
  const writers = Object.keys(typing)
    .filter((id) => typing[id] > Date.now())
    .map((id) => person(id)?.name)
    .filter(Boolean)
  $('typing').textContent = writers.length
    ? writers[0] + (writers.length > 1 ? ' и ещё ' + (writers.length - 1) + ' печатают…' : ' печатает…')
    : ''
}, 400)
const limit = $('limit')
limit.value = localStorage.limit || '200'
limit.onchange = () => {
  localStorage.limit = limit.value
  cache.trim(+limit.value)
}
$('clear').onclick = async () => {
  await cache.clean()
  info('Кэш вложений очищен')
}
$('self').onclick = () => {
  panel()
  $('nickname').value = person(state.me)?.name || state.me
  $('settings').showModal()
}
$('rename').onclick = () => send('nickname', { name: $('nickname').value.trim() })
$('credentials').onsubmit = (e) => {
  e.preventDefault()
  const [old, next] = e.target.elements
  send('password', { text: old.value, password: next.value })
  e.target.reset()
}
async function jpg(file, size, quality) {
  const img = await createImageBitmap(file)
  const canvas = el('canvas'),
    scale = Math.min(1, size / Math.max(img.width, img.height))
  canvas.width = Math.max(1, Math.round(img.width * scale))
  canvas.height = Math.max(1, Math.round(img.height * scale))
  canvas.getContext('2d').drawImage(img, 0, 0, canvas.width, canvas.height)
  img.close()
  return canvas.toDataURL('image/jpeg', quality).split(',')[1]
}
$('avatar').onchange = async (e) => {
  const file = e.target.files[0]
  if (!file) return
  try {
    send('avatar', { text: await jpg(file, 512, 0.78) })
  } catch {
    info('Не удалось прочитать изображение')
  }
  e.target.value = ''
}
$('attach').onclick = () => $('file').click()
$('file').onchange = (e) => {
  attach(e.target.files[0])
  e.target.value = ''
}
draft.onpaste = (e) => {
  if (e.clipboardData.files.length) {
    e.preventDefault()
    attach(e.clipboardData.files[0])
  }
}
async function attach(file) {
  if (!file || !online) return
  if (download || upload) return info('Дождитесь окончания передачи')
  if (!file.size) return info('Файл пуст')
  if (!confirm('Отправить «' + file.name + '»?')) return
  upload = { file, pos: 0 }
  const text = file.type.startsWith('image/') ? await jpg(file, 220, 0.6).catch(() => '') : ''
  send('putFile', { size: file.size, name: file.name, text: text.length < 24000 ? text : '' })
}
async function next() {
  const u = upload
  if (!u) return
  const data = new Uint8Array(await u.file.slice(u.pos, u.pos + 98304).arrayBuffer())
  if (u !== upload) return
  let raw = ''
  for (let i = 0; i < data.length; i += 8192) raw += String.fromCharCode(...data.subarray(i, i + 8192))
  u.pos += data.length
  ws.send('U' + btoa(raw))
  $('transfer').textContent = 'Отправка · ' + Math.round((100 * u.pos) / u.file.size) + '%'
}
const view = $('viewer')
function show(m, blob) {
  const ext = m.filename.split('.').pop().toLowerCase()
  const img = ['jpg', 'jpeg', 'png', 'gif', 'webp', 'avif'].includes(ext),
    video = ['mp4', 'webm', 'mov'].includes(ext)
  const url = URL.createObjectURL(blob)
  const a = view.querySelector('a')
  a.download = m.filename
  a.href = url
  view.querySelector('span').textContent = m.filename
  const box = view.querySelector('div')
  if (img || video) {
    const media = el(img ? 'img' : 'video')
    media.src = url
    media.controls = true
    media.playsInline = true
    box.append(media)
  }
  view.onclose = () => {
    box.replaceChildren()
    URL.revokeObjectURL(url)
  }
  view.showModal()
}
const fileKey = (m) => state.serverId + '-' + state.me + '-' + m.file
async function attachment(m) {
  if (download || upload) return info('Дождитесь окончания передачи')
  const blob = await cache.read(fileKey(m)).catch(() => null)
  if (blob) return show(m, blob)
  if (!online) return info('Файл ещё не сохранён на устройстве')
  download = { m, chunks: [], size: 0 }
  send('getFile', { target: m.file })
}
function piece(m) {
  if (!download) return
  const data = Uint8Array.from(atob(m.data), (c) => c.charCodeAt(0))
  download.chunks.push(data)
  download.size += data.length
  $('transfer').textContent = 'Загрузка · ' + Math.round((100 * download.size) / download.m.size) + '%'
  if (!m.end) {
    setTimeout(() => {
      if (download && ws?.readyState === 1) ws.send('D')
    }, 10)
    return
  }
  const { m: file, chunks } = download
  download = null
  $('transfer').textContent = ''
  const blob = new Blob(chunks)
  if (blob.size !== file.size) return info('Не удалось получить весь файл')
  cache.put(fileKey(file), blob, +limit.value).catch(() => info('Файл не поместился в кэш'))
  show(file, blob)
}
let repaint
function event(m) {
  switch (m.op) {
    case 'rtc':
      audio.handle(m)
      return
    case 'people': {
      const first =
        !state.list.length ||
        state.list.some((p) =>
          m.list.some((u) => u.id === p.id && (u.colorIndex !== p.colorIndex || u.name !== p.name)),
        )
      state.list = m.list
      state.away = m.offlineMembers || []
      if (state.name !== m.name) {
        state.name = m.name
        renderServer()
      }
      members()
      audio.people(state.me, m.list)
      if (first) history()
      break
    }
    case 'appearance':
      state.icon = m.icon || ''
      state.banner = m.banner || ''
      renderServer()
      break
    case 'avatar':
      Object.defineProperty(state.avatars, m.id, { value: m.data, enumerable: true, configurable: true })
      clearTimeout(repaint)
      repaint = setTimeout(() => {
        if (!state) return
        const pos = feed.scrollTop
        members()
        history()
        feed.scrollTop = pos
      }, 120)
      break
    case 'chat': {
      const follow = feed.scrollHeight - feed.scrollTop - feed.clientHeight < 90 || m.id === state.me
      delete typing[m.id]
      state.history.push(m)
      if (state.history.length > 2000) {
        state.history.shift()
        feed.firstChild?.remove()
      }
      if ($('search').value || state.history.length === 1) history()
      else feed.append(message(m))
      if (follow) bottom()
      break
    }
    case 'typing':
      typing[m.id] = m.value ? Date.now() + 4000 : 0
      return
    case 'fileNext':
      setTimeout(
        () =>
          next().catch(() => {
            upload = null
            send('cancelFile')
            info('Не удалось отправить файл')
          }),
        10,
      )
      return
    case 'filePiece':
      piece(m)
      return
    case 'fileDone':
      upload = null
      $('transfer').textContent = ''
      return
    case 'fileError':
      upload = download = null
      $('transfer').textContent = ''
      info('Передача отменена. Проверьте размер файла и права')
      return
    case 'idle':
      audio.leave()
      return
    case 'removed':
      state.history = state.history.filter((x) => x.mid !== m.mid)
      history()
      break
    case 'userDeleted':
      delete state.avatars[m.id]
      state.history = state.history.filter((x) => x.id !== m.id)
      history()
      break
    case 'accountDeleted':
      logout()
      return
    case 'profileResult':
    case 'error':
      info(m.text)
      return
    default:
      return
  }
  save()
}
if (!localStorage.signedOut) {
  state = await cache.load()
  if (state) {
    draft.value = (await cache.readDraft()) || ''
    connected(false)
    display()
  }
}
resume()
