// Copies teachers, registers, batches, batch rights and faces from one campus server to another.
// It only reads the first server, never replaces different records on the second, and may be run again.
//   npm run move -- https://old.example https://new.example
import {createInterface} from 'node:readline';
import {isDeepStrictEqual} from 'node:util';
import {Writable} from 'node:stream';
import {pathToFileURL} from 'node:url';

const norm=x=>String(x).toUpperCase().replace(/[\s-]+/g,''),plain=x=>x.trim().replace(/\s+/g,' ').toLowerCase();
// Late is an old mark. Every save has turned it into Present since version 4.
function today(k,v){
  const x=JSON.parse(v);
  if(k.startsWith('sessions/'))for(const m of Object.values(x.marks))if(m.v==='L')m.v='P';
  return x;
}
// The timetable import makes courses without students. Those, and settings without any session, hold nothing to lose.
function blank(k,have){
  const sessions=Object.keys(have).filter(x=>x.startsWith('sessions/')).map(x=>JSON.parse(have[x]));
  if(k==='prefs')return !sessions.length;
  return k.startsWith('courses/')&&!JSON.parse(have[k]).ids.length&&!sessions.some(s=>'courses/'+s.cid===k);
}
// Pieces that stay far below the 4.5 MB request limit. A register is valid after each: people, courses, sessions.
export function pieces(diff,limit=2500000){
  const rank=k=>k==='prefs'?0:k.startsWith('people/')?1:k.startsWith('courses/')?2:3,out=[];let size=Infinity;
  for(const k of Object.keys(diff).sort((a,b)=>rank(a)-rank(b))){
    // Every character of a record may need more than one byte.
    const n=Buffer.byteLength(JSON.stringify(diff[k]))+k.length+8;
    if(size+n>limit){out.push({});size=0}
    out.at(-1)[k]=diff[k];size+=n;
  }
  return out;
}

/// `from` and `to` are signed-in administrators: (op,args) => reply, and throw when refused.
export async function move(from,to,firstPassword,say=console.log){
  const report={extra:[],teachers:0,people:0,courses:0,sessions:0,students:0,faces:0,rescan:[],problems:[]};
  const problem=(what,e)=>{report.problems.push(what+': '+(e.message||e));say('  PROBLEM '+report.problems.at(-1))};
  const teachers=(await from('home')).teachers,registers=new Map(),present=new Set((await to('home')).teachers.map(t=>t.user));
  for(const t of teachers){
    say('Teacher '+t.user);
    try{
      const {rows}=await from('inspect',{owner:t.user});registers.set(t.user,rows);
      if(!present.has(t.user)){
        await to('create',{user:t.user,name:t.name,password:firstPassword});
        if(!t.active)await to('status',{user:t.user,active:false});
      }
      let {me,rows:have}=await to('inspect',{owner:t.user});
      const differs=Object.keys(have).filter(k=>!rows[k]||!isDeepStrictEqual(today(k,have[k]),today(k,rows[k])));
      if(!differs.every(k=>blank(k,have)))throw Error('the new server already has other records for this teacher, so nothing was replaced');
      const missing=Object.fromEntries([...Object.keys(rows).filter(k=>!have[k]),...differs].map(k=>[k,rows[k]??null]));
      let revision=me.revision;
      for(const diff of pieces(missing))({revision}=await to('commit',{owner:t.user,revision,diff}));
      ({rows:have}=await to('inspect',{owner:t.user}));
      const keys=Object.keys(rows);
      if(keys.length!==Object.keys(have).length||!keys.every(k=>have[k]&&isDeepStrictEqual(today(k,have[k]),today(k,rows[k]))))throw Error('the copy is not identical');
      report.teachers++;
      for(const k of keys)if(k!=='prefs')report[k.split('/')[0]]++;
    }catch(e){problem('Teacher '+t.user,e)}
  }
  for(const user of present)if(!teachers.some(t=>t.user===user))report.extra.push(user);
  const {counts}=await from('directory',{cmd:'catalog'});
  for(const batch of Object.keys(counts)){
    say('Batch '+batch);
    try{
      const {items,rights}=await from('directory',{cmd:'list',batch}),sections=Map.groupBy(items,x=>x.section);
      for(const [section,list] of sections)for(let i=0;i<list.length;i+=1000)
        await to('directory',{cmd:'add',batch,section,items:list.slice(i,i+1000).map(({name,roll})=>({name,roll}))});
      for(const [user,level] of Object.entries(rights))
        try{await to('directory',{cmd:'grant',batch,user:user.slice(1),level})}catch(e){problem('Batch right '+batch+' '+user,e)}
      const there=new Map((await to('directory',{cmd:'list',batch})).items.map(x=>[norm(x.roll),x]));
      for(const x of items){
        const y=there.get(norm(x.roll));
        if(!y||y.name!==x.name){problem('Student '+x.roll,'was not copied');continue}
        report.students++;
        if(!x.ready)continue;
        if(y.ready){report.faces++;continue}
        // The server never gives out a face from the campus list. A teacher's register may hold the same one.
        const source=teachers.find(t=>Object.entries(registers.get(t.user)||{}).some(([k,v])=>{
          if(!k.startsWith('people/'))return false;
          const p=JSON.parse(v);return norm(p.roll)===norm(x.roll)&&plain(p.name)===plain(x.name)&&p.consent&&p.face;
        }));
        try{
          if(!source)throw 0;
          await to('directory',{cmd:'face',batch,roll:x.roll,consent:true,source:source.user});report.faces++;
        }catch(e){report.rescan.push(x.roll+' '+x.name+(e?' ('+e.message+')':''))}
      }
    }catch(e){problem('Batch '+batch,e)}
  }
  return report;
}

