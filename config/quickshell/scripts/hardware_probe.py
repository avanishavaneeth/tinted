#!/usr/bin/env python3
"""Hardware inventory + live snapshot + export for Quickshell.

No compilation. Uses Linux /proc,/sys and optional existing tools.
Never invents values: missing metrics are reported as unavailable/null.

Commands:
  snapshot                Print one JSON snapshot (static+live)
  stream [--interval N]   Print JSON snapshots continuously
  export --format json|csv|txt [--out PATH] [--samples N] [--interval N]

Exports include static hardware info and live readings with timestamps.
Sensitive data (passwords/tokens/private keys) is not collected.
"""

from __future__ import annotations
import argparse, csv, json, os, platform, re, shutil, socket, subprocess, sys, time
from datetime import datetime, timezone
from pathlib import Path

INTERVAL_DEFAULT = 2.0


def now_iso():
    return datetime.now(timezone.utc).astimezone().isoformat(timespec='seconds')


def read_text(path):
    try:
        return Path(path).read_text(errors='ignore').strip()
    except Exception:
        return None


def read_int(path):
    t = read_text(path)
    if t is None: return None
    try:
        return int(t.split()[0])
    except Exception:
        return None


def read_float(path):
    t = read_text(path)
    if t is None: return None
    try:
        return float(t.split()[0])
    except Exception:
        return None


def which(name):
    return shutil.which(name)


def run(cmd, timeout=2.0):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, check=False)
        if r.returncode != 0:
            return None, (r.stderr or r.stdout or '').strip()
        return r.stdout.strip(), None
    except Exception as e:
        return None, str(e)


def json_cmd(cmd, timeout=2.0):
    out, err = run(cmd, timeout=timeout)
    if not out:
        return None, err
    try:
        return json.loads(out), None
    except Exception as e:
        return None, str(e)


def cpu_static():
    model = None
    logical = 0
    phys = set()
    flags = []
    try:
        with open('/proc/cpuinfo') as f:
            for line in f:
                if ':' not in line: continue
                k,v=[x.strip() for x in line.split(':',1)]
                if k == 'processor': logical += 1
                elif k == 'model name' and not model: model = v
                elif k in ('core id','physical id'):
                    phys.add((k,v))
                elif k == 'flags' and not flags:
                    flags = v.split()
    except Exception:
        pass
    # Better physical core count approximation
    core_ids = set()
    try:
        for p in Path('/sys/devices/system/cpu').glob('cpu[0-9]*/topology/core_id'):
            cpu = p.parts[-3]
            pkg = read_text(p.parent/'physical_package_id') or '0'
            cid = read_text(p)
            if cid is not None: core_ids.add((pkg,cid))
    except Exception:
        pass
    max_freq = read_int('/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq')
    min_freq = read_int('/sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_min_freq')
    return {
        'model': model,
        'logical_cores': logical or os.cpu_count(),
        'physical_cores': len(core_ids) or None,
        'min_freq_khz': min_freq,
        'max_freq_khz': max_freq,
        'flags_sample': flags[:20] if flags else [],
    }


