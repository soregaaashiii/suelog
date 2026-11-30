// Original Suelog pictograms: a shared 24px grid and rounded gold linework.
const drawings = {
  drinks: [['path', {d:'M6 3h5v3l2 4v10H4V10l2-4V3Zm0 3h5M4 13h9M17 11h5v5a2.5 2.5 0 0 1-5 0v-5Zm0 3h5'}]],
  japanese: [['path', {d:'m3 5 18-2M3 8l18-2M5 15c0-4 14-4 14 0v5H5v-5Zm0 0c3 2 11 2 14 0M10 12v8M14 12v8'}]],
  meat: [['path', {d:'M5 6c4-4 14-2 15 4s-3 11-8 10S1 11 5 6Z'}], ['path', {d:'m8 8 2 2m3-2 2 2M6 12l2 2m3-1 2 2m3-2 2 2'}]],
  western: [['path', {d:'M5 17a7 7 0 0 1 14 0H5Zm-1 3h16M12 8V6m-1 0h2M2 5v5m2-5v5M2 8h2M3 10v10M22 5v15m0-15c-3 2-3 7 0 7'}]],
  chinese: [['path', {d:'M3 17c0-6 5-11 9-11s9 5 9 11c-5 4-13 4-18 0Zm0 0h18M7 9l2 4m3-7v6m5-3-2 4'}]],
  asian: [['path', {d:'M3 14h18c-1 5-4 7-9 7s-8-2-9-7Zm2-3c0-3 7-3 7 0m0 0c0-4 7-4 7 0M5 17h14M8 3v2m4-3v3m4-2v2'}]],
  noodles: [['path', {d:'m5 3 16 2M5 6l16 2M3 13h18c-1 5-4 7-9 7s-8-2-9-7Zm5-5v7m4-6v6m4-5v5M9 22h6'}]],
  hotpot: [['path', {d:'M5 11h14v6a4 4 0 0 1-4 4H9a4 4 0 0 1-4-4v-6Zm-2 0h18M5 14H2v3h3m14-3h3v3h-3M8 3c-2 2 2 3 0 5m4-5c-2 2 2 3 0 5m4-5c-2 2 2 3 0 5'}]],
  casual: [['path', {d:'M4 13h16c-1 5-4 7-8 7s-7-2-8-7Zm2-3c-1-2 1-4 3-3 0-4 6-4 6 0 3-1 5 2 3 4M8 22h8M9 10h.1M13 8h.1M15 11h.1'}]],
  cafe: [['path', {d:'M4 10h13v6a4 4 0 0 1-4 4H8a4 4 0 0 1-4-4v-6Zm13 1h2a3 3 0 0 1 0 6h-2M2 23h19M8 2c-3 2 3 3 0 5m5-5c-3 2 3 3 0 5'}]],
  night: [['path', {d:'M3 5h18l-9 10-9-10Zm3 3h12M12 15v6m-4 1h8M17 2l-4 8'}]],
  other: [['rect', {x:8,y:2,width:8,height:13,rx:4}], ['path', {d:'M5 11v2a7 7 0 0 0 14 0v-2M12 20v2m-4 0h8M9 6h6M9 9h6'}]]
}

export function genreIcon(key) {
  const ns = 'http://www.w3.org/2000/svg'
  const svg = document.createElementNS(ns, 'svg')
  const attributes = {viewBox:'0 0 24 24',width:'24',height:'24',fill:'none',stroke:'currentColor','stroke-width':'1.5','stroke-linecap':'round','stroke-linejoin':'round','aria-hidden':'true',focusable:'false',class:'genre-choice-icon'}
  Object.entries(attributes).forEach(([name,value]) => svg.setAttribute(name,value))
  for (const [tag, attrs] of (Object.hasOwn(drawings, key) ? drawings[key] : drawings.other)) {
    const shape = document.createElementNS(ns,tag)
    Object.entries(attrs).forEach(([name,value]) => shape.setAttribute(name,value))
    svg.append(shape)
  }
  return svg
}
