'use strict';
const $ = id => document.getElementById(id);
const key = 'quickbreak.v1';
const defaults = {focusMin:50,waterMin:60,cup:250,target:1500,goal:300};
const state = {
  ...defaults, zh:navigator.language.startsWith('zh'), alerts:false,
  days:{}, rotation:0, since:0, streak:0, remaining:3000, waterLeft:3600,
  ...JSON.parse(localStorage.getItem(key) || '{}')
};
function save() { localStorage.setItem(key, JSON.stringify(state)); }
const t = (en,zh) => state.zh ? zh : en;
function day(time = Date.now()) {
  const d = new Date(time);
  return [d.getFullYear(), d.getMonth()+1, d.getDate()].map(n => String(n).padStart(2,'0')).join('-');
}
function report(time) {
  return state.days[day(time)] ||= {seconds:0, blocks:0, breaks:0, cups:[]};
}
function score(r) {
  return Math.round(Math.min(70, 70*r.seconds/(60*state.goal)) + Math.min(30, 6*r.blocks));
}
function clock(seconds) {
  return [Math.floor(seconds/60),seconds%60].map(n => String(n).padStart(2,'0')).join(':');
}
function render() {
  const r = report();
  $('clock').textContent = clock(state.remaining);
  $('ring').style.setProperty('--arc', Math.min(100,100*state.remaining/(60*state.focusMin))+'%');
  $('status').textContent = state.since ? t('Focusing','专注中') : t('Paused','暂停中');
  $('greeting').textContent = state.since ? t('In the flow','专注当下') : t('Ready to focus?','准备好了吗？');
  $('toggle').textContent = state.since ? t('Pause','暂停') : t('Start focus','开始专注');
  $('notify').textContent = state.alerts ? t('Disable alerts','关闭通知') : t('Enable alerts','开启通知');
  const ml = r.cups.reduce((a,b) => a+b,0);
  $('total').textContent = ml+' / '+state.target+' ml';
  $('water').max = state.target;
  $('water').value = ml;
  $('drink').textContent = '+ '+state.cup+' ml';
  $('undo').disabled = !r.cups.length;
  $('later').hidden = state.waterLeft>0;
  $('reminder').textContent = !state.waterLeft ? t('Time for water','喝水时间到了') :
    t('Next reminder in ','下次提醒还有 ')+clock(state.waterLeft);
  $('score').textContent = score(r)+' / 100';
  $('points').value = score(r);
  $('summary').textContent = Math.floor(r.seconds/60)+t(' min · ',' 分钟 · ')+r.blocks+
    t(' blocks · ',' 个专注时段 · ')+r.breaks+t(' breaks',' 次休息');
  if ($('history').parentElement.open) {
    $('history').replaceChildren(...Object.keys(state.days).sort().reverse().map(date=>{
      const item = document.createElement('p'), rec = state.days[date];
      item.textContent = date+' · '+Math.floor(rec.seconds/60)+' min · '+score(rec)+'/100 · '+
        rec.cups.reduce((a,b)=>a+b,0)+' ml';
      return item;
    }));
  }
}
function language() {
  document.documentElement.lang = state.zh ? 'zh-CN':'en';
  document.querySelectorAll('[data-zh]').forEach(node=>{
    node.dataset.en ||= node.textContent;
    node.textContent = t(node.dataset.en,node.dataset.zh);
  });
  $('lang').textContent = t('中文','English');
  render();
}
async function notify(message) {
  if (!state.alerts || !('Notification' in window) || Notification.permission !== 'granted') return;
  const reg = await navigator.serviceWorker?.getRegistration();
  if (reg?.active) await reg.showNotification('QuickBreak',{body:message,icon:'icon-192.png'});
  else new Notification('QuickBreak',{body:message});
}
$('notify').onclick = async () => {
  try {
    state.alerts = !state.alerts && 'Notification' in window &&
      await Notification.requestPermission()==='granted';
    if (!state.alerts && (!('Notification' in window) || Notification.permission!=='granted')) {
      alert(t('Allow notifications in your browser settings or use in-app reminders.','请在浏览器中允许通知，或使用应用内提醒。'));
    }
  } catch { state.alerts=false; }
  save(); render();
};
// Cap elapsed time at one interval, even if a device slept overnight.
function tick() {
  if (!state.since) return;
  const now = Date.now();
  if (now<state.since) state.since=now;
  let elapsed = Math.min(state.remaining,Math.floor((now-state.since)/1000));
  if (!elapsed) return;
  const waterDue = state.waterLeft>0 && state.waterLeft<=elapsed;
  state.waterLeft = Math.max(0,state.waterLeft-elapsed);
  state.remaining -= elapsed;
  while (elapsed>0) {
    const midnight = new Date(state.since);
    midnight.setHours(24,0,0,0);
    const part = Math.min(elapsed,Math.ceil((midnight-state.since)/1000));
    const r = report(state.since);
    r.seconds += part;
    state.streak += part;
    r.blocks += Math.floor(state.streak/1500);
    state.streak %= 1500;
    state.since += part*1000;
    elapsed -= part;
  }
  if (waterDue) notify(t('Time for water','该喝水了'));
  if (!state.remaining) {
    notify(t('Time to stretch','该休息了'));
    startBreak();
  }
  save(); render();
}
$('toggle').onclick = () => {
  tick();
  if (state.breaking) return;
  state.since = state.since ? 0 : Date.now();
  if (!state.since) state.streak=0;
  save(); render();
};
$('now').onclick = () => { tick(); if (!state.breaking) startBreak(); };
$('lang').onclick = () => { state.zh=!state.zh; save(); language(); };
$('drink').onclick = () => {
  report().cups.push(state.cup); state.waterLeft=60*state.waterMin; save(); render();
};
$('undo').onclick = () => { report().cups.pop(); save(); render(); };
$('later').onclick = () => { state.waterLeft=900; save(); render(); };
$('settings').onsubmit = e => {
  e.preventDefault(); tick();
  for (const name in defaults) state[name]=$(name).valueAsNumber;
  state.remaining=60*state.focusMin; state.waterLeft=60*state.waterMin;
  state.streak=0;
  $('settings').parentElement.open=false;
  save(); render();
};
function startBreak() {
  state.breaking = {resume:!!state.since,index:0,completed:0};
  state.streak=state.since=0;
  save(); render(); showMove();
}
function showMove() {
  const i=state.breaking.index;
  $('step').textContent = t('MOVE ','动作 ')+(i+1)+' / 4';
  const move=moves[state.rotation%2][i];
  $('move').textContent = t(...move.name);
  $('cue').textContent = t(...move.cue);
  pose.reset(move);
  $('routine').showModal();
}
function advance(done) {
  if (done) state.breaking.completed++;
  if (++state.breaking.index===4) return finish(false);
  save(); showMove();
}
function finish(snooze) {
  pose.stop();
  if (!snooze) {
    if (state.breaking.completed) report().breaks++;
    state.rotation++;
  }
  state.remaining=snooze ? 300 : state.focusMin*60;
  state.since=state.breaking.resume ? Date.now() : 0;
  state.breaking=null;
  $('routine').close();
  save(); render();
}
$('done').onclick = () => advance(true);
$('skip').onclick = () => advance(false);
$('snooze').onclick = () => finish(true);
$('routine').oncancel = event => { event.preventDefault(); finish(true); };
for (const name in defaults) $(name).value=state[name];
language();
if (state.breaking) showMove();
tick();
setInterval(()=>{ if (state.since) tick(); else if (!state.days[day()]) render(); },500);
document.addEventListener('visibilitychange',()=>{
  if (document.hidden) pose.stop();
  else tick();
});
window.addEventListener('pagehide',()=>pose.stop());
