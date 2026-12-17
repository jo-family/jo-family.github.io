// 봉다방 찜 도우미 v002 - 복사한 유튜브 주소를 보면 「찜할까요?」를 물어봄
(function(){
var K='bdb_zzim',SEEN='bdb_clip_seen';
function vid(s){s=String(s||'');var m=s.match(/(?:youtu\.be\/|[?&]v=|\/shorts\/|\/live\/|\/embed\/)([A-Za-z0-9_-]{11})/);return m?{id:m[1],sh:/\/shorts\//.test(s)}:null;}
function get(){try{return JSON.parse(localStorage.getItem(K))||[]}catch(e){return[]}}
function set(v){localStorage.setItem(K,JSON.stringify(v.slice(0,200)))}
function esc(s){return String(s||'').replace(/[&<>"]/g,function(c){return{'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]})}
function say(t){try{speechSynthesis.cancel();var u=new SpeechSynthesisUtterance(t);u.lang='ko-KR';u.rate=.9;speechSynthesis.speak(u);}catch(e){}}
var st=document.createElement('style');st.textContent='#zq{position:fixed;inset:0;background:rgba(0,0,0,.6);display:none;align-items:center;justify-content:center;z-index:99;font-family:Pretendard,sans-serif;word-break:keep-all}#zq .b{background:#fff;border-radius:28px;padding:30px 40px;width:min(92vw,900px);display:flex;flex-direction:column;align-items:center;gap:18px;text-align:center}#zq h2{font-size:44px;font-weight:900;color:#111}#zq img{width:min(56vw,480px);aspect-ratio:16/9;object-fit:cover;border-radius:16px;background:#ccc}#zq p{font-size:26px;font-weight:700;line-height:1.4;color:#111}#zq .bt{display:flex;gap:20px}#zq button{height:86px;min-width:250px;padding:0 30px;border-radius:20px;border:0;font-size:32px;font-weight:900;font-family:inherit;color:#fff;background:#e03131;box-shadow:0 5px 0 rgba(0,0,0,.25)}#zq button.no{background:#868e96}';
document.head.appendChild(st);
var ov=document.createElement('div');ov.id='zq';ov.innerHTML='<div class="b"><h2 id="zqT"></h2><img id="zqI" alt=""><p id="zqP"></p><div class="bt" id="zqB"></div></div>';
function attach(){document.body.appendChild(ov);}
if(document.body)attach();else document.addEventListener('DOMContentLoaded',attach);
function $(i){return document.getElementById(i)}
function close(){ov.style.display='none';}
function title(v,cb){fetch('https://noembed.com/embed?url='+encodeURIComponent('https://www.youtube.com/watch?v='+v.id)).then(function(r){return r.json()}).then(function(j){cb(j.title||'')}).catch(function(){cb('')});}
var curV=null,curT='';
function ask(v){curV=v;curT='';$('zqT').textContent='⭐ 방금 본 영상, 찜할까요?';$('zqI').src='https://i.ytimg.com/vi/'+v.id+'/hqdefault.jpg';$('zqP').textContent='제목 불러오는 중…';
 $('zqB').innerHTML='<button id="zqY">⭐ 찜하기</button><button class="no" id="zqN">아니요</button>';$('zqY').onclick=function(){save(curV,curT)};$('zqN').onclick=close;ov.style.display='flex';say('방금 본 영상, 찜할까요?');
 title(v,function(t){if(curV===v){curT=t;$('zqP').textContent=t||'유튜브 영상';}});}
function save(v,t){var L=get();L=L.filter(function(x){return x.id!==v.id});L.unshift({id:v.id,sh:v.sh,t:t||'찜한 영상',d:Date.now()});set(L);
 $('zqT').textContent='⭐ 찜 했어요!';$('zqP').innerHTML=esc(t||'')+'<br>「찜! 영상」에 모아 두었어요.';$('zqB').innerHTML='<button class="no" id="zqN">확인</button>';$('zqN').onclick=close;say('찜 했어요');
 try{window.dispatchEvent(new Event('zzim'))}catch(e){}
 if(!t)title(v,function(nt){if(!nt)return;var L2=get();L2.forEach(function(x){if(x.id===v.id)x.t=nt});set(L2);try{window.dispatchEvent(new Event('zzim'))}catch(e){}});
 setTimeout(function(){if($('zqT').textContent==='⭐ 찜 했어요!')close();},4000);}
var busy=0;
function check(){if((busy&&Date.now()-busy<5000)||document.visibilityState!=='visible'||ov.style.display==='flex')return;if(!navigator.clipboard||!navigator.clipboard.readText)return;busy=Date.now();
 navigator.clipboard.readText().then(function(t){busy=0;var v=vid(t);if(!v)return;if(localStorage.getItem(SEEN)===v.id)return;localStorage.setItem(SEEN,v.id);if(get().some(function(x){return x.id===v.id}))return;ask(v);}).catch(function(){busy=0;});}
window.addEventListener('focus',function(){setTimeout(check,400)});
document.addEventListener('visibilitychange',function(){setTimeout(check,400)});
setTimeout(check,900);
window.zzimCheck=check;
})();
