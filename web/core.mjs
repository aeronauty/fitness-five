// Civil-day indices keep a repeat interval stable through DST changes.
const msDay = 86400000
export function day(now = new Date()) {
  return Math.round(Date.UTC(now.getFullYear(), now.getMonth(), now.getDate()) / msDay)
}
export function localDate(n) {
  const utc = new Date(n * msDay)
  return new Date(utc.getUTCFullYear(), utc.getUTCMonth(), utc.getUTCDate(), 12)
}
export const monday = n => n - ((n + 3) % 7 + 7) % 7
export const clock = seconds => {
  const n = Math.max(0, Math.ceil(seconds))
  return `${Math.floor(n/60)}:${String(n%60).padStart(2, '0')}`
}
export const dateText = (n, year = false) => localDate(n).toLocaleDateString('en-GB',
  {day: 'numeric', month: 'short', year: year ? 'numeric' : undefined})
export const stamp = n => new Date(n * msDay).toISOString().slice(0, 10)
export const intervals = [14, 28, 42, 56]
export const goals = [
  ['Cardio', 60, 'min', 'pulse'], ['Strength', 2, 'days', 'weight'], ['Power', 10, 'rises', 'bolt'],
  ['Mobility', 5, 'days', 'move'], ['Stretching', 5, 'days', 'stretch']
]
export const primary = ['chair','walk','unwind']
export function journal(tests, today) {
  return {version: 1, start: today, interval: 28, enabled: tests.map(t => t.id), deferred: {},
    results: [], sessions: [], listens: [], positions: {}, mindful: true, gentle: null}
}
export function validValue(test, n) {
  return Number.isFinite(n) && n >= test.lower && n <= test.upper &&
    Math.abs(n / test.step - Math.round(n / test.step)) < 1e-6
}
export function parseValue(test, text) {
  const s = String(text).trim().replace('−', '-').replace(',', '.')
  if (!/^[+-]?(?:\d+|\d*\.\d+)$/.test(s)) return null
  const n = Number(s)
  return validValue(test, n) ? n : null
}
export function valueText(test, n, signed = false) {
  const prefix = n > 0 && (signed || test.id === 'reach') ? '+' : ''
  return `${prefix}${Number(n.toFixed(1))} ${test.unit}`
}
export function results(j, id) {
  return j.results.filter(r => r.id === id).sort((a,b) => a.day - b.day)
}
export function record(j, t, value, today) {
  if (!validValue(t, value)) return false
  j.results = j.results.filter(r => r.day !== today || r.id !== t.id)
  j.results.push({id:t.id, day:today, value})
  delete j.deferred[t.id]
  return true
}
export function schedule(j, tests) {
  return tests.map((test, i) => {
    const last = results(j, test.id).at(-1)
    const next = last ? last.day + j.interval : j.start + i * Math.floor(j.interval / 6)
    return {test, last, due:Math.max(next, j.deferred[test.id] ?? next)}
  }).filter(c => j.enabled.includes(c.test.id)).sort((a,b) => a.due - b.due)
}
export function dueToday(j, tests, today) {
  if (j.results.some(r => r.day === today)) return null
  return schedule(j, tests).find(c => c.due <= today && (j.gentle !== today || c.test.id === 'reach')) ?? null
}
export function available(j, today) {
  const training = j.sessions.filter(s => primary.includes(s.id))
  const recent = new Set(training.map(s => s.day))
  const done = recent.has(today)
  const rest = [1,2,3,4,5,6].every(i => recent.has(today-i))
  const easy = j.gentle === today
  const strength = training.some(s => s.id === 'chair' && s.day === today - 1)
  let ids = done || rest ? [] : easy ? ['unwind'] : strength ? ['walk', 'unwind'] : [...primary]
  const since = monday(today)
  const activities = training.filter(s => s.day >= since && s.day <= today)
  const count = id => activities.filter(s => s.id === id).length
  if (ids.length > 1) {
    if (count('chair') >= 2 && count('walk') < 3) ids = ['walk', ...ids.filter(id => id !== 'walk')]
    if (count('walk') >= 3 && count('chair') >= 2) ids = ['unwind', ...ids.filter(id => id !== 'unwind')]
  }
  return {ids, done, rest, easy, strength}
}