def cpu_live(prev=None):
    # aggregate usage
    try:
        with open('/proc/stat') as f:
            parts = f.readline().split()[1:]
        vals = [int(v) for v in parts]
        idle = vals[3] + (vals[4] if len(vals)>4 else 0)
        total = sum(vals)
    except Exception:
        idle = total = None
    usage = None
    if prev and None not in (idle,total,prev.get('idle'),prev.get('total')):
        di = idle - prev['idle']; dt = total - prev['total']
        if dt > 0: usage = max(0.0, min(100.0, 100.0*(1.0-di/dt)))
    # per-core
    per_core = []
    try:
        with open('/proc/stat') as f:
            for line in f:
                if not line.startswith('cpu') or line.startswith('cpu '): continue
                p=line.split(); name=p[0]; v=[int(x) for x in p[1:]]
                pidle=v[3]+(v[4] if len(v)>4 else 0); ptotal=sum(v)
                per_core.append({'name':name,'idle':pidle,'total':ptotal})
    except Exception:
        pass
    prev_cores = (prev or {}).get('per_core_raw') or {}
    cores_out=[]
    for c in per_core:
        old=prev_cores.get(c['name'])
        pct=None
        if old:
            di=c['idle']-old['idle']; dt=c['total']-old['total']
            if dt>0: pct=round(max(0.0,min(100.0,100.0*(1.0-di/dt))),1)
        freq=read_int(f"/sys/devices/system/cpu/{c['name']}/cpufreq/scaling_cur_freq")
        cores_out.append({'core':c['name'], 'usage_percent':pct, 'freq_mhz': round(freq/1000,1) if freq else None})
    load1=load5=load15=None
    try:
        a=os.getloadavg(); load1,load5,load15=a
    except Exception:
        pass
    temp_c=None
    # try hwmon package sensors first
    for hw in sorted(Path('/sys/class/hwmon').glob('hwmon*')):
        name=read_text(hw/'name')
        if name in ('k10temp','coretemp','zenpower','cpu_thermal'):
            inp=read_int(hw/'temp1_input')
            if inp: temp_c=inp/1000.0; break
    if temp_c is None:
        for z in sorted(Path('/sys/class/thermal/thermal_zone*').glob('temp')):
            t=read_int(z)
            if t: temp_c=t/1000.0; break
    return {
        'usage_percent': round(usage,1) if usage is not None else None,
        'loadavg': {'1m':load1,'5m':load5,'15m':load15},
        'temperature_c': round(temp_c,1) if temp_c is not None else None,
        'cores': cores_out,
        '_state': {'idle':idle,'total':total,'per_core_raw':{c['name']:{'idle':c['idle'],'total':c['total']} for c in per_core}},
    }


def memory_live():
    info={}
    try:
        with open('/proc/meminfo') as f:
            for line in f:
                k,v=line.split(':',1)
                info[k.strip()]=int(v.strip().split()[0])*1024
    except Exception:
        pass
    total=info.get('MemTotal'); avail=info.get('MemAvailable', info.get('MemFree'))
    swap_total=info.get('SwapTotal'); swap_free=info.get('SwapFree')
    used=(total-avail) if total is not None and avail is not None else None
    swap_used=(swap_total-swap_free) if swap_total is not None and swap_free is not None else None
    return {
        'ram': {'total_bytes':total,'available_bytes':avail,'used_bytes':used,
                'used_percent': round(used*100/total,1) if total and used is not None else None},
        'swap': {'total_bytes':swap_total,'free_bytes':swap_free,'used_bytes':swap_used,
                 'used_percent': round(swap_used*100/swap_total,1) if swap_total and swap_used is not None else None},
    }


def disks_static_live():
    disks=[]
    lsblk = which('lsblk')
    if lsblk:
        data,_=json_cmd([lsblk,'-J','-b','-o','NAME,TYPE,SIZE,MODEL,VENDOR,TRAN,ROTA,MOUNTPOINT,FSTYPE,FSUSED,FSAVAIL,FSUSE%,HOTPLUG,SERIAL'])
        if data:
            def walk(nodes, parent=None):
                for n in nodes or []:
                    item={
                        'name':n.get('name'),'type':n.get('type'),'size_bytes':n.get('size'),
                        'model':(n.get('model') or '').strip() or None,
                        'vendor':(n.get('vendor') or '').strip() or None,
                        'tran':n.get('tran'),'mountpoint':n.get('mountpoint'),
                        'fstype':n.get('fstype'),'fsused_bytes':n.get('fsused'),'fsavail_bytes':n.get('fsavail'),
                        'fsuse_percent':n.get('fsuse%'),'parent':parent,
                    }
                    disks.append(item)
                    walk(n.get('children'), n.get('name'))
            walk((data.get('blockdevices') or []))
    # SMART/NVMe best effort (non-destructive, may need permissions)
    smart = which('smartctl')
    nvme = which('nvme')
    for d in [x for x in disks if x.get('type') in ('disk','nvme')]:
        name='/dev/'+d['name']
        d['smart']={'available':False,'status':None,'temperature_c':None,'note':'not queried'}
        if smart:
            out,_=run([smart,'-H','-A','-j',name], timeout=2.5)
            if out:
                try:
                    j=json.loads(out)
                    temp=None
                    t=j.get('temperature') or {}
                    if isinstance(t,dict): temp=t.get('current')
                    d['smart']={'available':True,'status': (j.get('smart_status') or {}).get('passed'),
                                'temperature_c':temp,'note':None}
                    continue
                except Exception:
                    d['smart']['note']='smartctl output not parseable / permission limited'
        if nvme and d['name'].startswith('nvme'):
            out,_=run([nvme,'smart-log','-o','json',name], timeout=2.0)
            if out:
                try:
                    j=json.loads(out); t=j.get('temperature')
                    if isinstance(t,int) and t>200: t=round(t-273.15,1) # kelvin heuristic
                    d['smart']={'available':True,'status':None,'temperature_c':t,'critical_warning':j.get('critical_warning')}
                except Exception:
                    d['smart']['note']='nvme output not parseable / permission limited'
    return disks


