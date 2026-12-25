// Runs the original campus worker on this computer only, with an empty database in memory.
// node campus.mjs <cloud folder> <first administrator password>
import {DatabaseSync} from 'node:sqlite';
import {randomBytes,pbkdf2Sync} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {createServer} from 'node:http';
import {pathToFileURL} from 'node:url';
const [,,cloud,first]=process.argv;
const {default:worker}=await import(pathToFileURL(cloud+'/worker/index.js'));
const db=new DatabaseSync(':memory:');
db.exec(readFileSync(cloud+'/drizzle/0000_attendance.sql','utf8'));
const salt=randomBytes(16);
const env={DATA_KEY:randomBytes(32).toString('base64'),INITIAL_SALT:salt.toString('base64'),INITIAL_VERIFIER:pbkdf2Sync(first,salt,100000,32,'sha256').toString('base64'),
 DB:{prepare(sql){let s=db.prepare(sql),args=[];return {bind(...v){args=v;return this},first(){return s.get(...args)},all(){return {results:s.all(...args)}},run(){return {meta:s.run(...args)}}}},
 batch(arr){db.exec('BEGIN');try{const out=arr.map(x=>x.run());db.exec('COMMIT');return out}catch(e){db.exec('ROLLBACK');throw e}}}};
const server=createServer(async(req,res)=>{
 try{
  const chunks=[];for await(const c of req)chunks.push(c);
  const r=await worker.fetch(new Request('http://127.0.0.1/api',{method:'POST',headers:req.headers,body:Buffer.concat(chunks)}),env);
  res.writeHead(r.status,Object.fromEntries(r.headers));res.end(await r.text());
 }catch(e){res.writeHead(500);res.end(String(e))}
}).listen(0,'127.0.0.1',()=>console.log('ready:'+server.address().port));
