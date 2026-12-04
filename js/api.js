(function(){
const B=window.BD;
async function rpc(fn,args){
  let r; try{ r=await fetch(B.URL+'/rest/v1/rpc/'+fn,{method:'POST',headers:{apikey:B.KEY,'Content-Type':'application/json'},body:JSON.stringify(args||{})}); }
  catch(e){ throw new Error('No internet. Check your connection and try again.'); }
  const t=await r.text(); let j; try{j=JSON.parse(t)}catch{j=null}
  if(!r.ok){ let m=(j&&j.message)||'Something went wrong'; m=m.replace(/^[A-Z_]+: /,''); if(m==='BAD_PIN')m='Wrong PIN'; const e=new Error(m); e.code=(j&&j.message||'').split(':')[0]; throw e; }
  return j;
}
const $=(s,r=document)=>r.querySelector(s), $$=(s,r=document)=>[...r.querySelectorAll(s)];
function esc(s){return String(s==null?'':s).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]))}
const inr=n=>'\u20B9'+Number(n||0).toLocaleString('en-IN');
function toast(m,err){let t=$('.toast');if(!t){t=document.createElement('div');t.className='toast';document.body.appendChild(t)}t.textContent=m;t.className='toast show'+(err?' err':'');clearTimeout(t._t);t._t=setTimeout(()=>t.classList.remove('show'),3200)}
function theme(){const k='bd_theme';let t=localStorage.getItem(k)||'dark';document.documentElement.dataset.theme=t;
  $$('.js-theme').forEach(b=>{b.textContent=t==='dark'?'\u2600':'\u263E';b.onclick=()=>{t=t==='dark'?'light':'dark';localStorage.setItem(k,t);document.documentElement.dataset.theme=t;theme()}})}
function fx(){const c=document.createElement('canvas');c.id='fx';document.body.prepend(c);const x=c.getContext('2d');let w,h,P=[];
  function rs(){w=c.width=innerWidth;h=c.height=innerHeight}rs();addEventListener('resize',rs);
  const n=innerWidth<700?22:46;for(let i=0;i<n;i++)P.push({x:Math.random()*w,y:Math.random()*h,r:Math.random()*2+.6,v:Math.random()*.4+.1,a:Math.random()*.5+.15});
  if(matchMedia('(prefers-reduced-motion:reduce)').matches)return;
  (function loop(){x.clearRect(0,0,w,h);for(const p of P){p.y-=p.v;p.x+=Math.sin(p.y/50)*.2;if(p.y<-5){p.y=h+5;p.x=Math.random()*w}x.beginPath();x.fillStyle='rgba(255,150,60,'+p.a+')';x.arc(p.x,p.y,p.r,0,7);x.fill()}requestAnimationFrame(loop)})()}
function reveal(){const io=new IntersectionObserver(es=>es.forEach(e=>{if(e.isIntersecting){e.target.classList.add('in');io.unobserve(e.target)}}),{threshold:.12});$$('.reveal').forEach(e=>io.observe(e))}
function tilt(root){$$('.tilt',root).forEach(el=>{if(el._t)return;el._t=1;el.addEventListener('pointermove',e=>{if(e.pointerType==='touch')return;const r=el.getBoundingClientRect(),px=(e.clientX-r.left)/r.width-.5,py=(e.clientY-r.top)/r.height-.5;el.style.transform='perspective(700px) rotateY('+px*8+'deg) rotateX('+-py*8+'deg) translateY(-3px)'});el.addEventListener('pointerleave',()=>el.style.transform='')})}
function counter(el,to,ms){ms=ms||900;const s=performance.now(),f=+el.dataset.v||0;el.dataset.v=to;(function st(t){const p=Math.min(1,(t-s)/ms),v=Math.round(f+(to-f)*(1-Math.pow(1-p,3)));el.textContent=(el.dataset.pre||'')+v.toLocaleString('en-IN');if(p<1)requestAnimationFrame(st)})(s)}
function ago(ts){const s=Math.max(0,Math.round((Date.now()-new Date(ts))/1000));return s<60?s+'s':Math.floor(s/60)+'m '+(s%60)+'s'}
// menu with photo cache
async function loadMenu(){const m=await rpc('get_menu');const need=[];const cache=JSON.parse(localStorage.getItem('bd_ph')||'{}');
  m.forEach(i=>{i.photo=null;if(i.has_photo){const c=cache[i.id];if(c&&c.v===i.ver)i.photo=c.d;else need.push(i.id)}});
  return {items:m,fill:async cb=>{for(let k=0;k<need.length;k+=6){const ids=need.slice(k,k+6);const ph=await rpc('get_photos',{p_ids:ids});
    ids.forEach(id=>{const it=m.find(x=>x.id===id);if(it&&ph[id]){it.photo=ph[id];cache[id]={v:it.ver,d:ph[id]}}});
    try{localStorage.setItem('bd_ph',JSON.stringify(cache))}catch(e){localStorage.removeItem('bd_ph')}cb&&cb()}},cached:()=>m.some(i=>i.photo)}}
window.U={rpc,$,$$,esc,inr,toast,theme,fx,reveal,tilt,counter,ago,loadMenu};
document.addEventListener('DOMContentLoaded',()=>{theme();fx()});
})();
