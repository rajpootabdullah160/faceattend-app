// Gives a Turso (libSQL) database the few D1 calls that worker/index.js uses.
import {readFileSync} from 'node:fs';
const answer=r=>({results:r.rows.map(row=>Object.fromEntries(r.columns.map((c,i)=>[c,row[i]]))),meta:{changes:r.rowsAffected}});
export function database(client){
  let made;
  // The first request to an empty database creates the tables.
  const ready=()=>made??=(async()=>{
    const {rows}=await client.execute("SELECT 1 FROM sqlite_master WHERE name='accounts'");
    if(rows.length)return;
    const sql=readFileSync(new URL('drizzle/0000_attendance.sql',import.meta.url),'utf8');
    await client.batch(sql.replace(/CREATE (TABLE|INDEX) /g,'CREATE $1 IF NOT EXISTS ').split('--> statement-breakpoint'),'write');
  })().catch(e=>{made=null;throw e});
  const prepare=(sql,args=[])=>{
    const run=async()=>{await ready();return answer(await client.execute({sql,args}))};
    return {sql,args,bind:(...v)=>prepare(sql,v),run,all:run,first:async()=>(await run()).results[0]??null};
  };
  // One transaction: all statements are saved or none.
  const batch=async list=>{await ready();return (await client.batch(list.map(({sql,args})=>({sql,args})),'write')).map(answer)};
  return {prepare,batch};
}
