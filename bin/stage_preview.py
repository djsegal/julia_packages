#!/usr/bin/env python3
"""Build a committed Sandia preview and smoke-test its native routes and assets."""
import argparse
from hashlib import sha256
import json
import os
import re
import secrets
from pathlib import Path
import subprocess
import sys
import time
from urllib.error import URLError
from urllib.request import ProxyHandler, build_opener


IMPORTER = "app/services/catalog_import.rb"


def verify_projection(receipt, digest):
    if receipt.get("rails_projection_sha256") != digest:
        raise RuntimeError("Published catalog importer differs from the preview revision")


def verify_serving_identity(headers, stage, revision, catalog):
    if headers.get("X-Preview-Stage") != stage or headers.get("X-Preview-Revision") != revision:
        raise RuntimeError("The responding process is not the staged release")
    if headers.get("X-Preview-Database") != catalog:
        raise RuntimeError("The preview database does not match the published catalog")
    ranking = headers.get("X-Preview-Task-Ranking")
    if ranking not in ("0", "1"):
        raise RuntimeError("Missing or invalid preview task ranking setting")
    return ranking


def verify_preview(read, checksum, publication, release, required, *, expected=None):
    digest = sha256((release / IMPORTER).read_bytes()).hexdigest()
    receipt = json.loads(publication.read_text())
    verify_projection(receipt, digest)
    if expected is not None and receipt != expected:
        raise RuntimeError("Preview publication changed during the build")
    initial = receipt
    catalog = receipt["catalog_sha256"]
    if not re.fullmatch(r"[a-f0-9]{64}", catalog) or checksum.split() != [catalog, "catalog.jsonl.gz"]:
        raise RuntimeError("Preview catalog differs from the publication")

    routes = ["/", "/packages", "/p/graphs", "/p/argus", "/evidence", "/coverage"]
    homepage = read(routes[0]).decode()
    for route in routes[1:]:
        if not read(route).strip():
            raise RuntimeError(f"Empty preview page at {route}")
    for filename in required.values():
        asset = f"/assets/{filename}"
        asset_bytes = (release / "public/assets" / filename).read_bytes()
        if not asset_bytes or asset not in homepage or read(asset) != asset_bytes:
            raise RuntimeError(f"Preview asset missing or changed at {asset}")
    served = read("/api/v1/catalog.sha256").decode().split()
    receipt = json.loads(publication.read_text())
    if served != checksum.split() or receipt["catalog_sha256"] != catalog:
        raise RuntimeError("Preview catalog changed during verification")
    verify_projection(receipt, digest)
    if receipt != initial:
        raise RuntimeError("Preview publication changed during verification")
    return catalog, routes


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
    root = Path(os.environ["JULIAPACKAGES_DATA"])
    publication = root / "maintenance/catalog-refresh.json"
    importer = subprocess.check_output(["git", "show", f"{revision}:{IMPORTER}"], cwd=repo)
    projection = sha256(importer).hexdigest()
    expected = json.loads(publication.read_text())
    verify_projection(expected, projection)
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

    origin = f"http://127.0.0.1:{args.port}"
    stage = secrets.token_hex(16)
    opener = build_opener(ProxyHandler({}))
    settings = set()
    with (release / "log/isolated-preview.log").open("w") as log:
        preview = subprocess.Popen([sys.executable, root / "maintenance/owner-preview-launch.py",
                                    "--revision", revision, "--port", str(args.port)], stdout=log, stderr=log,
                                   env=dict(os.environ, JULIAPACKAGES_STAGE_ID=stage))
        try:
            def read(path):
                with opener.open(origin + path, timeout=15) as result:
                    if result.status != 200 or result.geturl() != origin + path:
                        raise RuntimeError(f"Unexpected preview response at {path}")
                    if path == "/api/v1/catalog.sha256":
                        settings.add(verify_serving_identity(result.headers, stage, revision, expected["catalog_sha256"]))
                    return result.read()

            deadline = time.monotonic() + 120
            while True:
                if preview.poll() is not None:
                    raise RuntimeError(f"Candidate preview exited. See {log.name}")
                try:
                    checksum = read("/api/v1/catalog.sha256").decode()
                    break
                except URLError:
                    if time.monotonic() >= deadline:
                        raise
                    time.sleep(0.25)

            catalog, routes = verify_preview(read, checksum, publication, release, required, expected=expected)
            if preview.poll() is not None or len(settings) != 1:
                raise RuntimeError("Preview exited or changed settings during verification")
            print(json.dumps({"revision": revision, "database_snapshot": catalog, "task_ranking": settings.pop(), "catalog": catalog, "isolated_port": args.port,
                              "loaded_at": expected["loaded_at"], "inputs_sha256": expected["inputs_sha256"],
                              "rails_projection_sha256": projection, "native_routes": routes, "assets": required}, indent=2))
        finally:
            preview.terminate()
            preview.wait(timeout=30)


if __name__ == "__main__":
    main()
