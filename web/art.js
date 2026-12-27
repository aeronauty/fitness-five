// Small, original outline icons with a shared 24-unit grid.
const paths = {
  today:'M12 2v2m0 16v2M2 12h2m16 0h2M4.9 4.9l1.5 1.5m11.2 11.2 1.5 1.5m-14.2 0 1.5-1.5M17.6 6.4l1.5-1.5 M17 12a5 5 0 1 1-10 0 5 5 0 1 1 10 0',
  checks:'M4 3v17h17M7 14l4-5 4 3 6-7m-5 0h5v5',
  week:'M5 5h14q2 0 2 2v12q0 2-2 2H5q-2 0-2-2V7q0-2 2-2zM3 10h18M8 3v4m8-4v4M8 14h.1m3.9 0h.1m3.9 0h.1M8 17.5h.1m3.9 0h.1',
  pause:'M2 10v4m4-8v13m4-16v18m4-13v8m4-12v15m4-9v4',
  play:'M7 4l13 8-13 8z', stop:'M8 5v14m8-14v14', arrow:'M9 5l7 7-7 7', right:'M3 12h17m-6-6 6 6-6 6',
  left:'M21 12H4m6-6-6 6 6 6', close:'M6 6l12 12M6 18 18 6', tick:'M4 13l5 5 11-12',
  chair:'M6 21v-7m12 7v-7M6 14H4v-3h16v3H6M7 11 6 3h12l-1 8',
  walk:'M17 4a1.6 1.6 0 1 1-3.2 0 1.6 1.6 0 0 1 3.2 0M5 12l3-4 5-1 3 5h4M13 7l-3 7 5 3 1 5M10 14l-2 4-5 2',
  reach:'M4 14 15 3l6 6L9 21l-6-6 1-1zM8 10l3 3m0-6 2 2m1-5 3 3M5 13l2 2',
  pulse:'M2 12h5l3-9 4 18 3-9h5', weight:'M3 8v8m3-11v14M6 12h12m0-7v14m3-11v8M1 12h2m18 0h2',
  bolt:'M14 2 4 14h7l-1 8 10-12h-7z', move:'M14 4a2 2 0 1 1-4 0 2 2 0 0 1 4 0M3 7l9 3 9-3M12 10v4l-5 7m5-7 5 7',
  stretch:'M6 20l5-8 7 8M11 12l4-5m-8 2 8-2 6 3M14 3a1.5 1.5 0 1 1-3 0 1.5 1.5 0 1 1 3 0',
  ankle:'M8 3v8l-3 5q-2 5 2 5h12q4-2 0-5l-6-4V3m-6 9h6',
  clock:'M12 7v5l3 2M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0',
  lock:'M6 10V7a6 6 0 0 1 12 0v3M5 10h14q1 0 1 2v7q0 2-2 2H6q-2 0-2-2v-7q0-2 1-2M12 14v3',
  download:'M12 3v12m-5-5 5 5 5-5M4 15v5h16v-5', next:'M5 5l10 7-10 7zM19 5v14',
  rotate:'M4 10V4m0 6h6M4 10a8.6 8.6 0 1 1 1 7',
  info:'M12 11v6m0-10v.1M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0'
}
const alias = {one_leg_stand:'move',unwind:'stretch',steady:'move',shoulders:'stretch'}
export function icon(name, size = 21) {
  const shape = paths[alias[name] || name] || paths.today
  return `<svg aria-hidden="true" width="${size}" height="${size}" viewBox="0 0 24 24" fill="${name==='play'?'currentColor':'none'}" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><path d="${shape}"/></svg>`
}

// Five hills. The palette and light change with the episode.
export function hills(variant=0) {
  const colors = [
    ['#dcffa6','#438d76','#2d7763','#225f54','#184f46','#103f38'],
    ['#cfceff','#737bb6','#596695','#475484','#3a4576','#30375d'],
    ['#ffd188','#cb715e','#b25a50','#974942','#79393e','#582f37'],
    ['#91f1cb','#598fa4','#43788b','#306277','#205165','#153d4b']
  ][variant%4]
  const x = variant % 2 ? 304 : 334
  return `<svg class="hills" viewBox="0 0 500 350" preserveAspectRatio="xMaxYMid slice" aria-hidden="true">
    <g fill="none" stroke="${colors[0]}" stroke-width="1.2" stroke-opacity=".23">
      ${[73,89,105,121].map(r=>`<circle cx="${x}" cy="111" r="${r}"/>`).join('')}
    </g>
    <circle cx="${x}" cy="111" r="57" fill="${colors[0]}"/>
    ${colors.slice(1).map((c,i) => {
      const offset= i * 41
      return `<path fill="${c}" stroke="${colors[0]}" stroke-opacity=".23" d="M-5 ${255 + offset}
       C190 ${353+offset-i*23} 275 ${45+offset+i*9} 510 ${84+offset+Math.cos(i+variant)*26}V550H-5Z"/>`
    }).join('')}
    </svg>`
}
