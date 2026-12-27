export async function mountShiftTracker({db,user,role,anchorId='pageMessage',onStatusChange=()=>{}}) {
  const anchor=document.getElementById(anchorId);
  if(!anchor||!db||!user?.id)return;
  const host=document.createElement('section');
  host.id='shiftTracker';
  host.style.cssText='background:#fff;border:1px solid #d9dfd6;border-radius:9px;padding:13px 15px;margin:12px 0;display:flex;gap:12px;align-items:center;justify-content:space-between;flex-wrap:wrap;box-shadow:0 4px 16px #183d2b0a';
  const info=document.createElement('div');
  const heading=document.createElement('strong');heading.textContent='Shift attendance';
  const detail=document.createElement('div');detail.style.cssText='font-size:13px;color:#68736b;margin-top:3px';detail.textContent='Loading shift status…';
  info.append(heading,detail);
  const actions=document.createElement('div');actions.style.cssText='display:flex;gap:7px;flex-wrap:wrap';
  const makeButton=(label,style)=>{const b=document.createElement('button');b.type='button';b.textContent=label;b.style.cssText='border:1px solid #c6a46a;border-radius:5px;padding:8px 12px;font-weight:700;cursor:pointer;background:'+(style==='primary'?'#183d2b;color:#fff':'#fff;color:#183d2b');return b;};
  const start=makeButton('Start Shift','primary'),pause=makeButton('Pause for Break'),resume=makeButton('Resume Work','primary'),end=makeButton('End Shift');
  end.style.borderColor='#d9aaa2';end.style.color='#9c3528';
  actions.append(start,pause,resume,end);host.append(info,actions);
  anchor.insertAdjacentElement('afterend',host);
  let session=null,timer=null,busy=false;
  const now=()=>Date.now();
  const fmt=(seconds)=>{seconds=Math.max(0,Math.floor(seconds));const h=Math.floor(seconds/3600),m=Math.floor(seconds%3600/60),s=seconds%60;return [h,m,s].map(x=>String(x).padStart(2,'0')).join(':');};
  const elapsed=()=>session?Math.max(0,Math.floor((now()-new Date(session.started_at).getTime())/1000)):0;
  const breaks=()=>Number(session?.total_break_seconds||0)+(session?.status==='on_break'&&session.break_started_at?Math.max(0,Math.floor((now()-new Date(session.break_started_at).getTime())/1000)):0);
  const setBusy=value=>{busy=value;[start,pause,resume,end].forEach(b=>b.disabled=value);};
  function render(){
    [start,pause,resume,end].forEach(b=>b.hidden=true);
    onStatusChange(session?.status||null);
    if(!session){detail.textContent='No active shift. Start when you are ready to work.';start.hidden=false;return;}
    const status=session.status==='working'?'Working':session.status==='on_break'?'On break':'Shift ended';
    detail.textContent=status+' · Shift '+fmt(elapsed())+' · Work '+fmt(Math.max(0,elapsed()-breaks()))+' · Breaks '+fmt(breaks())+(session.status==='ended'?' · Ended '+new Date(session.ended_at).toLocaleTimeString():'');
    if(session.status==='working'){pause.hidden=false;end.hidden=false;}
    else if(session.status==='on_break'){resume.hidden=false;end.hidden=false;}
    else start.hidden=false;
  }
  async function refresh(){
    const {data,error}=await db.from('studio_shift_sessions').select('id,user_id,studio_role,started_at,ended_at,status,break_started_at,total_break_seconds').eq('user_id',user.id).in('status',['working','on_break']).order('started_at',{ascending:false}).limit(1).maybeSingle();
    if(error)throw error;
    session=data||null;render();
  }
  async function act(fn){
    if(busy)return;setBusy(true);
    try{await fn();await refresh();}
    catch(error){detail.textContent='Could not update shift: '+(error?.message||'Database error');}
    finally{setBusy(false);render();}
  }
  start.addEventListener('click',()=>act(async()=>{
    const {data,error}=await db.from('studio_shift_sessions').insert({user_id:user.id,studio_role:['annotator','reviewer','admin','team_lead'].includes(role)?role:'annotator',status:'working'}).select('id').single();
    if(error)throw error;
    if(!data)throw new Error('Shift start was not confirmed.');
  }));
  pause.addEventListener('click',()=>act(async()=>{
    const {error}=await db.from('studio_shift_sessions').update({status:'on_break',break_started_at:new Date().toISOString(),updated_at:new Date().toISOString()}).eq('id',session.id).eq('status','working');
    if(error)throw error;
  }));
  resume.addEventListener('click',()=>act(async()=>{
    const seconds=Math.max(0,Math.floor((now()-new Date(session.break_started_at).getTime())/1000));
    const {error}=await db.from('studio_shift_sessions').update({status:'working',break_started_at:null,total_break_seconds:Number(session.total_break_seconds||0)+seconds,updated_at:new Date().toISOString()}).eq('id',session.id).eq('status','on_break');
    if(error)throw error;
  }));
  end.addEventListener('click',()=>act(async()=>{
    const extra=session.status==='on_break'&&session.break_started_at?Math.max(0,Math.floor((now()-new Date(session.break_started_at).getTime())/1000)):0;
    const {error}=await db.from('studio_shift_sessions').update({status:'ended',ended_at:new Date().toISOString(),break_started_at:null,total_break_seconds:Number(session.total_break_seconds||0)+extra,updated_at:new Date().toISOString()}).eq('id',session.id).in('status',['working','on_break']);
    if(error)throw error;
  }));
  try{await refresh();}catch(error){detail.textContent='Shift tracker unavailable: '+(error?.message||'Database access error');}
  timer=setInterval(()=>{if(session&&(session.status==='working'||session.status==='on_break'))render();},1000);
  return ()=>{if(timer)clearInterval(timer);host.remove();};
}
