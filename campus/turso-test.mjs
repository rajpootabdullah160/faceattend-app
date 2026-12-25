// The server on a libSQL database, as on Vercel: empty start, sign-in, saving, and two people saving at once.
import {createClient} from '@libsql/client';
import {randomBytes,pbkdf2Sync} from 'node:crypto';
import {mkdtempSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {pathToFileURL} from 'node:url';
import assert from 'node:assert/strict';
import worker from './worker/index.js';
import {database} from './turso.js';
const url=pathToFileURL(join(mkdtempSync(join(tmpdir(),'campus-')),'t.db')).href,client=createClient({url}),DB=database(client);
const pass=()=>randomBytes(18).toString('base64'),salt=randomBytes(16),initial=pass(),temp=pass(),own=pass();
const env={DB,DATA_KEY:randomBytes(32).toString('base64'),INITIAL_SALT:salt.toString('base64'),INITIAL_VERIFIER:pbkdf2Sync(initial,salt,100000,32,'sha256').toString('base64')};
async function req(token,op,args={},error){
  const r=await (await worker.fetch(new Request('https://test/api',{method:'POST',headers:{authorization:'Bearer '+token},body:JSON.stringify({op,args})}),env)).json();
  assert.equal(r.ok,!error,op+' '+r.error+' expected '+error);if(error)assert.equal(r.code,error);return r;
}
const health=await (await worker.fetch(new Request('https://test/'),env)).json();assert.deepEqual([health.version,health.ready],[5,true]);
await req('','login',{role:'admin',user:'admin',password:'wrong password'},'auth');
const admin=(await req('','login',{role:'admin',user:'admin',password:initial})).token;await req(admin,'password',{password:own});
await req(admin,'create',{user:'t.one',name:'Teacher',password:temp});await req(admin,'create',{user:'t.one',name:'Again',password:temp},'denied');
const raw=JSON.stringify,id=c=>c.repeat(20),prefs=raw({name:'T',org:'',target:75,threshold:.77});
const diff={prefs,['people/'+id('c')]:raw({id:id('c'),name:'Sam Test',roll:'SP24-BAI-901',note:'x'.repeat(700000)}),
 ['courses/'+id('b')]:raw({id:id('b'),ids:[id('c')],name:'Intro',colour:'teal',room:'',section:'A',grace:0,slots:[]})};
await req(admin,'commit',{owner:'t.one',revision:0,diff});
assert.deepEqual((await req(admin,'inspect',{owner:'t.one'})).rows,diff,'A register of several parts comes back whole');
const both=await Promise.all([1,2].map(async n=>(await worker.fetch(new Request('https://test/api',{method:'POST',headers:{'x-faceattend-token':admin},body:raw({op:'commit',args:{owner:'t.one',revision:1,diff:{prefs:raw({...JSON.parse(prefs),name:'N'+n})}}})}),env)).json()));
assert.equal(both.filter(r=>r.ok).length,1,'Only one of two saves at once wins');
assert.equal((await req(admin,'inspect',{owner:'t.one'})).me.revision,2);
await req(admin,'commit',{owner:'t.one',revision:1,diff:{prefs}},'stale');
await assert.rejects(DB.batch([DB.prepare('INSERT INTO audit(at,action,user) VALUES (1,?,?)').bind('half','x'),DB.prepare('INSERT INTO nowhere VALUES (1)')]));
assert.equal(await DB.prepare("SELECT 1 FROM audit WHERE action='half'").first(),null,'A failed transaction leaves nothing');
await req(admin,'directory',{cmd:'add',batch:'SP24-BAI',section:'A',items:[{name:'Sam Test',roll:'SP24-BAI-901'}]});
await req(admin,'create',{user:'sp24-bai-901',name:'Sam Test',password:temp,role:'student'});
const student=(await req('','login',{role:'student',user:'sp24-bai-901',password:temp})).token;await req(student,'password',{password:own});
assert.equal((await req(student,'mine')).items[0].name,'Intro');
await req(admin,'directory',{cmd:'delete',batch:'SP24-BAI',rolls:['SP24-BAI-901']});await req(student,'mine',{},'expired');
await req(admin,'remove',{user:'t.one'});assert.equal((await req(admin,'home')).teachers.length,0);
// A new instance finds the same records.
const later={...env,DB:database(createClient({url}))},again=await (await worker.fetch(new Request('https://test/api',{method:'POST',body:raw({op:'login',args:{role:'admin',user:'admin',password:own}})}),later)).json();
assert(again.ok);
console.log('PASS Turso database: empty start, large register, one winner, whole transactions, student sign-in');
