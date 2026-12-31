"""Native regression checks for development builds. Only synthetic files are used."""
import os,re
import build as b

def run(call,work,arch,clean,wanted,app,stub):
    pkg=work/'Developer.zip'
    # Neither fixture is pre-authorized for the initial developer checks.
    synthetic=b.profile(arch,b'reference-only',b.sha(b'other-output'))
    b.package(pkg,synthetic,developer=True)
    call(['/usr/bin/ditto','-x','-k',pkg,work])
    here=work/b.DEV_NAME
    bundle=here/(b.DEV_NAME+'.app')/'Contents'
    entry=bundle/'MacOS/Frankenstein'
    alt=here/'Alternate launcher.command'
    resources=bundle/'Resources/Support'
    for script in (entry,alt):
        assert os.access(script,os.X_OK)
        call(['/bin/bash','-n',script])
    bodies=re.findall(r"<<'APPLE'[^\n]*\n(.*?)\nAPPLE\n",entry.read_text(encoding='utf8'),re.S)
    assert len(bodies)==4
    for i,s in enumerate(bodies):
        src=work/f'dev{i}.applescript'
        src.write_bytes(s.encode())
        call(['/usr/bin/osacompile','-o',src.with_suffix('.scpt'),src])
    print('PASS developer packaging, Bash syntax and four AppleScript dialogs',flush=True)
    root=work/'ci-home/Library/Application Support/Frankenstein Developer'/arch
    exe=app/'Contents/MacOS/XenoAtlas'
    lib=app/'Contents/Frameworks/libatlas_viewer.dylib'
    pck=app/'Contents/Resources/XenoAtlas.pck'
    def launch(mode,code=0):
        text=call([alt if mode=='--check' else entry,mode,app],code)
        assert not list(root.rglob('session.*')) and not list(root.rglob('recipe.txt'))
        return text
    def registrations():
        return sorted(root.glob('*/registration.txt'))
    assert 'New build' in launch('--identify') and not root.exists()
    for mode in ('--both','--check'):
        assert 'Unregistered build' in launch(mode,1) and not root.exists()
    assert 'Setup passed' in launch('--register')
    record,=registrations()
    assert record.read_text().splitlines()==[b.sha(wanted),record.parent.name]
    saved=record.read_bytes()
    assert 'Registered' in launch('--identify') and 'Setup passed' in launch('--check')
    assert 'PREVIEW TESTS 27 failures 0 mode dialogue,history OS macOS arch '+arch in launch('--both')
    print('PASS developer native register, checked output pin, relaunch, play and cleanup',arch,flush=True)
    for binary in (lib,exe):
        original=binary.read_bytes()
        try:
            binary.write_bytes(original+b'changed')
            assert 'Unregistered build' in launch('--both',1)
        finally:
            binary.write_bytes(original)
    pck.write_bytes(clean+b'new version')
    assert 'Unregistered build' in launch('--check',1)
    pck.write_bytes(clean[:20]+b'\x01'+clean[21:])
    assert 'Unsupported Atlas pack' in launch('--register',1)
    pck.write_bytes(clean[:100]+b'\xff\xff\xff\xff'+clean[104:])
    assert 'Assembly failed' in launch('--register',1)
    pck.write_bytes(clean)
    assert registrations()==[record] and record.read_bytes()==saved
    print('PASS changed pack, player and viewer require registration. Unsupported and malformed packs refused',flush=True)
    # Reuse exactly the same pack under two Universal components.
    for dest,extra in [(exe,[]),(lib,['-dynamiclib'])]:
        call(['/usr/bin/clang','-arch','arm64','-arch','x86_64',*extra,'-o',dest,stub])
    assert 'Unregistered build' in launch('--check',1)
    assert 'Setup passed' in launch('--register')
    assert len(registrations())==2
    current,=[f for f in registrations() if f!=record]
    assert current.read_text().splitlines()[0]==b.sha(wanted)
    assert 'PREVIEW TESTS 27 failures 0 mode history OS macOS arch '+arch in launch('--history-only')
    card=current.parent/'data/cards/slot1.mcd'
    card.parent.mkdir(exist_ok=True)
    card.write_bytes(b'dummy-only')
    assert 'Verified developer save backup' in launch('--backup')
    assert next(current.parent.glob('Backups/*/slot1.mcd')).read_bytes()==card.read_bytes()
    current.write_bytes(saved)
    assert 'Mismatched registration' in launch('--check',1)
    assert 'Registration forgotten' in launch('--forget')
    assert 'Unregistered build' in launch('--both',1)
    assert card.read_bytes()==b'dummy-only' and record.read_bytes()==saved
    assert pck.read_bytes()==clean and registrations()==[record]
    print('PASS Universal native slice, independent registrations, backup, mismatched record and forget without save loss',arch,flush=True)
    (resources/'builds.txt').write_bytes(b'edited')
    assert 'Preview files changed' in launch('--register',1)
    print('PASS developer manifest checks remain active',flush=True)
