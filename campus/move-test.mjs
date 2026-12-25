// Moving everything between two servers, from the original version 4 where it is present.
import {DatabaseSync} from 'node:sqlite';
import {randomBytes,pbkdf2Sync} from 'node:crypto';
import {existsSync,readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
import next from './worker/index.js';
import {move,pieces} from './scripts/move.mjs';
const original=new URL('../../cloud/worker/index.js',import.meta.url),before=existsSync(original)?(await import(original)).default:next;
const pass=()=>randomBytes(18).toString('base64'),raw=JSON.stringify,id=c=>c.repeat(20);
async function server(worker){
  const db=new DatabaseSync(':memory:');db.exec(readFileSync('drizzle/0000_attendance.sql','utf8'));
  const salt=randomBytes(16),initial=pass(),own=pass();let token='';
  const env={DATA_KEY:randomBytes(32).toString('base64'),INITIAL_SALT:salt.toString('base64'),INITIAL_VERIFIER:pbkdf2Sync(initial,salt,100000,32,'sha256').toString('base64'),
   DB:{prepare(sql){let s=db.prepare(sql),args=[];return {bind(...v){args=v;return this},first(){return s.get(...args)},all(){return {results:s.all(...args)}},run(){return {meta:s.run(...args)}}}},
   batch(arr){db.exec('BEGIN');try{const out=arr.map(x=>x.run());db.exec('COMMIT');return out}catch(e){db.exec('ROLLBACK');throw e}}}};
  const call=async(op,args={})=>{
    const r=await (await worker.fetch(new Request('https://test/api',{method:'POST',headers:{'x-faceattend-token':token},body:raw({op,args})}),env)).json();
    if(!r.ok)throw Error(r.error);return r;
  };
  ({token}=await call('login',{role:'admin',user:'admin',password:initial}));await call('password',{password:own});return call;
}
const face=n=>{const v=Array(128).fill(0);v[n]=1;return [v,v]};
const a=await server(before),b=await server(next),prefs=raw({name:'T',org:'',target:75,threshold:.77});
const person=(c,n,extra)=>({['people/'+id(c)]:raw({id:id(c),name:'Student '+n,roll:'SP24-BAI-00'+n,...extra})});
for(const user of ['t.one','t.two','t.off'])await a('create',{user,name:'Teacher '+user,password:pass()});
await a('status',{user:'t.off',active:false});
const rows={prefs,...person('a',1,{face:face(1),consent:'2026-09-01'}),...person('b',2),
 ['courses/'+id('c')]:raw({id:id('c'),ids:[id('a'),id('b')],name:'Intro',colour:'teal',room:'',section:'A',grace:0,slots:[{day:1,time:'09:00'}]}),
 ['sessions/'+id('d')]:raw({id:id('d'),cid:id('c'),ids:[id('a'),id('b')],marks:{[id('a')]:{v:'P',t:'09:01',o:'',m:'Face',n:''},[id('b')]:{v:'A',t:'',o:'',m:'Manual',n:'ill'}},log:[{at:5,by:'T',msg:'Saved'}],topic:'Week 1',grace:0,closed:7,created:3,date:'2026-10-05',start:'09:00'})};
await a('commit',{owner:'t.one',revision:0,diff:rows});
await a('directory',{cmd:'add',batch:'SP24-BAI',section:'A',items:[1,2].map(n=>({name:'Student '+n,roll:'SP24-BAI-00'+n}))});
await a('directory',{cmd:'add',batch:'SP24-BAI',section:'B',items:[{name:'Student 3',roll:'SP24-BAI-003'}]});
await a('directory',{cmd:'face',batch:'SP24-BAI',roll:'SP24-BAI-001',consent:true,source:'t.one'});
await a('directory',{cmd:'face',batch:'SP24-BAI',roll:'SP24-BAI-003',consent:true,face:face(3)});
await a('directory',{cmd:'grant',batch:'SP24-BAI',user:'t.one',level:'enroll'});
// The timetable was imported on the new server first: an empty copy of a course, one more course, one more teacher.
const course=(c,extra)=>({['courses/'+id(c)]:raw({id:id(c),ids:[],name:'Intro',colour:'teal',room:'',section:'A',grace:0,slots:[],...extra})}),other=raw({name:'New',org:'',target:75,threshold:.77});
await b('create',{user:'t.two',name:'Teacher t.two',password:pass()});await b('commit',{owner:'t.two',revision:0,diff:{prefs:other,...course('f')}});
await b('create',{user:'t.new',name:'Only here',password:pass()});
const quiet=()=>{},was=raw((await a('home')).teachers.map(t=>[t.user,t.revision])),want={extra:['t.new'],teachers:3,people:2,courses:1,sessions:1,students:3,faces:1,rescan:['SP24-BAI-003 Student 3'],problems:[]};
// A first try that lost its connection half-way must be able to finish later.
await b('create',{user:'t.one',name:'Teacher t.one',password:pass()});await b('commit',{owner:'t.one',revision:0,diff:{prefs:other,...person('b',2),...course('c')}});
assert.deepEqual(await move(a,b,pass(),quiet),want);
assert.deepEqual((await b('inspect',{owner:'t.one'})).rows,rows,'Attendance, times and faces are identical');
assert.deepEqual((await b('home')).teachers.filter(t=>t.user!=='t.new').map(t=>[t.user,t.name,t.active,t.temp]),(await a('home')).teachers.map(t=>[t.user,t.name,t.active,true]));
const list=async s=>{const r=await s('directory',{cmd:'list',batch:'SP24-BAI'});return [r.rights,r.items.map(x=>[x.roll,x.name,x.section])]};
assert.deepEqual(await list(b),await list(a));
const revision=(await b('inspect',{owner:'t.one'})).me.revision;
assert.deepEqual(await move(a,b,pass(),quiet),want,'A second run adds nothing');
assert.equal((await b('inspect',{owner:'t.one'})).me.revision,revision);
// Records made on the new server are never replaced.
await b('commit',{owner:'t.two',revision:(await b('inspect',{owner:'t.two'})).me.revision,diff:{prefs,...person('e',5)}});
assert.match((await move(a,b,pass(),quiet)).problems.join(),/^Teacher t\.two: the new server already has other records/);
assert.equal(Object.keys((await b('inspect',{owner:'t.two'})).rows).length,2);
assert.equal(raw((await a('home')).teachers.map(t=>[t.user,t.revision])),was,'The old server is untouched');
const split=pieces({['sessions/'+id('d')]:'s'.repeat(60),['people/'+id('a')]:'p'.repeat(60),prefs:'x'},150);
assert.deepEqual(split.map(x=>Object.keys(x)[0].slice(0,5)),['prefs','sessi']);
console.log('PASS move: identical records, unfinished run continues, nothing replaced, old server untouched');
