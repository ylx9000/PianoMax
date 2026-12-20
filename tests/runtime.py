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
        shutil.copytree(ROOT/'module',self.mod,ignore=shutil.ignore_patterns('.*','*.log'))
        for path in self.mod.rglob('*.sh'):
            s=path.read_text()
            s=re.sub(r'(?<![\w}])/(sys/|dev/\.pianomax|dev/cpuctl/|dev/cpuset/|proc/sys/|data/|odm/)',str(self.root)+r'/\1',s)
            s=s.replace('echo $$ > '+str(self.root)+'/sys/fs/cgroup/cgroup.procs','true')
            # A standalone BusyBox shell may prefer its own chown over PATH.
            s=s.replace('chown root:system', '"$FIXTURE/bin/chown" root:system')
            # BusyBox standalone ash resolves its pidof applet before the fixture's PATH.
            s=s.replace('pidof mi_thermald', '"$FIXTURE/bin/pidof" mi_thermald')
            path.write_text(s)
        bin=self.root/'bin'
        bin.mkdir()
        self.env=dict(PATH=str(bin)+':/usr/bin:/bin',FIXTURE=str(self.root))
        (bin/'sh').symlink_to(shutil.which(SH))
        for exe,body in {
           'getprop': 'case "$1" in ro.product.device) echo piano;; ro.build.version.incremental) echo OS3.0.309.0.WPYCNXM;; init.svc.mi_thermald) echo running;; esac',
           'setprop': 'echo updated >> "$FIXTURE/data/vendor/thermal/decrypt.txt"',
           'settings': 'case "$1" in get) cat "$FIXTURE/$3" 2>/dev/null || echo null;; put) echo "$4" > "$FIXTURE/$3";; delete) rm -f "$FIXTURE/$3";; esac',
           'pidof':'exit 1','chown':'exit 0','start':'exit 0','stop':'exit 0','chattr':'exit 0',
           'restorecon':'exit 0','cmd':'exit 0','dumpsys':'echo IsStatusOverride:false'
        }.items():
            f=bin/exe
            f.write_text('#!/bin/sh\n'+body+'\n')
            f.chmod(0o755)
        self.put('data/adb/modules/test','')
        for i,kind in [(1,'cpu0'),(8,'cpu1'),(23,'gpu'),(57,'quiet_therm'),(33,'unknown'),(35,'battery')]:
            for key,value in [('temp',42000),('type',kind),('mode','enabled')]:
                self.put('sys/class/thermal/thermal_zone%d/%s'%(i,key),value)
        self.cpu='sys/devices/system/cpu/cpufreq/policy'
        for i,m,mn in [(0,3532800,556800),(6,4320000,1017600)]:
            for key,val in [('scaling_max_freq',m),('scaling_min_freq',mn),('scaling_cur_freq',123456),('cpuinfo_max_freq',m),('scaling_governor','walt'),('scaling_available_frequencies','1200000 1555200 1958400 2400000 2841600 3072000 3513600 3532800 3993600 4320000')]:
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

    def test_decisions(self):
        self.run_sh(None, """
        NOLIMIT=1; STAGE=0; VALID=0; TC=120000; TS=90000; TRIPC=115000; TRIPS=85000
        pm_decide; [ "$DECISION" = restore ] || exit 1
        NOLIMIT=0; VALID=1; STAGE=0; TC=106000; TS=40000; TRIPC=105000; TRIPS=60000; PM_NOW=100
        pm_decide; [ "$DECISION" = down ] || exit 2
        STAGE=1; LAST_CHANGE=1; COOL_SINCE=""; TC=95000; TS=40000; PM_NOW=200; pm_decide
        [ "$DECISION" = hold ] || exit 3
        PM_NOW=220; pm_decide; [ "$DECISION" = recover ] || exit 4
        pm_zone_spoofable 10 unknown && exit 5
        pm_zone_spoofable 10 "" && exit 6
        pm_zone_spoofable 57 cpu0 && exit 7
        exit 0
        """)

    def test_default_balanced(self):
        self.run_sh('tune.sh','on')
        self.wait_for('.state','on|')
        self.assertEqual((self.mod/'.profile').read_text().strip(),'均衡')
        self.assertEqual((self.root/self.table).read_text(),'user\n')
        self.assertFalse((self.mod/'.nolimit').exists())

    def test_explicit_overdrive_and_multi_scene_swap(self):
        self.put('module/.profile','狂暴')
        self.assertRegex(self.run_sh('tune.sh','on'),r'^(ok:on|warn:partial)')
        self.wait_for('.state','nolimit|')
        self.assertEqual((self.mod/'.profile').read_text().strip(),'狂暴')
        od_bytes=(self.mod/'thermal/overdrive/thermal-normal.conf').read_bytes()
        for scene in ('thermal-normal.conf','thermal-cgame.conf','thermal-yuanshen.conf','thermal-highfps.conf'):
            self.assertEqual((self.root/'data/vendor/thermal/config'/scene).read_bytes(),od_bytes)
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(),'3532800')
        self.assertEqual((self.root/(self.cpu+'6/scaling_min_freq')).read_text().strip(),'4320000')
        self.assertEqual((self.root/'sys/class/kgsl/kgsl-3d0/min_pwrlevel').read_text().strip(),'0')
        # Simulate external throttle and verify active repin pushes back up and clears GPU latch.
        self.put(self.cpu+'6/scaling_max_freq',2400000)
        self.put('sys/class/kgsl/kgsl-3d0/thermal_pwrlevel',4)
        self.put('sys/class/thermal/cooling_device37/cur_state',4)
        time.sleep(2.2)
        self.assertEqual((self.root/(self.cpu+'6/scaling_max_freq')).read_text().strip(),'4320000')
        self.assertEqual((self.root/'sys/class/thermal/cooling_device37/cur_state').read_text().strip(),'0')
        # Full revert restores original normal table and removes added scenes.
        self.put('data/vendor/thermal/config/new.conf','independent')
        self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        self.assertEqual((self.root/self.table).read_text(),'user\n')
        self.assertFalse((self.root/'data/vendor/thermal/config/thermal-cgame.conf').exists())
        self.assertTrue((self.root/'data/vendor/thermal/config/new.conf').exists())
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(),'556800')
        self.assertEqual((self.root/(self.cpu+'6/scaling_min_freq')).read_text().strip(),'1017600')

    def test_invalid_sensor_or_overheat_requires_restoration(self):
        self.put('module/.profile','狂暴')
        self.run_sh('tune.sh','on')
        self.wait_for('.state','nolimit|')
        self.put('sys/class/thermal/thermal_zone1/temp',125000)
        self.wait_for('.state','tripped silicon')
        self.assertEqual((self.root/self.table).read_text(),'user\n')

    def test_backoff_and_clear_trip(self):
        self.run_sh('profile.sh','balanced')
        self.run_sh('tune.sh','on')
        self.wait_for('.state','on|')
        self.put('sys/class/thermal/thermal_zone1/temp',100500)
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
        self.assertEqual((self.root/self.table).read_bytes(),(self.mod/'thermal/performance/thermal-normal.conf').read_bytes())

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
        self.run_sh(None, """
            n="$CFG/policy0/scaling_max_freq"
            pm_write_cap "$n" 3532800 && [ "$(cat "$n")" = 3532800 ] || exit 1
            echo 1200000 > "$n"
            pm_write_cap "$n" 3532800 && [ "$(cat "$n")" = 3532800 ] || exit 2
            pm_restore_cap "$n" && [ "$(cat "$n")" = 1555200 ] || exit 3
        """)
        self.assertEqual(int(p0.read_text()),1555200)

    def test_extreme_keeps_fuse_vs_overdrive(self):
        self.run_sh('profile.sh','extreme')
        self.wait_for('.state','on|')
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(),'2400000')
        self.assertEqual((self.root/(self.cpu+'6/scaling_min_freq')).read_text().strip(),'2841600')
        self.assertEqual((self.root/'sys/class/kgsl/kgsl-3d0/min_pwrlevel').read_text().strip(),'3')
        self.assertEqual((self.root/self.table).read_bytes(),(self.mod/'thermal/extreme/thermal-normal.conf').read_bytes())
        self.put('sys/class/thermal/thermal_zone1/temp',112500)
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
        self.assertTrue((self.mod/'disable').exists())
        self.assertFalse((self.mod/'.boot_probe').exists())

    def test_sm8750p_real_zone_names_and_clean_opt_fail(self):
        shutil.rmtree(self.root/'sys/class/thermal')
        for zid, typ, tmp in [
            (38,'cpu-0-0-0',62000),(39,'cpu-0-1-0',63000),(40,'cpu-1-0-0',64000),
            (41,'cpuss-0-0',65000),(44,'gpuss-0',58000),(45,'gpuss-1',57000),
            (57,'pm8550-bcl-lvl0',14792),(86,'quiet_therm',34500),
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
        pm_wr_opt "$FIXTURE/sys/test_ro/ro_node" 0
        [ ! -e "$PM_SAVED$FIXTURE/sys/test_ro/ro_node" ] || exit 14
        exit 0
        """)

    def test_lock(self):
        (self.mod/'.writer').symlink_to(str(os.getpid()))
        self.assertEqual(self.run_sh('profile.sh','overdrive',ok=False),'err:busy')

    def test_overdrive_to_performance_clears_pins_and_keeps_llcc_cap(self):
        self.put('module/.profile','狂暴')
        dtj = self.put('sys/devices/virtual/thermal/thermal_message/dynamic_tj', 95000)
        thr = self.put('sys/class/kgsl/kgsl-3d0/throttling', 1)
        os.chmod(thr, 0o644)
        self.put('sys/devices/system/cpu/bus_dcvs/LLCC/hw_max_freq', 1211000)
        self.put('sys/devices/system/cpu/bus_dcvs/LLCC/240b3400.qcom,bwmon-llcc-gold/max_freq', 1211000)
        self.put('sys/devices/system/cpu/bus_dcvs/LLCC/240b3400.qcom,bwmon-llcc-gold/min_freq', 350000)
        self.put('sys/devices/system/cpu/bus_dcvs/LLCC/240b7400.qcom,bwmon-llcc-prime/max_freq', 1211000)
        self.put('sys/devices/system/cpu/bus_dcvs/LLCC/240b7400.qcom,bwmon-llcc-prime/min_freq', 350000)
        self.run_sh('tune.sh', 'on')
        self.wait_for('.state', 'nolimit|')
        self.assertEqual(dtj.read_text().strip(), '1105105')
        self.assertEqual(thr.read_text().strip(), '0')
        self.assertEqual(oct(thr.stat().st_mode & 0o777), '0o444')
        self.run_sh('profile.sh', 'performance')
        self.wait_for('.state', 'on|')
        self.assertEqual(dtj.read_text().strip(), '95000')
        self.assertEqual(thr.read_text().strip(), '1')
        self.assertEqual(oct(thr.stat().st_mode & 0o777), '0o644')
        llcc_max = (self.root/'sys/devices/system/cpu/bus_dcvs/LLCC/240b3400.qcom,bwmon-llcc-gold/max_freq').read_text().strip()
        self.assertEqual(llcc_max, '1066000')

    def test_backoff_lowers_pinned_min_freq_and_restores_on_recover(self):
        # Put a real min<=max check is simulated by verifying guard lowers scaling_min_freq before scaling_max_freq.
        self.run_sh('profile.sh', 'extreme')
        self.wait_for('.state', 'on|')
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(), '2400000')
        self.assertEqual((self.root/(self.cpu+'6/scaling_min_freq')).read_text().strip(), '2841600')
        # Set cpu0 min floor higher than 88% backoff ceiling (3532800 * 88% = 3108864 -> 3072000).
        self.run_sh('webroot/control.sh', 'set', 'cpu_min0', '3532800')
        self.put('sys/class/thermal/thermal_zone1/temp', 112500)
        self.wait_for('.state', 'backoff 1')
        self.assertLessEqual(int((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip()), 3072000)
        self.assertLessEqual(int((self.root/(self.cpu+'0/scaling_max_freq')).read_text().strip()), 3072000)
        self.assertFalse((self.mod/'.tripped').exists())

    def test_status_full_no_duplicate_gpu_minp(self):
        out = self.run_sh('status.sh', 'full')
        keys = [line.split('=', 1)[0] for line in out.splitlines() if '=' in line]
        self.assertEqual(keys.count('p_gpu_minp'), 1)

    def test_thermal_reload_via_pid_without_decrypt(self):
        self.put('module/.profile','狂暴')
        (self.root/'data/vendor/thermal/decrypt.txt').unlink(missing_ok=True)
        pidfile = self.root/'thermald.pid'
        pidfile.write_text('1001\n')
        pidof = self.root/'bin/pidof'
        pidof.write_text('#!/bin/sh\n[ "$1" = mi_thermald ] && cat "$FIXTURE/thermald.pid"\n')
        pidof.chmod(0o755)
        setprop = self.root/'bin/setprop'
        setprop.write_text('#!/bin/sh\np=$(cat "$FIXTURE/thermald.pid" 2>/dev/null || echo 1000)\necho $((p + 1)) > "$FIXTURE/thermald.pid"\n')
        setprop.chmod(0o755)
        self.assertRegex(self.run_sh('tune.sh', 'on'), r'^(ok:on|warn:partial)')
        self.wait_for('.state', 'nolimit|')
        self.assertIn('via=pid', self.log())

    def test_keep_backup_if_reload_unconfirmed(self):
        self.put('module/.profile','狂暴')
        self.assertRegex(self.run_sh('tune.sh', 'on'), r'^(ok:on|warn:partial)')
        self.wait_for('.state', 'nolimit|')
        # Simulate daemon that stays running without updating decrypt.txt or PID.
        setprop = self.root/'bin/setprop'
        setprop.write_text('#!/bin/sh\nexit 0\n')
        setprop.chmod(0o755)
        (self.mod/'.restore_pending').touch()
        self.assertEqual(self.run_sh('tune.sh', 'off', ok=False),'err:restore_failed')
        self.assertTrue((self.mod/'.restore_pending').exists())
        self.assertTrue((self.root/'data/adb/.pianomax/thermal/.await_reload').exists())
        self.assertEqual((self.root/self.table).read_text(), 'user\n')
        self.assertEqual(self.run_sh('tune.sh', 'off', ok=False),'err:restore_failed')
        self.put('data/vendor/thermal/decrypt.txt','changed after rollback')
        self.assertEqual(self.run_sh('tune.sh', 'off'), 'ok:off')
        self.assertFalse((self.mod/'.restore_pending').exists())
        self.assertFalse((self.root/'data/adb/.pianomax/thermal').exists())

    def test_off_sets_flag_and_waits_for_lock(self):
        self.put('module/.profile','狂暴')
        self.run_sh('tune.sh', 'on')
        self.wait_for('.state', 'nolimit|')
        off_flag = self.root/'data/adb/modules/.pianomax_off'
        holder = subprocess.Popen([SH, '-c', 'sleep 1.2'])
        (self.mod/'.writer').unlink(missing_ok=True)
        (self.mod/'.writer').symlink_to(str(holder.pid))
        proc = subprocess.Popen([SH, str(self.mod/'tune.sh'), 'off'], cwd=self.mod, env=self.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        time.sleep(0.3)
        self.assertTrue(off_flag.exists())
        holder.wait(timeout=5)
        out, err = proc.communicate(timeout=20)
        self.assertEqual(proc.returncode, 0, (out, err, self.log()))
        self.assertEqual(out.strip(), 'ok:off')

    def test_control_log_diag_and_export_txt(self):
        self.put('module/.profile','狂暴')
        self.run_sh('tune.sh', 'on')
        self.wait_for('.state', 'nolimit|')
        log_out = self.run_sh('webroot/control.sh', 'log', '200')
        self.assertIn('apply_done', log_out)
        diag_out = self.run_sh('webroot/control.sh', 'diag', ok=False)
        self.assertIn('==== 3. thermal table ownership ====', diag_out)
        exp_out = self.run_sh('webroot/control.sh', 'export_log')
        self.assertTrue(exp_out.startswith('ok:'), exp_out)
        exp_path = Path(exp_out[3:])
        self.assertTrue(exp_path.exists())
        txt = exp_path.read_text()
        for hdr in (
            '==== 1. Export & Device Info ====',
            '==== 2. Module State & Thermal Files ====',
            '==== 3. Live Status Snapshot ====',
            '==== 4. 8-Section Diagnostic Sweep ====',
            '==== 5. Full Module Log ====',
        ):
            self.assertIn(hdr, txt)
        self.assertIn('apply_done', txt)
        self.assertEqual(self.run_sh('webroot/control.sh', 'clear_log'), 'ok:cleared')
        self.assertIn('log_cleared', self.run_sh('webroot/control.sh', 'log', 'all'))


    def test_five_holds_all_requested_domains_then_returns_to_four(self):
        bus='sys/devices/system/cpu/bus_dcvs/'
        d=self.put(bus+'DDR/soc:qcom,memlat:ddr:prime/min_freq',1353000)
        l=self.put(bus+'LLCC/soc:qcom,memlat:llcc:prime/min_freq',533000)
        self.put(bus+'DDR/available_frequencies','1353000 3187000 4761000')
        self.put(bus+'LLCC/available_frequencies','533000 933000 1211000')
        gpu='sys/class/kgsl/kgsl-3d0/'
        targets={d:'4761000',l:'1211000'}
        for cluster,value in [('0','3532800'),('6','4320000')]:
            for leaf in ['scaling_min_freq','scaling_max_freq','scaling_governor']:
                targets[self.root/(self.cpu+cluster+'/'+leaf)]='performance' if 'governor' in leaf else value
        for leaf in ['max_pwrlevel','min_pwrlevel']:
            targets[self.root/(gpu+leaf)]='0'
        self.run_sh('profile.sh','extreme')
        self.wait_for('.state','on|')
        self.run_sh('profile.sh','overdrive')
        self.wait_for('.state','nolimit|')
        def mismatch():
            return {str(n.relative_to(self.root)):n.read_text().strip() for n,v in targets.items() if n.read_text().strip()!=v}
        self.assertEqual(mismatch(),{})
        baseline={p:p.stat().st_mtime_ns for p in targets}
        time.sleep(1.25)
        self.assertEqual(baseline,{p:p.stat().st_mtime_ns for p in targets})
        for i in range(3):
            for node in targets:
                node.write_text(('walt' if 'governor' in node.name else '5' if 'pwrlevel' in node.name else '1200000')+'\n')
            for _ in range(50):
                if not mismatch(): break
                time.sleep(.1)
            self.assertEqual(mismatch(),{})
        self.assertEqual(len(list((self.root/self.table).parent.glob('thermal-*.conf'))),28)
        self.run_sh('profile.sh','extreme')
        self.wait_for('.state','on|')
        self.assertFalse((self.mod/'.nolimit').exists())
        self.assertEqual((self.root/(gpu+'min_pwrlevel')).read_text().strip(),'3')
        self.assertEqual((self.root/(self.cpu+'6/scaling_min_freq')).read_text().strip(),'2841600')
        self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        self.assertEqual(d.read_text().strip(),'1353000')
        self.assertEqual(l.read_text().strip(),'533000')
        self.assertEqual(len(list((self.root/self.table).parent.glob('thermal-*.conf'))),1)

    def test_restore_conflict_preserves_foreign_scene(self):
        self.run_sh('profile.sh','overdrive')
        self.wait_for('.state','nolimit|')
        self.put('foreign','changed').replace(self.root/self.table)
        self.assertEqual(self.run_sh('tune.sh','off',ok=False),'err:restore_failed')
        self.assertEqual((self.root/self.table).read_text(),'changed\n')
        self.assertTrue((self.root/'data/adb/.pianomax/thermal/manifest.v2').is_file())

    def test_reject_incomplete_manifest(self):
        self.run_sh('profile.sh','overdrive')
        self.wait_for('.state','nolimit|')
        p=self.root/'data/adb/.pianomax/thermal/thermal-cgame.conf.absent'
        p.write_text('corrupt')
        self.assertEqual(self.run_sh('tune.sh','off',ok=False),'err:restore_failed')
        self.assertTrue((self.mod/'.restore_pending').exists())
        p.write_text('')
        self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')

    def test_protect_legacy_backup(self):
        self.put('data/adb/.pianomax/thermal/original','old')
        c=self.put('data/vendor/thermal/config/thermal-cgame.conf','custom')
        self.assertEqual(self.run_sh('profile.sh','overdrive',ok=False),'err:restore_failed')
        self.assertEqual(c.read_text(),'custom\n')
        self.assertEqual((self.root/self.table).read_text(),'user\n')

    def test_unreaped_owner(self):
        child=subprocess.Popen([SH,'-c','exit 0'])
        try:
            time.sleep(.15)
            (self.mod/'.writer').symlink_to(str(child.pid))
            self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        finally:
            child.wait(timeout=4)

    def test_interrupt_is_restore_only(self):
        self.put('module/.applying','1')
        self.put('module/.profile','狂暴')
        self.assertEqual(self.run_sh('tune.sh','apply'),'ok:off')
        self.assertFalse((self.mod/'.applying').exists())
        self.assertTrue((self.root/'data/adb/modules/.pianomax_off').exists())
        self.assertEqual((self.root/self.table).read_text(),'user\n')

    def test_deny_pending_and_off_reentry(self):
        self.put('module/.tripped','sensors')
        self.put('module/.restore_pending','')
        for args in [('set','nolimit','1'),('clear_trip',),('on',)]:
            self.assertEqual(self.run_sh('webroot/control.sh',*args,ok=False),'err:restore_failed')
        self.assertTrue((self.mod/'.tripped').exists())
        self.assertEqual((self.root/self.table).read_text(),'user\n')

    def test_unemulated_room_temperature(self):
        self.put('sys/class/thermal/thermal_zone23/temp',25000)
        self.run_sh(None,'pm_build_zone_cache; pm_sample || exit 4')
        self.assertIn('sensors_valid=1',self.run_sh('status.sh','snapshot'))

    def test_overdrive_no_staged_backoff(self):
        self.run_sh(None, """
            STAGE=0; VALID=1; TC=113000; TS=56000; NOLIMIT=1
            TRIPC=120000; TRIPS=90000; pm_decide
            [ "$DECISION" = hold ] || exit 1
            NOLIMIT=0; TRIPC=112000; TRIPS=78000; pm_decide
            [ "$DECISION" = down ] || exit 2
        """)

    def test_preserve_last_choice_while_off(self):
        self.put('data/adb/modules/.pianomax_off','')
        self.put('module/.tripped','silicon')
        result=self.run_sh('profile.sh','extreme')
        self.assertIn('switched_off',result)
        self.assertTrue((self.mod/'.tripped').exists())
        self.assertFalse((self.mod/'.guard_lock/pid').exists())
        self.assertEqual((self.mod/'.profile').read_text().strip(),'极限')
        self.assertEqual((self.root/self.table).read_text(),'user\n')

    def test_installer_requires_clean_previous_state(self):
        def install():
            return self.run_sh(None,'''MODPATH="$PWD"
                ui_print() { :; }
                abort() { echo blocked; exit 0; }
                . ./customize.sh
                echo clean''')
        self.assertEqual(install(),'clean')
        self.put('data/adb/modules/pianomax/module.prop','old')
        self.put('data/adb/modules/pianomax/.profile','狂暴')
        self.assertEqual(install(),'blocked')
        self.put('data/adb/modules/.pianomax_off','')
        pending=self.put('data/adb/modules/pianomax/.restore_pending','')
        self.assertEqual(install(),'blocked')
        self.assertTrue(pending.exists())
        pending.unlink()
        self.assertEqual(install(),'clean')
        self.assertEqual((self.mod/'.profile').read_text().strip(),'狂暴')
        self.put('data/adb/.pianomax/thermal/original','old')
        self.assertEqual(install(),'blocked')

    def test_guard_cannot_reapply_during_pending(self):
        self.put('module/.restore_pending','1')
        self.put('module/.profile','狂暴')
        self.assertEqual(self.run_sh('tune.sh','apply'),'ok:off')
        self.assertFalse((self.mod/'.guard_lock/pid').exists())
        self.assertTrue((self.root/'data/adb/modules/.pianomax_off').exists())
        self.assertEqual((self.root/self.table).read_text(),'user\n')


if __name__ == '__main__':
    unittest.main(verbosity=2)
