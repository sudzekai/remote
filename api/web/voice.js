const $ = (id) => document.getElementById(id)
export function voice(send, info) {
  let call,
    watch = '',
    muted = false,
    deaf = false
  const rn = $('rn'),
    gain = $('gain'),
    devices = $('devices')
  rn.checked = localStorage.rn !== 'off'
  gain.value = localStorage.gain || 100
  function ui() {
    $('voice').hidden = !call
    $('join').textContent = call ? 'Отключиться' : 'Подключиться'
    $('call').classList.toggle('active', !!call)
    $('mic').classList.toggle('mutedButton', muted || deaf)
    $('deaf').classList.toggle('mutedButton', deaf)
    $('mic').firstChild.textContent = muted || deaf ? '\uf48e' : '\uf48d'
    $('camera').classList.toggle('active', !!call?.camera)
    $('noise').classList.toggle('active', rn.checked && !!call?.filter)
    $('cameras').hidden = !$('cameras').childElementCount
  }
  function leave() {
    if (!call) return
    const c = call
    call = null
    watch = ''
    clearTimeout(c.timer)
    c.pc.close()
    for (const s of [c.input, c.camera, c.out?.stream]) s?.getTracks().forEach((t) => t.stop())
    c.filter?.port.postMessage('destroy')
    c.ctx?.close()
    for (const el of c.remote) {
      el.srcObject = null
      el.remove()
    }
    $('cameras').replaceChildren()
    send('voice', { value: false })
    ui()
  }
  function fail(c, msg) {
    if (c === call) {
      leave()
      info(msg)
    }
  }
  async function devicesList() {
    const list = await navigator.mediaDevices?.enumerateDevices().catch(() => [])
    devices.replaceChildren(new Option('По умолчанию', ''))
    for (const d of list || [])
      if (d.kind === 'audioinput' && d.deviceId)
        devices.add(new Option(d.label || 'Микрофон ' + devices.length, d.deviceId))
    devices.value = localStorage.device || ''
  }
  devicesList()
  function route(c) {
    c.src.disconnect()
    c.filter?.disconnect()
    if (rn.checked && c.filter) c.src.connect(c.filter).connect(c.level)
    else c.src.connect(c.level)
    ui()
  }
  async function filter(c) {
    if (!rn.checked || c.filter) return route(c)
    try {
      if (c.ctx.sampleRate !== 48000) throw Error()
      const [wasmBinary] = await Promise.all([
        fetch('vendor/rnnoise.wasm').then((r) => r.arrayBuffer()),
        c.ctx.audioWorklet.addModule('vendor/workletProcessor.js'),
      ])
      if (call !== c) return
      c.filter = new AudioWorkletNode(c.ctx, '@sapphi-red/web-noise-suppressor/rnnoise', {
        channelCount: 1,
        channelCountMode: 'explicit',
        outputChannelCount: [1],
        processorOptions: { maxChannels: 1, wasmBinary },
      })
      c.filter.onprocessorerror = () => {
        if (c === call) {
          rn.checked = false
          route(c)
          info('RNNoise отключён из-за ошибки обработки')
        }
      }
      route(c)
    } catch {
      if (call === c) {
        rn.checked = false
        route(c)
        info('RNNoise недоступен. Микрофон работает без фильтра')
      }
    }
  }
  async function input(c) {
    const id = devices.value
    const s = await navigator.mediaDevices.getUserMedia({
      audio: {
        deviceId: id ? { exact: id } : undefined,
        channelCount: 1,
        echoCancellation: true,
        noiseSuppression: false,
        autoGainControl: false,
      },
    })
    if (c !== call) {
      s.getTracks().forEach((t) => t.stop())
      return
    }
    const src = c.ctx.createMediaStreamSource(s)
    c.input?.getTracks().forEach((t) => t.stop())
    c.src?.disconnect()
    c.input = s
    c.src = src
    s.getAudioTracks()[0].enabled = !muted && !deaf
    s.getAudioTracks()[0].onended = () => fail(c, 'Микрофон отключён')
    route(c)
    await devicesList()
  }
  devices.onchange = async () => {
    localStorage.device = devices.value
    if (call)
      try {
        await input(call)
      } catch {
        info('Микрофон недоступен')
      }
  }
  gain.oninput = () => {
    localStorage.gain = gain.value
    if (call) call.level.gain.value = gain.value / 100
  }
  rn.onchange = () => {
    localStorage.rn = rn.checked ? 'on' : 'off'
    if (call?.src) filter(call)
  }
  $('noise').onclick = () => {
    rn.checked = !rn.checked
    rn.onchange()
  }
  function mute() {
    if (!call?.out) return
    for (const t of call.input?.getAudioTracks() || []) t.enabled = !muted && !deaf
    call.out.stream.getAudioTracks()[0].enabled = !muted && !deaf
    send('mute', { value: muted || deaf })
    for (const el of call.remote) if (el.tagName === 'AUDIO') el.muted = deaf
    ui()
  }
  $('mic').onclick = () => {
    muted = !muted
    mute()
  }
  $('deaf').onclick = () => {
    deaf = !deaf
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
    const c = (call = {
      id: crypto.randomUUID(),
      pc: new RTCPeerConnection({ bundlePolicy: 'max-bundle' }),
      remote: new Set(),
    })
    try {
      const pc = c.pc
      c.ctx = new AudioContext({ sampleRate: 48000 })
      await c.ctx.resume()
      c.out = c.ctx.createMediaStreamDestination()
      c.level = c.ctx.createGain()
      c.level.gain.value = gain.value / 100
      c.level.connect(c.out)
      await input(c)
      if (c !== call) return
      await filter(c)
      if (c !== call) return
      pc.addTransceiver(c.out.stream.getAudioTracks()[0], {
        direction: 'sendonly',
        streams: [c.out.stream],
      })
      const codecs =
        RTCRtpSender.getCapabilities('video')?.codecs.filter(
          (x) => x.mimeType === 'video/H264' && x.sdpFmtpLine?.includes('packetization-mode=1'),
        ) || []
      if (codecs.length) {
        c.tx = pc.addTransceiver('video', {
          direction: 'sendonly',
          sendEncodings: [{ maxBitrate: 1500000 }],
        })
        c.tx.setCodecPreferences?.(codecs)
      }
      $('camera').disabled = !c.tx
      pc.ontrack = ({ track }) => {
        if (call !== c) return
        const el = document.createElement(track.kind)
        el.autoplay = true
        el.playsInline = true
        el.muted = track.kind === 'video' || deaf
        el.srcObject = new MediaStream([track])
        c.remote.add(el)
        if (track.kind === 'video') $('cameras').append(el)
        else document.body.append(el)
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
  $('camera').onclick = async () => {
    const c = call
    if (!c?.tx || c.busy) return
    c.busy = true
    if (c.camera) {
      c.camera.getTracks().forEach((t) => t.stop())
      c.camera = null
      await c.tx.sender.replaceTrack(null)
    } else
      try {
        const stream = await navigator.mediaDevices.getUserMedia({
          video: { width: { ideal: 960 }, height: { ideal: 540 }, frameRate: { ideal: 24 } },
        })
        if (c !== call) {
          stream.getTracks().forEach((t) => t.stop())
          return
        }
        c.camera = stream
        await c.tx.sender.replaceTrack(stream.getVideoTracks()[0])
      } catch {
        c.camera?.getTracks().forEach((t) => t.stop())
        c.camera = null
        info('Камера недоступна')
      }
    c.busy = false
    c.published = !!c.camera
    send('camera', { value: !!c.camera })
    ui()
  }
  $('leave').onclick = leave
  $('join').onclick = $('call').onclick = () => {
    if (!call && !navigator.onLine) return
    document.querySelector('.close').click()
    join()
  }
  return {
    leave,
    people(me, list) {
      if (!call?.requested) return
      const self = list.find((x) => x.id === me)
      if (!self?.voice) {
        if (call.confirmed) leave()
        return
      }
      if (call.camera && !self.camera && call.published) {
        call.camera.getTracks().forEach((t) => t.stop())
        call.camera = null
        call.tx.sender.replaceTrack(null)
        ui()
      }
      call.confirmed = true
      const cams = list
        .filter((x) => x.id !== me && x.camera)
        .map((x) => 'C' + x.id)
        .sort()
      if (watch !== cams.join(',')) {
        watch = cams.join(',')
        send('watch', { live: cams })
      }
    },
    async handle(m) {
      const c = call
      if (!c || m.session !== c.id) return
      if (m.state === 'failed') return fail(c, 'Сбой подключения WebRTC')
      if (!m.sdp) return
      try {
        await c.pc.setRemoteDescription({ type: m.type, sdp: m.sdp })
        if (m.type === 'offer') await signal(c, await c.pc.createAnswer())
      } catch {
        fail(c, 'Не удалось согласовать параметры связи')
      }
    },
  }
}
