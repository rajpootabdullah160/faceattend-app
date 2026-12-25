import {register,summary,csv} from './attendance.js';

// The sign-in is kept in this page only. Reloading or closing it signs out here.
let token='',state=null;
const $=id=>document.getElementById(id);

/// Builds elements. Text from the server is only ever set as text.
function h(tag,props={},...kids){
  const e=document.createElement(tag);
  for(const [k,v] of Object.entries(props||{})){
    if(v===undefined||v===null||v===false)continue;
    if(k.startsWith('on'))e.addEventListener(k.slice(2),v);
    else if(k==='value')e.value=v;
    else e.setAttribute(k,v===true?'':v);
  }
  e.append(...kids.flat(3).filter(x=>x!==null&&x!==undefined&&x!==false));
  return e;
}
function s(tag,props={},...kids){
  const e=document.createElementNS('http://www.w3.org/2000/svg',tag);
  for(const [k,v] of Object.entries(props))e.setAttribute(k,v);
  e.append(...kids);return e;
}
const pct=v=>v===null?'–':v+'%';
const many=(n,one,more=one+'s')=>n.toLocaleString('en')+' '+(n===1?one:more);
const day=d=>new Date(d+'T00:00:00Z').toLocaleDateString('en-GB',{day:'numeric',month:'short',timeZone:'UTC'});
const moment=t=>t?new Date(t).toLocaleString('en-GB',{day:'numeric',month:'short',hour:'2-digit',minute:'2-digit'}):'Never';
let quiet;
function say(text){$('status').textContent=text;clearTimeout(quiet);quiet=setTimeout(()=>$('status').textContent='',6000)}

async function call(op,args={}){
  let r;
  try{r=await(await fetch('/api',{method:'POST',headers:{'content-type':'application/json','x-faceattend-token':token},body:JSON.stringify({op,args})})).json()}
  catch{throw Error('The campus server did not answer. Check the connection and try again.')}
  if(r.ok)return r;
  if(r.code==='expired'&&token){signOut(false);say('Your session ended. Sign in again.')}
  throw Error(r.error||'The campus server did not answer.');
}

// ------------------------------------------------------------------ Sign in

function field(label,props){return h('label',{class:'field'},h('span',{},label),h('input',props))}

/// Runs a form once at a time and shows what went wrong beside the button.
function form(kids,label,send){
  const error=h('p',{class:'error',role:'alert'}),button=h('button',{class:'main',type:'submit'},label);
  return h('form',{onsubmit:async e=>{
    e.preventDefault();if(button.disabled)return;
    button.disabled=true;error.textContent='';
    try{await send(Object.fromEntries(new FormData(e.target)))}catch(x){error.textContent=x.message}finally{button.disabled=false}
  }},kids,error,button);
}

function signInPage(){
  $('app').replaceChildren(h('main',{class:'door'},
    h('h1',{},'FaceAttend administration'),h('p',{},'Sign in with the administrator account of the Online Campus.'),
    form([field('Username',{name:'user',autocomplete:'username',required:true,autocapitalize:'none',spellcheck:'false'}),
      field('Password',{name:'password',type:'password',autocomplete:'current-password',required:true})],'Sign in',async f=>{
      const r=await call('login',{role:'admin',user:f.user,password:f.password});
      if(r.me.temp)throw Error('Set your own password in the FaceAttend app first, then sign in here.');
      token=r.token;open(r);
    })));
  $('app').querySelector('input').focus();
}

function signOut(tell=true){
  if(tell&&token)call('logout').catch(()=>{});
  token='';state=null;document.querySelectorAll('dialog').forEach(d=>d.remove());signInPage();
}

// ------------------------------------------------------------------ Data

function open(home){
  state={home,registers:[],failed:[],loaded:0,view:'attendance',teacher:'',batch:'',period:'',query:'',level:'low',sort:'rate',up:true};
  draw();load();
}

