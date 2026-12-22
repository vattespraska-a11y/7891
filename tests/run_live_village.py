"""Usage: python3 tests/run_live_village.py /path/to/shanhe_online [godot] [exported.pck]"""
from contextlib import ExitStack
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile
import time

PROJECT = Path(__file__).resolve().parents[1]


def stop(proc):
    if proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(timeout=5)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()


def interrupt(signum, frame):
    raise SystemExit(128 + signum)


def server_url(server, output):
    deadline = time.monotonic() + 10
    while time.monotonic() < deadline:
        if server.poll() is not None:
            raise RuntimeError(f"server exited during startup ({server.returncode})")
        line = output.read_text(encoding="utf-8")
        if "\n" in line:
            tag, address, *_ = line.split()
            if tag != "SHANHE_ONLINE":
                raise RuntimeError(f"unexpected server greeting: {line}")
            return "ws://localhost:" + str(int(address.rsplit(":", 1)[1]))
        time.sleep(0.05)
    raise TimeoutError("server did not announce a port in 10 seconds")


def check(server_path, engine="godot", pack=None):
    with tempfile.TemporaryDirectory() as tmp, ExitStack() as cleanup:
        work = Path(tmp)
        if pack:
            launch = ["--main-pack", Path(pack).resolve(strict=True)]
            script = shutil.copyfile(PROJECT / "tests/live_village.gd", work / "probe.gd")
            mode = "pck"
        else:
            launch = ["--path", PROJECT]
            script = "res://tests/live_village.gd"
            mode = "source"
        output = work / "server.log"
        with output.open("wb") as log:
            server = subprocess.Popen([Path(server_path).resolve(strict=True)], cwd=work,
                                      env=dict(os.environ, SHANHE_WS_BIND="localhost:0"), stdout=log)
        cleanup.callback(stop, server)
        url = server_url(server, output)
        print("WebSocket", mode, url, flush=True)
        clients = []
        for role in ("海兔", "飞鱼"):
            home = str(work / role)
            env = dict(os.environ, XDG_DATA_HOME=home, APPDATA=home, HOME=home)
            path = work / (role + ".log")
            with path.open("wb") as log:
                proc = subprocess.Popen([engine, "--headless", *launch, "--max-fps", "60",
                                         "--script", script, "--", url, role, mode], cwd=work,
                                        env=env, stdout=log, stderr=subprocess.STDOUT)
            cleanup.callback(stop, proc)
            clients.append((role, proc, path))
        deadline = time.monotonic() + 55
        traces = []
        for role, proc, path in clients:
            try:
                code = proc.wait(timeout=max(0, deadline - time.monotonic()))
            finally:
                log = path.read_text(encoding="utf-8", errors="replace")
                print(log, flush=True)
            trace = [line for line in log.splitlines() if line.startswith("COMBAT_TRACE ")]
            if (code or "ERROR:" in log or len(trace) != 1 or f"RESOURCE_MODE {mode}" not in log
                    or f"VILLAGE_TEST {role} PASS" not in log):
                raise RuntimeError(f"{role} failed in {mode} mode")
            traces.extend(trace)
        if traces[0] != traces[1]:
            raise RuntimeError("inconsistent combat traces")


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, interrupt)
    check(*sys.argv[1:])
