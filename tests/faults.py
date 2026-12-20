"""Offline reproductions only. From a clean, reviewed PianoMax code root, as an ordinary Linux user:
python3 /path/to/audit_cases.py
Uses the project's temporary file fixtures. No ADB, real device or Android services.
"""
import hashlib, contextlib, importlib.util, json, os, subprocess, sys, time
from pathlib import Path
if sys.platform != 'linux' or os.getuid()==0 or any(Path(p).exists() for p in ('/system/bin/getprop','/data/adb','/sdcard','/storage/emulated')):
    sys.exit('Only run in disposable non-root desktop Linux with no Android mounts.')
base=Path.cwd()
spec=importlib.util.spec_from_file_location('runtime',base/'tests/runtime.py')
runtime=importlib.util.module_from_spec(spec)
spec.loader.exec_module(runtime)
if runtime.SH!='/bin/sh':
    sys.exit('Use default desktop /bin/sh')
@contextlib.contextmanager
def fixture():
    f=runtime.Runtime()
    f.setUp()
    try:
        assert str(f.root) in (f.mod/'lib/safety.sh').read_text()
        assert str(f.root)+'/data/adb/modules/.pianomax_off' in (f.mod/'lib/common.sh').read_text()
        f.thermal=f.root/'data/adb/.pianomax/thermal'
        f.off=f.root/'data/adb/modules/.pianomax_off'
        f.pending=f.mod/'.restore_pending'
        def fake(name,body):
            f.put('bin/'+name,'#!/bin/sh\n'+body).chmod(0o755)
        f.fake=fake
        f.call=lambda *a:f.run_sh(*a,ok=False)
        f.fake('pidof','exit 1')
        yield f
    finally:
        f.doCleanups()
def emit(id,**obs):
    print(json.dumps(dict(case=id,**obs),ensure_ascii=False),flush=True)
def apply_mock(f):
    f.put('module/.profile','狂暴')
    out=f.run_sh('tune.sh','on')
    f.wait_for('.state','nolimit|')
    return out
def read_state(f):
    return dict(x.split('=',1) for x in f.run_sh('status.sh','full').splitlines() if '=' in x)
def thermal_case(svc):
    with fixture() as f:
        apply_mock(f)
        f.fake('setprop','echo requested >> "$FIXTURE/requests"')
        if svc=='stopped':
            p=f.root/'bin/getprop'
            p.write_text(p.read_text().replace('echo running','echo stopped'))
        attempts=[]
        for _ in range(2):
            ans=f.call('tune.sh','off')
            attempts.append(dict(result=ans,backup=f.thermal.is_dir(),pending=f.pending.exists(),
                original=(f.root/f.table).read_text()=='user\n',service=read_state(f)['thermald']))
        emit('R1-'+svc,attempts=attempts,requests=len((f.root/'requests').read_text().splitlines()))
