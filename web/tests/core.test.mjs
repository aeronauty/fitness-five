import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {day,localDate,monday,clock,stamp,journal,record,dueToday,parseValue,results,schedule,
  reminderFile,totals,weekly,available,checkCSV,previewCSV} from '../core.mjs'
const read = path => JSON.parse(readFileSync(new URL('../'+path,import.meta.url)))
const {plans,tests}=read('content.json')
const {clips,joints}=read('motion.json')
const start = day(new Date(2026, 2, 23, 12))
const create = ()=>journal(tests,start)
const [chair,reach]=tests

test('calendar through a daylight saving transition',()=>{
  assert.equal(monday(start+6),start)
  assert.equal(monday(start+7),start+7)
  assert.equal(stamp(start+7),'2026-03-30')
  for(let i=0;i<400;i++) assert.equal(day(localDate(start+i)),start+i)
  assert.equal(clock(59.3),'1:00')
  assert.equal(clock(-1),'0:00')
})
test('first checks are staggered and each retests from its last measurement',()=>{
  const j=create()
  assert.deepEqual(schedule(j,tests).map(q=>q.due-start),[0,4,8,12,16])
  assert.equal(dueToday(j,tests,start).test.id,'chair')
  assert.ok(record(j,chair,13,start+4))
  assert.equal(dueToday(j,tests,start+4),null)
  assert.equal(dueToday(j,tests,start+5).test.id,'reach')
  assert.equal(schedule(j,tests).find(q=>q.test.id==='chair').due,start+32)
  assert.ok(record(j,chair,16,start+4))
  assert.equal(results(j,'chair').length,1)
  assert.equal(results(j,'chair')[0].value,16)
  j.enabled=[]
  assert.equal(dueToday(j,tests,start+50),null)
})
test('signed distance, decimal commas, empty and out-of-range scores',()=>{
  assert.equal(parseValue(reach,'−2,5'),-2.5)
  assert.equal(parseValue(reach,'+2.5'),2.5)
  assert.equal(parseValue(reach,'0'),0)
  for(const raw of ['','3.51','Infinity','NaN','0x10','1e2','-100','99']) assert.equal(parseValue(reach,raw),null)
  for(const n of [10.5,NaN,null,-1,88,Infinity]) assert.equal(record(create(),chair,n,start),false)
})
test('defer and gentle days leave other checks available',()=>{
  const j=create()
  j.deferred.chair=start+8
  assert.equal(dueToday(j,tests,start),null)
  j.gentle=start+8
  assert.equal(dueToday(j,tests,start+8).test.id,'reach')
  j.enabled=['chair']
  assert.equal(dueToday(j,tests,start+8),null)
  assert.deepEqual(available(j,start+8).ids,['unwind'])
})
test('calendar is generic with one local reminder per day even for overdue checks',()=>{
  const text=reminderFile(create(),tests,start+90,new Date('2026-12-27T13:13:00Z'))
  const days=text.match(/^DTSTART:.+$/gm)
  assert.equal(days.length,5)
  assert.equal(new Set(days).size,5)
  assert.match(text,/DTSTAMP:20261227T131300Z/)
  assert.doesNotMatch(text,/chair|stand|ankle|metres|recording|reach/i)
  assert.ok(text.endsWith('END:VCALENDAR\r\n'))
})
test('timings, demo coverage and geometry match generated assets',()=>{
  assert.equal(plans.length,6)
  assert.equal(tests.length,5)
  for(const p of plans) {
    assert.equal(p.steps.reduce((n,s)=>n+s.seconds,0),p.minutes*60)
    for(const s of p.steps) {
      assert.ok(s.seconds>0 && s.cue && s.name)
      if(s.demo)assert.ok(clips[s.demo])
    }
  }
  for(const t of tests) {
    assert.ok(t.setup && t.steps.length && t.source.startsWith('https://'))
    if(t.demo)assert.ok(clips[t.demo])
    assert.equal(plans.find(p=>p.id===t.practice).minutes,5)
  }
  for(const c of Object.values(clips)) {
    assert.ok(c.duration>0 && c.frames.length>=12)
    assert.ok(c.frames.every(f=>f.length===3*joints.length && f.every(Number.isFinite)))
  }
})
test('review credit, recovery and week totals are based on completed steps',()=>{
  const j=create()
  const p=plans[0]
  const partial=totals(p, [0])
  assert.equal(partial.seconds,60)
  assert.equal(partial.power,0)
  const full=totals(p,p.steps.map((s,i)=>i))
  j.sessions.push({...full,id:p.id,day:start})
  assert.deepEqual(weekly(j,start).amounts,[0,1,5,1,1])
  assert.equal(available(j,start).done,true)
  assert.ok(!available(j,start+1).ids.includes('chair'))
  for(let i=1;i<6;i++)j.sessions.push({...partial,id:'unwind',day:start+i})
  assert.equal(available(j,start+6).rest,true)
  assert.deepEqual(weekly(j,start+7).amounts,[0,0,0,0,0])
})
test('CSV round trip keeps established results and validates dates and units',()=>{
  const j=create()
  record(j,chair,12,start)
  record(j,reach,-3.5,start+1)
  const csv=checkCSV(j,tests)
  const copy=previewCSV(create(),tests,csv,start+1)
  assert.deepEqual(copy.additions,j.results)
  assert.equal(previewCSV(j,tests,csv,start+1).additions.length,0)
  assert.equal(previewCSV(j,tests,csv+'2025-01-02,dead_hang,1,s\n',start+1).skipped,3)
  for(const wrong of ['2025-02-29,chair,2,stands','2025-01-11,chair,2,kg','2026-03-30,reach,2,cm',
    '2025-01-02,chair,=1,stands','2025-01-02,unknown,12,s']) {
    assert.throws(()=>previewCSV(j,tests,csv+wrong,start+1))
  }
})