def gpus_static_live():
    gpus=[]
    # NVIDIA via nvidia-smi (stable prebuilt userspace if present)
    smi=which('nvidia-smi')
    if smi:
        q='name,uuid,driver_version,temperature.gpu,utilization.gpu,utilization.memory,memory.total,memory.used,memory.free,power.draw,power.limit,clocks.gr,clocks.mem,pcie.link.gen.current'
        out,_=run([smi,f'--query-gpu={q}','--format=csv,noheader,nounits'], timeout=2.5)
        if out:
            for line in out.splitlines():
                parts=[p.strip() for p in line.split(',')]
                if len(parts) < 14: continue
                def num(i):
                    try:
                        v=parts[i]
                        if v in ('N/A','[N/A]',''): return None
                        return float(v)
                    except Exception: return None
                gpus.append({
                    'vendor':'NVIDIA','name':parts[0],'id':parts[1],'driver':parts[2],
                    'temperature_c':num(3),'utilization_percent':num(4),'memory_util_percent':num(5),
                    'vram_total_mb':num(6),'vram_used_mb':num(7),'vram_free_mb':num(8),
                    'power_w':num(9),'power_limit_w':num(10),'clock_graphics_mhz':num(11),'clock_memory_mhz':num(12),
                    'pcie_gen':parts[13] if parts[13] not in ('N/A','[N/A]') else None,
                    'source':'nvidia-smi'
                })
    # AMD/other via DRM sysfs
    for card in sorted(Path('/sys/class/drm').glob('card[0-9]*')):
        dev=card/'device'
        if not dev.exists(): continue
        vendor=read_text(dev/'vendor')
        name=read_text(dev/'product_name') or read_text(dev/'uevent')
        # try to get marketing name from lspci later; keep readable
        busy=read_float(dev/'gpu_busy_percent')
        mem_total=read_int(dev/'mem_info_vram_total')
        mem_used=read_int(dev/'mem_info_vram_used')
        # hwmon temps
        temp=None
        for hw in (dev/'hwmon').glob('hwmon*') if (dev/'hwmon').exists() else []:
            t=read_int(hw/'temp1_input')
            if t: temp=round(t/1000.0,1); break
        # power
        power=None
        for hw in (dev/'hwmon').glob('hwmon*') if (dev/'hwmon').exists() else []:
            p=read_int(hw/'power1_average')
            if p: power=round(p/1_000_000.0,2); break
        # frequency
        freq=None
        for p in [dev/'pp_dpm_sclk', dev/'pp_dpm_mclk']:
            t=read_text(p)
            if t:
                m=re.search(r'\*\s*(\d+)\s*MHz', t) or re.search(r'(\d+)\s*MHz', t)
                if m: freq=int(m.group(1)); break
        # avoid duplicate NVIDIA if sysfs also present
        entry={
            'vendor': {'0x1002':'AMD','0x8086':'Intel','0x10de':'NVIDIA'}.get(vendor, vendor),
            'name': read_text(dev/'product_name') or card.name,
            'id': str(card),
            'driver': read_text(dev/'uevent').split('DRIVER=')[-1].splitlines()[0] if read_text(dev/'uevent') and 'DRIVER=' in read_text(dev/'uevent') else None,
            'temperature_c': temp,
            'utilization_percent': busy,
            'memory_util_percent': round(mem_used*100/mem_total,1) if mem_total and mem_used is not None else None,
            'vram_total_mb': round(mem_total/1024/1024,1) if mem_total else None,
            'vram_used_mb': round(mem_used/1024/1024,1) if mem_used else None,
            'vram_free_mb': round((mem_total-mem_used)/1024/1024,1) if mem_total and mem_used is not None else None,
            'power_w': power,
            'clock_mhz': freq,
            'source':'sysfs'
        }
        # skip sysfs NVIDIA duplicate when nvidia-smi already reported
        if entry['vendor']=='NVIDIA' and any(g.get('vendor')=='NVIDIA' for g in gpus):
            continue
        # only include cards that look like GPUs
        if entry['vendor'] in ('AMD','Intel','NVIDIA') or busy is not None or mem_total:
            gpus.append(entry)
    return gpus

