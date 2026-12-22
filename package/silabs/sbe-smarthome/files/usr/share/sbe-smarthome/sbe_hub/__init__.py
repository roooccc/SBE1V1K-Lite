"""Expose the HomeKit pairing QR/pincode and make Identify blink the entity."""
import asyncio
import json
import os
from datetime import timedelta

from homeassistant.core import HomeAssistant
from homeassistant.helpers.event import async_track_time_interval
from homeassistant.helpers.typing import ConfigType

DOMAIN = "sbe_hub"
QR_PATH = "/config/sbe_homekit_qr.json"


async def async_setup(hass: HomeAssistant, config: ConfigType) -> bool:
    last = {"raw": ""}
    hooked = set()

    def write(payload):
        raw = json.dumps(payload, ensure_ascii=False)
        if raw == last["raw"]:
            return
        tmp = QR_PATH + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            f.write(raw)
        os.replace(tmp, QR_PATH)
        last["raw"] = raw

    async def blink(entity_id):
        dom = entity_id.split(".", 1)[0]
        try:
            await hass.services.async_call(dom, "toggle", {"entity_id": entity_id}, blocking=False)
            await asyncio.sleep(1.0)
            await hass.services.async_call(dom, "toggle", {"entity_id": entity_id}, blocking=False)
        except Exception:
            pass

    def hook_identify(rd):
        bridge = getattr(rd.homekit, "bridge", None)
        if not bridge or not getattr(bridge, "accessories", None):
            return
        for acc in list(bridge.accessories.values()):
            aid = getattr(acc, "aid", None)
            if aid in hooked:
                continue
            eid = getattr(acc, "entity_id", "") or ""
            if "." not in eid or eid.split(".", 1)[0] not in ("light", "switch"):
                continue
            try:
                svc = acc.get_service("AccessoryInformation")
                ch = svc.get_characteristic("Identify") if svc else None
                if ch:
                    def make_cb(target):
                        def cb(_val):
                            hass.loop.call_soon_threadsafe(lambda: hass.async_create_task(blink(target)))
                        return cb
                    ch.setter_callback = make_cb(eid)
                    hooked.add(aid)
            except Exception:
                pass

    async def refresh(_now=None):
        entries = hass.config_entries.async_entries("homekit")
        if not entries:
            await hass.async_add_executor_job(write, {"ready": False, "paired": False, "pincode": "", "qr_svg": ""})
            return
        rd = getattr(entries[0], "runtime_data", None)
        if not rd or not getattr(rd, "homekit", None) or not getattr(rd.homekit, "driver", None):
            await hass.async_add_executor_job(write, {"ready": False, "paired": False, "pincode": "", "qr_svg": ""})
            return
        hook_identify(rd)
        st = rd.homekit.driver.state
        paired = bool(getattr(st, "paired", False))
        pin = getattr(st, "pincode", b"")
        pin = pin.decode("utf-8", errors="ignore") if isinstance(pin, (bytes, bytearray)) else str(pin or "")
        qr = getattr(rd, "pairing_qr", None)
        qr_svg = qr.decode("utf-8", errors="ignore") if isinstance(qr, (bytes, bytearray)) else ""
        await hass.async_add_executor_job(write, {
            "ready": True,
            "paired": paired,
            "pincode": "" if paired else pin,
            "qr_svg": "" if paired else qr_svg,
        })

    async_track_time_interval(hass, refresh, timedelta(seconds=3))
    hass.async_create_task(refresh())
    return True
