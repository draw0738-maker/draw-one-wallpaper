// Startup component of the local Dream Skin watcher. No independent windows,
// changes to the signed application or new network listeners.
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {homedir} from 'node:os';
import path from 'node:path';
import fs from 'node:fs/promises';
import {createHash} from 'node:crypto';
const run=promisify(execFile);
const movies={'whale-ink-night':'Night','whale-ink-paper':'Day','whale-ink-day':'Day'};
const digests={"Day": "effd7a637c4c071865f29a68a271fdf531e9b440a9403e547307b09e50c4f574", "Night": "da2e4796b8177f1ea2e1fb85244b943cdf32dcd285bfb0f885271e44fd212a8d"};
export function mainPage(target,verified,theme) {
  if (!Object.hasOwn(movies,theme) || !verified?.pass || !verified?.checks?.documentVisible ||
      !verified?.checks?.windowPass || verified.themeId!==theme || target.type!=='page') return false;
  let url; try { url=new URL(target.url); } catch {return false;}
  return url.protocol==='app:' && url.hostname==='-' && ['/','/index.html'].includes(url.pathname)
     && !/avatar|quick.chat|detached|mini|popover|notification|settings/i.test(url.searchParams.get('initialRoute')||'')
     && !verified.settings?.visible;
}
export function eligible(target,verified,theme) {
  return mainPage(target,verified,theme) && !!(verified.composer?.visible || verified.genericInput?.visible || verified.homePresent);
}
export async function whenReady(target,initial,theme,recheck,valid) {
  let v=initial;
  for (let n=0;n<8 && valid() && mainPage(target,v,theme) && !eligible(target,v,theme);n++) {
    await new Promise(r=>setTimeout(r,180));
    if(!valid())return null;
    v=await recheck();
  }
  return valid() && eligible(target,v,theme) ? v : null;
}
export function coldProcess(list) {
  const matches=list.trim().split('\n').map(line=>line.trim().match(/^(\d+)\s+(\d+):(\d+)\s+\/Applications\/(?:ChatGPT|Codex)\.app\/Contents\/MacOS\/(?:ChatGPT|Codex)$/)).filter(Boolean);
  if (matches.length!==1) return null;
  const [,pid,mins,secs]=matches[0];
  return (+mins*60 + +secs < 60) ? pid : null;
}
export function mountWhale(data,duration=11000,fade=820) {
  if(window.top!==window || !document.body || document.hidden || window.__whaleInkIntro ||
    !document.documentElement.hasAttribute("data-whale-ink"))return false;
  let confirm; const firstPaint=new Promise(resolve=>{confirm=resolve});
  const layer=document.createElement("div");
  const art=new Image();
  const skip=document.createElement("button");
  const style=(node,values)=>{for(const [k,v] of Object.entries(values))node.style.setProperty(k,v,"important")};
  layer.setAttribute('data-whale-intro','loading');
  layer.setAttribute('role','presentation');
  style(layer,{position:"fixed",inset:"0",overflow:"hidden",opacity:"0","pointer-events":"none",
    "z-index":"2147483646",background:"rgb(var(--wi-ground))","-webkit-app-region":"no-drag"});
  style(art,{display:"block",width:"100%",height:"100%","object-fit":"cover","object-position":"100% 50%",
    "max-width":"none","max-height":"none"});
  art.alt="";art.draggable=false;
  style(skip,{position:"absolute",bottom:"24px",right:"24px","border-radius":"999px",
    background:"#101a30df",color:"#fff",border:"1px solid #ffffff73",padding:"7px 16px",
    font:"13px system-ui",cursor:"pointer","pointer-events":"auto"});
  skip.type="button"; skip.textContent="跳过  Esc";
  let started=false,prior=null,finished=false,deadline,timeout,first,second,removeTimer;
  const key=e=>{if(e.key==="Escape"){e.preventDefault();e.stopPropagation();close();}};
  const hide=()=>{if(document.hidden)close()};
  const end=()=>{if(finished)return;
    if(document.hidden || !document.documentElement.hasAttribute("data-whale-ink"))return close();
    layer.dataset.whaleIntro="fade";
    style(layer,{transition:"opacity "+fade+"ms cubic-bezier(.3,0,.2,1)",opacity:"0","pointer-events":"none"});
    skip.style.setProperty("pointer-events","none","important");
    removeTimer=setTimeout(close,fade+40);
  };
  function close(){
    if(finished)return; finished=true;confirm(false);
    clearTimeout(timeout);clearTimeout(deadline);clearTimeout(removeTimer);
    cancelAnimationFrame(first);cancelAnimationFrame(second);
    document.removeEventListener("keydown",key,true);
    document.removeEventListener("visibilitychange",hide);
    window.removeEventListener("pagehide",close);
    const restore=layer.contains(document.activeElement);
    art.onload=art.onerror=null;layer.remove();art.removeAttribute("src");
    if(restore && prior?.isConnected)prior.focus({preventScroll:true});
    if (started) window.__whaleInkIntro={done:true}; else delete window.__whaleInkIntro;
  }
  window.__whaleInkIntro={dispose:close};
  timeout=setTimeout(close,duration+fade+4500);
  skip.onclick=close;layer.onclick=close;
  window.addEventListener("pagehide",close,{once:true});
  document.addEventListener("visibilitychange",hide);
  document.addEventListener("keydown",key,true);
  art.onerror=close;
  art.onload=()=>{
    if(finished||document.hidden||!art.naturalWidth)return close();
    clearTimeout(deadline);
    deadline=setTimeout(close,3000);
    prior=document.activeElement;
    layer.append(art,skip);document.body.appendChild(layer);
    style(layer,{opacity:"1","pointer-events":"auto"});
    if(document.hasFocus())skip.focus({preventScroll:true});
    first=requestAnimationFrame(()=>{second=requestAnimationFrame(()=>{
      if(finished)return;
      clearTimeout(deadline);
      layer.dataset.whaleIntro="playing";
      if (!art.isConnected || !art.naturalWidth || Math.abs(layer.offsetWidth-innerWidth)>1 || Math.abs(layer.offsetHeight-innerHeight)>1) return close();
      started=true;confirm(true);
      deadline=setTimeout(end,duration);
    })});
  };
  art.src="data:image/webp;base64,"+data;
  deadline=setTimeout(close,4200);
  return firstPaint;
}
const support=path.join(homedir(),'Library/Application Support/CodexWhaleInk');

