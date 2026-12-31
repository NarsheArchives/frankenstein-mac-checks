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
    assert len(bodies)==5
    for i,s in enumerate(bodies):
        src=work/f'dev{i}.applescript'
        src.write_bytes(s.encode())
        call(['/usr/bin/osacompile','-o',src.with_suffix('.scpt'),src])
    print('PASS developer packaging, Bash syntax and five AppleScript dialogs',flush=True)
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
    assets,packs=pck.parent/'assets',pck.parent/'packs'
    def report(mode='--diagnose',code=1):
        text=launch(mode,code)
        assert 'PREVIEW TESTS' not in text and not root.exists()
        assert str(work) not in text and app.name not in text and not re.search('[0-9a-f]{64}',text)
        return text
    assert 'All five path checks passed' in report(code=0)
    assets.rmdir()
    packs.rmdir()
    missing=report('--register')
    assert missing.count('OK  |  Contents/')==3
    for folder in ('assets','packs'):
        assert 'Missing folder  |  Contents/Resources/'+folder in missing
    assets.touch()
    packs.symlink_to('absent')
    wrong=report()
    assert 'Expected a folder  |  Contents/Resources/assets' in wrong
    assert 'Broken link  |  Contents/Resources/packs' in wrong
    for f in (assets,packs):
        f.unlink()
        f.mkdir()
    for f in (exe,lib,pck):
        held=f.rename(f.with_suffix('.held'))
        assert 'Missing file  |  '+str(f.relative_to(app)) in report()
        held.rename(f)
    mode=exe.stat().st_mode
    exe.chmod(0o644)
    pck.write_bytes(b'')
    held=lib.rename(lib.with_suffix('.held'))
    lib.write_bytes(b'plain text')
    errors=report('--both')
    assert 'Not executable  |  Contents/MacOS/XenoAtlas' in errors
    assert 'Not a Mac binary  |  Contents/Frameworks/libatlas_viewer.dylib' in errors
    assert 'Empty file  |  Contents/Resources/XenoAtlas.pck' in errors
    exe.chmod(mode)
    pck.write_bytes(clean)
    held.replace(lib)
    for name in ('base_00','base_02','base_text','personal'):
        (packs/(name+'.atlaspack')).write_bytes(b'' if name=='base_text' else b'fixture')
    advice=report(code=0)
    assert '4 .atlaspack files, 1 empty' in advice and 'personal' not in advice
    assert 'Missing  |  packs/base_01.atlaspack' in advice and 'Empty  |  packs/base_text.atlaspack' in advice
    for f in packs.glob('*.atlaspack'): f.unlink()
    print('PASS private-path-free file reports, bare export, missing components, permissions, broken links and pack inventory',arch,flush=True)
    stock_name=lib.name
    release_name='libatlas_viewer_release.dylib'
    decoy=lib.rename(lib.with_name('libatlas_viewer_private.dylib'))
    absent=report('--register')
    assert 'Missing file  |  Contents/Frameworks/'+stock_name in absent and decoy.name not in absent
    lib=decoy.rename(lib)
    for name in (release_name,'libatlas_viewer.release.dylib','libatlas_viewer_debug.dylib',
                 'libatlas_viewer.macos.template_release.'+arch+'.dylib'):
        lib=lib.rename(lib.with_name(name))
        assert 'OK  |  Contents/Frameworks/'+name in report(code=0)
    second=lib.with_name(stock_name)
    second.write_bytes(lib.read_bytes())
    assert 'Multiple viewer libraries' in report('--register')
    second.unlink()
    lib=lib.rename(lib.with_name(release_name))
    saved_lib=lib.rename(lib.with_suffix('.held'))
    lib.touch()
    assert 'Empty file  |  Contents/Frameworks/'+release_name in report()
    lib.unlink()
    other='arm64' if arch=='x86_64' else 'x86_64'
    call(['/usr/bin/clang','-arch',other,'-dynamiclib','-o',lib,stub])
    assert 'No '+arch+' support  |  Contents/Frameworks/'+release_name in report('--register')
    saved_lib.replace(lib)
    print('PASS plain and tagged viewer detection, unknown name, duplicate, empty and opposite CPU rejection',arch,flush=True)
    assert 'New build' in launch('--identify') and not root.exists()
    for mode in ('--both','--check'):
        assert 'Unregistered build' in launch(mode,1) and not root.exists()
    assert 'Setup passed' in launch('--register')
    record,=registrations()
    assert record.read_text().splitlines()==[b.sha(wanted),record.parent.name]
    saved=record.read_bytes()
    assert 'Registered' in launch('--identify') and 'Setup passed' in launch('--check')
    assert 'PREVIEW TESTS 27 failures 0 mode dialogue,history OS macOS arch '+arch in launch('--both')
    assert 'Contents/Frameworks/'+release_name in launch('--identify')
    lib=lib.rename(lib.with_name(stock_name))
    assert 'Registered' in launch('--identify') and registrations()==[record]
    lib=lib.rename(lib.with_name(release_name))
    print('PASS release viewer register, checked output pin, relaunch, play, cleanup and identical plain viewer reuse',arch,flush=True)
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
    # The Universal player must actually load the dotted release library
    # from its own Frameworks directory before starting headless Godot.
    lib.unlink()
    lib=lib.with_name('libatlas_viewer.release.dylib')
    viewer_source=work/'synthetic_viewer.c'
    viewer_source.write_text('''
const char *synthetic_viewer_cpu(void) {
#if defined(__arm64__) || defined(__aarch64__)
    return "arm64";
#elif defined(__x86_64__)
    return "x86_64";
#else
#error Unexpected architecture
#endif
}
''',encoding='utf8')
    cc=['/usr/bin/clang','-O2','-arch','arm64','-arch','x86_64']
    install_name='@executable_path/../Frameworks/'+lib.name
    call(cc+['-dynamiclib','-Wl,-install_name,'+install_name,'-o',lib,viewer_source])
    call(cc+['-DTEST_RELEASE_VIEWER','-o',exe,stub,lib])
    for dest in (exe,lib):
        assert set(call(['/usr/bin/lipo','-archs',dest]).split())=={'arm64','x86_64'}
    assert install_name in call(['/usr/bin/otool','-L',exe])
    assert not (lib.parent/stock_name).exists()
    assert 'OK  |  Contents/Frameworks/'+lib.name in launch('--diagnose')
    marker='SYNTHETIC RELEASE VIEWER '+arch
    assert 'Unregistered build' in launch('--check',1)
    registered=launch('--register')
    assert 'Setup passed' in registered and registered.count(marker)==2,registered[-600:]
    assert len(registrations())==2
    current,=[f for f in registrations() if f!=record]
    assert current.read_text().splitlines()[0]==b.sha(wanted)
    for flag,mode in [('--both','dialogue,history'),('--history-only','history')]:
        played=launch(flag)
        assert played.count(marker)==3 and 'PREVIEW TESTS 27 failures 0 mode '+mode+' OS macOS arch '+arch in played,played[-600:]
    print('PASS Universal player loaded libatlas_viewer.release.dylib in assembly, check and play',arch,flush=True)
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
