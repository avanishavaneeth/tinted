#!/usr/bin/env python3
"""Prints one JSON line of basic system stats every ~1.5 s for ClockDrawer's Profile tab.

Only reads /proc, /sys and the home filesystem. No third-party packages needed.
GPU: prefers AMD/sysfs (gpu_busy_percent), then falls back to nvidia-smi if present.
"""
import glob
import json
import os
import platform
import shutil
import socket
import subprocess
import sys
import time


def read_cpu():
    with open("/proc/stat") as f:
        parts = f.readline().split()[1:]
    vals = [int(v) for v in parts]
    idle = vals[3] + (vals[4] if len(vals) > 4 else 0)
    return idle, sum(vals)


def read_mem():
    info = {}
    with open("/proc/meminfo") as f:
        for line in f:
            key, _, rest = line.partition(":")
            if key in ("MemTotal", "MemAvailable", "MemFree", "SwapTotal", "SwapFree"):
                info[key] = int(rest.split()[0]) * 1024
                if len(info) >= 5:
                    break
    total = info.get("MemTotal", 0)
    available = info.get("MemAvailable", info.get("MemFree", 0))
    swap_total = info.get("SwapTotal", 0)
    swap_free = info.get("SwapFree", 0)
    return total, max(0, total - available), swap_total, max(0, swap_total - swap_free)


def read_uptime():
    with open("/proc/uptime") as f:
        return float(f.read().split()[0])


_temp_path = None  # sensor file found on a previous call
_bat_dir = None


def _read_int(path):
    with open(path) as f:
        return int(f.read().strip())


def _read_text(path):
    with open(path) as f:
        return f.read().strip()


def _find_temp_path():
    # Prefer the CPU package sensor, fall back to the first thermal zone.
    for hwmon in sorted(glob.glob("/sys/class/hwmon/hwmon*")):
        try:
            name = _read_text(hwmon + "/name")
            if name in ("k10temp", "coretemp", "zenpower", "cpu_thermal"):
                _read_int(hwmon + "/temp1_input")
                return hwmon + "/temp1_input"
        except Exception:
            continue
    for zone in sorted(glob.glob("/sys/class/thermal/thermal_zone*")):
        try:
            _read_int(zone + "/temp")
            return zone + "/temp"
        except Exception:
            continue
    return None


def read_temp():
    global _temp_path
    if _temp_path:
        try:
            return _read_int(_temp_path) / 1000.0
        except Exception:
            _temp_path = None  # sensor vanished: look again
    _temp_path = _find_temp_path()
    if _temp_path:
        try:
            return _read_int(_temp_path) / 1000.0
        except Exception:
            _temp_path = None
    return None


def read_battery():
    global _bat_dir
    candidates = [_bat_dir] if _bat_dir else sorted(glob.glob("/sys/class/power_supply/BAT*"))
    for bat in candidates:
        try:
            level = _read_int(bat + "/capacity")
            status = _read_text(bat + "/status")
            _bat_dir = bat
            return level, status in ("Charging", "Full")
        except Exception:
            _bat_dir = None
            continue
    return None, False


def _iface_default():
    # Best-effort default route interface.
    try:
        with open("/proc/net/route") as f:
            for line in f.read().strip().splitlines()[1:]:
                parts = line.split()
                if len(parts) >= 2 and parts[1] == "00000000":
                    return parts[0]
    except Exception:
        pass
    try:
        for name in sorted(os.listdir("/sys/class/net")):
            if name == "lo":
                continue
            oper = os.path.join("/sys/class/net", name, "operstate")
            if os.path.exists(oper) and _read_text(oper) == "up":
                return name
    except Exception:
        pass
    return None


def read_net_bytes(iface):
    if not iface:
        return None, None
    base = "/sys/class/net/" + iface + "/statistics"
    try:
        return _read_int(base + "/rx_bytes"), _read_int(base + "/tx_bytes")
    except Exception:
        return None, None


def _read_file_text(path):
    try:
        with open(path) as f:
            return f.read().strip()
    except Exception:
        return None


def _find_gpu_card():
    # Prefer DRM card exposing gpu_busy_percent (common on AMD amdgpu).
    for card in sorted(glob.glob("/sys/class/drm/card[0-9]*")):
        try:
            name = ""
            driver = ""
            dev = os.path.join(card, "device")
            uevent = os.path.join(dev, "uevent")
            if os.path.exists(uevent):
                u = _read_file_text(uevent) or ""
                for line in u.splitlines():
                    if line.startswith("DRIVER="):
                        driver = line.split("=", 1)[1].strip()
            name = driver or os.path.basename(card)
            busy = os.path.join(dev, "gpu_busy_percent")
            vram_total = os.path.join(dev, "mem_info_vram_total")
            vram_used = os.path.join(dev, "mem_info_vram_used")
            temp = None
            # hwmon temp near DRM device (best effort)
            for hw in sorted(glob.glob(os.path.join(dev, "hwmon", "hwmon*", "temp1_input"))):
                temp = hw
                break
            if os.path.exists(busy) or driver in ("amdgpu", "nvidia", "nouveau", "i915", "xe"):
                return {
                    "busy": busy if os.path.exists(busy) else None,
                    "name": name,
                    "driver": driver,
                    "vram_total": vram_total if os.path.exists(vram_total) else None,
                    "vram_used": vram_used if os.path.exists(vram_used) else None,
                    "temp": temp,
                }
        except Exception:
            continue
    return None