def net_live():
    ifaces=[]
    base=Path('/sys/class/net')
    for nic in sorted(base.iterdir()):
        name=nic.name
        if name=='lo': continue
        oper=read_text(nic/'operstate')
        rx=read_int(nic/'statistics'/'rx_bytes')
        tx=read_int(nic/'statistics'/'tx_bytes')
        mtu=read_int(nic/'mtu')
        mac=read_text(nic/'address')
        speed=read_int(nic/'speed')  # may fail for wifi/down
        carrier=read_text(nic/'carrier')
        dtype='other'
        if (nic/'wireless').exists() or name.startswith(('wl','wifi')):
            dtype='wifi'
        elif name.startswith(('en','eth')):
            dtype='ethernet'
        elif name.startswith(('tun','wg','tailscale')):
            dtype='vpn'
        elif name.startswith('br'):
            dtype='bridge'
        ifaces.append({
            'name':name,'type':dtype,'state':oper,'mac':mac,'mtu':mtu,
            'speed_mbps':speed,'carrier':carrier,'rx_bytes':rx,'tx_bytes':tx
        })
    # default route
    default=None
    out,_=run(['ip','route','show','default'], timeout=1.5)
    if out:
        m=re.search(r'default via (\S+) dev (\S+)', out)
        if m: default={'gateway':m.group(1),'interface':m.group(2)}
    return {'interfaces':ifaces,'default_route':default}


def audio_devices():
    devs=[]
    if which('pactl'):
        out,_=run(['pactl','-f','json','list','sinks'], timeout=2)
        if out:
            try:
                for s in json.loads(out):
                    devs.append({'kind':'sink','name':s.get('name'),'description':s.get('description'),
                                 'state':s.get('state'),'driver':s.get('driver'),
                                 'sample_spec':s.get('sample_specification')})
            except Exception:
                pass
        out,_=run(['pactl','-f','json','list','sources'], timeout=2)
        if out:
            try:
                for s in json.loads(out):
                    devs.append({'kind':'source','name':s.get('name'),'description':s.get('description'),
                                 'state':s.get('state'),'driver':s.get('driver')})
            except Exception:
                pass
    return devs


def usb_devices():
    devs=[]
    if which('lsusb'):
        out,_=run(['lsusb'], timeout=2)
        if out:
            for line in out.splitlines():
                m=re.match(r'Bus\s+(\d+)\s+Device\s+(\d+): ID\s+([0-9a-fA-F:]+)\s*(.*)', line)
                if m:
                    devs.append({'bus':m.group(1),'device':m.group(2),'id':m.group(3),'name':m.group(4).strip()})
    return devs


def pci_devices(limit=200):
    devs=[]
    if which('lspci'):
        out,_=run(['lspci','-mm','-nn'], timeout=2)
        if out:
            for line in out.splitlines()[:limit]:
                # "slot" "class [id]" "vendor [id]" "device [id]" ...
                parts=re.findall(r'"([^"]*)"', line)
                if len(parts)>=4:
                    devs.append({'slot':parts[0],'class':parts[1],'vendor':parts[2],'device':parts[3]})
    return devs


def monitors():
    mons=[]
    # hyprctl monitors -j (best for Hyprland)
    if which('hyprctl'):
        data,_=json_cmd(['hyprctl','monitors','-j'], timeout=1.5)
        if isinstance(data,list):
            for m in data:
                mons.append({'name':m.get('name'),'description':m.get('description'),'make':m.get('make'),
                             'model':m.get('model'),'serial':m.get('serial'),
                             'width':m.get('width'),'height':m.get('height'),'refresh_hz':m.get('refreshRate'),
                             'x':m.get('x'),'y':m.get('y'),'scale':m.get('scale'),
                             'focused':m.get('focused'),'dpms':m.get('dpmsStatus')})
            return mons
    # sysfs fallback
    for p in sorted(Path('/sys/class/drm').glob('card*-*')):
        status=read_text(p/'status')
        if status not in ('connected','disconnected'): continue
        edid_name=None
        # try modes
        modes=read_text(p/'modes')
        mons.append({'name':p.name,'status':status,'modes':(modes.splitlines()[:5] if modes else [])})
    return mons


