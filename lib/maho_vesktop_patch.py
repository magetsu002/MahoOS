#!/usr/bin/env python3
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path


# Discord UI sound assets have their own HTML audio path; voice/WebRTC and
# attachment/media playback use different sources. Do not change user presence,
# NotificationVolume settings, output volume or any communication stream.
NOTIFY_RENDERER = r"""((quiet) => {
    let state = globalThis.__mahoNotifyAudio;
    if (!state) {
        const original = HTMLMediaElement.prototype.play;
        state = {quiet: false, blocked: 0, played: 0, installed: true, active: new Set()};
        state.isAlert = element => {
            if (element.srcObject) return false;
            try {
                const url = new URL(element.currentSrc || element.src, location.href);
                return /^(discord\.com|canary\.discord\.com|ptb\.discord\.com)$/.test(url.hostname)
                    && /^\/assets\/[^/]+\.(mp3|ogg|wav|m4a)$/.test(url.pathname);
            } catch { return false; }
        };
        HTMLMediaElement.prototype.play = function(...args) {
            if (state.isAlert(this)) {
                if (state.quiet) { state.blocked++; return Promise.resolve(); }
                state.played++;
                state.active.add(this);
                this.addEventListener('ended', () => state.active.delete(this), {once: true});
                this.addEventListener('pause', () => state.active.delete(this), {once: true});
                this.addEventListener('error', () => state.active.delete(this), {once: true});
                if (state.active.size > 256) state.active.delete(state.active.values().next().value);
            }
            return original.apply(this, args);
        };
        globalThis.__mahoNotifyAudio = state;
    }
    state.quiet = Boolean(quiet);
    if (state.quiet) {
        for (const sound of state.active) {
            if (state.isAlert(sound)) sound.pause();
        }
        state.active.clear();
    }
    return {installed: state.installed, quiet: state.quiet, blocked: state.blocked, played: state.played};
})"""

NOTIFY_MAIN = r"""
globalThis.__mahoVesktopNotify={installed:false,quiet:false};
let mahoNotifyBusy=false;
let mahoNotifyTick=async()=>{
    if(mahoNotifyBusy||!U||U.isDestroyed())return;
    mahoNotifyBusy=true;
    try{
        let f=require('fs'),p=require('path'),r=process.env.XDG_RUNTIME_DIR||('/run/user/'+process.getuid());
        let dir=p.join(r,'maho'),input=p.join(dir,'notify-status.json');
        let quiet=false;
        try{
            let value=JSON.parse(f.readFileSync(input,'utf8'));
            let age=Date.now()/1000-value.updated_at;
            if(value.active&&age>=0&&age<5&&Number.isInteger(value.pid)&&value.pid>0){
                process.kill(value.pid,0);quiet=Boolean(value.quiet||value.dnd);
            }
        }catch{}
        let result=await U.webContents.executeJavaScript(RENDERER+'('+JSON.stringify(quiet)+')');
        globalThis.__mahoVesktopNotify=result;
        f.mkdirSync(dir,{recursive:true,mode:448});
        let out=p.join(dir,'vesktop-notify-status.json'),tmp=out+'.'+process.pid+'.tmp';
        f.writeFileSync(tmp,JSON.stringify({...result,version:1,pid:process.pid,updated_at:Date.now()/1000}),{mode:384});
        f.renameSync(tmp,out);
    }catch{globalThis.__mahoVesktopNotify={installed:false,quiet:false};}
    finally{mahoNotifyBusy=false;}
};
let mahoNotifyTimer=setInterval(mahoNotifyTick,250);mahoNotifyTimer.unref();
H.app.on('before-quit',()=>clearInterval(mahoNotifyTimer));
""".replace('RENDERER', json.dumps(NOTIFY_RENDERER))

