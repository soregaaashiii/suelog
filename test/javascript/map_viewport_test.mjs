import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

function harness() {
  const template = readFileSync(new URL('../../app/views/maps/index.html.erb', import.meta.url), 'utf8');
  const source = template.match(/<script>\s*([\s\S]*?)<\/script>/)[1]
    .replace(/<%=.*?%>/g, '[]')
    .replace('function renderMarkers(shops) {', 'function renderMarkers(shops) { window.markerRenderCount = (window.markerRenderCount || 0) + 1;')
    .replace('window.initMap = initMap;', 'window.initMap = initMap; window.testing = {applyFilters};');
  const nodes = new Map();
  const timers = new Map();
  const requests = [];
  let map;
  let sequence = 0;
  const renderedMarkers = [];
  class Marker {
    constructor(options) { this.options=options;this.events={};renderedMarkers.push(this); }
    setMap(map) { this.map=map; }
    addListener(name, fn) { this.events[name]=fn; }
    setPosition(position) { this.options.position=position; }
    setIcon(icon) { this.options.icon=icon; }
  }
  const point = p => ({lat:()=>p.lat, lng:()=>p.lng});
  const node = id => {
    if (!nodes.has(id)) nodes.set(id, {value:'',checked:false,style:{setProperty(){}},setAttribute(){},selectedOptions:[],events:{},addEventListener(name,fn){this.events[name]=fn;},dispatchEvent(){},textContent:'',innerHTML:''});
    return nodes.get(id);
  };
  class Bounds {
    constructor(sw, ne) {this.sw = sw; this.ne = ne;}
    getSouthWest() {return point(this.sw);}
    getNorthEast() {return point(this.ne);}
  }
  class MapMock {
    constructor(el, options) {map=this; this.options=options; this.controls={rightBottom:[]}; this.center=options.center; this.zoom=15; this.events={};}
    fitBounds(bounds) {this.bounds=bounds.getNorthEast ? bounds : new Bounds({lat:bounds.south,lng:bounds.west},{lat:bounds.north,lng:bounds.east});}
    getBounds(){return this.bounds;}
    addListener(name, fn){this.events[name]=fn;}
    getCenter(){return point(this.center);}
    getZoom(){return this.zoom;}
    setCenter(p){this.center=p;}
    setZoom(n){this.zoom=n;}
  }
  const context = {
    Event: class {constructor(type){this.type=type;}},window:{location:{search:''},addEventListener(){}},location:{search:'',href:'https://example.test/map'},
    history:{replaceState(){}},document:{getElementById:node,querySelector(){return null;},addEventListener(){}},
    navigator:{geolocation:{getCurrentPosition(ok, fail){fail();}}},
    sessionStorage:{getItem(){return null;}}, URL,URLSearchParams,AbortController,console,
    markerClusterer:{MarkerClusterer:class {clearMarkers(){} removeMarkers(){} addMarkers(){} render(){}},SuperClusterAlgorithm:class {}},
    google:{maps:{Marker,Size:class {},Point:class {},ControlPosition:{RIGHT_BOTTOM:"rightBottom"},Map:MapMock,LatLngBounds:Bounds,InfoWindow:class {},Circle:class {setMap(){}},SymbolPath:{CIRCLE:'circle'}}},
    setTimeout(fn){const id=++sequence; timers.set(id,fn);return id;},clearTimeout(id){timers.delete(id);},
    fetch(url, options) {return new Promise((resolve,reject)=>{requests.push({url,signal:options.signal,resolve,reject});});}
  };
  vm.runInNewContext(source,context);
  context.window.initMap();
  return {context,nodes,requests,renderedMarkers,get map(){return map;},
    flush(){const fn=[...timers.values()].at(-1);timers.clear();return fn?.();},
    reply(request,data={shops:[],badges:{},clusters:[],total:0}){request.resolve({ok:true,json:async()=>data});}
  };
}

test('initial view covers an 800m radius and loads only the requested bounds',async()=>{
  const h=harness();
  assert.ok(Math.abs((h.map.bounds.ne.lat-h.map.bounds.sw.lat)*111320-1600)<0.01);
  const pending=h.flush();
  const request=h.requests[0];
  assert.equal(new URL(request.url,'https://example.test').pathname,'/map.json');
  assert.ok(new URL(request.url,'https://example.test').searchParams.has('south'));
  assert.equal(new URL(request.url,"https://example.test").searchParams.get("radius"),"800");
  h.reply(request);await pending;
  assert.match(h.nodes.get('map-status').textContent,/この範囲では/);
  assert.equal(h.context.window.markerRenderCount,1);
  h.map.events.idle();await h.flush();
  assert.equal(h.requests.length,1,'same viewport is reused from the short-lived cache');
  assert.equal(h.context.window.markerRenderCount,1,'identical cached results do not redraw map pins');
});

