"""KernelSU module integration tests with isolated node trees and no Android services."""
from pathlib import Path
import os, shutil, subprocess, tempfile, time, unittest, re

ROOT = Path(__file__).resolve().parents[1]
SH = os.environ.get('TEST_SH', '/bin/sh')

class Runtime(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root=Path(tmp.name)
        self.mod=self.root/'module'
        shutil.copytree(ROOT/'module',self.mod,ignore=shutil.ignore_patterns('.*','*.log','pm-fast'))
        for path in self.mod.rglob('*.sh'):
            s=path.read_text()
            s=re.sub(r'(?<![\w}])/(sys/|dev/\.pianomax|dev/cpuctl/|dev/cpuset/|proc/sys/|data/|odm/)',lambda m: self.root.as_posix()+'/'+m.group(1),s)
            s=s.replace('echo $$ > '+self.root.as_posix()+'/sys/fs/cgroup/cgroup.procs','true')
            # A standalone BusyBox shell may prefer its own chown over PATH.
            s=s.replace('chown root:system', '"$FIXTURE/bin/chown" root:system')
            path.write_text(s)
        bin=self.root/'bin'
        bin.mkdir()
        self.env=dict(PATH=str(bin)+':/usr/bin:/bin',FIXTURE=str(self.root))
        (bin/'sh').symlink_to(shutil.which(SH))
        for exe,body in {
           'getprop': 'case "$1" in ro.product.device) echo piano;; ro.build.version.incremental) echo OS3.0.309.0.WPYCNXM;; init.svc.mi_thermald) echo running;; esac',
           'setprop': 'echo updated >> "$FIXTURE/data/vendor/thermal/decrypt.txt"',
           'settings': 'case "$1" in get) cat "$FIXTURE/$3" 2>/dev/null || echo null;; put) echo "$4" > "$FIXTURE/$3";; delete) rm -f "$FIXTURE/$3";; esac',
           'chown':'exit 0','start':'exit 0','stop':'exit 0','chattr':'exit 0',
           'restorecon':'exit 0','cmd':'exit 0','dumpsys':'echo IsStatusOverride:false'
        }.items():
            f=bin/exe
            f.write_text('#!/bin/sh\n'+body+'\n')
            f.chmod(0o755)
        self.put('data/adb/modules/test','')
        for i,kind in [(1,'cpu0'),(8,'cpu1'),(23,'gpu'),(32,'ddr'),(57,'quiet_therm'),(33,'unknown'),(35,'battery')]:
            for key,value in [('temp',42000),('type',kind),('mode','enabled')]:
                self.put('sys/class/thermal/thermal_zone%d/%s'%(i,key),value)
        self.cpu='sys/devices/system/cpu/cpufreq/policy'
        for i,m,mn in [(0,3532800,556800),(6,4320000,1017600)]:
            for key,val in [('scaling_max_freq',m),('scaling_min_freq',mn),('scaling_cur_freq',123456),('cpuinfo_max_freq',m),('scaling_governor','walt'),('scaling_available_frequencies','556800 748800 1017600 1152000 1200000 1401600 1555200 1785600 1958400 2246400 2400000 2841600 2918400 3072000 3321600 3513600 3532800 3801600 3993600 4089600 4320000')]:
                self.put(self.cpu+str(i)+'/'+key,val)
        for key,val in [('max_pwrlevel',0),('min_pwrlevel',12),('thermal_pwrlevel',0),('max_gpuclk',1100000000),('clock_mhz',1100)]:
            self.put('sys/class/kgsl/kgsl-3d0/'+key,val)
        self.put('sys/class/thermal/cooling_device37/type','gpu')
        self.put('sys/class/thermal/cooling_device37/cur_state',0)
        self.table='data/vendor/thermal/config/thermal-normal.conf'
        self.put(self.table,'user')
        self.put('data/vendor/thermal/decrypt.txt','old')
        self.addCleanup(self.stop)

    def stop(self):
        if (self.mod/'.guard_lock/pid').exists():
            self.run_sh('tune.sh','off',ok=False)

    def put(self,name,text):
        p=self.root/name
        p.parent.mkdir(exist_ok=True,parents=True)
        p.write_text(str(text)+'\n')
        return p

    def run_sh(self,name,*args,ok=True):
        cmd=[SH,str(self.mod/name),*args] if name else [SH,'-c', 'PM_DIR=$PWD; . ./lib/common.sh\n'+args[0]]
        r=subprocess.run(cmd,cwd=self.mod,env=self.env,capture_output=True,timeout=25,text=True)
        if ok:
            self.assertEqual(r.returncode,0,(r.stdout,r.stderr,self.log()))
        return r.stdout.strip()

    def log(self):
        f=self.mod/'pianomax.log'
        return f.read_text() if f.exists() else ''

    def wait_for(self,file,prefix):
        for _ in range(65):
            p=self.mod/file
            if p.exists() and p.read_text().startswith(prefix): return
            time.sleep(.1)
        self.fail((file,self.log()))

    def install(self, ok=True):
        return self.run_sh(None, """
        MODPATH=$PWD
        ui_print() { :; }
        abort() { echo "$*"; exit 1; }
        . ./customize.sh
        """, ok=ok)

    def test_fresh_balanced_and_explicit_overdrive(self):
        self.install()
        self.assertIn('profile=均衡', self.run_sh('status.sh', 'full'))
        self.assertIn('p_target=2918400 3801600', self.run_sh('status.sh', 'full'))
        gpu = self.put('sys/class/kgsl/kgsl-3d0/thermal_pwrlevel', 4)
        self.run_sh('post-fs-data.sh')
        self.assertEqual(gpu.read_text().strip(), '4')
        self.run_sh('tune.sh','apply')
        self.wait_for('.state', 'on|')
        self.assertEqual((self.mod/'.zones').read_text().strip(), 'kernel')
        self.assertEqual((self.mod/'.target').read_text().strip(), '2918400 3801600')
        self.assertEqual((self.root/self.table).read_text(), 'user\n')
        self.assertIn('nolimit=0',self.run_sh('status.sh','full'))
        self.run_sh('profile.sh', 'overdrive')
        self.wait_for('.state','nolimit|')
        self.assertEqual((self.mod/'.target').read_text().strip(), '3532800 4320000')
        self.assertEqual((self.mod/'.cooler_lock').read_text().strip(), '1')
        self.assertEqual((self.mod/'.min_target').read_text().strip(), '3532800 4320000')
        self.assertEqual((self.mod/'.bus').read_text().strip(), '4761000 1211000')
        self.assertEqual((self.mod/'.gpu_minp').read_text().strip(),'0')
        self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        self.run_sh('tune.sh','on')
        self.wait_for('.state','nolimit|')

    def upgrade_policy(self, name, zone, expected, *, off=False, marker=None, rom=None):
        old='data/adb/modules/pianomax/'
        self.put(old+'module.prop','id=pianomax')
        self.put(old+'.profile',name)
        if zone is not None: self.put(old+'.zones',zone)
        if marker: self.put(old+marker,'')
        if rom: self.put(old+'.last_rom',rom)
        if off: self.put('data/adb/modules/.pianomax_off','')
        self.put(old+'bin/pm-fast','#!/bin/sh\nexit 0').chmod(0o755)
        self.install()
        for step in ('staged','rebuilt','stable'):
            if step!='staged': self.run_sh(None,'pm_state_rebuild')
            self.assertEqual((self.mod/'.zones').read_text().strip(),expected,step)
        if expected=='kernel':
            for f in ('.cooler_lock','.nolimit','.min_target','.joyose','.cpuidle'):
                self.assertFalse((self.mod/f).exists(),f)
        if off:self.assertTrue((self.root/'data/adb/modules/.pianomax_off').exists())


    def test_guard_cap_failure_stops_before_policy6(self):
        # Both limits drifted. A failed write on policy0 must not be followed by
        # any policy6 writes, including lowering its minimum, even on a long boot.
        self.put(self.cpu+'6/scaling_min_freq',3513600)
        out=self.run_sh(None, """
        pm_write_cap() { echo "cap=$1"; return 1; }
        pm_wr_opt() { echo "min=$1"; }
        pm_guard_kernel_caps 2918400 2400000 3513600 2841600 || echo trip
        """)
        self.assertEqual(out.splitlines(),['cap='+str(self.root/self.cpu)+'0/scaling_max_freq','trip'])
        self.assertIn('cap_failed policy=0 before=2918400 target=2400000',self.log())

    def test_guard_cap_second_failure_and_no_boost(self):
        out=self.run_sh(None, """
        pm_write_cap() { echo "$2"; case "$1" in */policy0/*) return 0;; *) return 1;; esac; }
        pm_guard_kernel_caps 2918400 2400000 3513600 2841600 || echo trip
        pm_guard_kernel_caps 2000000 2400000 1800000 2841600 || echo trip
        """)
        self.assertEqual(out.splitlines(),['2400000','2841600','trip'])
        self.assertIn('cap_failed policy=6 before=3513600 target=2841600',self.log())

    def test_guard_cap_retry_restore_after_conflict(self):
        # Inject write rejection only in the copied module. The normal guard,
        # restore, snapshots and explicit off path all run in the fixture.
        lib=self.mod/'lib/common.sh'
        src=lib.read_text()
        self.assertEqual(src.count('pm_write_node() {'),1)
        lib.write_text(src.replace('pm_write_node() {', """pm_write_node() {
    if [ -e "$FIXTURE/block" ]; then
        case "$1" in
            "$CFG"/policy[06]/scaling_max_freq|"$GPU"/min_pwrlevel) return 1 ;;
        esac
    fi"""))
        self.run_sh('profile.sh','balanced')
        self.wait_for('.state','on|')
        gpu='sys/class/kgsl/kgsl-3d0/min_pwrlevel'
        self.run_sh(None,'pm_remember "$GPU/min_pwrlevel"')
        gate=self.put('block',1)
        self.put(gpu,13)
        self.put(self.cpu+'0/scaling_max_freq',3321600)
        self.put(self.cpu+'6/scaling_max_freq',4089600)
        self.wait_for('.state','tripped cap_failed|')
        self.assertEqual(self.log().count('trip reason=cap_failed'),1,self.log())
        self.assertEqual(self.log().count('restore_start '),1,self.log())
        self.assertEqual(self.run_sh('tune.sh','off',ok=False),'err:restore_failed')
        self.assertTrue((self.mod/'.restore_pending').exists())
        nodes=[self.cpu+'0/scaling_max_freq',self.cpu+'6/scaling_max_freq',gpu]
        saved=[self.root/('dev/.pianomax-values'+str(self.root/n)) for n in nodes]
        self.assertEqual([p.read_text().strip() for p in saved],['3532800','4320000','12'])
        gate.unlink()
        self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        self.assertEqual([(self.root/n).read_text().strip() for n in nodes],['3532800','4320000','12'])
        self.assertFalse(any(p.exists() for p in saved))
        self.assertFalse((self.mod/'.restore_pending').exists())

    def test_upgrade_policy_save_kernel(self):
        self.upgrade_policy('省电','kernel','kernel')
        self.assertEqual((self.mod/'.profile').read_text().strip(),'省电')

    def test_upgrade_policy_balanced_kernel(self):
        self.upgrade_policy('均衡','kernel','kernel')
        self.assertEqual((self.mod/'.profile').read_text().strip(),'均衡')

    def test_upgrade_policy_balanced_module(self):
        self.upgrade_policy('均衡','module','module')
        self.assertEqual((self.mod/'.profile').read_text().strip(),'均衡')
        self.run_sh('tune.sh','apply')
        self.assertEqual((self.mod/'.zones').read_text().strip(),'module')
        self.assertEqual((self.root/self.table).read_bytes()!=b'user\n', True)

    def test_upgrade_policy_perf_kernel(self):
        self.upgrade_policy('性能','kernel','kernel')
        self.assertEqual((self.mod/'.profile').read_text().strip(),'性能')
        self.run_sh('tune.sh','apply')
        self.assertEqual((self.mod/'.zones').read_text().strip(),'kernel')
        self.assertEqual((self.root/self.table).read_bytes()!=b'user\n', False)

    def test_upgrade_policy_perf_module(self):
        self.upgrade_policy('性能','module','module')
        self.assertEqual((self.mod/'.profile').read_text().strip(),'性能')

    def test_upgrade_policy_extreme_kernel(self):
        self.upgrade_policy('极限','kernel','kernel')
        self.assertEqual((self.mod/'.profile').read_text().strip(),'极限')
        self.run_sh('tune.sh','apply')
        self.assertEqual((self.mod/'.zones').read_text().strip(),'kernel')
        self.assertEqual((self.root/self.table).read_bytes()!=b'user\n', False)

    def test_upgrade_policy_extreme_module(self):
        self.upgrade_policy('极限','module','module')
        self.assertEqual((self.mod/'.profile').read_text().strip(),'极限')

    def test_upgrade_policy_od_kernel(self):
        self.upgrade_policy('狂暴','kernel','kernel')
        self.assertEqual((self.mod/'.profile').read_text().strip(),'狂暴')

    def test_upgrade_policy_od_module(self):
        self.upgrade_policy('狂暴','module','module')
        self.assertEqual((self.mod/'.profile').read_text().strip(),'狂暴')

    def test_upgrade_policy_invalid(self):
        self.upgrade_policy('极限','module\nother','kernel')

    def test_upgrade_policy_powersave_rejects_module(self):
        self.upgrade_policy('省电','module','kernel')

    def test_upgrade_policy_interrupted(self):
        self.upgrade_policy('极限','module','kernel',marker='.config_pending')
        self.assertEqual((self.mod/'.profile').read_text().strip(),'均衡')

    def test_upgrade_policy_ota(self):
        self.upgrade_policy('性能','module','kernel',rom='previous')
        self.assertTrue((self.mod/'.ota_detected').exists())
        self.assertTrue((self.root/'data/adb/modules/.pianomax_off').exists())
        self.assertEqual((self.mod/'.profile').read_text().strip(),'均衡')

    def test_upgrade_policy_off(self):
        self.upgrade_policy('极限','kernel','kernel',off=True)

    def test_upgrade_policy_forced_reset(self):
        self.upgrade_policy('均衡','module','module')
        self.run_sh(None,'pm_state_rebuild balanced')
        self.assertEqual((self.mod/'.zones').read_text().strip(),'kernel')

    def test_upgrade_policy_missing(self):
        self.upgrade_policy('狂暴',None,'kernel')

    def test_optional_skip_breakdown(self):
        out=self.run_sh(None,'pm_wr_opt /missing_x 0; pm_pin_opt /missing_y 1; echo "$PM_SKIPS"; echo "$PM_SKIP_ROWS"')
        self.assertEqual(out.splitlines(),['2','1 absent /missing_x','1 absent /missing_y'])

    def test_watchdog_slow_resume_and_stalled_pid(self):
        self.put('module/.zones','kernel')
        cmd="""
        pm_guard_pid() { echo 123; }
        pm_writer_active() { return 1; }
        sleep() { n=$((n+1)); }
        pm_heartbeat_fresh() { [ "$n" -ge "$tick" ]; }
        run_case() { n=0; if pm_watchdog_needed; then echo restart-$n; else echo keep-$n; fi; }
        tick=0; run_case
        tick=4; run_case
        tick=7; run_case
        echo module > "$PM_ZONES"; run_case
        pm_guard_pid() { return 1; }
        run_case
        touch update; run_case
        rm -f update; touch .restore_pending; run_case
        """
        self.assertEqual(self.run_sh(None,cmd).splitlines(),['keep-0','keep-4','restart-5','restart-0','restart-0','keep-0','keep-0'])

    def test_staged_upgrade_overdrive(self):
        old='data/adb/modules/pianomax/'
        self.put(old+'module.prop','id=pianomax')
        self.put(old+'.profile','狂暴')
        self.put(old+'.zones','module')
        self.put('data/adb/modules/.pianomax_off','')
        for value in ('1','0'):
            self.put(old+'.nolimit', value)
            self.install()
            # customize.sh auto-restores clean upgrades and preserves explicit opt-out (.nolimit=0).
            # When previous .nolimit was 1, tune.sh on rebuilds default nolimit=1 for overdrive.
            self.assertFalse((self.mod/'.restore_pending').exists())
            self.assertEqual((self.mod/'.profile').read_text().strip(),'狂暴')
            if value == '0':
                self.assertEqual((self.mod/'.nolimit').read_text().strip(), '0')
            else:
                self.assertFalse((self.mod/'.nolimit').exists())
            self.run_sh('tune.sh','on')
            self.wait_for('.state','nolimit|' if value=='1' else 'on|')
            snap=self.run_sh('status.sh','full').splitlines()
            self.assertIn('profile=狂暴', snap)
            self.assertIn('nolimit='+value, snap)
            self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        self.run_sh('profile.sh','overdrive')
        self.assertEqual((self.mod/'.nolimit').read_text().strip(),'0')

    def test_upgrade_uses_bundled_msm_recovery(self):
        d='data/adb/modules/pianomax/'
        self.put(d+'module.prop','id=pianomax')
        self.put(d+'.profile','均衡')
        self.put(d+'.restore_pending','')
        self.put('dev/.pianomax-values/sys/kernel/msm_performance/parameters/cpu_min_freq','legacy')
        self.put(d+'restore.sh','touch "$FIXTURE/old_called"')
        self.put('module/bin/pm-fast','#!/bin/sh\n[ "$PM_DIR" = "$FIXTURE/data/adb/modules/pianomax" ] && [ "$1" = restore ] && touch "$FIXTURE/new_called"').chmod(0o755)
        self.install()
        self.assertTrue((self.root/'new_called').exists())
        self.assertFalse((self.root/'old_called').exists())
        self.put('module/bin/pm-fast','#!/bin/sh\nexit 1').chmod(0o755)
        self.assertIn('Auto-restore failed',self.install(ok=False))
        self.assertFalse((self.root/'old_called').exists())
        self.assertTrue((self.root/d/'.restore_pending').exists())

    def test_msm_snapshot_round_trip_and_stale_boost(self):
        zero=' '.join(f'{i}:0' for i in range(8))
        high=' '.join(f'{i}:{3532800 if i<6 else 4204800}' for i in range(8))
        limit=' '.join(f'{i}:2147483647' for i in range(8))
        low=' '.join(f'{i}:{556800 if i<6 else 1017600}' for i in range(8))
        for tree in ('kernel','module'):
            for key,saved,cur,want in [('min',high,zero,zero),('min',low,zero,low),
                                       ('min',zero,high,high),('max',high,limit,high),('max',limit,high,high)]:
                p=f'sys/{tree}/msm_performance/parameters/cpu_{key}_freq'
                live=self.put(p,cur+' ')
                snap=self.put('dev/.pianomax-values'+live.as_posix(),saved+' ')
                self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
                self.assertFalse(snap.exists())
                self.assertEqual(live.read_text(),want+(' ' if want==cur else '')+'\n')

    def test_migt_pair_restore_including_permissions(self):
        zero=' '.join(f'{i}:0' for i in range(8))
        old=' '.join(f'{i}:1209600' for i in range(8))
        for name in ('migt_freq','migt_ceiling_freq'):
            p='sys/module/migt/parameters/'+name
            live=self.put(p,zero+' ')
            live.chmod(0o444)
            snap=self.put('dev/.pianomax-values'+live.as_posix(),old+' ')
            mode=self.put('dev/.pianomax-values/modes'+live.as_posix(),'777')
            self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
            self.assertEqual(live.read_text(),old+'\n')
            self.assertEqual(live.stat().st_mode & 0o777,0o777)
            self.assertFalse(snap.exists() or mode.exists())

    def test_msm_malformed_snapshot_stays_pending(self):
        n='sys/kernel/msm_performance/parameters/cpu_min_freq'
        v=' '.join(f'{i}:0' for i in range(8))
        live=self.put(n,v+' ')
        for bad in (v[:-4],v.replace('7:0','1:0'),v+'x',v+'\n'+v):
            snap=self.put('dev/.pianomax-values'+live.as_posix(),bad)
            self.assertEqual(self.run_sh('tune.sh','off',ok=False),'err:restore_failed')
            self.assertEqual(snap.read_text(),bad+'\n')
            self.assertEqual(live.read_text(),v+' \n')
            self.assertTrue((self.mod/'.restore_pending').is_file())

    def test_upgrade_cannot_discard_pending_restore(self):
        old='data/adb/modules/pianomax/'
        self.put(old+'module.prop','id=pianomax')
        # With neither old restore.sh nor pm-fast able to recover, upgrade must abort and preserve flag.
        for flag in ('.restore_pending','.applying'):
            f=self.put(old+flag,'')
            self.assertIn('Auto-restore failed',self.install(ok=False))
            self.assertTrue(f.exists())
            f.unlink()

    def test_joyose_restore_requires_confirmation(self):
        marker=self.put('data/adb/.pianomax/joyose_disabled','')
        pm=self.put('bin/pm','#!/bin/sh\nexit 0')
        pm.chmod(0o755)
        self.assertEqual(self.run_sh('tune.sh','off',ok=False),'err:restore_failed')
        self.assertTrue(marker.exists())
        self.assertTrue((self.mod/'.restore_pending').exists())
        pm.write_text('#!/bin/sh\nif [ "$1" = list ]; then echo package:com.xiaomi.joyose; fi\n')
        self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        self.assertFalse(marker.exists())

    def test_failed_mode_restore_keeps_snapshot(self):
        n=self.put('sys/testmode/node',1)
        n.chmod(0o640)
        self.run_sh(None,'pm_pin_opt "$FIXTURE/sys/testmode/node" 0')
        chmod=self.put('bin/chmod','#!/bin/sh\n[ "$1" != 640 ] || exit 1\nexec /bin/chmod "$@"')
        chmod.chmod(0o755)
        self.assertEqual(self.run_sh('tune.sh','off',ok=False),'err:restore_failed')
        self.assertTrue((self.mod/'.restore_pending').exists())
        chmod.unlink()
        self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        self.assertEqual(n.stat().st_mode & 0o777,0o640)

    def test_decisions(self):
        self.run_sh(None, """
        NOLIMIT=1; STAGE=0; VALID=0; TC=120000; TS=90000; TRIPC=115000; TRIPS=85000
        pm_decide; [ "$DECISION" = hold ] || exit 1
        NOLIMIT=0; VALID=1; STAGE=0; TC=106000; TS=40000; TRIPC=105000; TRIPS=60000; PM_NOW=100
        pm_decide; [ "$DECISION" = down ] || exit 2
        TC=113000; pm_decide; [ "$DECISION" = down ] || exit 8
        STAGE=1; LAST_CHANGE=1; COOL_SINCE=""; TC=101000; TS=40000; PM_NOW=200; pm_decide
        [ "$DECISION" = hold ] || exit 3
        PM_NOW=215; pm_decide; [ "$DECISION" = recover ] || exit 4
        pm_zone_spoofable 10 unknown && exit 5
        pm_zone_spoofable 10 "" && exit 6
        pm_zone_spoofable 57 cpu0 && exit 7
        exit 0
        """)

    def test_selected_overdrive_and_multi_scene_swap(self):
        self.assertRegex(self.run_sh('profile.sh','overdrive'),r'^(ok:on|warn:partial)')
        self.wait_for('.state','nolimit|')
        self.assertEqual((self.mod/'.profile').read_text().strip(),'狂暴')
        od_bytes=(self.mod/'thermal/overdrive/thermal-normal.conf').read_bytes()
        for scene in ('thermal-normal.conf','thermal-cgame.conf','thermal-yuanshen.conf','thermal-boost.conf'):
            self.assertEqual((self.root/'data/vendor/thermal/config'/scene).read_bytes(),od_bytes)
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(),'3532800')
        self.assertEqual((self.root/(self.cpu+'6/scaling_min_freq')).read_text().strip(),'4320000')
        self.assertEqual((self.root/'sys/class/kgsl/kgsl-3d0/min_pwrlevel').read_text().strip(),'0')
        # Simulate external throttle and verify active repin pushes back up and clears GPU latch.
        self.put(self.cpu+'6/scaling_max_freq',2400000)
        tp_node = self.root/'sys/class/kgsl/kgsl-3d0/thermal_pwrlevel'
        os.chmod(tp_node, 0o644)
        self.put('sys/class/kgsl/kgsl-3d0/thermal_pwrlevel',4)
        self.put('sys/class/thermal/cooling_device37/cur_state',4)
        time.sleep(2.2)
        self.assertEqual((self.root/(self.cpu+'6/scaling_max_freq')).read_text().strip(),'4320000')
        self.assertEqual((self.root/'sys/class/thermal/cooling_device37/cur_state').read_text().strip(),'0')
        self.assertIn('od_sync ', self.log())
        self.assertIn('skipped=', self.log())
        # Full revert restores original normal table and removes added scenes.
        self.put('data/vendor/thermal/config/new.conf','independent')
        self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        self.assertEqual((self.root/self.table).read_text(),'user\n')
        self.assertFalse((self.root/'data/vendor/thermal/config/thermal-cgame.conf').exists())
        self.assertTrue((self.root/'data/vendor/thermal/config/new.conf').exists())
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(),'556800')
        self.assertEqual((self.root/(self.cpu+'6/scaling_min_freq')).read_text().strip(),'1017600')

    def test_nolimit_ignores_high_temp(self):
        self.run_sh('profile.sh','overdrive')
        self.wait_for('.state','nolimit|')
        self.put('sys/class/thermal/thermal_zone1/temp',118000)
        time.sleep(2.2)
        self.assertTrue((self.mod/'.state').read_text().startswith('nolimit|'))
        self.assertFalse((self.mod/'.tripped').exists())

    def test_backoff_and_clear_trip(self):
        self.run_sh('profile.sh','balanced')
        self.run_sh('tune.sh','on')
        self.wait_for('.state','on|')
        self.put('sys/class/thermal/thermal_zone1/temp',105500)
        self.wait_for('.state','backoff 1')
        self.assertEqual(self.run_sh('webroot/control.sh','set','cpu_max0','2400000',ok=False),'err:cooling')
        self.put('sys/class/thermal/thermal_zone1/temp',42000)
        self.assertRegex(self.run_sh('webroot/control.sh','clear_trip'),r'^(ok:on|warn:partial)')
        self.wait_for('.state','on|')

    def test_any_rom_incremental_supported(self):
        getprop=self.root/'bin/getprop'
        getprop.write_text(getprop.read_text().replace('OS3.0.309.0.WPYCNXM','16OS3.9.999999.WPYCNXM'))
        self.run_sh('profile.sh','performance')
        self.wait_for('.state','on|')
        self.assertEqual((self.mod/'.zones').read_text().strip(),'module')
        self.assertEqual((self.root/self.table).read_bytes(),(self.mod/'thermal/overdrive/thermal-normal.conf').read_bytes())

    def test_remove_restores_before_uninstall(self):
        self.run_sh('profile.sh','performance')
        self.wait_for('.state','on|')
        (self.mod/'remove').touch()
        for _ in range(65):
            if not (self.mod/'.guard_lock/pid').exists(): break
            time.sleep(.1)
        self.assertFalse((self.mod/'.guard_lock/pid').exists())
        self.assertEqual((self.root/self.table).read_bytes(),b'user\n')
        self.assertEqual((self.root/'sys/class/thermal/thermal_zone1/mode').read_text(),'enabled\n')
        self.assertFalse((self.root/'speed_mode_enable').exists())

    def test_non_piano_cannot_activate(self):
        getprop=self.root/'bin/getprop'
        getprop.write_text(getprop.read_text().replace('echo piano','echo other'))
        self.assertEqual(self.run_sh('tune.sh','on',ok=False),'err:unsupported_device')
        self.assertEqual(self.run_sh('webroot/control.sh','set','refresh','120',ok=False),'err:unsupported_device')
        self.assertFalse((self.mod/'.target').exists())

    def test_write_cap_no_ratchet(self):
        p0=self.put(self.cpu+'0/scaling_max_freq',1555200)
        # pm_remember normalizes pre-clamped scaling_max_freq to cpuinfo_max_freq (anti-ratchet).
        self.run_sh(None, """
            n="$CFG/policy0/scaling_max_freq"
            pm_write_cap "$n" 3532800 && [ "$(cat "$n")" = 3532800 ] || exit 1
            echo 1200000 > "$n"
            pm_write_cap "$n" 3532800 && [ "$(cat "$n")" = 3532800 ] || exit 2
            pm_restore_cap "$n" && [ "$(cat "$n")" = 3532800 ] || exit 3
        """)
        self.assertEqual(int(p0.read_text()),3532800)

    def test_extreme_keeps_fuse_vs_overdrive(self):
        self.run_sh('profile.sh','extreme')
        self.wait_for('.state','on|')
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(),'1152000')
        self.assertEqual((self.root/(self.cpu+'6/scaling_min_freq')).read_text().strip(),'1401600')
        self.assertEqual((self.root/'sys/class/kgsl/kgsl-3d0/min_pwrlevel').read_text().strip(),'12')
        self.assertEqual((self.root/self.table).read_bytes(),(self.mod/'thermal/overdrive/thermal-normal.conf').read_bytes())
        self.put('sys/class/thermal/thermal_zone1/temp',116500)
        self.wait_for('.state','backoff 1')

    def test_pin_opt_and_boot_guard(self):
        n=self.put('sys/module/metis/parameters/mi_freq_enable',1)
        os.chmod(n,0o644)
        self.run_sh(None,"""
            . ./lib/apply.sh
            pm_pin_opt "$FIXTURE/sys/module/metis/parameters/mi_freq_enable" 0
            [ "$(cat "$FIXTURE/sys/module/metis/parameters/mi_freq_enable")" = 0 ] || exit 1
        """)
        self.assertEqual(oct(n.stat().st_mode & 0o777),'0o444')
        self.run_sh('tune.sh','off')
        self.assertEqual(n.read_text().strip(),'1')
        self.assertEqual(oct(n.stat().st_mode & 0o777),'0o644')
        (self.root/'data/adb/modules/.pianomax_off').unlink(missing_ok=True)
        self.run_sh('post-fs-data.sh')
        self.assertTrue((self.mod/'.boot_probe').exists())
        self.run_sh('post-fs-data.sh')
        self.assertTrue((self.root/'data/adb/modules/.pianomax_off').exists())
        self.assertTrue((self.mod/'.restore_pending').exists())
        self.assertFalse((self.mod/'.boot_probe').exists())

    def test_sm8750p_real_zone_names_and_clean_opt_fail(self):
        shutil.rmtree(self.root/'sys/class/thermal')
        for zid, typ, tmp in [
            (1,'unknown_legacy',72000),(38,'cpu-0-0-0',62000),(39,'cpu-0-1-0',63000),(40,'cpu-1-0-0',64000),
            (41,'cpuss-0-0',65000),(44,'gpuss-0',58000),(45,'gpuss-1',57000),
            (57,'pm8550-bcl-lvl0',14792),(75,'pm8550_tz',71500),(86,'quiet_therm',34500),
        ]:
            for k, v in [('type',typ),('temp',tmp),('mode','enabled')]:
                self.put(f'sys/class/thermal/thermal_zone{zid}/{k}', v)
        ro = self.put('sys/test_ro/ro_node', 1)
        os.chmod(ro, 0o444)
        self.run_sh(None, """
        pm_build_zone_cache
        pm_sample || exit 10
        [ "$PM_CPU_OK" = 1 ] || exit 11
        [ "$PM_GPU_OK" = 1 ] || exit 12
        [ "$PM_TSKIN" = 34500 ] || exit 13
        [ "$PM_TMAX" = 65000 ] || exit 15
        [ "$PM_TMAX_ZONE" = 41 ] || exit 16
        case "$PM_PRIMARY_CPU" in *" 38 "*) ;; *) exit 17 ;; esac
        case "$PM_PRIMARY_CPU" in *" 40 "*) ;; *) exit 18 ;; esac
        case "$PM_PRIMARY_CPU" in *" 41 "*) ;; *) exit 19 ;; esac
        pm_wr_opt "$FIXTURE/sys/test_ro/ro_node" 0
        [ "$(cat "$PM_SAVED$FIXTURE/sys/test_ro/ro_node")" = 1 ] || exit 14
        [ "$(cat "$FIXTURE/sys/test_ro/ro_node")" = 0 ] || exit 20
        [ "$(stat -c %a "$FIXTURE/sys/test_ro/ro_node")" = 444 ] || exit 21
        pm_write_node() { return 1; }
        printf '1\n' > "$FIXTURE/sys/test_ro/rejected"
        pm_wr_opt "$FIXTURE/sys/test_ro/rejected" 0
        [ ! -e "$PM_SAVED$FIXTURE/sys/test_ro/rejected" ] || exit 22
        exit 0
        """)
        st = self.run_sh('status.sh', 'full')
        self.assertIn('t_hot=65', st)
        self.assertIn('t_cpu=65', st)
        self.assertIn('t_hot_zone=cpuss-0-0', st)

    def test_lock(self):
        (self.mod/'.writer').symlink_to(str(os.getpid()))
        self.assertEqual(self.run_sh('profile.sh','overdrive',ok=False),'err:busy')

    def test_backoff_lowers_pinned_min_freq_and_restores_on_recover(self):
        # Put a real min<=max check is simulated by verifying guard lowers scaling_min_freq before scaling_max_freq.
        self.run_sh('profile.sh', 'extreme')
        self.wait_for('.state', 'on|')
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(), '1152000')
        self.assertEqual((self.root/(self.cpu+'6/scaling_min_freq')).read_text().strip(), '1401600')
        # Set cpu0 min floor higher than 92% backoff ceiling (3532800 * 92% = 3250176 -> 3072000).
        self.run_sh('webroot/control.sh', 'set', 'cpu_min0', '3532800')
        self.put('sys/class/thermal/thermal_zone1/temp', 116500)
        self.wait_for('.state', 'backoff 1')
        self.assertLessEqual(int((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip()), 3072000)
        self.assertLessEqual(int((self.root/(self.cpu+'0/scaling_max_freq')).read_text().strip()), 3072000)
        self.assertFalse((self.mod/'.tripped').exists())

    def test_status_full_no_duplicate_gpu_minp(self):
        self.put("module/.gpu_minp",3)
        out = self.run_sh('status.sh', 'full')
        keys = [line.split('=', 1)[0] for line in out.splitlines() if '=' in line]
        self.assertEqual(keys.count('p_gpu_minp'), 1)
        self.assertIn("p_gpu_minp=3",out.splitlines())
        self.assertIn("gpu_floor_live=12",out.splitlines())

    def test_thermal_reload_via_pid_without_decrypt(self):
        (self.root/'data/vendor/thermal/decrypt.txt').unlink(missing_ok=True)
        pidfile = self.root/'thermald.pid'
        pidfile.write_text('1001\n')
        pidof = self.root/'bin/pidof'
        pidof.write_text('#!/bin/sh\n[ "$1" = mi_thermald ] && cat "$FIXTURE/thermald.pid"\n')
        pidof.chmod(0o755)
        setprop = self.root/'bin/setprop'
        setprop.write_text('#!/bin/sh\np=$(cat "$FIXTURE/thermald.pid" 2>/dev/null || echo 1000)\necho $((p + 1)) > "$FIXTURE/thermald.pid"\n')
        setprop.chmod(0o755)
        self.assertRegex(self.run_sh('profile.sh', 'overdrive'), r'^(ok:on|warn:partial)')
        self.wait_for('.state', 'nolimit|')
        self.assertIn('via=pid', self.log())
        self.assertNotIn('daemon never reloaded', self.run_sh('piano_diag.sh', ok=False))

    def test_revert_succeeds_without_decrypt_and_clears_pending(self):
        self.assertRegex(self.run_sh('profile.sh', 'overdrive'), r'^(ok:on|warn:partial)')
        self.wait_for('.state', 'nolimit|')
        # Simulate daemon that stays running without updating decrypt.txt or PID.
        setprop = self.root/'bin/setprop'
        setprop.write_text('#!/bin/sh\nexit 0\n')
        setprop.chmod(0o755)
        (self.mod/'.restore_pending').touch()
        self.assertEqual(self.run_sh('tune.sh', 'off'), 'ok:off')
        self.assertFalse((self.mod/'.restore_pending').exists())
        self.assertFalse((self.root/'data/adb/.pianomax/thermal').exists())
        self.assertEqual((self.root/self.table).read_text(), 'user\n')
        self.assertIn('revert files restored, reload unconfirmed', self.log())

    def test_off_sets_flag_and_waits_for_lock(self):
        self.run_sh('profile.sh', 'overdrive')
        self.wait_for('.state', 'nolimit|')
        off_flag = self.root/'data/adb/modules/.pianomax_off'
        holder = subprocess.Popen([SH, '-c', 'sleep 1.2'])
        (self.mod/'.writer').unlink(missing_ok=True)
        (self.mod/'.writer').symlink_to(str(holder.pid))
        proc = subprocess.Popen([SH, str(self.mod/'tune.sh'), 'off'], cwd=self.mod, env=self.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        time.sleep(0.3)
        self.assertFalse(off_flag.exists())
        out, err = proc.communicate(timeout=20)
        holder.wait(timeout=5)
        self.assertEqual(proc.returncode, 0, (out, err, self.log()))
        self.assertEqual(out.strip(), 'ok:off')

    def test_diag_live_limits_and_history(self):
        self.install()
        self.put(self.cpu+'0/scaling_max_freq',2745600)
        self.put(self.cpu+'6/scaling_max_freq',3072000)
        event='12-28 00:25:11 W ui apply_cpu transient_clamp want=2918400/3801600 got=2745600/3072000'
        self.put('module/pianomax.log',event)
        out=self.run_sh('piano_diag.sh',ok=False)
        self.assertEqual(out.count('[WARN] CPU ceiling mismatch'),1)
        self.assertIn('base=2918400/3801600',out)
        self.assertIn('max=2745600/3072000',out)
        self.assertIn('cur=123456/123456',out)
        self.assertIn('source unconfirmed',out)
        self.assertIn('[INFO] transient_clamp history: 1',out)
        self.assertNotIn('[WARN] 1 warning lines',out)
        self.put('module/.stage','2745600 3072000')
        self.put('module/pianomax.log',event+'\n12-28 00:26:00 W guard sensor_failure')
        out=self.run_sh('piano_diag.sh',ok=False)
        self.assertIn('matches module back-off',out)
        self.assertNotIn('CPU ceiling mismatch',out)
        self.assertIn('[WARN] 1 other warning',out)
        self.put(self.cpu+'6/scaling_max_freq',4320000)
        out=self.run_sh('piano_diag.sh',ok=False)
        self.assertIn('CPU ceiling mismatch',out)
        self.assertNotIn('matches module back-off',out)
        self.put('data/adb/modules/.pianomax_off','1')
        self.assertNotIn('CPU ceiling mismatch',self.run_sh('piano_diag.sh',ok=False))

    def test_diag_core_ctl_evidence(self):
        self.install()
        core='sys/devices/system/cpu/cpu0/core_ctl/'
        self.put(core+'enable',1)
        self.put(core+'max_cpus',6)
        node=self.put(core+'min_cpus',6)
        node.chmod(0o444)
        self.put(self.cpu+'6/scaling_max_freq',3801600).chmod(0o444)
        out=self.run_sh('piano_diag.sh',ok=False)
        self.assertIn('[WARN] core_ctl',out)
        self.assertIn('cpu0 min=6 max=6',out)
        self.assertIn('[WARN] read-only CPU policy',out)
        self.put(core+'enable',0)
        self.assertNotIn('[WARN] core_ctl',self.run_sh('piano_diag.sh',ok=False))

    def test_uninstall_requires_package_inventory(self):
        p=self.cleanup_fixture()
        for result in ('exit 1','echo Error','echo package:android; echo package:com.pianomax.app'):
            self.stub('pm','case "$1" in path) [ "$2" = android ];; list) '+result+';; esac')
            self.run_sh('uninstall.sh',ok=False)
            self.assertEqual((p/'uninstall_incomplete').read_text().strip(),'settings_or_apk')
        self.stub('pm','case "$1" in path) [ "$2" = android ];; list) echo package:android;; esac')
        self.run_sh('uninstall.sh')
        self.assertFalse((p/'uninstall_incomplete').exists())

    def test_late_package_inventory_recovers(self):
        p=self.cleanup_fixture()
        self.stub('pm', """case "$1" in
          path) [ "$2" = android ];;
          list) if [ ! -e "$FIXTURE/seen" ]; then touch "$FIXTURE/seen"; exit 1; fi
                echo package:android;;
        esac""")
        self.run_sh('uninstall.sh','--late',str(p))
        self.assertEqual((self.root/'waits').read_text().splitlines(),['1','1'])
        self.assertFalse((p/'uninstall_pending').exists())

    def test_control_log_diag_and_export_txt(self):
        self.run_sh('profile.sh', 'overdrive')
        self.wait_for('.state', 'nolimit|')
        log_out = self.run_sh('webroot/control.sh', 'log', '200')
        self.assertIn('apply_done', log_out)
        diag_out = self.run_sh('webroot/control.sh', 'diag', ok=False)
        self.assertIn('==== 3. thermal table ownership ====', diag_out)
        self.assertIn('==== 9. conflict module scan ====', diag_out)
        self.assertIn('==== 10. storage & zram health ====', diag_out)
        exp_out = self.run_sh('webroot/control.sh', 'export_log')
        self.assertTrue(exp_out.startswith('ok:'), exp_out)
        exp_path = Path(exp_out[3:])
        self.assertTrue(exp_path.exists())
        txt = exp_path.read_text()
        for hdr in (
            '# PianoMax Diagnostic Bundle (Filtered logs:',
            '==== 1. Export & Device Fingerprint ====',
            '==== 2. Module State, Thermal Files & Snapshots ====',
            '==== 3. Live Status Snapshot ====',
            '==== 4. 10-Section Diagnostic Sweep ====',
            '==== 5. Thermal Zones, Cooling Devices & thermal_message ====',
            '==== 6. CPU, GPU, Bus (bus_dcvs/devfreq) & Display Telemetry ====',
            '==== 7. Scheduler, WALT, LPM, Vendor Modules, Memory & Storage ====',
            '==== 8. Thermal/Perf Services, System Optimizers & Active Modules ====',
            '==== 9. Filtered Kernel & System Log Snippets (Capped) ====',
            '==== 10. Full Module Audit Log & Error Summary ====',
        ):
            self.assertIn(hdr, txt)
        self.assertIn('zone1 | type=cpu0', txt)
        self.assertIn('cdev37 | type=gpu', txt)
        self.assertIn('--- gpu (kgsl-3d0) ---', txt)
        self.assertIn('--- top-15 E/W summary ---', txt)
        self.assertIn('apply_done', txt)
        self.assertIn('skipped=', txt)
        self.assertEqual(self.run_sh('webroot/control.sh', 'clear_log'), 'ok:cleared')
        self.assertIn('log_cleared', self.run_sh('webroot/control.sh', 'log', 'all'))

    def test_bus_ddrqos_boost_and_control_propagation(self):
        for dom, freqs, lo, hi, vnames in [
            ('DDR', '1353000 2092000 3187000 4224000 4761000', '1353000', '4761000', ['soc:qcom,memlat:ddr:prime', 'soc:qcom,memlat:ddr:gold']),
            ('LLCC', '533000 806000 933000 1066000 1211000', '533000', '1211000', ['soc:qcom,memlat:llcc:prime', 'soc:qcom,memlat:llcc:gold']),
            ('L3', '500000 900000 1400000', '500000', '1400000', ['soc:qcom,l3:prime']),
            ('DDRQOS', '400000 600000 800000', '400000', '800000', ['soc:qcom,ddrqos:prime']),
        ]:
            self.put(f'sys/devices/system/cpu/bus_dcvs/{dom}/available_frequencies', freqs)
            self.put(f'sys/devices/system/cpu/bus_dcvs/{dom}/boost_freq', lo)
            self.put(f'sys/devices/system/cpu/bus_dcvs/{dom}/cur_freq', lo)
            for vn in vnames:
                self.put(f'sys/devices/system/cpu/bus_dcvs/{dom}/{vn}/min_freq', lo)
                self.put(f'sys/devices/system/cpu/bus_dcvs/{dom}/{vn}/max_freq', hi)
        self.assertRegex(self.run_sh('profile.sh', 'overdrive'), r'^(ok:on|warn:partial)')
        self.wait_for('.state', 'nolimit|')
        self.assertEqual((self.root/'sys/devices/system/cpu/bus_dcvs/DDR/boost_freq').read_text().strip(), '4761000')
        self.assertEqual((self.root/'sys/devices/system/cpu/bus_dcvs/LLCC/boost_freq').read_text().strip(), '1211000')
        self.assertEqual((self.root/'sys/devices/system/cpu/bus_dcvs/L3/boost_freq').read_text().strip(), '1400000')
        self.assertEqual((self.root/'sys/devices/system/cpu/bus_dcvs/DDRQOS/boost_freq').read_text().strip(), '800000')
        self.assertEqual((self.root/'sys/devices/system/cpu/bus_dcvs/DDRQOS/soc:qcom,ddrqos:prime/min_freq').read_text().strip(), '800000')
        # WebUI slider write propagates across voters and boost_freq.
        self.assertEqual(self.run_sh('webroot/control.sh', 'set', 'ddr', '3187000'), 'ok:3187000')
        self.assertEqual((self.root/'sys/devices/system/cpu/bus_dcvs/DDR/soc:qcom,memlat:ddr:prime/min_freq').read_text().strip(), '3187000')
        self.assertEqual((self.root/'sys/devices/system/cpu/bus_dcvs/DDR/soc:qcom,memlat:ddr:gold/min_freq').read_text().strip(), '3187000')
        self.assertEqual((self.root/'sys/devices/system/cpu/bus_dcvs/DDR/boost_freq').read_text().strip(), '3187000')
        self.assertEqual(self.run_sh('tune.sh', 'off'), 'ok:off')
        self.assertEqual((self.root/'sys/devices/system/cpu/bus_dcvs/DDRQOS/boost_freq').read_text().strip(), '400000')
        self.assertEqual((self.root/'sys/devices/system/cpu/bus_dcvs/DDR/boost_freq').read_text().strip(), '1353000')

    def test_ota_guard_unlocks_and_reverts(self):
        self.put('module/.last_rom', 'OS3.0.308.0.WPYCNXM')
        self.run_sh('post-fs-data.sh')
        self.assertTrue((self.mod/'.ota_detected').exists())
        self.assertFalse((self.mod/'.boot_probe').exists())
        self.assertIn('ota_guard rom changed', self.log())
        service = self.mod/'service.sh'
        t = service.read_text().replace('sleep 8', 'true').replace('while [ "$(getprop sys.boot_completed)" != "1" ]; do', 'while false; do')
        service.write_text(t.split('sh "$PM_DIR/tune.sh" apply')[0])
        self.run_sh('service.sh')
        self.assertTrue((self.root/'data/adb/modules/.pianomax_off').exists())
        self.assertFalse((self.mod/'.ota_detected').exists())
        self.assertEqual((self.mod/'.zones').read_text().strip(), 'kernel')
        self.assertEqual((self.mod/'.last_rom').read_text().strip(), 'OS3.0.309.0.WPYCNXM')

    def test_conflict_scan_and_ufs_zram_status(self):
        self.put('data/adb/modules/other_perf/system/vendor/etc/thermal-normal.conf', 'dummy')
        self.put('data/adb/modules/core_ctl_mod/service.d/tune.sh', 'echo 2 > /sys/devices/system/cpu/cpu0/core_ctl/min_cpus')
        self.put('data/adb/modules/disabled_mod/system/vendor/etc/thermal-normal.conf', 'dummy')
        self.put('data/adb/modules/disabled_mod/disable', '')
        self.put('sys/devices/platform/soc/1d84000.ufshc/health_descriptor/life_time_estimation_a', '0x02')
        self.put('sys/devices/platform/soc/1d84000.ufshc/health_descriptor/eol_info', '0x01')
        self.put('sys/block/zram0/comp_algorithm', 'lzo lzo-rle [lz4]')
        self.put('sys/block/zram0/disksize', str(4096 * 1048576))
        self.put('sys/block/zram0/mm_stat', f'{1200 * 1048576} {400 * 1048576} 0 0 0 0 0 0')
        self.put('sys/block/zram0/backing_dev', 'none')
        diag_out = self.run_sh('piano_diag.sh', ok=False)
        self.assertIn('[INFO] tuning candidate: other_perf', diag_out)
        self.assertIn('[INFO] tuning candidate: core_ctl_mod', diag_out)
        self.assertNotIn('disabled_mod', diag_out)
        self.assertIn('ufs: life_used=10%-20% eol_reserved=<80%', diag_out)
        self.assertIn('zram0: algo=lz4 disk=4096 MB orig=1200 MB compr=400 MB ratio=3.00x', diag_out)
        st = self.run_sh('status.sh', 'full')
        self.assertIn('conflict_n=2', st)
        self.assertIn('other_perf', st)
        self.assertIn('core_ctl_mod', st)
        self.assertIn('ufs_life=10%-20%', st)
        self.assertIn('zram_algo=lz4', st)

    def test_compact_safe_reclaim(self):
        self.put('sys/block/zram0/backing_dev', '/dev/block/sda99')
        self.put('sys/block/zram0/idle', '')
        self.put('sys/block/zram0/writeback_limit_enable', '0')
        self.put('sys/block/zram0/writeback_limit', '0')
        self.put('sys/block/zram0/writeback', '')
        self.put('proc/sys/vm/drop_caches', '0')
        self.put('proc/sys/vm/compact_memory', '0')
        out = self.run_sh('webroot/control.sh', 'compact')
        self.assertRegex(out, r'^ok:\d+$')
        self.assertEqual((self.root/'sys/block/zram0/writeback_limit_enable').read_text().strip(), '0')
        self.assertEqual((self.root/'sys/block/zram0/writeback_limit').read_text().strip(), '0')
        self.assertEqual((self.root/'proc/sys/vm/drop_caches').read_text().strip(), '1')
        self.assertEqual((self.root/'proc/sys/vm/compact_memory').read_text().strip(), '1')

    def test_powersave_transient_min_freq_and_restore_above_boot_cap(self):
        self.put(self.cpu+'0/scaling_min_freq', 1996800)
        self.put(self.cpu+'0/scaling_max_freq', 2745600)
        self.run_sh('profile.sh', 'powersave')
        self.assertRegex(self.run_sh('tune.sh', 'on'), r'^(ok:on|warn:partial)')
        self.wait_for('.state', 'on|')
        # pm_remember sanitizes transient high min_freq (>1152000) to clean boot min (556800).
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(), '556800')
        self.assertEqual((self.root/(self.cpu+'0/scaling_max_freq')).read_text().strip(), '1785600')
        self.assertFalse((self.mod/'.tripped').exists())
        # Simulate boot-time cap lift above remembered 2745600 -> 3532800 during restore.
        p0 = self.put(self.cpu+'0/scaling_max_freq', 3532800)
        self.run_sh(None, """
            n="$CFG/policy0/scaling_max_freq"
            mkdir -p "$PM_SAVED${n%/*}"
            echo 2745600 > "$PM_SAVED$n"
            pm_restore_cap "$n" || exit 1
            [ ! -e "$PM_SAVED$n" ] || exit 2
        """)
        self.assertTrue(p0.exists())
        res = subprocess.run([SH, str(self.mod/'status.sh'), 'full'], cwd=self.mod, env=self.env, capture_output=True, text=True, timeout=15)
        self.assertEqual(res.returncode, 0)
        self.assertEqual(res.stderr.strip(), '')
        self.assertIn('t_hot_zone=', res.stdout)

    def test_powersave_keeps_boot_min_snapshot_and_restores_on_off(self):
        self.put(self.cpu+'0/scaling_min_freq', 1996800)
        self.put(self.cpu+'0/scaling_max_freq', 2745600)
        self.run_sh('profile.sh', 'powersave')
        self.assertEqual(self.run_sh('tune.sh', 'off'), 'ok:off')
        # Anti-pollution sanitizer restores clean idle floor (556800) and hw ceiling (3532800).
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(), '556800')
        self.assertEqual((self.root/(self.cpu+'0/scaling_max_freq')).read_text().strip(), '3532800')

    def test_restore_cap_preserves_snapshot_on_write_error_and_allows_hal_clamp(self):
        self.run_sh(None, '''
            n="$CFG/policy0/scaling_max_freq"
            pm_remember "$n" || exit 1
            mv "$CFG/policy0" "$CFG/inactive" || exit 2
            if pm_restore_cap "$n"; then exit 3; fi
            [ -s "$PM_SAVED$n" ] || exit 4
            mv "$CFG/inactive" "$CFG/policy0" || exit 5
            echo 2745600 > "$n"
            pm_restore_cap "$n" || exit 6
            [ ! -e "$PM_SAVED$n" ]
        ''')

    def test_apply_failed_no_cooldown_autoretry(self):
        self.run_sh(None, 'STAGE=3; VALID=1; REASON=apply_failed; TC=40000; TS=30000; TRIPC=90000; TRIPS=50000; PM_NOW=100; COOL_SINCE=1; pm_decide; [ "$DECISION" = hold ]')

    def test_overdrive_manual_cpu_max_lower_does_not_trip(self):
        self.assertRegex(self.run_sh('profile.sh', 'overdrive'), r'^(ok:on|warn:partial)')
        self.wait_for('.state', 'nolimit|')
        self.assertEqual(self.run_sh('webroot/control.sh', 'set', 'cpu_max0', '2400000'), 'ok:2400000')
        time.sleep(2.2)
        self.assertTrue((self.mod/'.state').read_text().startswith('nolimit|'))
        self.assertFalse((self.mod/'.tripped').exists())
        self.assertLessEqual(int((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip()), 2400000)

    def prepare_cooler(self):
        bus = 'sys/devices/system/cpu/bus_dcvs/'
        d = self.put(bus+'DDR/soc:qcom,memlat:ddr:prime/min_freq', 1353000)
        l = self.put(bus+'LLCC/soc:qcom,memlat:llcc:prime/min_freq', 533000)
        self.put(bus+'DDR/available_frequencies', '1353000 3187000 4761000')
        self.put(bus+'LLCC/available_frequencies', '533000 933000 1211000')
        gpu = 'sys/class/kgsl/kgsl-3d0/'
        self.put(gpu+'ifpc', 1)
        self.put('sys/devices/system/cpu/qcom_lpm/parameters/sleep_disabled', 'N')
        for suffix in ['prime-latfloor','gold','gold-compute']:
            self.put(bus+'DDR/soc:qcom,memlat:ddr:'+suffix+'/min_freq',1353000)
        for node in ['idle_timer','wake_nice','wake_timeout']:
            self.put(gpu+node,1)
        targets = {d: '4761000', l: '1211000'}
        for cluster, min_v, max_v in [('0', '3532800', '3532800'), ('6', '4320000', '4320000')]:
            targets[self.root/(self.cpu+cluster+'/scaling_min_freq')] = min_v
            targets[self.root/(self.cpu+cluster+'/scaling_max_freq')] = max_v
            targets[self.root/(self.cpu+cluster+'/scaling_governor')] = 'performance'
        targets[self.root/(gpu+'max_pwrlevel')] = '0'
        targets[self.root/(gpu+'min_pwrlevel')] = '0'
        self.run_sh('profile.sh', 'overdrive')
        self.wait_for('.state', 'nolimit|')
        return targets

    def test_overdrive_multi_domain_sync_and_steady_no_rewrite(self):
        targets = self.prepare_cooler()
        # Overdrive defaults to cooler_lock=1; verify active sync of bus floors + performance governor + GPU 0/0.
        self.assertEqual((self.mod/'.cooler_lock').read_text().strip(), '1')
        def mismatch():
            return {str(n.relative_to(self.root)): n.read_text().strip() for n, v in targets.items() if n.read_text().strip() != v}
        self.assertEqual(mismatch(), {})
        baseline = {p: p.stat().st_mtime_ns for p in targets}
        time.sleep(1.25)
        self.assertEqual(baseline, {p: p.stat().st_mtime_ns for p in targets})
        for node in targets:
            node.write_text(('walt' if 'governor' in node.name else '5' if 'pwrlevel' in node.name else '1200000') + '\n')
        for _ in range(50):
            if not mismatch():
                break
            time.sleep(.1)
        self.assertEqual(mismatch(), {})

    def test_board_fallback_and_real_25c(self):
        self.put('sys/class/thermal/thermal_zone57/temp', 0)
        self.put('sys/class/thermal/thermal_zone23/temp', 25000)
        self.put('sys/devices/virtual/thermal/thermal_message/board_sensor_temp', 36233)
        st = self.run_sh('status.sh', 'snapshot')
        for v in ('t_gpu=25', 'sensors_valid=1', 't_skin=36', 'skin_source=board'):
            self.assertIn(v, st)
        self.put('dev/.pianomax-values/emulated/23', 'gpu')
        self.assertIn('sensors_valid=0', self.run_sh('status.sh', 'snapshot'))

    def test_thermal_manifest_v2_and_foreign_file_protection(self):
        self.run_sh('profile.sh', 'performance')
        self.assertTrue((self.root/'data/adb/.pianomax/thermal/manifest.v2').exists())
        self.put('replacement', 'third-party').replace(self.root/self.table)
        self.assertEqual(self.run_sh('tune.sh', 'off', ok=False), 'err:restore_failed')
        self.assertEqual((self.root/self.table).read_text(), 'third-party\n')
        self.assertTrue((self.root/'data/adb/.pianomax/thermal/manifest.v2').exists())

    def test_export_logcat_redacts_packages_and_summary_version(self):
        lc = self.root/'bin/logcat'
        lc.write_text('#!/bin/sh\necho "12-20 12:00:00.000 100 100 I mi_thermald: limit com.example.game"\n')
        lc.chmod(0o755)
        self.put('module/pianomax.log', '01-01 00:00:00 E guard trip secret com.example.demo\n')
        exp = Path(self.run_sh('webroot/control.sh', 'export_log')[3:])
        txt = exp.read_text()
        self.assertNotIn('com.example.game', txt)
        self.assertNotIn('com.example.demo', txt)
        self.assertIn('<pkg>', txt)
        summary = Path(self.run_sh('webroot/control.sh', 'export_summary')[3:]).read_text()
        version = next(line for line in (self.mod/'module.prop').read_text().splitlines() if line.startswith('version='))
        self.assertIn(version, summary.splitlines())
        self.assertIn('events.trip=1', summary)
        self.assertNotIn('secret', summary)
        self.assertNotIn('com.example', summary)

    def test_export_masks_identifiers_without_mutating_source(self):
        raw='dev.example.game user@sample.co.uk AA:BB:CC:DD:EE:FF serial=ABC123 imei:998877'
        source=self.put('module/pianomax.log',raw)
        text=Path(self.run_sh('webroot/control.sh','export_log')[3:]).read_text()
        for token in raw.split():
            self.assertNotIn(token,text)
        self.assertIn('<pkg> <email> <mac> serial=<id> imei=<id>',text)
        self.assertEqual(source.read_text().splitlines()[0],raw)  # export also appends an audit event

    def test_stock_disabled_zone_is_not_owned(self):
        self.put('sys/class/thermal/thermal_zone1/mode','disabled')
        snap=self.run_sh('status.sh','full').splitlines()
        self.assertIn('zone_off=1',snap)
        self.assertIn('zone_owned=0',snap)
        self.run_sh('profile.sh','overdrive')
        snap=self.run_sh('status.sh','full').splitlines()
        self.assertIn('zone_owned=3',snap)
        self.run_sh('tune.sh','off')
        self.assertIn('zone_owned=0',self.run_sh('status.sh','full').splitlines())

    def test_compact_unwritable_quota_restores_enable_bit(self):
        self.put('sys/block/zram0/backing_dev','/dev/block/sda99')
        self.put('sys/block/zram0/writeback','')
        enable=self.put('sys/block/zram0/writeback_limit_enable','0')
        limit=self.put('sys/block/zram0/writeback_limit','200000')
        limit.chmod(0o444)
        self.assertEqual(self.run_sh('webroot/control.sh','compact',ok=False),'err:write')
        self.assertEqual(enable.read_text().strip(),'0')

    def test_compact_works_while_off_and_restores_zram_quota(self):
        self.put('data/adb/modules/.pianomax_off', '')
        self.put('sys/block/zram0/backing_dev', '/dev/block/sda99')
        self.put('sys/block/zram0/idle', '')
        self.put('sys/block/zram0/writeback_limit_enable', '1')
        self.put('sys/block/zram0/writeback_limit', '200000')
        self.put('sys/block/zram0/writeback', '')
        self.put('proc/sys/vm/drop_caches', '0')
        self.put('proc/sys/vm/compact_memory', '0')
        out = self.run_sh('webroot/control.sh', 'compact')
        self.assertRegex(out, r'^ok:\d+$')
        self.assertEqual((self.root/'sys/block/zram0/writeback_limit_enable').read_text().strip(), '1')
        self.assertEqual((self.root/'sys/block/zram0/writeback_limit').read_text().strip(), '200000')


    def test_manual_gpu_limits_and_invalid_cap(self):
        path='sys/class/kgsl/kgsl-3d0/'
        self.run_sh('profile.sh','balanced')
        self.wait_for('.state','on|')
        gpu=self.root/path
        def pair():
            return [(gpu/name).read_text().strip() for name in ('max_pwrlevel','min_pwrlevel')]
        before=pair()
        for limit in (4, 'invalid', 14, None):
            if limit is None:
                (gpu/'thermal_pwrlevel').unlink()
            else:
                self.put(path+'thermal_pwrlevel',limit)
            for key in ('gpu_lvl','gpu_minp'):
                self.assertEqual(self.run_sh('webroot/control.sh','set',key,'0',ok=False),'err:gpu_thermal')
                self.assertEqual(pair(),before)
            self.assertFalse((self.root/'dev/.pianomax-values/gpu_deferred').exists())
        self.put(path+'thermal_pwrlevel',0)
        self.assertEqual(self.run_sh('webroot/control.sh','set','gpu_lvl','0'),'ok:0')
        self.assertEqual(self.run_sh('webroot/control.sh','set','gpu_minp','0'),'ok:0')
        self.assertEqual(pair(),['0','0'])
        self.put(path+'thermal_pwrlevel',4)
        self.assertEqual(self.run_sh('webroot/control.sh','set','gpu_minp','2',ok=False),'err:gpu_thermal')
        self.assertEqual(self.run_sh('webroot/control.sh','set','gpu_lvl','6'),'ok:6')
        self.assertEqual(pair(),['6','6'])
        self.assertEqual((gpu/'thermal_pwrlevel').read_text().strip(),'4')

    def test_gpu_deferred_profiles(self):
        path='sys/class/kgsl/kgsl-3d0/'
        marker=self.root/'dev/.pianomax-values/gpu_deferred'
        for profile,levels in [('balanced',(4,12)),('powersave',(9,12))]:
            with self.subTest(profile=profile):
                cap=self.put(path+'thermal_pwrlevel',11)
                high=self.put(path+'max_pwrlevel',11)
                low=self.put(path+'min_pwrlevel',12)
                self.run_sh('profile.sh',profile)
                if (self.root/'data/adb/modules/.pianomax_off').exists():
                    self.run_sh('tune.sh','on')
                self.wait_for('.state','on|')
                self.assertTrue(marker.exists())
                self.assertEqual(high.read_text().strip(),'11')
                cap.write_text('0\n')
                for _ in range(80):
                    if not marker.exists(): break
                    time.sleep(.1)
                self.assertFalse(marker.exists())
                self.assertEqual((int(high.read_text()),int(low.read_text())),levels)
                self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')

    def test_gpu_pending_cancelled_on_off(self):
        self.put('sys/class/kgsl/kgsl-3d0/thermal_pwrlevel',7)
        self.run_sh('profile.sh','balanced')
        self.wait_for('.state','on|')
        marker=self.root/'dev/.pianomax-values/gpu_deferred'
        self.assertTrue(marker.exists())
        self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        self.assertFalse(marker.exists())

    def test_manual_gpu_minp_snapshots_when_deferred(self):
        path='sys/class/kgsl/kgsl-3d0/'
        self.put(path+'thermal_pwrlevel',7)
        self.put(path+'max_pwrlevel',7)
        self.put(path+'min_pwrlevel',12)
        self.run_sh('profile.sh','balanced')
        self.wait_for('.state','on|')
        self.assertTrue((self.root/'dev/.pianomax-values/gpu_deferred').exists())
        self.assertEqual(self.run_sh('webroot/control.sh','set','gpu_minp','8'),'ok:8')
        self.assertEqual((self.root/(path+'min_pwrlevel')).read_text().strip(),'8')
        self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        self.assertEqual((self.root/(path+'min_pwrlevel')).read_text().strip(),'12')

    def test_no_ddr_reading_blocks_apply(self):
        (self.root/'sys/class/thermal/thermal_zone32/temp').unlink()
        self.assertRegex(self.run_sh('profile.sh','extreme',ok=False),'^err:(cooling|apply_failed)')
        self.assertIn((self.mod/'.tripped').read_text().strip(),('sensors','apply_failed'))

    def test_ddr_trip_releases_all_floors(self):
        self.run_sh('profile.sh','extreme')
        self.wait_for('.state','on|')
        self.put('sys/class/thermal/thermal_zone32/temp',90000)
        self.wait_for('.state','tripped ddr')
        self.assertEqual((self.root/(self.cpu+'6/scaling_min_freq')).read_text().strip(),'1017600')
        self.assertEqual((self.root/'sys/class/kgsl/kgsl-3d0/min_pwrlevel').read_text().strip(),'12')
        # clear_trip must refuse while DDR is still >= 90C
        self.assertEqual(self.run_sh('webroot/control.sh','clear_trip',ok=False),'err:cooling')
        # mail_log command alias must dispatch cleanly (not err:unknown_cmd)
        self.assertNotEqual(self.run_sh('webroot/control.sh','mail_log',ok=False),'err:unknown_cmd')

    def test_overdrive_to_performance_clears_pins_and_keeps_llcc_cap(self):
        dtj = self.put('sys/devices/virtual/thermal/thermal_message/dynamic_tj', 95000)
        thr = self.put('sys/class/kgsl/kgsl-3d0/throttling', 1)
        os.chmod(thr, 0o644)
        self.put('sys/devices/system/cpu/bus_dcvs/LLCC/hw_max_freq', 1211000)
        self.put('sys/devices/system/cpu/bus_dcvs/LLCC/240b3400.qcom,bwmon-llcc-gold/max_freq', 1211000)
        self.put('sys/devices/system/cpu/bus_dcvs/LLCC/240b3400.qcom,bwmon-llcc-gold/min_freq', 350000)
        self.put('sys/devices/system/cpu/bus_dcvs/LLCC/240b7400.qcom,bwmon-llcc-prime/max_freq', 1211000)
        self.put('sys/devices/system/cpu/bus_dcvs/LLCC/240b7400.qcom,bwmon-llcc-prime/min_freq', 350000)
        self.run_sh('profile.sh', 'overdrive')
        self.wait_for('.state', 'nolimit|')
        self.assertEqual(dtj.read_text().strip(), '1105105')
        self.assertEqual(thr.read_text().strip(), '0')
        self.run_sh('profile.sh', 'performance')
        self.wait_for('.state', 'on|')
        llcc_max = (self.root/'sys/devices/system/cpu/bus_dcvs/LLCC/240b3400.qcom,bwmon-llcc-gold/max_freq').read_text().strip()
        self.assertEqual(llcc_max, '1066000')
        self.assertEqual(self.run_sh('tune.sh', 'off'), 'ok:off')
        self.assertEqual(dtj.read_text().strip(), '95000')
        self.assertEqual(thr.read_text().strip(), '1')
        self.assertEqual(oct(thr.stat().st_mode & 0o777), '0o644')

    def test_feedback_inline_and_redaction(self):
        from urllib.parse import parse_qs, urlsplit
        raw='OS3.0.308.0 192.0.2.10 2001:db8::1 00:11:22:33:44:55'
        self.put('module/pianomax.log', ('12-22 11:22:33 N ui event 你好 & test\n'*800)+raw)
        result=self.run_sh(None, """
        . ./lib/export.sh
        . ./lib/mail.sh
        pm_export_log_txt() { echo ok:/sdcard/Download/test.txt; }
        cmd() { echo android/ResolverActivity; }
        pm_mail_start() {
            while [ "$#" -gt 0 ]; do
                if [ "$1" = "-d" ]; then printf %s "$2" > "$FIXTURE/uri"; fi
                shift
            done
        }
        pm_mail_log
        """)
        self.assertEqual(result,'inline:/sdcard/Download/test.txt')
        uri=(self.root/'uri').read_text()
        self.assertLess(len(uri),6144)
        self.assertIn('PianoMax%20v1.0.0-',uri)
        q=parse_qs(urlsplit(uri).query,errors='strict')
        self.assertIn(q['subject'][0],q['body'][0])
        self.assertIn('你好 & test',q['body'][0])
        self.assertIn('OS3.0.308.0 <ip> <ip> <mac>',q['body'][0])


    def test_walt_sched_boost_vote_migrate_order_and_perf_gov(self):
        # Populate WALT sysctl + per-policy WALT nodes simulating SM8750P kernel defaults
        for i in (0, 6):
            self.put(f'{self.cpu}{i}/scaling_available_governors', 'walt schedutil performance')
            for k, v in [('hispeed_load', 90), ('up_rate_limit_us', 500), ('down_rate_limit_us', 2000),
                         ('pl', 0), ('rtg_boost_freq', 0), ('hispeed_freq', 1200000)]:
                self.put(f'{self.cpu}{i}/walt/{k}', v)
        self.put('proc/sys/walt/sched_boost', 0)
        self.put('proc/sys/walt/sched_upmigrate', '85 95')
        self.put('proc/sys/walt/sched_downmigrate', '75 85')
        self.put('proc/sys/walt/sched_group_upmigrate', 85)
        self.put('proc/sys/walt/sched_group_downmigrate', 75)
        self.put('proc/sys/walt/sched_conservative_pl', 1)

        # 1) performance preset must default to walt (not performance) and tune policy*/walt/*
        self.run_sh('profile.sh', 'performance')
        self.wait_for('.state', 'on|')
        self.assertEqual((self.root / f'{self.cpu}0/scaling_governor').read_text().strip(), 'walt')
        self.assertEqual((self.root / f'{self.cpu}6/scaling_governor').read_text().strip(), 'walt')
        self.assertEqual((self.root / f'{self.cpu}0/walt/hispeed_load').read_text().strip(), '60')
        self.assertEqual((self.root / f'{self.cpu}6/walt/up_rate_limit_us').read_text().strip(), '0')
        self.assertEqual((self.root / f'{self.cpu}0/walt/pl').read_text().strip(), '1')

        # 2) sched_boost uses refcount vote flag (never pm_remember snapshot)
        boost_node = self.root / 'proc/sys/walt/sched_boost'
        vote_flag = self.root / 'dev/.pianomax-values/walt_sched_boost_voted'
        snap_file = self.root / 'dev/.pianomax-values/proc/sys/walt/sched_boost'
        self.assertEqual(boost_node.read_text().strip(), '1')
        self.assertTrue(vote_flag.exists())
        self.assertFalse(snap_file.exists())

        # Re-applying must NOT double-vote sched_boost
        boost_node.write_text('99\n')
        self.run_sh('tune.sh', 'apply')
        self.wait_for('.state', 'on|')
        self.assertEqual(boost_node.read_text().strip(), '99')

        # 3) Verify migrate thresholds updated cleanly (85/75 -> 45 55 / 30 40 for performance)
        self.assertEqual((self.root / 'proc/sys/walt/sched_upmigrate').read_text().strip(), '45 55')
        self.assertEqual((self.root / 'proc/sys/walt/sched_downmigrate').read_text().strip(), '30 40')
        self.assertEqual((self.root / 'proc/sys/walt/sched_group_upmigrate').read_text().strip(), '45')
        self.assertEqual((self.root / 'proc/sys/walt/sched_group_downmigrate').read_text().strip(), '30')

        # 4) control.sh set upmigrate works both ways and control.sh set gov walt re-applies policy*/walt/*
        self.assertEqual(self.run_sh('webroot/control.sh', 'set', 'upmigrate', '80'), 'ok:80')
        self.assertEqual((self.root / 'proc/sys/walt/sched_upmigrate').read_text().strip(), '80 90')
        self.assertEqual((self.root / 'proc/sys/walt/sched_downmigrate').read_text().strip(), '65 75')
        self.put(f'{self.cpu}0/walt/hispeed_load', 90)
        self.assertEqual(self.run_sh('webroot/control.sh', 'set', 'gov', 'walt'), 'ok:walt')
        self.assertEqual((self.root / f'{self.cpu}0/walt/hispeed_load').read_text().strip(), '60')

        # 5) extreme preset defaults to walt governor (dynamic full power; cooler_lock uses performance)
        self.run_sh('profile.sh', 'extreme')
        self.wait_for('.state', 'on|')
        self.assertEqual((self.root / f'{self.cpu}0/scaling_governor').read_text().strip(), 'walt')

        # 6) tune.sh off releases sched_boost vote (-1), restores migrate thresholds, and succeeds cleanly
        self.assertEqual(self.run_sh('tune.sh', 'off'), 'ok:off')
        self.assertEqual(boost_node.read_text().strip(), '-1')
        self.assertFalse(vote_flag.exists())
        self.assertEqual((self.root / 'proc/sys/walt/sched_upmigrate').read_text().strip(), '85 95')
        self.assertEqual((self.root / 'proc/sys/walt/sched_downmigrate').read_text().strip(), '75 85')
        self.assertEqual((self.root / 'proc/sys/walt/sched_group_upmigrate').read_text().strip(), '85')
        self.assertEqual((self.root / 'proc/sys/walt/sched_group_downmigrate').read_text().strip(), '75')

    def test_spoof_max_excludes_socd_and_nolimit_shrinks(self):
        shutil.rmtree(self.root/'sys/class/thermal')
        zones = [
            (1, 'cpu-0-0-0', 42000), (2, 'cpu-0-1-0', 42000),
            (16, 'cpu-1-0-0', 48000), (18, 'cpu-1-1-0', 48000),
            (23, 'gpuss-0', 38000), (25, 'gpuss-2', 38000),
            (35, 'camera-0', 36000), (37, 'video', 37000), (39, 'nsphvx-0', 36000),
            (46, 'ddr', 39000), (56, 'socd', 70),
            (64, 'battery', 25000), (65, 'quiet_therm', 26000),
        ]
        for zid, typ, tmp in zones:
            self.put(f'sys/class/thermal/thermal_zone{zid}/type', typ)
            self.put(f'sys/class/thermal/thermal_zone{zid}/temp', tmp)
            self.put(f'sys/class/thermal/thermal_zone{zid}/mode', 'enabled')
            self.put(f'sys/class/thermal/thermal_zone{zid}/emul_temp', 0)
        self.run_sh('profile.sh', 'overdrive')
        self.wait_for('.state', 'nolimit|')
        self.assertEqual(self.run_sh('webroot/control.sh', 'set', 'spoof', 'max'), 'ok:max')
        for zid in (35, 37, 39):
            self.assertEqual((self.root/f'sys/class/thermal/thermal_zone{zid}/emul_temp').read_text().strip(), '25000')
        for zid in (46, 56, 64, 65):
            self.assertEqual((self.root/f'sys/class/thermal/thermal_zone{zid}/emul_temp').read_text().strip(), '0')
        # Dropping nolimit must automatically clear OD-extra emul_temp entries.
        self.assertEqual(self.run_sh('webroot/control.sh', 'set', 'nolimit', '0'), 'ok:0')
        for zid in (35, 37, 39):
            self.assertEqual((self.root/f'sys/class/thermal/thermal_zone{zid}/emul_temp').read_text().strip(), '0')
        self.assertEqual(self.run_sh('webroot/control.sh', 'set', 'spoof', 'off'), 'ok:off')

    def test_upgrade_from_legacy_keeps_enabled(self):
        old='data/adb/modules/pianomax/'
        self.put(old+'module.prop','id=pianomax\nversion=v1.0.0-beta.14\nversionCode=16\n')
        self.put(old+'.profile','均衡')
        self.put(old+'restore.sh','#!/bin/sh\ntouch "'+self.root.as_posix()+'/data/adb/modules/.pianomax_off"\nexit 0\n')
        (self.root/(old+'restore.sh')).chmod(0o755)
        self.install()
        self.assertFalse((self.root/'data/adb/modules/.pianomax_off').exists())

    def stub(self, name, body):
        self.put("bin/"+name, "#!/bin/sh\n"+body).chmod(0o755)

    def test_bus_caps_follow_profile_then_restore(self):
        paths = [self.put('sys/devices/system/cpu/bus_dcvs/'+d+'/soc:qcom,memlat:'+d.lower()+':prime/max_freq',v)
                 for d,v in [('DDR',4761000),('LLCC',1211000)]]
        for profile, want in [('powersave',[1555000,600000]),('balanced',[3187000,933000]),
                              ('performance',[3686000,1066000]),('extreme',[4761000,1211000]),
                              ('performance',[3686000,1066000])]:
            self.run_sh('profile.sh',profile)
            self.assertEqual([int(n.read_text()) for n in paths],want)
        self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        self.assertEqual([int(n.read_text()) for n in paths],[4761000,1211000])

    def test_uninstall_restore_integrity(self):
        self.stub("pm","exit 1")
        self.stub("nohup","exit 0")
        dest = self.root/self.table
        back = self.root/'data/adb/.pianomax/thermal'
        stock = dest.read_bytes()
        mod = (self.mod/'thermal/overdrive/thermal-normal.conf').read_bytes()
        self.run_sh(None,'. ./lib/thermal.sh; pm_thermal_capture && pm_backup_complete')
        saved = back/dest.name
        for case in ('foreign','missing','corrupt','copy_error','ok'):
            with self.subTest(case=case):
                dest.write_bytes(b'changed-by-system' if case=='foreign' else mod)
                saved.write_bytes(b'corrupt' if case=='corrupt' else stock)
                if case=='missing': saved.unlink()
                if case=='copy_error': self.stub('cp','exit 1')
                initial = dest.read_bytes()
                result = subprocess.run([SH,'uninstall.sh'],cwd=self.mod,env=self.env,capture_output=True,timeout=25)
                if case=='copy_error': (self.root/'bin/cp').unlink()
                if case=='ok':
                    self.assertEqual(result.returncode,0,result.stderr)
                    self.assertFalse(back.exists())
                    self.assertEqual(dest.read_bytes(),stock)
                else:
                    self.assertNotEqual(result.returncode,0)
                    self.assertTrue((back/'manifest.v2').exists())
                    self.assertEqual(dest.read_bytes(),initial)

    def test_uninstall_settings_require_readback(self):
        self.stub('pm','case "$1" in list) echo package:android;; path) [ "$2" = android ];; *) exit 1;; esac')
        self.stub('getprop','case "$1" in ro.product.device) echo piano;; sys.boot_completed) echo 1;; esac')
        f = self.put('data/adb/.pianomax/secure.user_refresh_rate',90)
        pending = self.root/'data/adb/.pianomax/uninstall_pending'
        incomplete = self.root/'data/adb/.pianomax/uninstall_incomplete'
        for code in ('exit 1','echo 144','echo 90'):
            self.stub('settings',code)
            self.run_sh('uninstall.sh',ok=(code=='echo 90'))
            self.assertEqual(f.exists(),code!='echo 90')
            self.assertFalse(pending.exists())
            self.assertEqual(incomplete.exists(),code!='echo 90')

    def test_action_never_toggles_power_on_error(self):
        self.stub('am','exit 1')
        self.put('module/tune.sh','touch "$FIXTURE/toggled"')
        for code in ('exit 1','exit 0'):
            self.stub('pm',code)
            self.run_sh('action.sh',ok=False)
            self.assertFalse((self.root/'toggled').exists())

    def test_opt_out_and_cooling_latch(self):
        self.run_sh('profile.sh','overdrive')
        self.wait_for('.state','nolimit|')
        self.assertEqual(self.run_sh('webroot/control.sh','set','nolimit','0'),'ok:0')
        self.assertEqual(self.run_sh('profile.sh','overdrive'),'ok:unchanged')
        self.assertEqual((self.mod/'.nolimit').read_text().strip(),'0')
        self.run_sh('tune.sh','off')
        self.put('module/.tripped','skin')
        self.assertEqual(self.run_sh('profile.sh','overdrive',ok=False),'err:cooling')
        self.assertTrue((self.mod/'.tripped').exists())

    def test_cooler_preflight_no_partial_lock(self):
        self.put('module/.cooler_optout', '')
        self.prepare_cooler()
        (self.root/'sys/class/kgsl/kgsl-3d0/wake_timeout').unlink()
        self.assertEqual(self.run_sh('webroot/control.sh','set','cooler_lock','1',ok=False),'err:cooler_verify')
        self.assertFalse((self.mod/'.cooler_lock').exists())
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(),'1152000')

    def test_cooler_partial_write_restores_stock(self):
        self.put('module/.cooler_optout', '')
        self.prepare_cooler()
        script = self.mod/'webroot/control.sh'
        src = script.read_text()
        self.assertIn('pm_cooler_result 1',src)
        script.write_text(src.replace('pm_cooler_result 1','PM_FAILS=1; pm_cooler_result 1'))
        self.assertEqual(self.run_sh('webroot/control.sh','set','cooler_lock','1',ok=False),'err:cooler_restored')
        self.assertFalse((self.mod/'.cooler_lock').exists())
        self.assertFalse((self.mod/'.restore_pending').exists())
        self.assertTrue((self.root/'data/adb/modules/.pianomax_off').exists())
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(),'556800')
        self.assertEqual((self.root/'sys/class/kgsl/kgsl-3d0/ifpc').read_text().strip(),'1')

    def test_newer_apk_and_pending_cleanup_block_install(self):
        for code in (25,36):
            self.stub('dumpsys','echo "versionCode=%d minSdk=33"'%code)
            self.assertIn('Companion app is newer',self.install(ok=False))
        self.stub('dumpsys','echo "versionCode=17 minSdk=33"')
        self.stub('sleep','exit 0')
        for marker in ('uninstall_pending','uninstall_incomplete'):
            f=self.put('data/adb/.pianomax/'+marker,'1')
            self.assertIn('Previous',self.install(ok=False))
            f.unlink()
        self.install()

    def test_cooler_release_then_off(self):
        for cluster in ('0','6'):
            self.put(self.cpu+cluster+'/scaling_available_governors',
                     'walt conservative powersave performance schedutil')
        self.prepare_cooler()
        self.assertEqual((self.mod/'.cooler_lock').read_text().strip(), '1')
        self.assertEqual(self.run_sh('webroot/control.sh','set','cooler_lock','0'),'ok:0')
        self.assertTrue((self.mod/'.cooler_optout').exists())
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(),'1152000')
        self.assertEqual(self.run_sh('webroot/control.sh','set','cooler_lock','1'),'ok:1')
        self.assertFalse((self.mod/'.cooler_optout').exists())
        self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(),'556800')

    def test_cooler_release_without_governors_falls_back(self):
        self.prepare_cooler()
        self.assertEqual((self.mod/'.cooler_lock').read_text().strip(), '1')
        self.assertEqual(self.run_sh('webroot/control.sh','set','cooler_lock','0',ok=False),'err:cooler_restored')
        self.assertTrue((self.root/'data/adb/modules/.pianomax_off').exists())
        self.assertFalse((self.mod/'.cooler_lock').exists())
        self.assertEqual((self.root/(self.cpu+'0/scaling_governor')).read_text().strip(),'walt')

    def test_cooler_bad_readback_triggers_rollback(self):
        self.put('module/.cooler_optout', '')
        self.prepare_cooler()
        self.stub('getprop','case "$1" in ro.product.device) echo piano;; ro.build.version.incremental) echo OS3.0.309.0.WPYCNXM;; init.svc.*) echo running;; esac')
        self.assertEqual(self.run_sh('webroot/control.sh','set','cooler_lock','1',ok=False),'err:cooler_restored')
        self.assertFalse((self.mod/'.cooler_lock').exists())
        self.assertIn('poweropt=running',self.log())
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(),'556800')

    def test_late_cleanup_retries_setting(self):
        p=self.root/'data/adb/.pianomax'
        marker=self.put('data/adb/.pianomax/uninstall_pending','1')
        saved=self.put('data/adb/.pianomax/secure.user_refresh_rate','90')
        self.stub('pm','case "$1" in list) echo package:android;; path) [ "$2" = android ];; *) exit 1;; esac')
        self.stub('getprop','echo 1')
        self.stub('sleep','exit 0')
        self.stub('settings','if [ "$1" = get ]; then if [ -f "$FIXTURE/retried" ]; then echo 90; else touch "$FIXTURE/retried"; echo 144; fi; fi')
        self.run_sh('uninstall.sh','--late',str(p))
        self.assertTrue((self.root/'retried').exists())
        self.assertFalse(marker.exists())
        self.assertFalse(saved.exists())

    def test_late_cleanup_timeout_clears_pending(self):
        p=self.root/'data/adb/.pianomax'
        marker=self.put('data/adb/.pianomax/uninstall_pending','1')
        saved=self.put('data/adb/.pianomax/secure.user_refresh_rate','90')
        self.stub('pm','case "$1" in list) echo package:android;; path) [ "$2" = android ];; *) exit 1;; esac')
        self.stub('getprop','echo 1')
        self.stub('sleep','exit 0')
        self.stub('settings','if [ "$1" = get ]; then echo 144; fi')
        self.run_sh('uninstall.sh','--late',str(p),ok=False)
        self.assertFalse(marker.exists())
        self.assertTrue((p/'uninstall_incomplete').exists())
        self.assertTrue(saved.exists())

    def test_cooler_release_tolerates_touch_boost(self):
        for cluster in ('0','6'):
            self.put(self.cpu+cluster+'/scaling_available_governors',
                     'walt conservative powersave performance schedutil')
        self.prepare_cooler()
        self.assertEqual((self.mod/'.cooler_lock').read_text().strip(), '1')
        # Simulate Perf HAL raising min_freq and GPU min_pwrlevel during release readback.
        script = self.mod/'webroot/control.sh'
        src = script.read_text()
        self.assertIn('pm_cooler_result 0', src)
        boost_inject = (
            'echo 3532800 > "$CFG/policy0/scaling_min_freq"; '
            'echo 4320000 > "$CFG/policy6/scaling_min_freq"; '
            'echo 5 > "$GPU/min_pwrlevel"; pm_cooler_result 0'
        )
        script.write_text(src.replace('pm_cooler_result 0', boost_inject))
        self.assertEqual(self.run_sh('webroot/control.sh', 'set', 'cooler_lock', '0'), 'ok:0')
        self.assertFalse((self.root/'data/adb/modules/.pianomax_off').exists())
        self.assertTrue((self.mod/'.cooler_optout').exists())

    def test_restore_upmigrate_lowers_downmigrate_first(self):
        up = self.put('proc/sys/walt/sched_upmigrate', 35)
        dn = self.put('proc/sys/walt/sched_downmigrate', 25)
        self.run_sh(None, '. ./lib/apply.sh; pm_remember "$FIXTURE/proc/sys/walt/sched_upmigrate"')
        up.write_text('25\n')
        dn.write_text('85\n')
        self.assertEqual(self.run_sh('tune.sh', 'off'), 'ok:off')
        self.assertEqual(up.read_text().strip(), '35')
        self.assertEqual(dn.read_text().strip(), '35')
        snap = self.root / ('dev/.pianomax-values' + up.as_posix())
        self.assertFalse(snap.exists())

    def test_export_reads_proc_sys_and_redacts_cleanly(self):
        self.put('proc/sys/vm/min_free_kbytes', '32768')
        self.put('proc/sys/walt/sched_upmigrate', '25')
        self.put('module/pianomax.log', '01-01 00:00:00 N ui test version=S-1.2.3.4 host=192.168.1.50,10.0.0.1 cpuctl.top-app.cpu.uclamp.min=max\n')
        exp = Path(self.run_sh('webroot/control.sh', 'export_log')[3:])
        txt = exp.read_text()
        self.assertIn('vm.min_free_kbytes=32768', txt)
        self.assertIn('walt.sched_upmigrate=25', txt)
        self.assertIn('cpuctl.top-app.cpu.uclamp.min=max', txt)
        self.assertNotIn('top-<pkg>', txt)
        self.assertIn('version=S-1.2.3.4', txt)
        self.assertNotIn('192.168.1.50', txt)
        self.assertIn('host=<ip>,<ip>', txt)
        self.assertIn('.cooler_lock=', txt)
        self.assertIn('.bgsync_state=', txt)

    def start_profile(self, key):
        # The minimal fixture omits optional device nodes. Check the applied state as well.
        self.assertRegex(self.run_sh('profile.sh', key), r'^(ok:on|warn:partial:[0-9]+)$')
        self.wait_for('.state', 'on|')
        self.assertEqual((self.mod/'.profile').read_text().strip(),
                         {'balanced': '均衡', 'performance': '性能'}[key])

    def test_set_ddr_llcc_raises_bus_caps(self):
        for dom, lo, hi in [('DDR', 547000, 4761000), ('LLCC', 350000, 1211000)]:
            base = f'sys/devices/system/cpu/bus_dcvs/{dom}/soc:qcom,memlat:{dom.lower()}:prime/'
            self.put(base+'min_freq', lo)
            self.put(base+'max_freq', hi)
        self.start_profile('balanced')
        ddr_min = self.root / 'sys/devices/system/cpu/bus_dcvs/DDR/soc:qcom,memlat:ddr:prime/min_freq'
        ddr_max = self.root / 'sys/devices/system/cpu/bus_dcvs/DDR/soc:qcom,memlat:ddr:prime/max_freq'
        llcc_min = self.root / 'sys/devices/system/cpu/bus_dcvs/LLCC/soc:qcom,memlat:llcc:prime/min_freq'
        llcc_max = self.root / 'sys/devices/system/cpu/bus_dcvs/LLCC/soc:qcom,memlat:llcc:prime/max_freq'
        self.assertEqual(ddr_max.read_text().strip(), '3187000')
        self.assertEqual(llcc_max.read_text().strip(), '933000')
        self.assertEqual(self.run_sh('webroot/control.sh', 'set', 'ddr', '4761000'), 'ok:4761000')
        self.assertEqual(self.run_sh('webroot/control.sh', 'set', 'llcc', '1211000'), 'ok:1211000')
        self.assertEqual(ddr_max.read_text().strip(), '4761000')
        self.assertEqual(ddr_min.read_text().strip(), '4761000')
        self.assertEqual(llcc_max.read_text().strip(), '1211000')
        self.assertEqual(llcc_min.read_text().strip(), '1211000')

    def test_zones_off_from_overdrive_unseals_and_clears_nolimit(self):
        self.run_sh('profile.sh', 'overdrive')
        self.wait_for('.state', 'nolimit|')
        sconfig = self.put('sys/devices/virtual/thermal/thermal_message/sconfig', 0)
        sconfig.chmod(0o444)
        od_mode = self.root / ('dev/.pianomax-values/od_modes' + sconfig.as_posix())
        od_mode.parent.mkdir(parents=True, exist_ok=True)
        od_mode.write_text('664\n')
        self.assertEqual(self.run_sh('webroot/control.sh', 'set', 'zones', 'off'), 'ok:off')
        self.assertFalse((self.mod / '.nolimit').exists())
        self.assertFalse(od_mode.exists())
        self.assertEqual(sconfig.stat().st_mode & 0o777, 0o664)

    def test_control_set_bumps_switch_gen(self):
        self.start_profile('balanced')
        gen_file = self.mod / '.switch_gen'
        bg_file = self.mod / '.bgsync_state'
        gen_file.write_text('5\n')
        bg_file.write_text('pending:5\n')
        self.assertEqual(self.run_sh('webroot/control.sh', 'set', 'gpu_lvl', '2'), 'ok:2')
        self.assertEqual(gen_file.read_text().strip(), '6')
        self.assertFalse(bg_file.exists())

    def test_cooler_lock_resets_custom_gpu_lvl(self):
        self.put('module/.cooler_optout', '')
        self.prepare_cooler()
        self.assertEqual(self.run_sh('webroot/control.sh', 'set', 'gpu_lvl', '2'), 'ok:2')
        self.assertEqual((self.mod / '.gpu').read_text().strip(), '2')
        self.assertEqual(self.run_sh('webroot/control.sh', 'set', 'cooler_lock', '1'), 'ok:1')
        self.assertEqual((self.mod / '.gpu').read_text().strip(), '0')
        self.assertEqual((self.root / 'sys/class/kgsl/kgsl-3d0/max_pwrlevel').read_text().strip(), '0')
        self.assertFalse((self.root / 'data/adb/modules/.pianomax_off').exists())

    def test_status_exposes_cooler_optout_and_ext_lock_444(self):
        self.start_profile('balanced')
        self.put('module/.cooler_optout', '')
        self.put('module/pianomax.log', '12-27 11:29:41 D guard policy_retry path=/sys/x rc=0 restored_mode=444\n')
        st = self.run_sh('status.sh', 'full')
        self.assertIn('cooler_optout=1', st.splitlines())
        self.assertIn('ext_lock_444=1', st.splitlines())

    def test_hot_allows_conservative_changes_without_stage(self):
        self.start_profile('performance')
        # Simulate hot cpu zone without guard having entered .stage yet.
        self.put('sys/class/thermal/thermal_zone1/temp', '112000')
        self.assertEqual(self.run_sh('webroot/control.sh', 'set', 'cpu_max0', '2400000'), 'ok:2400000')
        self.assertEqual(self.run_sh('webroot/control.sh', 'set', 'cpuidle', '0'), 'ok:0')
        self.assertEqual(self.run_sh('webroot/control.sh', 'set', 'cpu_max0', '3321600', ok=False), 'err:cooling')

    def cleanup_fixture(self):
        self.put('proc/sys/kernel/random/boot_id','11111111-1111-4111-8111-111111111111')
        self.stub('getprop','case "$1" in ro.product.device) echo piano;; sys.boot_completed) echo 1;; esac')
        self.stub('pm','case "$1" in list) echo package:android;; path) [ "$2" = android ];; *) exit 1;; esac')
        self.stub('sleep','echo "$1" >> "$FIXTURE/waits"')
        self.put('data/adb/.pianomax/uninstall_pending','boot=22222222-2222-4222-8222-222222222222')
        return self.root/'data/adb/.pianomax'

    def test_installer_resumes_when_old_worker_finishes(self):
        p = self.cleanup_fixture()
        (p/'uninstall_pending').write_text('')
        self.stub('sleep','rm "$FIXTURE/data/adb/.pianomax/uninstall_pending"')
        self.install()
        self.assertFalse((p/'uninstall_pending').exists())
        self.assertEqual((self.mod/'.profile').read_text().strip(),'均衡')

    def test_installer_observes_failure_at_last_tick(self):
        p = self.cleanup_fixture()
        (p/'uninstall_pending').write_text('')
        self.stub('sleep','''echo "$1" >> "$FIXTURE/waits"
if [ "$(wc -l < "$FIXTURE/waits")" -eq 15 ]; then
    echo thermal > "$FIXTURE/data/adb/.pianomax/uninstall_incomplete"
    rm "$FIXTURE/data/adb/.pianomax/uninstall_pending"
fi''')
        self.assertIn('Previous uninstall incomplete',self.install(ok=False))
        self.assertEqual((p/'uninstall_incomplete').read_text().strip(),'thermal')
        self.assertFalse((self.mod/'.profile').exists())

    def test_unknown_and_current_boot_markers_time_out_intact(self):
        p = self.cleanup_fixture()
        m = p/'uninstall_pending'
        self.stub('pgrep','exit 0')
        for val in ('', 'boot=broken', 'boot=11111111-1111-4111-8111-111111111111'):
            m.write_text(val)
            self.assertIn('Previous cleanup pending', self.install(ok=False))
            self.assertEqual(m.read_text(),val)
            self.assertEqual((self.root/'waits').read_text().splitlines(),['1']*15)
            (self.root/'waits').unlink()
        self.assertFalse((self.mod/'.profile').exists())

    def test_known_previous_boot_snapshots_are_verified(self):
        p=self.cleanup_fixture()
        for key,val in [('secure.user_refresh_rate','120'),('secure.miui_refresh_rate','120'),
                        ('secure.speed_mode_enable','0'),('system.min_refresh_rate','null'),
                        ('system.peak_refresh_rate','120.0'),('global.watchdog_timeout_millis','60000')]:
            self.put('data/adb/.pianomax/'+key,val)
        self.install()
        self.assertFalse((p/'uninstall_pending').exists())
        self.assertEqual((self.root/'miui_refresh_rate').read_text().strip(),'120')
        self.assertEqual((self.root/'watchdog_timeout_millis').read_text().strip(),'60000')
        self.assertFalse((self.root/'min_refresh_rate').exists())

    def test_failed_recovery_is_retryable(self):
        p=self.cleanup_fixture()
        snap=self.put('data/adb/.pianomax/secure.user_refresh_rate','120')
        self.stub('settings','if [ "$1" = get ]; then echo 90; fi')
        self.assertIn('校验失败',self.install(ok=False))
        self.assertTrue(snap.exists())
        self.assertTrue((p/'uninstall_pending').exists())
        self.assertTrue((p/'uninstall.log').exists())
        self.stub('settings','echo 120')
        self.install()
        self.assertFalse((p/'uninstall_pending').exists())
        self.assertFalse((p/'uninstall.log').exists())

    def test_remove_rechecks_both_refresh_settings_after_reboot(self):
        p=self.cleanup_fixture()
        # Route cmd settings through the same stateful fake as the late worker.
        self.stub('cmd','[ "$1" = settings ] || exit 1; shift; exec settings "$@"')
        (self.mod/'remove').touch()
        for k in ('user_refresh_rate','miui_refresh_rate'):
            self.put('data/adb/.pianomax/secure.'+k,120)
            self.put(k,90)
        self.run_sh(None, 'pm_restore_settings')
        for k in ('user_refresh_rate','miui_refresh_rate'):
            self.assertEqual((self.root/k).read_text().strip(),'120')
            self.assertTrue((p/('secure.'+k)).exists())
        self.put('miui_refresh_rate',90)
        self.run_sh('uninstall.sh','--late',str(p))
        self.assertEqual((self.root/'miui_refresh_rate').read_text().strip(),'120')
        self.assertFalse((p/'uninstall_pending').exists())
        self.assertFalse(list(p.glob('secure.*')))

    def test_current_boot_requires_dead_worker(self):
        p=self.cleanup_fixture()
        (p/'uninstall_pending').write_text('boot=11111111-1111-4111-8111-111111111111')
        self.put('data/adb/.pianomax/uninstall_worker','1')
        self.stub('pgrep','exit 1')
        self.assertIn('Previous cleanup pending',self.install(ok=False))
        self.put('data/adb/.pianomax/uninstall_worker','99999999')
        self.install()
        self.assertFalse((p/'uninstall_worker').exists())
        self.assertFalse((p/'uninstall_pending').exists())

    def test_verified_previous_boot_marker_is_retired(self):
        p = self.cleanup_fixture()
        other=self.put('data/adb/.pianomax/backup_scene_global.xml','untouched')
        self.install()
        self.assertFalse((p/'uninstall_pending').exists())
        self.assertFalse((self.root/'waits').exists())
        self.assertEqual(other.read_text().strip(),'untouched')

    def test_old_marker_cannot_override_remaining_work(self):
        p = self.cleanup_fixture()
        for item in ('.pianomax/thermal/manifest.v2','.pianomax/secure.rate',
                     '.pianomax/global.rate','.pianomax/system.rate','.pianomax/joyose_disabled',
                     'modules/pianomax/module.prop','modules/.pianomax_off'):
            f = self.put('data/adb/'+item,'untouched')
            self.assertIn('Previous cleanup pending',self.install(ok=False))
            self.assertEqual(f.read_text().strip(),'untouched')
            self.assertTrue((p/'uninstall_pending').exists())
            f.unlink()
            if item.endswith('manifest.v2'): f.parent.rmdir()

    def test_old_marker_requires_package_manager_confirmation(self):
        p = self.cleanup_fixture()
        for cmd in ('exit 1','echo Error','echo package:android; echo package:com.pianomax.app'):
            self.stub('pm',cmd)
            self.assertIn('Previous cleanup pending',self.install(ok=False))
            self.assertTrue((p/'uninstall_pending').exists())
        self.assertFalse((self.mod/'.profile').exists())

    def test_late_cleanup_preserves_thermal_failure(self):
        p = self.cleanup_fixture()
        failure=self.put('data/adb/.pianomax/uninstall_incomplete','thermal')
        self.run_sh('uninstall.sh','--late',str(p))
        self.assertFalse((p/'uninstall_pending').exists())
        self.assertEqual(failure.read_text().strip(),'thermal')
        self.assertIn('Previous uninstall incomplete',self.install(ok=False))

    def test_late_timeout_preserves_existing_failure(self):
        p = self.cleanup_fixture()
        failure=self.put('data/adb/.pianomax/uninstall_incomplete','thermal')
        self.stub('getprop','echo 0')
        self.run_sh('uninstall.sh','--late',str(p),ok=False)
        self.assertEqual(failure.read_text().strip(),'thermal')
        self.assertFalse((p/'uninstall_pending').exists())
        waits=list(map(int,(self.root/'waits').read_text().splitlines()))
        self.assertEqual(sum(waits),300)
        self.assertEqual(waits[:15],[1]*15)

    def test_deferred_uninstall_records_boot(self):
        p = self.cleanup_fixture()
        self.stub('getprop','case "$1" in ro.product.device) echo piano;; esac')
        self.stub('nohup','exit 0')
        self.run_sh('uninstall.sh')
        self.assertEqual((p/'uninstall_pending').read_text().strip(),'boot=11111111-1111-4111-8111-111111111111')


if __name__ == '__main__':
    unittest.main(verbosity=2)
