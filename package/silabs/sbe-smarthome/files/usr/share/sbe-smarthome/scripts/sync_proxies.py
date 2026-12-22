#!/usr/bin/env python3
"""Discover LAN BLE proxy nodes on TCP/6053 and add them to Home Assistant's esphome_xiaomi_mesh entry."""
import concurrent.futures
import json
import os
import shutil
import socket

CFG = "/config/.storage/core.config_entries"
LAN_IP = os.environ.get("SBE_LAN_IP", "").strip()
NEIGH = os.environ.get("SBE_NEIGH", "")
PREFIX = ".".join(LAN_IP.split(".")[:3]) if LAN_IP.count(".") == 3 else ""


def probe(ip):
    try:
        with socket.create_connection((ip, 6053), timeout=1.2):
            return ip
    except OSError:
        return None


def main():
    cands = set()
    if LAN_IP:
        cands.add(LAN_IP)
    if PREFIX:
        for i in range(1, 21):
            cands.add(f"{PREFIX}.{i}")
    for ip in NEIGH.split(","):
        ip = ip.strip()
        if ip:
            cands.add(ip)
    ips = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=24) as ex:
        for r in ex.map(probe, sorted(cands)):
            if r:
                ips.append(r)
    ips.sort(key=lambda x: tuple(int(p) for p in x.split(".")))
    if not os.path.exists(CFG):
        print(json.dumps({"ok": False, "error": "HA 尚未初始化", "discovered": ips}))
        return
    with open(CFG, encoding="utf-8") as f:
        doc = json.load(f)
    changed = False
    added = []
    found = False
    final = []
    for entry in doc.get("data", {}).get("entries", []):
        if entry.get("domain") != "esphome_xiaomi_mesh":
            continue
        found = True
        opts = entry.setdefault("options", {})
        proxies = opts.get("proxies")
        if not isinstance(proxies, list):
            proxies = []
            opts["proxies"] = proxies
        existing = {str(p.get("host", "")).strip() for p in proxies if isinstance(p, dict)}
        for ip in ips:
            if ip not in existing:
                proxies.append({"enabled": True, "host": ip, "name": f"SBE1V1K-{ip.split('.')[-1]}", "noise_psk": "", "port": 6053})
                added.append(ip)
                changed = True
        final = [str(p.get("host", "")).strip() for p in proxies if isinstance(p, dict) and p.get("enabled", True)]
    if not found:
        print(json.dumps({"ok": False, "error": "请先在 Home Assistant 添加 ESPHome Xiaomi BLE Mesh 集成", "discovered": ips}))
        return
    if changed:
        shutil.copy2(CFG, CFG + ".sbe.bak")
        tmp = CFG + ".sbe.tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(doc, f, ensure_ascii=False, indent=2)
        os.replace(tmp, CFG)
    print(json.dumps({"ok": True, "changed": changed, "added": added, "proxies": final, "discovered": ips}))


if __name__ == "__main__":
    main()