test('movement cancels old requests and stale results cannot replace the new range',async()=>{
  const h=harness();const first=h.flush();const old=h.requests[0];
  h.map.bounds.ne.lat+=0.02;h.map.bounds.sw.lat+=0.02;
  h.map.events.idle();assert.equal(old.signal.aborted,true);
  const second=h.flush();const latest=h.requests[1];
  h.reply(latest);await second;
  const message=h.nodes.get('map-status').textContent;
  h.reply(old,{shops:[],badges:{},clusters:[],total:999});await first;
  assert.equal(h.nodes.get('map-status').textContent,message);
});

test('failed searches show retry status instead of claiming there are no stores',async()=>{
  const h=harness();const pending=h.flush();h.requests[0].reject(new Error('network'));await pending;
  assert.match(h.nodes.get('map-status').textContent,/再試行/);
});


test('keyboard or camera panning leaves the initial radius and searches the new bounds',async()=>{
  const h=harness();const first=h.flush();h.reply(h.requests[0]);await first;
  h.map.events.center_changed();
  h.map.bounds.ne.lng+=0.01;h.map.bounds.sw.lng+=0.01;
  h.map.events.idle();const next=h.flush();
  assert.equal(new URL(h.requests[1].url,'https://example.test').searchParams.has('radius'),false);
  h.reply(h.requests[1]);await next;
});

test('map exposes current location in fullscreen controls and enables gesture zoom',()=>{
  const h=harness();
  assert.equal(h.map.options.gestureHandling,'greedy');
  assert.equal(h.map.options.scrollwheel,true);
  assert.equal(h.map.controls.rightBottom[0],h.nodes.get('show-my-location-btn'));
});


test('broad view renders exact server counts and clicking a group zooms to its stores',async()=>{
  const h=harness(); h.map.zoom=10;
  const pending=h.flush();
  assert.equal(new URL(h.requests[0].url,'https://example.test').searchParams.get('zoom'),'10');
  h.reply(h.requests[0],{shops:[],quick_shops:[],badges:{},total:500,clusters:[{id:'cell',count:500,lat:34.7,lng:135.5,south:34.69,north:34.71,west:135.49,east:135.51}]});
  await pending;
  assert.equal(h.renderedMarkers.length,1);
  assert.match(h.renderedMarkers[0].options.title,/500店舗/);
  assert.equal(h.nodes.get('visible-shops-count').textContent,'500');
  assert.match(h.nodes.get('map-status').textContent,/500店舗/);
  h.renderedMarkers[0].events.click();
  assert.equal(h.map.bounds.sw.lat,34.69);
  assert.equal(h.map.bounds.ne.lng,135.51);
  h.map.events.idle();const next=h.flush();
  h.reply(h.requests[1],{shops:[],quick_shops:[],badges:{},total:0,clusters:[]});await next;
  assert.equal(h.renderedMarkers[0].map,null,'old groups are removed after filters/range change');
});


test('map search submits current input once and camera movement ignores unfinished edits', async () => {
  const h = harness();
  const initial = h.flush(); h.reply(h.requests[0]); await initial;
  h.nodes.get('map-keyword').value = '新鮮や！｜近鉄日本橋';
  h.map.bounds.ne.lat += .01;
  h.map.events.idle();
  const pan = h.flush();
  assert.equal(new URL(h.requests[1].url, 'https://example.test').searchParams.get('q'), '');
  h.reply(h.requests[1]); await pan;
  let prevented = false;
  h.nodes.get('map-search-form').events.submit({preventDefault(){prevented=true;}});
  const search = h.flush();
  const query = new URL(h.requests[2].url, 'https://example.test').searchParams;
  assert.equal(prevented, true);
  assert.equal(query.get('q'), '新鮮や！｜近鉄日本橋');
  assert.equal(query.has('radius'), false);
  h.reply(h.requests[2]); await search;
  h.nodes.get('map-keyword').value = 'まだ編集中';
  h.nodes.get('map-open-now-only').checked = true;
  h.nodes.get('map-open-now-only').events.change();
  const toggle = h.flush();
  const toggledQuery = new URL(h.requests[3].url, 'https://example.test').searchParams;
  assert.equal(toggledQuery.get('q'), '新鮮や！｜近鉄日本橋');
  assert.equal(toggledQuery.get('open_now_only'), '1');
  h.reply(h.requests[3]); await toggle;
});

