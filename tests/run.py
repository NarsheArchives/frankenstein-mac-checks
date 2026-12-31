"""Test the published script path with a synthetic pack and upstream Godot only."""
import hashlib
import os
from pathlib import Path
import platform
import shutil
import struct
import subprocess
import sys
import tempfile
import re

TESTS = Path(__file__).resolve().parent
PREVIEW = TESTS.parent / "preview"
DARWIN = sys.platform == "darwin"
ARCH = platform.machine()
PIN = {
    "Preview.command": "d4e0e352cde6207d1657fbf216127693316d2286fc7973723896cf4184e7b6e5",
    "check.gd": "d4176e690041b85d0a27de67427bb54c9067a990b200d3bd13ef174e939a8c8c",
    "dialogue.gd": "37b461627a26fc064f7940d7cfa47b6b45d2009beab293ca684884b1cd9b0336",
    "make.gd": "c37c1cd22fdc1d0ef4099d98f4eb55fd3bc3e1d6d5f2f8ca37d6e303e63cff9b",
}
CONFIG = b'config_version=5\n[application]\nconfig/name="PreviewTest"\nrun/main_scene="res://probe.tscn"\n'
ROUTE = "scripts/game_view.gd.remap"


def require(ok, reason):
    if not ok:
        raise RuntimeError(reason)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def encode(files, keep=None):
    """Independent expected bytes for a tiny, unencrypted Godot 4.4.1 fixture."""
    head = bytearray(100)
    struct.pack_into("<4sIIIII", head, 0, b"GDPC", 2, 4, 4, 1, 0)
    struct.pack_into("<I", head, 96, len(files))
    body = bytearray()
    positions = {}

    def add(name, value):
        positions[name] = (len(body),len(value),hashlib.md5(value).digest(),0)
        body.extend(value)
        body.extend(bytes(-len(body)%16))

    for name, value in (keep or {}).items():
        add(name, value)
    for name, value in files.items():
        if keep is None or keep.get(name)!=value:
            add(name, value)
    for name in files:
        key = name.encode()
        key += bytes(-len(key)%4)
        head.extend(struct.pack("<I",len(key))+key)
        head.extend(struct.pack("<QQ16sI",*positions[name]))
    head.extend(bytes(-len(head)%16))
    struct.pack_into("<Q",head,24,len(head))
    return bytes(head+body)


def compile_base(engine, work, env):
    # Match the export's .gd.remap -> .gdc path, using only the dummy base.
    directory = work/"Stub source"
    directory.mkdir()
    (directory/"project.godot").write_bytes(b'config_version=5\n[application]\nconfig/name="Test"\n')
    shutil.copyfile(TESTS/"fixture.gd",directory/"fixture.gd")
    preset = '''[preset.0]
name="Fixture"
platform="Linux"
runnable=true
dedicated_server=false
custom_features=""
export_filter="all_resources"
include_filter=""
exclude_filter=""
export_path=""
patches=PackedStringArray()
encryption_include_filters=""
encryption_exclude_filters=""
encrypt_pck=false
encrypt_directory=false
script_export_mode=2
[preset.0.options]
binary_format/embed_pck=false
'''
    (directory/"export_presets.cfg").write_text(preset,encoding="utf8")
    output=work/"stub.pck"
    # A cold editor start on shared Intel macOS can exceed 50 seconds.
    # Give only the synthetic export extra time. All app checks keep their limits.
    invoke([engine,"--headless","--path",directory,"--export-pack","Fixture",output],env,work,timeout=160)
    pack=output.read_bytes()
    require(struct.unpack_from("<4sIIIII",pack)==(b"GDPC",2,4,4,1,0),"Wrong fixture format")
    base=struct.unpack_from("<Q",pack,24)[0]
    i=100
    for _ in range(struct.unpack_from("<I",pack,96)[0]):
        n=struct.unpack_from("<I",pack,i)[0]
        name=pack[i+4:i+4+n].rstrip(b"\0").decode()
        i+=4+n
        start,size=struct.unpack_from("<QQ",pack,i)
        i+=36
        if name=="fixture.gdc":
            result=pack[base+start:base+start+size]
            require(result.startswith(b"GDSC"),"Not a compiled fixture")
            return result
    raise RuntimeError("Missing compiled base fixture")


