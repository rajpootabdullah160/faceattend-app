// Records written by the present server (version 4) must open in version 5, and in 4 again after going back.
import {DatabaseSync} from 'node:sqlite';
import {randomBytes,pbkdf2Sync} from 'node:crypto';
import {existsSync,readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
import next from './worker/index.js';
const old=new URL('../../cloud/worker/index.js',import.meta.url);
if(!existsSync(old)){console.log('SKIP upgrade: the original cloud folder is not here');process.exit(0)}
const {default:before}=await import(old);
const db=new DatabaseSync(':memory:');db.exec(readFileSync('drizzle/0000_attendance.sql','utf8'));
const pass=()=>randomBytes(18).toString('base64'),salt=randomBytes(16),initial=pass(),own=pass(),temp=pass();
const env={DATA_KEY:randomBytes(32).toString('base64'),INITIAL_SALT:salt.toString('base64'),INITIAL_VERIFIER:pbkdf2Sync(initial,salt,100000,32,'sha256').toString('base64'),
 DB:{prepare(sql){let s=db.prepare(sql),args=[];return {bind(...v){args=v;return this},first(){return s.get(...args)},all(){return {results:s.all(...args)}},run(){return {meta:s.run(...args)}}}},
 batch(arr){db.exec('BEGIN');try{const out=arr.map(x=>x.run());db.exec('COMMIT');return out}catch(e){db.exec('ROLLBACK');throw e}}}};
const on=worker=>async(token,op,args={})=>{
  const r=await (await worker.fetch(new Request('https://test/api',{method:'POST',headers:{'x-faceattend-token':token},body:JSON.stringify({op,args})}),env)).json();
  assert(r.ok,op+' '+r.error);return r;
};
const v4=on(before),v5=on(next),raw=JSON.stringify,id=c=>c.repeat(20);
const first=(await v4('','login',{role:'admin',user:'admin',password:initial})).token;await v4(first,'password',{password:own});
await v4(first,'create',{user:'t.one',name:'Teacher',password:temp});
const diff={prefs:raw({name:'T',org:'',target:75,threshold:.77}),['people/'+id('c')]:raw({id:id('c'),name:'Sam Test',roll:'SP24-BAI-901'}),
 ['courses/'+id('b')]:raw({id:id('b'),ids:[id('c')],name:'Intro',colour:'teal',room:'',section:'A',grace:0,slots:[]})};
await v4(first,'commit',{owner:'t.one',revision:0,diff});
await v4(first,'directory',{cmd:'add',batch:'SP24-BAI',section:'A',items:[{name:'Sam Test',roll:'SP24-BAI-901'}]});
const rows=(await v4(first,'inspect',{owner:'t.one'})).rows;

const admin=(await v5('','login',{role:'admin',user:'admin',password:own})).token;
assert.deepEqual((await v5(admin,'inspect',{owner:'t.one'})).rows,rows);
assert.equal((await v5(admin,'directory',{cmd:'list',batch:'SP24-BAI'})).items.length,1);
await v5('','login',{role:'teacher',user:'t.one',password:temp});
await v5(admin,'create',{user:'sp24-bai-901',name:'Sam Test',password:temp,role:'student'});
const student=(await v5('','login',{role:'student',user:'sp24-bai-901',password:temp})).token;await v5(student,'password',{password:own});
assert.equal((await v5(student,'mine')).items[0].name,'Intro');

const back=(await v4('','login',{role:'admin',user:'admin',password:own})).token;
assert.deepEqual((await v4(back,'inspect',{owner:'t.one'})).rows,rows);
console.log('PASS upgrade: version 4 records open in version 5 and after going back');
