#!/usr/bin/env python3
"""Curate Home Assistant entities for the Apple HomeKit bridge and remove Mi Home sub-switch noise."""
import collections
import json
import os
import re

ER = "/config/.storage/core.entity_registry"
DR = "/config/.storage/core.device_registry"
OUT = "/config/sbe_homekit_entities.yaml"
CFG = "/config/configuration.yaml"

JUNK = re.compile(
    r"(flex_switch|anti_flicker|sleep_aid|wake_up|remote_control|brightness|colortemperature|"
    r"custom_light|night_light|toggle|indicator|child_lock|children_lock|physical_controls_locked|"
    r"buzzer|_led|alarm|screen|sound|wireless|watermark|glimmer|tracking|distortion|"
    r"motion_detection|face_detection|mute|recirculation|preheater|defrost|eco_|heater_|dryer_|"
    r"sleep_mode|favorite_on|wind_sensation|rf_disable|delay_on|delay_off|power_limit|over_power)", re.I,
)


def main():
    if not os.path.exists(ER) or not os.path.exists(DR):
        print(json.dumps({"ok": False, "error": "HA 尚未初始化", "count": 0, "changed": False}))
        return
    er = json.load(open(ER, encoding="utf-8")).get("data", {}).get("entities", [])
    dr = json.load(open(DR, encoding="utf-8")).get("data", {}).get("devices", [])
    dev_map = {d["id"]: d for d in dr}
    by_dev = collections.defaultdict(list)
    for e in er:
        if e.get("disabled_by") or e.get("entity_category") in ("config", "diagnostic"):
            continue
        oname = (e.get("original_name") or "").strip()
        if oname.startswith("*"):
            continue
        by_dev[e.get("device_id")].append(e)
    mesh_names = set()
    for did, ents in by_dev.items():
        if any(e.get("platform") == "esphome_xiaomi_mesh" for e in ents):
            d = dev_map.get(did, {})
            dn = (d.get("name_by_user") or d.get("name") or "").strip()
            if dn:
                mesh_names.add(dn)
    picked = []
    seen = set()

    def add(eid):
        if eid not in seen:
            seen.add(eid)
            picked.append(eid)

    for did, ents in by_dev.items():
        dev = dev_map.get(did, {})
        dname = (dev.get("name_by_user") or dev.get("name") or "").strip()
        model = (dev.get("model") or "").lower()
        platforms = {e.get("platform") for e in ents}
        if "camera" in model or re.match(r"^Mesh [0-9A-Fa-f]{2}:[0-9A-Fa-f]{2}$", dname):
            continue
        if platforms == {"xiaomi_home"} and dname in mesh_names:
            continue
        doms = collections.defaultdict(list)
        for e in ents:
            doms[e["entity_id"].split(".", 1)[0]].append(e)
        done = False
        for pd in ("climate", "cover", "fan", "lock", "humidifier", "vacuum"):
            for e in doms[pd]:
                add(e["entity_id"])
                done = True
        if done:
            continue
        lights = [e for e in doms["light"] if "indicator" not in e["entity_id"].lower()]
        if lights:
            for e in lights:
                add(e["entity_id"])
            continue
        sw = []
        for e in doms["switch"]:
            eid = e["entity_id"]
            if JUNK.search(eid):
                continue
            if e.get("platform") == "xiaomi_home" and "_on_p_" not in eid:
                continue
            sw.append(e)
        if sw:
            for e in sw:
                add(e["entity_id"])
            continue
        for e in doms["binary_sensor"]:
            dc = e.get("original_device_class") or e.get("device_class") or ""
            if dc in ("motion", "occupancy", "door", "window", "opening", "moisture", "smoke", "gas"):
                add(e["entity_id"])
        for e in doms["sensor"]:
            dc = e.get("original_device_class") or e.get("device_class") or ""
            if dc in ("temperature", "humidity"):
                add(e["entity_id"])
    picked = picked[:145]
    if not picked:
        print(json.dumps({"ok": True, "count": 0, "changed": False}))
        return
    new_yaml = "# Auto-curated by SBE1V1K Smart Home organizer\n" + "".join(f"- {eid}\n" for eid in picked)
    old = open(OUT, encoding="utf-8").read() if os.path.exists(OUT) else ""
    changed = new_yaml != old
    if changed:
        open(OUT, "w", encoding="utf-8").write(new_yaml)
    cfg = open(CFG, encoding="utf-8").read() if os.path.exists(CFG) else ""
    m = re.search(r'internal_url:\s*"?http://([0-9.]+):8123', cfg)
    adv = f'    advertise_ip: "{m.group(1)}"\n' if m else ""
    block = (
        'homekit:\n  - name: "SBE1V1K 家庭中枢"\n    port: 21063\n' + adv +
        '    filter:\n      include_entities: !include sbe_homekit_entities.yaml\n'
    )
    if "sbe_homekit_entities.yaml" not in cfg:
        clean = re.sub(r'(?m)^homekit:\n(?:[ \t]+.*\n)*', '', cfg).rstrip() + "\n\n" + block
        open(CFG, "w", encoding="utf-8").write(clean)
        changed = True
    print(json.dumps({"ok": True, "count": len(picked), "changed": changed}))


if __name__ == "__main__":
    main()
