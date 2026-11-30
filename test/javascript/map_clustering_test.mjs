import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

class LatLng {
  constructor(lat, lng) { this.latitude = typeof lat === 'object' ? lat.lat : lat; this.longitude = typeof lat === 'object' ? lat.lng : lng; }
  lat() { return this.latitude; }
  lng() { return this.longitude; }
}
class Marker {
  constructor(options) { this.options = options; this.position = options.position; }
  getPosition() { return this.position; }
  getVisible() { return true; }
}
function library() {
  const context = {google:{maps:{LatLng,Marker,OverlayView:class {}}},console};
  vm.createContext(context);
  vm.runInContext(fs.readFileSync('vendor/javascript/markerclusterer.js','utf8'),context);
  return context.markerClusterer;
}
const pins = Array.from({length:40},(_,i)=>new Marker({position:new LatLng(34.70+i*0.00003,135.49+i*0.00003)}));

test('real clustering algorithm preserves counts, separates on zoom, and excludes filtered markers',()=>{
  const {SuperClusterAlgorithm} = library();
  const algorithm = new SuperClusterAlgorithm({radius:80,maxZoom:17});
  const calculate = (markers,zoom) => algorithm.calculate({markers,map:{getZoom:()=>zoom},mapCanvasProjection:{}}).clusters;
  const broad = calculate(pins,11);
  assert.ok(broad.length < pins.length);
  assert.equal(broad.reduce((sum,c)=>sum+c.count,0),40);
  assert.ok(broad.some(c=>c.count>1));
  const close = calculate(pins,18);
  assert.equal(close.length,40);
  assert.ok(close.every(c=>c.count===1));
  const filtered = calculate(pins.slice(0,7),11);
  assert.equal(filtered.reduce((sum,c)=>sum+c.count,0),7);
  assert.equal(calculate([],11).length,0);
});

test('group marker includes an exact count, a shop unit, and an accessible zoom instruction',()=>{
  const template = fs.readFileSync('app/views/maps/index.html.erb','utf8');
  const code = template.slice(template.indexOf('function clusterMarker('),template.indexOf('function clearMarkers()'));
  const context = {google:{maps:{Marker,Size:class {},Point:class {}}}};
  vm.createContext(context);vm.runInContext(code,context);
  const marker = context.clusterMarker({count:1234,position:new LatLng(34,135)});
  assert.match(marker.options.title,/1,234店舗.*クリックして拡大/);
  const svg = decodeURIComponent(marker.options.icon.url.split(',').slice(1).join(','));
  assert.match(svg,/>1,234</);
  assert.match(svg,/>店舗</);
  assert.match(template,/数字の丸は、近くの店舗をまとめた表示/);
});