export async function filmFor(target,verified,theme) {
  if(!eligible(target,verified,theme))return null;
  const {stdout}=await run('/bin/ps',['-U',String(process.getuid()),'-o','pid=,etime=,comm='],{maxBuffer:4*1024*1024});
  const pid=coldProcess(stdout);
  if (!pid) return null;
  const claim=path.join(support,'native-intro-v6.pid');
  try {
    const meta=await fs.lstat(claim);
    if(meta.isFile() && meta.uid===process.getuid() && Date.now()-meta.mtimeMs<90000 &&
      (await fs.readFile(claim,'utf8')).trim()===pid) return null;
  } catch(e) {if(e.code!=='ENOENT')throw e;}
  const stamp=path.join(support,'last-intro.pid');
  try {const stat=await fs.lstat(stamp); if(!stat.isFile() || stat.uid!==process.getuid())return null;
    if(Date.now()-stat.mtimeMs<120000 && (await fs.readFile(stamp,'utf8')).trim()===pid)return null;
  } catch(e){if(e.code!=='ENOENT')throw e;}
  const name=verified.whaleShell==="dark" ? "Night" : verified.whaleShell==="light" ? "Day" : movies[theme];
  const film=await fs.readFile(path.join(support,'films-v6',name+'.webp'));
  if(createHash("sha256").update(film).digest('hex')!==digests[name])throw new Error("Whale film integrity");
  const code='('+mountWhale.toString()+')('+JSON.stringify(film.toString('base64'))+')';
  return {code, async confirm() {
    const pending=stamp+'.'+process.pid+'.'+Date.now();
    await fs.writeFile(pending,pid,{flag:'wx',mode:0o600});
    await fs.rename(pending,stamp);
  }};
}
