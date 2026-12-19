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
        pm_decide; [ "$DECISION" = hold ] || exit 1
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

    def test_default_overdrive_and_multi_scene_swap(self):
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

    def test_nolimit_ignores_high_temp(self):
        self.run_sh('tune.sh','on')
        self.wait_for('.state','nolimit|')
        self.put('sys/class/thermal/thermal_zone1/temp',118000)
        time.sleep(2.2)
        self.assertTrue((self.mod/'.state').read_text().startswith('nolimit|'))
        self.assertFalse((self.mod/'.tripped').exists())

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

if __name__ == '__main__':
    unittest.main(verbosity=2)
