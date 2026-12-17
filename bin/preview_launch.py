"""Run the approved Sandia preview from an immutable, precompiled release."""
import argparse
import getpass
import os
from pathlib import Path
import signal
import subprocess
import sys

ROOT = Path(os.environ['JULIAPACKAGES_DATA'])
TOOLCHAIN = ROOT / 'toolchains/bin'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument('--revision')
    source.add_argument('--revision-file', type=Path)
    parser.add_argument('--port', type=int, default=3777)
    args = parser.parse_args()
    revision = args.revision or args.revision_file.read_text().strip()
    if len(revision) != 40 or any(char not in '0123456789abcdef' for char in revision):
        parser.error('revision must be an exact Git object ID')
    release = ROOT / 'preview-releases' / revision
    if not (release / 'public/assets').is_dir():
        parser.error('the verified release has no precompiled assets')
    port = args.port
    origin = f'http://127.0.0.1:{port}'
    socket = ROOT / 'tmp'
    env = {**os.environ, 'PATH': f'{TOOLCHAIN}:{ROOT / "gems/bin"}:/usr/bin:/bin',
           'RAILS_ENV': 'production', 'RAILS_LOG_LEVEL': 'info', 'SECRET_KEY_BASE_DUMMY': '1',
           'JULIAPACKAGES_ORIGIN': origin, 'JULIAPACKAGES_DATA': str(ROOT),
           'JULIAPACKAGES_JULIA_ROOT': os.environ.get('JULIAPACKAGES_JULIA_ROOT', str(Path(__file__).resolve().parents[2] / 'JuliaPackages.jl')),
           'JULIAPACKAGES_PG_SOCKET': str(socket), 'TMPDIR': str(socket),
           'PIDFILE': str(ROOT / 'maintenance' / f'preview-{port}.pid'),
           'DATABASE_URL': f'postgresql:///julia_packages_development?host={socket}&username={getpass.getuser()}',
           'BUNDLE_PATH': str(ROOT / 'bundle'), 'GEM_HOME': str(ROOT / 'gems')}
    child = subprocess.Popen([str(TOOLCHAIN / 'bundle'), 'exec', 'puma', '-b', f'tcp://127.0.0.1:{port}'],
                             env=env, cwd=release)

    def stop(signum, _frame):
        if child.poll() is None:
            child.send_signal(signum)

    for signum in (signal.SIGTERM, signal.SIGINT):
        signal.signal(signum, stop)
    sys.exit(child.wait())


if __name__ == '__main__':
    main()