# Fixed local diagnostic: exercises Discord's real UI-sound module without
# sending messages or allowing the diagnostic sound to reach the speakers.
NOTIFY_TEST = r"""(async()=>{
    const state=globalThis.__mahoNotifyAudio;
    const search=globalThis.Vencord?.Webpack?.findByProps;
    if(!state||!search)return {ok:false,error:'sound-api-unavailable',vencord:!!globalThis.Vencord};
    const player=search('playSound');
    const Sound=search('WebAudioSound')?.WebAudioSound;
    if(!player&&!Sound)return {ok:false,error:'sound-module-unavailable'};
    const before={blocked:state.blocked,played:state.played};
    const play=HTMLMediaElement.prototype.play;
    const muted=new Map();
    let instance;
    HTMLMediaElement.prototype.play=function(...args){
        if(state.isAlert(this)){if(!muted.has(this))muted.set(this,this.muted);this.muted=true;}
        return play.apply(this,args);
    };
    try{
        if(Sound){
            instance=new Sound('message1',null,1,0);
            const element=await instance.ensureAudio();
            muted.set(element,element.muted);element.muted=true;
            instance.play();
        }else player.playSound('message1',1);
        await new Promise(resolve=>setTimeout(resolve,800));
        return {ok:true,quiet:state.quiet,blocked:state.blocked-before.blocked,played:state.played-before.played};
    }finally{
        HTMLMediaElement.prototype.play=play;
        if(instance)instance.stop();
        for(const [sound,previous]of muted){sound.pause();sound.muted=previous;}
    }
})()"""

SECOND_INSTANCE_OLD = (
    'H.app.on("second-instance",(a,c,p,u)=>{u.IS_DEV?H.app.quit():U&&'
    '(U.isMinimized()&&U.restore(),U.isVisible()||U.show(),U.focus())})'
)
SECOND_INSTANCE_NEW = (
    'H.app.on("second-instance",(a,c,p,u)=>{u.IS_DEV?H.app.quit():'
    'globalThis.__mahoVesktopActivate()})'
)

OWNER_ANCHOR = 'Es=!0;H.app.requestSingleInstanceLock({IS_DEV:!1})?zO():'
OWNER_REPLACEMENT = (
    'Es=!0;'
    'globalThis.__mahoVesktopActivate=()=>{U&&'
    '(U.isMinimized()&&U.restore(),U.isVisible()||U.show(),U.focus())};'
    'globalThis.__mahoVesktopSetupControl=()=>{'
    'try{'
    'let n=require("net"),f=require("fs"),s=process.env.MAHO_VESKTOP_CONTROL_SOCKET,'
    'o=process.env.MAHO_VESKTOP_OWNER_FILE;'
    'if(!s)return;'
    'if(f.existsSync(s)){console.error("Maho Vesktop control socket already exists:",s);'
    'process.exit(79)}'
    'let v=n.createServer({allowHalfOpen:true},c=>{let b="";c.setEncoding("utf8");'
    'c.setTimeout(3000,()=>c.destroy());c.on("error",()=>{});'
    'c.on("data",d=>{b+=d;if(b.length>8192)c.destroy()});'
    'c.on("end",()=>{try{let q=JSON.parse(b||"{}");'
    'if(q.action==="notify-state"){c.end(JSON.stringify(globalThis.__mahoVesktopNotify||{installed:false})+"\\n");return}'
    'if(q.action==="notify-test"){if(!U){c.end(JSON.stringify({ok:false,error:"window-unavailable"})+"\\n");return}'
    + 'U.webContents.executeJavaScript(' + json.dumps(NOTIFY_TEST) + ').then(r=>c.end(JSON.stringify(r)+"\\n")).catch(()=>c.end(JSON.stringify({ok:false,error:"test-unavailable"})+"\\n"));return}'
    'if(q.action==="ping"){c.end(JSON.stringify({ok:true,pid:process.pid})+"\\n");return}'
    'if(q.action==="state"){c.end(JSON.stringify({ok:true,pid:process.pid,'
    'visible:!!U&&U.isVisible(),minimized:!!U&&U.isMinimized()})+"\\n");return}'
    'if(q.action==="hide"){if(U)U.hide();c.end(JSON.stringify({ok:true,pid:process.pid})+"\\n");return}'
    'if(q.action==="minimize"){if(U)U.minimize();c.end(JSON.stringify({ok:true,pid:process.pid})+"\\n");return}'
    'if(q.action==="close"){if(U)U.close();c.end(JSON.stringify({ok:true,pid:process.pid})+"\\n");return}'
    'if(q.action==="activate"){globalThis.__mahoVesktopActivate();'
    'if(typeof q.url==="string"&&q.url.startsWith("discord://")&&U){try{Mc(q.url)}catch{}};'
    'c.end(JSON.stringify({ok:true,pid:process.pid,activated:true})+"\\n");return}'
    'c.end(JSON.stringify({ok:false,error:"unsupported_action"})+"\\n")}'
    'catch(e){c.end(JSON.stringify({ok:false,error:"bad_request"})+"\\n")}})});'
    'globalThis.__mahoVesktopControlServer=v;'
    'v.on("error",e=>{console.error("Maho Vesktop control socket error",e);process.exit(80)});'
    'v.listen(s,()=>{try{f.chmodSync(s,384)}catch{};'
    'console.log("Maho Vesktop control socket listening at",s)});'
    'let x=()=>{try{v.close()}catch{};try{f.unlinkSync(s)}catch{};'
    'if(o)try{f.unlinkSync(o)}catch{}};'
    'H.app.on("before-quit",x);process.on("exit",x)'
    '}catch(e){console.error("Maho Vesktop control setup failed",e);process.exit(80)}};'
    + NOTIFY_MAIN +
    'H.app.requestSingleInstanceLock({IS_DEV:!1})?'
    '(globalThis.__mahoVesktopSetupControl(),zO()):'
)


