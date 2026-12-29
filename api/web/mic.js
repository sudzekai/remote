const $ = (id) => document.getElementById(id)
const stopTracks = (stream) => stream?.getTracks().forEach((t) => t.stop())
export function microphone(info, changed) {
  const gain = $('gain'),
    threshold = $('gateLevel'),
    devices = $('devices'),
    rn = $('rn'),
    echo = $('echo')
  let graph,
    testing = false,
    inCall = false,
    muted = false,
    deaf = false,
    restore = 0
  gain.value = localStorage.gain || 100
  threshold.value = localStorage.gateLevel || -70
  rn.checked = localStorage.rn !== 'off'
  echo.checked = localStorage.echo !== 'off'

  function settings() {
    return { volume: +gain.value, threshold: +threshold.value }
  }
  function levels() {
    const s = settings()
    $('gainLabel').value = s.volume + ' %'
    $('gateLabel').value = s.threshold <= -70 ? 'Выкл.' : s.threshold + ' дБ'
    $('marker').hidden = s.threshold <= -70
    $('marker').style.left = ((s.threshold + 70) / 70) * 100 + '%'
    graph?.gate?.port.postMessage(s)
  }
  function meter({ db = -120, open = false, hot = false } = {}) {
    $('levelBar').style.width = Math.max(0, Math.min(100, ((db + 70) / 70) * 100)) + '%'
    $('levelBar').classList.toggle('hot', hot)
    $('levelDb').textContent = db <= -70 ? '≤ −70 дБ' : Math.round(db) + ' дБ'
    $('gateState').textContent = !graph?.input
      ? 'Нет сигнала'
      : !testing && (muted || deaf)
        ? 'Микрофон выключен'
        : !+gain.value
          ? 'Громкость 0 %'
          : !open
            ? 'Ниже порога'
            : hot
              ? 'Громкий сигнал'
              : db <= -70
                ? 'Тишина'
                : 'Микрофон активен'
  }
  function ui() {
    $('noise').classList.toggle('active', rn.checked && !!graph?.filter)
    $('noise').setAttribute('aria-pressed', String(rn.checked))
    $('listen').disabled = deaf
    $('listen').textContent = testing ? 'Остановить' : 'Послушать себя'
    $('listen').className = testing ? 'danger' : 'primary'
    $('micHint').textContent = deaf
      ? 'Сначала включите наушники.'
      : testing
        ? 'Проверка идёт локально. Собеседники вас не слышат.'
        : 'Наденьте наушники, чтобы избежать эха. Во время проверки ваш голос не передаётся в канал.'
  }
  for (const control of [threshold, gain])
    control.oninput = () => {
      localStorage[control.id] = control.value
      levels()
    }
  levels()
  meter()
  ui()

  async function refresh() {
    const all = await navigator.mediaDevices?.enumerateDevices().catch(() => [])
    devices.replaceChildren(new Option('По умолчанию', ''))
    for (const d of all || [])
      if (d.kind === 'audioinput' && d.deviceId && d.deviceId !== 'default')
        devices.add(new Option(d.label || 'Микрофон ' + devices.length, d.deviceId))
    devices.value = localStorage.device || ''
    if (devices.selectedIndex < 0) devices.selectedIndex = 0
  }
  navigator.mediaDevices?.addEventListener('devicechange', refresh)
  refresh()

  function route(g) {
    if (g !== graph || !g.source) return
    g.source.disconnect()
    g.filter?.disconnect()
    if (rn.checked && g.filter) g.source.connect(g.filter).connect(g.gate)
    else g.source.connect(g.gate)
    ui()
  }
  async function filter(g) {
    if (!rn.checked || g.filter) return route(g)
    try {
      if (g.ctx.sampleRate !== 48000) throw Error()
      g.module ??= Promise.all([
        fetch('vendor/rnnoise.wasm').then((r) => r.arrayBuffer()),
        g.ctx.audioWorklet.addModule('vendor/workletProcessor.js'),
      ])
      const [wasmBinary] = await g.module
      if (g !== graph || g.filter || !rn.checked) return
      g.filter = new AudioWorkletNode(g.ctx, '@sapphi-red/web-noise-suppressor/rnnoise', {
        channelCount: 1,
        channelCountMode: 'explicit',
        outputChannelCount: [1],
        processorOptions: { maxChannels: 1, wasmBinary },
      })
      g.filter.onprocessorerror = () => fallback(g)
      route(g)
    } catch {
      fallback(g)
    }
  }
  function fallback(g) {
    if (graph !== g) return
    g.filter?.disconnect()
    g.filter = null
    g.module = null
    rn.checked = false
    route(g)
    info('RNNoise недоступен. Микрофон работает без фильтра')
  }
  rn.onchange = () => {
    localStorage.rn = rn.checked ? 'on' : 'off'
    if (graph?.source) filter(graph)
  }
  $('noise').onclick = () => {
    rn.checked = !rn.checked
    rn.onchange()
  }

  async function input(g, id) {
    const revision = ++g.revision
    const stream = await navigator.mediaDevices.getUserMedia({
      audio: {
        deviceId: id ? { exact: id } : undefined,
        channelCount: 1,
        echoCancellation: echo.checked,
        noiseSuppression: false,
        autoGainControl: false,
      },
    })
    if (graph !== g || revision !== g.revision) {
      stopTracks(stream)
      return
    }
    const track = stream.getAudioTracks()[0]
    track.enabled = testing || (!muted && !deaf)
    let src
    try {
      src = g.ctx.createMediaStreamSource(stream)
    } catch (e) {
      stopTracks(stream)
      throw e
    }
    g.source?.disconnect()
    stopTracks(g.input)
    g.input = stream
    g.source = src
    track.onended = () => {
      if (graph === g && g.input === stream) {
        info('Микрофон отключён')
        g.failed()
      }
    }
    route(g)
  }
  async function changeInput() {
    const g = graph,
      id = devices.value
    devices.disabled = echo.disabled = true
    try {
      if (g?.input) await input(g, id)
      localStorage.device = id
      localStorage.echo = echo.checked ? 'on' : 'off'
    } catch {
      echo.checked = localStorage.echo !== 'off'
      info('Не удалось изменить параметры микрофона')
    } finally {
      devices.disabled = echo.disabled = false
      refresh()
    }
  }
  devices.onchange = echo.onchange = changeInput

  function sync() {
    const g = graph
    if (!g) return
    const track = g.input?.getAudioTracks()[0]
    if (track) track.enabled = testing || (!muted && !deaf)
    if (g.out)
      g.out.stream.getAudioTracks()[0].enabled = inCall && !testing && !restore && !muted && !deaf
  }
  function destroy() {
    const g = graph
    graph = null
    clearTimeout(restore)
    restore = 0
    if (!g) return
    stopTracks(g.input)
    stopTracks(g.out?.stream)
    g.filter?.port.postMessage('destroy')
    g.ctx.close()
    meter()
    ui()
  }
  async function create(failed) {
    if (!navigator.mediaDevices?.getUserMedia || !window.AudioWorkletNode) throw Error('audio')
    const g = (graph = { ctx: new AudioContext({ sampleRate: 48000 }), revision: 0, failed })
    await g.ctx.resume()
    if (g !== graph) return
    await g.ctx.audioWorklet.addModule('gate.js')
    if (g !== graph) return
    g.gate = new AudioWorkletNode(g.ctx, 'remote-gate', {
      channelCount: 1,
      channelCountMode: 'explicit',
      outputChannelCount: [1],
      processorOptions: settings(),
    })
    g.gate.port.onmessage = (e) => {
      if (g === graph && $('settings').open) meter(e.data)
    }
    g.gate.onprocessorerror = () => {
      if (g === graph) failed()
    }
    g.out = g.ctx.createMediaStreamDestination()
    g.gate.connect(g.out)
    sync()
    try {
      await input(g, localStorage.device || '')
    } catch (e) {
      if (g !== graph) return
      if (!localStorage.device || !['OverconstrainedError', 'NotFoundError'].includes(e.name)) throw e
      await input(g, '')
      delete localStorage.device
    }
    if (g !== graph) return
    refresh()
    await filter(g)
    if (g === graph) return g
  }
  function stopTest() {
    if (!testing) return
    testing = false
    if (!inCall) destroy()
    else if (graph) {
      const g = graph
      if (g.monitor) {
        g.monitor.disconnect()
        g.gate.disconnect(g.monitor)
        g.monitor = null
      }
      // Discard the end of the monitor buffer before reopening the uplink.
      restore = setTimeout(() => {
        restore = 0
        sync()
        changed()
      }, 140)
      sync()
    }
    ui()
  }
  $('listen').onclick = async () => {
    if (testing) return stopTest()
    if (deaf || (inCall && !graph?.input)) return
    clearTimeout(restore)
    restore = 0
    testing = true
    sync()
    ui()
    if (inCall) changed()
    try {
      const g = inCall ? graph : await create(stopTest)
      if (!testing || !g || g !== graph) return
      await g.ctx.resume()
      if (!testing || g !== graph || g.monitor) return
      g.monitor = g.ctx.createGain()
      g.monitor.gain.value = 0.8
      g.gate.connect(g.monitor).connect(g.ctx.destination)
    } catch (e) {
      stopTest()
      info(
        e.name === 'NotAllowedError' ? 'Разрешите доступ к микрофону' : 'Не удалось запустить проверку',
      )
    }
  }
  $('settings').addEventListener('close', stopTest)
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) stopTest()
  })
  function tab(sound) {
    if (!sound) stopTest()
    else {
      refresh()
      meter()
    }
    $('soundPanel').hidden = !sound
    $('profilePanel').hidden = sound
    $('soundTab').classList.toggle('active', sound)
    $('profileTab').classList.toggle('active', !sound)
    $('settings').scrollTop = 0
  }
  $('soundTab').onclick = () => tab(true)
  $('profileTab').onclick = () => tab(false)
  return {
    tab,
    async start(failed, m, d) {
      stopTest()
      muted = m
      deaf = d
      inCall = true
      const g = await create(failed)
      return g?.out.stream
    },
    mute(m, d) {
      muted = m
      deaf = d
      sync()
      ui()
      return testing || !!restore || muted || deaf
    },
    close() {
      inCall = false
      testing = false
      muted = deaf = false
      destroy()
      ui()
    },
  }
}
