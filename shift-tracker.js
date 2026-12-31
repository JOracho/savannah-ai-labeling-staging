const ACTIVE_STATUSES=['working','on_break'];
const primaryStyle='border:1px solid #c6a46a;border-radius:5px;padding:9px 14px;font-weight:700;cursor:pointer;background:#183d2b;color:#fff';
const secondaryStyle='border:1px solid #c6a46a;border-radius:5px;padding:9px 14px;font-weight:700;cursor:pointer;background:#fff;color:#183d2b';
function sessionRole(role){return role==='qa'?'reviewer':role;}
function makeButton(label,primary=false){const b=document.createElement('button');b.type='button';b.textContent=label;b.style.cssText=primary?primaryStyle:secondaryStyle;return b;}
function formatSeconds(value){const n=Math.max(0,Math.floor(Number(value)||0));return [Math.floor(n/3600),Math.floor(n%3600/60),n%60].map(x=>String(x).padStart(2,'0')).join(':');}
function activeWorkSeconds(session){if(!session)return 0;const elapsed=Math.max(0,Math.floor((Date.now()-new Date(session.started_at).getTime())/1000));const breaks=Number(session.total_break_seconds||0)+(session.status==='on_break'&&session.break_started_at?Math.max(0,Math.floor((Date.now()-new Date(session.break_started_at).getTime())/1000)):0);return Math.max(0,elapsed-breaks);}
async function activeSession(db,userId){
 const {data,error}=await db.from('studio_shift_sessions').select('id,user_id,studio_role,started_at,ended_at,status,break_started_at,total_break_seconds').eq('user_id',userId).in('status',ACTIVE_STATUSES).order('started_at',{ascending:false}).limit(1).maybeSingle();
 if(error)throw error;return data||null;
}
export async function mountPortalShiftStart({db,user,role,anchorId,targetId,taskLoader}){
 const anchor=document.getElementById(anchorId),target=document.getElementById(targetId);
 if(!anchor||!target||!db||!user?.id)return;
 const id='portalShiftStart'+String(role).replaceAll('_','');
 document.getElementById(id)?.remove();
 const card=document.createElement('section');card.id=id;card.className='panel';card.style.cssText='margin:0 0 14px;padding:17px;border:1px solid #e5ddca;background:#fff;border-radius:8px';
 const heading=document.createElement('h3');heading.textContent=role==='reviewer'?'Start your QA shift':'Start your work shift';heading.style.cssText='margin:0 0 5px;color:#183d2b';
 const timerLabel=document.createElement('div');timerLabel.textContent='ACTIVE WORK TIMER';timerLabel.style.cssText='font-size:10px;font-weight:800;letter-spacing:1.4px;color:#68736b;margin-top:8px';
 const timerDisplay=document.createElement('div');timerDisplay.textContent='00:00:00';timerDisplay.style.cssText='font-size:30px;line-height:1.15;font-weight:800;letter-spacing:1px;font-variant-numeric:tabular-nums;color:#183d2b';
 const timerState=document.createElement('div');timerState.style.cssText='font-size:12px;color:#8a5b0a;margin:2px 0 8px';
 const detail=document.createElement('p');detail.className='muted';detail.style.margin='4px 0 12px';detail.textContent='Checking shift status…';
 const start=makeButton('Start');const statusLine=document.createElement('span');statusLine.className='muted';statusLine.style.marginLeft='10px';
 card.append(heading,timerLabel,timerDisplay,timerState,detail,start,statusLine);anchor.prepend(card);
 let session=null,busy=false;
 async function render(){
  session=await activeSession(db,user.id);
  if(!session){timerDisplay.textContent='00:00:00';timerState.textContent='Not started';detail.textContent='Start your shift here. You will be taken to your task list on this portal.';start.textContent='Start';start.disabled=false;statusLine.textContent='';}
  else{
   detail.textContent=session.status==='working'?'Your shift is active. Continue to your assigned tasks.':'Your shift is on break. Open the task list and resume inside the Studio.';
   start.textContent=session.status==='working'?'Go to my tasks':'View my tasks';start.disabled=false;
   timerDisplay.textContent=formatSeconds(activeWorkSeconds(session));timerState.textContent=session.status==='on_break'?'Paused · timer resumes when work resumes':'Timer running';
   statusLine.textContent=session.status==='on_break'?'Your break is excluded from active work time.':'Active work time is being recorded.';
  }
 }
 async function goToTasks(){
  if(busy)return;busy=true;start.disabled=true;
  try{
   if(!session){
    const {data,error}=await db.from('studio_shift_sessions').insert({user_id:user.id,studio_role:sessionRole(role),status:'working'}).select('id').single();
    if(error){session=await activeSession(db,user.id);if(!session)throw error;}
    else if(!data?.id)throw new Error('The database did not confirm shift start.');
   }
   await render();if(role==='annotator'){window.location.href='vla-studio.html';return;}target.scrollIntoView({behavior:'smooth',block:'start'});
  }catch(error){detail.textContent='Could not start your shift: '+(error?.message||'Database error');}
  finally{busy=false;start.disabled=false;}
 }
 start.addEventListener('click',goToTasks);
 try{await render();}catch(error){detail.textContent='Shift status unavailable: '+(error?.message||'Database error');start.disabled=true;}
 if(typeof taskLoader==='function'){
  const taskCard=document.createElement('article');taskCard.id=id+'Task';taskCard.className='panel';taskCard.style.cssText='margin:0 0 14px;padding:15px;border:1px solid #e5ddca;background:#faf8f1;border-radius:8px';
  try{
   const task=await taskLoader();
   const h=document.createElement('h3');h.textContent=task?.title||(role==='reviewer'?'VLA QA queue':'VLA task');h.style.cssText='margin:0 0 5px;color:#183d2b';
   const p=document.createElement('p');p.className='muted';p.textContent=task?.detail||'No VLA task is currently assigned to this account.';
   taskCard.append(h,p);
   if(task?.status){const s=document.createElement('span');s.className='pill';s.textContent=task.status.replaceAll('_',' ');taskCard.append(s);}
   if(task?.href){const a=document.createElement('a');a.className='tool-link';a.href=task.href;a.style.marginTop='10px';a.textContent=task.linkLabel||'Open VLA Studio';a.addEventListener('click',event=>{if(!session){event.preventDefault();detail.textContent='Select Start above before opening your assigned task.';card.scrollIntoView({behavior:'smooth',block:'center'});}});taskCard.append(a);}
   target.prepend(taskCard);
  }catch(error){const p=document.createElement('p');p.className='muted';p.textContent='VLA task status could not be loaded: '+(error?.message||'Database error');taskCard.append(p);target.prepend(taskCard);}
 }
 const timer=setInterval(()=>{if(session){timerDisplay.textContent=formatSeconds(activeWorkSeconds(session));timerState.textContent=session.status==='on_break'?'Paused · timer resumes when work resumes':'Timer running';}},1000);
 return ()=>{clearInterval(timer);card.remove();document.getElementById(id+'Task')?.remove();};
}
export async function mountShiftControls({db,user,role,anchorId='pageMessage',onStatusChange=()=>{},beforeStop=async()=>true,beforeBreak=async()=>true,onBreak=()=>{},onResume=()=>{}}){
 const anchor=document.getElementById(anchorId);if(!anchor||!db||!user?.id)return;
 document.getElementById('studioShiftControls')?.remove();
 const host=document.createElement('section');host.id='studioShiftControls';host.style.cssText='background:#fff;border:1px solid #d9dfd6;border-radius:9px;padding:13px 15px;margin:12px 0;display:flex;gap:12px;align-items:center;justify-content:space-between;flex-wrap:wrap;box-shadow:0 4px 16px #183d2b0a';
 const info=document.createElement('div'),title=document.createElement('strong');title.textContent='Shift controls';
 const timerLabel=document.createElement('div');timerLabel.textContent='ACTIVE WORK TIMER';timerLabel.style.cssText='font-size:10px;font-weight:800;letter-spacing:1.4px;color:#68736b;margin-top:5px';
 const timerDisplay=document.createElement('div');timerDisplay.textContent='00:00:00';timerDisplay.setAttribute('aria-live','off');timerDisplay.style.cssText='font-size:30px;line-height:1.15;font-weight:800;letter-spacing:1px;font-variant-numeric:tabular-nums;color:#183d2b';
 const timerState=document.createElement('div');timerState.style.cssText='font-size:12px;color:#8a5b0a;margin-top:2px';
 const detail=document.createElement('div');detail.style.cssText='font-size:13px;color:#68736b;margin-top:5px';detail.textContent='Loading shift status…';info.append(title,timerLabel,timerDisplay,timerState,detail);
 const actions=document.createElement('div');actions.style.cssText='display:flex;gap:7px;flex-wrap:wrap';
 const start=makeButton('Start work',true),pause=makeButton('Take Break'),resume=makeButton('Resume Work',true),stop=makeButton('Stop Work'),signOut=makeButton('Sign Out');stop.style.borderColor='#d9aaa2';stop.style.color='#9c3528';signOut.style.borderColor='#d9aaa2';signOut.style.color='#9c3528';signOut.style.marginLeft='4px';
 actions.append(start,pause,resume,stop,signOut);host.append(info,actions);anchor.insertAdjacentElement('afterend',host);
 let session=null,timer=null,busy=false,ended=false,lastNotified=Symbol('initial');
 const elapsed=()=>session?Math.max(0,Math.floor((Date.now()-new Date(session.started_at).getTime())/1000)):0;
 const breakSeconds=()=>Number(session?.total_break_seconds||0)+(session?.status==='on_break'&&session.break_started_at?Math.max(0,Math.floor((Date.now()-new Date(session.break_started_at).getTime())/1000)):0);
 function render(){
  start.hidden=!!session;pause.hidden=true;resume.hidden=true;stop.hidden=true;const nextStatus=session?.status||null;if(nextStatus!==lastNotified){lastNotified=nextStatus;onStatusChange(nextStatus);}
  if(!session){timerDisplay.textContent='00:00:00';timerState.textContent=ended?'Shift ended':'Not started';detail.textContent=ended?'Shift ended. Your saved work is preserved. Start a new shift here when you are ready.':'Select Start work here when you are ready to begin your shift.';return;}
  const breaks=breakSeconds(),work=Math.max(0,elapsed()-breaks);
  timerDisplay.textContent=formatSeconds(work);timerState.textContent=session.status==='on_break'?'Paused · timer resumes when work resumes':'Timer running';
  detail.textContent=(session.status==='working'?'Working':'On break')+' · Shift '+formatSeconds(elapsed())+' · Breaks '+formatSeconds(breaks);
  if(session.status==='working'){pause.hidden=false;stop.hidden=false;}
  if(session.status==='on_break'){resume.hidden=false;stop.hidden=false;}
 }
 async function refresh(){session=await activeSession(db,user.id);render();}
 async function act(fn){
  if(busy)return;busy=true;[start,pause,resume,stop,signOut].forEach(b=>b.disabled=true);
  try{await fn();await refresh();}
  catch(error){detail.textContent='Could not update shift: '+(error?.message||'Database error');}
  finally{busy=false;render();[start,pause,resume,stop,signOut].forEach(b=>b.disabled=false);}
 }
 start.addEventListener('click',()=>act(async()=>{
  if(session)return;
  const {data,error}=await db.from('studio_shift_sessions').insert({user_id:user.id,studio_role:sessionRole(role),status:'working'}).select('id').single();
  if(error){const current=await activeSession(db,user.id);if(current){session=current;return;}throw error;}
  if(!data?.id)throw new Error('The database did not confirm shift start.');
  ended=false;
 }));
 pause.addEventListener('click',()=>act(async()=>{
  if(!session||session.status!=='working')return;
  const ready=await beforeBreak();if(ready===false)throw new Error('Work could not be saved. Your shift remains active.');
  const {data,error}=await db.from('studio_shift_sessions').update({status:'on_break',break_started_at:new Date().toISOString(),updated_at:new Date().toISOString()}).eq('id',session.id).eq('status','working').select('id').maybeSingle();
  if(error)throw error;if(!data)throw new Error('Shift state changed in another tab. Refresh this page.');
  onBreak();
 }));
 resume.addEventListener('click',()=>act(async()=>{
  if(!session||session.status!=='on_break')return;
  const seconds=Math.max(0,Math.floor((Date.now()-new Date(session.break_started_at).getTime())/1000));
  const {data,error}=await db.from('studio_shift_sessions').update({status:'working',break_started_at:null,total_break_seconds:Number(session.total_break_seconds||0)+seconds,updated_at:new Date().toISOString()}).eq('id',session.id).eq('status','on_break').select('id').maybeSingle();
  if(error)throw error;if(!data)throw new Error('Shift state changed in another tab. Refresh this page.');
  onResume();
 }));
 stop.addEventListener('click',()=>act(async()=>{
  if(!session)return;
  const ready=await beforeStop();if(ready===false)throw new Error('Work could not be saved. The shift remains active.');
  const extra=session.status==='on_break'&&session.break_started_at?Math.max(0,Math.floor((Date.now()-new Date(session.break_started_at).getTime())/1000)):0;
  const {data,error}=await db.from('studio_shift_sessions').update({status:'ended',ended_at:new Date().toISOString(),break_started_at:null,total_break_seconds:Number(session.total_break_seconds||0)+extra,updated_at:new Date().toISOString()}).eq('id',session.id).in('status',ACTIVE_STATUSES).select('id').maybeSingle();
  if(error)throw error;if(!data)throw new Error('Shift state changed in another tab. Refresh this page.');
  session=null;ended=true;detail.textContent='Shift ended. Your saved work is preserved. You can now sign out here or start another shift.';
 }));
 signOut.addEventListener('click',async()=>{
  if(busy)return;
  if(!window.confirm(session?'Your shift is still active. Sign out will save eligible work, end the shift and sign you out of this device. Continue?':'Sign out of Savannah on this device?'))return;
  busy=true;[start,pause,resume,stop,signOut].forEach(b=>b.disabled=true);
  try{
   if(session){
    const ready=await beforeStop();if(ready===false)throw new Error('Work could not be saved. Your shift remains active and you are still signed in.');
    const extra=session.status==='on_break'&&session.break_started_at?Math.max(0,Math.floor((Date.now()-new Date(session.break_started_at).getTime())/1000)):0;
    const {data,error}=await db.from('studio_shift_sessions').update({status:'ended',ended_at:new Date().toISOString(),break_started_at:null,total_break_seconds:Number(session.total_break_seconds||0)+extra,updated_at:new Date().toISOString()}).eq('id',session.id).in('status',ACTIVE_STATUSES).select('id').maybeSingle();
    if(error)throw error;if(!data)throw new Error('Shift state changed in another tab. Refresh this page and try again.');
    session=null;ended=true;
   }
   const {error:authError}=await db.auth.signOut();if(authError)throw authError;
   window.location.replace('portal-access.html?signedout=1');
  }catch(error){detail.textContent='Sign out failed: '+(error?.message||'Unknown error')+'. Your current page remains open.';busy=false;render();[start,pause,resume,stop,signOut].forEach(b=>b.disabled=false);}
 });
 try{await refresh();}catch(error){detail.textContent='Shift controls unavailable: '+(error?.message||'Database access error');start.disabled=true;}
 timer=setInterval(()=>{if(session)render();},1000);
 return ()=>{if(timer)clearInterval(timer);host.remove();};
}
