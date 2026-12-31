const $ = (id) => document.getElementById(id)
const node = (tag, cls, text) => {
  const n = document.createElement(tag)
  n.className = cls || ''
  if (text) n.textContent = text
  return n
}
const btn = (label, action, icon) => {
  const b = node('button', '', icon ? '' : label)
  b.type = 'button'
  b.title = label
  b.setAttribute('aria-label', label)
  b.onclick = action
  if (icon) b.append(node('i', '', icon))
  return b
}
const bytes = (n) =>
  n >= 1048576 ? (n / 1048576).toFixed(1).replace('.', ',') + ' МБ' : Math.ceil(n / 1024) + ' КБ'
const kind = (name) =>
  /\.(jpe?g|png|bmp|gif|webp)$/i.test(name)
    ? 'image'
    : /\.(mp4|webm|mov|mkv|avi|m4v)$/i.test(name)
      ? 'video'
      : /\.(wav|ogg|mp3|flac|aac|m4a|opus)$/i.test(name)
        ? 'audio'
        : 'file'
const icon = (f) =>
  f.kind === 'video'
    ? '\uf4f4'
    : f.kind === 'image'
      ? '\uf42a'
      : f.kind === 'audio'
        ? '\uf49e'
        : /\.(zip|7z|rar|gz)$/i.test(f.filename)
          ? '\uf391'
          : '\uf38b'
