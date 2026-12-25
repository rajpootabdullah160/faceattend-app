// The attendance rules of the app, without any page code. Checked by dashboard-test.mjs.
export const here=v=>v==='P'||v==='L';
export const rate=(a,n)=>n?Math.round(a/n*1000)/10:null;

/// Where one student is heading. The same rule as lib/domain/outlook.dart in the app.
export function outlook(marks,target){
  const counted=marks.filter(v=>here(v)||v==='A').map(here),total=counted.length,present=counted.filter(Boolean).length;
  const last=counted.slice(-5),pace=last.length?last.filter(Boolean).length/last.length:0;
  const low=total>0&&present*100<target*total,projected=total?(present+10*pace)/(total+10)*100:100;
  const level=!total?'none':low?'low':total>=4&&projected<target?'risk':'ok';
  const spare=low||target<=0?0:Math.floor(present*100/target-total+1e-9);
  const needed=!low?0:target>=100?null:Math.ceil((target*total-100*present)/(100-target)-1e-9);
  const room=spare?'Can miss '+spare+(spare===1?' class':' classes'):'Cannot miss the next class';
  const n=k=>k+(k===1?' class':' classes');
  const advice={none:'No finished classes yet',risk:'Heading below '+target+'%. '+room,ok:room,
    low:needed===null?'The target can no longer be reached':'Must attend the next '+n(needed)}[level];
  return {present,total,rate:rate(present,total),level,spare,needed,advice};
}

/// Turns one teacher's rows into records. Face numbers are dropped at once.
export function register(user,name,rows){
  const all=prefix=>Object.entries(rows).filter(([k])=>k.startsWith(prefix)).map(([,v])=>JSON.parse(v));
  return {user,name,target:rows.prefs?JSON.parse(rows.prefs).target:75,courses:all('courses/').filter(c=>!c.archived),
    people:new Map(all('people/').map(p=>[p.id,{name:p.name,roll:p.roll}])),
    sessions:all('sessions/').filter(s=>s.closed).sort((a,b)=>(a.date+a.start).localeCompare(b.date+b.start))};
}

export function monday(day){
  const d=new Date(day+'T00:00:00Z');d.setUTCDate(d.getUTCDate()-(d.getUTCDay()+6)%7);return d.toISOString().slice(0,10);
}

/// Totals of the finished classes in the chosen scope. Courses, weeks and the headline count the same marks.
export function summary(registers,{teacher='',batch='',since=''}={}){
  const courses=[],weeks=new Map();let present=0,total=0,classes=0;
  for(const r of registers)if(!teacher||r.user===teacher)for(const c of r.courses)if(!batch||c.batch===batch){
    const all=r.sessions.filter(s=>s.cid===c.id),row={id:c.id,teacher:r.name,user:r.user,name:c.name,section:c.section,batch:c.batch||'',target:r.target,classes:0,present:0,total:0,students:[]};
    for(const s of all)if(s.date>=since){
      const marks=s.ids.map(i=>s.marks[i]?.v).filter(v=>here(v)||v==='A'),n=marks.filter(here).length,key=monday(s.date);
      const w=weeks.get(key)||{week:key,present:0,total:0,classes:0};
      for(const x of [row,w]){x.present+=n;x.total+=marks.length;x.classes++}
      weeks.set(key,w);present+=n;total+=marks.length;classes++;
    }
    // A student's own outlook always uses the whole course.
    for(const id of c.ids)if(r.people.has(id))row.students.push({...r.people.get(id),course:row,...outlook(all.filter(s=>s.ids.includes(id)).map(s=>s.marks[id]?.v||'U'),r.target)});
    row.rate=rate(row.present,row.total);row.low=row.students.filter(s=>s.level==='low').length;row.risk=row.students.filter(s=>s.level==='risk').length;
    courses.push(row);
  }
  return {courses,weeks:[...weeks.values()].sort((a,b)=>a.week.localeCompare(b.week)).map(w=>({...w,rate:rate(w.present,w.total)})),present,total,classes,rate:rate(present,total)};
}

/// Quotes every field and stops spreadsheets from running text as a formula.
export function csv(rows){
  return '\uFEFF'+rows.map(r=>r.map(x=>{let v=String(x??'');if(/^[\s\u0000-\u001f]*[=+@-]/.test(v))v="'"+v;return '"'+v.replaceAll('"','""')+'"'}).join(',')).join('\r\n');
}
