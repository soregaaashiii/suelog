import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

test('viewport refresh keeps the selected marker and uses updated shop data', () => {
  const source = fs.readFileSync('app/views/maps/index.html.erb', 'utf8');
  const code = source.slice(source.indexOf('function renderMarkers(shops)'), source.indexOf('function fitMarkersToBounds'));
  const removed = [];
  let moves = 0, icons = 0;
  class Marker {
    constructor(options) { this.options = options; }
    addListener(name, fn) { this[name] = fn; }
    setPosition() { moves++; }
    setIcon() { icons++; }
    setMap(value) { if (value === null) removed.push(this); }
  }
  const grouped = [];
  const markerGroups = { addMarkers(rows) { grouped.push(...rows); }, removeMarkers(rows) { rows.forEach(marker => marker.setMap(null)); }, render() {} };
  const context = { markerGroups, markers: [], map: {}, google: { maps: { Marker } }, markerIconFor: () => ({}), updateVisibleCount() {}, buildInfoHtml: shop => shop.name, infoWindow: { setContent(value) { this.content = value; }, open(options) { this.options = options; } } };
  vm.createContext(context); vm.runInContext(code, context);
  context.renderMarkers([{ id: 1, name: '店舗A', lat: 1, lng: 1 }]);
  const selected = context.markers[0]; selected.click();
  context.renderMarkers([{ id: 1, name: '店舗A更新', lat: 1, lng: 1 }, { id: 2, name: '店舗B', lat: 2, lng: 2 }]);
  assert.equal(context.markers[0], selected);
  assert.equal(context.infoWindow.options.anchor, selected);
  assert.equal(context.infoWindow.options.shouldFocus, false);
  assert.equal(removed.length, 0);
  assert.equal(moves, 0); assert.equal(icons, 0);
  selected.click(); assert.equal(context.infoWindow.content, '店舗A更新');
  context.renderMarkers([{ id: 2, name: '店舗B', lat: 2, lng: 2 }]);
  assert.deepEqual(removed, [selected]);
  assert.equal(grouped.length, 2, "retained shop pins are not recreated or re-added to clustering");
  assert.match(source, /idle", \(\) => applyFilters\(\{ preserveMarkers: true \}\)/);
});