async function signIn(address,password){
  let token='';
  const call=async(op,args={})=>{
    const r=await fetch(address+'/api',{method:'POST',redirect:'error',headers:{'content-type':'application/json','x-faceattend-token':token},body:JSON.stringify({op,args}),signal:AbortSignal.timeout(90000)});
    if(!r.ok)throw Error('The server answered '+r.status+'.');
    const reply=await r.json();if(!reply.ok)throw Error(reply.error);return reply;
  };
  const r=await call('login',{role:'admin',user:'admin',password});token=r.token;
  if(r.me.temp){await call('logout');throw Error('Sign in to the app first and choose your own administrator password.')}
  return call;
}

async function main(){
  const origins=process.argv.slice(2).map(x=>new URL(x));
  if(origins.length!==2||origins.some(u=>u.protocol!=='https:')||origins[0].origin===origins[1].origin)throw Error('Give two https addresses: the old server, then the new one.');
  if(!process.stdin.isTTY)throw Error('Run this in a terminal window. It asks for passwords.');
  const [old,next]=origins.map(u=>u.origin);
  let hidden=false;
  const output=new Writable({write(s,_,done){if(!hidden)process.stdout.write(s);done()}});
  const rl=createInterface({input:process.stdin,output,terminal:true});
  const ask=q=>new Promise(done=>{process.stdout.write(q+' ');hidden=true;rl.question('',x=>{hidden=false;process.stdout.write('\n');done(x)})});
  rl.on('SIGINT',()=>process.exit(1));
  console.log('What you type stays invisible. Nothing is changed on '+old+'.\n');
  const from=await signIn(old,await ask('OLD server administrator password:')),there=[from];
  try{
    const to=await signIn(next,await ask('NEW server administrator password:'));there.push(to);
    let first='';
    while(first.trim().length<10||first.length>128)first=await ask('First password for all moved teachers (10 or more characters):');
    rl.close();
    const r=await move(from,to,first);
    console.log(`\nCopied and compared: ${r.teachers} teachers, ${r.courses} courses, ${r.people} class entries, ${r.sessions} sessions.\nCampus list: ${r.students} students, ${r.faces} faces.`);
    if(r.extra.length)console.log(`\n${r.extra.length} teachers are only on the new server and were left alone:\n  `+r.extra.join('\n  '));
    if(r.rescan.length)console.log(`\n${r.rescan.length} faces must be scanned again:\n  `+r.rescan.join('\n  '));
    console.log(r.problems.length?`\nNOT COMPLETE, ${r.problems.length} problems:\n  `+r.problems.join('\n  '):'\nCOMPLETE');
    process.exitCode=r.problems.length?1:0;
  }finally{rl.close();for(const call of there)await call('logout').catch(()=>{})}
}
if(import.meta.url===pathToFileURL(process.argv[1]||'').href)main().catch(e=>{console.error('\nStopped: '+e.message);process.exit(1)});