/// Reads the registers side by side and shows what has arrived.
async function load(){
  const mine=state,todo=mine.home.teachers.filter(t=>t.nclasses);
  mine.registers=[];mine.failed=[];mine.loaded=0;mine.expect=todo.length;
  const queue=[...todo];
  await Promise.all([1,2,3,4].map(async()=>{
    for(let t;(t=queue.shift())&&state===mine;){
      try{mine.registers.push(register(t.user,t.name,(await call('inspect',{owner:t.user})).rows))}
      catch{mine.failed.push(t.name)}
      mine.loaded++;if(state===mine)draw();
    }
  }));
}
async function refresh(){
  const home=await call('home');if(!state)return;
  state.home=home;draw();await load();say('Records are up to date.');
}

// ------------------------------------------------------------------ Page

const views={attendance:['Attendance',attendanceView],students:['Students',studentsView],teachers:['Teachers',teachersView],activity:['Activity',activityView]};

function draw(){
  if(!state)return;
  // Keep the place of the keyboard while results arrive.
  const old=document.activeElement?.id,at=document.activeElement?.selectionStart;
  const busy=state.loaded<state.expect;
  $('app').replaceChildren(
    h('header',{},h('strong',{},'FaceAttend administration'),h('nav',{'aria-label':'Views'},Object.entries(views).map(([k,[label]])=>
      h('button',{id:'view-'+k,'aria-current':state.view===k?'page':null,onclick:()=>{state.view=k;state.query='';draw()}},label))),
      h('div',{class:'tools'},h('button',{id:'refresh',disabled:busy,onclick:()=>refresh().catch(e=>say(e.message))},busy?'Loading '+state.loaded+' of '+state.expect:'Refresh'),h('button',{id:'out',onclick:()=>signOut()},'Sign out'))),
    h('main',{},state.failed.length?h('p',{class:'warn',role:'alert'},'These registers could not be read and are missing below: '+state.failed.join(', ')+'. Refresh to try again.'):null,views[state.view][1]()));
  const now=old&&$(old);if(now){now.focus();if(at!=null&&now.setSelectionRange)now.setSelectionRange(at,at)}
}
function select(id,label,options){
  return h('label',{class:'pick'},h('span',{},label),h('select',{id,onchange:e=>{state[id]=e.target.value;draw()}},
    options.map(([v,text])=>h('option',{value:v,selected:state[id]===v},text))));
}
function scope(more){
  const staff=[...state.registers].sort((a,b)=>a.name.localeCompare(b.name));
  const batches=[...new Set(staff.flatMap(r=>r.courses.map(c=>c.batch).filter(Boolean)))].sort();
  return h('div',{class:'scope'},select('teacher','Teacher',[['','All teachers'],...staff.map(r=>[r.user,r.name])]),select('batch','Batch',[['','All batches'],...batches.map(b=>[b,b])]),more);
}
function save(name,rows){
  const url=URL.createObjectURL(new Blob([csv(rows)],{type:'text/csv'}));
  h('a',{href:url,download:name+'-'+new Date().toLocaleDateString('en-CA')+'.csv'}).click();setTimeout(()=>URL.revokeObjectURL(url),10000);
}
/// A table whose columns sort. Columns: key, label, cell, numeric.
function table(name,columns,rows,sorted=true){
  const key=columns.some(c=>c[0]===state.sort)?state.sort:columns[0][0],sign=state.up?1:-1;
  if(sorted)rows=[...rows].sort((a,b)=>{
    const x=a[key],y=b[key];
    if(x===null||y===null)return x===y?0:x===null?1:-1;
    return sign*(typeof x==='number'?x-y:String(x).localeCompare(String(y),'en',{numeric:true}));
  });
  return h('div',{class:'wide',tabindex:0,role:'region','aria-label':name},h('table',{},h('thead',{},h('tr',{},columns.map(([k,label,,num])=>
    h('th',{scope:'col',class:num?'num':null,'aria-sort':sorted&&k===key?(state.up?'ascending':'descending'):null},sorted&&k?h('button',{id:'sort-'+k,onclick:()=>{state.up=k===key?!state.up:true;state.sort=k;draw()}},label,k===key?h('span',{'aria-hidden':'true'},state.up?' ↑':' ↓'):null):label)))),
    h('tbody',{},rows.map(r=>h('tr',{},columns.map(([,,cell,num])=>h('td',{class:num?'num':null},cell(r))))))));
}
const empty=text=>h('p',{class:'empty'},state.loaded<state.expect?'Loading registers…':text);