def cases():
    with fixture() as f:
        f.run_sh(None,'pm_state_rebuild')
        emit('R0-default',profile=(f.mod/'.profile').read_text().strip(),nolimit=(f.mod/'.nolimit').exists())
    for svc in ['stopped','running']:thermal_case(svc)
    with fixture() as f:
        apply_mock(f)
        # A missing manifest entry must never end in a positive acknowledgement.
        (f.thermal/'thermal-cgame.conf.absent').unlink()
        out=f.call('tune.sh','off')
        left=(f.root/f.table).with_name('thermal-cgame.conf')
        emit('R2-incomplete',reply=out,backup=f.thermal.is_dir(),pending=f.pending.exists(),
            extra_still_deployed=left.is_file() and left.read_bytes()==(f.mod/'thermal/overdrive/thermal-normal.conf').read_bytes())
    with fixture() as f:
        # A prior generation stored just one original scene.
        original=f.put('data/adb/.pianomax/thermal/original','prior')
        f.put('data/adb/.pianomax/thermal/checksum',hashlib.sha256(original.read_bytes()).hexdigest()+'  original')
        prior=f.put('data/vendor/thermal/config/thermal-cgame.conf','custom')

        f.put('module/.profile','狂暴')
        attempt=f.call('tune.sh','on')
        if attempt.startswith(('ok:', 'warn:')): f.wait_for('.state','nolimit|')
        out=f.call('tune.sh','off')
        scene_dir=(f.root/f.table).parent
        emit('R3-legacy',start=attempt,reply=out,main=(f.root/f.table).read_bytes().strip()==b'prior',custom_retained=prior.exists() and prior.read_bytes().strip()==b'custom',
             other_scenes=len([x for x in scene_dir.glob('thermal-*.conf') if x.name!='thermal-normal.conf']))
    with fixture() as f:
        # An independent update to a pre-existing file during module operation.
        apply_mock(f)
        p=f.root/f.table
        f.put('thirdparty','new external value').replace(p)
        out=f.call('tune.sh','off')
        emit('R3-external',reply=out,external_retained=p.read_text().strip()=='new external value',original=p.read_text().strip()=='user')
    with fixture() as f:
        f.fake('pm','exit 1')
        p=f.put('data/adb/.pianomax/joyose_disabled','1')
        out=f.call('tune.sh','off')
        emit('R4-service',reply=out,still_marked=p.exists(),claimed_enabled='re-enabled' in f.log(),pending=f.pending.exists())
    with fixture() as f:
        f.run_sh(None,'pm_state_rebuild balanced')
        f.pending.touch()
        (f.mod/'.tripped').write_text('sensors\n')
        out=f.call('webroot/control.sh','set','nolimit','1')
        emit('R5-interlock',reply=out,pending=f.pending.exists(),trip=(f.mod/'.tripped').exists(),
             new_table=(f.mod/'.thermal_mode').exists(),started=(f.mod/'.guard_lock/pid').exists())
        f.call('tune.sh','off')
    with fixture() as f:
        f.put('sys/class/thermal/thermal_zone23/temp',0)
        f.put('sys/class/thermal/thermal_zone1/temp',125000)
        f.put('module/.profile','狂暴')
        out=f.call('tune.sh','on')
        if out.startswith(('ok:', 'warn:')): f.wait_for('.state','nolimit|')
        else: f.wait_for('.state','tripped')
        s=read_state(f)
        emit('R6-invalid',reply=out,state=s['hold'],reported_valid=(f.mod/'.state').read_text().split('|')[3],
             sensors=s['sensors_valid'],max_temp=s['t_hot'],profile=s['profile'])
    with fixture() as f:
        dt=f.put('sys/devices/virtual/thermal/thermal_message/dynamic_tj',95000)
        apply_mock(f)
        out=f.call('webroot/control.sh','set','zones','off')
        s=read_state(f)
        emit('R7-switch',reply=out,zones=s['zones'],nolimit=s['nolimit'],table=s['table'],
             policy_restored=dt.read_text().strip()=='95000',min0=s['min0'],original_min0=556800)
    with fixture() as f:
        a=f.put(f.cpu+'0/scaling_max_freq',1555200)
        f.run_sh(None,'pm_remember "$CFG/policy0/scaling_max_freq"')
        a.write_text('1200000\n')
        a.chmod(0o444)
        out=f.call('tune.sh','off')
        snap=f.root/'dev/.pianomax-values'/str(a).lstrip('/')
        emit('R8-cap',reply=out,original=1555200,after=int(a.read_text()),snapshot=snap.exists(),pending=f.pending.exists())
    with fixture() as f:
        apply_mock(f)
        out=f.call('webroot/control.sh','set','cpu_max0','2400000')
        s=read_state(f)
        emit('R9-range',reply=out,min0=s['min0'],max0=s['max0'],min_target=s['p_cpu_min0'])
    with fixture() as f:
        n=f.put('sys/module/example/optional_node',7)
        n.chmod(0o444)
        f.run_sh(None,'pm_wr_opt "$FIXTURE/sys/module/example/optional_node" 0')
        snap=f.root/'dev/.pianomax-values'/str(n).lstrip('/')
        emit('R9-denied',retained=snap.exists(),unchanged=n.read_text().strip()=='7')
    with fixture() as f:
        apply_mock(f)
        p=f.root/'bin/getprop'
        p.write_text(p.read_text().replace('echo running','echo stopped'))
        f.fake('setprop','exit 0')
        holder=subprocess.Popen(['/bin/sleep','1.2'])
        try:
            assert not (f.mod/'.writer').is_symlink()
            (f.mod/'.writer').symlink_to(str(holder.pid))
            proc=subprocess.Popen(['/bin/sh',str(f.mod/'tune.sh'),'off'],cwd=f.mod,env=f.env,
                stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
            time.sleep(1.8)
            if Path('/proc/%d/stat'%holder.pid).exists():z=Path('/proc/%d/stat'%holder.pid).read_text().split()[2]
            else:z='gone'
            resp=proc.communicate(timeout=25)[0].strip()
            emit('R10-zombie',owner_state=z,reply=resp,flag=f.off.exists(),pending=f.pending.exists(),
                 backup=f.thermal.exists(),status=read_state(f)['state'],active_table=(f.mod/'.thermal_mode').exists())
        finally:
            holder.wait(timeout=3)
    with fixture() as f:
        # Contrast an ordinary lock whose owner is reaped as soon as it exits.
        holder=subprocess.Popen(['/bin/sleep','1.2'])
        (f.mod/'.writer').symlink_to(str(holder.pid))
        proc=subprocess.Popen(['/bin/sh',str(f.mod/'tune.sh'),'off'],cwd=f.mod,env=f.env,
            stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True)
        holder.wait(timeout=3)
        resp=proc.communicate(timeout=20)[0].strip()
        emit('R11-reaped',reply=resp,flag=f.off.exists())
    if 'pm_export_log_txt' in (base/'module/lib/export.sh').read_text():
        with fixture() as f:
            p=f.mod/'lib/export.sh'
            # Emulate a public download directory in the temporary fixture only.
            p.write_text(p.read_text().replace('/sdcard/',str(f.root)+'/fakeSD/'))
            name='fakeSD/Download/PianoMax-log-personal-copy.txt'
            other=f.put(name,'manual copy')
            os.utime(other,(50000,50000))
            for i in range(10): f.put('fakeSD/Download/PianoMax-log-202510%02d.txt'%i,'synthetic')
            f.fake('am','exit 0')
            out=f.call('webroot/control.sh','export_log')
            emit('R12-retention',exported=out.startswith('ok:'),personal_copy_retained=other.exists(),private='/module/exports/' in out)
        with fixture() as f:
            apply_mock(f)
            (f.root/'data/vendor/thermal/decrypt.txt').unlink(missing_ok=True)
            f.fake('pidof','cat "$FIXTURE/pid"')
            f.put('pid','100')
            f.fake('setprop','echo 101 > "$FIXTURE/pid"')
            out=f.run_sh(None,'. ./lib/thermal.sh; pm_table_reload swap && echo observed')
            diag=f.call('piano_diag.sh')
            emit('R13-diagnostic',reload=out,via_pid='via=pid' in f.log(),diagnosed_never='daemon never reloaded' in diag)
if __name__=='__main__': cases()
