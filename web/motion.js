// Orthographic projection of the native guide's 3D joints. Interpolate the
// 12 Hz samples against elapsed time, independent of screen refresh rate.
import {camera} from '../docs-site/src/components/figure3d.js'
import {icon} from './art.js'
const bones = [['hip','shoulder',.059],['hip_l','hip_r',.03],['shoulder_l','shoulder_r',.026],
  ...['l','r'].flatMap(s => [
    [`hip_${s}`,`knee_${s}`,.034], [`knee_${s}`,`ankle_${s}`,.027],
    [`heel_${s}`,`toe_${s}`,.02], [`ankle_${s}`,`heel_${s}`,.018],
    [`shoulder_${s}`,`elbow_${s}`,.026],[`elbow_${s}`,`hand_${s}`,.022]
  ])]

export function drawMotion(canvas, motions, name) {
  const clip = motions.clips[name]
  const ctx = canvas.getContext('2d')
  const toggle = canvas.parentElement.querySelector('button')
  let angle = clip.az, t = 0, last = null, handle = null, held = null
  let paused = matchMedia('(prefers-reduced-motion: reduce)').matches
  let width = 0, height = 0, zoom = 0, matrix, ox, oy
  const project = ([x,y,z]) => matrix.map(v => v[0]*x + v[1]*y + v[2]*z)
  function scale() {
    matrix = camera(angle,clip.el)
    width = canvas.clientWidth
    height = canvas.clientHeight
    const ratio = Math.min(3, devicePixelRatio || 1)
    canvas.width = width*ratio
    canvas.height = height*ratio
    ctx.setTransform(ratio,0,0,ratio,0,0)
    const points = clip.frames.flatMap(frame => motions.joints.map((_,i) => project(frame.slice(i*3,i*3+3).map(v => v/10000))))
    const x = points.map(p=>p[0]), y = points.map(p=>p[1])
    const x0 = Math.min(...x), x1 = Math.max(...x), y0 = Math.min(...y), y1 = Math.max(...y)
    zoom = Math.min(width/(x1-x0+.30),height/(y1-y0+.25))
    ox = width/2 - zoom*(x1+x0)/2
    oy = height/2 + zoom*(y0+y1)/2 + 5
    paint()
  }
  function point(v) {
    const [x,y,z] = project(v)
    return [ox+zoom*x, oy-zoom*y,z]
  }
  function paint() {
    const f = (t%clip.duration)/clip.duration*(clip.frames.length-1)
    const lo = Math.floor(f), blend = f-lo
    const v = clip.frames[lo].map((n,i)=>(n+(clip.frames[lo+1][i]-n)*blend)/10000)
    const p = Object.fromEntries(motions.joints.map((name,i)=>[name,point(v.slice(i*3,i*3+3))]))
    ctx.clearRect(0,0,width,height)
    ctx.fillStyle = '#d9e7da'
    ctx.beginPath()
    ctx.ellipse(width/2,oy,width*.30,zoom*.045,0,0,Math.PI*2)
    ctx.fill()
    const layers=[]
    for (const [x,y,z,w,h,d] of clip.props) {
      const corners = Array.from({length:8},(_,i)=>point([x+(i&1)*w,y+((i>>1)&1)*h,z+((i>>2)&1)*d-d/2]))
      const faces = [[0,2,6,4],[1,3,7,5],[0,1,5,4],[2,3,7,6],[0,1,3,2],[4,5,7,6]]
      for (const [idx,face] of faces.entries()) {
        const part = face.map(i=>corners[i])
        const wall = h > .9
        layers.push([wall ? -2 : part.reduce((s,p)=>s+p[2],0)/4, () => {
          ctx.fillStyle = wall ? '#9ccbb5' : ['#528c79','#47836c','#477562','#76b099','#326e5a','#286d54'][idx]
          ctx.beginPath()
          part.forEach(([x,y])=>ctx.lineTo(x,y))
          ctx.closePath()
          ctx.fill()
        }])
      }
    }
    const ink = '#143a32'
    for (const [a,b,r] of bones) {
      const from = p[a], to = p[b]
      layers.push([(from[2]+to[2])/2, () => {
        ctx.lineWidth = r*zoom*2
        ctx.strokeStyle = a.endsWith('_l') && b.endsWith('_l') ? '#718d83' : ink
        ctx.lineCap = 'round'
        ctx.beginPath()
        ctx.moveTo(from[0],from[1])
        ctx.lineTo(to[0],to[1])
        ctx.stroke()
      }])
    }
    layers.push([p.head[2], () => {
      ctx.fillStyle = ink
      ctx.beginPath()
      ctx.arc(p.head[0],p.head[1],.065*zoom,0,Math.PI*2)
      ctx.fill()
    }])
    layers.sort((a,b)=>a[0]-b[0]).forEach(([,draw])=>draw())
  }
  function frame(now) {
    handle = null
    if (!canvas.isConnected || paused) return
    if (last == null || now-last > 30) {
      if (last != null) t += Math.min(100, now-last)/1000
      last = now
      paint()
    }
    handle = requestAnimationFrame(frame)
  }
  function refresh() {
    toggle.innerHTML = icon(paused ? 'play' : 'stop',18)
    toggle.setAttribute('aria-label', paused ? 'Play movement' : 'Pause movement')
    if (!paused && !handle) { last = null; handle = requestAnimationFrame(frame) }
  }
  toggle.onclick = () => { paused = !paused; refresh() }
  canvas.onpointerdown = e => { held = e.clientX; canvas.setPointerCapture(e.pointerId) }
  canvas.onpointermove = e => {
    if (held == null) return
    angle = Math.max(-65,Math.min(80,angle+e.clientX-held))
    held = e.clientX
    scale()
  }
  canvas.onpointerup = canvas.onpointercancel = () => { held = null }
  canvas.onkeydown = e => {
    if (!['ArrowLeft','ArrowRight'].includes(e.key)) return
    e.preventDefault()
    angle = Math.max(-65,Math.min(80,angle+(e.key === 'ArrowLeft' ? -10 : 10)))
    scale()
  }
  const observer = new ResizeObserver(scale)
  observer.observe(canvas)
  scale()
  refresh()
  return () => { observer.disconnect(); if (handle) cancelAnimationFrame(handle) }
}
