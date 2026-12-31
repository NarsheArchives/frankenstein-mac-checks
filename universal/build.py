"""Assemble a script-only app from reviewed scripts and local build profiles."""
from pathlib import Path
import hashlib, plistlib, re, zipfile

HERE = Path(__file__).resolve().parent
BASE = HERE.parent / "preview"
NAME = "Frankenstein Mac Preview"
APP = NAME + ".app/Contents/"
SUPPORT = APP + "Resources/Support/"
ENTRY = APP + "MacOS/Frankenstein"
HOOK = "c85503de5d2ac41dc7e88258d8c510f95dca70ff5f094fd1d59a51a7c0bf2e0f"
CHECK = "d4176e690041b85d0a27de67427bb54c9067a990b200d3bd13ef174e939a8c8c"

def sha(data):
    return hashlib.sha256(data).hexdigest()

def manifest(blobs):
    return "".join(f"{sha(data)}  {k}\n" for k, data in sorted(blobs.items())).encode()

def profile(arch, data, expected="inspect"):
    return f"{arch} {sha(sha(data).encode())} {expected}\n"

def package(dest, profiles):
    seen = set()
    for line in profiles.splitlines():
        if not re.fullmatch(r"(arm64|x86_64) [0-9a-f]{64} (inspect|[0-9a-f]{64})", line):
            raise ValueError("Bad build profile")
        key = tuple(line.split()[:2])
        if key in seen:
            raise ValueError("Ambiguous profile")
        seen.add(key)
    if not seen or not profiles.endswith("\n"):
        raise ValueError("Missing profiles")
    cfg = {"CFBundleIdentifier":"com.narshearchives.frankenstein.macpreview.dual",
           "CFBundleDisplayName":NAME, "CFBundleName":NAME, "CFBundleVersion":"7",
           "CFBundleShortVersionString":"3.0.1","CFBundlePackageType":"APPL",
           "CFBundleExecutable":"Frankenstein", "NSHighResolutionCapable":True,
           "LSMinimumSystemVersion":"10.15",
           "LSMinimumSystemVersionByArchitecture":{"x86_64":"10.15","arm64":"11.0"}}
    support = {"dialogue.gd":(HERE/"dialogue.gd").read_bytes(),
               "check.gd":(BASE/"check.gd").read_bytes(),
               "make.gd":(HERE/"make.gd").read_bytes(),
               "builds.txt":profiles.encode("ascii")}
    if sha(support["dialogue.gd"]) != HOOK or sha(support["check.gd"]) != CHECK:
        raise ValueError("Dialogue core differs from Mac 3.0")
    files = {SUPPORT+k:v for k,v in support.items()}
    files[SUPPORT+"SHA256SUMS.txt"] = manifest(support)
    files[APP+"Info.plist"] = plistlib.dumps(cfg)
    files[ENTRY] = (HERE/"launcher.sh").read_bytes()
    files["Alternate launcher.command"] = (
        '#!/bin/bash\nset -eu\nhere="$(cd "$(dirname "$0")" && pwd -P)"\n'
        'exec /bin/bash "$here/'+ENTRY+'" "$@"\n').encode()
    files["START HERE.txt"] = (HERE/"guide.txt").read_bytes()
    files["SHA256SUMS.txt"] = manifest(files)
    with zipfile.ZipFile(dest, "w") as archive:
        for key,data in sorted(files.items()):
            data.decode("utf-8")
            if any(s in data.lower() for s in (b"\r",b"\0",b"c:\\users",b"c:/users",b"@gmail.",b"private key")):
                raise ValueError("Unexpected content "+key)
            info = zipfile.ZipInfo(NAME+"/"+key)
            info.create_system = 3
            info.external_attr = (0o100755 if key == ENTRY or key.endswith(".command") else 0o100644) << 16
            archive.writestr(info,data,compress_type=zipfile.ZIP_DEFLATED,compresslevel=9)
    with zipfile.ZipFile(dest) as archive:
        assert not archive.testzip() and len(archive.namelist()) == len(files)
        for name,data in files.items():
            assert archive.read(NAME+"/"+name) == data
        assert archive.getinfo(NAME+"/"+ENTRY).external_attr >> 16 == 0o100755
    return sha(dest.read_bytes())
