#!/usr/bin/env python3
"""AUDIT-F10 fixture tests for sync_homekit.py (requires Python3 + PyYAML)."""
import json
import os
import stat
import subprocess
import sys
import tempfile

import yaml

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
SCRIPT = os.path.join(
    ROOT, "package", "silabs", "sbe-smarthome", "files", "usr", "share",
    "sbe-smarthome", "scripts", "sync_homekit.py",
)

ER_DATA = {
    "data": {
        "entities": [
            {
                "entity_id": "light.living_room",
                "device_id": "d1",
                "platform": "xiaomi_home",
                "original_name": "Living Light",
                "entity_category": None,
                "disabled_by": None,
            },
            {
                "entity_id": "switch.living_room_buzzer",
                "device_id": "d1",
                "platform": "xiaomi_home",
                "original_name": "Buzzer",
                "entity_category": None,
                "disabled_by": None,
            },
        ]
    }
}
DR_DATA = {
    "data": {
        "devices": [
            {"id": "d1", "name": "Living Room", "model": "yeelight"},
        ]
    }
}


class HALoader(yaml.SafeLoader):
    pass


def _tag_scalar(loader, node):
    return loader.construct_scalar(node)


HALoader.add_constructor("!include", _tag_scalar)
HALoader.add_constructor("!secret", lambda loader, node: "<secret:" + loader.construct_scalar(node) + ">")


class Failures:
    def __init__(self):
        self.total = 0
        self.fails = 0

    def eq(self, name, got, want):
        self.total += 1
        if got != want:
            self.fails += 1
            print("FAIL %s: got %r want %r" % (name, got, want))

    def ok(self, name, cond):
        self.total += 1
        if not cond:
            self.fails += 1
            print("FAIL %s" % name)


F = Failures()


def load_cfg(text):
    yaml.compose(text, Loader=yaml.SafeLoader)
    return yaml.load(text, Loader=HALoader)


def run_script(base, cfg_text, create_cfg=True, preset_mode=None):
    storage = os.path.join(base, ".storage")
    os.makedirs(storage, exist_ok=True)
    with open(os.path.join(storage, "core.entity_registry"), "w", encoding="utf-8") as fh:
        json.dump(ER_DATA, fh)
    with open(os.path.join(storage, "core.device_registry"), "w", encoding="utf-8") as fh:
        json.dump(DR_DATA, fh)
    cfg = os.path.join(base, "configuration.yaml")
    if create_cfg:
        with open(cfg, "w", encoding="utf-8") as fh:
            fh.write(cfg_text)
        if preset_mode is not None:
            os.chmod(cfg, preset_mode)
    env = dict(os.environ)
    env["SBE_HA_CONFIG_DIR"] = base
    proc = subprocess.run(
        [sys.executable, SCRIPT], env=env, capture_output=True, text=True, timeout=30
    )
    F.eq("script exit code", proc.returncode, 0)
    lines = [line for line in proc.stdout.splitlines() if line.strip()]
    F.ok("script stdout has JSON line (stderr=%r)" % proc.stderr[-300:], len(lines) >= 1)
    data = None
    if lines:
        try:
            data = json.loads(lines[-1])
        except ValueError:
            F.ok("stdout is JSON: %r" % lines[-1], False)
    tmp_left = []
    for name in os.listdir(base):
        if name.startswith(".sbe-") and name.endswith(".tmp"):
            tmp_left.append(name)
    F.eq("no atomic tmp residue", tmp_left, [])
    return data, cfg


def entities_path(base):
    return os.path.join(base, "sbe_homekit_entities.yaml")


def read(path):
    with open(path, encoding="utf-8") as fh:
        return fh.read()


def expected_homekit(base):
    p = entities_path(base)
    F.ok("entities file exists", os.path.exists(p))
    if not os.path.exists(p):
        return
    text = read(p)
    F.ok("entities header comment preserved", text.startswith("# Auto-curated by SBE1V1K Smart Home organizer\n"))
    F.eq("entities yaml list", yaml.safe_load(text), ["light.living_room"])
    F.ok("entities dump is block style", "light.living_room" in text and "- light.living_room" in text)


def check_generated_cfg(base, cfg_path, expect_ip=True):
    text = read(cfg_path)
    parsed = load_cfg(text)
    F.ok("cfg parses to mapping", isinstance(parsed, dict))
    hk = parsed.get("homekit") if isinstance(parsed, dict) else None
    F.ok("homekit is non-empty list", isinstance(hk, list) and len(hk) == 1)
    if isinstance(hk, list) and hk:
        entry = hk[0]
        F.eq("homekit name", entry.get("name"), "SBE1V1K 家庭中枢")
        F.eq("homekit port", entry.get("port"), 21063)
        F.eq(
            "homekit include_entities",
            entry.get("filter", {}).get("include_entities"),
            "sbe_homekit_entities.yaml",
        )
        if expect_ip:
            F.eq("advertise_ip", entry.get("advertise_ip"), "192.168.30.1")
        else:
            F.ok("no advertise_ip", "advertise_ip" not in entry)
    F.ok("sbe_hub key present", isinstance(parsed, dict) and "sbe_hub" in parsed)
    return text, parsed


