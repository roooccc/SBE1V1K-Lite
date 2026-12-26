#!/usr/bin/env python3
"""Curate Home Assistant entities for the Apple HomeKit bridge and remove Mi Home sub-switch noise."""
import collections
import ipaddress
import json
import os
import re
import stat
import tempfile
import urllib.parse

import yaml

BASE = os.environ.get("SBE_HA_CONFIG_DIR", "/config")
ER = os.path.join(BASE, ".storage", "core.entity_registry")
DR = os.path.join(BASE, ".storage", "core.device_registry")
OUT = os.path.join(BASE, "sbe_homekit_entities.yaml")
CFG = os.path.join(BASE, "configuration.yaml")

JUNK = re.compile(
    r"(flex_switch|anti_flicker|sleep_aid|wake_up|remote_control|brightness|colortemperature|"
    r"custom_light|night_light|toggle|indicator|child_lock|children_lock|physical_controls_locked|"
    r"buzzer|_led|alarm|screen|sound|wireless|watermark|glimmer|tracking|distortion|"
    r"motion_detection|face_detection|mute|recirculation|preheater|defrost|eco_|heater_|dryer_|"
    r"sleep_mode|favorite_on|wind_sensation|rf_disable|delay_on|delay_off|power_limit|over_power)", re.I,
)


class ConfigLoader(yaml.SafeLoader):
    pass


def _construct_tag(loader, suffix, node):
    if isinstance(node, yaml.ScalarNode):
        return loader.construct_scalar(node)
    if isinstance(node, yaml.SequenceNode):
        return loader.construct_sequence(node)
    if isinstance(node, yaml.MappingNode):
        return loader.construct_mapping(node)
    return None


ConfigLoader.add_multi_constructor("!", _construct_tag)


class IncludeRef(str):
    pass


class HomeKitDumper(yaml.SafeDumper):
    pass


def _represent_include(dumper, data):
    return dumper.represent_scalar("!include", str(data))


HomeKitDumper.add_representer(IncludeRef, _represent_include)


