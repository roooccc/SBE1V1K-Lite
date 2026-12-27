#!/usr/bin/env python3
"""PTY end-to-end tests for sbe-bt-flash (AUDIT-F11).

Requires Linux Python3 (pty) plus executable host SBE_BT_HANDSHAKE and lrzsz
SBE_BT_SX (or sx on PATH). The repository does not ship helper/sx binaries.
"""
import errno
import os
import pty
import select
import shutil
import subprocess
import sys
import tempfile
import time

TOP = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
FLASH = os.path.join(TOP, "package", "silabs", "sbe-bt", "files", "usr", "sbin", "sbe-bt-flash")
HANDSHAKE = os.environ.get("SBE_BT_HANDSHAKE", "")
SX = os.environ.get("SBE_BT_SX", "") or shutil.which("sx") or ""
if os.path.sep in HANDSHAKE:
    HANDSHAKE = os.path.abspath(HANDSHAKE)
if os.path.sep in SX:
    SX = os.path.abspath(SX)

SIZE = 231684
BLOCK = 128
BLOCKS = (SIZE + BLOCK - 1) // BLOCK
FIRMWARE = bytes(((i * 37 + 11) & 0xFF) for i in range(SIZE))
FIRMWARE_PATH = None
ROOT = None
PASS = 0
FAIL = 0


def check(name, cond, detail=""):
    global PASS, FAIL
    if cond:
        PASS += 1
    else:
        FAIL += 1
        print("FAIL: %s%s" % (name, (" [" + detail + "]") if detail else ""))


def make_crc_table():
    table = []
    for i in range(256):
        crc = i << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x1021) & 0xFFFF if crc & 0x8000 else (crc << 1) & 0xFFFF
        table.append(crc)
    return table


CRC_TABLE = make_crc_table()


def crc16_xmodem(data):
    crc = 0
    for b in data:
        crc = ((crc << 8) & 0xFFFF) ^ CRC_TABLE[((crc >> 8) ^ b) & 0xFF]
    return crc


def write_script(path, text):
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)
    os.chmod(path, 0o755)


class Case:
    def __init__(self, name):
        self.dir = tempfile.mkdtemp(prefix=name + "-", dir=ROOT)
        self.bin = os.path.join(self.dir, "bin")
        self.gpio = os.path.join(self.dir, "gpio")
        os.makedirs(self.bin)
        for n in (554, 576):
            os.makedirs(os.path.join(self.gpio, "gpio%d" % n))
        self.ctl_log = os.path.join(self.dir, "ctl.log")
        self.kill_log = os.path.join(self.dir, "kill.log")
        self.hs_log = os.path.join(self.dir, "hs.log")
        self.sx_args_log = os.path.join(self.dir, "sx-args.log")
        self.sx_call_log = os.path.join(self.dir, "sx-call.log")
        self.sleep = os.path.join(self.bin, "sleep")
        self.killall = os.path.join(self.bin, "killall")
        self.btctl = os.path.join(self.bin, "sbe-bt-init")
        self.hs_ok = os.path.join(self.bin, "handshake-ok")
        self.sx_fake = os.path.join(self.bin, "sx-fake")
        self.sx_spy = os.path.join(self.bin, "sx-spy")
        write_script(self.sleep, "#!/bin/sh\nexit 0\n")
        write_script(self.killall, '#!/bin/sh\nprintf \'%s\\n\' "$*" >> "$KILLALL_LOG"\nexit 0\n')
        write_script(self.btctl, '#!/bin/sh\nprintf \'%s\\n\' "$1" >> "$CTL_LOG"\nexit 0\n')
        write_script(self.hs_ok, '#!/bin/sh\nprintf \'%s\\n\' "$*" >> "$HS_LOG"\nexit 0\n')
        write_script(self.sx_fake, '#!/bin/sh\nprintf \'%s\\n\' "$*" >> "$SX_ARGS_LOG"\nexit "${FAKE_SX_RC:-7}"\n')
        write_script(self.sx_spy, '#!/bin/sh\nprintf \'%s\\n\' "$*" >> "$SX_CALL_LOG"\nexec "$REAL_SX" "$@"\n')
        self.env_base = os.environ.copy()
        self.env_base.update({
            "PATH": self.bin + os.pathsep + self.env_base.get("PATH", ""),
            "SBE_BT_GPIO_DIR": self.gpio,
            "SBE_BT_CTL": self.btctl,
            "SBE_BT_KILLALL": self.killall,
            "SBE_BT_HANDSHAKE": HANDSHAKE,
            "SBE_BT_SX": self.sx_spy,
            "CTL_LOG": self.ctl_log,
            "KILLALL_LOG": self.kill_log,
            "HS_LOG": self.hs_log,
            "SX_ARGS_LOG": self.sx_args_log,
            "SX_CALL_LOG": self.sx_call_log,
            "REAL_SX": SX,
        })

    def env(self, **extra):
        env = self.env_base.copy()
        env.update(extra)
        return env

    def read(self, path):
        try:
            with open(path, "r", encoding="utf-8", errors="replace") as f:
                return f.read()
        except OSError:
            return ""

    def gpio_value(self, n):
        return self.read(os.path.join(self.gpio, "gpio%d" % n, "value")).strip()

    def gpio_untouched(self, n):
        base = os.path.join(self.gpio, "gpio%d" % n)
        return not os.path.exists(os.path.join(base, "value")) and not os.path.exists(os.path.join(base, "direction"))


