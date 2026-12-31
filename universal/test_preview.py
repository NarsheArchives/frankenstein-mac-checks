"""Run with Godot 4.4.1 and the neighboring synthetic test project only."""
import os, platform, re, subprocess, sys, tempfile, zipfile
from pathlib import Path
import build as b
sys.path.insert(0,str(b.HERE.parent/'tests'))
import run as lab

# Fake Atlas executable for the Mac test. Only the arguments needed for our
# synthetic copy are added. The real shell and Godot perform every check.
STUB = r'''
#include <unistd.h>
#include <stdlib.h>
#include <string.h>
#ifdef TEST_RELEASE_VIEWER
#include <stdio.h>
extern const char *synthetic_viewer_cpu(void);
#endif
int main(int argc, char **argv) {
    if (argc>64) return 77;
#ifdef TEST_RELEASE_VIEWER
    printf("SYNTHETIC RELEASE VIEWER %s\n",synthetic_viewer_cpu());
    fflush(stdout);
#endif
    char *out[80]={getenv("GODOT")};
    int n=1, pack=0, script=0;
    for (int i=1;i<argc;i++) {
        if (!strcmp(argv[i],"--main-pack")) pack=1;
        if (!strcmp(argv[i],"--script")) script=1;
    }
    if (!pack) {
        out[n++]="--path"; out[n++]=getenv("BOOTSTRAP");
    }
    if (!script) {
        out[n++]="--headless"; out[n++]="--audio-driver"; out[n++]="Dummy";
        out[n++]="--quit-after"; out[n++]="180";
    }
    for (int i=1;i<argc;i++) out[n++]=argv[i];
    execv(out[0],out);
    return 78;
}
'''
def test(engine,work):
    arch = {"amd64":"x86_64","aarch64":"arm64"}.get(platform.machine().lower(),platform.machine().lower())
    assert arch in ('x86_64','arm64')
    other = 'arm64' if arch=='x86_64' else 'x86_64'
    home=work/'ci-home'
    (home/'data').mkdir(parents=True)
    boot=work/'Boot'
    boot.mkdir()
    (boot/'project.godot').write_bytes(lab.CONFIG)
    env = {k:os.environ[k] for k in ("PATH","TMPDIR","TEMP","TMP","SYSTEMROOT","WINDIR","LANG","LC_ALL") if k in os.environ}
    env.update(HOME=str(home),APPDATA=str(home),LOCALAPPDATA=str(home),USERPROFILE=str(home),
        GODOT=str(engine),BOOTSTRAP=str(boot),FRANKENSTEIN_HOME=home.as_posix(),ATLAS_DATA_DIR=(home/'data').as_posix())
    def call(args,status=0):
        return lab.invoke(args,env,work,status)
    print('Godot',call([engine,'--headless','--version']).strip(),platform.system(),arch)
    lab.PREVIEW=b.HERE
    base=Path(sys.argv[2]).read_bytes() if len(sys.argv)==3 else lab.compile_base(engine,work,env)
    assert base.startswith(b'GDSC')
    original={
        'project.godot':lab.CONFIG,
        lab.ROUTE:b'[remap]\n\npath="res://scripts/game_view.gdc"\n',
        'scripts/game_view.gdc':base,
        'scripts/atlas_roots.gd':b'extends RefCounted\nstatic func data_dir() -> String:\n    return OS.get_environment("ATLAS_DATA_DIR")\n',
        'probe.tscn':b'[gd_scene load_steps=2 format=3]\n[ext_resource type="Script" path="res://probe.gd" id="1"]\n[node name="Test" type="Node"]\nscript = ExtResource("1")\n',
        'probe.gd':(lab.TESTS/'probe.gd').read_bytes(),
    }
    clean=lab.encode(original)
    updated=dict(original)
    updated[lab.ROUTE]=b'[remap]\n\npath="res://scripts/menu_trial.gd"\n'
    updated['scripts/frankenstein_base.gd.remap']=original[lab.ROUTE]
    updated['scripts/menu_trial.gd']=(b.HERE/'dialogue.gd').read_bytes()
    wanted=lab.encode(updated,original)
    zipfile_path=work/'Preview.zip'
    profiles=b.profile(arch,clean)+b.profile(other,clean,b.sha(wanted))
    assert b.package(zipfile_path,profiles)==b.package(work/'repeat.zip',profiles)
    if lab.DARWIN:
        call(['/usr/bin/ditto','-x','-k',zipfile_path,work])
        assert os.access(work/b.NAME/b.ENTRY,os.X_OK)
    else:
        with zipfile.ZipFile(zipfile_path) as z: z.extractall(work)
    here=work/b.NAME
    support=here/b.SUPPORT
    app=work/"A Tester's Atlas & Co.app"
    res=app/'Contents/Resources'
    for name in ('assets','packs'):
        (res/name).mkdir(parents=True)
    pck=res/'XenoAtlas.pck'
    out=work/'Preview.pck'
    conf=work/'fixture.txt'
    hook=support/'dialogue.gd'
    cmd=[engine,'--headless','--audio-driver','Dummy','--path',boot,'--quit-after','180','--script',support/'make.gd','--']
    def make(data,code,msg,rule=None,cpu=arch,file=hook):
        conf.write_bytes((b.profile(arch,data) if rule is None else rule).encode())
        pck.write_bytes(data)
        result=call(cmd+[pck,file,out,conf,cpu],code)
        assert msg in result and pck.read_bytes()==data, result[-600:]
    make(clean,3,'Architecture mismatch',cpu=other)
    make(clean,3,'Unrecognized',rule=b.profile(arch,b'other'))
    make(clean,3,'Unrecognized',rule=profiles+profiles)
    make(clean,3,'script changed',file=conf)
    for off,value in ((0,0),(20,1),(96,255),(100,255),(-9,1)):
        bad=bytearray(clean)
        bad[off]^=value or 1
        make(bytes(bad),4,'Unsupported layout')
    for change in ({'scripts/menu_trial.gd':b'no'}, {'scripts/frankenstein_base.gd.remap':b'no'},
                   {'scripts/game_view.gd':b'no'}, {lab.ROUTE:b'unknown'}):
        make(lab.encode(dict(original,**change)),4,'view')
    assert not out.exists()
    make(clean,6,'verification failed',rule=b.profile(arch,clean,'0'*64))
    out.unlink()
    make(clean,0,'PACK VERIFIED',rule=b.profile(arch,clean,b.sha(wanted)))
    assert out.read_bytes()==wanted
    out.unlink()
    make(clean,0,'PACK VERIFIED')
    make(clean,2,'unused Preview.pck')
    assert out.read_bytes()==wanted
    print('PASS universal packaging, both verification paths, independent bytes, 15 refusal cases')
    launch=[engine,'--headless','--audio-driver','Dummy','--main-pack',out,'--quit-after','180']
    assert 'DIALOGUE CHECK PASSED' in call(launch+['--script',support/'check.gd'])
    modes=[('--both','dialogue,history'),('--boxes-only','dialogue'),('--history-only','history')]
    for _,mode in modes:
        env['FRANKENSTEIN_FLAGS']=mode
        result=call(launch)
        line=next(line for line in result.splitlines() if line.startswith("PREVIEW TESTS "))
        assert ' failures 0 mode '+mode+' OS ' in line and ' arch '+arch in line, line
        print(line)
    if not lab.DARWIN: return
    launcher=here/b.ENTRY
    alt=here/'Alternate launcher.command'
    for script in (launcher,alt): call(['/bin/bash','-n',script])
    menus=re.findall(r"<<'APPLE'[^\n]*\n(.*?)\nAPPLE\n",launcher.read_text(encoding='utf8'),re.S)
    assert len(menus)==3
    for i,body in enumerate(menus):
        src=work/f'dialog{i}.applescript'
        src.write_bytes(body.encode())
        call(['/usr/bin/osacompile','-o',src.with_suffix('.scpt'),src])
    print('PASS Bash syntax and all three macOS dialog scripts compiled')
    exe=app/'Contents/MacOS/XenoAtlas'
    lib=app/'Contents/Frameworks/libatlas_viewer.dylib'
    for each in [exe,lib]: each.parent.mkdir(parents=True)
    stub=work/'dummy.c'
    stub.write_text(STUB,encoding='utf8')
    call(['/usr/bin/clang','-o',exe,stub])
    lib.write_bytes(b'wrong architecture')
    profile=home/'Library/Application Support/Frankenstein Mac Preview'/arch
    identified=call([alt,'--identify',app])
    assert arch in identified and b.sha(clean) in identified and str(work) not in identified and not profile.exists()
    assert 'viewer library' in call([launcher,'--check',app],1)
    call(['/usr/bin/clang','-dynamiclib','-o',lib,stub])
    pck.write_bytes(clean+b'changed')
    assert 'Unrecognized Atlas pack' in call([launcher,'--check',app],1)
    assert not profile.exists()
    pck.write_bytes(clean)
    for flag,mode in [('--check',None)]+modes:
        result=call([alt if flag=='--history-only' else launcher,flag,app])
        if mode:
            assert ' failures 0 mode '+mode+' OS macOS arch '+arch in result, result[-800:]
        else:
            assert 'Setup passed' in result and 'PREVIEW TESTS' not in result
        assert pck.read_bytes()==clean and not list(profile.glob('session.*')) and not (profile/'launcher.lock').exists()
        print('PASS packaged macOS launcher',arch,flag,'and session cleanup')
    (profile/'launcher.lock').mkdir()
    assert 'Another preview' in call([launcher,'--check',app],1)
    hook.write_bytes(b'changed')
    assert 'Missing or changed' in call([launcher,'--check',app],1)
    print('PASS native identification, wrong pack and library, busy profile and damaged files')
    import test_developer
    test_developer.run(call,work,arch,clean,wanted,app,stub)

if __name__=='__main__':
    if os.getenv('GITHUB_ACTIONS'): assert lab.DARWIN
    with tempfile.TemporaryDirectory(prefix='Dual Mac Test ') as td:
        test(Path(sys.argv[1]).resolve(strict=True),Path(td).resolve())
