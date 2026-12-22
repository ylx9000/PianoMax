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
        for i,kind in [(1,'cpu0'),(8,'cpu1'),(23,'gpu'),(32,'ddr'),(57,'quiet_therm'),(33,'unknown'),(35,'battery')]:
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
        self.assertIn('p_target=2400000 2841600', self.run_sh('status.sh', 'full'))
        gpu = self.put('sys/class/kgsl/kgsl-3d0/thermal_pwrlevel', 4)
        self.run_sh('post-fs-data.sh')
        self.assertEqual(gpu.read_text().strip(), '4')
        self.run_sh('tune.sh','apply')
        self.wait_for('.state', 'on|')
        self.assertEqual((self.mod/'.zones').read_text().strip(), 'kernel')
        self.assertEqual((self.mod/'.target').read_text().strip(), '2400000 2841600')
        self.assertEqual((self.root/self.table).read_text(), 'user\n')
        self.assertIn('nolimit=0',self.run_sh('status.sh','full'))
        self.run_sh('profile.sh', 'overdrive')
        self.wait_for('.state','on|')
        self.assertEqual((self.mod/'.target').read_text().strip(), '3532800 4320000')
        self.assertEqual((self.mod/'.min_target').read_text(),(self.mod/'.target').read_text())
        self.assertEqual((self.mod/'.bus').read_text().strip(), '4761000 1211000')
        self.assertEqual((self.mod/'.gpu_minp').read_text().strip(),'0')
        self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        self.run_sh('tune.sh','on')
        self.wait_for('.state','on|')

    def test_staged_upgrade_overdrive(self):
        old='data/adb/modules/pianomax/'
        self.put(old+'module.prop','id=pianomax')
        self.put(old+'.profile','狂暴')
        self.put(old+'.zones','module')
        self.put('data/adb/modules/.pianomax_off','')
        for value in ('1','0'):
            self.put(old+'.nolimit', value)
            self.install()
            self.assertTrue((self.mod/'.restore_pending').exists())
            self.assertEqual(self.run_sh('tune.sh','apply'),'ok:off')
            self.assertEqual(self.run_sh('tune.sh','apply',ok=False),'err:switched_off')
            (self.mod/'.target').unlink(missing_ok=True)
            self.run_sh('tune.sh','on')
            self.wait_for('.state','on|')
            snap=self.run_sh('status.sh','full').splitlines()
            self.assertIn('profile=狂暴', snap)
            self.assertIn('nolimit=0', snap)
            self.assertIn('zones=kernel', snap)
            self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        self.run_sh('profile.sh','overdrive')
        self.assertIn('nolimit=0',self.run_sh('status.sh','full').splitlines())

    def test_upgrade_cannot_discard_pending_restore(self):
        old='data/adb/modules/pianomax/'
        self.put(old+'module.prop','id=pianomax')
        for flag in ('.restore_pending','.applying'):
            f=self.put(old+flag,'')
            self.assertIn('Resolve pending restore',self.install(ok=False))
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
        pm_thresholds
        STAGE=0; VALID=1; PM_TMAX=94999; PM_TSKIN=54999; PM_DDR_PEAK=89999
        pm_decide; [ "$DECISION" = hold ] || exit 1
        PM_TMAX=95000; pm_decide; [ "$DECISION" = restore ] || exit 2
        PM_TMAX=40000; PM_TSKIN=55000; pm_decide; [ "$DECISION" = restore ] || exit 3
        PM_TSKIN=40000; PM_DDR_PEAK=90000; pm_decide; [ "$DECISION" = restore ] || exit 4
        PM_DDR_PEAK=85000; VALID=0; pm_decide; [ "$DECISION" = restore ] || exit 5
        STAGE=3; VALID=1; REASON=gpu; PM_NOW=10; PM_TMAX=90000; PM_TSKIN=52000
        pm_decide; [ "$DECISION" = hold ] || exit 6
        PM_NOW=24; pm_decide; [ "$DECISION" = hold ] || exit 7
        PM_NOW=25; PM_DDR_PEAK=85001; pm_decide; [ -z "$COOL_SINCE" ] || exit 8
        PM_NOW=26; PM_DDR_PEAK=85000; pm_decide; [ "$DECISION" = hold ] || exit 9
        PM_NOW=41; pm_decide; [ "$DECISION" = recover ] || exit 10
        """)

    def test_selected_overdrive_preserves_vendor_limits(self):
        self.assertRegex(self.run_sh('profile.sh','overdrive'),r'^(ok:on|warn:partial)')
        self.wait_for('.state','on|')
        self.assertEqual((self.mod/'.profile').read_text().strip(),'狂暴')
        self.assertEqual((self.root/self.table).read_text(),'user\n')
        self.assertFalse((self.root/'data/adb/.pianomax/thermal').exists())
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(),'3532800')
        self.assertEqual((self.root/(self.cpu+'6/scaling_min_freq')).read_text().strip(),'4320000')
        self.assertEqual((self.root/'sys/class/kgsl/kgsl-3d0/min_pwrlevel').read_text().strip(),'0')
        # Simulate an external throttle. Neither cap nor GPU latch may be cleared.
        self.put(self.cpu+'6/scaling_max_freq',2400000)
        self.put('sys/class/kgsl/kgsl-3d0/thermal_pwrlevel',4)
        self.put('sys/class/thermal/cooling_device37/cur_state',4)
        time.sleep(2.2)
        self.assertEqual((self.root/(self.cpu+'6/scaling_max_freq')).read_text().strip(),'2400000')
        self.assertEqual((self.root/'sys/class/thermal/cooling_device37/cur_state').read_text().strip(),'4')
        self.assertIn('skipped=', self.log())
        self.put('data/vendor/thermal/config/new.conf','independent')
        self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        self.assertEqual((self.root/self.table).read_text(),'user\n')
        self.assertFalse((self.root/'data/vendor/thermal/config/thermal-cgame.conf').exists())
        self.assertTrue((self.root/'data/vendor/thermal/config/new.conf').exists())
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(),'556800')
        self.assertEqual((self.root/(self.cpu+'6/scaling_min_freq')).read_text().strip(),'1017600')

    def test_legacy_nolimit_cannot_bypass_gpu_trip(self):
        self.run_sh('profile.sh','overdrive')
        self.wait_for('.state','on|')
        self.put('module/.nolimit',1)
        self.put('sys/class/thermal/thermal_zone23/temp',95000)
        self.wait_for('.state','tripped gpu')
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(),'556800')

    def test_thermal_controls_and_cooldown(self):
        self.run_sh('profile.sh','balanced')
        self.wait_for('.state','on|')
        for k,v in [('trip',120000),('trip_skin',90000),('nolimit',1),('zones',1),('spoof',1)]:
            self.assertRegex(self.run_sh('webroot/control.sh','set',k,str(v),ok=False),'^err:(protected|out_of_range)')
        self.put('sys/class/thermal/thermal_zone1/temp',95000)
        self.wait_for('.state','tripped silicon')
        self.assertEqual(self.run_sh('webroot/control.sh','set','cpu_max0','2400000',ok=False),'err:cooling')
        self.put('sys/class/thermal/thermal_zone1/temp',42000)
        self.assertEqual(self.run_sh('webroot/control.sh','clear_trip',ok=False),'err:cooling')

    def test_no_ddr_reading_blocks_apply(self):
        (self.root/'sys/class/thermal/thermal_zone32/temp').unlink()
        self.assertIn('err:cooling',self.run_sh('profile.sh','overdrive',ok=False))
        self.assertEqual((self.mod/'.tripped').read_text().strip(),'sensors')

    def test_any_rom_incremental_supported(self):
        getprop=self.root/'bin/getprop'
        getprop.write_text(getprop.read_text().replace('OS3.0.309.0.WPYCNXM','16OS3.9.999999.WPYCNXM'))
        self.run_sh('profile.sh','performance')
        self.wait_for('.state','on|')
        self.assertEqual((self.mod/'.zones').read_text().strip(),'kernel')
        self.assertEqual((self.root/self.table).read_bytes(),b'user\n')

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

    def test_extreme_floors_and_trip(self):
        self.run_sh('profile.sh','extreme')
        self.wait_for('.state','on|')
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(),'2400000')
        self.assertEqual((self.root/(self.cpu+'6/scaling_min_freq')).read_text().strip(),'2841600')
        self.assertEqual((self.root/'sys/class/kgsl/kgsl-3d0/min_pwrlevel').read_text().strip(),'3')
        self.assertEqual((self.root/self.table).read_bytes(),b'user\n')
        self.put('sys/class/thermal/thermal_zone1/temp',116500)
        self.wait_for('.state','tripped silicon')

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
        self.assertTrue((self.mod/'.restore_pending').exists())
        self.assertTrue((self.root/'data/adb/modules/.pianomax_off').exists())
        self.assertFalse((self.mod/'.boot_probe').exists())

    def test_sm8750p_real_zone_names_and_clean_opt_fail(self):
        shutil.rmtree(self.root/'sys/class/thermal')
        for zid, typ, tmp in [
            (32,'ddr',40000),(1,'unknown_legacy',72000),(38,'cpu-0-0-0',62000),(39,'cpu-0-1-0',63000),(40,'cpu-1-0-0',64000),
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
        case "$PM_ALL_CPU" in *" 38 "*) ;; *) exit 17 ;; esac
        case "$PM_ALL_CPU" in *" 40 "*) ;; *) exit 18 ;; esac
        case "$PM_ALL_CPU" in *" 41 "*) ;; *) exit 19 ;; esac
        pm_wr_opt "$FIXTURE/sys/test_ro/ro_node" 0
        [ ! -e "$PM_SAVED$FIXTURE/sys/test_ro/ro_node" ] || exit 14
        exit 0
        """)
        st = self.run_sh('status.sh', 'full')
        self.assertIn('t_hot=65', st)
        self.assertIn('t_cpu=65', st)
        self.assertIn('t_hot_zone=cpuss-0-0', st)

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
        self.run_sh('profile.sh', 'overdrive')
        self.wait_for('.state', 'on|')
        self.assertEqual(dtj.read_text().strip(), '95000')
        self.assertEqual(thr.read_text().strip(), '1')
        self.assertEqual(oct(thr.stat().st_mode & 0o777), '0o644')
        self.run_sh('profile.sh', 'performance')
        self.wait_for('.state', 'on|')
        self.assertEqual(dtj.read_text().strip(), '95000')
        self.assertEqual(thr.read_text().strip(), '1')
        self.assertEqual(oct(thr.stat().st_mode & 0o777), '0o644')
        llcc_max = (self.root/'sys/devices/system/cpu/bus_dcvs/LLCC/240b3400.qcom,bwmon-llcc-gold/max_freq').read_text().strip()
        self.assertEqual(llcc_max, '1211000')

    def test_ddr_trip_releases_all_floors(self):
        self.run_sh('profile.sh','overdrive')
        self.wait_for('.state','on|')
        self.put('sys/class/thermal/thermal_zone32/temp',90000)
        self.wait_for('.state','tripped ddr')
        self.assertEqual((self.root/(self.cpu+'6/scaling_min_freq')).read_text().strip(),'1017600')
        self.assertEqual((self.root/'sys/class/kgsl/kgsl-3d0/min_pwrlevel').read_text().strip(),'12')

    def test_status_full_no_duplicate_gpu_minp(self):
        self.put("module/.gpu_minp",3)
        out = self.run_sh('status.sh', 'full')
        keys = [line.split('=', 1)[0] for line in out.splitlines() if '=' in line]
        self.assertEqual(keys.count('p_gpu_minp'), 1)
        self.assertIn("p_gpu_minp=3",out.splitlines())
        self.assertIn("gpu_floor_live=12",out.splitlines())

    def legacy_tables(self):
        self.run_sh(None, """
        . ./lib/thermal.sh
        mkdir -p "$T_BACK" || exit 1
        for s in $T_SCENES; do
            if [ -f "$T_DIR/$s" ]; then cp "$T_DIR/$s" "$T_BACK/$s"; else touch "$T_BACK/$s.absent"; fi
            cp "$T_SRC/overdrive/thermal-normal.conf" "$T_DIR/$s" || exit 1
        done
        pm_scene_manifest "$T_BACK" > "$T_BACK/manifest.v2" || exit 1
        """)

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
        self.legacy_tables()
        self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        self.assertIn('via=pid', self.log())
        self.assertEqual((self.root/self.table).read_text(),'user\n')
        self.assertFalse((self.root/'data/vendor/thermal/config/thermal-cgame.conf').exists())

    def test_unconfirmed_reload_retains_legacy_backup(self):
        self.legacy_tables()
        (self.root/'bin/setprop').write_text('#!/bin/sh\nexit 0\n')
        self.assertEqual(self.run_sh('tune.sh','off',ok=False),'err:restore_failed')
        self.assertTrue((self.mod/'.restore_pending').exists())
        self.assertTrue((self.root/'data/adb/.pianomax/thermal/manifest.v2').exists())
        self.assertIn('reload unconfirmed', self.log())

    def test_off_waits_for_lock_before_changing_state(self):
        self.run_sh('profile.sh', 'overdrive')
        self.wait_for('.state', 'on|')
        off_flag = self.root/'data/adb/modules/.pianomax_off'
        holder = subprocess.Popen([SH, '-c', 'sleep 1.2'])
        (self.mod/'.writer').unlink(missing_ok=True)
        (self.mod/'.writer').symlink_to(str(holder.pid))
        proc = subprocess.Popen([SH, str(self.mod/'tune.sh'), 'off'], cwd=self.mod, env=self.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        time.sleep(0.3)
        self.assertIsNone(proc.poll())
        self.assertFalse(off_flag.exists())
        out, err = proc.communicate(timeout=20)
        holder.wait(timeout=5)
        self.assertTrue(off_flag.exists())
        self.assertEqual(proc.returncode, 0, (out, err, self.log()))
        self.assertEqual(out.strip(), 'ok:off')

    def test_control_log_diag_and_export_txt(self):
        self.run_sh('profile.sh', 'overdrive')
        self.wait_for('.state', 'on|')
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
            ('DDR', '1353000 3187000 4224000 4761000', '1353000', '4761000', ['soc:qcom,memlat:ddr:prime', 'soc:qcom,memlat:ddr:gold']),
            ('LLCC', '533000 933000 1066000 1211000', '533000', '1211000', ['soc:qcom,memlat:llcc:prime', 'soc:qcom,memlat:llcc:gold']),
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
        self.wait_for('.state', 'on|')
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
        self.put('data/adb/modules/disabled_mod/system/vendor/etc/thermal-normal.conf', 'dummy')
        self.put('data/adb/modules/disabled_mod/disable', '')
        self.put('sys/devices/platform/soc/1d84000.ufshc/health_descriptor/life_time_estimation_a', '0x02')
        self.put('sys/devices/platform/soc/1d84000.ufshc/health_descriptor/eol_info', '0x01')
        self.put('sys/block/zram0/comp_algorithm', 'lzo lzo-rle [lz4]')
        self.put('sys/block/zram0/disksize', str(4096 * 1048576))
        self.put('sys/block/zram0/mm_stat', f'{1200 * 1048576} {400 * 1048576} 0 0 0 0 0 0')
        self.put('sys/block/zram0/backing_dev', 'none')
        diag_out = self.run_sh('piano_diag.sh', ok=False)
        self.assertIn('[WARN] potential conflict: other_perf', diag_out)
        self.assertNotIn('disabled_mod', diag_out)
        self.assertIn('ufs: life_used=10%-20% eol_reserved=<80%', diag_out)
        self.assertIn('zram0: algo=lz4 disk=4096MB orig=1200MB compr=400MB ratio=3.00x', diag_out)
        st = self.run_sh('status.sh', 'full')
        self.assertIn('conflict_n=1', st)
        self.assertIn('conflicts=other_perf', st)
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
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(), '1555200')
        self.assertEqual((self.root/(self.cpu+'0/scaling_max_freq')).read_text().strip(), '1555200')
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
        self.assertEqual((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip(), '1996800')
        self.assertEqual((self.root/(self.cpu+'0/scaling_max_freq')).read_text().strip(), '2745600')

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
        self.wait_for('.state', 'on|')
        self.assertEqual(self.run_sh('webroot/control.sh', 'set', 'cpu_max0', '2400000'), 'ok:2400000')
        time.sleep(2.2)
        self.assertTrue((self.mod/'.state').read_text().startswith('on|'))
        self.assertFalse((self.mod/'.tripped').exists())
        self.assertLessEqual(int((self.root/(self.cpu+'0/scaling_min_freq')).read_text().strip()), 2400000)

    def test_overdrive_multi_domain_sync_and_steady_no_rewrite(self):
        bus = 'sys/devices/system/cpu/bus_dcvs/'
        d = self.put(bus+'DDR/soc:qcom,memlat:ddr:prime/min_freq', 1353000)
        l = self.put(bus+'LLCC/soc:qcom,memlat:llcc:prime/min_freq', 533000)
        self.put(bus+'DDR/available_frequencies', '1353000 3187000 4761000')
        self.put(bus+'LLCC/available_frequencies', '533000 933000 1211000')
        gpu = 'sys/class/kgsl/kgsl-3d0/'
        targets = {d: '4761000', l: '1211000'}
        for cluster, value in [('0', '3532800'), ('6', '4320000')]:
            for leaf in ['scaling_min_freq', 'scaling_max_freq', 'scaling_governor']:
                targets[self.root/(self.cpu+cluster+'/'+leaf)] = 'performance' if 'governor' in leaf else value
        for leaf in ['max_pwrlevel', 'min_pwrlevel']:
            targets[self.root/(gpu+leaf)] = '0'
        self.run_sh('profile.sh', 'overdrive')
        self.wait_for('.state', 'on|')
        def mismatch():
            return {str(n.relative_to(self.root)): n.read_text().strip() for n, v in targets.items() if n.read_text().strip() != v}
        self.assertEqual(mismatch(), {})
        baseline = {p: p.stat().st_mtime_ns for p in targets}
        time.sleep(1.25)
        self.assertEqual(baseline, {p: p.stat().st_mtime_ns for p in targets})
        for node in [d,l]:
            self.put(str(node.parent.relative_to(self.root)/'max_freq'),targets[node])
        for node in targets:
            if node.name not in ('min_freq','scaling_min_freq','min_pwrlevel'):
                continue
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
        self.legacy_tables()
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
        self.assertIn('PianoMax%20v1.0.0-beta.',uri)
        q=parse_qs(urlsplit(uri).query,errors='strict')
        self.assertIn(q['subject'][0],q['body'][0])
        self.assertIn('你好 & test',q['body'][0])
        self.assertIn('OS3.0.308.0 <ip> <ip> <mac>',q['body'][0])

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
        self.assertIn('zone_owned=0',snap)
        self.assertIn('zone_off=1',snap)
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

if __name__ == '__main__':
    unittest.main(verbosity=2)
