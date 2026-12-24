#!/usr/bin/env python3
"""displayctl.py - small display helper for the Settings menu.
Outputs JSON for monitors and applies monitor changes via hyprctl.
"""
import json, subprocess, sys, shutil

def run(cmd):
    return subprocess.run(cmd, capture_output=True, text=True)

def monitors():
    if not shutil.which('hyprctl'):
        return []
    r = run(['hyprctl', 'monitors', '-j'])
    if r.returncode != 0:
        return []
    try:
        data = json.loads(r.stdout)
    except Exception:
        return []
    out = []
    for m in data:
        out.append({
            'name': m.get('name',''),
            'desc': m.get('description',''),
            'w': m.get('width',0),
            'h': m.get('height',0),
            'rr': round(float(m.get('refreshRate',0)), 2),
            'scale': m.get('scale',1),
            'x': m.get('x',0), 'y': m.get('y',0),
            'focused': bool(m.get('focused')),
            'modes': m.get('availableModes',[]) or [],
        })
    return out

def apply(name, mode, scale, pos):
    # mode like "1920x1080@60" or "preferred"; pos like "auto" or "0x0"
    rule = f"{name},{mode},{pos},{scale}"
    r = run(['hyprctl', 'keyword', 'monitor', rule])
    ok = r.returncode == 0
    return {'ok': ok, 'rule': rule, 'out': (r.stdout+r.stderr).strip()}

def main():
    a = sys.argv[1:]
    if not a or a[0] == 'list':
        print(json.dumps({'ok': True, 'monitors': monitors()}))
        return
    if a[0] == 'apply' and len(a) >= 5:
        print(json.dumps(apply(a[1], a[2], a[3], a[4])))
        return
    print(json.dumps({'ok': False, 'error': 'usage: displayctl.py list | apply NAME MODE POS SCALE'}))

if __name__ == '__main__':
    main()