# 1a. Missing configuration.yaml -------------------------------------------------
with tempfile.TemporaryDirectory() as base:
    data, cfg = run_script(base, "", create_cfg=False)
    F.eq("missing cfg ok", data.get("ok"), True)
    F.eq("missing cfg count", data.get("count"), 1)
    F.eq("missing cfg changed", data.get("changed"), True)
    expected_homekit(base)
    check_generated_cfg(base, cfg, expect_ip=False)

# 1b. Zero-byte configuration.yaml ----------------------------------------------
with tempfile.TemporaryDirectory() as base:
    data, cfg = run_script(base, "")
    F.eq("empty cfg ok", data.get("ok"), True)
    expected_homekit(base)
    check_generated_cfg(base, cfg, expect_ip=False)

# 1c. Comment-only configuration.yaml -------------------------------------------
with tempfile.TemporaryDirectory() as base:
    data, cfg = run_script(base, "# keep this comment\n")
    F.eq("comment-only cfg ok", data.get("ok"), True)
    text = read(cfg)
    F.ok("comment-only preserved", text.startswith("# keep this comment\n"))
    check_generated_cfg(base, cfg, expect_ip=False)

# 2. Legacy block with blanks/comments + other top-level tags ------------------
LEGACY = """default_config:

homeassistant:
  internal_url: "http://192.168.30.1:8123"

# user comment before
homekit:
  - name: "legacy"
    port: 1234
    filter:
      include_domains:
        - light

      # comment inside
      include_entities: !include old.yaml
# comment after block
sbe_hub:
other: !include other.yaml
secret: !secret token
"""
with tempfile.TemporaryDirectory() as base:
    data, cfg = run_script(base, LEGACY, preset_mode=0o600)
    F.eq("legacy cfg ok", data.get("ok"), True)
    F.eq("legacy cfg changed", data.get("changed"), True)
    text, parsed = check_generated_cfg(base, cfg, expect_ip=True)
    F.eq("legacy old name gone", "legacy" in text, False)
    F.eq("legacy old port gone", "port: 1234" in text, False)
    F.eq("legacy old include gone", "old.yaml" in text, False)
    F.eq("legacy single top-level homekit", sum(1 for l in text.splitlines() if l.startswith("homekit:")), 1)
    F.ok("comment after block preserved", "# comment after block" in text)
    F.ok("comment before preserved", "# user comment before" in text)
    F.eq("other !include preserved", parsed.get("other"), "other.yaml")
    F.eq("secret !secret preserved", parsed.get("secret"), "<secret:token>")
    F.eq("config file mode preserved", stat.S_IMODE(os.stat(cfg).st_mode), 0o600)

# 3. Flow-style legacy homekit value -------------------------------------------
with tempfile.TemporaryDirectory() as base:
    data, cfg = run_script(base, "homekit: {name: legacy, port: 1}\nother: x\n")
    F.eq("flow value cfg ok", data.get("ok"), True)
    text, parsed = check_generated_cfg(base, cfg, expect_ip=False)
    F.eq("flow old value gone", "legacy" in text, False)
    F.eq("flow other key kept", parsed.get("other"), "x")
    F.eq("flow single homekit", sum(1 for l in text.splitlines() if l.startswith("homekit:")), 1)

# 4. Existing include kept verbatim + idempotent --------------------------------
CONFIGURED = """homeassistant:
  internal_url: "http://192.168.30.1:8123"
homekit:
  - name: "Custom"
    port: 12345
    filter:
      include_entities: !include sbe_homekit_entities.yaml
sbe_hub:
"""
with tempfile.TemporaryDirectory() as base:
    data, cfg = run_script(base, CONFIGURED)
    F.eq("configured first ok", data.get("ok"), True)
    F.eq("configured first changed", data.get("changed"), True)
    F.eq("configured homekit text untouched", read(cfg), CONFIGURED)
    F.eq("configured entities list", yaml.safe_load(read(entities_path(base))), ["light.living_room"])
    data2, _ = run_script(base, CONFIGURED)
    F.eq("configured second ok", data2.get("ok"), True)
    F.eq("configured second idempotent", data2.get("changed"), False)
    F.eq("configured second cfg unchanged", read(cfg), CONFIGURED)

