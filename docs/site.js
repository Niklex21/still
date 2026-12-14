(() => {
  const sticker = document.querySelector(".sticker")
  if (sticker) {
    const reducedMotion = matchMedia("(prefers-reduced-motion: reduce)")
    function pressOn() {
      if (!reducedMotion.matches) sticker.classList.add("press")
    }
    sticker.disabled = false
    sticker.addEventListener("click", pressOn)
    for (const type of ["animationend", "animationcancel"]) {
      sticker.addEventListener(type, () => sticker.classList.remove("press"))
    }
    if ("IntersectionObserver" in window && !reducedMotion.matches) {
      const observer = new IntersectionObserver(entries => {
        if (!entries.some(entry => entry.isIntersecting)) return
        observer.disconnect()
        pressOn()
      }, {threshold: .9})
      observer.observe(sticker)
    }
  }

  const shelf = document.querySelector(".shelf")
  if (!shelf) return
  const cards = Array.from(shelf.querySelectorAll(".snap"))
  const grip = shelf.querySelector(".grip")
  const reset = shelf.querySelector(".recenter")
  const hero = shelf.closest(".hero")
  const positions = new Map()
  const clamp = (value, min, max) => Math.min(max, Math.max(min, value))
  let active = null
  let front = 6
  let skipClick = null

  function move(card, x, y) {
    positions.set(card, { x, y })
    if (card === grip) {
      shelf.style.translate = x + "px " + y + "px"
    } else {
      card.style.setProperty("--x", x + "px")
      card.style.setProperty("--y", y + "px")
    }
    shelf.classList.add("rearranged")
    reset.hidden = false
  }

  // The grid keeps its original width even after its children have moved.
  // Measure the final card positions, including during a stack transition or
  // repeated arrow presses. Restore animation playback before the next paint.
  function footprints() {
    const moving = shelf.getAnimations({ subtree: true })
      .filter(a => ["transform", "translate", "left", "top", "bottom"].includes(a.transitionProperty))
      .map(a => [a, a.currentTime])
    try {
      for (const [a] of moving) a.currentTime = a.effect.getComputedTiming().endTime
      const shots = cards.map(card => {
        const rect = card.getBoundingClientRect()
        // Ignore the temporary hover lift when placing the handle and Reset.
        const lift = getComputedStyle(card).getPropertyValue("--lift-y")
        if (lift.endsWith("px")) rect.y -= parseFloat(lift)
        return rect
      })
      return { row: shelf.getBoundingClientRect(), handle: grip.getBoundingClientRect(), button: reset.getBoundingClientRect(), shots }
    } finally {
      for (const [a, time] of moving) a.currentTime = time
    }
  }

  function centerControls() {
    if (!shelf.classList.contains("stacked") && !cards.some(card => positions.has(card))) {
      for (const property of ["--controls-x", "--grip-bottom", "--reset-top"]) shelf.style.removeProperty(property)
      return
    }
    const { row, shots } = footprints()
    const left = Math.min(...shots.map(r => r.left))
    const right = Math.max(...shots.map(r => r.right))
    const top = Math.min(...shots.map(r => r.top))
    const bottom = Math.max(...shots.map(r => r.bottom))
    shelf.style.setProperty("--controls-x", (left + right) / 2 - row.left + "px")
    shelf.style.setProperty("--grip-bottom", row.bottom - top + "px")
    shelf.style.setProperty("--reset-top", bottom - row.top + 10 + "px")
  }

  function bounds(card, { handle, button, shots } = footprints()) {
    const current = positions.get(card) || { x: 0, y: 0 }
    const area = hero.getBoundingClientRect()
    const rects = card === grip ? [...shots, handle, button] : [shots[cards.indexOf(card)]]
    const top = hero.querySelector(".topbar").getBoundingClientRect().bottom
    return {
      ...current,
      minX: current.x + area.left + 14 - Math.min(...rects.map(r => r.left)),
      maxX: current.x + area.right - 14 - Math.max(...rects.map(r => r.right)),
      minY: current.y + top - Math.min(...rects.map(r => r.top)) + (card === grip ? 0 : handle.height),
      maxY: current.y + area.bottom - 16 - Math.max(...rects.map(r => r.bottom)) - (card === grip ? 0 : button.height + 10)
    }
  }

  function fitShelf(previousHandle) {
    const layout = footprints()
    const start = bounds(grip, layout)
    const { handle } = layout
    const x = clamp(start.x + previousHandle.left - handle.left, start.minX, start.maxX)
    const y = clamp(start.y + previousHandle.top - handle.top, start.minY, start.maxY)
    if (Math.abs(x - start.x) > .1 || Math.abs(y - start.y) > .1) move(grip, x, y)
  }

  function resetShelf() {
    if (active) finishDrag(true)
    positions.clear()
    shelf.style.removeProperty("translate")
    applyStack(false, true)
    for (const card of cards) {
      for (const property of ["--x", "--y", "--tilt", "z-index"]) card.style.removeProperty(property)
    }
    if (reset === document.activeElement) cards[0].focus({preventScroll: true})
    reset.hidden = true
    shelf.classList.remove("rearranged")
    front = 6
  }

  function finishDrag(cancelled) {
    if (!active) return
    const { card, id, moved, start } = active
    active = null
    if (card.hasPointerCapture(id)) card.releasePointerCapture(id)
    card.classList.remove("held")
    shelf.classList.remove("is-moving")
    card.style.removeProperty("--tilt")
    if (moved) {
      skipClick = card
      if (cancelled) move(card, start.x, start.y)
      if (card !== grip) centerControls()
    }
  }

  function applyStack(stacked, restoring = false) {
    const handle = restoring || !positions.size ? null : footprints().handle
    shelf.classList.toggle("stacked", stacked)
    grip.setAttribute("aria-expanded", String(!stacked))
    grip.setAttribute("aria-label", stacked ? "Spread screenshots" : "Stack screenshots")
    grip.title = stacked ? "Click to spread the screenshots" : "Drag the shelf or click to stack"
    for (const [i, card] of cards.entries()) {
      card.inert = stacked && i > 0
      const saved = positions.get(card)
      if (!saved) continue
      if (stacked) {
        for (const property of ["--x", "--y", "z-index"]) card.style.removeProperty(property)
      } else {
        card.style.setProperty("--x", saved.x + "px")
        card.style.setProperty("--y", saved.y + "px")
        card.style.zIndex = saved.layer
      }
    }
    centerControls()
    if (handle) fitShelf(handle)
  }

  for (const card of [...cards, grip]) {
    card.addEventListener("dragstart", event => event.preventDefault())
    card.addEventListener("pointerdown", event => {
      if (active || !event.isPrimary || event.button !== 0 || event.metaKey || event.ctrlKey) return
      skipClick = null
      if (card !== grip && shelf.classList.contains("stacked")) return
      active = {
        card, id: event.pointerId, start: bounds(card),
        downX: event.clientX, downY: event.clientY, previousX: event.clientX, moved: false
      }
      card.setPointerCapture(event.pointerId)
    })
    card.addEventListener("pointermove", event => {
      if (!active || event.pointerId !== active.id || card !== active.card) return
      const dx = event.clientX - active.downX, dy = event.clientY - active.downY
      if (!active.moved) {
        if (Math.hypot(dx, dy) < 5) return
        active.moved = true
        card.classList.add("held")
        if (card === grip) shelf.classList.add("is-moving")
        else card.style.zIndex = ++front
      }
      const start = active.start
      const tilt = clamp((event.clientX - active.previousX) * .18, -4, 4)
      active.previousX = event.clientX
      card.style.setProperty("--tilt", tilt + "deg")
      move(card, clamp(start.x + dx, start.minX, start.maxX), clamp(start.y + dy, start.minY, start.maxY))
    })
    for (const type of ["pointerup", "pointercancel", "lostpointercapture"]) {
      card.addEventListener(type, event => {
        if (event.pointerId === active?.id) finishDrag(type !== "pointerup")
      })
    }
    card.addEventListener("click", event => {
      if (skipClick === card && event.detail) {
        event.preventDefault()
        event.stopImmediatePropagation()
        skipClick = null
      }
    })
    card.addEventListener("keydown", event => {
      if (event.key === "Escape") return resetShelf()
      if (event.key === " ") { event.preventDefault(); card.click(); return }
      const dir = {ArrowLeft: [-1,0], ArrowRight: [1,0], ArrowUp: [0,-1], ArrowDown: [0,1]}[event.key]
      if (!dir) return
      event.preventDefault()
      if (card !== grip && shelf.classList.contains("stacked")) {
        applyStack(false)
      }
      const start = bounds(card), step = event.shiftKey ? 60 : 20
      if (card !== grip) card.style.zIndex = ++front
      move(card, clamp(start.x + dir[0] * step, start.minX, start.maxX), clamp(start.y + dir[1] * step, start.minY, start.maxY))
      if (card !== grip) centerControls()
    })
  }
  grip.addEventListener("click", () => {
    const stacked = !shelf.classList.contains("stacked")
    // Keep the whole shelf in place and restore each preview when spread.
    if (stacked) {
      for (const card of cards) {
        const saved = positions.get(card)
        if (saved) saved.layer = card.style.zIndex
      }
    }
    applyStack(stacked)
  })
  reset.addEventListener("click", resetShelf)
  window.addEventListener("blur", () => finishDrag(true))
  let previousWidth = window.innerWidth
  window.addEventListener("resize", () => {
    if (previousWidth === window.innerWidth) return
    previousWidth = window.innerWidth
    if (positions.size) resetShelf()
    else if (shelf.classList.contains("stacked")) centerControls()
  })
  document.documentElement.classList.add("enhanced")

  const field = document.querySelector("#filter")
  const clear = document.querySelector("#clear")
  const examples = document.querySelectorAll("[data-query]")
  const samples = document.querySelectorAll("[data-terms]")
  const status = document.querySelector("#search-status")
  const detail = document.querySelector(".match-detail")
  const normalize = value => value.normalize("NFD").replace(/[\u0300-\u036f]/g, "").trim().toLowerCase()
  function search() {
    const query = normalize(field.value)
    const words = query.split(/\s+/)
    // These two example phrases and their descriptions came from Still on a Mac.
    // The website filters the six supplied samples without running a model in the browser.
    const matches = []
    for (const sample of samples) {
      const {terms, example, description} = sample.dataset
      const text = normalize([terms, example, description, sample.textContent].join(" "))
      sample.hidden = !words.every(word => text.includes(word))
      if (!sample.hidden) matches.push(sample)
    }
    const count = matches.length
    const match = count === 1 && matches[0].dataset
    const excerpt = match && (match.description || match.recognized)
    detail.hidden = !excerpt
    detail.parentElement.classList.toggle("with-detail", !!excerpt)
    if (excerpt) {
      detail.querySelector("strong").textContent = match.description ? "On-device AI" : "Recognized text"
      detail.querySelector("p").textContent = excerpt
    }
    clear.hidden = !field.value
    document.querySelector(".no-matches").hidden = count !== 0
    status.textContent = count + (count === 1 ? " sample found." : " samples found.") + (excerpt ? " " + excerpt : "")
    for (const button of examples) {
      if (button.dataset.query) button.setAttribute("aria-pressed", normalize(button.dataset.query) === query)
    }
  }
  field.addEventListener("input", search)
  clear.addEventListener("click", () => { field.value = ""; search(); field.focus() })
  for (const button of examples) {
    button.addEventListener("click", () => {
      field.value = button.getAttribute("aria-pressed") === "true" ? "" : button.dataset.query
      if (!button.dataset.query) field.focus()
      search()
    })
  }
  document.querySelector(".searchbar").hidden = false
  document.querySelector(".examples").hidden = false
  search()

  if ("IntersectionObserver" in window && !matchMedia("(prefers-reduced-motion: reduce)").matches) {
    const markup = document.querySelector(".markup")
    const observer = new IntersectionObserver(entries => {
      if (entries.some(entry => entry.isIntersecting)) {
        markup.classList.remove("waiting")
        markup.classList.add("drawn")
        observer.disconnect()
      }
    }, {threshold: .30})
    markup.classList.add("waiting")
    observer.observe(markup)
  }
})()
