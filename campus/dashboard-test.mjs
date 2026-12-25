// The numbers of the dashboard: the app's outlook rule, matching totals and safe CSV.
import assert from 'node:assert/strict';
import {outlook,register,summary,monday,csv} from './dashboard/attendance.js';
const m=x=>x.split('');
for(let p=0;p<=30;p++)for(let a=0;a<=30;a++)if(p+a){
  const o=outlook([...'P'.repeat(p),...'A'.repeat(a)],75),n=p+a,fine=(h,t)=>h*100>=75*t;
  if(o.level==='low')assert(fine(p+o.needed,n+o.needed)&&!fine(p+o.needed-1,n+o.needed-1));
  else assert(fine(p,n+o.spare)&&!fine(p,n+o.spare+1));
}
// The same examples as test/outlook_test.dart.
assert.deepEqual(['PPPPPPPPPPPPAPAA','AAPPPPPPPPPPPPPP'].map(x=>outlook(m(x),75).level),['risk','ok']);
assert.equal(outlook(m('PPA'),60).level,'ok');assert.equal(outlook(m('EUPLE'),75).total,2);assert.equal(outlook(m('PA'),100).needed,null);
assert.equal(monday('2026-12-06'),'2026-11-30');assert.equal(monday('2026-12-07'),'2026-12-07');
const j=JSON.stringify,ses=(id,date,marks,closed=1)=>['sessions/'+id,j({id,cid:'c',date,start:'09:00',closed,ids:['x','y'],marks:Object.fromEntries(Object.entries(marks).map(([k,v])=>[k,{v}]))})];
const r=register('t','T',{prefs:j({target:75}),'courses/c':j({id:'c',ids:['x','y'],name:'Maths',section:'A',batch:'SP24-BAI'}),'courses/old':j({id:'old',ids:[],archived:true}),
  'people/x':j({id:'x',name:'X',roll:'1',face:[[1]]}),'people/y':j({id:'y',name:'Y',roll:'2'}),...Object.fromEntries([ses('1','2026-12-01',{x:'P',y:'A'}),ses('2','2026-12-08',{x:'P',y:'E'}),ses('3','2026-12-09',{x:'P'},0)])});
assert(!j([...r.people]).includes('face'));
const all=summary([r]);assert.deepEqual([all.present,all.total,all.classes,all.weeks.length,all.courses.length],[2,3,2,2,1]);
const late=summary([r],{since:'2026-12-05'});assert.deepEqual([late.present,late.total,late.courses[0].students[1].total],[1,1,1]);
for(const t of [all,late])for(const k of ['present','total','classes'])assert.equal(t[k],t.weeks.reduce((n,w)=>n+w[k],0));
assert.equal(summary([r],{batch:'FA25-BCS'}).courses.length,0);assert.equal(all.courses[0].low,1);
assert.equal(csv([['=1+1','a"b']]),'\uFEFF"\'=1+1","a""b"');
console.log('PASS dashboard numbers');
