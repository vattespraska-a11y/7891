"""Mandatory online checks. Pass a released PCK or export one for this run."""
import argparse
import os
from pathlib import Path
import subprocess
import signal
from run_live_village import check, interrupt, stop
import tempfile

PROJECT = Path(__file__).resolve().parents[1]


def run(*args, cwd=PROJECT, env=None):
    print("+", *args, flush=True)
    proc = subprocess.Popen(args, cwd=cwd, env=env)
    try:
        if proc.wait(timeout=900):
            raise subprocess.CalledProcessError(proc.returncode, args)
    finally:
        stop(proc)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot")
    parser.add_argument("--pck", type=Path, help="test this exported Linux PCK")
    args = parser.parse_args()
    pack = args.pck.resolve(strict=True) if args.pck else None
    with tempfile.TemporaryDirectory() as tmp:
        target = Path(os.environ.get("CARGO_TARGET_DIR", tmp)).resolve()
        env = dict(os.environ, CARGO_TARGET_DIR=str(target))
        rust = PROJECT / "server_rust"
        run("cargo", "test", "--locked", "--release", cwd=rust, env=env)
        options = ["--locked", "--release", "--features", "online"]
        run("cargo", "test", *options, cwd=rust, env=env)
        run("cargo", "build", *options, "--bin", "shanhe_online", cwd=rust, env=env)
        server = target / "release" / ("shanhe_online.exe" if os.name == "nt" else "shanhe_online")
        engine = [args.godot, "--headless", "--path", PROJECT]
        run(*engine, "--import")
        check(server, args.godot)
        if pack is None:
            pack = Path(tmp) / "online.pck"
            run(*engine, "--export-pack", "Linux", pack)
        check(server, args.godot, pack)
    print("ONLINE_GATE PASS TCP + online + source + PCK")


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, interrupt)
    main()
