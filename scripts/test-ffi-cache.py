#!/usr/bin/env python3
"""The native bridge cache in build-tiny-ffi.sh and build-ffi.sh, run for real over a stand-in cargo. No Rust is compiled."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

SCRIPTS = Path(__file__).resolve().parent
FILES = ['libtiny_ffi.a', 'tiny_ffi.swift', 'tiny_ffiFFI.h', 'tiny_ffiFFI.modulemap', 'module.modulemap']

# The archive holds the core source it was "built" from, so a stale bridge shows its own text.
CARGO = r'''#!/bin/bash
set -euo pipefail
if [ "$1" = tree ]; then
  printf 'tiny-ffi v0.2.0 (%s/crates/tiny-ffi)\nuniffi v%s\n' "$PWD" "$(cat Cargo.lock)"
  exit 0
fi
args="$*"
while [ "$1" != --target-dir ]; do shift; done
target="$2"
shift 2
triples=()
while [ "${1:-}" = --target ]; do triples+=("$2"); shift 2; done
triple="${triples[0]}"
if [[ "$args" == *--release* ]]; then
  echo "archive $PWD" >> "$FIXTURE_LOG"
  for triple in "${triples[@]}"; do
    mkdir -p "$target/$triple/release"
    cat crates/tiny-core/lib.rs > "$target/$triple/release/libtiny_ffi.a"
  done
  if [ -n "${FIXTURE_EDIT:-}" ]; then echo "$FIXTURE_EDIT" > crates/tiny-core/lib.rs; fi
  exit "${FIXTURE_FAIL:-0}"
fi
echo "bindgen $target" >> "$FIXTURE_LOG"
mkdir -p "$target/$triple/debug"
cat > "$target/$triple/debug/uniffi-bindgen" <<'BIN'
#!/bin/bash
for f in tiny_ffi.swift tiny_ffiFFI.h tiny_ffiFFI.modulemap; do echo "$f of $(cat "$3")" > "$7/$f"; done
BIN
chmod +x "$target/$triple/debug/uniffi-bindgen"
'''
RUSTC = '#!/bin/bash\nprintf "rustc %s\\nhost: %s\\n" "${FIXTURE_RUST:-1.99.0}" "${FIXTURE_HOST:-host}"\n'
# A joined archive holds one line per processor.
LIPO = r'''#!/bin/bash
set -euo pipefail
if [ "$1" = -create ]; then cat "$2" <(echo) "$3" <(echo) > "$5.joined"; mv "$5.joined" "$5"; exit 0; fi
# Like the lipo in Xcode 27.3, it takes one processor per check.
[ $# = 3 ] && [ "$2" = -verify_arch ] && { [ "$3" = arm64 ] || [ "$3" = x86_64 ]; } && [ "$(grep -c . "$1")" = 2 ]
'''


class BridgeCache(unittest.TestCase):
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp(prefix='tinysift-ffi-cache-')).resolve()
        self.addCleanup(shutil.rmtree, self.dir)
        self.cache = self.dir / 'cache'
        self.log = self.dir / 'log'
        self.log.touch()
        for name, body in {'cargo': CARGO, 'rustc': RUSTC, 'lipo': LIPO}.items():
            path = self.dir / 'bin' / name
            path.parent.mkdir(exist_ok=True)
            path.write_text(body)
            path.chmod(0o755)

    def checkout(self, name, core='one', lock='0.33'):
        root = self.dir / name
        for path, text in {'crates/tiny-core/lib.rs': core, 'crates/tiny-ffi/src/bin/uniffi-bindgen.rs': 'main',
                           'Cargo.toml': 'workspace', 'Cargo.lock': lock, 'macos/Sources/TinyEngine/keep': '',
                           '.gitignore': '/target\n/macos/Generated/\n/macos/Sources/TinyEngine/tiny_ffi.swift\n'}.items():
            (root / path).parent.mkdir(parents=True, exist_ok=True)
            (root / path).write_text(text)
        (root / 'scripts').mkdir()
        for script in ['build-ffi.sh', 'build-tiny-ffi.sh']:
            shutil.copy2(SCRIPTS / script, root / 'scripts' / script)
        git = ['git', '-C', str(root), '-c', 'user.name=t', '-c', 'user.email=t@example.com', '-c', 'core.hooksPath=/dev/null']
        for command in (['init', '-q'], ['add', '.'], ['commit', '-qm', name]):
            subprocess.run([*git, *command], check=True)
        return root

    def start(self, root, **settings):
        env = {k: v for k, v in os.environ.items() if k not in ('CI', 'TINY_DISTRIBUTION', 'TINY_FFI_REUSE', 'TINY_CORE_PATH')}
        env.update(PATH=f"{self.dir / 'bin'}:{os.environ['PATH']}", HOME=str(self.dir), FIXTURE_LOG=str(self.log),
                   TINY_FFI_CACHE=str(self.cache))
        env.update(settings)
        return subprocess.Popen([str(root / 'scripts/build-tiny-ffi.sh')], env=env, text=True,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)

    def build(self, root, fails=False, **settings):
        process = self.start(root, **settings)
        output = process.communicate()[0]
        self.assertEqual(process.returncode != 0, fails, output)
        return output

    def built(self, kind='archive'):
        return sum(line.startswith(kind) for line in self.log.read_text().splitlines())

    def assert_bridge(self, root, core):
        generated = root / 'macos/Generated'
        self.assertEqual((generated / 'libtiny_ffi.a').read_text().strip(), core)
        for name in FILES[1:]:
            self.assertIn(f'of {core}', (generated / name).read_text())
        self.assertEqual((root / 'macos/Sources/TinyEngine/tiny_ffi.swift').read_text(), (generated / 'tiny_ffi.swift').read_text())

    def assert_no_leftovers(self):
        self.assertEqual(list(self.cache.glob('tmp.*')), [])

    def test_same_rust_in_a_second_worktree_compiles_nothing(self):
        a, b = self.checkout('a'), self.checkout('b')
        self.build(a)
        self.assertIn('Reusing the native bridge', self.build(b))
        self.assertEqual((self.built(), self.built('bindgen')), (1, 1))
        self.assertFalse((b / 'target').exists())
        self.assertFalse((a / 'target/host/debug').exists(), 'the generator was built in the worktree')
        for root in (a, b):
            self.assert_bridge(root, 'one')
        head = subprocess.run(['git', '-C', str(b), 'rev-parse', 'HEAD'], capture_output=True, text=True).stdout
        self.assertEqual((b / 'macos/Generated/core-revision').read_text(), head)
        self.assert_no_leftovers()

    def test_an_uncommitted_edit_is_built_and_undoing_it_reuses(self):
        a = self.checkout('a')
        self.build(a)
        (a / 'crates/tiny-core/lib.rs').write_text('two')
        self.build(a)
        self.assert_bridge(a, 'two')
        self.assertEqual((self.built(), self.built('bindgen')), (2, 1))
        (a / 'crates/tiny-core/lib.rs').write_text('one')
        self.build(a)
        self.assert_bridge(a, 'one')
        self.assertEqual(self.built(), 2)

    def test_every_other_input_changes_the_key(self):
        a = self.checkout('a')
        self.build(a)
        changes = [
            lambda: (a / 'crates/tiny-core/new.rs').write_text('untracked'),
            lambda: (a / 'crates/tiny-core/new.rs').unlink() or (a / 'crates/tiny-ffi/added.rs').write_text('x'),
            lambda: (a / 'crates/tiny-ffi/src/bin/uniffi-bindgen.rs').write_text('other'),
            lambda: (a / 'crates/tiny-core/caf\u00e9.rs').write_text('not ASCII'),
            lambda: (a / 'crates/tiny-core/caf\u00e9.rs').write_text('edited'),
            lambda: ((a / '.git/info/exclude').write_text('/.cargo/'), (a / '.cargo').mkdir(),
                     (a / '.cargo/config.toml').write_text('ignored by git')),
            lambda: (a / 'Cargo.lock').write_text('0.34'),
            lambda: ((self.dir / '.cargo').mkdir(), (self.dir / '.cargo/config.toml').write_text('[profile.release]')),
        ]
        for count, change in enumerate(changes, start=2):
            change()
            self.build(a)
            self.assertEqual(self.built(), count)
        self.build(a, FIXTURE_RUST='1.100.0')
        self.build(a, RUSTFLAGS='-C target-cpu=native')
        self.assertEqual(self.built(), len(changes) + 3)
        for name in ('RUSTC_BOOTSTRAP', 'TARGET_CFLAGS', 'HOST_CC', 'LIBSQLITE3_FLAGS'):
            self.build(a, **{name: '1'})
        self.assertEqual(self.built(), len(changes) + 7)
        self.build(a, CARGO_TARGET_DIR='/elsewhere')
        self.assertEqual(self.built(), len(changes) + 7, 'a target directory does not change what is built')

    def test_distribution_ci_and_empty_setting_bypass_the_cache(self):
        a = self.checkout('a')
        self.build(a)
        for count, settings in enumerate(({'TINY_DISTRIBUTION': '1'}, {'CI': 'true'}, {'TINY_FFI_CACHE': ''}), start=2):
            before = sorted(self.cache.rglob('*'))
            self.build(a, **settings)
            self.assertEqual((self.built(), self.built('bindgen')), (count, count))
            self.assertEqual(sorted(self.cache.rglob('*')), before)
        self.build(a, fails=True, TINY_FFI_CACHE='relative')

    def test_a_universal_bridge_holds_both_processors_and_has_its_own_entry(self):
        a = self.checkout('a')
        mac = {'FIXTURE_HOST': 'aarch64-apple-darwin'}
        archive = a / 'macos/Generated/libtiny_ffi.a'
        self.build(a, **mac)
        self.assertEqual(archive.read_text().split(), ['one'])
        self.build(a, TINY_UNIVERSAL='1', **mac)
        self.assertEqual(archive.read_text().split(), ['one', 'one'])
        self.assertTrue((a / 'target/x86_64-apple-darwin/release/libtiny_ffi.a').exists())
        # Both processors come from one cargo run, side by side.
        self.assertEqual(self.built(), 2)
        self.build(a, **mac)
        self.assertEqual(archive.read_text().split(), ['one'])
        # CI's restored bridge: reused for the processors it holds, built again for the one it lacks.
        self.build(a, TINY_UNIVERSAL='1', TINY_FFI_REUSE='1', CI='true', **mac)
        self.assertEqual((self.built(), archive.read_text().split()), (3, ['one', 'one']))
        self.build(a, TINY_UNIVERSAL='1', TINY_FFI_REUSE='1', CI='true', **mac)
        self.assertEqual(self.built(), 3)
        self.build(a, fails=True, TINY_UNIVERSAL='1')

    def test_an_edit_during_the_build_is_not_cached(self):
        a, b = self.checkout('a'), self.checkout('b')
        self.build(a, FIXTURE_EDIT='two')
        self.assertEqual(list((self.cache / 'bridge').iterdir()), [])
        self.build(b)
        self.assert_bridge(b, 'one')
        self.assertEqual(self.built(), 2)

    def test_a_failed_build_leaves_nothing_behind(self):
        a = self.checkout('a')
        self.build(a, fails=True, FIXTURE_FAIL='1')
        self.assertEqual(list((self.cache / 'bridge').iterdir()), [])
        self.assert_no_leftovers()
        self.build(a)
        self.assert_bridge(a, 'one')

    def test_a_damaged_entry_is_replaced(self):
        a, b, c = (self.checkout(name) for name in 'abc')
        self.build(a)
        next((self.cache / 'bridge').iterdir()).joinpath('tiny_ffi.swift').write_text('')
        self.build(b)
        self.assert_bridge(b, 'one')
        self.build(c)
        self.assertEqual(self.built(), 2, 'the damaged entry was not replaced')

    def test_an_older_core_without_a_cached_generator_still_builds(self):
        a = self.checkout('a')
        script = a / 'scripts/build-ffi.sh'
        script.write_text(script.read_text().replace('TINY_FFI_CACHE_DIR', 'UNKNOWN_TO_THIS_CORE'))
        self.build(a)
        self.assert_bridge(a, 'one')
        self.assertEqual(self.built('bindgen'), 1)
        self.assertFalse((self.cache / 'bindgen').exists())

    def test_parallel_worktrees(self):
        roots = [self.checkout(f'w{n}', core=f'core{n % 2}') for n in range(6)]
        for process in [self.start(root) for root in roots]:
            output = process.communicate()[0]
            self.assertEqual(process.returncode, 0, output)
        for n, root in enumerate(roots):
            self.assert_bridge(root, f'core{n % 2}')
        entries = list((self.cache / 'bridge').iterdir())
        self.assertEqual(len(entries), 2)
        for entry in entries:
            self.assertEqual(sorted(p.name for p in entry.iterdir()), sorted(FILES))
        self.assert_no_leftovers()

    def test_the_cache_keeps_the_twelve_last_used(self):
        a = self.checkout('a')
        self.build(a)
        first = next((self.cache / 'bridge').iterdir())
        os.utime(first, (1, 1))
        for n in range(12):
            (self.cache / 'bridge' / f'old{n}').mkdir()
            os.utime(self.cache / 'bridge' / f'old{n}', (100 + n, 100 + n))
        self.build(a)  # A hit makes the oldest entry the newest.
        (a / 'crates/tiny-core/lib.rs').write_text('two')
        self.build(a)
        names = {p.name for p in (self.cache / 'bridge').iterdir()}
        self.assertEqual(len(names), 12)
        self.assertIn(first.name, names)
        self.assertNotIn('old0', names)


if __name__ == '__main__':
    unittest.main()