_gpu = None
_nvidia_smi = None  # None = unknown, False = unavailable, str = path


def _find_nvidia_smi():
    global _nvidia_smi
    if _nvidia_smi is None:
        _nvidia_smi = shutil.which("nvidia-smi") or False
    return _nvidia_smi


def read_gpu_nvidia():
    # Best-effort NVIDIA fallback (read-only). Short timeout to avoid hangs.
    cmd = _find_nvidia_smi()
    if not cmd:
        return None, None
    try:
        r = subprocess.run(
            [cmd, "--query-gpu=utilization.gpu,name", "--format=csv,noheader,nounits"],
            capture_output=True,
            text=True,
            timeout=0.8,
            check=False,
        )
        if r.returncode != 0:
            return None, None
        for line in r.stdout.splitlines():
            line = line.strip()
            if not line:
                continue
            parts = [p.strip() for p in line.split(",", 1)]
            if not parts:
                continue
            usage = None
            if parts[0] and parts[0].upper() != "N/A":
                try:
                    usage = max(0.0, min(100.0, float(parts[0])))
                except Exception:
                    usage = None
            name = parts[1] if len(parts) > 1 and parts[1] else "NVIDIA"
            if usage is not None or name:
                return usage, name
    except Exception:
        return None, None
    return None, None


def read_gpu():
    global _gpu
    if _gpu is None:
        _gpu = _find_gpu_card() or False

    # 1) AMD/sysfs (or any DRM driver exposing gpu_busy_percent) first.
    if _gpu:
        usage = None
        vram_total = None
        vram_used = None
        temp = None
        busy = _gpu.get("busy")
        if busy:
            try:
                usage = max(0.0, min(100.0, float(_read_int(busy))))
            except Exception:
                usage = None
        vt = _gpu.get("vram_total")
        vu = _gpu.get("vram_used")
        tp = _gpu.get("temp")
        try:
            if vt: vram_total = _read_int(vt)
        except Exception:
            vram_total = None
        try:
            if vu: vram_used = _read_int(vu)
        except Exception:
            vram_used = None
        try:
            if tp:
                tv = _read_int(tp)
                temp = (tv / 1000.0) if tv > 1000 else float(tv)
        except Exception:
            temp = None
        if usage is not None or vram_total is not None or vram_used is not None or temp is not None:
            return usage, _gpu.get("name"), vram_total, vram_used, temp
        # Keep sysfs name as a hint, but try NVIDIA fallback for actual usage.
        n_usage, n_name = read_gpu_nvidia()
        if n_usage is not None or n_name:
            return n_usage, n_name or _gpu.get("name"), vram_total, vram_used, temp
        return None, _gpu.get("name"), vram_total, vram_used, temp

    # 2) NVIDIA fallback when no useful DRM/sysfs GPU was found.
    n_usage, n_name = read_gpu_nvidia()
    return n_usage, n_name, None, None, None


def main():
    host = socket.gethostname()
    kernel = platform.release()
    home = os.path.expanduser("~")
    prev_idle, prev_total = read_cpu()
    iface = _iface_default()
    prev_rx, prev_tx = read_net_bytes(iface)
    prev_net_t = time.time()
    time.sleep(0.4)

    while True:
        now = time.time()
        idle, total = read_cpu()
        d_idle, d_total = idle - prev_idle, total - prev_total
        prev_idle, prev_total = idle, total
        cpu = 100.0 * (1.0 - d_idle / d_total) if d_total > 0 else 0.0

        mem_total, mem_used, swap_total, swap_used = read_mem()
        disk = shutil.disk_usage(home)
        battery, charging = read_battery()

        # network rate (best-effort)
        rx, tx = read_net_bytes(iface)
        dt = max(0.1, now - prev_net_t)
        rx_rate = (rx - prev_rx) / dt if rx is not None and prev_rx is not None and rx >= prev_rx else None
        tx_rate = (tx - prev_tx) / dt if tx is not None and prev_tx is not None and tx >= prev_tx else None
        prev_rx, prev_tx, prev_net_t = rx, tx, now
        if iface is None:
            iface = _iface_default()
            prev_rx, prev_tx = read_net_bytes(iface)

        gpu_usage, gpu_name, gpu_vram_total, gpu_vram_used, gpu_temp = read_gpu()

        print(json.dumps({
            "cpu": round(max(0.0, min(100.0, cpu)), 1),
            "mem_total": mem_total,
            "mem_used": mem_used,
            "swap_total": swap_total,
            "swap_used": swap_used,
            "disk_total": disk.total,
            "disk_used": disk.total - disk.free,
            "uptime": read_uptime(),
            "load": os.getloadavg()[0],
            "temp": read_temp(),
            "battery": battery,
            "charging": charging,
            "host": host,
            "kernel": kernel,
            "net_rx_bps": rx_rate,
            "net_tx_bps": tx_rate,
            "net_iface": iface,
            "gpu_usage": gpu_usage,
            "gpu_name": gpu_name,
            "gpu_vram_total": gpu_vram_total,
            "gpu_vram_used": gpu_vram_used,
            "gpu_temp": gpu_temp,
        }), flush=True)
        time.sleep(1.5)


if __name__ == "__main__":
    try:
        main()
    except (BrokenPipeError, KeyboardInterrupt):
        sys.exit(0)