const url = (f) => './files/' + encodeURIComponent(f.file)
const inline = (f) => url(f) + '?inline=1'
const visual = (f) => !f.removed && ['image', 'video'].includes(f.kind)
const meter = (target, n, size) => target.style.setProperty('--progress', (360 * n) / size + 'deg')
function preview(f, src) {
  const n = node(f.kind === 'video' ? 'video' : 'img')
  if (f.kind === 'video') {
    n.muted = true
    n.playsInline = true
    n.preload = 'metadata'
    src += '#t=0.1'
  } else {
    n.alt = f.filename
    n.loading = 'lazy'
  }
  n.src = src
  return n
}
async function compress(file) {
  const img = await createImageBitmap(file, { imageOrientation: 'from-image' })
  const canvas = node('canvas')
  canvas.width = img.width
  canvas.height = img.height
  canvas.getContext('2d').drawImage(img, 0, 0, canvas.width, canvas.height)
  img.close()
  const data = await new Promise((resolve) => canvas.toBlob(resolve, 'image/jpeg', 0.85))
  if (!data) throw Error('Не удалось сжать фото')
  return new File([data], file.name.replace(/\.[^.]+$/, '.jpg'), { type: 'image/jpeg' })
}
export function attachments(info, send, clear) {
  const drafts = [],
    panel = $('transfer'),
    view = $('viewer'),
    main = $('feed').closest('main')
  let max = 100,
    online = false,
    busy = false,
    running = 0,
    album = [],
    position = 0,
    folder,
    epoch = 0
  const jobs = new Map(),
    queue = []
  function update() {
    $('send').disabled = !online || busy || drafts.some((f) => !f.ready)
    $('draft').readOnly = busy
    $('attach').disabled = busy || !online
    panel.inert = busy
  }
  function drop(f, discard = true) {
    const key = f.key
    f.key = null
    f.xhr?.abort()
    if (discard && key) fetch('./files/' + key, { method: 'DELETE' }).catch(() => {})
    drafts.splice(drafts.indexOf(f), 1)
    f.card.remove()
    URL.revokeObjectURL(f.src)
    update()
  }
  function pump() {
    if (!online) return
    for (const f of drafts) {
      if (running >= 2) return
      if (!f.queued) continue
      f.queued = false
      running++
      upload(f, f.key).finally(() => {
        running--
        pump()
      })
    }
  }
  async function upload(f, key) {
    try {
      const file = f.kind === 'image' && !f.original ? await compress(f.file) : f.file
      if (f.key !== key) return
      if (!file.size || file.size > max * 1048576) throw Error('Нужен непустой файл до ' + max + ' МБ')
      await new Promise((ok, no) => {
        const x = (f.xhr = new XMLHttpRequest())
        x.open('PUT', './files/' + key)
        x.timeout = 30 * 60 * 1000
        x.setRequestHeader('X-File-Name', encodeURIComponent(file.name))
        x.setRequestHeader('X-File-Kind', f.original ? 'file' : f.kind)
        x.upload.onprogress = (e) => {
          if (f.key === key) meter(f.badge, e.loaded, file.size)
        }
        x.onerror = x.onabort = x.ontimeout = () => no(Error('Передача прервана'))
        x.onload = () =>
          x.status === 201
            ? ok()
            : no(
                Error(
                  x.status === 413
                    ? 'Превышен размер файла или квота'
                    : x.responseText.slice(0, 120) || 'Ошибка загрузки',
                ),
              )
        x.send(file)
      })
      if (f.key !== key) return
      f.ready = true
      f.badge.classList.remove('pending')
      f.badge.hidden = f.kind === 'image'
    } catch (e) {
      if (f.key === key) {
        f.retry.hidden = false
        f.badge.hidden = true
        info(e.message)
      }
    } finally {
      update()
    }
  }
  function start(f) {
    const old = f.key
    f.key = crypto.randomUUID().replaceAll('-', '')
    f.ready = false
    f.xhr?.abort()
    f.retry.hidden = true
    f.badge.hidden = false
    f.badge.classList.add('pending')
    meter(f.badge, 0, 1)
    update()
    const key = f.key
    const begin = () => {
      if (f.key === key) {
        f.queued = true
        pump()
      }
    }
    f.queued = false
    if (old)
      fetch('./files/' + old, { method: 'DELETE' })
        .catch(() => {})
        .then(begin)
    else begin()
  }
  function add(files) {
    if (!online || busy) return
    for (const file of files) {
      if (drafts.length >= 5) {
        info('Не более пяти вложений')
        break
      }
      const f = { file, filename: file.name, kind: kind(file.name), src: URL.createObjectURL(file) }
      drafts.push(f)
      const card = (f.card = node('div', 'draftFile ' + f.kind))
      card.title = file.name
      if (visual(f)) card.append(preview(f, f.src))
      else card.append(node('small', '', file.name))
      f.badge = node('i', 'roundIcon', icon(f))
      f.retry = btn('Повторить', () => start(f), '\uf130')
      if (f.kind === 'image') {
        const toggle = btn('Сжать', () => {
          f.original = !f.original
          toggle.textContent = f.original ? 'Оригинал' : 'Сжать'
          if (!f.original) toggle.append(node('i', '', '\uf633'))
          toggle.setAttribute('aria-pressed', String(!f.original))
          start(f)
        })
        toggle.className = 'mode'
        toggle.append(node('i', '', '\uf633'))
        toggle.setAttribute('aria-pressed', 'true')
        card.append(toggle)
      }
      const remove = btn('Убрать', () => drop(f), '\uf659')
      remove.className = 'remove'
      card.append(f.badge, f.retry, remove)
      panel.append(card)
      start(f)
    }
  }
  $('file').onchange = (e) => {
    add(e.target.files)
    e.target.value = ''
  }
  $('draft').onpaste = (e) => {
    if (e.clipboardData.files.length) {
      e.preventDefault()
      add(e.clipboardData.files)
    }
  }
  main.ondragover = (e) => {
    if (e.dataTransfer.types.includes('Files')) {
      e.preventDefault()
      main.classList.add('dropping')
    }
  }
  main.ondragleave = (e) => {
    if (!main.contains(e.relatedTarget)) main.classList.remove('dropping')
  }
  main.ondrop = (e) => {
    e.preventDefault()
    main.classList.remove('dropping')
    add(e.dataTransfer.files)
  }
  function show(items, i) {
    album = items
    position = (i + items.length) % items.length
    const f = items[position],
      video = f.kind === 'video',
      body = view.querySelector('div')
    const n = node(video ? 'video' : 'img')
    n.src = inline(f)
    view.querySelector('span').textContent = position + 1 + ' / ' + items.length + ' · ' + f.filename
    const save = view.querySelector('a')
    save.href = url(f)
    save.download = f.filename
    body.replaceChildren(n)
    const tools = view.querySelector('footer')
    tools.replaceChildren()
    if (items.length > 1)
      tools.append(
        btn('Назад', () => show(items, position - 1), '\uf284'),
        btn('Далее', () => show(items, position + 1), '\uf285'),
      )
    if (video) {
      n.controls = true
      n.autoplay = true
      n.playsInline = true
      const rate = btn('1×', () => {
        n.playbackRate = n.playbackRate >= 2 ? 0.5 : n.playbackRate + 0.25
        rate.textContent = n.playbackRate + '×'
      })
      const vol = node('input')
      vol.type = 'range'
      vol.min = 0
      vol.max = 1
      vol.step = 0.01
      vol.value = 1
      vol.ariaLabel = 'Громкость'
      vol.oninput = () => (n.volume = +vol.value)
      tools.append(
        rate,
        vol,
        btn(
          'На весь экран',
          () => (n.requestFullscreen ? n.requestFullscreen() : n.webkitEnterFullscreen?.()),
          '\uf14d',
        ),
      )
    } else {
      let zoom = 1,
        x = 0,
        y = 0,
        drag
      function scale(d) {
        zoom = Math.min(6, Math.max(1, zoom + d))
        if (zoom === 1) x = y = 0
        n.style.transform = 'translate(' + x + 'px,' + y + 'px) scale(' + zoom + ')'
      }
      n.draggable = false
      n.onwheel = (e) => {
        e.preventDefault()
        scale(-Math.sign(e.deltaY) * 0.25)
      }
      n.onpointerdown = (e) => {
        drag = [e.clientX - x, e.clientY - y]
        n.setPointerCapture(e.pointerId)
      }
      n.onpointermove = (e) => {
        if (drag && zoom > 1) {
          x = e.clientX - drag[0]
          y = e.clientY - drag[1]
          scale(0)
        }
      }
      n.onpointerup = n.onpointercancel = () => (drag = null)
      tools.append(
        btn('Уменьшить', () => scale(-0.5), '\uf62d'),
        btn('Увеличить', () => scale(0.5), '\uf62c'),
      )
    }
    if (!view.open) view.showModal()
  }
  view.onclose = () => {
    view.querySelector('div').replaceChildren()
    album = []
  }
  view.onclick = (e) => {
    if (e.target === view || e.target === view.querySelector('div')) view.close()
  }
  view.onkeydown = (e) => {
    if (['ArrowLeft', 'ArrowRight'].includes(e.key) && album.length > 1) {
      e.preventDefault()
      show(album, position + (e.key === 'ArrowRight' ? 1 : -1))
    }
  }
  let downloading = 0
  function dispatch() {
    while (queue.length && downloading < 2) {
      const index = queue.findIndex(
        (item) => ![...jobs.values()].some((j) => j.running && j.f.filename === item.f.filename),
      )
      if (index < 0) return
      const job = queue.splice(index, 1)[0]
      if (job.controller.signal.aborted) continue
      job.running = true
      downloading++
      save(job).finally(() => {
        job.running = false
        downloading--
        dispatch()
      })
    }
  }
  async function save(j) {
    const { f, controller, dir } = j,
      signal = controller.signal
    let writer, created
    try {
      const index = 'remote-download-' + (f.digest || f.file)
      const saved = !j.temporary && JSON.parse(localStorage.getItem(index) || 'null')
      if (saved) {
        const handle = await dir.getFileHandle(saved.name).catch(() => null)
        const disk = await handle?.getFile()
        if (disk?.size === f.size && disk.lastModified === saved.time) {
          j.handle = handle
          return
        }
      }
      const r = await fetch(url(f), { signal })
      if (!r.ok) throw Error(r.status === 404 ? 'Вложение удалено' : 'Ошибка скачивания')
      const base = f.filename.replace(/[\\/:*?"<>|]/g, '_'),
        dot = base.lastIndexOf('.')
      let name = j.temporary ? crypto.randomUUID() + '.part' : base
      for (let i = 1; ; i++) {
        signal.throwIfAborted()
        try {
          await dir.getFileHandle(name)
        } catch (e) {
          if (e.name === 'NotFoundError') break
          throw e
        }
        name = dot > 0 ? base.slice(0, dot) + ' (' + i + ')' + base.slice(dot) : base + ' (' + i + ')'
      }
      const h = await dir.getFileHandle(name, { create: true })
      created = name
      writer = await h.createWritable()
      const reader = r.body.getReader()
      for (;;) {
        signal.throwIfAborted()
        const { done, value } = await reader.read()
        if (done) break
        await writer.write(value)
        j.done += value.length
        j.draw()
      }
      if (j.done !== f.size) throw Error('Ошибка размера')
      await writer.close()
      signal.throwIfAborted()
      if (j.temporary) {
        const src = URL.createObjectURL(await h.getFile())
        const a = node('a')
        a.download = f.filename
        a.href = src
        a.click()
        setTimeout(() => {
          URL.revokeObjectURL(src)
          dir.removeEntry(name).catch(() => {})
        }, 60000)
        return
      }
      created = null
      j.handle = h
      localStorage.setItem(index, JSON.stringify({ name, time: (await h.getFile()).lastModified }))
    } catch (e) {
      await writer?.abort().catch(() => {})
      if (created) await dir.removeEntry(created).catch(() => {})
      if (!signal.aborted) j.error = e.message
    } finally {
      j.active = false
      j.draw()
    }
  }
  const temporary = async () =>
    (await navigator.storage.getDirectory()).getDirectoryHandle('temporary-downloads', { create: true })
  const canStream = () =>
    navigator.storage?.getDirectory && window.FileSystemFileHandle?.prototype?.createWritable
  if (canStream())
    temporary()
      .then(async (dir) => {
        for await (const [name, handle] of dir.entries()) {
          if (name.endsWith('.part') && Date.now() - (await handle.getFile()).lastModified > 86400000)
            await dir.removeEntry(name)
        }
      })
      .catch(() => {})
  async function choose() {
    const stamp = epoch
    const root = await showDirectoryPicker({ startIn: 'downloads', mode: 'readwrite' })
    const dir =
      root.name === 'Remote Downloads'
        ? root
        : await root.getDirectoryHandle('Remote Downloads', { create: true })
    if (stamp === epoch) folder = dir
  }
  $('folder').hidden = !window.showDirectoryPicker
  $('folder').onclick = () =>
    choose()
      .then(() => info('Выбрана папка Remote Downloads'))
      .catch(() => {})
  function render(m, body) {
    const files = (m.attachments || (m.file ? [m] : [])).map((f) => ({
      ...f,
      kind: f.kind || kind(f.filename),
    }))
    if (m.removed) body.append(node('p', 'muted', 'Вложение удалено'))
    if (!online) {
      for (const f of files) body.append(node('p', 'muted', f.removed ? 'Вложение удалено' : f.filename))
      return
    }
    const media = files.filter(visual)
    if (media.length) {
      const grid = node('div', 'album')
      body.append(grid)
      let remaining = grid
      media.forEach((f, i) => {
        const b = btn('Открыть ' + f.filename, () => show(media, i)),
          img = preview(f, inline(f))
        b.append(img)
        if (f.kind === 'video') b.append(node('i', 'roundIcon', icon(f)))
        img.onerror = () => {
          if (online)
            fetch(url(f), { method: 'HEAD' })
              .then((r) => {
                if (r.status === 404) b.replaceWith('Вложение удалено')
              })
              .catch(() => {})
        }
        if (i < media.length - 1) {
          remaining.classList.add('split', ['east', 'south', 'west', 'north'][i])
          const rest = node('div', 'rest')
          remaining.append(b, rest)
          remaining = rest
        } else remaining.append(b)
        const fit = () => {
          const ratio = img.naturalWidth / img.naturalHeight || img.videoWidth / img.videoHeight
          if (!ratio) return
          if (!i) grid.style.aspectRatio = String(ratio * (media.length === 1 ? 1 : 1.618034))
          const relative = (ratio * b.clientHeight) / b.clientWidth
          img.style.objectFit =
            media.length > 1 && Math.min(relative, 1 / relative) >= 0.85 ? 'cover' : 'contain'
        }
        img.onload = img.onloadedmetadata = fit
        new ResizeObserver(fit).observe(b)
      })
    }
    for (const f of files.filter((f) => !visual(f))) {
      if (f.removed) {
        body.append(node('p', 'muted', 'Вложение удалено'))
        continue
      }
      if (f.kind === 'audio') {
        const a = node('audio')
        a.controls = true
        a.preload = 'metadata'
        a.src = inline(f)
        body.append(a)
      }
      const j = jobs.get(f.file) || { f }
      jobs.set(f.file, j)
      const badge = node('i', 'roundIcon', icon(f)),
        detail = node('small'),
        name = node('span', '', f.filename)
      const b = btn(f.filename, async () => {
        if (j.active) {
          j.controller.abort()
          if (!j.running) {
            queue.splice(queue.indexOf(j), 1)
            j.active = false
            j.draw()
          }
          return
        }
        const stamp = epoch
        if (!folder && window.showDirectoryPicker) {
          try {
            await choose()
          } catch {
            if (!confirm('Скачать через браузер без доступа к папке?')) return
          }
        }
        let dir = folder
        if (!dir && canStream()) dir = await temporary().catch(() => null)
        if (stamp !== epoch || j.active) return
        if (!dir) {
          const a = node('a')
          a.download = f.filename
          a.href = url(f)
          a.click()
          return
        }
        if (j.handle) {
          const file = await j.handle.getFile().catch(() => null)
          if (file && file.size === f.size) {
            if (
              /^(image\/(png|jpeg|webp|gif|bmp)|audio\/[^;]+|video\/[^;]+|text\/plain|application\/pdf)$/.test(
                file.type,
              )
            ) {
              const src = URL.createObjectURL(file)
              window.open(src, '_blank', 'noopener,noreferrer')
              setTimeout(() => URL.revokeObjectURL(src), 60000)
            } else info('Файл уже сохранён в Remote Downloads')
            return
          }
          j.handle = null
        }
        Object.assign(j, {
          dir,
          temporary: !folder,
          done: 0,
          active: true,
          error: null,
          controller: new AbortController(),
        })
        j.draw()
        queue.push(j)
        dispatch()
      })
      b.className = 'fileRow'
      b.append(badge, name, detail)
      body.append(b)
      j.draw = () => {
        badge.classList.toggle('pending', !!j.active)
        meter(badge, j.done || 0, f.size)
        detail.textContent = j.active
          ? bytes(j.done) + ' / ' + bytes(f.size) + ' · ' + Math.floor((100 * j.done) / f.size) + '%'
          : j.error === 'Вложение удалено'
            ? j.error
            : j.error
              ? 'Повторить'
              : '· ' + bytes(f.size)
        badge.textContent = j.active ? '\uf659' : j.handle ? '\uf26a' : j.error ? '\uf130' : icon(f)
      }
      j.draw()
    }
  }
  return {
    render,
    configure(storage) {
      max = storage?.MaxMB || 100
      if (!online) {
        online = true
        for (const f of drafts) start(f)
      }
      update()
    },
    reset(keep = false) {
      epoch++
      folder = null
      online = busy = false
      view.close()
      for (const f of [...drafts]) {
        if (!keep) drop(f, false)
        else {
          f.key = null
          f.ready = f.queued = false
          f.xhr?.abort()
        }
      }
      for (const j of jobs.values()) j.controller?.abort()
      jobs.clear()
      queue.length = 0
      update()
    },
    submit(text, reply) {
      if ($('send').disabled || (!text.trim() && !drafts.length)) return
      if (send('chat', { text, reply, ...(drafts.length ? { files: drafts.map((f) => f.key) } : {}) })) {
        if (!drafts.length) clear()
        else {
          busy = true
          update()
        }
      }
    },
    result(ok) {
      busy = false
      if (ok) {
        for (const f of [...drafts]) drop(f, false)
        clear()
      } else {
        for (const f of drafts) {
          f.retry.hidden = false
          f.ready = false
        }
        info('Повторите загрузку вложений')
      }
      update()
    },
  }
}