// ------------------------------------------------------------------ Attendance

function meter(value,target){
  const bar=h('span',{class:'meter','aria-hidden':'true'},h('i',{class:value<target?'low':null}),h('b'));
  bar.children[0].style.width=(value||0)+'%';bar.children[1].style.left=target+'%';return bar;
}
function attendanceView(){
  const weeks=Number(state.period),since=weeks?new Date(Date.now()-weeks*7*864e5).toLocaleDateString('en-CA'):'';
  const t=summary(state.registers,{...state,since}),low=t.courses.reduce((n,c)=>n+c.low,0),risk=t.courses.reduce((n,c)=>n+c.risk,0);
  const go=level=>()=>{state.view='students';state.level=level;state.query='';draw()};
  return [h('h1',{},'Attendance'),scope(select('period','Period',[['','All classes'],['2','Last 2 weeks'],['4','Last 4 weeks'],['8','Last 8 weeks']])),
    t.classes?[h('section',{class:'lead'},
      h('div',{},h('p',{class:'big'},pct(t.rate)),h('p',{},t.present.toLocaleString('en')+' of '+many(t.total,'mark')+' present in '+many(t.classes,'finished class','finished classes')+'.'),
        h('div',{class:'care'},h('button',{id:'to-low',onclick:go('low')},h('b',{},low),' below target'),h('button',{id:'to-risk',onclick:go('risk')},h('b',{},risk),' at risk')),
        h('p',{class:'note'},'Counted per course over all of its classes, whatever period is chosen.')),
      chart(t.weeks)),
      h('div',{class:'title'},h('h2',{},'Courses'),h('button',{id:'csv',onclick:()=>save('courses',[['Course','Section','Batch','Teacher','Finished classes','Present','Marks','Attendance %','Students below target','Students at risk'],...t.courses.map(c=>[c.name,c.section,c.batch,c.teacher,c.classes,c.present,c.total,c.rate,c.low,c.risk])])},'Save as CSV')),
      table('Courses',[['name','Course',c=>[h('strong',{},c.name),h('small',{},[c.section,c.batch].filter(Boolean).join(' · '))]],['teacher','Teacher',c=>c.teacher],['classes','Classes',c=>c.classes,true],
        ['rate','Attendance',c=>c.rate===null?'–':h('span',{class:'rate'},meter(c.rate,c.target),pct(c.rate)),true],['low','Below target',c=>c.low||'–',true],['risk','At risk',c=>c.risk||'–',true]],t.courses),
      h('p',{class:'note'},'The dark line on each bar is the target of that teacher’s register.')]
    :empty('No finished classes match these choices.')];
}
/// Attendance per week, one line, with the exact numbers on hover, touch or the arrow keys.
function chart(weeks){
  const W=640,H=230,L=44,R=26,T=14,B=30,x=i=>weeks.length<2?(L+W-R)/2:L+i*(W-L-R)/(weeks.length-1),y=v=>T+(100-v)*(H-T-B)/100;
  const shown=weeks.filter(w=>w.rate!==null);weeks=shown;
  const tip=h('p',{class:'tip'}),svg=s('svg',{viewBox:`0 0 ${W} ${H}`,role:'img',tabindex:0,'aria-label':'Attendance per week. '+weeks.map(w=>'Week of '+day(w.week)+' '+w.rate+'%').join(', ')});
  for(const v of [0,25,50,75,100])svg.append(s('line',{x1:L,x2:W-R,y1:y(v),y2:y(v),class:'grid'}),s('text',{x:L-8,y:y(v)+4,'text-anchor':'end'},v+'%'));
  const step=Math.ceil(weeks.length/6);
  weeks.forEach((w,i)=>{if(i%step===0)svg.append(s('text',{x:x(i),y:H-8,'text-anchor':'middle'},day(w.week)))});
  if(weeks.length>1)svg.append(s('polyline',{points:weeks.map((w,i)=>x(i)+','+y(w.rate)).join(' '),class:'line'}));
  const cross=s('line',{y1:T,y2:H-B,class:'cross'}),dot=s('circle',{r:5,class:'dot'});svg.append(cross,dot);
  let at=weeks.length-1;
  const point=i=>{at=Math.max(0,Math.min(weeks.length-1,i));const w=weeks[at];
    cross.setAttribute('x1',x(at));cross.setAttribute('x2',x(at));dot.setAttribute('cx',x(at));dot.setAttribute('cy',y(w.rate));
    tip.replaceChildren(h('b',{},pct(w.rate)),' in the week of '+day(w.week)+', '+w.present+' of '+w.total+' in '+many(w.classes,'class','classes'))};
  svg.addEventListener('pointermove',e=>{const b=svg.getBoundingClientRect(),px=(e.clientX-b.left)/b.width*W;point(weeks.length<2?0:Math.round((px-L)/((W-L-R)/(weeks.length-1))))});
  svg.addEventListener('keydown',e=>{const d={ArrowLeft:-1,ArrowRight:1}[e.key];if(d){e.preventDefault();point(at+d)}});
  if(!weeks.length)return h('p',{class:'empty'},'No marks in this period.');
  point(at);
  return h('figure',{},h('figcaption',{},'Attendance per week'),svg,tip);
}