def fixture(compiled):
    original = {
        "project.godot":CONFIG,
        ROUTE:b'[remap]\n\npath="res://scripts/fixture.gdc"\n',
        "scripts/fixture.gdc":compiled,
        "scripts/atlas_roots.gd":b'extends RefCounted\nstatic func data_dir() -> String:\n    return OS.get_environment("ATLAS_DATA_DIR")\n',
        "probe.tscn":b'[gd_scene load_steps=2 format=3]\n[ext_resource type="Script" path="res://probe.gd" id="1"]\n[node name="Test" type="Node"]\nscript = ExtResource("1")\n',
        "probe.gd":(TESTS/"probe.gd").read_bytes(),
    }
    remapped = dict(original)
    remapped[ROUTE] = b'[remap]\n\npath="res://scripts/menu_trial.gd"\n'
    remapped["scripts/frankenstein_base.gd.remap"] = original[ROUTE]
    remapped["scripts/menu_trial.gd"] = (PREVIEW/"dialogue.gd").read_bytes()
    return encode(original), encode(remapped, original)


def invoke(args, env, cwd, expected=0, timeout=50):
    result = subprocess.run([str(a) for a in args], cwd=cwd, env=env, stdin=subprocess.DEVNULL,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=timeout)
    output = result.stdout.decode("utf8",errors="replace")
    if result.returncode!=expected or (expected==0 and ("ERROR:" in output or "SCRIPT ERROR" in output)):
        raise RuntimeError(f"Unexpected exit {result.returncode}\n{output[-2100:]}")
    return output


