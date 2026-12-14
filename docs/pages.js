// Native controls work without JavaScript and take over as soon as playback starts.
for (const film of document.querySelectorAll('.film')) {
  const movie = film.querySelector('video')
  const play = film.querySelector('.play')
  if (!movie?.canPlayType('video/mp4') || !play) continue
  play.hidden = movie.controls = false
  // A transcript jump or a scroll past the film should silence it. Resume only on request.
  if ('IntersectionObserver' in window) {
    const observer = new IntersectionObserver(entries => {
      if (!entries.at(-1).isIntersecting && document.pictureInPictureElement !== movie &&
          document.fullscreenElement !== movie && !movie.webkitDisplayingFullscreen) movie.pause()
    })
    observer.observe(movie)
  }
  play.addEventListener('click', async () => {
    play.hidden = movie.controls = true
    movie.focus({preventScroll: true})
    try {
      await movie.play()
    } catch {
      // The native control remains available if playback was interrupted.
      if (movie.error) {
        const fallback = movie.querySelector('a')
        if (fallback) film.replaceWith(fallback)
      }
    }
  })
}

// Only an explicit click starts the film. The link still goes to the inline player without JS.
const watch = document.querySelector('.watch')
const cinema = document.getElementById('cinema')
const reel = cinema?.querySelector('video')
if (watch && cinema?.showModal && reel?.canPlayType('video/mp4')) {
  watch.setAttribute('aria-haspopup', 'dialog')
  watch.addEventListener('click', (event) => {
    if (event.metaKey || event.ctrlKey || event.altKey || event.shiftKey) return
    event.preventDefault()
    document.querySelector('.film video')?.pause()
    cinema.classList.toggle('portrait', matchMedia(reel.querySelector('source').media).matches)
    cinema.showModal()
    // Reevaluate the media query if the device rotated between viewings.
    reel.load()
    reel.play().catch(() => { /* Native controls remain available. */ })
  })
  reel.addEventListener('loadedmetadata', () => {
    cinema.classList.toggle('portrait', reel.videoHeight > reel.videoWidth)
  })
  cinema.addEventListener('close', () => reel.pause())
  cinema.addEventListener('click', (event) => {
    if (event.target === cinema) cinema.close()
  })
  window.addEventListener('pagehide', () => { if (cinema.open) cinema.close() })
}

// Anchor links continue to work when scripting is off.
(() => {
  const links = [...document.querySelectorAll('.topics a')]
  if (!links.length) return
  const sections = links.map(link => document.getElementById(link.hash.slice(1)))
  let frame, current
  function update() {
    frame = 0
    let index = 0
    const boundary = Math.max(70, innerHeight * .28)
    sections.forEach((section, i) => {
      if (section.getBoundingClientRect().top <= boundary) index = i
    })
    if (scrollY + innerHeight >= document.documentElement.scrollHeight - 1) index = links.length - 1
    if (index === current) return
    if (current !== undefined) links[current].removeAttribute('aria-current')
    links[index].setAttribute('aria-current', 'location')
    current = index
  }
  function queue() { if (!frame) frame = requestAnimationFrame(update) }
  window.addEventListener('scroll', queue, { passive: true })
  window.addEventListener('resize', queue)
  window.addEventListener('pageshow', queue)
  update()
})()