def run_simple(case, args, env_extra=None, timeout=30):
    env = case.env(**(env_extra or {}))
    return subprocess.run([FLASH] + args, env=env, cwd=case.dir, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, timeout=timeout)


def pty_session(case, args, scenario="normal", cwd=None, timeout=35, faults=None):
    """Run sbe-bt-flash with a pty whose master emulates Gecko + XMODEM receiver."""
    faults = faults or {}
    master, slave = pty.openpty()
    devname = os.ttyname(slave)
    out_path = os.path.join(case.dir, "flash.out")
    err_path = os.path.join(case.dir, "flash.err")
    env = case.env(SBE_BT_DEV=devname)
    with open(out_path, "wb") as out_f, open(err_path, "wb") as err_f:
        proc = subprocess.Popen([FLASH] + args, cwd=cwd or case.dir, env=env, stdin=subprocess.DEVNULL,
                                stdout=out_f, stderr=err_f, close_fds=True)
    os.close(slave)
    os.set_blocking(master, False)

    def mwrite(data):
        for _ in range(2):
            try:
                os.write(master, data)
                return True
            except BlockingIOError:
                _, w, _ = select.select([], [master], [], 0.1)
                if not w:
                    return False
            except OSError as e:
                if e.errno in (errno.EIO, errno.EPIPE):
                    return False
                raise
        return False

    stats = {
        "c_writes": 0, "checksum_packets": 0, "crc_packets": 0, "crc_errors": 0,
        "seq_errors": 0, "naks": 0, "eot_acked": 0, "unexpected_crc": 0,
        "accepted": 0, "payload": bytearray(), "elapsed": 0.0,
    }
    buf = bytearray()
    seen_nl = False
    seen_one = False
    first_soh = False
    nak_used = False
    slow_used = False
    next_c = None
    start = time.monotonic()
    deadline = start + timeout
    killed = False

    while True:
        now = time.monotonic()
        if now > deadline:
            killed = True
            proc.kill()
            break
        if scenario == "normal" and seen_one and next_c is not None and not first_soh and now >= next_c:
            if mwrite(b"C"):
                stats["c_writes"] += 1
            next_c = now + 1.0
        got_data = False
        ready, _, _ = select.select([master], [], [], 0.05)
        if ready:
            while True:
                try:
                    chunk = os.read(master, 4096)
                except BlockingIOError:
                    break
                except OSError as e:
                    if e.errno == errno.EIO:
                        break
                    raise
                if not chunk:
                    break
                got_data = True
                for b in chunk:
                    if not seen_nl and b == 0x0A:
                        seen_nl = True
                        if scenario != "no_prompt":
                            mwrite(b"Gecko Bootloader\r\nBL > ")
                    if scenario in ("normal", "no_c") and not seen_one and b == ord("1"):
                        seen_one = True
                        mwrite(b"\r\nbegin upload\r\n")
                        if scenario == "normal":
                            next_c = time.monotonic() + 0.05
                    buf.append(b)
                # parse protocol bytes (stray helper newline/'1' bytes are skipped)
                while buf:
                    if buf[0] in (0x01, 0x04, 0x18):
                        break
                    del buf[0]
                while buf:
                    if buf[0] == 0x18:
                        del buf[0]
                        continue
                    if buf[0] == 0x04:
                        del buf[0]
                        mwrite(b"\x06")
                        stats["eot_acked"] += 1
                        continue
                    if buf[0] != 0x01:
                        break
                    if scenario == "no_c":
                        if len(buf) < 132:
                            break
                        if len(buf) >= 133:
                            stats["unexpected_crc"] += 1
                        pkt = bytes(buf[:132])
                        del buf[:132]
                        payload = pkt[3:131]
                        if ((sum(payload) & 0xFF) == pkt[131]) and ((pkt[1] + pkt[2]) & 0xFF) == 0xFF:
                            stats["checksum_packets"] += 1
                            first_soh = True
                            mwrite(b"\x18\x18")
                        else:
                            mwrite(b"\x15")
                        continue
                    if len(buf) < 133:
                        break
                    pkt = bytes(buf[:133])
                    del buf[:133]
                    first_soh = True
                    seq = pkt[1]
                    inv = pkt[2]
                    payload = pkt[3:131]
                    want_crc = (pkt[131] << 8) | pkt[132]
                    expected = (stats["accepted"] + 1) & 0xFF
                    if seq != expected or ((seq + inv) & 0xFF) != 0xFF:
                        stats["seq_errors"] += 1
                        mwrite(b"\x15")
                        continue
                    if crc16_xmodem(payload) != want_crc:
                        stats["crc_errors"] += 1
                        mwrite(b"\x15")
                        continue
                    if faults.get("nak_first") and not nak_used:
                        nak_used = True
                        stats["naks"] += 1
                        mwrite(b"\x15")
                        continue
                    if faults.get("slow_first") and not slow_used:
                        slow_used = True
                        time.sleep(3.5)
                    stats["crc_packets"] += 1
                    stats["accepted"] += 1
                    stats["payload"].extend(payload)
                    mwrite(b"\x06")
        if proc.poll() is not None and not got_data:
            break

    if proc.poll() is None:
        proc.wait(timeout=5)
    stats["rc"] = proc.returncode
    stats["elapsed"] = time.monotonic() - start
    stats["killed"] = killed
    try:
        os.close(master)
    except OSError:
        pass
    stats["out"] = case.read(out_path)
    stats["err"] = case.read(err_path)
    return stats