def battery_live():
    bats=[]
    for b in sorted(Path('/sys/class/power_supply').glob('BAT*')):
        bats.append({
            'name':b.name,
            'status':read_text(b/'status'),
            'capacity_percent':read_int(b/'capacity'),
            'energy_now_uh':read_int(b/'energy_now'),
            'energy_full_uh':read_int(b/'energy_full'),
            'power_now_uw':read_int(b/'power_now'),
            'voltage_now_uv':read_int(b/'voltage_now'),
            'manufacturer':read_text(b/'manufacturer'),
            'model_name':read_text(b/'model_name'),
            'technology':read_text(b/'technology'),
        })
    # UPower summary if present
    upower=which('upower')
    summary=None
    if upower and bats:
        out,_=run([upower,'-i', f'/org/freedesktop/UPower/devices/battery_{bats[0]["name"]}'], timeout=2)
        if out:
            m=re.search(r'time to (empty|full):\s*(.*)', out)
            if m: summary={'state_hint':m.group(1),'time_remaining':m.group(2).strip()}
    return {'batteries':bats,'summary':summary}


def sensors_hwmon():
    out=[]
    for hw in sorted(Path('/sys/class/hwmon').glob('hwmon*')):
        name=read_text(hw/'name') or hw.name
        chip={'name':name,'path':str(hw),'temps':[],'fans':[],'power':[],'voltage':[]}
        for t in sorted(hw.glob('temp*_input')):
            label=read_text(t.with_name(t.name.replace('_input','_label'))) or t.name
            val=read_int(t)
            chip['temps'].append({'label':label,'celsius': round(val/1000.0,1) if val is not None else None})
        for f in sorted(hw.glob('fan*_input')):
            label=read_text(f.with_name(f.name.replace('_input','_label'))) or f.name
            chip['fans'].append({'label':label,'rpm':read_int(f)})
        for p in sorted(hw.glob('power*_input')):
            label=read_text(p.with_name(p.name.replace('_input','_label'))) or p.name
            val=read_int(p)
            chip['power'].append({'label':label,'watts': round(val/1_000_000.0,2) if val is not None else None})
        for v in sorted(hw.glob('in*_input')):
            label=read_text(v.with_name(v.name.replace('_input','_label'))) or v.name
            val=read_int(v)
            chip['voltage'].append({'label':label,'volts': round(val/1000.0,3) if val is not None else None})
        if any([chip['temps'],chip['fans'],chip['power'],chip['voltage']]):
            out.append(chip)
    return out


def system_static():
    uname=platform.uname()
    os_release={}
    for p in ('/etc/os-release','/usr/lib/os-release'):
        t=read_text(p)
        if not t: continue
        for line in t.splitlines():
            if '=' in line:
                k,v=line.split('=',1); os_release[k]=v.strip().strip('"')
        break
    return {
        'hostname': socket.gethostname(),
        'kernel': uname.release,
        'kernel_version': uname.version,
        'architecture': uname.machine,
        'os': os_release.get('PRETTY_NAME') or platform.platform(),
        'os_id': os_release.get('ID'),
        'os_version': os_release.get('VERSION_ID'),
        'python': platform.python_version(),
        'boot_time': read_boot_time(),
    }


def read_boot_time():
    try:
        with open('/proc/stat') as f:
            for line in f:
                if line.startswith('btime '):
                    ts=int(line.split()[1])
                    return datetime.fromtimestamp(ts, tz=timezone.utc).astimezone().isoformat(timespec='seconds')
    except Exception:
        return None
    return None


def collect_snapshot(prev_cpu_state=None):
    cpu = cpu_live(prev_cpu_state)
    cpu_state = cpu.pop('_state', None)
    snap = {
        'timestamp': now_iso(),
        'static': {
            'system': system_static(),
            'cpu': cpu_static(),
        },
        'live': {
            'cpu': cpu,
            'memory': memory_live(),
            'disks': disks_static_live(),
            'gpus': gpus_static_live(),
            'network': net_live(),
            'battery': battery_live(),
            'sensors': sensors_hwmon(),
            'audio': audio_devices(),
            'usb': usb_devices(),
            'monitors': monitors(),
            'pci': pci_devices(),
        },
        'meta': {
            'collector': 'hardware_probe.py',
            'version': 1,
            'notes': 'Missing values are null/unavailable; no sensitive personal data collected.'
        }
    }
    return snap, cpu_state