// The guide's cursor can advance when steps are skipped. Credit comes only
// from completed exercises, which the user confirms in the review screen.
export function totals(plan, covered) {
  const modes = {cardio_easy:0, strength:0, power:0, mobility:0, stretch:0}
  let seconds = 0
  plan.steps.forEach((s,i) => {
    if (!covered.includes(i)) return
    seconds += s.seconds
    modes[s.mode] += s.seconds
  })
  return {seconds, cardio:modes.cardio_easy/60, strength:modes.strength > 0, power:modes.power ? 5 : 0,
    mobility:modes.mobility > 0, stretch:modes.stretch > 0}
}
export function weekly(j, today) {
  const start = monday(today)
  const list = j.sessions.filter(s => s.day >= start && s.day < start+7)
  const days = key => new Set(list.filter(s => s[key]).map(s => s.day)).size
  const sum = key => list.reduce((n, s) => n+s[key], 0)
  return {list, minutes:Math.round(sum('seconds') / 60), amounts:[Math.round(sum('cardio')), days('strength'),
    sum('power'), days('mobility'), days('stretch')]}
}

export function reminderFile(j, tests, today, created) {
  const formatted = n => stamp(n).replaceAll('-', '')
  const lines = ['BEGIN:VCALENDAR','VERSION:2.0','PRODID:-//Fitness Five//Check-ins//EN','CALSCALE:GREGORIAN']
  let next = today + 1
  for (const {due} of schedule(j, tests)) {
    const at = Math.max(next, due)
    next = at + 1
    lines.push('BEGIN:VEVENT', `UID:fitness-five-${formatted(at)}@fitness-five.local`,
      `DTSTAMP:${created.toISOString().replaceAll(/[-:]/g,'').slice(0,15)}Z`,
      `DTSTART:${formatted(at)}T090000`, `DTEND:${formatted(at)}T090500`,
      'SUMMARY:Fitness Five check-in', 'TRANSP:TRANSPARENT',
      'BEGIN:VALARM','TRIGGER:PT0S','ACTION:DISPLAY','DESCRIPTION:Fitness Five check-in','END:VALARM','END:VEVENT')
  }
  lines.push('END:VCALENDAR','')
  return lines.join('\r\n')
}


export function checkCSV(j,tests) {
  const format = ['date,check_id,value,unit']
  const all = [...j.results].sort((a,b)=>a.day-b.day || a.id.localeCompare(b.id))
  for (const r of all) {
    const test = tests.find(t=>t.id===r.id)
    if (test && validValue(test,r.value)) format.push([stamp(r.day),test.id,r.value,test.unit].join(','))
  }
  return format.join('\r\n')+'\r\n'
}
// A native log may also contain optional advanced tests. Keep those in
// the original file and preview only the five supported checks here.
export function previewCSV(j,tests,source,today) {
  const lines=source.replace(/^\uFEFF/,'').split(/\r\n|\r|\n/)
  if (lines.shift()!=='date,check_id,value,unit') throw new Error('Choose a Fitness Five check-in CSV.')
  const seen=new Set(j.results.map(r=>r.id+'/'+r.day))
  const additions=[]
  let skipped=0
  for (const [index,line] of lines.entries()) {
    if (!line) continue
    const [date,id,raw,unit,...extra]=line.split(',')
    const fail=()=>{throw new Error(`Check line ${index+2}. Dates, units and values must match the test.`)}
    if (extra.length || !/^\d{4}-\d{2}-\d{2}$/.test(date) || !unit) fail()
    const d = Date.parse(date+'T00:00:00Z')/msDay
    if (!Number.isInteger(d) || d>today || date<'1900-01-01' || stamp(d)!==date) fail()
    const check = tests.find(t=>t.id===id)
    if (!check && ['wall_sit','dead_hang','sit_rise','push_ups','broad_jump'].includes(id)) { skipped++; continue }
    if (!check || unit!==check.unit) fail()
    const value = parseValue(check,raw)
    if (value==null) fail()
    const key = id+'/'+d
    if (!seen.has(key)) { additions.push({id,day:d,value}); seen.add(key) }
    else skipped++
  }
  return {additions,skipped}
}
