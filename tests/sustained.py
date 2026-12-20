"""Non-root, isolated Linux fixtures only. Repeat drift, observe, restore and report.
No Android interaction. No FPS, power or temperature measurements."""
import json,os,sys,time
from pathlib import Path
from runtime import Runtime
if sys.platform!='linux' or os.getuid()==0 or any(Path(x).exists() for x in ('/data/adb','/system/bin/getprop','/sdcard')):
    sys.exit('Requires non-root desktop Linux with no Android mounts')
def check(value):
    if not value: raise RuntimeError('sustained policy regression')
def run():
    t=Runtime()
    t.setUp()
    try:
        bus='sys/devices/system/cpu/bus_dcvs/'
        check(str(t.root) in (t.mod/'lib/common.sh').read_text())
        gpu='sys/class/kgsl/kgsl-3d0/'
        nodes={t.put(bus+'DDR/soc:qcom,memlat:ddr:prime/min_freq',1353000):'4761000',
               t.put(bus+'LLCC/soc:qcom,memlat:llcc:prime/min_freq',533000):'1211000'}
        for c,m in [('0','3532800'),('6','4320000')]:
            for key in ('scaling_min_freq','scaling_max_freq','scaling_governor'):
                nodes[t.root/(t.cpu+c+'/'+key)]='performance' if key.endswith('governor') else m
        for endpoint in ('max_pwrlevel','min_pwrlevel'):nodes[t.root/(gpu+endpoint)]='0'
        def read():
            return {node:node.read_text().strip() for node in nodes}
        base=read()
        t.run_sh('profile.sh','overdrive')
        t.wait_for('.state','nolimit|')
        check(read()==nodes)
        times=[]
        origin=time.monotonic()
        samples=0
        for i in range(12):
            start=time.monotonic()
            for node in nodes:
                node.write_text(('walt' if 'governor' in node.name else '4' if 'pwrlevel' in node.name else '1200000')+'\n')
            while read()!=nodes and time.monotonic()-start<4:time.sleep(.05)
            check(read()==nodes)
            times.append(round(time.monotonic()-start,3))
            while time.monotonic()-start <5:
                check(read()==nodes)
                check((t.mod/'.state').read_text().startswith('nolimit|'))
                samples+=1
                time.sleep(.1)
        elapsed=round(time.monotonic()-origin,2)
        check(t.run_sh('tune.sh','off')=='ok:off')
        check(read()==base and (t.root/t.table).read_text()=='user\n')
        print(json.dumps(dict(environment="synthetic regular files, Linux only",elapsed_s=elapsed,
            fields=len(nodes),rounds=len(times),settled_samples=samples,correction_s=times,restored=True)))
    finally:t.doCleanups()
if __name__=='__main__':run()
