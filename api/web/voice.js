import { play, prepareAudio, presence } from './winter.js'
import { microphone } from './mic.js'
const $ = (id) => document.getElementById(id)
export function voice(send, info) {
  let call,
    muted = localStorage.micMuted === '1',
    deaf = localStorage.deaf === '1'
  const mic = microphone(info, mute)
  for (const button of $('voice').querySelectorAll('button'))
    button.title = button.getAttribute('aria-label')
  function ui() {
    $('voice').hidden = !call?.requested
    $('join').textContent = call ? 'Отключиться' : 'Подключиться'
    $('call').classList.toggle('active', !!call)
    $('mic').classList.toggle('mutedButton', muted || deaf)
    $('deaf').classList.toggle('mutedButton', deaf)
    $('mic').disabled = deaf
    $('mic').firstChild.textContent = muted || deaf ? '\uf48e' : '\uf48d'
    $('mic').setAttribute('aria-pressed', String(muted || deaf))
    $('deaf').setAttribute('aria-pressed', String(deaf))
  }
  function leave() {
    mic.close()
    if (!call) return
    const c = call
    c.peers = null
    call = null
    clearTimeout(c.timer)
    c.pc.close()
    for (const el of c.remote) {
      el.srcObject = null
      el.remove()
    }
    if (c.requested) send('voice', { value: false })
    ui()
  }
  function fail(c, msg) {
    if (c === call) {
      leave()
      info(msg)
    }
  }
  function mute() {
    if (!call?.requested) return
    send('mute', { value: mic.mute(muted, deaf) })
    for (const el of call.remote) el.muted = deaf
    ui()
  }
  $('mic').onclick = () => {
    muted = !muted
    play(muted ? 2 : 3)
    localStorage.micMuted = muted ? '1' : '0'
    mute()
  }
  $('deaf').onclick = () => {
    deaf = !deaf
    if (call) call.deaf = deaf
    play(deaf ? 4 : 5)
    localStorage.deaf = deaf ? '1' : '0'
    send('deaf', { value: deaf })
    mute()
  }
  async function signal(c, desc) {
    const pc = c.pc
    await pc.setLocalDescription(desc)
    if (pc.iceGatheringState !== 'complete')
      await new Promise((ok) => {
        pc.onicegatheringstatechange = () => {
          if (pc.iceGatheringState === 'complete') ok()
        }
        setTimeout(ok, 3500)
      })
    if (c === call) send('rtc', { session: c.id, ...pc.localDescription.toJSON() })
  }
  async function join() {
    if (call) {
      leave()
      return
    }
    if (!navigator.mediaDevices || !window.RTCPeerConnection) {
      info('Для звонков нужен браузер с WebRTC и HTTPS')
      return
    }
    prepareAudio()
    const c = (call = {
      deaf,
      id: crypto.randomUUID(),
      pc: new RTCPeerConnection({ bundlePolicy: 'max-bundle' }),
      remote: new Set(),
    })
    try {
      const pc = c.pc
      const stream = await mic.start(() => fail(c, 'Микрофон недоступен'), muted, deaf)
      if (c !== call || !stream) return
      pc.addTransceiver(stream.getAudioTracks()[0], { direction: 'sendonly', streams: [stream] })
      pc.ontrack = ({ track }) => {
        if (call !== c || track.kind !== 'audio') {
          track.stop()
          return
        }
        const el = document.createElement('audio')
        el.autoplay = true
        el.muted = deaf
        el.srcObject = new MediaStream([track])
        c.remote.add(el)
        document.body.append(el)
        el.play().catch(() => {
          if (c === call && !el.muted) info('Нажмите на экран, чтобы включить звук')
        })
        track.onended = () => {
          el.remove()
          el.srcObject = null
          c.remote.delete(el)
          ui()
        }
        ui()
      }
      pc.onconnectionstatechange = () => {
        if (pc.connectionState === 'failed') fail(c, 'Сбой WebRTC. Проверьте подключение к сети')
        if (pc.connectionState === 'connected') {
          clearTimeout(c.timer)
          $('join').textContent = 'Отключиться'
        }
      }
      c.timer = setTimeout(() => fail(c, 'Сервер голосовой связи недоступен'), 23000)
      send('voice', { value: true, deaf })
      c.requested = true
      mute()
      await signal(c, await pc.createOffer())
    } catch (e) {
      fail(
        c,
        e.name === 'NotAllowedError'
          ? 'Разрешите доступ к микрофону'
          : 'Не удалось подключиться к голосовому каналу',
      )
    }
  }
  document.addEventListener('pointerdown', () => {
    if (call) for (const el of call.remote) if (el.paused) el.play().catch(() => {})
  })
  $('leave').onclick = leave
  $('join').onclick = $('call').onclick = () => {
    if (!call && !navigator.onLine) return
    document.querySelector('.close').click()
    join()
  }
  return {
    leave,
    tab: mic.tab,
    people(me, list) {
      if (!call?.requested) return
      const self = list.find((x) => x.id === me)
      if (!self?.voice) {
        if (call.confirmed) leave()
        return
      }
      call.confirmed = true
      presence(call, me, list, deaf)
    },
    async handle(m) {
      const c = call
      if (!c || m.session !== c.id) return
      if (m.state === 'failed') return fail(c, 'Сбой подключения WebRTC')
      if (!m.sdp) return
      if (/^m=(?!audio )/m.test(m.sdp)) return fail(c, 'Канал поддерживает только звук')
      try {
        await c.pc.setRemoteDescription({ type: m.type, sdp: m.sdp })
        if (m.type === 'offer') await signal(c, await c.pc.createAnswer())
      } catch {
        fail(c, 'Не удалось согласовать параметры связи')
      }
    },
  }
}
