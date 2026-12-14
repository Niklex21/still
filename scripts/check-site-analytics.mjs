// Exercise the static site without contacting PostHog or recording test visits.
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { runInNewContext } from "node:vm"
import { randomUUID } from "node:crypto"

const source = readFileSync(new URL("../docs/analytics.js", import.meta.url), "utf8")
const site = "https://still.nikanov.me"
const clock = { now: Date.now() }
const data = new Map()
let requests = []

async function load(pathname, { origin = site, visitor = {}, storage = data, offline = false, config = { token: "test" } } = {}) {
  const handlers = {}
  const url = new URL(pathname + "?secret=private#private", origin)
  runInNewContext(source, {
    location: url,
    navigator: { userAgent: "Browser", ...visitor },
    document: {
      referrer: "https://private.example/",
      addEventListener: (name, fn) => { handlers[name] = fn }
    },
    crypto: { randomUUID },
    Date: class extends Date { static now() { return clock.now } },
    sessionStorage: {
      getItem: key => storage.get(key),
      setItem: (key, value) => storage.set(key, value)
    },
    fetch: async (target, options) => {
      assert.equal(options.credentials, "omit")
      assert.equal(options.referrerPolicy, "no-referrer")
      if (target === "/analytics.json") return { json: async () => config }
      requests.push({ target, body: JSON.parse(options.body), keepalive: options.keepalive })
      if (offline) throw new Error("Analytics blocked")
    }
  })
  await new Promise(resolve => setImmediate(resolve))
  return (download, defaultPrevented = false) => handlers.click?.({
    defaultPrevented, target: { closest: query => download && query === "a.download[href$='.dmg']" }
  })
}

for (const visitor of [{ globalPrivacyControl: true }, { doNotTrack: "1" }, { webdriver: true }, { userAgent: "OAI-SearchBot" }]) {
  await load("/", { visitor })
}
await load("/", { origin: "http://127.0.0.1:4187" })
await load("/unexpected/")
assert.equal(requests.length, 0)
assert.equal(data.size, 0)
const click = await load("/")
await click(false)
await click(true, true)
await click(true)
await load("/guide/")
await load("/compare/index.html")
assert.deepEqual(requests.map(r => r.body.event), ["$pageview", "still_web_download_click", "$pageview", "$pageview"])
assert.deepEqual(requests.map(r => r.body.properties.$pathname), ["/", "/", "/guide/", "/compare/"])
const visit = requests[0].body.properties.$session_id
assert.match(visit, /^[a-f0-9]{8}-[a-f0-9]{4}-7[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/)
for (const {target, body, keepalive} of requests) {
  assert.equal(keepalive, true)
  assert.equal(target, "https://us.i.posthog.com/i/v0/e/")
  assert.deepEqual(Object.keys(body).sort(), ["api_key", "event", "properties", "timestamp"])
  assert.deepEqual(body.properties, {
    $process_person_profile: false, $geoip_disable: true, $session_id: visit, distinct_id: "site-" + visit,
    $host: "still.nikanov.me", $pathname: body.properties.$pathname, $current_url: site + body.properties.$pathname
  })
}
clock.now += 30 * 60 * 1000
await load("/")
assert.notEqual(requests.at(-1).body.properties.$session_id, visit)
const inMemory = await load("/", { storage: null, offline: true })
await inMemory(true)
assert.equal(requests.at(-1).body.properties.$session_id, requests.at(-2).body.properties.$session_id)
const before = requests.length
const noToken = await load("/", { config: null })
await noToken(true)
assert.equal(requests.length, before)

let loadToken
const pending = new Promise(resolve => { loadToken = resolve })
const early = await load("/", { config: pending })
const download = early(true)
assert.equal(requests.length, before)
loadToken({ token: "test" })
await download
assert.deepEqual(requests.slice(before).map(r => r.body.event), ["$pageview", "still_web_download_click"])
console.log("Passed website event, privacy, session, slow configuration and blocked-storage checks.")