test('search uses the selected area to move the camera without restricting surrounding shops', async () => {
  const h = harness();
  const initial = h.flush(); h.reply(h.requests[0]); await initial;
  h.nodes.get('map-area-id').value = '42';
  h.nodes.get('map-genre-id').value = '15';
  h.nodes.get('map-search-form').events.submit({preventDefault(){}});
  const boundsRequest = h.requests[1];
  assert.equal(new URL(boundsRequest.url, 'https://example.test').searchParams.get('area_bounds'), '1');
  assert.equal(new URL(boundsRequest.url, 'https://example.test').searchParams.get('area_id'), '42');
  const bounds = {south:35,west:139,north:35.1,east:139.1};
  h.reply(boundsRequest, {bounds});
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(h.map.bounds.sw.lat, bounds.south);
  assert.equal(h.map.bounds.ne.lng, bounds.east);
  const result = h.flush();
  const query = new URL(h.requests[2].url, 'https://example.test').searchParams;
  assert.equal(query.has('area_id'), false);
  assert.equal(query.has('area'), false);
  assert.equal(query.has('station'), false);
  assert.equal(query.get('genre_id'), '15');
  assert.equal(query.has('radius'), false);
  h.reply(h.requests[2]); await result;
});

test('choosing an area waits for search before recentering and applying current fields', async () => {
  const h = harness();
  const initial = h.flush(); h.reply(h.requests[0]); await initial;
  h.nodes.get('map-genre-id').value = '15';
  h.nodes.get('map-search-form').events.submit({preventDefault(){}});
  const search = h.flush(); h.reply(h.requests[1]); await search;
  h.nodes.get('map-genre-id').value = '99';
  h.nodes.get('map-area-id').value = '42';
  assert.equal(h.nodes.get('map-search-form').events['area-picker:selected'], undefined);
  assert.equal(h.requests.length, 2);
  assert.notEqual(h.map.center.lat, 35.73);
  h.nodes.get('map-search-form').events.submit({preventDefault(){}});
  const pending = h.requests[2];
  h.reply(pending, {kind:'station', bounds:{south:35.72,north:35.74,west:139.87,east:139.89}});
  await new Promise(resolve => setImmediate(resolve));
  assert.ok(Math.abs(h.map.center.lat - 35.73) < 1e-10);
  assert.ok(Math.abs(h.map.center.lng - 139.88) < 1e-10);
  assert.equal(h.map.zoom, 16);
  const searchArea = h.flush();
  const query = new URL(h.requests[3].url, 'https://example.test').searchParams;
  assert.equal(query.has('area_id'), false);
  assert.equal(query.has('area'), false);
  assert.equal(query.has('station'), false);
  assert.equal(query.get('genre_id'), '99');
  assert.equal(query.has('radius'), false);
  h.reply(h.requests[3]); await searchArea;
});

test('rapid area changes ignore a late response from the old selection', async () => {
  const h = harness();
  h.nodes.get('map-area-id').value = '42';
  h.nodes.get('map-search-form').events.submit({preventDefault(){}});
  const old = h.requests[0];
  h.nodes.get('map-area-id').value = '43';
  h.nodes.get('map-search-form').events.submit({preventDefault(){}});
  assert.equal(old.signal.aborted, true);
  h.reply(h.requests[1], {bounds:{south:34.7,north:34.7,west:135.5,east:135.5}});
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(h.map.center.lat, 34.7);
  assert.equal(h.map.zoom, 16);
  h.reply(old, {bounds:{south:35,north:36,west:139,east:140}});
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(h.map.center.lat, 34.7);
});

test('areas without coordinates show a clear message and allow a retry', async () => {
  const h = harness();
  h.nodes.get('map-area-id').value = '42';
  h.nodes.get('map-search-form').events.submit({preventDefault(){}});
  h.reply(h.requests[0], {bounds:null});
  await new Promise(resolve => setImmediate(resolve));
  assert.match(h.nodes.get('map-status').textContent, /位置情報/);
  h.nodes.get('map-search-form').events.submit({preventDefault(){}});
  assert.equal(h.requests.length, 2);
});

test('search recenters the same selected area again after the map has been panned', async () => {
  const h = harness();
  h.nodes.get('map-area-id').value = '42';
  h.nodes.get('map-search-form').events.submit({preventDefault(){}});
  const bounds = {south:35.7,north:35.7,west:139.8,east:139.8};
  h.reply(h.requests[0], {kind:'station',bounds});
  await new Promise(resolve => setImmediate(resolve));
  h.map.setCenter({lat:34,lng:135});
  h.nodes.get('map-search-form').events.submit({preventDefault(){}});
  assert.equal(h.requests.length, 2);
  h.reply(h.requests[1], {kind:'station',bounds});
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(h.map.center.lat,35.7);
  assert.equal(h.map.center.lng,139.8);
});
