// Only the production site sends events. Keep the interactive demos private.
(() => {
  const origin = "https://still.nikanov.me"
  const path = location.pathname.replace(/index\.html$/, "")
  if (location.origin !== origin || !["/", "/guide/", "/compare/"].includes(path)) return
  if (navigator.globalPrivacyControl || navigator.doNotTrack === "1" || navigator.webdriver ||
      /bot\b|crawler|spider|headlesschrome|lighthouse|prerender/i.test(navigator.userAgent)) return

  // Group pages in one tab for 30 minutes of inactivity at most. Never set
  // a cookie, cross-tab ID, or anything that can be joined to the Mac app.
  const key = "still.web.visit"
  let visit
  function session(now) {
    try { visit = JSON.parse(sessionStorage.getItem(key)) || visit } catch {}
    if (!visit || !/^[\da-f]{8}-[\da-f]{4}-7[\da-f]{3}-[89ab][\da-f]{3}-[\da-f]{12}$/.test(visit.id)
        || !(now >= visit.last && now - visit.last < 1800000 && now - visit.start < 86400000)) {
      // PostHog session IDs use UUIDv7 (48-bit start time plus random bits).
      const time = now.toString(16).padStart(12, "0")
      visit = { id: time.slice(0, 8) + "-" + time.slice(8) + "-7" + crypto.randomUUID().slice(15), start: now }
    }
    visit.last = now
    try { sessionStorage.setItem(key, JSON.stringify(visit)) } catch {}
    return visit.id
  }

  function start() {
    if (!crypto.randomUUID) return
    // Listen immediately, including clicks while the public token is loading.
    const config = fetch("/analytics.json", { credentials: "omit", referrerPolicy: "no-referrer" })
      .then(response => response.json()).catch(() => null)
    async function count(event) {
      const token = (await config)?.token
      if (!token) return
      const now = Date.now()
      const id = session(now)
      const properties = {
        distinct_id: "site-" + id, $session_id: id, $process_person_profile: false, $geoip_disable: true,
        $host: location.hostname, $pathname: path, $current_url: origin + path
      }
      // No referrer, query string, link text, search input, or image data.
      fetch("https://us.i.posthog.com/i/v0/e/", {
        method: "POST", credentials: "omit", referrerPolicy: "no-referrer", keepalive: true,
        body: JSON.stringify({ api_key: token, event, properties, timestamp: new Date(now).toISOString() })
      }).catch(() => {})
    }
    count("$pageview")
    document.addEventListener("click", event => {
      if (!event.defaultPrevented && event.target.closest?.("a.download[href$='.dmg']")) {
        return count("still_web_download_click")
      }
    })
  }
  if (document.prerendering) document.addEventListener("prerenderingchange", start, { once: true })
  else start()
})()
