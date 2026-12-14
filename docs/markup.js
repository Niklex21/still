// An in-memory playground. Only the sample images included in this site can be opened.
(() => {
  const lab = document.querySelector("#lab")
  if (!lab?.showModal) return
  const canvas = lab.querySelector("canvas")
  const ctx = canvas.getContext("2d")
  if (!ctx) return
  const tip = lab.querySelector("#drawing-tip")
  const ink = lab.querySelector("#ink")
  const undo = lab.querySelector("[data-undo]")
  const redo = lab.querySelector("[data-redo]")
  const save = lab.querySelector("[data-save]")
  const tools = Array.from(lab.querySelectorAll("[data-tool]"))
  const sessions = new Map()
  const shortcuts = {p: "pen", a: "arrow", o: "circle", r: "box", n: "number"}
  for (const [key, name] of Object.entries(shortcuts)) {
    const button = tools.find(button => button.dataset.tool === name)
    button.title += " (" + key.toUpperCase() + ")"
    button.setAttribute("aria-keyshortcuts", key)
  }
  const hints = {
    pen: "Draw on the sample. Your edits stay in this tab.",
    arrow: "Drag from the start of the arrow to its tip.",
    circle: "Drag around a detail. Hold Shift for a perfect circle.",
    box: "Drag to draw a rectangle. Hold Shift for a square.",
    number: "Click or tap to add a numbered pin."
  }
  let session, tool = "pen", pending, activePointer, keyPoint, loaded = false, requestID = 0

  function stroke(mark) {
    const {points, color, type} = mark
    const start = points[0], end = points.at(-1)
    const dx = end.x - start.x, dy = end.y - start.y
    const scale = canvas.width / 1000
    ctx.save()
    ctx.lineWidth = 8 * scale
    ctx.strokeStyle = ctx.fillStyle = color
    ctx.lineCap = ctx.lineJoin = "round"
    ctx.beginPath()
    if (type === "pen") {
      ctx.moveTo(start.x, start.y)
      for (let i = 1; i < points.length - 1; i++) {
        const a = points[i], b = points[i + 1]
        ctx.quadraticCurveTo(a.x, a.y, (a.x + b.x) / 2, (a.y + b.y) / 2)
      }
      ctx.lineTo(end.x + .01, end.y)
    } else if (type === "arrow") {
      // Match the Mac editor's single filled path and stop exactly at the tip.
      const distance = Math.hypot(dx, dy)
      if (distance) {
        const radius = ctx.lineWidth / 2
        const length = Math.min(distance * .7, ctx.lineWidth * 3.5)
        const wing = Math.max(ctx.lineWidth, length * .52)
        ctx.translate(start.x, start.y)
        ctx.rotate(Math.atan2(dy, dx))
        ctx.arc(0, 0, radius, Math.PI / 2, Math.PI * 1.5)
        ctx.lineTo(distance - length, -radius)
        ctx.lineTo(distance - length, -wing)
        ctx.lineTo(distance, 0)
        ctx.lineTo(distance - length, wing)
        ctx.lineTo(distance - length, radius)
        ctx.closePath()
        ctx.fill()
      }
    } else if (type === "circle") {
      ctx.ellipse(start.x + dx / 2, start.y + dy / 2, Math.abs(dx / 2), Math.abs(dy / 2), 0, 0, Math.PI * 2)
    } else if (type === "box") {
      ctx.rect(start.x, start.y, dx, dy)
    } else if (type === "number") {
      ctx.arc(start.x, start.y, 29 * scale, 0, Math.PI * 2)
      ctx.fill()
      ctx.font = "bold " + 33 * scale + "px Inter, sans-serif"
      ctx.textAlign = "center"
      ctx.textBaseline = "middle"
      const rgb = [1, 3, 5].map(i => parseInt(color.slice(i, i + 2), 16))
      ctx.fillStyle = (rgb[0] * .30 + rgb[1] * .59 + rgb[2] * .11) > 146 ? "#111" : "#fff"
      ctx.fillText(mark.number, start.x, start.y + scale)
    }
    if (type !== "number" && type !== "arrow") ctx.stroke()
    ctx.restore()
  }

  function render() {
    if (!loaded) return
    ctx.drawImage(session.image, 0, 0)
    session.undo.forEach(stroke)
    if (pending) stroke(pending)
    if (keyPoint) {
      ctx.save()
      ctx.beginPath()
      ctx.arc(keyPoint.x, keyPoint.y, 10, 0, 2 * Math.PI)
      ctx.lineWidth = 5; ctx.strokeStyle = "#fff"; ctx.stroke()
      ctx.lineWidth = 2; ctx.strokeStyle = "#000"; ctx.stroke()
      ctx.restore()
    }
    undo.disabled = !session.undo.length
    redo.disabled = !session.redo.length
  }

  function select(value) {
    tool = value
    pending = keyPoint = null
    for (const button of tools) button.setAttribute("aria-pressed", button.dataset.tool === tool)
    if (loaded) tip.textContent = hints[tool]
    render()
  }
  function point(event) {
    const bounds = canvas.getBoundingClientRect()
    return {
      x: Math.max(0, Math.min(canvas.width, (event.clientX - bounds.left) * canvas.width / bounds.width)),
      y: Math.max(0, Math.min(canvas.height, (event.clientY - bounds.top) * canvas.height / bounds.height))
    }
  }
  function begin(p) {
    pending = {points: [p], color: ink.value, type: tool}
    if (tool === "number") pending.number = 1 + session.undo.filter(m => m.type === "number").length
    render()
  }
  function extend(p, shift) {
    if (!pending || pending.type === "number") return
    const first = pending.points[0]
    if (pending.type === "pen") pending.points.push(p)
    else {
      if (shift && ["circle", "box"].includes(pending.type)) {
        const dx = p.x - first.x, dy = p.y - first.y
        const length = Math.min(Math.abs(dx), Math.abs(dy))
        p = {x: first.x + Math.sign(dx) * length, y: first.y + Math.sign(dy) * length}
      }
      pending.points[1] = p
    }
  }
  function finish() {
    if (pending) {
      const a = pending.points[0], b = pending.points.at(-1)
      if (["number", "pen"].includes(pending.type) || Math.hypot(a.x - b.x, a.y - b.y) > 3) {
        session.undo.push(pending)
        session.redo = []
      }
      pending = null
    }
    activePointer = null
    render()
  }

  canvas.addEventListener("pointerdown", event => {
    if (!loaded || activePointer != null || !event.isPrimary || event.button !== 0) return
    event.preventDefault()
    keyPoint = null
    canvas.setPointerCapture(event.pointerId)
    activePointer = event.pointerId
    tip.textContent = hints[tool]
    begin(point(event))
  })
  canvas.addEventListener("pointermove", event => {
    if (event.pointerId !== activePointer) return
    const batch = event.getCoalescedEvents?.()
    for (const e of batch?.length ? batch : [event]) extend(point(e), event.shiftKey)
    render()
  })
  canvas.addEventListener("pointerup", event => {
    if (event.pointerId !== activePointer) return
    extend(point(event), event.shiftKey)
    finish()
  })
  canvas.addEventListener("lostpointercapture", event => {
    if (event.pointerId === activePointer) { activePointer = pending = null; render() }
  })

  // A keyboard-only path through all drawing operations.
  canvas.addEventListener("focus", () => {
    if (loaded) tip.textContent = "Move with arrow keys. Press Enter to start or finish a mark."
  })
  canvas.addEventListener("blur", () => {
    if (loaded && keyPoint) { keyPoint = pending = null; tip.textContent = hints[tool]; render() }
  })
  canvas.addEventListener("keydown", event => {
    if (!loaded || event.ctrlKey || event.metaKey || activePointer != null) return
    const dir = {ArrowLeft: [-1,0], ArrowRight: [1,0], ArrowUp: [0,-1], ArrowDown: [0,1]}[event.key]
    if (!dir && !["Enter", " "].includes(event.key)) return
    event.preventDefault()
    keyPoint ||= {x: canvas.width / 2, y: canvas.height / 2}
    if (!dir) {
      if (pending) finish()
      else {
        begin({...keyPoint})
        if (tool === "number") finish()
      }
    } else {
      const step = event.altKey ? 2 : 14
      keyPoint = {
        x: Math.min(canvas.width, Math.max(0, keyPoint.x + step * dir[0])),
        y: Math.min(canvas.height, Math.max(0, keyPoint.y + step * dir[1]))
      }
      extend(keyPoint, event.shiftKey)
      render()
    }
  })

  function history(from, into) {
    if (!loaded || !session[from].length) return
    pending = null
    session[into].push(session[from].pop())
    tip.textContent = hints[tool]
    render()
  }
  undo.addEventListener("click", () => history("undo", "redo"))
  redo.addEventListener("click", () => history("redo", "undo"))
  tools.forEach(button => button.addEventListener("click", () => select(button.dataset.tool)))
  lab.addEventListener("keydown", event => {
    const key = event.key.toLowerCase()
    if (!event.metaKey && !event.ctrlKey) {
      if (loaded && !event.altKey && activePointer == null && Object.hasOwn(shortcuts, key)) {
        event.preventDefault()
        select(shortcuts[key])
      }
      return
    }
    if (!["z", "s"].includes(key)) return
    event.preventDefault()
    if (key === "s") save.click()
    else (event.shiftKey ? redo : undo).click()
  })

  save.addEventListener("click", () => {
    if (!loaded) return
    keyPoint = null
    finish()
    const name = session.id
    canvas.toBlob(blob => {
      if (!blob) { tip.textContent = "Couldn’t create a PNG. Try again."; return }
      const file = document.createElement("a")
      file.href = URL.createObjectURL(blob)
      file.download = "Still-" + name + ".png"
      file.click()
      window.setTimeout(() => URL.revokeObjectURL(file.href), 30000)
      tip.textContent = "PNG ready. Check your downloads."
    }, "image/png")
  })

  lab.addEventListener("close", () => {
    requestID++
    if (loaded) {
      activePointer = pending = keyPoint = null
      render()
      const target = session
      const cards = document.querySelectorAll('[data-open="' + target.id + '"]:not(.editor-shot) img.shot, [data-terms][data-open="' + target.id + '"] img')
      if (cards.length) {
        const version = ++target.version
        canvas.toBlob(blob => {
          if (!blob || target.version !== version) return
          if (target.preview) URL.revokeObjectURL(target.preview)
          target.preview = URL.createObjectURL(blob)
          for (const img of cards) { img.removeAttribute("srcset"); img.src = target.preview }
        })
      }
    }
    loaded = false
  })
  lab.querySelector("[data-close]").addEventListener("click", () => lab.close())
  lab.addEventListener("click", event => { if (event.target === lab) lab.close() })

  async function open(id) {
    if (!sessions.has(id)) {
      const image = new Image()
      image.src = "assets/" + id + ".webp"
      sessions.set(id, {id, image, undo: [], redo: [], version: 0})
    }
    const token = ++requestID
    const target = sessions.get(id)
    loaded = false
    save.disabled = undo.disabled = redo.disabled = true
    canvas.width = 900; canvas.height = 550
    tip.textContent = "Loading sample…"
    lab.showModal()
    try {
      await target.image.decode()
      if (token !== requestID) return
      session = target
      canvas.width = session.image.naturalWidth
      canvas.height = session.image.naturalHeight
      loaded = true
      save.disabled = false
      select("pen")
    } catch {
      if (token !== requestID) return
      sessions.delete(id)
      tip.textContent = "Couldn’t load the sample. Please try again."
    }
  }
  for (const link of document.querySelectorAll("[data-open]")) {
    link.setAttribute("aria-haspopup", "dialog")
    link.addEventListener("click", event => {
      if (event.defaultPrevented || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return
      event.preventDefault()
      open(link.dataset.open)
    })
  }
})()