def payload_ok(stats):
    if stats["accepted"] != BLOCKS or len(stats["payload"]) != BLOCKS * BLOCK:
        return False
    if bytes(stats["payload"][:SIZE]) != FIRMWARE:
        return False
    return all(b == 0x1A for b in stats["payload"][SIZE:])


def logs_ok(case, ctl=None, kill=None):
    ctl = case.read(case.ctl_log).split() if ctl is None else ctl
    kill = case.read(case.kill_log) if kill is None else kill
    ok = True
    if "stop" not in ctl or "start" not in ctl:
        ok = False
    for name in ("cpcd", "cpc_hci_bridge", "btattach", "bluetoothd"):
        if name not in kill:
            ok = False
    if case.gpio_value(576) != "1" or case.gpio_value(554) != "1":
        ok = False
    return ok


def main():
    global ROOT, FIRMWARE_PATH
    if not HANDSHAKE or not os.access(HANDSHAKE, os.X_OK) or not SX or not os.access(SX, os.X_OK):
        print("SKIP: set SBE_BT_HANDSHAKE and SBE_BT_SX to executable host helper and lrzsz sx")
        return 0
    ROOT = tempfile.mkdtemp(prefix="sbe-bt-flash-test-")
    try:
        FIRMWARE_PATH = os.path.join(ROOT, "firmware.gbl")
        with open(FIRMWARE_PATH, "wb") as f:
            f.write(FIRMWARE)

        # 1. Full 231,684-byte transfer with real Gecko precursor + periodic C resend.
        c = Case("full")
        st = pty_session(c, [FIRMWARE_PATH])
        check("full transfer exits 0", st["rc"] == 0, "rc=%r err=%s" % (st["rc"], st["err"][-200:]))
        check("full transfer sends 1811 CRC blocks with matching payload + SUB padding",
              payload_ok(st), "accepted=%d len=%d crc_err=%d seq_err=%d" %
              (st["accepted"], len(st["payload"]), st["crc_errors"], st["seq_errors"]))
        check("full transfer ACKs EOT", st["eot_acked"] >= 1)
        check("fixture resends C at least once after fd reopen", st["c_writes"] >= 1)
        check("full transfer uses CRC mode only", st["crc_packets"] == BLOCKS and st["crc_errors"] == 0 and st["seq_errors"] == 0)
        check("full transfer restores GPIO/service and killall list", logs_ok(c))
        check("full transfer calls sx via spy", len(c.read(c.sx_call_log).splitlines()) >= 1)

        # 2. Relative firmware path from a temporary cwd.
        c = Case("relpath")
        cwd = os.path.join(c.dir, "cwd")
        os.makedirs(cwd)
        rel = os.path.join(cwd, "rel.gbl")
        with open(rel, "wb") as f:
            f.write(FIRMWARE)
        st = pty_session(c, ["./rel.gbl"], cwd=cwd)
        check("relative firmware path exits 0 and payload matches", st["rc"] == 0 and payload_ok(st),
              "rc=%r accepted=%d" % (st["rc"], st["accepted"]))
        check("relative path restores GPIO/service", logs_ok(c))

        # 3. NAK on first block triggers retransmission.
        c = Case("nak")
        st = pty_session(c, [FIRMWARE_PATH], faults={"nak_first": True})
        check("NAK first block retransmits and completes", st["rc"] == 0 and payload_ok(st) and st["naks"] >= 1,
              "rc=%r naks=%d accepted=%d" % (st["rc"], st["naks"], st["accepted"]))

        # 4. Slow 3.5s ACK is tolerated by -t 50 (5s).
        c = Case("slowack")
        st = pty_session(c, [FIRMWARE_PATH], faults={"slow_first": True})
        check("3.5s slow first ACK tolerated", st["rc"] == 0 and payload_ok(st) and st["elapsed"] >= 3.5,
              "rc=%r elapsed=%.2f" % (st["rc"], st["elapsed"]))

        # 5. (a) No BL > prompt: helper exits non-zero, sx is never called, service/GPIO restored.
        c = Case("noprompt")
        st = pty_session(c, [FIRMWARE_PATH], scenario="no_prompt")
        check("no prompt fails in bounded 8s window", st["rc"] not in (0, None) and 7.0 <= st["elapsed"] <= 15.0,
              "rc=%r elapsed=%.2f" % (st["rc"], st["elapsed"]))
        check("no prompt does not invoke sx", not c.read(c.sx_call_log).strip())
        check("no prompt restores GPIO/service", logs_ok(c))

        # 6. (b) Prompt sent, then no input after '1': helper 8s timeout, sx never called.
        c = Case("noinput")
        st = pty_session(c, [FIRMWARE_PATH], scenario="no_input")
        check("no input after 1 fails in 8s window", st["rc"] not in (0, None) and 7.0 <= st["elapsed"] <= 15.0,
              "rc=%r elapsed=%.2f" % (st["rc"], st["elapsed"]))
        check("no input does not invoke sx", not c.read(c.sx_call_log).strip())
        check("no input restores GPIO/service", logs_ok(c))

        # 7. (b2) Precursor but no C: sx waits ~5s, emits checksum-mode packet; CAN CAN exits bounded.
        c = Case("noc")
        st = pty_session(c, [FIRMWARE_PATH], scenario="no_c")
        check("no C reaches checksum-mode first packet", st["checksum_packets"] >= 1 and st["accepted"] == 0,
              "checksum=%d accepted=%d rc=%r" % (st["checksum_packets"], st["accepted"], st["rc"]))
        check("no C fails bounded after ~5s", st["rc"] not in (0, None) and 4.5 <= st["elapsed"] <= 12.0,
              "rc=%r elapsed=%.2f" % (st["rc"], st["elapsed"]))
        check("no C does not send CRC packet", st["unexpected_crc"] == 0 and st["crc_packets"] == 0)
        check("no C restores GPIO/service and did invoke sx", logs_ok(c) and len(c.read(c.sx_call_log).splitlines()) >= 1)

        # 8. (c) Fake sx exit 7 is passed through with GPIO/service restore.
        c = Case("sx7")
        r = run_simple(c, [FIRMWARE_PATH], {"SBE_BT_DEV": "/dev/null", "SBE_BT_HANDSHAKE": c.hs_ok,
                                             "SBE_BT_SX": c.sx_fake})
        check("sx exit 7 propagated", r.returncode == 7, "rc=%d err=%s" % (r.returncode, r.stderr.decode()[-200:]))
        args_log = c.read(c.sx_args_log)
        check("sx invoked with --xmodem -t 50 firmware", "--xmodem -t 50 " + FIRMWARE_PATH in args_log, args_log)
        check("sx exit 7 restores GPIO/service", logs_ok(c))

        # 9. (d) Missing/empty/directory command names and paths fail before stop/GPIO.
        bad_dir = os.path.join(ROOT, "adir")
        os.makedirs(bad_dir, exist_ok=True)
        empty_file = os.path.join(ROOT, "not-exec")
        with open(empty_file, "w", encoding="utf-8") as f:
            f.write("x")
        os.chmod(empty_file, 0o644)
        bad_cases = [
            ("missing bare sx", {"SBE_BT_SX": "no-such-sx-cmd"}, [FIRMWARE_PATH]),
            ("missing bare handshake", {"SBE_BT_HANDSHAKE": "no-such-hs-cmd"}, [FIRMWARE_PATH]),
            ("absolute dir sx", {"SBE_BT_SX": bad_dir}, [FIRMWARE_PATH]),
            ("relative dir sx", {"SBE_BT_SX": "./bin"}, [FIRMWARE_PATH]),
            ("absolute dir handshake", {"SBE_BT_HANDSHAKE": bad_dir}, [FIRMWARE_PATH]),
            ("missing absolute sx", {"SBE_BT_SX": "/no/such/sx"}, [FIRMWARE_PATH]),
            ("missing relative handshake", {"SBE_BT_HANDSHAKE": "./no-such-hs"}, [FIRMWARE_PATH]),
            ("non-executable sx", {"SBE_BT_SX": empty_file}, [FIRMWARE_PATH]),
            ("empty SBE_BT_SX stays empty despite PATH sx", {"SBE_BT_SX": ""}, [FIRMWARE_PATH]),
            ("empty SBE_BT_HANDSHAKE stays empty", {"SBE_BT_HANDSHAKE": ""}, [FIRMWARE_PATH]),
            ("empty firmware arg", {}, [""]),
            ("directory firmware arg", {}, [bad_dir]),
        ]
        for label, extra, args in bad_cases:
            c = Case("preflight")
            # Put executable sx/sbe-bt-handshake defaults on PATH to catch :- fallback bugs.
            write_script(os.path.join(c.bin, "sx"), "#!/bin/sh\nexit 0\n")
            write_script(os.path.join(c.bin, "sbe-bt-handshake"), "#!/bin/sh\nexit 0\n")
            env_extra = {"SBE_BT_DEV": "/dev/null"}
            env_extra.update(extra)
            r = run_simple(c, args, env_extra)
            ok = (r.returncode != 0 and not c.read(c.ctl_log).strip() and
                  not c.read(c.sx_args_log).strip() and c.gpio_untouched(554) and c.gpio_untouched(576))
            check("preflight rejects %s before service/GPIO" % label, ok,
                  "rc=%r ctl=%r" % (r.returncode, c.read(c.ctl_log)))

        # Unset SBE_BT_SX falls back to PATH sx (default-name behavior).
        c = Case("defaultsx")
        write_script(os.path.join(c.bin, "sx"), '#!/bin/sh\necho "$@" >> "$SX_ARGS_LOG"\nexit 9\n')
        env = c.env(SBE_BT_DEV="/dev/null", SBE_BT_HANDSHAKE=c.hs_ok)
        env.pop("SBE_BT_SX", None)
        r = subprocess.run([FLASH, FIRMWARE_PATH], env=env, cwd=c.dir, stdout=subprocess.PIPE,
                           stderr=subprocess.PIPE, timeout=30)
        check("unset SBE_BT_SX uses default sx from PATH", r.returncode == 9 and "--xmodem -t 50 " + FIRMWARE_PATH in c.read(c.sx_args_log),
              "rc=%r args=%r" % (r.returncode, c.read(c.sx_args_log)))

        # 10. (e) Firmware/device preflight failures happen before stop/GPIO and never call helpers.
        empty_gbl = os.path.join(ROOT, "empty.gbl")
        with open(empty_gbl, "wb") as f:
            pass
        big_gbl = os.path.join(ROOT, "big.gbl")
        with open(big_gbl, "wb") as f:
            f.write(b"\0" * 524289)
        bad_fw_cases = [
            ("missing firmware", {}, ["/no/such/firmware.gbl"]),
            ("empty firmware", {}, [empty_gbl]),
            ("oversized firmware", {}, [big_gbl]),
            ("missing device", {"SBE_BT_DEV": "/dev/no-such-tty"}, [FIRMWARE_PATH]),
        ]
        for label, extra, args in bad_fw_cases:
            c = Case("fwbad")
            env_extra = {"SBE_BT_DEV": "/dev/null", "SBE_BT_HANDSHAKE": c.hs_ok, "SBE_BT_SX": c.sx_fake}
            env_extra.update(extra)
            r = run_simple(c, args, env_extra)
            ok = (r.returncode != 0 and not c.read(c.ctl_log).strip() and
                  not c.read(c.hs_log).strip() and not c.read(c.sx_args_log).strip() and
                  c.gpio_untouched(554) and c.gpio_untouched(576))
            check("firmware/device preflight rejects %s" % label, ok, "rc=%r" % (r.returncode,))
    finally:
        shutil.rmtree(ROOT, ignore_errors=True)
    if FAIL == 0:
        print("sbe-bt flash tests: %d PASS" % PASS)
        return 0
    print("sbe-bt flash tests: %d PASS / %d FAIL" % (PASS, FAIL))
    return 1


if __name__ == "__main__":
    sys.exit(main())
