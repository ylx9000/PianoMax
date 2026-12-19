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
            s=re.sub(r'(?<![\w}])/(sys/|dev/\.pianomax|dev/cpuctl/|proc/sys/|data/|odm/)',str(self.root)+r'/\1',s)
            s=s.replace('echo $$ > '+str(self.root)+'/sys/fs/cgroup/cgroup.procs','true')
            # A standalone BusyBox shell may prefer its own chown over PATH.
            s=s.replace('chown root:system', '"$FIXTURE/bin/chown" root:system')
            path.write_text(s)
        # The saved paths mirror absolute node names, including fixture prefix.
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
        for i,m in [(0,3532800),(6,4320000)]:
            for key,val in [('scaling_max_freq',m),('scaling_cur_freq',123456),('cpuinfo_max_freq',m),('scaling_governor','walt'),('scaling_available_frequencies','1200000 1555200 1958400 2400000 2841600 3072000 3513600 3532800 4320000')]:
                self.put(self.cpu+str(i)+'/'+key,val)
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
        STAGE=3; VALID=0; TC=0; TS=0; TRIPC=105000; TRIPS=60000
        for PM_NOW in 1 30 59 301; do pm_decide; [ "$DECISION" = hold ] || exit 1; done
        VALID=1; TC=50000; TS=33000; PM_NOW=302; pm_decide
        TC=106000; PM_NOW=421; pm_decide
        TC=50000; PM_NOW=422; pm_decide; [ "$DECISION" = hold ] || exit 2
        PM_NOW=542; pm_decide; [ "$DECISION" = recover ] || exit 3
        STAGE=1; LAST_CHANGE=1; COOL_SINCE=424; TC=106000; pm_decide
        [ "$DECISION" = down ] && [ -z "$COOL_SINCE" ] || exit 4
        pm_zone_spoofable 10 unknown && exit 5
        pm_zone_spoofable 10 "" && exit 6
        pm_zone_spoofable 57 cpu0 && exit 7
        pm_step_down_var "$PM_DIR" 4320000 78 && exit 8
        exit 0
        """)

    def test_switch_and_restore(self):
        self.assertRegex(self.run_sh('tune.sh','on'),r'^(ok:on|warn:partial)')
        self.wait_for('.state','on|')
        self.assertEqual((self.mod/'.profile').read_text().strip(),'均衡')
        self.run_sh('webroot/control.sh','set','refresh','90')
        self.assertEqual((self.root/'user_refresh_rate').read_text().strip(),'90')
        self.assertEqual(self.run_sh('webroot/control.sh','off'),'ok:off')
        self.assertFalse((self.root/'user_refresh_rate').exists())
        self.assertEqual((self.root/(self.cpu+'0/scaling_max_freq')).read_text().strip(),'3532800')
        self.assertIn('switched_off',self.run_sh('profile.sh','performance'))
        self.run_sh('tune.sh','on')
        self.wait_for('.state','on|')
        self.assertEqual((self.root/self.table).read_bytes(),(self.mod/'thermal/performance/thermal-normal.conf').read_bytes())
        self.put('data/vendor/thermal/config/new.conf','independent')
        self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        self.assertEqual((self.root/self.table).read_text(),'user\n')
        self.assertTrue((self.root/'data/vendor/thermal/config/new.conf').exists())
        for i in [1,23,33,35]:
            self.assertEqual((self.root/f'sys/class/thermal/thermal_zone{i}/mode').read_text(),'enabled\n')

    def test_fault(self):
        self.run_sh('tune.sh','on')
        self.wait_for('.state','on|')
        self.put('sys/class/thermal/thermal_zone1/temp',106000)
        self.wait_for('.state','tripped')
        self.assertIn('err:cooling',self.run_sh('profile.sh','extreme',ok=False))
        self.assertIn('err:cooling',self.run_sh('webroot/control.sh','set','cpu_max0','2400000',ok=False))
        self.run_sh('tune.sh','off')
        self.assertEqual(self.run_sh('tune.sh','on',ok=False),'err:cooling')
        self.wait_for('.state','tripped')
        self.assertEqual((self.root/(self.cpu+'0/scaling_governor')).read_text(),'walt\n')

    def test_refresh_cache_and_card(self):
        settings=self.root/'bin/settings'
        settings.write_text(settings.read_text().replace('case "$1" in',
            'echo "$3" >> "$FIXTURE/requests"\ncase "$1" in'))
        for _ in range(2):
            self.assertIn('p_refresh=null',self.run_sh('webroot/control.sh','snapshot','snapshot'))
        self.assertEqual((self.root/'requests').read_text().splitlines(),['user_refresh_rate'])
        self.put('user_refresh_rate',90)
        self.assertIn('p_refresh=90',self.run_sh('webroot/control.sh','full'))
        self.assertIn('p_refresh=90',self.run_sh('webroot/control.sh','snapshot','snapshot'))
        self.put('sys/class/thermal/thermal_zone23/type','ambient')
        out=self.run_sh('action.sh')
        self.assertIn('CPU 42° GPU -° 电池 -°',out)
        self.assertIn('已关闭',out)

    def test_read_failure(self):
        (self.root/(self.cpu+'6/scaling_cur_freq')).unlink()
        out=self.run_sh('webroot/control.sh','snapshot','snapshot')
        self.assertIn('cur0=123456\ncur6=\n',out)

    def test_backoff(self):
        self.run_sh('tune.sh','on')
        self.wait_for('.state','on|')
        self.put('sys/class/thermal/thermal_zone1/temp',100500)
        self.wait_for('.state','backoff 1')
        self.assertEqual((self.mod/'.stage').read_text().strip(),'1958400 2400000')
        self.assertEqual(self.run_sh('webroot/control.sh','set','cpu_max0','2400000',ok=False),'err:cooling')
        self.put('sys/class/thermal/thermal_zone23/temp',0)
        self.wait_for('.state','tripped sensors')
        self.assertEqual((self.root/(self.cpu+'0/scaling_max_freq')).read_text().strip(),'3532800')

    def test_unknown_rom(self):
        getprop=self.root/'bin/getprop'
        getprop.write_text(getprop.read_text().replace('OS3.0.309.0.WPYCNXM','new-build'))
        self.run_sh('profile.sh','performance')
        self.wait_for('.state','on|')
        self.assertEqual((self.mod/'.zones').read_text().strip(),'kernel')
        self.assertEqual((self.root/self.table).read_text(),'user\n')
        self.assertEqual(self.run_sh('webroot/control.sh','set','zones','on',ok=False),'err:unsupported_rom')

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
        self.assertIn('state=disabled',self.run_sh('webroot/control.sh','full'))

    def test_active_writer(self):
        # Keep the first watchdog check. Omit the permanent background process.
        code=(self.mod/'boot-completed.sh').read_text().split('\n(\n')[0]
        code=code.replace('sleep 30','pm_guard_start() { touch "$PM_DIR/.attempted"; }')
        (self.mod/'watch-once.sh').write_text(code)
        link=self.mod/'.writer'
        link.symlink_to(str(os.getpid()))
        self.run_sh('watch-once.sh')
        self.assertFalse((self.mod/'.attempted').exists())
        link.unlink()
        child=subprocess.Popen(['/bin/true'])
        child.wait()
        link.symlink_to(str(child.pid))
        self.run_sh('watch-once.sh')
        self.assertTrue((self.mod/'.attempted').exists())
        self.run_sh(None,'pm_lock && pm_unlock')

    def test_ota_incremental_fallback(self):
        # Both 309 OTA headers carry this build incremental. Do not relax the gate.
        getprop=self.root/'bin/getprop'
        getprop.write_text(getprop.read_text().replace('OS3.0.309.0.WPYCNXM','16OS3.1.260906.170846810.QCPDCN.S'))
        self.run_sh('profile.sh','performance')
        self.wait_for('.state','on|')
        info=self.run_sh('webroot/control.sh','full').splitlines()
        self.assertIn('zones=kernel',info)
        self.assertIn('rom_supported=0',info)
        self.assertEqual((self.root/self.table).read_bytes(),b'user\n')
        self.assertEqual(self.run_sh('webroot/control.sh','set','zones','on',ok=False),'err:unsupported_rom')

    def test_snapshot_rejects_misclassified_temperatures(self):
        self.put('sys/class/thermal/thermal_zone23/type','ambient')
        self.put('sys/class/thermal/thermal_zone57/type','battery')
        self.put('sys/class/thermal/thermal_zone57/temp',99000)
        self.put('module/.trip','099000 088000')
        for mode in ('full','snapshot'):
            out=self.run_sh('webroot/control.sh','snapshot',mode).splitlines()
            self.assertIn('sensors_valid=0',out)
            self.assertIn('t_gpu=-1',out)
            self.assertIn('t_skin=-',out)
            self.assertIn('trip_c=105',out)
        self.put('sys/class/thermal/thermal_zone23/type','gpu')
        self.put('sys/class/thermal/thermal_zone57/type','quiet_therm')
        self.put('sys/class/thermal/thermal_zone57/temp',42000)
        out=self.run_sh('webroot/control.sh','snapshot','snapshot').splitlines()
        self.assertIn('t_skin=42',out)
        self.assertIn('sensors_valid=1',out)

    def test_wrong_sensor_roles(self):
        for zone,kind,real in [(23,'ambient','gpu'),(23,'cpu0','gpu'),(57,'battery','quiet_therm'),(57,'ambient','quiet_therm')]:
            self.put(f'sys/class/thermal/thermal_zone{zone}/type',kind)
            self.run_sh(None,'pm_build_zone_cache; ! pm_sample')
            self.put(f'sys/class/thermal/thermal_zone{zone}/type',real)
        self.run_sh(None,'pm_build_zone_cache; pm_sample')

    def test_unscaled_readings(self):
        for i in (1,8,23,57):
            self.put(f'sys/class/thermal/thermal_zone{i}/temp',42)
        self.run_sh(None,'pm_build_zone_cache; ! pm_sample')

    def test_recovery_respects_tighter_limits(self):
        src=(self.mod/'guard.sh').read_text()
        fn=src[src.index('stage_to()'):src.index('trip() {')]
        for c0,c6,w0,w6 in [(1200000,1555200,1200000,1555200),(1958400,2400000,2400000,2841600)]:
            self.put('module/.target','2400000 2841600')
            self.put('module/.stage','1958400 2400000')
            self.put('module/.level',1)
            # Record the actual level-1 writes before simulating an external cap.
            self.put(self.cpu+'0/scaling_max_freq',3532800)
            self.put(self.cpu+'6/scaling_max_freq',4320000)
            self.run_sh(None, """
                pm_write_cap "$CFG/policy0/scaling_max_freq" 1958400 &&
                pm_write_cap "$CFG/policy6/scaling_max_freq" 2400000
            """)
            p0=self.put(self.cpu+'0/scaling_max_freq',c0)
            p6=self.put(self.cpu+'6/scaling_max_freq',c6)
            self.run_sh(None,fn+'\nSTAGE=1; PM_NOW=1234; TC=42000; TS=35000; stage_to 0')
            self.assertEqual((int(p0.read_text()),int(p6.read_text())),(w0,w6))
            # Each case is a separate application session.
            self.run_sh(None, """
                pm_restore_cap "$CFG/policy0/scaling_max_freq" &&
                pm_restore_cap "$CFG/policy6/scaling_max_freq"
            """)

    def test_external_change_before_switch(self):
        self.run_sh(None, """
        . ./lib/thermal.sh
        pm_table_reload() { return 0; }
        pm_thermal_swap performance || exit 1
        echo external > "$T_FILE.new" && mv -f "$T_FILE.new" "$T_FILE" || exit 2
        pm_thermal_swap extreme && exit 3
        pm_thermal_revert && [ "$(cat "$T_FILE")" = external ]
        """)

    def test_verify_saved_table_on_reapply(self):
        self.run_sh(None, """
        . ./lib/thermal.sh
        pm_table_reload() { return 0; }
        pm_thermal_swap performance || exit 1
        echo bad > "$T_BACK/original"
        ! pm_thermal_swap performance
        """)

    def test_profile_after_zones_off(self):
        ifpc=self.put('sys/class/kgsl/kgsl-3d0/ifpc',1)
        perf=self.put('sys/module/perfmgr/parameters/perfmgr_enable',1)
        self.run_sh('profile.sh','performance')
        self.wait_for('.state','on|')
        self.assertEqual(ifpc.read_text().strip(),'0')
        self.assertEqual(self.run_sh('webroot/control.sh','set','zones','off'),'ok:off')
        self.run_sh('profile.sh','balanced')
        self.assertEqual(ifpc.read_text().strip(),'1')
        self.assertEqual(perf.read_text().strip(),'1')
        self.assertFalse((self.root/'user_refresh_rate').exists())
        self.assertFalse((self.root/'speed_mode_enable').exists())

    def test_snapshot_guard_down(self):
        self.run_sh('tune.sh','on')
        self.wait_for('.state','on|')
        self.run_sh(None,'pm_guard_stop')
        for mode in ['full','snapshot']:
            self.assertIn('guard=down',self.run_sh('webroot/control.sh','snapshot',mode))
        self.run_sh('tune.sh','off')


    def test_existing_limits_across_apply_manual_and_off(self):
        p0=self.put(self.cpu+'0/scaling_max_freq',1555200)
        p6=self.put(self.cpu+'6/scaling_max_freq',1958400)
        self.run_sh('tune.sh','on')
        self.wait_for('.state','on|')
        self.assertEqual((int(p0.read_text()),int(p6.read_text())),(1555200,1958400))
        self.assertEqual(self.run_sh('webroot/control.sh','set','cpu_max0','3072000'),'warn:clamped:1555200')
        self.put(self.cpu+'6/scaling_max_freq',1200000)
        self.run_sh('tune.sh','apply')
        self.assertEqual(int(p6.read_text()),1200000)
        self.put(self.cpu+'0/scaling_max_freq',1200000)
        self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        self.assertEqual((int(p0.read_text()),int(p6.read_text())),(1200000,1200000))
        for k in ('cap0','cap6'):
            self.assertFalse((self.root/'dev/.pianomax-values'/k).exists())

    def test_owned_caps_can_rise_and_preserve_new_bound(self):
        p0=self.root/(self.cpu+'0/scaling_max_freq')
        self.run_sh(None, """
            n="$CFG/policy0/scaling_max_freq"
            pm_write_cap "$n" 1555200 && pm_write_cap "$n" 2400000 &&
                [ "$(cat "$n")" = 2400000 ] || exit 1
            echo 1958400 > "$n"
            pm_write_cap "$n" 1200000 && [ "$(cat "$n")" = 1200000 ] ||
                exit 2
            pm_write_cap "$n" 3072000 && [ "$(cat "$n")" = 1958400 ] ||
                exit 3
            pm_restore_cap "$n"
        """)
        self.assertEqual(int(p0.read_text()),1958400)

    def test_cpu_metadata_failure_is_retryable(self):
        self.run_sh('tune.sh','on')
        self.wait_for('.state','on|')
        meta=self.root/'dev/.pianomax-values/cap0'
        backup=meta.read_bytes()
        meta.write_text('invalid')
        self.assertEqual(self.run_sh('tune.sh','off',ok=False),'err:restore_failed')
        self.assertTrue((self.mod/'.restore_pending').exists())
        self.assertEqual(int((self.root/(self.cpu+'0/scaling_max_freq')).read_text()),2400000)
        meta.write_bytes(backup)
        self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        self.assertFalse((self.mod/'.restore_pending').exists())
        self.assertEqual(int((self.root/(self.cpu+'0/scaling_max_freq')).read_text()),3532800)

    def test_corrupt_config_repaired_without_bypassing_cooldown(self):
        self.run_sh('tune.sh','on')
        self.wait_for('.state','on|')
        self.assertEqual(self.run_sh('webroot/control.sh','set','trip','0105000',ok=False),'err:out_of_range')
        self.put('module/.trip','junk')
        self.wait_for('.state','tripped')
        self.assertEqual(self.run_sh('tune.sh','off'),'ok:off')
        self.assertTrue((self.mod/'.tripped').exists())
        self.assertEqual((self.mod/'.trip').read_text().strip(),'100000 55000')
        self.assertEqual((self.mod/'.zones').read_text().strip(),'kernel')
        self.run_sh(None,'pm_config_valid')
        self.assertEqual(self.run_sh('tune.sh','on',ok=False),'err:cooling')
        self.wait_for('.state','tripped')
        self.assertEqual((self.root/self.table).read_bytes(),b'user\n')

    def test_non_piano_cannot_activate(self):
        getprop=self.root/'bin/getprop'
        getprop.write_text(getprop.read_text().replace('echo piano','echo other'))
        self.assertEqual(self.run_sh('tune.sh','on',ok=False),'err:unsupported_device')
        self.assertEqual(self.run_sh('webroot/control.sh','set','refresh','120',ok=False),'err:unsupported_device')
        self.assertFalse((self.mod/'.target').exists())
        self.assertFalse((self.mod/'.guard_lock').exists())
        self.assertFalse((self.root/'dev/.pianomax-values').exists())
        self.assertEqual((self.root/self.table).read_bytes(),b'user\n')

    def test_owned_files(self):
        self.run_sh(None, """
        . ./lib/thermal.sh
        pm_table_reload() { return 0; }
        rm "$T_FILE"
        pm_thermal_swap performance && pm_thermal_revert || exit 1
        [ ! -e "$T_FILE" ] || exit 2
        pm_thermal_swap extreme || exit 3
        echo external > "$T_FILE.new" && mv -f "$T_FILE.new" "$T_FILE" || exit 4
        pm_thermal_revert && [ "$(cat "$T_FILE")" = external ]
        """)

    def test_lock(self):
        (self.mod/'.writer').symlink_to(str(os.getpid()))
        self.assertEqual(self.run_sh('profile.sh','extreme',ok=False),'err:busy')
        self.assertFalse((self.mod/'.target').exists())

    def test_table_failure(self):
        self.run_sh(None, """
        . ./lib/thermal.sh
        pm_table_reload() { return 1; }
        pm_thermal_swap performance && exit 1
        [ "$(cat "$T_FILE")" = user ] && [ -s "$T_BACK/original" ] || exit 2
        pm_table_reload() { return 0; }
        pm_thermal_swap performance || exit 3
        pm_table_copy() { return 1; }
        pm_thermal_revert && exit 4
        [ -s "$T_BACK/original" ]
        """)

if __name__ == '__main__':
    unittest.main(verbosity=2)
