#!/usr/bin/env python3
"""Measure MessengerShell's real resource use: app + the WebKit XPC processes it spawned.

Usage: tools/bench.py [--label NAME] [--hold SECONDS] [--env KEY=VAL ...]
Launches a fresh instance in selftest mode (offscreen, shares the logged-in session), waits for the page to render,
then reports physical footprint (MB, what Activity Monitor shows) and CPU% per process, summed.
WebKit's XPC services are not children of the app, so they are found as "new WebKit processes since launch";
close Safari/other WebKit apps while measuring for clean numbers. Prints one JSON line.
"""
import argparse, json, os, re, subprocess, sys, time

APP = os.path.join(os.path.dirname(__file__), "..", "build", "MessengerShell.app", "Contents", "MacOS", "MessengerShell")

def webkit_pids():
    out = subprocess.run(["ps", "-axo", "pid=,time=,comm="], capture_output=True, text=True).stdout
    res = {}
    for line in out.splitlines():
        m = re.match(r"\s*(\d+)\s+(\S+)\s+(.*)", line)
        if m and "com.apple.WebKit." in m.group(3):
            res[int(m.group(1))] = (cpu_seconds(m.group(2)), m.group(3).rsplit("/", 1)[-1])
    return res

def cpu_seconds(t):
    parts = t.replace("-", ":").split(":")
    secs = 0.0
    for p in parts:
        secs = secs * 60 + float(p)
    return secs

def cpu_of(pid):
    out = subprocess.run(["ps", "-o", "time=", "-p", str(pid)], capture_output=True, text=True).stdout.strip()
    return cpu_seconds(out) if out else None

def footprint_mb(pid):
    out = subprocess.run(["footprint", "-p", str(pid)], capture_output=True, text=True).stdout
    m = re.search(r"Footprint:\s+([\d.]+)\s+(KB|MB|GB)", out)
    if not m:
        return None
    v = float(m.group(1))
    return v / 1024 if m.group(2) == "KB" else v * 1024 if m.group(2) == "GB" else v

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--label", default="run")
    ap.add_argument("--hold", type=int, default=30)
    ap.add_argument("--at", type=int, help="sample this many seconds after the page rendered (default: hold-4, max 10)")
    ap.add_argument("--env", action="append", default=[])
    ap.add_argument("--url")
    ap.add_argument("--visible", action="store_true", help="keep the window on screen (matches what a user sees; offscreen under-reports)")
    ap.add_argument("--size", help="window content size WxH (with --visible)")
    ap.add_argument("--eval", help="JS file to run in the page (counts only); its result is printed as `page`")
    a = ap.parse_args()
    before = set(webkit_pids())
    env = dict(os.environ)
    for kv in a.env:
        k, v = kv.split("=", 1)
        env[k] = v
    args = [APP, "--selftest", "--selftest-hold", str(a.hold)]
    if a.url:
        args += ["--selftest-url", a.url]
    if a.visible:
        args += ["--selftest-visible"]
    if a.size:
        args += ["--selftest-size", a.size]
    if a.eval:
        args += ["--selftest-eval", a.eval]
    proc = subprocess.Popen(args, stdout=subprocess.PIPE, text=True, env=env)
    selftest = None
    page = None
    for line in proc.stdout:  # blocks until the page rendered and probes ran
        if line.startswith("EVAL "):
            try:
                page = json.loads(line[5:])
            except ValueError:
                page = line[5:].strip()
        if line.startswith("SELFTEST "):
            selftest = json.loads(line[9:])
            break
    mine = lambda: {p: v for p, v in webkit_pids().items() if p not in before}
    t0 = time.time()
    c0 = {p: v[0] for p, v in mine().items()}
    c0[proc.pid] = cpu_of(proc.pid)
    time.sleep(a.at if a.at else min(10, a.hold - 4))
    procs = mine()
    rows, total, cpu = [], 0.0, 0.0
    dt = time.time() - t0
    for pid in [proc.pid] + sorted(procs):
        mb = footprint_mb(pid)
        c1 = cpu_of(pid)
        pct = round(100 * (c1 - c0[pid]) / dt, 1) if pid in c0 and c1 is not None and c0[pid] is not None else None
        name = "MessengerShell" if pid == proc.pid else procs[pid][1]
        rows.append({"pid": pid, "name": name, "mb": round(mb, 1) if mb is not None else None, "cpu": pct})
        total += mb or 0
        cpu += pct or 0
    proc.terminate()
    try:
        proc.wait(timeout=5)
    except subprocess.TimeoutExpired:
        proc.kill()
    ok = bool(selftest) and selftest.get("bridgeOK")
    print(json.dumps({"label": a.label, "env": a.env, "selftestOK": ok, "totalMB": round(total, 1),
                      "cpuPercent": round(cpu, 1), "page": page, "procs": rows}))

main()