# 5. Existing include but missing sbe_hub --------------------------------------
NO_HUB = """homekit:
  - name: "Custom"
    port: 12345
    filter:
      include_entities: !include sbe_homekit_entities.yaml
"""
with tempfile.TemporaryDirectory() as base:
    data, cfg = run_script(base, NO_HUB)
    F.eq("missing hub ok", data.get("ok"), True)
    F.eq("missing hub changed", data.get("changed"), True)
    text = read(cfg)
    parsed = load_cfg(text)
    F.ok("custom homekit kept", "Custom" in text and "port: 12345" in text)
    F.ok("sbe_hub appended", isinstance(parsed, dict) and "sbe_hub" in parsed)

# 6. internal_url parsing positive/negative ------------------------------------
for label, internal, expect_ip in [
    ("http ip", 'homeassistant:\n  internal_url: "http://192.168.30.1:8123"\n', True),
    ("https", 'homeassistant:\n  internal_url: "https://192.168.30.1:8123"\n', False),
    ("hostname", 'homeassistant:\n  internal_url: "http://home.local:8123"\n', False),
    ("secret", 'homeassistant:\n  internal_url: !secret ha_url\n', False),
    ("include", "homeassistant: !include ha.yaml\n", False),
    ("none", "logger:\n  default: warning\n", False),
    ("empty", "homeassistant:\n", False),
]:
    with tempfile.TemporaryDirectory() as base:
        data, cfg = run_script(base, internal)
        F.eq("internal %s ok" % label, data.get("ok"), True)
        text, parsed = check_generated_cfg(base, cfg, expect_ip=expect_ip)
        hk = parsed.get("homekit")
        F.ok("internal %s homekit present" % label, isinstance(hk, list) and len(hk) == 1)

# 7. Type guards: homekit empty / !include -------------------------------------
for label, cfg_in in [
    ("empty homekit", "homekit:\n\nlogger:\n  default: warning\n"),
    ("include homekit", "homekit: !include hk.yaml\nlogger:\n  default: warning\n"),
]:
    with tempfile.TemporaryDirectory() as base:
        data, cfg = run_script(base, cfg_in)
        F.eq("guard %s ok" % label, data.get("ok"), True)
        text, parsed = check_generated_cfg(base, cfg, expect_ip=False)
        F.eq("guard %s old line gone" % label, "include hk.yaml" in text, False)
        F.ok("guard %s logger kept" % label, isinstance(parsed, dict) and parsed.get("logger") == {"default": "warning"})
        F.eq("guard %s homekit count" % label, sum(1 for l in text.splitlines() if l.startswith("homekit:")), 1)

# 8. Duplicate top-level homekit keys -----------------------------------------
DUP = """homekit:
  - name: "legacy"
    port: 1234

homekit:
  - name: "old-with-include"
    port: 2222
    filter:
      include_entities: !include sbe_homekit_entities.yaml
sbe_hub:
"""
with tempfile.TemporaryDirectory() as base:
    data, cfg = run_script(base, DUP)
    F.eq("dup ok", data.get("ok"), True)
    F.eq("dup changed", data.get("changed"), True)
    text, parsed = check_generated_cfg(base, cfg, expect_ip=False)
    F.eq("dup single top-level homekit", sum(1 for l in text.splitlines() if l.startswith("homekit:")), 1)
    F.eq("dup old names gone", "legacy" in text or "old-with-include" in text, False)
    F.eq("dup old ports gone", "port: 1234" in text or "port: 2222" in text, False)

# 9. EOF without trailing newline ---------------------------------------------
EOF_CFG = 'homeassistant:\n  internal_url: "http://192.168.30.1:8123"\n\nhomekit:\n  - name: legacy\n    port: 1234'
with tempfile.TemporaryDirectory() as base:
    data, cfg = run_script(base, EOF_CFG)
    F.eq("eof ok", data.get("ok"), True)
    text, parsed = check_generated_cfg(base, cfg, expect_ip=True)
    F.eq("eof legacy gone", "legacy" in text, False)
    F.eq("eof single homekit", sum(1 for l in text.splitlines() if l.startswith("homekit:")), 1)

# 10. Invalid YAML / non-mapping root / flow root: fail-closed -----------------
for label, bad in [
    ("invalid yaml", "homekit: [unclosed\n"),
    ("scalar root", "just a string\n"),
    ("flow root", "{homeassistant: {internal_url: 'http://192.168.30.1:8123'}}\n"),
]:
    with tempfile.TemporaryDirectory() as base:
        data, cfg = run_script(base, bad)
        F.eq("bad %s ok false" % label, data.get("ok"), False)
        F.eq("bad %s config untouched" % label, read(cfg), bad)
        F.ok("bad %s entities not written" % label, not os.path.exists(entities_path(base)))

if F.fails == 0:
    print("sync_homekit tests: %d PASS" % F.total)
    sys.exit(0)
print("sync_homekit tests: %d PASS / %d FAIL (total %d)" % (F.total - F.fails, F.fails, F.total))
sys.exit(1)