def flatten_for_csv(snap):
    # Produce a compact row of key live metrics; full JSON keeps detail.
    sysinfo=snap['static']['system']
    cpu=snap['static']['cpu']
    live=snap['live']
    mem=live['memory']['ram']
    swap=live['memory']['swap']
    g0=(live['gpus'] or [None])[0] or {}
    bat0=((live['battery'].get('batteries') or [None])[0]) or {}
    root_disk=None
    for d in live['disks']:
        if d.get('mountpoint')=='/': root_disk=d; break
    row={
        'timestamp': snap['timestamp'],
        'hostname': sysinfo.get('hostname'),
        'os': sysinfo.get('os'),
        'kernel': sysinfo.get('kernel'),
        'cpu_model': cpu.get('model'),
        'cpu_usage_percent': live['cpu'].get('usage_percent'),
        'cpu_temp_c': live['cpu'].get('temperature_c'),
        'load_1m': (live['cpu'].get('loadavg') or {}).get('1m'),
        'ram_used_bytes': mem.get('used_bytes'),
        'ram_total_bytes': mem.get('total_bytes'),
        'ram_used_percent': mem.get('used_percent'),
        'swap_used_bytes': swap.get('used_bytes'),
        'swap_total_bytes': swap.get('total_bytes'),
        'gpu_name': g0.get('name'),
        'gpu_usage_percent': g0.get('utilization_percent'),
        'gpu_temp_c': g0.get('temperature_c'),
        'vram_used_mb': g0.get('vram_used_mb'),
        'vram_total_mb': g0.get('vram_total_mb'),
        'root_disk_used_bytes': (root_disk or {}).get('fsused_bytes'),
        'root_disk_size_bytes': (root_disk or {}).get('size_bytes'),
        'battery_percent': bat0.get('capacity_percent'),
        'battery_status': bat0.get('status'),
    }
    return row


def to_text(snapshots):
    lines=[]
    last=snapshots[-1]
    s=last['static']['system']; c=last['static']['cpu']
    lines += [f"Daylight/Quickshell Hardware Report", f"Generated: {last['timestamp']}", ""]
    lines += ["== System ==", f"Host: {s.get('hostname')}", f"OS: {s.get('os')}", f"Kernel: {s.get('kernel')}", f"Arch: {s.get('architecture')}", ""]
    lines += ["== CPU ==", f"Model: {c.get('model')}", f"Logical cores: {c.get('logical_cores')}", f"Physical cores: {c.get('physical_cores')}", ""]
    lines += ["== Live snapshot =="]
    live=last['live']
    lines += [f"CPU usage: {live['cpu'].get('usage_percent')}%", f"CPU temp: {live['cpu'].get('temperature_c')} C"]
    mem=live['memory']['ram']; swap=live['memory']['swap']
    lines += [f"RAM: {mem.get('used_bytes')} / {mem.get('total_bytes')} bytes ({mem.get('used_percent')}%)"]
    lines += [f"Swap: {swap.get('used_bytes')} / {swap.get('total_bytes')} bytes ({swap.get('used_percent')}%)"]
    for i,g in enumerate(live['gpus'] or []):
        lines += [f"GPU[{i}]: {g.get('name')} util={g.get('utilization_percent')}% temp={g.get('temperature_c')}C vram={g.get('vram_used_mb')}/{g.get('vram_total_mb')} MB power={g.get('power_w')}W"]
    if not live['gpus']: lines += ["GPU: none detected / unavailable"]
    lines += ["", "== Disks =="]
    for d in live['disks']:
        if d.get('type') in ('disk','part','nvme','loop'):
            lines += [f"- {d.get('name')} type={d.get('type')} size={d.get('size_bytes')} mount={d.get('mountpoint')} used={d.get('fsused_bytes')} smart={((d.get('smart') or {}).get('status'))}"]
    lines += ["", "== Network =="]
    for n in live['network'].get('interfaces',[]):
        lines += [f"- {n.get('name')} ({n.get('type')}) state={n.get('state')} rx={n.get('rx_bytes')} tx={n.get('tx_bytes')} speed={n.get('speed_mbps')}Mbps"]
    lines += ["", "== Monitors =="]
    for m in live.get('monitors',[]):
        lines += [f"- {m.get('name')} {m.get('width')}x{m.get('height')}@{m.get('refresh_hz')} scale={m.get('scale')}"]
    lines += ["", "== Sensors (hwmon) =="]
    for hw in live.get('sensors',[]):
        for t in hw.get('temps',[]): lines += [f"- {hw.get('name')}/{t.get('label')}: {t.get('celsius')} C"]
        for fan in hw.get('fans',[]): lines += [f"- {hw.get('name')}/{fan.get('label')}: {fan.get('rpm')} RPM"]
    lines += ["", "== Battery =="]
    for b in (live.get('battery') or {}).get('batteries',[]):
        lines += [f"- {b.get('name')} {b.get('capacity_percent')}% status={b.get('status')}"]
    if not (live.get('battery') or {}).get('batteries',[]): lines += ["- No battery detected"]
    lines += ["", f"Samples included: {len(snapshots)}", "Notes: Missing values are unavailable; no passwords/tokens/private keys exported."]
    return "\n".join(lines) + "\n"