// ------------------------------------------------------------------ Students

const levels={low:'Below target',risk:'At risk',all:'All students'},names={low:'Below target',risk:'At risk',ok:'On track',none:'No classes'};
function studentsView(){
  const all=summary(state.registers,state).courses.flatMap(c=>c.students).map(x=>({...x,courseName:x.course.name,teacher:x.course.teacher}));
  const q=state.query.trim().toLowerCase(),found=all.filter(x=>!q||(x.name+' '+x.roll).toLowerCase().includes(q)),rows=found.filter(x=>state.level==='all'||x.level===state.level);
  const list=h('div',{id:'list'},rows.length?table('Students',[['roll','Student',x=>[h('strong',{},x.name),h('small',{},x.roll)]],['courseName','Course',x=>[x.courseName,h('small',{},x.teacher)]],
    ['rate','Attendance',x=>x.rate===null?'–':[pct(x.rate),h('small',{},x.present+' of '+x.total)],true],['level','Status',x=>h('span',{class:'tag '+x.level},names[x.level])],['advice','What is next',x=>x.advice]],rows)
    :empty(q?'No student matches this search.':state.level==='low'?'No one is below the target.':state.level==='risk'?'No one is heading below the target.':'No students in this selection.'));
  return [h('h1',{},'Students'),scope(h('label',{class:'pick'},h('span',{},'Name or registration number'),h('input',{id:'query',type:'search',value:state.query,oninput:e=>{state.query=e.target.value;draw()}}))),
    h('div',{class:'title'},h('div',{class:'tabs',role:'group','aria-label':'Status'},Object.entries(levels).map(([k,label])=>h('button',{id:'level-'+k,'aria-pressed':String(state.level===k),onclick:()=>{state.level=k;draw()}},label+' ('+(k==='all'?found:found.filter(x=>x.level===k)).length+')'))),
      h('button',{id:'csv',disabled:!rows.length,onclick:()=>save('students',[['Registration number','Name','Course','Section','Teacher','Present','Classes','Attendance %','Status','What is next'],...rows.map(x=>[x.roll,x.name,x.courseName,x.course.section,x.teacher,x.present,x.total,x.rate,names[x.level],x.advice])])},'Save as CSV')),
    list,h('p',{class:'note'},'One line per student and course. “At risk” means still on target, but the last five classes point below it.')];
}

