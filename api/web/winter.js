// Stable indices for the six voice events available in the browser.
const labels = [
  'Вход в голосовой чат',
  'Выход из голосового чата',
  'Микрофон выключен',
  'Микрофон включён',
  'Наушники выключены',
  'Наушники включены',
]
const frequencies = [
  [480, 990],
  [940, 450],
  [690, 440],
  [440, 690],
  [530, 350],
  [350, 530],
]
const $ = (id) => document.getElementById(id)
let context
export function prepareAudio() {
  if (!window.AudioContext) return
  context ??= new AudioContext()
  if (context.state === 'suspended') context.resume().catch(() => {})
}
const slider = $('effectVolume')
slider.value = localStorage.effectVolume ?? 70
function level() {
  $('effectPercent').textContent = slider.value + ' %'
}
slider.oninput = () => {
  localStorage.effectVolume = slider.value
  level()
}
level()
const styles = labels.map((label, i) => {
  const row = document.createElement('div')
  row.className = 'effectChoice'
  const title = document.createElement('span')
  title.textContent = label
  const select = document.createElement('select')
  select.ariaLabel = label
  select.add(new Option('Обычный', '0'))
  select.add(new Option('Новогодний', '1'))
  select.value = localStorage['winterCue' + i] ?? '1'
  select.onchange = () => {
    localStorage['winterCue' + i] = select.value
  }
  const button = document.createElement('button')
  button.type = 'button'
  button.ariaLabel = 'Прослушать · ' + label
  const icon = document.createElement('i')
  icon.textContent = '\uf4f4'
  button.append(icon)
  button.onclick = () => {
    prepareAudio()
    play(i)
  }
  row.append(title, select, button)
  $('effects').append(row)
  return select
})
export function play(i) {
  if (!context || !+slider.value) return
  const [start, end] = frequencies[i],
    festive = styles[i].value === '1'
  function strike(hz, target, delay, length, gain) {
    const at = context.currentTime + delay
    const oscillator = context.createOscillator(),
      envelope = context.createGain()
    oscillator.frequency.setValueAtTime(hz, at)
    oscillator.frequency.linearRampToValueAtTime(target, at + length)
    envelope.gain.setValueAtTime(0, at)
    envelope.gain.linearRampToValueAtTime((gain * slider.value) / 100, at + 0.005)
    envelope.gain.exponentialRampToValueAtTime(0.0001, at + length)
    oscillator.connect(envelope).connect(context.destination)
    oscillator.start(at)
    oscillator.stop(at + length)
  }
  if (!festive) {
    if (i < 4) strike(start, end, 0, 0.24, 0.17)
    else {
      strike(start, start, 0, 0.15, 0.17)
      strike(end, end, 0.095, 0.15, 0.17)
    }
    return
  }
  for (const [ratio, weight, length] of [
    [1, 1, 0.34],
    [2.71, 0.34, 0.23],
    [4.16, 0.16, 0.15],
    [1.007, 0.12, 0.27],
  ]) {
    const a = ratio * 1.52 * start,
      b = ratio * 1.52 * end
    strike(a, a, 0, length, 0.125 * weight)
    strike(b, b, i >= 4 ? 0.105 : 0.073, length, 0.1 * weight)
  }
}
export function presence(c, me, list, deaf) {
  const next = new Map(),
    old = c.peers,
    now = performance.now()
  for (const p of list) {
    if (!p.voice || p.id === me) continue
    const prev = old?.get(p.id)
    if (prev && prev.deaf === !!p.deaf && prev.mute === !!p.mute) {
      next.set(p.id, prev)
      continue
    }
    const item = { mute: !!p.mute, deaf: !!p.deaf, since: prev?.since ?? now }
    next.set(p.id, item)
    if (!prev || deaf) continue
    if (prev.deaf !== item.deaf) {
      item.since = now
      play(item.deaf ? 4 : 5)
    } else if (!item.deaf && now - item.since > 240) {
      setTimeout(() => {
        if (c.peers?.get(p.id) === item && !c.deaf) play(item.mute ? 2 : 3)
      }, 110)
    }
  }
  if (old && !deaf) {
    if ([...next.keys()].some((id) => !old.has(id))) play(0)
    if ([...old.keys()].some((id) => !next.has(id))) play(1)
  }
  c.peers = next
}

const decor = $('winterDecor')
decor.checked = localStorage.winterDecor !== '0'
function toggle() {
  document.documentElement.classList.toggle('winter', decor.checked)
}
decor.onchange = () => {
  localStorage.winterDecor = decor.checked ? '1' : '0'
  toggle()
}
toggle()
const selector =
  'button:not(.person):not(.album button),.avatar,#serverCard,#composer,input:not([type=checkbox],[type=range],[type=file]),select'
function frost(n) {
  if (n.style.getPropertyValue('--snow-path')) return
  let path = 'M0 6'
  for (let i = 0; i < 5; i++)
    path +=
      ' Q' +
      (20 * i + 10) +
      ' ' +
      (Math.random() * 5 - 2).toFixed(2) +
      ' ' +
      (i * 20 + 20) +
      (i === 4 ? ' 6' : ' 3')
  for (let i = 4; i >= 0; i--)
    path += ' Q' + (20 * i + 10) + ' ' + (7 + Math.random() * 6).toFixed(2) + ' ' + i * 20 + ' 6'
  const svg =
    '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="10" viewBox="0 0 100 10" preserveAspectRatio="none"><path fill="#e2f5ff" fill-opacity=".69" d="' +
    path +
    'Z"/></svg>'
  n.style.setProperty('--snow-path', 'url("data:image/svg+xml,' + encodeURIComponent(svg) + '")')
  n.style.setProperty('--snow-x', 14 + Math.random() * 72 + '%')
  n.style.setProperty('--snow-w', 42 + Math.random() * 42 + '%')
}
document.querySelectorAll(selector).forEach(frost)
new MutationObserver((records) => {
  for (const record of records)
    for (const n of record.addedNodes)
      if (n.nodeType === 1) {
        if (n.matches(selector)) frost(n)
        n.querySelectorAll(selector).forEach(frost)
      }
}).observe(document.body, { childList: true, subtree: true })
for (const layer of document.querySelectorAll('#gate,#left,#right,#chat,#settings')) {
  const snow = document.createElement('div')
  snow.className = 'snowfall'
  snow.ariaHidden = 'true'
  for (let i = 0; i < (layer.id === 'chat' || layer.id === 'gate' ? 65 : 24); i++) {
    const flake = document.createElement('span')
    const size = 1.5 + Math.random() * 3
    flake.style.cssText =
      'left:' +
      Math.random() * 100 +
      '%;width:' +
      size +
      'px;height:' +
      size +
      'px;opacity:' +
      (0.18 + Math.random() * 0.32) +
      ';animation-duration:' +
      (15 + Math.random() * 18) +
      's;animation-delay:-' +
      Math.random() * 35 +
      's'
    snow.append(flake)
  }
  layer.prepend(snow)
}