def test(engine, work):
    for name, digest in PIN.items():
        require(sha((PREVIEW/name).read_bytes())==digest,"Published file changed: "+name)
    env = {k:os.environ[k] for k in ("PATH","TMPDIR","TEMP","TMP","SYSTEMROOT","WINDIR","LANG","LC_ALL") if k in os.environ}
    home=work/"ci-home"
    home.mkdir()
    src=work/"Test Preview"
    src.mkdir()
    app=work/"Synthetic Atlas.app"
    resources=app/"Contents/Resources"
    for name in ("assets","packs"):
        (resources/name).mkdir(parents=True)
    startup=work/"Bootstrap"
    startup.mkdir()
    (startup/"project.godot").write_bytes(CONFIG)
    env.update(HOME=str(home), APPDATA=str(home), LOCALAPPDATA=str(home), USERPROFILE=str(home),
               GODOT=str(engine), BOOTSTRAP=str(startup), FRANKENSTEIN_HOME=home.as_posix(),
               ATLAS_DATA_DIR=(home/"data").as_posix(), FRANKENSTEIN_FLAGS="dialogue,history")
    (home/"data").mkdir()
    version=invoke([engine,"--headless","--version"],env,work).strip()
    require("4.4.1.stable" in version,"Expected Godot 4.4.1, got "+version)
    print("Godot",version,platform.system(),platform.machine(),flush=True)
    compiled=compile_base(engine,work,env)
    clean, wanted=fixture(compiled)
    pack=resources/"XenoAtlas.pck"
    pack.write_bytes(clean)
    target=work/"Preview.pck"
    build=[engine,"--headless","--audio-driver","Dummy","--path",startup,"--quit-after","180","--script"]
    args=["--",pack,PREVIEW/"dialogue.gd",target]
    rejected=invoke(build+[PREVIEW/"make.gd"]+args,env,work,3)
    require("Unrecognized Mac pack" in rejected and not target.exists(),"Unrecognized input accepted")
    for name in PIN:
        shutil.copyfile(PREVIEW/name,src/name)
    # The production builder refuses anything but the original Mac PCK.
    # Bind only this temporary copy's input/output pins to the synthetic pair.
    recipe=(src/"make.gd").read_text(encoding="utf8")
    for label, blob in [("SOURCE",clean),("RESULT",wanted)]:
        recipe, n = re.subn('const '+label+' := "[0-9a-f]{64}"','const '+label+' := "'+sha(blob)+'"',recipe)
        require(n==1,"Unexpected recipe")
    (src/"make.gd").write_bytes(recipe.encode())
    invoke(build+[src/"make.gd"]+args,env,work)
    require(target.read_bytes()==wanted,"Generated pack differs from independent reference")
    invoke(build+[src/"make.gd"]+args,env,work,2)
    require(target.read_bytes()==wanted,"Occupied file was overwritten")
    print("PASS release pins, input refusal, independent pack comparison and occupied output protection")
    launch=[engine,"--headless","--audio-driver","Dummy","--main-pack",target,"--quit-after","180"]
    check=invoke(launch+["--script",src/"check.gd"],env,work)
    require("FRANKENSTEIN DIALOGUE CHECK PASSED" in check,"Published check failed")
    print("PASS published check.gd with synthetic view and roots")
    for flag in ("dialogue,history","dialogue","history"):
        env["FRANKENSTEIN_FLAGS"]=flag
        result=invoke(launch,env,work)
        probe=next((line for line in result.splitlines() if line.startswith("PREVIEW TESTS ")),"")
        require(" failures 0 mode "+flag+" OS " in probe,"No successful probe: "+result[-750:])
        if DARWIN:
            require("OS macOS arch "+ARCH in probe,"Godot and host architectures differ")
        print(probe,flush=True)
    if DARWIN:
        # The shell's application structure checks use an empty marker only.
        # The executable is a wrapper around upstream Godot, never Atlas.
        marker=app/"Contents/Frameworks/libatlas_viewer.dylib"
        marker.parent.mkdir()
        marker.touch()
        wrapper=app/"Contents/MacOS/XenoAtlas"
        wrapper.parent.mkdir()
        wrapper.write_text('''#!/bin/bash
set -eu
case " $* " in
  *" --script "*" --main-pack "*|*" --main-pack "*" --script "*) exec "$GODOT" "$@" ;;
  *" --main-pack "*) exec "$GODOT" --headless --quit-after 180 --audio-driver Dummy "$@" ;;
  *) exec "$GODOT" --path "$BOOTSTRAP" "$@" ;;
esac
''',encoding="utf8")
        wrapper.chmod(0o700)
        shell=["/bin/bash",src/"Preview.command"]
        invoke(["/bin/bash","-n",src/"Preview.command"],env,work)
        identified=invoke(shell+["--identify",app],env,work)
        require(sha(clean) in identified and str(work) not in identified and ARCH in identified,"Private paths or incorrect identification")
        require(not list(home.rglob("session.*")),"Identification started the application")
        print("PASS path-free pack identification")
        for switches,mode in [(["--check"],None),([],"dialogue,history"),(["--boxes-only"],"dialogue"),(["--history-only"],"history")]:
            out=invoke(shell+switches+[app],env,work)
            require("Dialogue check passed." in out,"Launcher preflight missing")
            if mode:
                require(" failures 0 mode "+mode+" OS macOS arch "+ARCH in out,"Wrong launcher mode: "+out[-800:])
            else:
                require("PREVIEW TESTS" not in out,"Check-only started the application")
            require(not list(home.rglob("session.*")),"Temporary pack left behind")
            print("PASS native launcher",mode or "--check")
    require(pack.read_bytes()==clean,"Input pack changed")
    return compiled


if __name__=="__main__":
    if os.getenv("GITHUB_ACTIONS"):
        require(DARWIN and ARCH in ("arm64","x86_64"),"Expected a Mac host")
    with tempfile.TemporaryDirectory(prefix="Dialogue Test ") as tmp:
        engine=Path(sys.argv[1]).resolve(strict=True)
        # Share just the synthetic compiled fixture to avoid a second cold editor start.
        base=Path(tmp).resolve()/"fixture.gdc"
        base.write_bytes(test(engine,Path(tmp).resolve()))
        subprocess.run([sys.executable, "-B", "-u", str(TESTS.parent/"universal/test_preview.py"),
                        str(engine),str(base)], check=True)