def cmd_snapshot(args):
    snap,_=collect_snapshot(None)
    # second quick sample for CPU percent
    time.sleep(0.2)
    snap2,_=collect_snapshot(snap['live']['cpu'].get('_state') if False else None)
    # recompute cpu with previous state
    # simpler: take two readings
    pass

def collect_snapshot_with_cpu(prev_state):
    snap, state = collect_snapshot(prev_state)
    return snap, state


def main():
    ap=argparse.ArgumentParser(description='Hardware probe/export')
    sub=ap.add_subparsers(dest='cmd', required=True)
    p_snap=sub.add_parser('snapshot')
    p_stream=sub.add_parser('stream')
    p_stream.add_argument('--interval', type=float, default=INTERVAL_DEFAULT)
    p_exp=sub.add_parser('export')
    p_exp.add_argument('--format', choices=['json','csv','txt'], required=True)
    p_exp.add_argument('--out', default='')
    p_exp.add_argument('--samples', type=int, default=1)
    p_exp.add_argument('--interval', type=float, default=1.0)
    args=ap.parse_args()

    if args.cmd=='snapshot':
        _,state=collect_snapshot(None)
        time.sleep(0.25)
        snap,_=collect_snapshot(state)
        print(json.dumps(snap, ensure_ascii=False))
        return

    if args.cmd=='stream':
        state=None
        # prime
        _,state=collect_snapshot(None)
        while True:
            time.sleep(max(0.5, args.interval))
            snap,state=collect_snapshot(state)
            print(json.dumps(snap, ensure_ascii=False), flush=True)
        return

    if args.cmd=='export':
        samples=max(1, min(120, args.samples))
        interval=max(0.2, min(10.0, args.interval))
        snaps=[]; state=None
        _,state=collect_snapshot(None)
        for i in range(samples):
            time.sleep(0.25 if i==0 else interval)
            snap,state=collect_snapshot(state)
            snaps.append(snap)
        ts=datetime.now().strftime('%Y%m%d-%H%M%S')
        out=args.out
        if not out:
            out_dir=Path(os.path.expanduser('~/Documents')) if Path(os.path.expanduser('~/Documents')).exists() else Path.cwd()
            out=str(out_dir / f'hardware-report-{ts}.{args.format}')
        outp=Path(out)
        outp.parent.mkdir(parents=True, exist_ok=True)
        if args.format=='json':
            payload={'generated_at':now_iso(),'samples':snaps,'static':snaps[-1]['static'],'latest':snaps[-1]}
            outp.write_text(json.dumps(payload, ensure_ascii=False, indent=2))
        elif args.format=='csv':
            rows=[flatten_for_csv(s) for s in snaps]
            with outp.open('w', newline='') as f:
                w=csv.DictWriter(f, fieldnames=list(rows[0].keys()))
                w.writeheader(); w.writerows(rows)
        else:
            outp.write_text(to_text(snaps))
        print(str(outp))

if __name__=='__main__':
    try:
        main()
    except KeyboardInterrupt:
        pass
