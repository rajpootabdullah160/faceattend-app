import {DatabaseSync} from 'node:sqlite';
import {randomBytes,pbkdf2Sync} from 'node:crypto';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
import worker from './worker/index.js';
const db=new DatabaseSync(':memory:');
db.exec(readFileSync('drizzle/0000_attendance.sql','utf8'));
const pass=()=>randomBytes(18).toString('base64'),salt=randomBytes(16),initial=pass(),newAdmin=pass(),temp=pass(),tPass=pass(),nextPass=pass();
const env={DATA_KEY:randomBytes(32).toString('base64'),INITIAL_SALT:salt.toString('base64'),INITIAL_VERIFIER:pbkdf2Sync(initial,salt,100000,32,'sha256').toString('base64'),
 DB:{prepare(sql){let s=db.prepare(sql),args=[];return {bind(...v){args=v;return this},first(){return s.get(...args)},all(){return {results:s.all(...args)}},run(){return {meta:s.run(...args)}}}},
 batch(arr){db.exec('BEGIN');try{const out=arr.map(x=>x.run());db.exec('COMMIT');return out}catch(e){db.exec('ROLLBACK');throw e}}}};
async function req(token,op,args={},error){
  let r=await (await worker.fetch(new Request('https://test/api',{method:'POST',headers:{'x-faceattend-token':token},body:JSON.stringify({op,args})}),env)).json();
  assert.equal(r.ok,!error,op+' '+r.error+' expected '+error);if(error)assert.equal(r.code,error);return r;
}
assert.equal((await (await worker.fetch(new Request('https://test/'),env)).json()).ready,true);
await req('','home',{},'expired');
const login=(user,password,error)=>req('','login',{role:user==='admin'?'admin':'teacher',user,password},error);
const admin=(await login('admin',initial)).token;
await req(admin,'create',{},'denied');await req(admin,'password',{password:newAdmin});
await login('admin',initial,'auth');
const owner='teacher.1';
await req(admin,'create',{user:owner,name:'Test',password:temp});
const teacher=(await login(owner,temp)).token;
await req(teacher,'password',{password:tPass});const first=(await login(owner,tPass)).token;
await req(teacher,'password',{current:tPass,password:nextPass});
await req(first,'home',{},'expired');await login(owner,tPass,'auth');
const second=(await login(owner,nextPass)).token;
await req(second,'inspect',{owner},'denied');await req(second,'create',{},'denied');
let sid='a'.repeat(20),cid='b'.repeat(20),pid='c'.repeat(20),ids=[pid],v=Array(128).fill(0);
const session='sessions/'+sid,raw=JSON.stringify;
let s={id:sid,ids,cid,grace:10,topic:'Session',closed:Date.now(),created:Date.now(),date:'2025-01-01',start:'09:00',log:[],marks:{[pid]:{v:'A',t:'',o:'',m:'On close',n:''}}};
let diff={prefs:raw({name:'Test',org:'',target:75,threshold:.77}),['courses/'+cid]:raw({id:cid,ids,name:'Intro',colour:'teal',room:'',section:'',grace:10,slots:[]}),['people/'+pid]:raw({id:pid,name:'Sam Test',roll:'01',consent:'2025-01-01',face:[v,v]}),[session]:raw(s)};
await req(teacher,'commit',{diff,revision:0},'denied');
await req(admin,'commit',{owner,diff,revision:0});
for(const key of ['people/'+pid,'courses/'+cid,'prefs'])await req(teacher,'commit',{revision:1,diff:{[key]:null}},'denied');
await req(teacher,'commit',{revision:1,diff:{[session]:raw({...s,ids:[]})}},'denied');
assert((await req(second,'watch',{revision:0})).rows[session]);assert((await req(second,'watch',{revision:1})).same);
assert(!(db.prepare('SELECT box FROM registers').get().box.includes('Sam Test')));
await req(teacher,'commit',{diff,revision:0},'stale');
await req(teacher,'commit',{revision:1,diff:{[session]:raw({...s,created:Date.now()+1e7})}},'denied');
s.closed=0;s.marks={};
await req(teacher,'commit',{revision:1,diff:{[session]:raw(s)}});
await req(teacher,'begin',{sid,revision:2});await req(teacher,'home',{},'denied');await req(teacher,'commit',{},'denied');
assert.equal((await req(teacher,'hit',{a:v,b:v})).status,'done');assert.equal((await req(teacher,'hit',{a:v,b:v})).status,'duplicate');
s=JSON.parse((await req(teacher,'leave',{password:nextPass})).rows[session]);assert.equal(s.marks[pid].v,'P');assert.equal(s.marks[pid].t,'');
s.closed=Date.now();s.marks[pid].v='L';await req(second,'commit',{revision:3,diff:{[session]:raw(s)}});
assert.equal(JSON.parse((await req(second,'home')).rows[session]).marks[pid].v,'P');
assert.equal((await req(admin,'home')).teachers[0].nsessions,1);
assert.equal((await req(admin,'inspect',{owner})).me.admin,true);
const real=Date.now;
for(let day=1;day<=6;day+=1){Date.now=()=>real()+day*12*3600e3-200;db.exec('UPDATE tokens SET expires=expires+43200000')}
await req(teacher,'commit',{revision:4,diff:{[session]:null}});
s.created=real()-73*3600e3;
await req(admin,'commit',{owner,revision:5,diff:{[session]:raw(s)}});
await req(teacher,'commit',{revision:6,diff:{[session]:null}},'closed');
s.closed=0;s.marks={};await req(teacher,'commit',{revision:6,diff:{[session]:raw(s)}},'closed');
await req(admin,'commit',{owner,revision:6,diff:{[session]:raw(s)}});
await req(teacher,'begin',{revision:7,sid},'closed');
await req(admin,'begin',{owner,revision:7,sid});
assert.equal((await req(admin,'hit',{a:v,b:v})).status,'done');
assert.equal((await req(admin,'leave',{password:newAdmin})).me.admin,true);
await req(admin,'status',{user:owner,active:false});
await req(teacher,'home',{},'expired');
await req(admin,'commit',{owner,revision:8,diff:{[session]:null}});
assert.equal((await req(admin,'home')).teachers[0].nsessions,0);
console.log('PASS — sign-in, reset, multi-device visibility, stale write, encrypted data, manual correction, revisit, kiosk, three-day limit, administrator access and deletion');