// ------------------------------------------------------------------ Teachers

function dialog(title,...kids){
  const d=h('dialog',{'aria-label':title,onclose:()=>d.remove()},h('h2',{},title),kids,h('button',{class:'plain',onclick:()=>d.close()},'Cancel'));
  document.body.append(d);d.showModal();return d;
}
const passwords=()=>[field('First password, at least 10 characters',{name:'password',type:'password',minlength:10,maxlength:128,required:true,autocomplete:'new-password'}),field('Repeat the password',{name:'again',type:'password',required:true,autocomplete:'new-password'})];
async function change(op,args,done){const home=await call(op,args);if(!state)return;state.home=home;document.querySelector('dialog')?.close();draw();say(done)}
function same(f){if(f.password!==f.again)throw Error('The two passwords are different.')}
function teachersView(){
  const row=t=>({...t,status:!t.active?'Disabled':t.temp?'First sign-in pending':'Active'});
  const add=()=>dialog('Add a teacher',form([field('Full name',{name:'name',required:true,maxlength:80}),field('Username',{name:'user',required:true,pattern:'[a-zA-Z0-9][a-zA-Z0-9._\\-]{2,39}',title:'3 to 40 letters, numbers, dots, dashes or underscores',autocapitalize:'none',spellcheck:'false',autocomplete:'off'}),passwords()],'Add teacher',
    async f=>{same(f);await change('create',{user:f.user,name:f.name,password:f.password},'Teacher added. Give them the first password privately.')}));
  const reset=t=>dialog('New password for '+t.name,h('p',{},'This signs @'+t.user+' out everywhere. They choose their own password at the next sign-in.'),form(passwords(),'Set new password',async f=>{same(f);await change('reset',{user:t.user,password:f.password},'Password replaced for '+t.name+'.')}));
  const access=t=>t.active?dialog('Disable '+t.name+'?',h('p',{},'@'+t.user+' is signed out and cannot sign in. All records stay, and you can enable the account again.'),form([],'Disable access',()=>change('status',{user:t.user,active:false},'Access disabled for '+t.name+'.')))
    :change('status',{user:t.user,active:true},'Access enabled for '+t.name+'.').catch(e=>say(e.message));
  return [h('div',{class:'title'},h('h1',{},'Teachers'),h('button',{id:'add',class:'main',onclick:add},'Add a teacher')),
    state.home.teachers.length?table('Teachers',[['name','Teacher',t=>[h('strong',{},t.name),h('small',{},'@'+t.user)]],['nclasses','Courses',t=>t.nclasses,true],['npeople','Students',t=>t.npeople,true],['nsessions','Classes held',t=>t.nsessions,true],['lastLogin','Last sign-in',t=>moment(t.lastLogin)],['status','Access',t=>h('span',{class:'tag '+(t.active?t.temp?'risk':'ok':'low')},t.status)],
      ['','Change',t=>h('div',{class:'acts'},h('button',{id:'reset-'+t.user,'aria-label':'New password for '+t.name,onclick:()=>reset(t)},'New password'),h('button',{id:'access-'+t.user,'aria-label':(t.active?'Disable ':'Enable ')+t.name,onclick:()=>access(t)},t.active?'Disable':'Enable'))]],state.home.teachers.map(row))
      :h('p',{class:'empty'},'No teachers yet. Add the first one.'),
    h('p',{class:'note'},'Courses, student lists, faces and deleting stay in the FaceAttend app.')];
}
function activityView(){
  return [h('h1',{},'Activity'),h('p',{class:'note'},'The last 100 changes to accounts and registers on the campus server.'),
    state.home.audit.length?table('Activity',[['at','Time',x=>moment(x.at)],['action','What happened',x=>x.action],['user','Account',x=>'@'+x.user]],[...state.home.audit].reverse(),false):h('p',{class:'empty'},'Nothing has been changed yet.')];
}

signInPage();