def patch_main(source: str) -> str:
    # Vesktop 1.7.2 has a new native second-instance handler (including shortcuts).
    # Keep that handler intact and install Maho control only for the normal owner.
    anchor = '$a=!0;hx=je.values["run-shortcut"];Y.app.requestSingleInstanceLock({IS_DEV:!1,runShortcut:hx})?hx?(console.error("Vesktop is not running, so --run-shortcut has no effect"),Y.app.exit(1)):jU():'
    handler = 'Y.app.on("second-instance",(l,d,c,f)=>{if(f?.runShortcut){let m=Jr(f.runShortcut);m&&To(m);return}if(f?.IS_DEV)return Y.app.quit();if(!U)return;let p=d.find(m=>m.startsWith("discord://"));p&&Mf(p),rt(U)})'
    if source.count(anchor) == 1 and source.count(handler) == 1:
        replacement = OWNER_REPLACEMENT.replace('Es=!0;', '$a=!0;hx=je.values["run-shortcut"];', 1).replace('H.app', 'Y.app').replace('Mc(q.url)', 'Mf(q.url)')
        tail = 'Y.app.requestSingleInstanceLock({IS_DEV:!1})?(globalThis.__mahoVesktopSetupControl(),zO()):'
        new_tail = 'Y.app.requestSingleInstanceLock({IS_DEV:!1,runShortcut:hx})?hx?(console.error("Vesktop is not running, so --run-shortcut has no effect"),Y.app.exit(1)):(globalThis.__mahoVesktopSetupControl(),jU()):'
        if replacement.count(tail) != 1:
            raise RuntimeError("unexpected Maho owner replacement")
        return source.replace(anchor, replacement.replace(tail, new_tail, 1), 1)
    if source.count(SECOND_INSTANCE_OLD) != 1:
        raise RuntimeError("unexpected Vesktop second-instance handler shape")
    if source.count(OWNER_ANCHOR) != 1:
        raise RuntimeError("unexpected Vesktop single-instance bootstrap shape")
    patched = source.replace(SECOND_INSTANCE_OLD, SECOND_INSTANCE_NEW, 1)
    patched = patched.replace(OWNER_ANCHOR, OWNER_REPLACEMENT, 1)
    if patched == source:
        raise RuntimeError("Vesktop patch made no changes")
    return patched


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Apply Maho's bounded Vesktop activation/control patch."
    )
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path, nargs="?")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()

    raw = args.source.read_bytes()
    source = raw.decode("utf-8")
    patched = patch_main(source).encode("utf-8")
    if args.check:
        print(f"source_sha256={sha256_bytes(raw)}")
        print(f"patched_sha256={sha256_bytes(patched)}")
        print(f"source_bytes={len(raw)}")
        print(f"patched_bytes={len(patched)}")
        return 0

    if args.output is None:
        parser.error("output is required unless --check is used")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_bytes(patched)
    print(f"source_sha256={sha256_bytes(raw)}")
    print(f"patched_sha256={sha256_bytes(patched)}")
    print(f"output={args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
