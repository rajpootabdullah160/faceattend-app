// The additions of version 5: student sign-in, removing accounts and students, and the campus area.
import {DatabaseSync} from 'node:sqlite';
import {randomBytes,pbkdf2Sync} from 'node:crypto';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
import worker from './worker/index.js';
const db=new DatabaseSync(':memory:');
db.exec(readFileSync('drizzle/0000_attendance.sql','utf8'));
const pass=()=>randomBytes(18).toString('base64'),salt=randomBytes(16),initial=pass(),temp=pass(),next=pass();
const env={DATA_KEY:randomBytes(32).toString('base64'),INITIAL_SALT:salt.toString('base64'),INITIAL_VERIFIER:pbkdf2Sync(initial,salt,100000,32,'sha256').toString('base64'),
 DB:{prepare(sql){let s=db.prepare(sql),args=[];return {bind(...v){args=v;return this},first(){return s.get(...args)},all(){return {results:s.all(...args)}},run(){return {meta:s.run(...args)}}}},
 batch(arr){db.exec('BEGIN');try{const out=arr.map(x=>x.run());db.exec('COMMIT');return out}catch(e){db.exec('ROLLBACK');throw e}}}};
async function req(token,op,args={},error){
  const r=await (await worker.fetch(new Request('https://test/api',{method:'POST',headers:{'x-faceattend-token':token},body:JSON.stringify({op,args})}),env)).json();
  assert.equal(r.ok,!error,op+' '+r.error+' expected '+error);if(error)assert.equal(r.code,error);return r;
}
async function enter(role,user,first){
  const {token}=await req('','login',{role,user,password:first});await req(token,'password',{password:next});return token;
}
const admin=await enter('admin','admin',initial),raw=JSON.stringify,id=c=>c.repeat(20),v=Array(128).fill(0);
for(const user of ['t.one','t.two'])await req(admin,'create',{user,name:'Teacher '+user,password:temp});
await req(admin,'create',{user:'sp24-bai-901',name:'Sam Test',password:temp,role:'student'});
assert.deepEqual((await req(admin,'home')).teachers.map(t=>t.user),['t.one','t.two']);
assert.equal((await req(admin,'students')).items[0].user,'sp24-bai-901');
await req('','login',{role:'teacher',user:'sp24-bai-901',password:temp},'auth');

const people={['people/'+id('c')]:raw({id:id('c'),name:'Sam Test',roll:'SP24-BAI-901'}),['people/'+id('d')]:raw({id:id('d'),name:'Other Person',roll:'SP24-BAI-902'})};
const both=[id('c'),id('d')],course={id:id('b'),ids:both,name:'Intro',colour:'teal',room:'L1',section:'A',grace:0,slots:[{day:1,time:'09:00'}]};
const session={id:id('a'),ids:both,cid:id('b'),grace:0,topic:'Week 1',closed:1,created:Date.now(),date:'2026-09-01',start:'09:00',log:[],marks:{[id('c')]:{v:'P',t:'09:01',o:'',m:'Manual',n:'private note'},[id('d')]:{v:'A',t:'',o:'',m:'On close',n:''}}};
const open={...session,id:id('e'),date:'2026-09-02',closed:0,marks:{}};
await req(admin,'commit',{owner:'t.one',revision:0,diff:{prefs:raw({name:'T',org:'',target:75,threshold:.77}),...people,['courses/'+id('b')]:raw(course),['sessions/'+id('a')]:raw(session),['sessions/'+id('e')]:raw(open)}});

const student=await enter('student','sp24-bai-901',temp),mine=await req(student,'mine');
assert.equal(mine.items.length,1);assert.equal(mine.next,null);
assert.deepEqual(mine.items[0].sessions,[{date:'2026-09-01',start:'09:00',topic:'Week 1',v:'P',t:'09:01'}]);
assert(!/Other Person|private note|902/.test(raw(mine)),'A student sees only their own record');
for(const op of ['directory','inspect','commit','watch','begin','create','students','place','remove','verify'])await req(student,op,{owner:'t.one',cmd:'catalog'},'denied');
assert.equal((await req(student,'home')).rows,undefined);
const teacher=await enter('teacher','t.one',temp);
for(const op of ['students','place','remove','mine'])await req(teacher,op,{user:'t.two',place:null},'denied');

const place={lat:33.6511,lng:73.1555,radius:200};
await req(admin,'place',{place:{...place,radius:5}},'denied');
assert.deepEqual((await req(admin,'place',{place})).place,place);assert.deepEqual((await req(teacher,'home')).place,place);
await req(teacher,'begin',{sid:id('e'),revision:1},'place');
await req(teacher,'begin',{sid:id('e'),revision:1,at:{lat:33.70,lng:73.05,acc:9000}},'place');
await req(teacher,'begin',{sid:id('e'),revision:1,at:{lat:33.6515,lng:73.1557,acc:20}});
await req(teacher,'leave',{password:next});
await req(admin,'place',{place:null});await req(teacher,'begin',{sid:id('e'),revision:1});await req(teacher,'leave',{password:next});

const batch='SP24-BAI',dir=(cmd,more={},error)=>req(admin,'directory',{batch,cmd,...more},error);
await dir('add',{items:[{name:'Sam Test',roll:'SP24-BAI-901'},{name:'Other Person',roll:'SP24-BAI-902'}]});
await dir('face',{roll:'SP24-BAI-901',face:[v,v],consent:true});await dir('grant',{user:'t.two',level:'roster'});
const count=sql=>db.prepare(sql).get().n;
assert.equal(count("SELECT count(*) n FROM registers WHERE owner LIKE '#face%'"),1);
await dir('delete',{rolls:['SP24-BAI-999']},'denied');
assert.deepEqual((await dir('delete',{rolls:['SP24-BAI-901']})).items.map(x=>x.roll),['SP24-BAI-902']);
assert.equal(count("SELECT count(*) n FROM registers WHERE owner LIKE '#face%'"),0);
await req(student,'home',{},'expired');assert.equal((await req(admin,'students')).items.length,0);

await req(admin,'remove',{user:'admin'},'denied');await req(admin,'remove',{user:'t.nobody'},'denied');
assert.deepEqual((await req(admin,'remove',{user:'t.one'})).teachers.map(t=>t.user),['t.two']);
await req(teacher,'home',{},'expired');assert.equal(count("SELECT count(*) n FROM registers WHERE owner='t.one'"),0);
await req(admin,'remove',{user:'t.two'});await req(admin,'create',{user:'t.two',name:'New Person',password:temp});
await req(await enter('teacher','t.two',temp),'directory',{batch,cmd:'list'},'denied');
assert.deepEqual((await dir('list')).rights,{});
console.log('PASS student access, campus area, deleting students and accounts');
