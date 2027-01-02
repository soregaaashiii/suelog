import test from "node:test"
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
const source = readFileSync(new URL("../../app/javascript/visit_memory.js", import.meta.url), "utf8")
const memory = await import(`data:text/javascript;base64,${Buffer.from(source).toString("base64")}`)
const origin = "https://suelog.jp", now = Date.now()
const storage = data => ({ getItem: () => JSON.stringify(data), setItem() {} })

test("only bounded identifiers survive; old browsing history and arbitrary stored facts are dropped", () => {
  const data = memory.read(storage({ favorites: Array.from({ length: 60 }, (_, id) => ({ id: id + 1, at: now, name: "stale fact" })), history: [{ id: 1, at: 1 }, { id: 2, at: now }, { id: 2, at: now }] }), now, origin)
  assert.equal(data.favorites.length, 50)
  assert.deepEqual(data.favorites[0], { id: 1, at: now })
  assert.deepEqual(data.history, [{ id: 2, at: now }])
})
test("storage denial and corruption never break the search page", () => {
  const denied = { getItem() { throw new Error("denied") }, setItem() { throw new Error("denied") } }
  assert.deepEqual(memory.read(denied, now, origin), memory.empty())
  assert.equal(memory.write(memory.empty(), denied), false)
  assert.deepEqual(memory.read({ getItem: () => "not json" }, now, origin), memory.empty())
})
test("saved search navigation cannot become script execution an external redirect or an admin link", () => {
  for (const path of ["javascript:alert(1)", "https://other.example/", "/panel_8m4k/shops", "/shops/1/edit", "/areas/../../panel_8m4k", "//other.example/"]) assert.equal(memory.safeSearch(path, origin), null)
  assert.equal(memory.safeSearch("/?q=hello&area_node_id=12", origin), "/?q=hello&area_node_id=12")
  assert.equal(memory.safeSearch("/stations/esaka/genre/cafe", origin), "/stations/esaka/genre/cafe")
})
