import test from "node:test"
import assert from "node:assert/strict"
import vm from "node:vm"
import { readFileSync } from "node:fs"
const source = readFileSync(new URL("../../app/views/pwa/service-worker.js", import.meta.url), "utf8")
function harness(fetcher = async () => new Response("current facts")) {
  const events = {}, writes = []
  const cache = { add: async value => writes.push(value) }
  const context = { self: { location: { origin: "https://suelog.jp" }, clients: { claim() {} }, addEventListener: (name, handler) => events[name] = handler }, caches: { open: async () => cache, keys: async () => [], match: async () => new Response("offline notice"), delete: async () => true }, URL, Response, fetch: fetcher }
  vm.runInNewContext(source, context)
  return { events, writes }
}
test("only the generic offline notice is cached; live shop responses are never cached", async () => {
  const { events, writes } = harness()
  let pending
  events.install({ waitUntil: value => pending = value }); await pending
  assert.deepEqual(writes, ["/offline.html"])
  events.fetch({ request: { url: "https://suelog.jp/shops/1", method: "GET", mode: "navigate" }, respondWith: value => pending = value })
  assert.equal(await (await pending).text(), "current facts")
  assert.deepEqual(writes, ["/offline.html"])
})
test("admin forms writes APIs and external affiliate requests are untouched", () => {
  const { events } = harness()
  for (const url of ["https://suelog.jp/panel_8m4k/shops", "https://suelog.jp/shops/1/edit", "https://suelog.jp/contact", "https://suelog.jp/affiliate_clicks", "https://affiliate.example/"]) {
    events.fetch({ request: { url, method: "GET", mode: "navigate" }, respondWith() { assert.fail(url) } })
  }
  events.fetch({ request: { url: "https://suelog.jp/shops/1", method: "POST", mode: "navigate" }, respondWith() { assert.fail("write intercepted") } })
})
test("offline uses a notice; HTTP errors are preserved rather than replaced with stale facts", async () => {
  for (const [fetcher, expected, status] of [[async () => { throw new Error("offline") }, "offline notice", 200], [async () => new Response("service unavailable", { status: 503 }), "service unavailable", 503]]) {
    const { events } = harness(fetcher); let pending
    events.fetch({ request: { url: "https://suelog.jp/", method: "GET", mode: "navigate" }, respondWith: value => pending = value })
    const response = await pending
    assert.equal(response.status, status); assert.equal(await response.text(), expected)
  }
})
