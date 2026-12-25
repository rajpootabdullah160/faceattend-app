// The new server and dashboard on this computer only, with invented records in memory.
//   npm run demo      then open the address it prints. Ctrl+C erases everything.
import {DatabaseSync} from 'node:sqlite';
import {randomBytes,pbkdf2Sync} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {createServer} from 'node:http';
import {extname} from 'node:path';
import {fileURLToPath} from 'node:url';
import worker from '../worker/index.js';
process.chdir(fileURLToPath(new URL('..',import.meta.url)));
const db=new DatabaseSync(':memory:');
db.exec(readFileSync('drizzle/0000_attendance.sql','utf8'));
const pass=()=>randomBytes(9).toString('base64url'),salt=randomBytes(16),first=pass(),admin=pass();
const env={DATA_KEY:randomBytes(32).toString('base64'),INITIAL_SALT:salt.toString('base64'),INITIAL_VERIFIER:pbkdf2Sync(first,salt,100000,32,'sha256').toString('base64'),
 DB:{prepare(sql){let s=db.prepare(sql),args=[];return {bind(...v){args=v;return this},first(){return s.get(...args)},all(){return {results:s.all(...args)}},run(){return {meta:s.run(...args)}}}},
 batch(arr){db.exec('BEGIN');try{const out=arr.map(x=>x.run());db.exec('COMMIT');return out}catch(e){db.exec('ROLLBACK');throw e}}}};
const port=Number(process.env.PORT||8791),origin='http://127.0.0.1:'+port;
let token='';
async function req(op,args={}){
  const r=await(await worker.fetch(new Request(origin+'/api',{method:'POST',headers:{'x-faceattend-token':token},body:JSON.stringify({op,args})}),env)).json();
  if(!r.ok)throw Error(op+': '+r.error);return r;
}
({token}=await req('login',{role:'admin',user:'admin',password:first}));
await req('password',{password:admin});
// Invented people, with attendance that differs per student and falls for some of them.
const id=(...x)=>x.map(n=>n.toString(16).padStart(5,'0')).join(''),day=n=>new Date(Date.now()-n*864e5).toISOString().slice(0,10);
const courses=[['Mobile App Development','SP24-BAI'],['Machine Learning','SP24-BAI'],['Databases','FA24-BCS'],['Statistics','FA24-BDS'],['Networks','SP25-BCY']];
for(let t=0;t<5;t++){
  await req('create',{user:'demo.'+(t+1),name:'Demo Teacher '+(t+1),password:pass()+'-demo'});
  const diff={prefs:JSON.stringify({name:'Demo Teacher '+(t+1),org:'',target:75,threshold:.77})},[name,batch]=courses[t],ids=[];
  for(let p=0;p<24;p++){ids.push(id(1,t,p,0));diff['people/'+ids[p]]=JSON.stringify({id:ids[p],name:'Demo Student '+(t*24+p+1),roll:batch+'-'+String(p+1).padStart(3,'0')})}
  const cid=id(2,t,0,0);diff['courses/'+cid]=JSON.stringify({id:cid,ids,name,section:'A',batch,group:'A',room:'Lab '+(t+1),colour:'teal',grace:0,slots:[{day:t+1,time:'09:00'}]});
  for(let k=0;k<16;k++){
    const sid=id(3,t,k,0),marks={};
    ids.forEach((x,p)=>{const luck=(p*37+k*61+t*17)%100,chance=p%8===0?55:p%8===1&&k>10?35:92-k%4*3;marks[x]={v:luck<chance?'P':'A',t:'',o:'',m:'Manual',n:''}});
    diff['sessions/'+sid]=JSON.stringify({id:sid,cid,ids,marks,log:[],topic:'Week '+(k/2+1|0),grace:0,closed:1,created:1,date:day(56-k*3.5|0),start:'09:00'});
  }
  await req('commit',{owner:'demo.'+(t+1),revision:0,diff});
}
await req('status',{user:'demo.5',active:false});
const mime={'.html':'text/html; charset=utf-8','.css':'text/css','.js':'text/javascript','.ttf':'font/ttf'};
createServer(async(q,res)=>{
  try{
    if(q.headers.host!=='127.0.0.1:'+port||(q.headers.origin&&q.headers.origin!==origin))return res.writeHead(403).end();
    const path=new URL(q.url,origin).pathname;
    if(path==='/api'){
      const chunks=[];for await(const c of q)chunks.push(c);
      const r=await worker.fetch(new Request(origin+'/api',{method:q.method,headers:q.headers,body:q.method==='POST'?Buffer.concat(chunks):undefined}),env);
      res.writeHead(r.status,Object.fromEntries(r.headers));return res.end(await r.text());
    }
    if(path==='/')return res.writeHead(302,{Location:'/admin/'}).end();
    const name=path.match(/^\/admin\/([a-z]*(?:\.[a-z]+)?)$/)?.[1];
    if(name===undefined)throw 0;
    const file='dashboard/'+(name||'index.html'),data=readFileSync(file);
    res.writeHead(200,{'Content-Type':mime[extname(file)],'Cache-Control':'no-store'});res.end(data);
  }catch{res.writeHead(404).end()}
}).listen(port,'127.0.0.1',()=>console.log('Demo '+origin+'/admin/\nUsername admin\nPassword '+admin));
