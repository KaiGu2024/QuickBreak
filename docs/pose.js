// Adapted from Sources/Exercises.swift. MediaPipe coordinates increase downward.
function mid(p,a,b,axis) { return (p[a][axis]+p[b][axis])/2; }
const neck = p => mid(p,11,12,'y');
const hip = p => mid(p,23,24,'y');
const width = p => Math.abs(p[11].x-p[12].x);
const moves = [[
  {name:['Side neck stretch','歪头拉伸'],cue:['Relax your shoulders. Tilt toward each shoulder for 3 seconds.','放松双肩，头向左右两侧轻倾，各保持 3 秒。'],
    joints:[7,8],sides:2,hold:3,metric:p=>(p[7].y-p[8].y)/Math.max(.01,Math.abs(p[7].x-p[8].x)*.26)},
  {name:['Overhead reach','双手上举'],cue:['Reach both hands above your head for 5 seconds.','双手向上伸过头顶，保持 5 秒。'],
    joints:[0,15,16],hold:5,metric:p=>Number(Math.max(p[15].y,p[16].y)<p[0].y-.03)},
  {name:['Side bend','站姿侧弯'],cue:['Gently bend to one side, then the other. Hold each for 3 seconds.','站立向一侧轻轻弯腰，回正再换侧，各保持 3 秒。'],
    joints:[11,12,23,24],sides:2,hold:3,metric:p=>(mid(p,11,12,'x')-mid(p,23,24,'x'))/Math.max(.02,.2*(hip(p)-neck(p)))},
  {name:['Squats','深蹲'],cue:['Sit back and stand tall again. Repeat five times.','臀部向后坐，再站直。重复五次。'],
    joints:[11,12,23,24,25,26],reps:5,metric:p=>(.75-(mid(p,25,26,'y')-hip(p))/Math.max(.06,hip(p)-neck(p)))/.25}
],[
  {name:['Head turns','左右转头'],cue:['Keep your chin level. Turn gently for 3 seconds on each side.','下巴保持水平，缓慢转头，左右各保持 3 秒。'],
    joints:[0,11,12],sides:2,hold:3,metric:p=>(p[0].x-mid(p,11,12,'x'))/Math.max(.015,.15*width(p))},
  {name:['Chest opener','扩胸'],cue:['Extend your arms in a T for 5 seconds.','双臂向两侧平举，保持 5 秒。'],
    joints:[11,12,15,16],hold:5,metric:p=>Number(Math.abs(p[15].x-p[16].x)>2.6*width(p) &&
      Math.max(Math.abs(p[15].y-p[11].y),Math.abs(p[16].y-p[12].y))<.6*width(p))},
  {name:['Forward fold','体前屈'],cue:['Soften your knees. Reach down toward your knees for 5 seconds.','膝盖微弯，向前俯身，手伸向膝盖，保持 5 秒。'],
    joints:[15,16,25,26],hold:5,metric:p=>Number(mid(p,15,16,'y')>=mid(p,25,26,'y'))},
  {name:['High knees','高抬腿'],cue:['Raise and lower one knee at a time. Alternate for 6 pairs.','原地交替抬膝，左右各一下算一次，做 6 次。'],
    joints:[11,12,23,24,25,26],reps:12,alternate:true,
    metric:p=>(p[25].y-p[26].y)/Math.max(.03,.46*(hip(p)-neck(p)))}
]];
const pose = (() => {
  const button = document.getElementById('camera');
  const video = document.querySelector('video');
  const canvas = document.querySelector('canvas');
  const message = document.getElementById('check');
  let model, stream, timer, request=0, active=false;
  let move, start, side, count, armed;
  function reset(next) {
    move=next; start=side=count=armed=0;
    message.textContent='';
    button.textContent=active ? t('Stop camera','关闭摄像头') : t('Check with camera','摄像头检测');
  }
  function stop() {
    ++request;
    active=false;
    clearTimeout(timer);
    stream?.getTracks().forEach(track=>track.stop());
    stream=null;
    video.srcObject=null;
    $('preview').hidden=true;
    reset(move);
  }
  function track(value,now) {
    const sign=Math.sign(value);
    if (move.reps) {
      if (!armed && Math.abs(value)>=1 && (move.alternate ? sign!==side : sign===1)) armed=sign;
      if (armed && Math.abs(value)<.4) {
        side=armed; armed=0; count++;
      }
      message.textContent=count+' / '+move.reps+(armed ? t(' · Return',' · 回正'):'');
      if (count>=move.reps) advance(true);
      return;
    }
    const good = move.sides ? Math.abs(value)>=1 && sign!==side : value>=1;
    if (!good) start=0;
    else if (!start) start=now;
    const held=start ? (now-start)/1000:0;
    message.textContent=(side ? t('Other side · ','另一侧 · '):'')+held.toFixed(1)+' / '+move.hold+' s';
    if (held>=move.hold) {
      if (move.sides && !side) { side=sign; start=0; }
      else advance(true);
    }
  }
  function frame() {
    if (!active) return;
    try {
      if (video.readyState>=2) {
        const now=performance.now();
        const p=model.detectForVideo(video,now).landmarks[0];
        canvas.width=video.videoWidth; canvas.height=video.videoHeight;
        if (p && move.joints.every(j=>p[j].visibility>.55)) {
          const ctx=canvas.getContext('2d');
          ctx.fillStyle='#dcff9a';
          for (const j of move.joints) {
            ctx.beginPath(); ctx.arc(p[j].x*canvas.width,p[j].y*canvas.height,6,0,Math.PI*2); ctx.fill();
          }
          track(move.metric(p),now);
        } else {
          start=armed=0;
          message.textContent=t('Step into view','请进入画面');
        }
      }
      if (active) timer=setTimeout(frame,90);
    } catch { failed(); }
  }
  function failed() {
    stop();
    message.textContent=t('Camera or model unavailable. Use Done to continue.','无法使用摄像头或加载模型，请手动完成。');
  }
  async function loadModel() {
    const base='https://cdn.jsdelivr.net/npm/@mediapipe/tasks-vision@0.10.22-rc.20250304';
    const {FilesetResolver,PoseLandmarker}=await import(base+'/vision_bundle.mjs');
    return PoseLandmarker.createFromOptions(await FilesetResolver.forVisionTasks(base+'/wasm'),{
      runningMode:'VIDEO',
      baseOptions:{modelAssetPath:'https://storage.googleapis.com/mediapipe-models/pose_landmarker/pose_landmarker_lite/float16/1/pose_landmarker_lite.task'}
    });
  }
  button.onclick=async ()=>{
    if (active) return stop();
    const id=++request;
    active=true;
    reset(move);
    message.textContent=t('Loading camera check…','正在加载…');
    try {
      model ||= await loadModel();
      if (id!==request) return;
      const media=await navigator.mediaDevices.getUserMedia({video:{facingMode:'user'},audio:false});
      if (id!==request) return media.getTracks().forEach(track=>track.stop());
      video.srcObject=stream=media;
      $('preview').hidden=false;
      await video.play();
      if (id===request) frame();
    } catch { if(id===request) failed(); }
  };
  return {reset,stop};
})();
