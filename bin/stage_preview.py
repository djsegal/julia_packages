#!/usr/bin/env python3
"""Build a committed Sandia preview and smoke-test its native routes and assets."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import time
from urllib.error import URLError
from urllib.request import urlopen


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("revision")
    parser.add_argument("port", type=int)
    args = parser.parse_args()
    if args.port == 3777:
        parser.error("Use an isolated loopback port")
    repo = Path(__file__).resolve().parents[1]
    revision = subprocess.check_output(
        ["git", "rev-parse", "--verify", f"{args.revision}^{{commit}}"], cwd=repo, text=True
    ).strip()
    root = Path("${JULIAPACKAGES_DATA}")
    release = root / "preview-releases" / revision
    release.mkdir()
    with subprocess.Popen(["git", "archive", revision], cwd=repo, stdout=subprocess.PIPE) as archive:
        subprocess.run(["tar", "-xf", "-"], cwd=release, stdin=archive.stdout, check=True)
        if archive.wait():
            raise RuntimeError("Could not export the committed candidate")
    command = ["/bin/sh", "-c", '. ./bin/dev_env.sh && exec "$@"', "preview"]
    env = dict(os.environ, RAILS_ENV="production", SECRET_KEY_BASE_DUMMY="1")
    for step in (["npm", "ci", "--offline"], ["npm", "run", "build"],
                 ["bundle", "exec", "rails", "tailwindcss:build"],
                 ["bundle", "exec", "rails", "assets:precompile"]):
        subprocess.run([*command, *step], cwd=release, env=env, check=True, stdout=sys.stderr)

    manifest_path, = release.glob("public/assets/.sprockets-manifest-*.json")
    assets = json.loads(manifest_path.read_text())["assets"]
    required = {name: assets[name] for name in ("tailwind.css", "catalog.js")}
    for filename in required.values():
        assert (release / "public/assets" / filename).stat().st_size > 0

    origin = f"http://127.0.0.1:{args.port}"
    with (release / "log/isolated-preview.log").open("w") as log:
        preview = subprocess.Popen([sys.executable, root / "maintenance/owner-preview-launch.py",
                                    "--revision", revision, "--port", str(args.port)], stdout=log, stderr=log)
        try:
            def read(path):
                with urlopen(origin + path, timeout=15) as result:
                    assert result.status == 200 and result.geturl() == origin + path
                    return result.read()

            deadline = time.monotonic() + 120
            while True:
                if preview.poll() is not None:
                    raise RuntimeError(f"Candidate preview exited. See {log.name}")
                try:
                    catalog = read("/api/v1/catalog.sha256").decode().split()[0]
                    break
                except URLError:
                    if time.monotonic() >= deadline:
                        raise
                    time.sleep(0.25)

            routes = ["/", "/packages", "/p/graphs", "/p/argus", "/evidence", "/coverage"]
            homepage = read(routes[0]).decode()
            for route in routes[1:]:
                assert read(route)
            for filename in required.values():
                asset = f"/assets/{filename}"
                assert asset in homepage and read(asset)
            print(json.dumps({"revision": revision, "catalog": catalog, "isolated_port": args.port,
                              "native_routes": routes, "assets": required}, indent=2))
        finally:
            preview.terminate()
            preview.wait(timeout=30)


if __name__ == "__main__":
    main()