def _atomic_write(path, text):
    parent = os.path.dirname(path) or "."
    os.makedirs(parent, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".sbe-", suffix=".tmp", dir=parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(text)
            fh.flush()
            os.fsync(fh.fileno())
        try:
            mode = stat.S_IMODE(os.stat(path).st_mode)
            os.chmod(tmp, mode)
        except OSError:
            os.chmod(tmp, 0o644)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def _content_end(node):
    if isinstance(node, yaml.ScalarNode):
        return node.end_mark.index
    if isinstance(node, (yaml.SequenceNode, yaml.MappingNode)):
        if node.flow_style:
            return node.end_mark.index
        ends = []
        for item in node.value:
            if isinstance(item, tuple):
                ends.append(_content_end(item[1]))
            else:
                ends.append(_content_end(item))
        if ends:
            return max(ends)
        return node.end_mark.index
    return node.end_mark.index


def _top_keys(root, name):
    if not isinstance(root, yaml.MappingNode):
        return []
    return [(key, val) for key, val in root.value if key.value == name]


def _section_span(text, key_node, value_node):
    start = key_node.start_mark.index
    line_start = text.rfind("\n", 0, start) + 1
    if text[line_start:start] != "":
        raise ValueError("top-level key is not at line start")
    end = _content_end(value_node)
    nl = text.find("\n", end)
    end = len(text) if nl < 0 else nl + 1
    return start, end


def _append_yaml(text, block):
    if not block.endswith("\n"):
        block += "\n"
    if text.strip() == "":
        return block
    if not text.endswith("\n"):
        text += "\n"
    return text.rstrip("\n") + "\n\n" + block


def _has_our_include(data):
    if not isinstance(data, dict):
        return False
    hk = data.get("homekit")
    if isinstance(hk, list):
        entries = hk
    elif isinstance(hk, dict):
        entries = [hk]
    else:
        entries = []
    for ent in entries:
        if not isinstance(ent, dict):
            continue
        flt = ent.get("filter")
        if isinstance(flt, dict) and flt.get("include_entities") == "sbe_homekit_entities.yaml":
            return True
    return False


def _desired_homekit(ip):
    entry = {
        "name": "SBE1V1K 家庭中枢",
        "port": 21063,
    }
    if ip:
        entry["advertise_ip"] = ip
    entry["filter"] = {
        "include_entities": IncludeRef("sbe_homekit_entities.yaml"),
    }
    return [entry]


def _advertise_ip(data):
    if not isinstance(data, dict):
        return None
    homeassistant = data.get("homeassistant")
    if not isinstance(homeassistant, dict):
        return None
    url = homeassistant.get("internal_url")
    if not isinstance(url, str):
        return None
    try:
        parsed = urllib.parse.urlparse(url)
        if parsed.scheme != "http" or not parsed.hostname:
            return None
        return str(ipaddress.IPv4Address(parsed.hostname))
    except ValueError:
        return None


def _update_config(cfg_text, ip, data=None):
    root = yaml.compose(cfg_text, Loader=yaml.SafeLoader)
    if root is not None and not isinstance(root, yaml.MappingNode):
        raise ValueError("configuration.yaml root is not a mapping")
    if root is not None and root.flow_style:
        raise ValueError("flow-style root mapping is not supported")
    if data is None:
        data = yaml.load(cfg_text, Loader=ConfigLoader)
    if data is None:
        data = {}
    if not isinstance(data, dict):
        raise ValueError("configuration.yaml root is not a mapping")

    hk_nodes = _top_keys(root, "homekit")
    changed = False
    text = cfg_text
    if not (len(hk_nodes) == 1 and _has_our_include(data)):
        block = yaml.dump(
            {"homekit": _desired_homekit(ip)},
            Dumper=HomeKitDumper,
            allow_unicode=True,
            sort_keys=False,
            default_flow_style=False,
        )
        if hk_nodes:
            spans = [_section_span(cfg_text, key, val) for key, val in hk_nodes]
            for start, end in reversed(spans[1:]):
                text = text[:start] + text[end:]
            first_start, first_end = spans[0]
            text = text[:first_start] + block + text[first_end:]
        else:
            text = _append_yaml(text, block)
        changed = True

    new_root = yaml.compose(text, Loader=yaml.SafeLoader)
    if not _top_keys(new_root, "sbe_hub"):
        text = _append_yaml(
            text,
            yaml.safe_dump({"sbe_hub": None}, allow_unicode=True, sort_keys=False, default_flow_style=False),
        )
        changed = True
    return text, changed


def main():
    if not os.path.exists(ER) or not os.path.exists(DR):
        print(json.dumps({"ok": False, "error": "HA 尚未初始化", "count": 0, "changed": False}))
        return
    with open(ER, encoding="utf-8") as fh:
        er = json.load(fh).get("data", {}).get("entities", [])
    with open(DR, encoding="utf-8") as fh:
        dr = json.load(fh).get("data", {}).get("devices", [])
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
    new_yaml = "# Auto-curated by SBE1V1K Smart Home organizer\n" + yaml.safe_dump(
        picked, allow_unicode=True, default_flow_style=False, sort_keys=False)
    old = ""
    if os.path.exists(OUT):
        with open(OUT, encoding="utf-8") as fh:
            old = fh.read()
    entities_changed = new_yaml != old
    cfg = ""
    if os.path.exists(CFG):
        try:
            with open(CFG, encoding="utf-8") as fh:
                cfg = fh.read()
        except OSError:
            print(json.dumps({"ok": False, "error": "configuration.yaml 解析失败", "count": 0, "changed": False}))
            return
    try:
        data = yaml.load(cfg, Loader=ConfigLoader)
        if data is None:
            data = {}
        if not isinstance(data, dict):
            raise ValueError("configuration.yaml root is not a mapping")
        ip = _advertise_ip(data)
        new_cfg, cfg_changed = _update_config(cfg, ip, data)
    except (yaml.YAMLError, ValueError):
        print(json.dumps({"ok": False, "error": "configuration.yaml 解析失败", "count": 0, "changed": False}))
        return
    changed = entities_changed or cfg_changed
    if changed:
        try:
            if entities_changed:
                _atomic_write(OUT, new_yaml)
            if cfg_changed:
                _atomic_write(CFG, new_cfg)
        except OSError:
            print(json.dumps({"ok": False, "error": "写入失败", "count": 0, "changed": False}))
            return
    print(json.dumps({"ok": True, "count": len(picked), "changed": changed}))


if __name__ == "__main__":
    main()
