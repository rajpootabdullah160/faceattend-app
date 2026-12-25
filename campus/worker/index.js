// FaceAttend Campus API. All identities, administrator privileges and time limits are server decisions.
const enc=new TextEncoder(),dec=new TextDecoder(),HOUR=3600000,WINDOW=72*HOUR;
const rand=n=>crypto.getRandomValues(new Uint8Array(n));
function b64(bytes) {
  let s='';for(let i=0;i<bytes.length;i+=16384)s+=String.fromCharCode(...bytes.subarray(i,i+16384));
  return btoa(s);
}
const bytes=s=>Uint8Array.from(atob(s),c=>c.charCodeAt(0));
const uid=/^[a-f0-9]{20}$/, username=/^[a-z0-9][a-z0-9._-]{2,39}$/,time=/^([01]\d|2[0-3]):[0-5]\d$/;
const vector=v=>Array.isArray(v)&&v.length===128&&v.every(f=>Number.isFinite(f)&&Math.abs(f)<10);
const simple=(v,n=200)=>typeof v==='string'&&v.length<=n;
const object=o=>!!o&&typeof o==='object'&&!Array.isArray(o);
class Fault extends Error{constructor(message,code='denied'){super(message);this.code=code}}
function check(v,message='Invalid request.',code){if(!v)throw new Fault(message,code)}
function fresh(value){check(value,'The register changed on another phone. Refresh and try again.','stale')}
const hash=async s=>b64(new Uint8Array(await crypto.subtle.digest('SHA-256',enc.encode(s))));
async function derive(pass,salt){
  const key=await crypto.subtle.importKey('raw',enc.encode(pass),'PBKDF2',false,['deriveBits']);
  return new Uint8Array(await crypto.subtle.deriveBits({name:'PBKDF2',hash:'SHA-256',salt:bytes(salt),iterations:100000},key,256));
}
async function matches(pass,a){
  let v=await derive(pass,a.salt),expected=bytes(a.verifier),bad=v.length^expected.length;
  for(let i=0;i<v.length;i++)bad|=v[i]^expected[i];return bad===0;
}
async function credentials(pass){
  check(simple(pass,128)&&pass.trim().length>=10,'Choose a password of 10 to 128 characters.');
  let salt=b64(rand(16));return [salt,b64(await derive(pass,salt))];
}
function info({user,name,role,active,temp,revision,created,lastLogin,nclasses,npeople,nsessions}){
  return {user,name,role,active:!!active,temp:!!temp,revision,created,lastLogin,nclasses,npeople,nsessions};
}
// Metres between two places on the earth.
function metres(a,b){
  const rad=x=>x*Math.PI/180,h=Math.sin(rad(b.lat-a.lat)/2)**2+Math.cos(rad(a.lat))*Math.cos(rad(b.lat))*Math.sin(rad(b.lng-a.lng)/2)**2;
  return 12742000*Math.asin(Math.min(1,Math.sqrt(h)));
}
const spot=x=>object(x)&&Number.isFinite(x.lat)&&Math.abs(x.lat)<=90&&Number.isFinite(x.lng)&&Math.abs(x.lng)<=180;
// Campus IDs are used as student usernames.
const loginOf=roll=>roll.trim().toLowerCase().replace(/\s+/g,'-');
function editable(s,admin){
  check(admin||Date.now()<s.created+WINDOW,'The 72-hour window has ended. An administrator can edit this session.','closed');
}
function validate(rows,counts){
  const hasStudent=i=>uid.test(i)&&!!rows['people/'+i];
  const bounded=(n,l,h)=>Number.isFinite(n)&&n>=l&&n<=h;
  let times=new Set();
  if(Object.keys(rows).length)check(rows.prefs,'Missing teacher profile.');
  for(const [k,v] of Object.entries(rows)){
    const row=JSON.parse(v);
    if(k==='prefs'){
      check(simple(row.name)&&simple(row.org)&&bounded(row.target,1,100)&&bounded(row.threshold,.70,.87));
    }else if(k.startsWith('people/')){
      counts.npeople++;
      check(simple(row.name)&&simple(row.roll));
      if(row.face)check(row.consent&&Array.isArray(row.face)&&row.face.length===2&&row.face.every(vector),'Two face samples and permission are required.');
    }else{
      check(Array.isArray(row.ids)&&row.ids.every(hasStudent)&&new Set(row.ids).size===row.ids.length,'Keep all students referenced by a register.');
      check(Number.isInteger(row.grace)&&bounded(row.grace,0,180));
      if(k.startsWith('courses/')){
        counts.nclasses++;
        check(simple(row.name)&&simple(row.room)&&simple(row.section)&&['teal','violet','amber','blue','pink','olive'].includes(row.colour));
        check(Array.isArray(row.slots)&&row.slots.every(x=>Number.isInteger(x.day)&&bounded(x.day,0,6)&&time.test(x.time)));
      }else{
        counts.nsessions++;
        check(uid.test(row.cid)&&rows['courses/'+row.cid],'Keep the class referenced by the session.');
        check(simple(row.topic)&&time.test(row.start)&&/^\d{4}-\d\d-\d\d$/.test(row.date)&&Number.isFinite(Date.parse(row.date))&&new Date(row.date).toISOString().startsWith(row.date));
        const key=row.cid+row.date+row.start;check(!times.has(key),'A session already exists at that time.');times.add(key);
        check(object(row.marks)&&bounded(row.closed,0,1e14)&&Array.isArray(row.log)&&row.log.every(x=>simple(x.msg,1500)&&simple(x.by)&&Number.isFinite(x.at)));
        let ids=new Set(row.ids);
        for(const [id,m] of Object.entries(row.marks))check(ids.has(id)&&['P','L','A','E'].includes(m.v)&&(!m.t||time.test(m.t))&&(!m.o||time.test(m.o))&&simple(m.m)&&simple(m.n,500));
        check(!row.closed||row.ids.every(id=>row.marks[id]),'Mark all students before finishing.');
      }
    }
  }
}
function score(v,w){
  let sum=0;for(let i=0;i<128;i++)sum+=(v[i]-w[i])**2;return 1-Math.sqrt(sum)/2;
}
function match(rows,s,p){
  check(vector(p.a)&&vector(p.b)&&score(p.a,p.b)>=.745,'The two scans differ. Try again.');
  let best=0,next=0,winner;
  for(const id of s.ids){
    const student=JSON.parse(rows['people/'+id]);
    if(!student.consent||!student.face)continue;
    const scoreFor=v=>Math.max(...student.face.map(f=>score(v,f)));
    const n=Math.min(scoreFor(p.a),scoreFor(p.b));
    if(n>best){next=best;best=n;winner=student}else next=Math.max(next,n);
  }
  check(winner&&best>=Math.max(.77,JSON.parse(rows.prefs).threshold)&&best-next>=.025,'No clear match. Please try again.');
  const first=winner.name.trim().split(/\s+/)[0],existing=s.marks[winner.id];
  if(existing)return {first,status:['P','L'].includes(existing.v)?'duplicate':'review'};
  const at=Date.now(),now=new Date(at+5*HOUR).toISOString(),same=now.slice(0,10)===s.date;
  const t=same?now.slice(11,16):'',mins=x=>Number(x.slice(0,2))*60+Number(x.slice(3,5));

  s.marks[winner.id]={v:'P',t,o:'',m:'Tablet face',n:'',at};
  s.log.push({at,by:'Tablet check-in',msg:winner.roll+' · '+(t||'Rescan')+' · '+('Present')});
  return {first,status:'done'};
}
async function api(request,env){
  check((Number(request.headers.get('content-length'))||0)<25000000,'Upload too large.');
  let body=await request.json();
  check(object(body)&&object(body.args));const {op,args:p}=body;
  const q=(sql,...a)=>a.length?env.DB.prepare(sql).bind(...a):env.DB.prepare(sql);
  const account=user=>q('SELECT * FROM accounts WHERE user=?',user).first();
  const authFail='Check the role, username and password, or contact your administrator.';
  const audit=(action,user)=>q('INSERT INTO audit(at,action,user) VALUES (?,?,?)',Date.now(),action,user);
  const key=()=>crypto.subtle.importKey('raw',bytes(env.DATA_KEY),'AES-GCM',false,['encrypt','decrypt']);
  const params=(user,rev,iv)=>({name:'AES-GCM',iv,additionalData:enc.encode(user+':'+rev)});
  async function load(a){
    if(!a.revision)return {};
    const parts=(await q('SELECT box FROM registers WHERE owner=? ORDER BY part',a.user).all()).results;
    const box=parts.map(x=>x.box).join('');
    fresh(box.length>16);
    const k=await key();
    try{return JSON.parse(dec.decode(await crypto.subtle.decrypt(params(a.user,a.revision,bytes(box.slice(0,16))),k,bytes(box.slice(16)))));}
    catch(e){fresh((await account(a.user)).revision===a.revision);throw e}
  }
  // Reserved owners cannot be account names. Bind each encrypted value to its slot.
  const norm=x=>String(x).toUpperCase().replace(/[\s-]+/g,''), tagOf=x=>'@'+norm(x);
  const sameName=(x,y)=>x.trim().replace(/\s+/g,' ').toLowerCase()===y.trim().replace(/\s+/g,' ').toLowerCase();
  async function seal(slot,data){
    const iv=rand(12);return b64(iv)+b64(new Uint8Array(await crypto.subtle.encrypt(params(slot,1,iv),await key(),enc.encode(JSON.stringify(data)))));
  }
  async function unseal(slot,box){
    return JSON.parse(dec.decode(await crypto.subtle.decrypt(params(slot,1,bytes(box.slice(0,16))),await key(),bytes(box.slice(16)))));
  }
  async function directoryState(){
    const box=(await q("SELECT box FROM registers WHERE owner='#directory' AND part=0").first())?.box||'';
    return {box,...(box?await unseal('#directory',box):{students:{},grants:{}})};
  }
  async function campusPlace(){
    const box=(await q("SELECT box FROM registers WHERE owner='#place' AND part=0").first())?.box;
    return box?unseal('#place',box):null;
  }
  // The phone reports its own place, so this stops honest mistakes and not a modified app.
  async function onCampus(at){
    const place=await campusPlace();
    if(!place)return;
    check(spot(at),'Turn on location to check in on campus.','place');
    check(metres(place,at)<=place.radius+Math.min(50,Math.max(0,Number(at.acc)||0)),'This phone is outside the campus area.','place');
  }
  // One student's own finished attendance, a few teachers per request.
  async function mine(a,p){
    const staff=(await q("SELECT user,name,revision FROM accounts WHERE role='teacher' AND nclasses>0 AND user>? ORDER BY user LIMIT 12",simple(p.after,40)?p.after:'').all()).results,items=[];
    for(const t of staff){
      const rows=await load(t),all=prefix=>Object.entries(rows).filter(([k])=>k.startsWith(prefix)).map(([,v])=>JSON.parse(v));
      const ids=all('people/').filter(x=>norm(x.roll)===norm(a.user)).map(x=>x.id);
      if(!ids.length)continue;
      const has=x=>ids.find(i=>x.ids.includes(i)),done=all('sessions/').filter(x=>x.closed&&has(x));
      for(const c of all('courses/')){
        const sessions=done.filter(x=>x.cid===c.id);
        if(!has(c)&&!sessions.length)continue;
        items.push({id:c.id,name:c.name,section:c.section,room:c.room,colour:c.colour,slots:c.slots,teacher:t.name,target:JSON.parse(rows.prefs).target,active:!!has(c)&&!c.archived,
          sessions:sessions.map(x=>({date:x.date,start:x.start,topic:x.topic,v:x.marks[has(x)]?.v||'U',t:x.marks[has(x)]?.t||''}))});
      }
    }
    return {items,next:staff.length===12?staff[11].user:null};
  }
  function allowed(d,b,user){return d.grants[b]?.['@'+user]}
  function linked(d,student,user){
    const r=d.students[tagOf(student.roll)];
    return r&&allowed(d,r.batch,user)&&sameName(r.name,student.name)?r:null;
  }
  async function withFaces(rows,s,user){
    const d=await directoryState(),out={...rows},slots=new Map();
    for(const id of s.ids){
      const k='people/'+id,x=JSON.parse(rows[k]),r=linked(d,x,user);
      if(!d.students[tagOf(x.roll)])continue;
      delete x.face;delete x.consent;out[k]=JSON.stringify(x);
      if(r?.ready){
        const slot='#face'+await hash(tagOf(x.roll));
        check(!slots.has(slot),'Duplicate student ID in this session.');slots.set(slot,{k,x});
      }
    }
    const keys=[...slots.keys()];
    while(keys.length){
      const g=keys.splice(0,65);
      const records=(await q('SELECT owner,box FROM registers WHERE part=0 AND owner IN ('+g.map(()=>'?').join(',')+')',...g).all()).results;
      for(const {owner,box} of records){
        const {k,x}=slots.get(owner);x.face=await unseal(owner,box);x.consent=true;out[k]=JSON.stringify(x);
      }
    }
    return out;
  }
  // Only the Worker opens central templates. The caller sees one candidate, never vectors.
  async function duplicateOf(students,k,faces){
    const avg=v=>v[0].map((x,i)=>(x+v[1][i])/2);
    const probe=avg(faces),slots=new Map();
    for(const [id,r] of Object.entries(students)){
      if(id!==k&&r.ready)slots.set('#face'+await hash(id),r);
    }
    const keys=[...slots.keys()];
    let best=null,limit=.76;
    for(let i=0;i<keys.length;i+=48){
      const g=keys.slice(i,i+48);
      const rows=(await q('SELECT owner,box FROM registers WHERE part=0 AND owner IN ('+g.map(()=>'?').join(',')+')',...g).all()).results;
      check(rows.length===g.length,'Incomplete campus face index. Contact the administrator.');
      for(const {owner,box} of rows){
        const similarity=score(probe,avg(await unseal(owner,box)));
        if(similarity>=limit){limit=similarity;best=slots.get(owner)}
      }
    }
    return best;
  }
  async function directory(a,admin,p){
    const d=await directoryState(),{students,grants,box}=d,{cmd,batch:b}=p;
    const valid=v=>/^(SP|FA)\d\d-(BCS|BDS|BCY|BAI|BCE)$/.test(v);
    const section=String(p.section||'A').trim().toUpperCase();
    check(/^[A-Z0-9-]{1,12}$/.test(section),'Enter a section such as A or B.');
    const status=r=>({roll:r.roll,name:r.name,section:r.section,batch:r.batch,ready:r.ready});
    if(cmd==='status'&&!admin){
      const rows=await load(a),states={};
      for(const [k,v] of Object.entries(rows))if(k.startsWith('people/')){
        const x=JSON.parse(v),r=linked(d,x,a.user);
        if(r)states[x.id]={...status(r),enroll:false};
        else if(students[tagOf(x.roll)])states[x.id]={blocked:true};
      }
      return {states};
    }
    check(admin||cmd==='identify','Only the administrator manages student records.');
    if(cmd==='headcount'){
      const ids=new Set(Object.keys(students));
      const staff=(await q("SELECT user,revision FROM accounts WHERE role='teacher' AND nclasses>0").all()).results;
      for(const t of staff){
        const rows=await load(t);
        for(const [k,v] of Object.entries(rows))if(k.startsWith('courses/')){
          const c=JSON.parse(v);if(c.archived)continue;
          for(const id of c.ids)ids.add(tagOf(JSON.parse(rows['people/'+id]).roll));
        }
      }
      return {total:ids.size};
    }
    if(cmd==='lookup')return {student:students[tagOf(p.roll)]?status(students[tagOf(p.roll)]):null};
    if(cmd==='catalog'){
      const counts={};for(const b of Object.keys(grants))if(admin||allowed(d,b,a.user))counts[b]=0;
      for(const r of Object.values(students))if(admin||allowed(d,r.batch,a.user))counts[r.batch]=(counts[r.batch]||0)+1;
      return {counts};
    }
    if(cmd==='identify'&&!admin){
      const rows=await load(a);check(uid.test(p.sid)&&rows['sessions/'+p.sid]);
      const s=JSON.parse(rows['sessions/'+p.sid]);editable(s,false);check(!s.closed);
      check(Array.isArray(p.vectors)&&p.vectors.length<=6&&p.vectors.every(vector));
      const temp=await withFaces(rows,s,a.user);
      return {hits:p.vectors.map(v=>{
        const ranked=s.ids.map(id=>JSON.parse(temp['people/'+id])).filter(x=>x.face&&x.consent).map(x=>({id:x.id,n:Math.max(...x.face.map(y=>score(v,y)))})).sort((x,y)=>y.n-x.n);
        const top=ranked[0];return top&&top.n>=Math.max(.77,JSON.parse(rows.prefs).threshold)&&top.n-(ranked[1]?.n||0)>=.025?top.id:null;
      })};
    }
    check(valid(b)&&(admin||allowed(d,b,a.user)),'Ask the administrator for batch access.');
    const list=()=>({items:Object.values(students).filter(x=>x.batch===b).map(status),rights:admin?grants[b]||{}:undefined});
    if(cmd==='list')return list();
    const k=tagOf(p.roll),r=students[k];
    if(cmd==='checkFace'){
      check(admin&&r?.ready&&r.batch===b,'Choose an enrolled student.');
      const slot='#face'+await hash(k);
      const row=await q('SELECT box FROM registers WHERE owner=? AND part=0',slot).first();
      check(row,'Template unavailable.');
      const match=await duplicateOf(students,k,await unseal(slot,row.box));
      return {match:match?status(match):null};
    }
    if(cmd==='delete'){
      check(admin,'Administrator required.');
      check(Array.isArray(p.rolls)&&p.rolls.length&&p.rolls.length<=40,'Choose up to 40 students.');
      const slots=[],users=[];
      for(const roll of p.rolls){
        const id=tagOf(roll);check(students[id]?.batch===b,'Student not found.');
        slots.push('#face'+await hash(id));users.push(loginOf(students[id].roll));delete students[id];
      }
      const next=await seal('#directory',{students,grants}),marks=slots.map(()=>'?').join(',');
      const now=" AND EXISTS(SELECT 1 FROM registers WHERE owner='#directory' AND part=0 AND box=?)";
      fresh((await env.DB.batch([q("UPDATE registers SET box=? WHERE owner='#directory' AND part=0 AND box=?",next,box),
        q('DELETE FROM registers WHERE owner IN ('+marks+')'+now,...slots,next),
        q('DELETE FROM tokens WHERE user IN (SELECT user FROM accounts WHERE role=\'student\' AND user IN ('+marks+'))'+now,...users,next),
        q("DELETE FROM accounts WHERE role='student' AND user IN ("+marks+')'+now,...users,next),
        audit('Directory delete '+b+' · '+slots.length,a.user)]))[0].meta.changes);
      return list();
    }
    let extra=null;
    if(cmd==='face'||cmd==='remove'){
      check(r&&r.batch===b,'Student not found.');
      if(!admin){
        check(cmd==='face'&&!r.ready&&allowed(d,b,a.user)==='enroll','Only an administrator may replace a face.');
        const rows=await load(a);
        check(uid.test(p.pid)&&rows['people/'+p.pid]&&linked(d,JSON.parse(rows['people/'+p.pid]),a.user)===r&&Object.entries(rows).some(([key,v])=>key.startsWith('courses/')&&JSON.parse(v).ids.includes(p.pid)),'Add this student to your class first.');
      }
      const slot='#face'+await hash(k);
      r.ready=cmd==='face';
      if(r.ready){
        let faces=p.face;
        if(admin&&p.source){
          const t=await account(p.source);check(t?.role==='teacher');
          const x=Object.entries(await load(t)).filter(([key])=>key.startsWith('people/')).map(([,v])=>JSON.parse(v)).find(x=>tagOf(x.roll)===k&&sameName(r.name,x.name)&&x.consent&&x.face);
          check(x,'No matching consented enrollment in that register.');faces=x.face;
        }
        check(p.consent===true&&Array.isArray(faces)&&faces.length===2&&faces.every(vector)&&score(...faces)>.65,'Check permission and retry the scan.');
        const hit=await duplicateOf(students,k,faces);
        if(hit)throw new Fault('Possible duplicate: '+hit.name+' · '+hit.roll+'. Check the campus ID.');
        r.consentAt=Date.now();r.by=a.user;
        const payload=await seal(slot,faces);
        extra=next=>q("INSERT OR REPLACE INTO registers(owner,part,box) SELECT ?,0,? WHERE EXISTS(SELECT 1 FROM registers WHERE owner='#directory' AND part=0 AND box=?)",slot,payload,next);
      }else{
        delete r.consentAt;delete r.by;
        extra=next=>q("DELETE FROM registers WHERE owner=? AND EXISTS(SELECT 1 FROM registers WHERE owner='#directory' AND part=0 AND box=?)",slot,next);
      }
    }else{
      check(admin,'Administrator required.');
      if(cmd==='grant'){
        check((await account(p.user))?.role==='teacher'&&['none','roster','enroll'].includes(p.level));
        const g=grants[b]||={};if(p.level==='none')delete g['@'+p.user];else g['@'+p.user]=p.level;
      }else if(cmd==='edit'){
        check(r&&r.batch===b&&simple(p.name,100)&&p.name.trim());r.name=p.name.trim();r.section=section;
      }else if(cmd==='pending'){
        const t=await account(p.user);check(t?.role==='teacher');
        return {items:Object.entries(await load(t)).filter(([key])=>key.startsWith('people/')).map(([,v])=>JSON.parse(v)).filter(x=>norm(x.roll).startsWith(norm(b))&&!students[tagOf(x.roll)]).map(({roll,name})=>({roll,name}))};
      }else{
        check(cmd==='add'&&Array.isArray(p.items)&&p.items.length&&p.items.length<=1500);
        for(const x of p.items){
          check(simple(x.name,100)&&x.name.trim()&&simple(x.roll,64)&&/^[a-zA-Z0-9._ /-]+$/.test(x.roll)&&norm(x.roll),'Check names and IDs.');
          const id=tagOf(x.roll),old=students[id],prefix=norm(x.roll).match(/^(SP|FA)\d{2}(BCS|BDS|BCY|BAI|BCE)/);
          check(!prefix||prefix[0]===norm(b),x.roll+' belongs to another batch.');
          if(old){check(old.batch===b&&sameName(x.name,old.name)&&old.section===section,'Check existing ID '+x.roll+' in '+old.batch+' / '+old.section);continue}
          students[id]={name:x.name.trim(),roll:x.roll.trim().toUpperCase(),batch:b,section,ready:false};
        }
      }
    }
    const next=await seal('#directory',{students,grants});check(next.length<1750000,'Directory storage limit reached.');
    const ops=[q("INSERT INTO registers(owner,part,box) VALUES ('#directory',0,?) ON CONFLICT(owner,part) DO UPDATE SET box=excluded.box WHERE registers.box=?",next,box)];
    if(extra)ops.push(extra(next));
    ops.push(audit('Directory '+cmd+' '+b,a.user));
    fresh((await env.DB.batch(ops))[0].meta.changes);
    return cmd==='face'||cmd==='remove'?{saved:true}:list();
  }
  async function home(a,override=false){
    let me=info(a);if(override){me.admin=true;me.temp=false}
    if(me.temp||a.role==='student')return {me};
    const place=await campusPlace();
    if(a.role==='teacher')return {me,place,rows:await load(a)};
    const teachers=(await q("SELECT * FROM accounts WHERE role='teacher' ORDER BY user").all()).results.map(info);
    const log=(await q('SELECT at,action,user FROM audit ORDER BY id DESC LIMIT 100').all()).results.reverse();
    return {me,place,teachers,audit:log};
  }
  async function authenticate(a,pass){
    check(a&&a.active&&simple(pass,128),authFail,'auth');
    check(a.untilms<=Date.now(),'Too many attempts. Wait a minute before retrying.','auth');
    if(!await matches(pass,a)){
      await q('UPDATE accounts SET fails=fails+1,untilms=CASE WHEN fails>=4 THEN ? ELSE 0 END WHERE user=? AND epoch=?',Date.now()+60000,a.user,a.epoch).run();
      throw new Fault(authFail,'auth');
    }
    if(a.fails)await q('UPDATE accounts SET fails=0,untilms=0 WHERE user=? AND epoch=?',a.user,a.epoch).run();
  }
  if(op==='login'){
    const user=String(p.user||'').trim().toLowerCase();
    check(username.test(user),authFail,'auth');
    let a=await account(user);
    if(!a&&user==='admin'){
      check(env.INITIAL_SALT&&env.INITIAL_VERIFIER&&env.DATA_KEY,'Campus has not been initialized.');
      await q("INSERT OR IGNORE INTO accounts(user,name,role,salt,verifier,created) VALUES ('admin','Administrator','admin',?,?,?)",env.INITIAL_SALT,env.INITIAL_VERIFIER,Date.now()).run();
      a=await account(user);
    }
    check(a&&a.role===p.role,authFail,'auth');await authenticate(a,p.password);

    const token=b64(rand(32)),id=await hash(token);a.lastLogin=Date.now();
    let batch=await env.DB.batch([q('DELETE FROM tokens WHERE expires<=?',Date.now()),
      q('UPDATE accounts SET lastLogin=? WHERE user=? AND epoch=? AND active=1',a.lastLogin,user,a.epoch),
      q('INSERT INTO tokens(id,user,epoch,expires) SELECT ?,user,epoch,? FROM accounts WHERE user=? AND epoch=? AND active=1',id,Date.now()+12*HOUR,user,a.epoch)]);
    check(batch[2].meta.changes,authFail,'auth');
    return {...await home(a),token};
  }
  const token=request.headers.get('x-faceattend-token')||(request.headers.get('authorization')||'').replace(/^Bearer /,'');
  const id=await hash(token);
  if(op==='logout'){await q('DELETE FROM tokens WHERE id=?',id).run();return {}}
  const a=await q('SELECT a.*,t.kiosk,t.owner FROM accounts a JOIN tokens t ON t.user=a.user AND a.epoch=t.epoch WHERE a.active=1 AND t.id=? AND t.expires>?',id,Date.now()).first();
  check(a,'Session ended or account changed. Please sign in again.','expired');
  const admin=a.role==='admin';
  if(a.kiosk){
    if(op==='leave'){
      await authenticate(a,p.password);
      const result=admin?await home(await account(a.owner),true):await home(a);
      await q("UPDATE tokens SET kiosk='',owner='' WHERE id=?",id).run();
      return result;
    }
    check(op==='hit','Student mode is locked.');
  }else{
    if(op==='password'){
      if(!a.temp)await authenticate(a,p.current);
      const [salt,verifier]=await credentials(p.password);
      check(!await matches(p.password,a),'Choose a different password.');
      const tag=b64(rand(16));
      const r=await env.DB.batch([q('UPDATE accounts SET salt=?,verifier=?,fails=0,untilms=0,temp=0,epoch=epoch+1,tag=? WHERE user=? AND epoch=? AND active=1',salt,verifier,tag,a.user,a.epoch),
        q('UPDATE tokens SET epoch=epoch+1 WHERE id=? AND EXISTS(SELECT 1 FROM accounts WHERE user=? AND tag=?)',id,a.user,tag)]);
      check(r[1].meta.changes,'Please sign in again.','expired');
      return home(await account(a.user));
    }
    check(!a.temp,'Set a personal password first.');

    if(a.role==='student'){
      if(op==='home')return home(a);
      check(op==='mine','Access denied.');return mine(a,p);
    }
    if(op==='directory')return directory(a,admin,p);
    if(op==='home')return home(a);
    if(op==='verify'){await authenticate(a,p.password);return {}}
    if(admin&&op==='students')return {items:(await q("SELECT user,name,active,temp,lastLogin FROM accounts WHERE role='student' ORDER BY user").all()).results.map(x=>({...x,active:!!x.active,temp:!!x.temp}))};
    if(admin&&op==='place'){
      if(p.place===null)await q("DELETE FROM registers WHERE owner='#place'").run();
      else{
        check(spot(p.place)&&Number.isFinite(p.place.radius)&&p.place.radius>=50&&p.place.radius<=5000,'Choose a radius of 50 to 5000 metres.');
        const {lat,lng,radius}=p.place;
        await q("INSERT OR REPLACE INTO registers(owner,part,box) VALUES ('#place',0,?)",await seal('#place',{lat,lng,radius})).run();
      }
      await audit(p.place?'Campus area set':'Campus area removed',a.user).run();return home(a);
    }
    if(admin&&['create','reset','status','remove'].includes(op)){
      const user=String(p.user||'').trim().toLowerCase(),name=String(p.name||'').trim();
      check(username.test(user)&&user!=='admin','Choose a unique username of 3–40 letters, numbers, dots, dashes or underscores.');
      const pupil=(op==='create'?p.role:(await account(user))?.role)==='student',what=pupil?'Student':'Teacher';
      let sql,label;
      if(op==='create'){
        check(name&&name.length<=80,'Enter a name.');
        const [salt,verifier]=await credentials(p.password);
        sql=q("INSERT OR IGNORE INTO accounts(user,name,role,salt,verifier,created) VALUES (?,?,?,?,?,?)",user,name,pupil?'student':'teacher',salt,verifier,Date.now());label=what+' created';
      }else if(op==='reset'){
        const [salt,verifier]=await credentials(p.password);
        sql=q("UPDATE accounts SET temp=1,salt=?,verifier=?,epoch=epoch+1,fails=0,untilms=0 WHERE user=? AND role<>'admin'",salt,verifier,user);label='Password reset';
      }else if(op==='remove'){
        // Batch rights go first, so that a new teacher with this username does not inherit them.
        const {box,students,grants}=await directoryState();
        if(box&&Object.values(grants).some(g=>g['@'+user])){
          for(const g of Object.values(grants))delete g['@'+user];
          fresh((await q("UPDATE registers SET box=? WHERE owner='#directory' AND part=0 AND box=?",await seal('#directory',{students,grants}),box).run()).meta.changes);
        }
        const done=await env.DB.batch([q("DELETE FROM accounts WHERE user=? AND role<>'admin'",user),q('DELETE FROM tokens WHERE user=? OR owner=?',user,user),q('DELETE FROM registers WHERE owner=?',user),audit(what+' deleted',user)]);
        check(done[0].meta.changes,'Account not found.');
        return pupil?{}:home(a);
      }else{
        check(typeof p.active==='boolean');sql=q("UPDATE accounts SET active=?,epoch=epoch+1 WHERE user=? AND role<>'admin'",+p.active,user);label=p.active?'Access enabled':'Access disabled';
      }
      check((await sql.run()).meta.changes,what+' not found or username already taken.');
      await audit(label,user).run();return pupil?{}:home(a);
    }
    if(op==='watch'&&admin&&!p.owner)return home(a);
    check(['watch','inspect','commit','begin'].includes(op)&&(admin||(!p.owner&&op!=='inspect')),'Access denied.');
  }
  const owner=a.kiosk?a.owner:p.owner;
  const target=admin&&username.test(owner||'')?await account(owner):a;
  check(target&&target.role==='teacher','Select a teacher.');
  if(op==='watch'||op==='inspect')return op==='watch'&&p.revision===target.revision?{same:true}:home(target,admin);
  if(op!=='hit')fresh(p.revision===target.revision);
  const rows=await load(target),created={},user=target.user,rev=target.revision;
  let result,label=admin?'Administrator edited register':'Register saved';
  if(op==='begin'||op==='hit'){
    const sid=op==='begin'?p.sid:a.kiosk;
    check(uid.test(sid)&&rows['sessions/'+sid],'Session unavailable.');
    const s=JSON.parse(rows['sessions/'+sid]);editable(s,admin);
    check(!s.closed&&s.ids.length,'Session is closed or empty.');
    if(op==='begin'){
      if(!admin)await onCampus(p.at);
      fresh((await q("UPDATE tokens SET kiosk=?,owner=? WHERE id=? AND kiosk='' AND EXISTS(SELECT 1 FROM accounts WHERE user=? AND revision=?)",sid,user,id,user,rev).run()).meta.changes);return {};
    }
    result=match(await withFaces(rows,s,user),s,p);
    if(result.status!=='done')return result;
    rows['sessions/'+sid]=JSON.stringify(s);label='Tablet check-in';
  }else{
    check(op==='commit'&&object(p.diff));
    for(let [k,v] of Object.entries(p.diff)){
      check(/^(prefs|(?:courses|people|sessions)\/[a-f0-9]{20})$/.test(k),'Invalid record key.');
      if(v===rows[k])continue;
      check(admin||k.startsWith('sessions/'),'Only administrators can change courses and students.');
      const session=k.startsWith('sessions/'),prev=session&&rows[k]?JSON.parse(rows[k]):null;
      if(prev)editable(prev,admin);
      if(v===null){delete rows[k];if(prev)label=(admin?'Administrator':'Teacher')+' deleted session · '+prev.date;continue}
      check(simple(v,1500000),'Record too large.');
      const t=JSON.parse(v);check(object(t)&&(k==='prefs'||(uid.test(t.id)&&k.endsWith('/'+t.id))));
      if(session){
        for(const [pid,m] of Object.entries(t.marks||{})){
          if(m.v==='L')m.v='P';
          check(m.v==='P'||m.v==='A'||(m.v==='E'&&prev?.marks?.[pid]?.v==='E'),'Choose Present or Absent.');
        }
        v=JSON.stringify(t);
        if(!admin){
          check(uid.test(t.cid)&&rows['courses/'+t.cid],'Choose an assigned course.');
          const course=JSON.parse(rows['courses/'+t.cid]);
          check(prev?prev.cid===t.cid:!course.archived,'This course is unavailable.');
          check(t.ids?.length&&JSON.stringify(t.ids)===JSON.stringify((prev||course).ids),'The assigned roster cannot change.');
        }
        if(prev)check(t.created===prev.created,'The original session time cannot change.');
        else{
          t.created=Number.isSafeInteger(t.created)&&t.created>0?Math.min(t.created,Date.now()):Date.now();
          created[t.id]=t.created;v=JSON.stringify(t);
        }
      }
      rows[k]=v;
    }
  }
  const counts={nclasses:0,npeople:0,nsessions:0};validate(rows,counts);
  const content=enc.encode(JSON.stringify(rows));check(content.length<16000000,'Register is over 16 MB. Export older records first.');
  const iv=rand(12),tag=b64(rand(16));
  const box=b64(iv)+b64(new Uint8Array(await crypto.subtle.encrypt(params(user,rev+1,iv),await key(),content)));
  // Every statement is gated by the same unique transaction tag. A racing save cannot replace newer data.
  const guard='EXISTS (SELECT 1 FROM accounts WHERE user=? AND tag=?)';
  let batch=[q('UPDATE accounts SET tag=?,revision=revision+1,nclasses=?,npeople=?,nsessions=? WHERE user=? AND revision=? AND EXISTS (SELECT 1 FROM tokens t JOIN accounts a ON a.user=t.user WHERE t.id=? AND t.kiosk=? AND a.active=1 AND a.epoch=t.epoch AND t.expires>?)',tag,counts.nclasses,counts.npeople,counts.nsessions,user,rev,id,a.kiosk,Date.now()),
    q('DELETE FROM registers WHERE owner=? AND '+guard,user,user,tag)];
  for(let i=0;i<box.length;i+=500000)batch.push(q('INSERT INTO registers(owner,part,box) SELECT ?,?,? WHERE '+guard,user,i/500000,box.slice(i,i+500000),user,tag));
  if(admin||label.includes('deleted'))batch.push(q('INSERT INTO audit(at,action,user) SELECT ?,?,? WHERE '+guard,Date.now(),label,user,user,tag));
  fresh((await env.DB.batch(batch))[0].meta.changes===1);
  return result||{revision:rev+1,created};
}
function reply(value,status=200){
  return Response.json({...value,now:Date.now(),v:5},{status,headers:{'Cache-Control':'no-store','X-Content-Type-Options':'nosniff','Referrer-Policy':'no-referrer'}});
}
export default {
  async fetch(request,env){
    const path=new URL(request.url).pathname;
    if(request.method==='GET'&&path==='/'){
      try{
        await env.DB.prepare('SELECT 1 FROM accounts LIMIT 1').first();
        const ready=!!(env.DATA_KEY&&env.INITIAL_SALT&&env.INITIAL_VERIFIER);
        return reply({service:'FaceAttend Campus',version:5,ready},ready?200:503);
      }catch{return reply({ready:false},503)}
    }
    if(path!=='/api'||request.method!=='POST')return reply({ok:false},404);
    try{return reply({ok:true,...await api(request,env)})}
    catch(e){
      if(e instanceof Fault)return reply({ok:false,code:e.code,error:e.message});
      if(e instanceof SyntaxError||e instanceof TypeError)return reply({ok:false,code:'data',error:'Invalid record or request.'});
      return reply({ok:false,code:'connection',error:'Campus unavailable. Please retry.'});
    }
  }
};

