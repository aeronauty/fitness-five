import {day,localDate,monday,clock,dateText,stamp,intervals,goals,primary,journal,validValue,parseValue,
  valueText,results,record,schedule,dueToday,available,totals,weekly,reminderFile,checkCSV,previewCSV} from './core.mjs'
import {icon,hills} from './art.js'
import {drawMotion} from './motion.js'

const $ = s => document.querySelector(s)
const main = $('#main'), modal = $('#sheet'), nav = $('nav')
const key = 'fitness-five.v1'
const root = 'ios/Fitness/Earward/'
const repo = 'https://github.com/aeronauty/fitness-five'
const feedURL = 'https://raw.githubusercontent.com/aeronauty/fitness-five/main/' + root + 'feed.json'
const safe = str => String(str).replace(/[&<>"']/g, x => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'})[x])
const json = async url => {
  const r = await fetch(url)
  if (!r.ok) throw new Error('Missing resource')
  return r.json()
}
const plan = id => plans.find(p => p.id === id)
const test = id => tests.find(t => t.id === id)
const userDate = d => localDate(d).toLocaleDateString('en-GB',{weekday:'long',day:'numeric',month:'long'})
const chip = name => `<span class="chip">${icon(name,22)}</span>`
const ctl = (action, text, cls = 'primary', id = '') =>
  `<button type="button" class="${cls}" data-do="${action}" data-id="${safe(id)}">${text}</button>`
const row = (action,id,art,title,sub,extra='') => ctl(action,
  `${chip(art)}<span class="grow"><b>${safe(title)}</b><small>${safe(sub)}</small></span>${extra}${icon('arrow',17)}`, 'row', id)
const link = (url,text) => `<a href="${safe(url)}" target="_blank" rel="noopener noreferrer">${text} ↗</a>`
const safety = 'Move at a comfortable pace. Stop if you feel pain, dizziness or unusual breathlessness.'
const shortNames = {chair:'Rise, press and balance with a steady chair and wall.',walk:'Start seated and move on to a comfortable walk.',unwind:'Loosen your shoulders, ankles and back from a chair.',
  stretch:'Easy movement and gentle stretches.', steady:'Balance practice beside a solid support.', shoulders:'A few gentle movements in a chair.'}
let plans, tests, episodes, motions, j, today = day(), tab, weekOffset = 0, choice
let pendingCSV = []
let live, testClock, toastTimeout, lastSave = '', readonly = false, inMemory = false
let stopMotion, wake, returnFocus
let audio = new Audio(), listening, lastPosition = 0, heard = 0, completed = false
const permission = () => navigator.wakeLock?.request('screen').then(lock => {
  if (live || testClock) wake = lock
  else lock.release()
}).catch(() => {})
function unwake() { wake?.release().catch(()=>{}); wake = null }
function status(text) {
  $('#status').textContent = text
  clearTimeout(toastTimeout)
  toastTimeout = setTimeout(()=> { $('#status').textContent = '' },4200)
}
function warn(text) { $('#warning').hidden = !text; $('#warning').textContent = text }
function load() {
  let raw
  try { raw = localStorage.getItem(key) }
  catch {
    inMemory = true
    warn('Browser storage is disabled. You can practise here, but this tab will forget results when closed.')
  }
  j = journal(tests,today)
  if (!raw) { save(); return }
  try {
    const value = JSON.parse(raw)
    if (value.version !== 1 || !Number.isInteger(value.start) || !intervals.includes(value.interval) ||
        !Array.isArray(value.results) || !Array.isArray(value.sessions) || !Array.isArray(value.listens) ||
        !Array.isArray(value.enabled) || !value.deferred || !value.positions ||
        !value.results.every(r=>test(r.id) && Number.isInteger(r.day) && validValue(test(r.id),r.value)) ||
        !value.sessions.every(s=>plan(s.id) && Number.isInteger(s.day) && Number.isFinite(s.seconds) && Number.isFinite(s.power) && Number.isFinite(s.cardio)) ||
        !value.listens.every(l=>Number.isInteger(l.day) && Number.isFinite(l.seconds))) throw new Error('Invalid data')
    j = value
    lastSave = raw
  } catch {
    readonly = true
    warn('This log could not be opened. It has been preserved. Download a copy or clear it in Settings.')
  }
}
function save() {
  if (inMemory) return true
  if (readonly) return false
  try {
    const raw = JSON.stringify(j)
    localStorage.setItem(key,raw)
    lastSave = raw
    return true
  } catch {
    inMemory = true
    warn('Browser storage unavailable. Changes are temporary. Download your log in Settings before leaving.')
    return false
  }
}
function refreshDay() {
  if (day() === today || live || testClock || modal.open) return
  today = day()
  choice = null
  weekOffset = 0
  render()
}
function heading(title,sub,action='') {
  return `<div class="section-title"><div><h1>${title}</h1>${sub?`<p>${sub}</p>`:''}</div>${action}</div>`
}
function pageIntro() {
  const name = available(j,today)
  const {done,rest,easy,strength,ids} = name
  const p = plan(ids.includes(choice) ? choice : ids[0])
  const latest = j.sessions.filter(s=>s.day === today && primary.includes(s.id)).at(-1)
  const why = easy ? 'You chose a gentle day.' : strength ? 'A change of pace after strength work.' :
    p?.id === 'chair' ? 'Work on strength, balance and flexibility.' : p ? shortNames[p.id] : ''
  const hero = `<section class="hero sky0">${hills()}<div>
    <div class="eyebrow">${done ? 'In your log' : rest ? 'Six days of practice' : 'Today’s workout'}</div>
    <h2>${done?'Session complete':rest?'Rest day':safe(p.name)}</h2>
    <p>${done ? safe(plan(latest.id).name)+' · '+clock(latest.seconds) : rest ? 'Leave today free for recovery.' : why}</p>
    ${p?`<div class="detail">${icon('clock',18)} ${p.minutes} min <i></i> ${p.steps.length} steps</div>
    <div class="actions">${ctl('start',icon('play',18)+'Start workout', 'bright',p.id)}${ctl('choose','Change','glass')}</div>`:
    `<div class="actions">${done?'<a class="bright" href="#week">View week '+icon('right',18)+'</a>':ctl('practice','See short practices','bright')}</div>`}
    </div></section>`
  return heading('Today',userDate(today))+
    `<div class="main-grid"><div class="stack">${hero}
    <article class="card plan-list"><div class="between"><h2>${p?'Your session':'Take five'}</h2>
    ${p ? ctl('overview','All steps '+icon('arrow',14),'text',p.id):''}</div>
    ${p?blockRows(p):practices()}
    ${p?`<small class="fine">${safety}</small>`:''}</article>
    </div><aside class="stack">
    ${checkCard()}
    <section class="card"><div class="between"><h2>This week</h2><a class="text" href="#week">Details ${icon('arrow',14)}</a></div>
    ${progress(today,true)}</section>
    ${p?`<article class="card"><h2>Take five</h2>${row('overview',easy?'shoulders':'stretch','stretch',easy?'Shoulder break':'Five-minute reset','5 min · Guided practice')}
    ${j.mindful?episodeRow(episodes[0],0):''}</article>`:''}
    </aside></div>`
}
function blockRows(p) {
  const blocks = new Map()
  p.steps.forEach((s,i) => {
    if (!blocks.has(s.block)) blocks.set(s.block,{i,seconds:0,count:0})
    const b = blocks.get(s.block)
    b.seconds += s.seconds
    b.count++
  })
  return [...blocks].map(([title,b],idx)=>ctl('block',
    `<span class="num">${String(idx+1).padStart(2,'0')}</span><span class="grow"><b>${safe(title)}</b></span>
     <small>${b.seconds/60} min</small>${icon('arrow',17)}`,'row',p.id+'/'+b.i)).join('')
}
function practices() {
  const all = j.gentle === today ? [plan('shoulders')] : plans.filter(p=>p.minutes===5)
  return all.map(p=>row('overview',p.id,p.id,p.name,`5 min · ${shortNames[p.id]}`)).join('')
}
function checkCard() {
  const next = dueToday(j,tests,today)
  const first = schedule(j,tests)[0]
  const done = j.results.some(r=>r.day === today)
  const title = next ? next.test.name : done ? 'Checked in today' : first ? 'Up next' : 'Rotation paused'
  const extra = first ? `${first.test.name} · ${dateText(Math.max(today+1,first.due))}` : 'Pick the checks you want to repeat.'
  return `<article class="card check-card">
    <div class="eyebrow">${icon('checks',18)} Longevity check-in</div>
    <h2>${safe(title)}</h2><p>${next ? safe(next.test.focus)+(next.last?' · Ready to repeat':' · First measurement'):safe(extra)}</p>
    ${next?`<div class="actions">${ctl('check','Open check-in '+icon('right',17),'primary',next.test.id)}
     ${ctl('defer','Try another day','text',next.test.id)}</div>`:
     first ? '<a href="#checks" class="text">View check-ins '+icon('arrow',15)+'</a>' : ctl('rotation','Choose tests','primary')}
    </article>`
}
function progress(d,compact=false) {
  const {list,minutes,amounts} = weekly(j,d)
  const start = monday(d)
  const days = Array.from({length:7},(_,i)=> {
    const n=start+i, completed=list.some(s=>s.day===n)
    return `<span class="${completed?'logged ':''}${n===today?'now':''}" aria-label="${dateText(n)}${completed?', trained':''}">${'MTWTFSS'[i]}<em>${completed?icon('tick',16):localDate(n).getDate()}</em></span>`
  }).join('')
  return `<div class="weekly ${compact?'compact':''}">
    ${compact?'':`<h2 class="big">${minutes} active minutes</h2>`}
    <div class="days">${days}</div>
    ${goals.map(([title,target,unit,pic],i)=>`<div class="goal g${i}">
      <div class="between"><span>${icon(pic,17)}${title}</span><small>${amounts[i]} of ${target} ${unit}</small></div>
      <progress aria-label="${title}" value="${Math.min(amounts[i],target)}" max="${target}"></progress></div>`).join('')}</div>`
}

function pageChecks() {
  const active = schedule(j,tests)
  const other = tests.filter(t=>!j.enabled.includes(t.id) && results(j,t.id).length)
  function checkRow(t,due,last) {
    return row('check',t.id,t.id,t.name,last ? `${valueText(t,last.value)} · ${dateText(last.day)}` : t.focus,
      due == null ? '' : `<span class="tag">${due <= today?'Due':dateText(due)}</span>`)
  }
  return heading('Check-ins','Compare how you move over time.',ctl('rotation','Tests & reminders','secondary'))+
    `<div class="main-grid"><div class="stack">${checkCard()}
    ${active.length?`<section class="card"><h2>Your rotation</h2><p>Repeat every ${j.interval/7} weeks. Keep the conditions similar each time.</p>
    ${active.map(({test:t,due,last})=>checkRow(t,due,last)).join('')}</section>`:''}
    ${other.length?`<section class="card"><h2>Past checks</h2>${other.map(t=>checkRow(t,null,results(j,t.id).at(-1))).join('')}</section>`:''}
    </div><aside class="stack"><section class="card"><h2>Between checks</h2>${practices()}</section>
    <section class="card quiet"><h2>How to read your results</h2><p>These are measures of everyday function. They can’t diagnose illness or predict lifespan. A single day may vary. Look for changes across several checks.</p>
    <p>Every check is optional. Skip any that feel unsafe.</p>${ctl('about','Training safely '+icon('arrow',15),'text')}</section></aside></div>`
}
function pageWeek() {
  const d=today+weekOffset*7
  const {list}=weekly(j,d)
  const start=monday(d)
  const listens=j.listens.filter(l=>l.day>=start && l.day<=start+6)
  const scores=j.results.filter(r=>r.day>=start && r.day<=start+6)
  return heading(weekOffset?'Past weeks':'This week',`${dateText(start)} – ${dateText(start+6,true)}`,
    `<div class="actions"><button aria-label="Previous week" class="round" data-do="back-week">${icon('left')}</button>
      <button aria-label="Next week" class="round" data-do="next-week" ${weekOffset===0?'disabled':''}>${icon('right')}</button></div>`)+
    `<div class="main-grid"><section class="card pine">${progress(d)}
    <p class="fine">These are starter goals. Increase your activity gradually, at a pace that suits you. Count only the rises you did with control.</p></section>
    <aside class="stack"><section class="card"><h2>Training log</h2>
    ${list.length?list.slice().reverse().map(s=>`<div class="row">${chip(s.id)}<span class="grow"><b>${safe(plan(s.id).name)}</b><small>${dateText(s.day)} · ${clock(s.seconds)}</small></span>${ctl('remove-session','Undo','text',j.sessions.indexOf(s))}</div>`).join(''):
    '<p>Finish a guided session and confirm what you did to see it here.</p><a class="text" href="#today">Go to Today '+icon('right',18)+'</a>'}</section>
    ${scores.length?`<section class="card"><h2>Check-ins</h2>${scores.slice().reverse().map(r=>row('check',r.id,r.id,test(r.id).name,dateText(r.day)+' · '+valueText(test(r.id),r.value))).join('')}</section>`:''}
    ${j.mindful && listens.length?`<section class="card"><h2>Moments of calm</h2><p>${clock(listens.reduce((sum,l)=>sum+l.seconds,0))} listened across ${listens.length} recording${listens.length===1?'':'s'}.</p></section>`:''}
    <article class="card"><h2>Take five</h2>${practices()}</article></aside></div>`
}
function episodeRow(e,i) {
  return row('episode',i,'pause',e.title,`Earward · ${e.seconds/60} min`)
}
function pagePause() {
  return heading('Pause','Three guided Earward recordings. Settle somewhere safe and still.')+
  `<div class="cards">${episodes.map((e,i)=>`<article class="episode card">
    <div class="cover sky${i+1}">${hills(i+1)}<div class="eyebrow">Earward / ${e.seconds/60} min</div>
      <h2>${safe(e.title)}</h2><small>${safe(e.voice.label)}</small></div>
    <p>${safe(e.subtitle)}</p>
    ${ctl('episode',icon('play',18)+(Number(j.positions[e.id])>0?'Resume':'Listen')+' & read','primary',i)}
    </article>`).join('')}</div>
    <section class="card quiet about-bar"><div><h2>Take Earward with you</h2>
      <p>These sessions use designed, synthetic voices. Keep your eyes open if you like. Stop if you feel uneasy. Never use them while driving.</p>
      <p>${link(feedURL,'Earward feed')} · ${link(repo+'/releases/latest','Episode downloads')}</p></div>
      ${ctl('cache',icon('download',19)+'Keep audio offline','secondary')}</section>`
}
function render() {
  const tabs = {today:'Today',checks:'Check-ins',week:'Week',...(j.mindful?{pause:'Pause'}:{})}
  const hash = location.hash.slice(1)
  tab = Object.hasOwn(tabs,hash) ? hash : 'today'
  document.title = tabs[tab]+' · Fitness Five'
  nav.innerHTML = Object.entries(tabs).map(([id,title])=>
    `<a href="#${id}" ${tab===id?'aria-current="page"':''}>${icon(id)}${title}</a>`).join('')
  main.innerHTML = ({today:pageIntro,checks:pageChecks,week:pageWeek,pause:pagePause})[tab]()
}
function cancelTimers() {
  if (live) clearInterval(live.interval)
  if (testClock) clearInterval(testClock.interval)
  testClock = live = null
  unwake()
  if ('speechSynthesis' in window && speaking) { speechSynthesis.cancel(); speaking=false }
}
function close() {
  cancelTimers()
  stopMotion?.()
  stopMotion = null
  if (modal.open) modal.close()
  modal.innerHTML = ''
  if (returnFocus?.isConnected) returnFocus.focus({preventScroll:true})
  returnFocus = null
  refreshDay()
}
function sheet(title,content,action='close',cls='') {
  stopMotion?.()
  stopMotion = null
  if (!modal.open) returnFocus = document.activeElement
  modal.className = cls
  modal.innerHTML = `<div class="sheet-head"><h2 id="modal-heading" tabindex="-1">${safe(title)}</h2>
    <button aria-label="Close" type="button" class="round" data-do="${action}">${icon('close')}</button></div>
    <div class="sheet-body">${content}</div>`
  if (!modal.open) modal.showModal()
  modal.scrollTop = 0
  $('#modal-heading').focus({preventScroll:true})
  const canvas = $('dialog canvas')
  if (canvas) stopMotion = drawMotion(canvas,motions,canvas.dataset.motion)
}
function demo(id,name) {
  if (!id || !motions?.clips[id]) return ''
  return `<div class="demo"><canvas data-motion="${id}" tabindex="0" aria-label="${safe(name)} demonstration. Drag or use arrow keys to rotate."></canvas>
    <button type="button" class="round" aria-label="Pause movement"></button><span>Drag to rotate</span></div>`
}
function choose() {
  const {ids,easy,strength}=available(j,today)
  sheet('Choose today’s workout',`<label class="switch"><input id="gentle" type="checkbox" ${easy?'checked':''}>Take it easy on my legs</label>
    <p>${easy?'Keep things seated today. Skip any uncomfortable movement.':strength?'Give your legs a break from yesterday’s strength work.':'Choose an option for today. Rest whenever you need to.'}</p>
    ${ids.map(id=>row('choose-one',id,id,plan(id).name,`${plan(id).minutes} min · ${shortNames[id]}`)).join('')}
    <small>Shorter practices are available in Check-ins.</small>`)
}
function overview(p,start=null) {
  const selected = start == null ? p.steps : p.steps.filter(s=>s.block===p.steps[start].block)
  const heading = start == null ? p.name : p.steps[start].block
  const availableNow = !primary.includes(p.id) || available(j,today).ids.includes(p.id)
  sheet(heading,`<p>${p.minutes} min in the full session · ${safe(shortNames[p.id])}</p>
    ${selected.map(s=>`<details class="step"><summary>${safe(s.name)}<small>${clock(s.seconds)}</small></summary>
      <p>${safe(s.cue)}</p><p class="fine">${safe(s.safety)}</p>
      ${s.demo?ctl('demo','Show movement '+icon('arrow',14),'text',p.id+'/'+p.steps.indexOf(s)):''}</details>`).join('')}
    <p class="fine">${safety}</p>
    ${availableNow?ctl('start',icon('play',18)+`Start ${p.minutes} minutes`,'primary full',p.id):''}`)
}

function history(t) {
  const values = results(j,t.id)
  if (!values.length) return ''
  const recent = values.slice(-12)
  const last = recent.at(-1), change = last.value - recent.at(-2)?.value
  const lo = Math.min(...recent.map(r=>r.value)), hi = Math.max(...recent.map(r=>r.value))
  const points = recent.map(r=>[6+288*(r.day-recent[0].day)/Math.max(1,last.day-recent[0].day),
    hi === lo ? 43 : 76 - ((r.value-lo)/(hi-lo))*66])
  const chart = recent.length < 2 ? '' : `<svg class="trend" viewBox="0 0 300 86" role="img" aria-label="Recent check-in history. See all results below.">
    <path d="M5 10H295 M5 43H295 M5 76H295" fill="none" stroke="currentColor" opacity=".14"/>
    <polyline fill="none" stroke="currentColor" stroke-width="2.5" points="${points.map(v=>v.join(',')).join(' ')}"/>
    ${points.map(([x,y])=>`<circle cx="${x}" cy="${y}" r="4" fill="currentColor"/>`).join('')}</svg>`
  return `<section class="inset">
    <div class="between"><div><small>Latest · ${dateText(last.day)}</small><h3>${valueText(t,last.value)}</h3></div>
    ${recent.length>1?`<div><small>Change since last</small><h3>${valueText(t,change,true)}</h3></div>`:''}</div>${chart}
    <details><summary>All results (${values.length})</summary>${values.slice().reverse().map(r=>
      `<div class="row"><span class="grow">${dateText(r.day,true)}</span><b>${valueText(t,r.value)}</b>${ctl('remove-result','Delete','text danger',t.id+'/'+r.day)}</div>`).join('')}</details>
    </section>`
}
function showCheck(t,{use,accepted=false}={}) {
  const cur=results(j,t.id).find(r=>r.day === today)
  const next=schedule(j,tests).find(c=>c.test.id === t.id)
  const hint = j.gentle === today && t.id !=='reach' ? 'You picked a gentle day. Consider deferring this check.' : ''
  sheet(t.name,`<div class="eyebrow">${safe(t.focus)}</div>
    ${accepted?`<div class="success">${icon('tick')} Saved today${next?' · Repeat '+dateText(next.due):''}</div>`:''}
    ${history(t)}
    ${hint?`<p>${hint}</p>`:''}
    <h3>Set up safely</h3><p>${safe(t.setup)}</p><small>${safety} It’s fine to skip this check.</small>
    <h3>How to measure</h3><ol>${t.steps.map(s=>`<li>${safe(s)}</li>`).join('')}</ol>
    ${demo(t.demo,t.name)}
    ${t.limit?ctl('test-timer',icon('clock')+'Open timer','primary full',t.id):''}
    <form id="score" data-id="${t.id}" novalidate>
      <label for="result">Result in ${t.unit}</label><small>${safe(t.hint)}</small>
      <div class="input-set">${t.id==='reach'?ctl('negate','±','round'):''}
      <input id="result" type="text" inputmode="${t.step<1?'decimal':'numeric'}" autocomplete="off" maxlength="8"
        required aria-describedby="result-message" value="${use ?? cur?.value ?? ''}">
      <button class="primary" type="submit">${cur?'Update result':'Save result'}</button></div>
      <small role="alert" class="danger" id="result-message"></small>
    </form>
    ${next && next.due <= today && !cur?ctl('defer','Defer for three days','text',t.id):''}
    <h3>Between checks</h3>${row('overview',j.gentle === today?'shoulders':t.practice,'stretch',
      plan(j.gentle === today?'shoulders':t.practice).name,'5 min · Guided practice')}
    <small>${safe(t.reason)} ${link(t.source,'Background')}</small>
    ${accepted?ctl('close','Done','primary full'):''}`)
  if (use !== undefined) $('#result').focus()
}
let speaking = false
function spoken(s) {
  if (!testClock?.voice || !window.speechSynthesis) return
  const voice = speechSynthesis.getVoices().find(v=>v.localService && v.lang.startsWith('en'))
  if (!voice) return
  const cue = new SpeechSynthesisUtterance(s)
  cue.voice = voice
  speaking = true
  speechSynthesis.speak(cue)
}
function testTimer(t) {
  audio.pause()
  cancelTimers()
  const hasVoice = window.speechSynthesis?.getVoices().some(v=>v.localService && v.lang.startsWith('en'))
  sheet('Test timer',`<h3>${safe(t.name)}</h3>
    <p>Place the phone where you or a helper can see it. There’s a five-second lead-in. Stop at any discomfort.</p>
    <div class="timecard"><div class="eyebrow" id="phase" role="status">Ready</div>
      <strong id="remaining">${clock(t.limit)}</strong>
      <progress id="test-progress" aria-label="Time elapsed" max="${t.limit}" value="0"></progress></div>
    ${hasVoice?'<label class="switch"><input type="checkbox" checked id="voice">Spoken start and stop</label>':''}
    <div id="timing">${ctl('begin-test',icon('play',18)+'Start timer','primary full',t.id)}</div>
    ${ctl('check','Back to check-in','text full',t.id)}`)
}
function beginTest(t) {
  if (testClock) return
  testClock = {t, start:performance.now()+5000, voice:$('#voice')?.checked, running:false}
  if ($('#voice')) $('#voice').closest('label').hidden = true
  $('#phase').textContent = 'Get ready'
  $('#timing').innerHTML = ctl('test-timer','Cancel timer','secondary full',t.id)
  permission()
  const tick = () => {
    const timer = testClock
    if (!timer) return
    const elapsed = (performance.now()-timer.start)/1000
    if (elapsed < 0) { $('#remaining').textContent = Math.ceil(-elapsed); return }
    if (!timer.running) {
      timer.running = true
      spoken('Go')
      $('#phase').textContent = t.hold ? 'Elapsed' : 'Remaining'
      if (t.hold) $('#timing').innerHTML = ctl('stop-test','Stop timer','primary full')
    }
    $('#test-progress').value = elapsed
    $('#remaining').textContent = t.hold ? elapsed.toFixed(1)+' s' : clock(t.limit-elapsed)
    if (elapsed >= t.limit) finishTest()
  }
  testClock.interval = setInterval(tick,50)
  tick()
}
function finishTest() {
  const timer = testClock
  if (!timer || !timer.running) return
  const {t,start} = timer
  clearInterval(timer.interval)
  spoken('Stop')
  unwake()
  const elapsed = Math.min(t.limit, Math.max(0, performance.now()-start)/1000)
  testClock = null
  $('#phase').textContent = 'Stopped'
  $('#remaining').textContent = t.hold ? elapsed.toFixed(1)+' s' : '0:00'
  $('#timing').innerHTML = (t.hold ? `<p>Repeat on the other side. Compare the best times and use the shorter one. Edit before saving.</p>
    ${ctl('use-time','Use this time','primary full',t.id+'/'+elapsed.toFixed(1))}` : ctl('check','Enter result','primary full',t.id))+
    ctl('test-timer','Reset','text full',t.id)
}
function rotation() {
  sheet('Tests & reminders',`<p>Choose the checks you want to repeat. The first round is spaced out. Each result starts a fresh interval for that check.</p>
    <label class="between">Repeat every <select id="interval">
     ${intervals.map(i=>`<option value="${i}" ${j.interval===i?'selected':''}>${i/7} weeks</option>`).join('')}</select></label>
    <div>${tests.map(t=>`<label class="switch"><input type="checkbox" data-enable="${t.id}" ${j.enabled.includes(t.id)?'checked':''}>${safe(t.name)}</label>`).join('')}</div>
    <h3>Calendar reminders</h3><p>Download the next round at 9 am local time. Each reminder says “Fitness Five check-in”. Import the file into a calendar of your choice. Changes here won’t update imported events.</p>
    <button id="calendar" class="secondary full" data-do="calendar" ${j.enabled.length?'':'disabled'}>${icon('download',19)}Download reminders</button>
    ${ctl('close','Done','primary full')}`)
}

function startSession(p) {
  if (!p || (primary.includes(p.id) && !available(j,today).ids.includes(p.id))) {
    close(); render()
    status('Choose an available session for today.')
    return
  }
  audio.pause()
  cancelTimers()
  live = {plan:p, day:today, i:0, elapsed:0, last:performance.now(), paused:false, covered:new Set(), reviewing:false}
  live.interval = setInterval(runWorkout,200)
  permission()
  movement()
}
function movement() {
  const {plan:p,i,paused} = live
  const s = p.steps[i]
  sheet(p.name,`<div class="between"><div class="eyebrow">${safe(s.block)}</div><small>${i+1} / ${p.steps.length}</small></div>
    <div class="movement" role="status"><h3>${safe(s.name)}</h3><p>${safe(s.cue)}</p></div>
    <div class="between"><strong class="big" id="step-time"></strong><small>${paused?'Paused':'Remaining'}</small></div>
    <progress id="step-progress" aria-label="Step progress" max="${s.seconds}" value="${live.elapsed}"></progress>
    <div class="actions pair">${ctl('pause',icon(paused?'play':'stop',18)+(paused?'Resume':'Pause'),'primary')}
    ${ctl('next',icon('next',17)+(i===p.steps.length-1?'Finish':'Next'),'secondary')}</div>
    ${s.demo?demo(s.demo,s.name):''}
    <small>${safe(s.safety)} ${safety}</small>
    ${i+1<p.steps.length?`<div class="inset"><small>Up next</small>${safe(p.steps[i+1].name)}</div>`:''}
    ${ctl('review','End and review','text full')}`,'review','session')
  updateClock()
}
function updateClock() {
  const current=live.plan.steps[live.i]
  $('#step-time').textContent = clock(current.seconds-live.elapsed)
  $('#step-progress').value = live.elapsed
}
function runWorkout() {
  if (!live || live.reviewing || live.paused) return
  const now=performance.now()
  live.elapsed += Math.max(0,now-live.last)/1000
  live.last = now
  if (live.elapsed >= live.plan.steps[live.i].seconds) {
    live.covered.add(live.i)
    nextStep()
  } else updateClock()
}
function nextStep() {
  if (!live || live.reviewing) return
  if (live.i === live.plan.steps.length-1) { review(); return }
  live.i++
  live.elapsed = 0
  live.last = performance.now()
  movement()
}
function pauseWorkout() {
  if (!live || live.reviewing) return
  live.paused = !live.paused
  live.last = performance.now()
  movement()
}
function review() {
  if (!live) return
  live.reviewing=true
  unwake()
  const {plan:p,covered}=live
  const hasRises = p.steps.some(s=>s.mode==='power')
  sheet('Review session',`<h3>${safe(p.name)}</h3><p>Check what you completed. Skipped steps start unticked.</p>
    <button class="secondary full" data-do="all-steps">I completed the full plan</button>
    <div>${p.steps.map((s,i)=>`<label class="switch">
      <input type="checkbox" class="did-step" value="${i}" ${covered.has(i)?'checked':''}>
      <span class="grow">${safe(s.name)}</span><small>${clock(s.seconds)}</small></label>`).join('')}</div>
    ${hasRises?`<label class="between" id="rises">Controlled chair rises<select>${[0,1,2,3,4,5].map(n=>`<option ${n===5?'selected':''}>${n}</option>`).join('')}</select></label>`:''}
    ${ctl('save-workout','Save session','primary full')+ctl('resume','Back to timer','secondary full')+ctl('discard','Discard session','text danger full')}`,'resume')
  describeWork()
}
const checkedSteps = () => [...modal.querySelectorAll('.did-step:checked')].map(e=>Number(e.value))
function describeWork() {
  const log = totals(live.plan,checkedSteps())
  const saveButton=$('button[data-do="save-workout"]')
  saveButton.disabled = log.seconds<=0 || readonly
  saveButton.textContent = log.seconds ? 'Save '+clock(log.seconds)+' of activity' : 'Select completed steps'
  if ($('#rises')) $('#rises').hidden = !log.power
}
function saveSession() {
  if (!live?.reviewing || readonly) return
  const log = totals(live.plan,checkedSteps())
  if (!log.seconds) return
  if (log.power) log.power=Number($('#rises select').value)
  j.sessions.push({...log,day:live.day,id:live.plan.id})
  const saved = save()
  close()
  render()
  if (saved) status('Session added to your week.')
}
function resumeSession() {
  if (!live) return
  live.reviewing=false
  live.paused=true
  live.covered=new Set(checkedSteps())
  if (live.elapsed>=live.plan.steps[live.i].seconds) live.elapsed=0
  permission()
  movement()
}

function audioPosition() {
  if (!listening || completed || readonly || !Number.isFinite(audio.currentTime)) return
  j.positions[listening.id]=audio.currentTime
  save()
}
function stopAudio() {
  audio.pause()
  audioPosition()
  listening=null
  completed=false
  heard=lastPosition=0
  audio.removeAttribute('src')
  audio.load()
  $('#player').innerHTML=''
}
function episode(index,play=true) {
  const e=episodes[index]
  if (!e || !j.mindful) return
  if (listening?.id !== e.id) {
    stopAudio()
    listening = e
    audio.src = root+e.audio
    lastPosition = Math.max(0,Math.min(e.seconds-1,Number(j.positions[e.id])||0))
    audio.currentTime=lastPosition
  }
  const lines=e.transcript.split('\n\n')
  sheet('Earward',`<div class="cover sky${index+1}">${hills(index+1)}
    <div class="eyebrow">Earward / ${e.seconds/60} min</div>
    <h2>${safe(e.title)}</h2><small>${safe(e.voice.label)}</small></div>
    <input id="seek" type="range" min="0" max="${e.seconds}" step=".1" value="${audio.currentTime}" aria-label="Recording position">
    <div class="between"><small id="now"></small><small>${clock(e.seconds)}</small></div>
    <div class="transport">${ctl('rewind','−15 s','round')+ctl('toggle-audio',icon('play'),'primary')+ctl('forward','+15 s','round')}</div>
    <p id="spoken" aria-live="off"></p>
    <small id="playback-issue" role="status"></small>
    <details><summary>Full transcript</summary>${lines.map((l,i)=>ctl('cue',safe(l),'transcript',i)).join('')}</details>
    <small>Choose a paragraph to listen from there. Stay still somewhere safe. Please stop if you feel uncomfortable.</small>
    ${link(repo+'/releases/latest/download/'+e.audio.replace('.m4a','.earward'),'Download Earward episode')}`,'close','listening')
  $('#seek').oninput=e=>seek(Number(e.target.value))
  updateAudio()
  if (play && audio.paused) playAudio()
}
function playAudio() {
  if (!listening) return
  if (completed) { audio.currentTime = lastPosition = 0; completed = false }
  audio.play().catch(() => {
    if ($('#playback-issue')) $('#playback-issue').textContent='Audio unavailable. The full transcript is below.'
  })
}
function seek(time) {
  if (!listening || !Number.isFinite(time)) return
  completed=false
  audio.currentTime = lastPosition = Math.max(0, Math.min(time,listening.seconds-.1))
  audioPosition()
  updateAudio()
}
function updateAudio() {
  if (!listening) return
  const el=$('dialog [data-do="toggle-audio"]')
  const label=audio.paused?'Play recording':'Pause recording'
  if (el) {
    el.innerHTML = icon(audio.paused?'play':'stop')
    el.setAttribute('aria-label',label)
    $('#now').textContent=clock(Math.floor(audio.currentTime))
    $('#seek').value=audio.currentTime
    const idx=listening.cues.findLastIndex(time=>time<=audio.currentTime)
    const line=completed?'Finished. Take a moment before you get up.':listening.transcript.split('\n\n')[Math.max(0,idx)]
    if ($('#spoken').textContent !== line) $('#spoken').textContent=line
  }
  if ($('#player').dataset.state !== label+listening.id || !$('#player').children.length) {
    $('#player').dataset.state=label+listening.id
    $('#player').innerHTML=`<div class="mini"><button aria-label="${label}" data-do="toggle-audio" class="round">${icon(audio.paused?'play':'stop',18)}</button>
     ${ctl('return-audio',safe(listening.title),'text grow')}
     <button class="round" data-do="close-audio" aria-label="Stop listening">${icon('close',18)}</button></div>`
  }
}
audio.addEventListener('timeupdate',()=>{
  if (!listening || completed) return
  const diff=audio.currentTime-lastPosition
  if (diff>0 && diff<3) heard+=diff
  lastPosition=audio.currentTime
  if (Math.abs((Number(j.positions[listening.id])||0)-lastPosition)>=5) audioPosition()
  updateAudio()
})
audio.addEventListener('pause',()=>{audioPosition(); updateAudio()})
audio.addEventListener('play',updateAudio)
audio.addEventListener('ended',()=>{
  if (!listening || completed) return
  completed=true
  delete j.positions[listening.id]
  if (heard>=1) j.listens.push({day:day(),seconds:Math.min(listening.seconds,Math.round(heard))})
  heard=0
  save()
  updateAudio()
  render()
})

function settings() {
  sheet('Settings',`<label class="switch"><input type="checkbox" id="mindful" ${j.mindful?'checked':''}>Earward meditations</label>
    ${row('rotation','','checks','Tests & reminders',`Repeat every ${j.interval/7} weeks`)}
    <h3>On this device</h3>
    <p>Workouts, results, preferences and playback progress are stored in this browser. They don’t sync with the iPhone app. Clearing browser data will remove your log.</p>
    <p>Download a copy before switching devices. Keep it private, as it includes your measurements.</p>
    ${ctl('export',icon('download',18)+'Download my log (JSON)','secondary full')}
    ${ctl('export-checks','Export check-ins (CSV)','secondary full')}
    <label class="file">Import a check-in CSV <input id="import-checks" type="file" accept=".csv,text/csv"></label>
    <small id="import-message" role="status">Exchange starter checks with the iPhone app. Existing results take priority.</small>
    ${ctl('erase','Erase local data','text danger full')}
    ${row('about','','info','Using this app','Install, safety and sources')}`)
}
function about() {
  sheet('Using this app',`<h3>Make Fitness Five your own</h3>
    <p>Save this site to your home screen using your browser’s Share or Install menu. Once the guide is cached, it works offline. On Pause, choose “Keep audio offline” to include the recordings.</p>
    <p>The web edition offers six starter sessions and five repeatable checks. The open-source iPhone app adds advanced training, optional Health and Watch features and an optional paid assistant using your own DeepSeek account. No account or payment is required here.</p>
    <h3>Training safely</h3>
    <p>For general adult fitness. Start gently. Check the floor, chair and supports. Skip anything that feels unsafe. Get advice from a qualified professional if you have health concerns or are returning after illness or injury.</p>
    <p>${safety} Seek urgent help for chest pain, fainting or severe breathing difficulty.</p>
    <p>Weekly goals and repeat intervals are adjustable training ideas. Home observations can help you compare your own performance. They cannot diagnose illness or predict lifespan.</p>
    <h3>Further reading</h3>
    <p>${link('https://www.nhs.uk/live-well/exercise/strength-exercises/','NHS strength exercises')} · ${link('https://www.nhs.uk/live-well/exercise/balance-exercises/','Balance')} · ${link('https://www.nhs.uk/live-well/exercise/flexibility-exercises/','Flexibility')}</p>
    <p>${link('https://www.nccih.nih.gov/health/meditation-and-mindfulness-effectiveness-and-safety','NCCIH on meditation and mindfulness')}</p>
    <p>${link(repo,'Source and iPhone build instructions')} · ${link(repo+'/blob/main/PRIVACY.md','Privacy policy')}</p>`)
}
function download(text,filename,mime) {
  const blob = new Blob([text],{type:mime})
  const url=URL.createObjectURL(blob)
  const a=document.createElement('a')
  a.href=url
  a.download=filename
  a.click()
  setTimeout(()=>URL.revokeObjectURL(url),2000)
}
async function cacheAudio(btn) {
  if (!('caches' in window) || !navigator.serviceWorker) {
    status('Offline storage isn’t available in this browser.')
    return
  }
  btn.disabled = true
  try {
    await Promise.race([navigator.serviceWorker.ready,new Promise((_,no)=>setTimeout(()=>no(new Error('No worker')),10000))])
    const cache = await caches.open('fitness-five-audio-v1')
    for (const [i,e] of episodes.entries()) {
      btn.textContent=`Saving ${i+1} of ${episodes.length}…`
      const url = new URL(root+e.audio,location.href)
      const r = await fetch(url)
      if (!r.ok) throw new Error('Audio unavailable')
      const data = await r.clone().arrayBuffer()
      const hash = new Uint8Array(await crypto.subtle.digest('SHA-256',data))
      if (data.byteLength!==e.audioBytes || [...hash].map(n=>n.toString(16).padStart(2,'0')).join('')!==e.audioSHA256) {
        throw new Error('Incorrect recording')
      }
      await cache.put(url,r)
    }
    btn.textContent='Audio saved offline'
    status('All three recordings are available offline.')
  } catch {
    btn.disabled=false
    btn.textContent='Try saving again'
    status('Couldn’t save every recording. Check your connection and free space.')
  }
}
function confirm(title,body,action,id='',label='Remove') {
  sheet(title,`<p>${safe(body)}</p><div class="actions pair">${ctl('close','Cancel','secondary')+ctl(action,label,'primary red',id)}</div>`)
}
function erase() {
  stopAudio()
  try { localStorage.removeItem(key) } catch {}
  if ('caches' in window) caches.delete('fitness-five-audio-v1').catch(()=>{})
  readonly = false
  lastSave = ''
  today = day()
  j = journal(tests,today)
  choice = null
  warn('')
  save()
  close()
  render()
  status('Started a fresh local log.')
}
document.addEventListener('click',e=>{
  const button = e.target.closest('button[data-do]')
  if (!button || button.disabled) return
  const {do:action,id=''}=button.dataset
  const [name,index]=id.split('/')
  switch(action) {
    case 'close': close(); break
    case 'settings': settings(); break
    case 'about': about(); break
    case 'choose': choose(); break
    case 'choose-one': choice=id; close(); render(); break
    case 'overview': overview(plan(id)); break
    case 'block': overview(plan(name),Number(index)); break
    case 'practice': sheet('Take five',practices()); break
    case 'demo': {
      const s=plan(name).steps[Number(index)]
      sheet(s.name,`${demo(s.demo,s.name)}<p>${safe(s.cue)}</p><small>${safe(s.safety)}</small>${ctl('overview','Back to session','secondary full',name)}`)
      break
    }
    case 'start': startSession(plan(id)); break
    case 'pause': pauseWorkout(); break
    case 'next': nextStep(); break
    case 'review': review(); break
    case 'resume': resumeSession(); break
    case 'all-steps': modal.querySelectorAll('.did-step').forEach(e=>e.checked=true); describeWork(); break
    case 'save-workout': saveSession(); break
    case 'discard': close(); status('Session discarded.'); break
    case 'check': cancelTimers(); showCheck(test(id)); break
    case 'test-timer': testTimer(test(id)); break
    case 'begin-test': beginTest(test(id)); break
    case 'stop-test': finishTest(); break
    case 'use-time': showCheck(test(name),{use:Number(index)}); break
    case 'negate': {
      const field = $('#result')
      field.value = field.value.startsWith('-') ? field.value.slice(1) : '-'+field.value.replace(/^\+/,'')
      field.focus()
      break
    }
    case 'defer':
      j.deferred[id]=today+3
      save(); close(); render()
      status('Deferred until '+dateText(today+3)+'.')
      break
    case 'back-week': weekOffset--; render(); break
    case 'next-week': weekOffset=Math.min(0,weekOffset+1); render(); break
    case 'rotation': rotation(); break
    case 'calendar': download(reminderFile(j,tests,today,new Date()),'fitness-five.ics','text/calendar'); break
    case 'remove-session': confirm('Remove this session?','This will update your weekly totals.', 'delete-session', id); break
    case 'delete-session': j.sessions.splice(Number(id),1); save(); close(); render(); break
    case 'remove-result': confirm('Delete this result?','This changes your history and the date of the next check.', 'delete-result',id,'Delete'); break
    case 'delete-result':
      j.results=j.results.filter(r=>r.id!==name || r.day!==Number(index))
      save(); render(); showCheck(test(name)); break
    case 'episode': episode(Number(id)); break
    case 'toggle-audio': if (audio.paused) playAudio(); else audio.pause(); break
    case 'return-audio': episode(episodes.indexOf(listening),false); break
    case 'close-audio': stopAudio(); render(); break
    case 'forward': seek(audio.currentTime+15); break
    case 'rewind': seek(audio.currentTime-15); break
    case 'cue': seek(listening.cues[Number(id)]); playAudio(); break
    case 'cache': cacheAudio(button); break
    case 'export-checks': download(checkCSV(j,tests),'fitness-five-checks.csv','text/csv'); break
    case 'import-checks':
      if (!readonly) { j.results.push(...pendingCSV); pendingCSV=[]; save(); close(); render(); status('Check-ins imported.') }
      break
    case 'export': download(readonly?localStorage.getItem(key):JSON.stringify(j,null,2),`fitness-five-${stamp(today)}.json`,'application/json'); break
    case 'erase': confirm('Erase browser data?','This permanently clears your results, progress, preferences and saved audio in this browser. Imported calendar events are unchanged.', 'confirm-erase', '', 'Erase'); break
    case 'confirm-erase': erase(); break
  }
})
modal.addEventListener('change',async e=>{
  const field = e.target
  if (field.id === 'import-checks' && field.files.length) {
    try {
      if (readonly) throw new Error('The local log is read-only.')
      const file=field.files[0]
      if (file.size>=2*1024*1024) throw new Error('Choose a file smaller than 2 MB.')
      const source=await file.text()
      if (!field.isConnected) return
      const {additions,skipped}=previewCSV(j,tests,source,today)
      if (!additions.length) throw new Error('No new starter results. Existing readings are unchanged.')
      pendingCSV=additions
      confirm('Import '+additions.length+' new results?', 'Retest dates will reflect your history. Existing and advanced entries skipped — '+skipped+'.', 'import-checks','','Import')
    } catch (error) {
      if ($('#import-message')) $('#import-message').textContent=error.message
      field.value=''
    }
    return
  }
  if (field.matches('.did-step')) { describeWork(); return }
  if (field.id === 'gentle') { j.gentle=field.checked ? today : null; choice=null; choose() }
  else if (field.id === 'interval') j.interval=Number(field.value)
  else if (field.id === 'mindful') {
    j.mindful=field.checked
    if (!j.mindful) {
      stopAudio()
      if (tab==='pause') historyReplace('today')
    }
  } else if (field.dataset.enable) {
    const id=field.dataset.enable
    j.enabled=field.checked?[...new Set([...j.enabled,id])]:j.enabled.filter(existing=>existing!==id)
    $('#calendar').disabled = !j.enabled.length
  } else return
  save(); render()
})
modal.addEventListener('submit',e=>{
  e.preventDefault()
  if (e.target.id!=='score') return
  const t = test(e.target.dataset.id)
  const input = $('#result')
  if (readonly) { $('#result-message').textContent='Log unavailable. Save a copy or clear it in Settings.'; return }
  const value = parseValue(t,input.value)
  if (value==null || !record(j,t,value,today)) {
    $('#result-message').textContent = `Enter ${t.lower} to ${t.upper} ${t.unit}. ${t.hint}`
    input.setAttribute('aria-invalid','true')
    input.focus()
    return
  }
  const accepted = save()
  render(); showCheck(t,{accepted})
})
modal.addEventListener('cancel',e=>{
  e.preventDefault()
  if (live) { live.reviewing ? resumeSession() : review() }
  else close()
})
modal.addEventListener('click',e=>{
  if (e.target!==modal || live || testClock) return
  const rect=modal.getBoundingClientRect()
  if (e.clientX<rect.left || e.clientX>rect.right || e.clientY<rect.top || e.clientY>rect.bottom) close()
})
function historyReplace(id) { window.history.replaceState(null,'','#'+id) }
window.addEventListener('hashchange',()=>{
  if (!j) return
  if (live) { historyReplace(tab); review(); return }
  close()
  weekOffset=0
  render()
  scrollTo(0,0)
  main.focus({preventScroll:true})
})
window.addEventListener('pagehide',audioPosition)
document.addEventListener('visibilitychange',()=>{
  if (!j) return
  if (document.hidden) {
    audioPosition()
    if (live && !live.reviewing && !live.paused) pauseWorkout()
    if (testClock) testTimer(testClock.t)
  } else refreshDay()
})
window.addEventListener('storage',e=>{
  if (!j || e.key!==key || e.newValue===lastSave) return
  if (modal.open || listening) {
    readonly=true
    warn('The log changed in another tab. Reload this one before saving further changes.')
  } else { load(); render() }
})
async function init() {
  const [content,feed,figures]=await Promise.all([json('web/content.json'),json(root+'feed.json'),json('web/motion.json')])
  plans=content.plans
  tests=content.tests
  episodes=feed.episodes
  motions=figures
  load()
  render()
  setInterval(refreshDay,30000)
  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.register('./sw.js').catch(()=>warn('Offline installation is unavailable. The app still works online.'))
  }
}
init().catch(()=>{
  main.innerHTML='<h1>Fitness Five</h1><p>Couldn’t load the guides. Check your connection and reload. For a local copy, start a web server from the project directory.</p>'
})
