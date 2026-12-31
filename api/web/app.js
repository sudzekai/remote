import { attachments } from './attachments.js'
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
let attempts = 0, cancelled = false, restoreCall = false, reconnectId = 0, pending = false
let lastPacket = 0, refreshRequest
const audio = voice(send, info, () => {
  if (!online || !ws) return
  disconnect(true)
  connected(false)
  schedule()
})
const files = attachments(info, send, clearDraft)
function connected(value) {
  online = value
  status.hidden = value
  status.textContent = navigator.onLine
    ? 'Связь прервана · Подключиться снова'
    : 'Нет сети · Сохранённая копия'
  for (const id of ['join', 'call', 'attach', 'send', 'rename', 'nickname', 'avatar', 'cover', 'resetCover'])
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
  $('mini').close()
  $('sessionRows').replaceChildren()
  $('room').hidden = true
  $('gate').hidden = false
  $('error').textContent = 'Аккаунт изменён в другой вкладке. Обновите страницу для входа.'
  $('submit').disabled = true
}
function disconnect(keep = false) {
  ++reconnectId
  pending = false
  restoreCall = keep && (restoreCall || audio.active())
  files.reset(keep)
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
  $('mini').close()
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
    cancelled = false
    connect(false)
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
function connect(automatic) {
  if (closing || cancelled) return
  disconnect(!!state)
  ws = new WebSocket('wss://' + location.host + '/web/socket' + (automatic ? '?auto=1' : ''))
  lastPacket = Date.now()
  let welcomed = false
  ws.onmessage = (e) => {
    lastPacket = Date.now()
    const m = JSON.parse(e.data)
    if (m.op === 'error' && !welcomed) {
      cancelled = true
      status.textContent = m.text + ' · Подключиться'
      return
    }
    if (m.op === 'welcome') {
      if (state && (state.serverId !== m.serverId || state.me !== m.id)) {
        files.reset()
        draft.value = ''
        restoreCall = false
        reply = null
      }
      attempts = 0
      welcomed = true
      connected(true)
      files.configure(m.storage)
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
      if (restoreCall) audio.join()
      restoreCall = false
      if ($('sessions').open) send('sessions')
    } else if (welcomed) event(m)
  }
  ws.onclose = (ev) => {
    ws = null
    disconnect(true)
    if (!state) {
      $('error').textContent = 'Не удалось открыть сессию'
      return
    }
    connected(false)
    members()
    if (ev.code === 4001 || cancelled) {
      cancelled = true
      restoreCall = false
      status.textContent = 'Сеанс прерван · Подключиться'
    } else schedule()
  }
}
function schedule() {
  if (closing || cancelled || online || !state) return
  clearTimeout(retry)
  const delay = Math.min(30, 2 ** Math.min(5, attempts++))
  status.textContent = 'Повторное подключение через ' + delay + ' с · Отменить'
  retry = setTimeout(() => resume(true), delay * 1000)
}
function renew() {
  if (!refreshRequest) {
    refreshRequest = fetch('session', { method: 'PUT', signal: AbortSignal.timeout(12000) })
      .finally(() => { refreshRequest = null })
  }
  return refreshRequest
}
async function resume(automatic = true) {
  if (closing || cancelled || online || ws || pending) return
  const id = reconnectId
  pending = true
  clearTimeout(retry)
  if (state) status.textContent = 'Подключение… · Отменить'
  try {
    if (localStorage.signedOut) {
      await fetch('session', { method: 'DELETE' })
      return
    }
    const r = await renew()
    if (id !== reconnectId || cancelled || closing) return
    if (r.ok) {
      connect(automatic)
      return
    }
    if (r.status === 401) {
      if (state) await logout(true)
      return
    }
  } catch {} finally {
    if (id === reconnectId) pending = false
  }
  if (id === reconnectId) schedule()
}
status.onclick = () => {
  if (cancelled) {
    cancelled = false
    attempts = 0
    resume(false)
  } else {
    cancelled = true
    disconnect(true)
    restoreCall = false
    status.textContent = 'Подключиться снова'
  }
}
window.addEventListener('online', () => resume())
window.addEventListener('offline', () => {
  if (state) {
    disconnect(true)
    connected(false)
    members()
    schedule()
  }
})
setInterval(async () => {
  if (!online || closing) return
  const id = reconnectId
  try {
    const r = await renew()
    if (id === reconnectId && r.status === 401) await logout(true)
  } catch {}
}, 60000)
setInterval(() => {
  if (ws && Date.now() - lastPacket > 45000) {
    disconnect(true)
    connected(false)
    schedule()
  }
}, 5000)
$('sessions').ontoggle = () => {
  $('sessionRows').replaceChildren()
  if ($('sessions').open) send('sessions')
}
window.addEventListener('pagehide', () => {
  if (state && !closing) {
    cache.save(state)
    disconnect(true)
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
  const r = el('button', 'person' + (active ? '' : ' off'))
  const name = el('span', '', p.name)
  name.style.color = color(p)
  r.onclick = () => showMini(p.id)
  if (p.creator) {
    const mark = el('i', 'creatorMark', '\uf153')
    mark.title = 'Создатель'
    name.append(mark)
  }
  if (voice)
    name.append(el('small', '', p.deaf ? 'Звук выключен' : p.mute ? 'Микрофон выключен' : 'В голосовом'))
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
  const b = el(
    'button',
    'quote',
    m.name + ' · ' + (m.text || m.attachments?.[0]?.filename || m.filename || '').slice(0, 68),
  )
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
    $('reply').replaceChildren(
      el('i', '', '\uf659'),
      m.name + ' · ' + (m.text || m.attachments?.[0]?.filename || m.filename || '').slice(0, 65),
    )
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
  files.render(m, body)
  const photo = avatar(p)
  name.onclick = photo.onclick = () => showMini(m.id)
  node.append(photo, body)
  return node
}
function bottom() {
  feed.scrollTop = feed.scrollHeight
}
function history() {
  const query = $('search').value.trim().toLowerCase()
  const items = state.history.filter((m) =>
    [m.text, m.filename, m.name, m.id, ...(m.attachments || []).map((f) => f.filename)]
      .join(' ')
      .toLowerCase()
      .includes(query),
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
  files.submit(draft.value, reply)
}
function clearDraft() {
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
$('self').onclick = () => settings(false)
$('sound').onclick = () => settings(true)
function settings(sound) {
  panel()
  $('nickname').value = person(state.me)?.name || state.me
  audio.tab(sound)
  $('settings').showModal()
}
$('rename').onclick = () => send('nickname', { name: $('nickname').value.trim() })
$('credentials').onsubmit = (e) => {
  e.preventDefault()
  const [old, next] = e.target.elements
  send('password', { text: old.value, password: next.value })
  e.target.reset()
}
let miniId = '', statsAt = 0
function duration(ms) {
  const s = Math.floor(ms / 1000)
  return [Math.floor(s / 3600), Math.floor(s / 60) % 60, s % 60].map(x => String(x).padStart(2, '0')).join(':')
}
function setCover(data) {
  $('miniHero').style.backgroundImage = data
    ? 'linear-gradient(transparent,#101018df),url("data:image/jpeg;base64,' + data + '")' : ''
}
function showMini(id) {
  if (id && !person(id)) return
  miniId = id
  setCover(id ? '' : state.banner)
  if (id && online) send('getBanner', {target:id})
  $('mini').showModal()
  refreshStats()
}
function refreshStats() {
  if (!state) return
  const stats = state.stats || {}
  const active = online && stats.active
  const elapsed = active ? performance.now() - statsAt : 0
  $('callTime').hidden = !active
  if (active) $('callTime').textContent = 'Звонок · ' + duration(stats.callMs + elapsed)
  if (!$('mini').open) return
  const p = miniId && person(miniId)
  if (miniId && !p) return $('mini').close()
  const date = (v, time) => !v ? 'Нет данных' : new Date(v).toLocaleString('ru',time ? {dateStyle:'short',timeStyle:'short'} : {dateStyle:'short'})
  const picture = el('div','avatar')
  if (!p) fillAvatar(picture,state.name,state.icon)
  $('miniHero').style.setProperty('--tint',p ? color(p) : '#7a5cef')
  $('miniIdentity').replaceChildren(p ? avatar(p) : picture,el('strong','',p ? p.name : state.name))
  const rows = p ? [
    ['В голосовом',duration((p.voiceMs || 0) + (p.voice ? elapsed : 0))],
    ['Сообщения',p.messages ?? '—'],
    ['Регистрация',date(p.created)],
    ['Последний онлайн',!online ? 'Нет связи' : p.away ? date(p.lastSeen,true) : 'Сейчас']
  ] : [
    ['Участники',state.list.length + state.away.length],
    ['Звонок',active ? duration(stats.callMs + elapsed) : '—'],
    ['Всего в голосовом',duration((stats.totalMs || 0) + elapsed)],
    ['Сообщения',stats.messages ?? '—']
  ]
  $('metrics').replaceChildren(...rows.flatMap(([k,v])=>[el('dt','',k),el('dd','',v)]))
}
$('serverCard').onclick = () => showMini('')
$('serverCard').onkeydown = e => {
  if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); showMini('') }
}
$('viewProfile').onclick = () => showMini(state.me)
$('resetCover').onclick = () => send('userBanner',{text:''})
$('cover').onchange = async e => {
  const file = e.target.files[0]
  if (!file) return
  e.target.value = ''
  try {
    for (const q of [0.86,0.65,0.45,0.25]) {
      const text = await jpg(file,1200,q,600)
      if (text.length <= 262144) return send('userBanner',{text})
    }
    info('Не удалось сжать баннер')
  } catch { info('Не удалось прочитать изображение') }
}
setInterval(refreshStats, 1000)
async function jpg(file, size, quality, height = size) {
  const img = await createImageBitmap(file)
  const canvas = el('canvas'),
    scale = Math.min(1, size / img.width, height / img.height)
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
function event(m) {
  switch (m.op) {
    case 'sessions': {
      const devices = $('sessionRows')
      devices.replaceChildren()
      for (const item of m.items) {
        const name = (item.browser ? 'Браузер' : 'Windows') + ' · ' + item.id.slice(0, 6)
        const row = el('p', '', name + (item.current ? ' · текущая' : '') + ' · ' + new Date(item.used).toLocaleString())
        if (!item.current) {
          const button = el('button', 'danger', 'Завершить')
          button.onclick = () => send('revoke', { target: item.id })
          row.append(button)
        }
        devices.append(row)
      }
      return
    }
    case 'rtc':
      audio.handle(m)
      return
    case 'userBanner':
      if ($('mini').open && miniId === m.id) setCover(m.data)
      return
    case 'people': {
      state.stats = m.stats
      statsAt = performance.now()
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
      if (state.stats && m.roomCount != null) {
        state.stats.messages = m.roomCount
        const sender = person(m.id)
        if (sender) sender.messages = m.sentCount
      }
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
    case 'batch':
      files.result(m.ok)
      return
    case 'reloadChat':
      state.history = m.history || []
      files.configure(m.storage)
      history()
      break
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
      if (m.action === 'password' && m.ok) return logout()
      info(m.text)
      return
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
