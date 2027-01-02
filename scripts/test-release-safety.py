#!/usr/bin/env python3
"""Release policy and real shell orchestration, with external commands replaced by tripwires."""
import base64
import json
import os
import plistlib
import re
from pathlib import Path
import shutil
import signal
import subprocess
import tempfile
import time
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
SHA = 'a' * 64
COMMIT = 'b' * 40
DMG_BYTES = b'fixture bytes'
ED_SIG = base64.b64encode(bytes(range(64))).decode('ascii')
ZERO_SIG = base64.b64encode(bytes(64)).decode('ascii')
OTHER_SIG = base64.b64encode(bytes(reversed(range(64)))).decode('ascii')


def feed(version='0.1.3', build=3, signature=ED_SIG, length=len(DMG_BYTES), extra=''):
    sig_attr = f' sparkle:edSignature="{signature}"' if signature is not None else ''
    len_attr = f' length="{length}"' if length is not None else ''
    return (f'<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item>'
            f'<sparkle:version>{build}</sparkle:version><sparkle:shortVersionString>{version}</sparkle:shortVersionString>{extra}'
            f'<enclosure url="https://github.com/mxrsv/tinysift/releases/download/app-v{version}/TinySift-{version}.dmg"'
            f'{len_attr}{sig_attr}/>'
            '</item></channel></rss>')


def releases_json(version='0.1.3'):
    return json.dumps([{'version': version}])


# No fallback to the real executable: an unexpected action always fails the fixture.
FAKE = r'''#!/usr/bin/env python3
import base64,json,os,pathlib,sys
s=pathlib.Path(os.environ['RELEASE_FIXTURE']); name=pathlib.Path(sys.argv[0]).name; a=sys.argv[1:]
state=json.loads((s/'state.json').read_text())
def fail():
 print('UNEXPECTED EXTERNAL ACTION: '+name+' '+repr(a),file=sys.stderr);sys.exit(97)
def save(): (s/'state.json').write_text(json.dumps(state))
def write(kind):
 with (s/'writes').open('a') as f:f.write(kind+'\n')
if name=='git':
 target=''
 if a[:1]==['-C']:target=a[1]; a=a[2:]
 if a[0]=='fetch':pass
 elif a[0]=='merge-base':
  if state.get('not_on_main'):sys.exit(1)
 elif a[0]=='rev-parse':
  if '--show-toplevel' in a:print(target or str(s/'site'))
  elif '--show-prefix' in a:print('site/')
  else:print(state.get('head','b'*40))
 elif a[0]=='status':
  print(state.get('dirty',''),end='')
 elif a[0]=='worktree':
  if a[1]=='add':
   dest=pathlib.Path(a[3])
   dest.mkdir(parents=True,exist_ok=True)
   write('worktree-add')
  elif a[1] in ('remove','prune'):pass
  else:fail()
 elif a[0]=='show':
  if a[1].endswith('releases.json'):
   if state.get('releases_json') is None:sys.exit(1)
   print(state['releases_json'])
  else:
   print(state['feed'])
 elif a[0]=='read-tree':
  if a[1]!=state.get('head','b'*40):fail()
 elif a[0] in ['update-index','checkout','config','commit']:pass
 elif a[0]=='hash-object':print('blob')
 elif a[0]=='write-tree':print('tree')
 elif a[0]=='commit-tree':
  if a[a.index('-p')+1]!=state.get('head','b'*40):fail()
  print(state.get('head','b'*40))
 elif a[0]=='push':
  write('feed')
  if state.get('race'):
   state['feed']=state.pop('race');save();sys.exit(1)
  state['feed']=(s/'candidate.xml').read_text()
  state['releases_json']=json.dumps([{'version':'0.1.4'}])
  if state.get('cask_race'):state['cask_version']=state['cask_race']
  save()
 else:fail()
elif name=='gh':
 if a[:2]==['run','list']:
  if '--json' in a and a[a.index('--json')+1]=='conclusion':print(state['ci'])
  else:print(json.dumps([{'headSha':state.get('ci_commit','b'*40),'status':'completed','conclusion':state['ci'],'databaseId':1,'event':'workflow_dispatch'}]))
 elif a[:2]==['release','view']:
  if '--json' in a and a[a.index('--json')+1]=='isDraft,targetCommitish':
   if state.get('draft_left'):print('true '+state['draft_left'])
   elif state.get('released'):print('false '+'b'*40)
   else:sys.exit(1)
   sys.exit(0)
  if state.get('draft_left'):sys.exit(0)
  if not state.get('released'):sys.exit(1)
  if '--json' in a:print('sha256:'+state.get('sha','a'*64))
 elif a[:2]==['release','delete']:
  if not state.pop('draft_left',None):fail()
  write('delete-draft');save()
 elif a[:2]==['release','create']:
  if '--prerelease' in a:fail()
  notes_path=pathlib.Path(a[a.index('--notes-file')+1])
  (s/'published-notes.md').write_text(notes_path.read_text())
  write('release');state['released']=True;save()
 elif a[:1]==['api']:
  if a[1:3]==['-X','POST'] and '/statuses/' in a[3]:
   write('status '+a[3].split('/')[-1][:7]+' '+' '.join(v for v in a if v.startswith(('state=','context='))))
   sys.exit(1 if 'state='+state.get('status_fail','') in a else 0)
  if '-X' in a:
   if state.get('cask_cas_fail'):write('cask-conflict');sys.exit(1)
   body=json.loads(pathlib.Path(a[a.index('--input')+1]).read_text())
   if body['sha']!='casksha':fail()
   (s/'published-cask.rb').write_bytes(base64.b64decode(body['content']))
   write('cask');sys.exit(0)
  endpoint=a[1]
  if '/releases/tags/' in endpoint:
   if not state.get('released'):
    print('gh: Not Found (HTTP 404)',file=sys.stderr);sys.exit(1)
   print(json.dumps({
    'tag_name':'app-v0.1.4',
    'draft':state.get('draft',False),
    'prerelease':state.get('prerelease',False),
    'assets':[{'name':'TinySift-0.1.4.dmg','digest':'sha256:'+state.get('sha','a'*64)}],
   }))
  elif endpoint.endswith('/statuses?per_page=100'):print(json.dumps(state.get('statuses',[])))
  elif endpoint.endswith('/releases/latest'):
   if not state.get('released'):
    print('gh: Not Found (HTTP 404)',file=sys.stderr);sys.exit(1)
   print(json.dumps({
    'tag_name':state.get('latest_tag','app-v0.1.4'),
    'draft':state.get('draft',False),
    'prerelease':state.get('prerelease',False),
    'assets':[{'name':'TinySift-0.1.4.dmg','digest':'sha256:'+state.get('sha','a'*64)}],
   }))
  elif '/git/ref/tags/' in endpoint:
   if not state.get('released') and not state.get('tag_exists'):
    print('gh: Not Found (HTTP 404)',file=sys.stderr);sys.exit(1)
   print(json.dumps({'object':{'type':'commit','sha':state.get('tag_commit',state.get('head','b'*40))}}))
  elif '/contents/' in endpoint:
   text='cask "tinysift" do\n  version "'+state.get('cask_version','0.1.3')+'"\n  sha256 "'+state.get('cask_sha','c'*64)+'"\n'+state.get('cask_extra','')+'end\n'
   data={'content':base64.b64encode(text.encode()).decode(),'sha':'casksha'}
   if '--jq' in a:print(data[a[a.index('--jq')+1][1:]])
   else:print(json.dumps(data))
  else:fail()
 else:fail()
elif name=='node':
 out=os.environ.get('RELEASES_OUT')
 if not out or state.get('sync_fail'):sys.exit(1)
 ver=state.get('sync_version','0.1.4')
 pathlib.Path(out).write_text(json.dumps([{'version':ver}]))
elif name=='security':sys.exit(1)
elif name=='curl':
 if any('POST' in v or v in ['-d','--data'] for v in a):fail()
 if state.get('live_feed_fail'):sys.exit(22)
 if '-o' in a:pathlib.Path(a[a.index('-o')+1]).write_text(state['feed'])
 else:print(state['feed'])
elif name=='generate_appcast':
 if state.get('key_file') and a[:2]!=['--ed-key-file',state['key_file']]:fail()
 # Publisher must ask for the policy's phased rollout, or a new build reaches every Mac at once.
 if '--phased-rollout-interval' not in a or a[a.index('--phased-rollout-interval')+1]!='86400':fail()
 if state.get('appcast_fail'):print(state['appcast_fail']);sys.exit(1)
 xml=(s/'candidate.xml').read_text()
 # Like the real tool: notes named after the archive, embedded only when asked.
 notes=pathlib.Path(a[-1],'TinySift-0.1.4.md')
 if '--embed-release-notes' in a and notes.is_file():
  text=state.get('feed_notes',notes.read_text())
  xml=xml.replace('<enclosure','<description'+state.get('notes_format',' sparkle:format="markdown"')+'><![CDATA['+text+']]></description><enclosure')
 pathlib.Path(a[a.index('-o')+1]).write_text(xml)
elif name=='swift':fail()
else:fail()
'''


class ReleaseSafetyTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='tinysift-release-policy-')
        self.addCleanup(self.temp.cleanup)
        self.dir = Path(self.temp.name)
        self.app = self.dir / 'app'
        self.site = self.dir / 'site'
        (self.site / 'scripts').mkdir(parents=True)
        (self.site / 'scripts/sync-releases.mjs').write_text('// fixture\n')
        (self.app / 'scripts').mkdir(parents=True)
        for name in ['release-app.sh', 'release-policy.py']:
            source = ROOT / 'scripts' / name
            if source.exists():
                shutil.copy2(source, self.app / 'scripts' / name)
        self.bin = self.dir / 'bin'
        self.bin.mkdir()
        for name in ['git', 'gh', 'node', 'security', 'curl', 'generate_appcast', 'swift', 'codesign', 'xcrun', 'hdiutil', 'spctl', 'sleep']:
            path = self.bin / name
            path.write_text(FAKE)
            path.chmod(0o755)
        self.state = {'feed': feed(), 'releases_json': releases_json('0.1.3'), 'ci': 'success', 'released': False, 'head': COMMIT}
        (self.dir / 'candidate.xml').write_text(feed('0.1.4', 4))
        self.work = self.dir / 'work' / '0.1.4'
        tool = self.dir / 'work/src/macos/.build/artifacts/sparkle/Sparkle/bin'
        tool.mkdir(parents=True)
        shutil.copy2(self.bin / 'generate_appcast', tool / 'generate_appcast')
        self.work.mkdir()
        (self.work / 'commit').write_text(COMMIT + '\n')
        (self.work / 'notes.md').write_text('Release notes')
        (self.work / 'TinySift-0.1.4.dmg').write_bytes(DMG_BYTES)
        # An allowlisted PATH excludes every real network/signing command.
        for name in ['dirname', 'cat', 'grep', 'sed', 'sort', 'tail', 'base64', 'diff', 'rm', 'mkdir', 'cp', 'mktemp', 'rmdir', 'seq', 'wc', 'tr']:
            os.symlink(shutil.which(name), self.bin / name)
        os.symlink(shutil.which('python3'), self.bin / 'python3')
        self.env = {**os.environ, 'PATH': str(self.bin), 'RELEASE_FIXTURE': str(self.dir), 'TINY_SITE_PATH': str(self.site)}
        self.env.pop('RELEASE_GIT_REMOTE', None)
        self.env.pop('GITHUB_ACTIONS', None)

    def run_shell(self, command='publish', extra='', args=''):
        (self.dir / 'writes').unlink(missing_ok=True)
        (self.work / 'TinySift-0.1.4.dmg').write_bytes(DMG_BYTES)
        (self.dir / 'state.json').write_text(json.dumps(self.state))
        definitions = (self.app / 'scripts/release-app.sh').read_text().rsplit('\ncase "${1:-}" in', 1)[0]
        # Signing/archive operations are fake fixtures; policy, caller sequencing and writes stay real.
        harness = self.app / 'scripts/harness.sh'
        harness.write_text(definitions + f'''
ROOT='{self.app}'
SITE_DIR='{self.site}'
WORK_ROOT='{self.dir / "work"}'
export_commit() {{ :; }}
verify_dmg() {{ DMG_VERSION=0.1.4; DMG_BUILD=4; DMG_COMMIT={COMMIT}; DMG_SHA={SHA}; }}
preflight() {{ :; }}
{extra}
cmd_{command} 0.1.4 {args}
''')
        return subprocess.run(['/bin/bash', str(harness)], env=self.env, text=True, capture_output=True)

    def writes(self):
        path = self.dir / 'writes'
        return path.read_text().splitlines() if path.exists() else []

    def assert_blocked(self, result):
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertEqual(self.writes(), [], result.stderr)
        self.assertNotIn('UNEXPECTED EXTERNAL ACTION', result.stderr)

    def test_stale_prepared_version_is_rejected_before_any_write(self):
        self.state['feed'] = feed('0.1.5', 5)
        self.assert_blocked(self.run_shell())

    def test_newer_version_with_duplicate_build_is_rejected(self):
        self.state['feed'] = feed('0.1.3', 4)
        self.assert_blocked(self.run_shell())

    def test_non_green_ci_blocks_prepare_and_publish(self):
        self.state['ci'] = 'failure'
        self.state['dirty'] = ' M Cargo.toml\n'
        self.assert_blocked(self.run_shell())
        result = self.run_shell('prepare', extra=self.MAC_BUILD)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('is not clean at it', result.stderr)
        self.assertFalse((self.work / 'TinySift-0.1.4.dmg').exists())

    def test_local_rust_checks_stand_in_for_ci(self):
        self.state['ci'] = 'failure'
        record = self.dir / 'work' / 'core-checks' / COMMIT
        record.parent.mkdir(parents=True)
        record.write_text('')
        result = self.run_shell()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.writes(), ['release', 'feed', 'cask'])
        record.unlink()
        self.state['dirty'] = ' M Cargo.toml\n'
        self.assert_blocked(self.run_shell())

    def test_valid_newer_release_writes_full_release_with_corresponding_source(self):
        result = self.run_shell()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.writes(), ['release', 'feed', 'cask'])
        notes = (self.dir / 'published-notes.md').read_text()
        self.assertIn(f'Corresponding source (GPL-3.0-only): https://github.com/mxrsv/tinysift/tree/app-v0.1.4 (commit `{COMMIT}`)', notes)
        self.assertIn(f'SHA-256: `{SHA}`', notes)

    def test_exact_current_rerun_does_not_rewrite_release_feed_or_cask(self):
        self.state.update(feed=feed('0.1.4', 4), releases_json=releases_json('0.1.4'), released=True, cask_version='0.1.4', cask_sha=SHA)
        result = self.run_shell()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.writes(), [])

    def test_unsigned_zeroed_mismatched_sig_or_wrong_length_feed_is_rejected(self):
        for bad in [
            feed('0.1.4', 4, signature=None),
            feed('0.1.4', 4, signature=ZERO_SIG),
            feed('0.1.4', 4, length=999),
        ]:
            (self.dir / 'candidate.xml').write_text(bad)
            self.assert_blocked(self.run_shell())
        (self.dir / 'candidate.xml').write_text(feed('0.1.4', 4))
        for bad_remote in [
            feed('0.1.4', 4, signature=None),
            feed('0.1.4', 4, signature=ZERO_SIG),
            feed('0.1.4', 4, signature=OTHER_SIG),
            feed('0.1.4', 4, length=999),
        ]:
            self.state.update(feed=bad_remote, releases_json=releases_json('0.1.4'), released=True)
            self.assert_blocked(self.run_shell())

    def test_existing_orphan_tag_prerelease_or_off_main_commit_is_rejected_before_any_write(self):
        # Orphan remote tag pointing elsewhere must block BEFORE gh release create.
        self.state.update(released=False, tag_exists=True, tag_commit='e' * 40)
        self.assert_blocked(self.run_shell())
        self.state.update(tag_exists=False, released=True, prerelease=True, tag_commit=COMMIT)
        self.assert_blocked(self.run_shell())
        self.state.update(prerelease=False, tag_commit='e' * 40)
        self.assert_blocked(self.run_shell())
        self.state.update(tag_commit=COMMIT, released=False, not_on_main=True)
        self.assert_blocked(self.run_shell())

    def test_stale_or_missing_releases_json_triggers_repair_and_missing_sync_script_blocks(self):
        # Stale releases.json on retry triggers repair push before cask update.
        self.state.update(feed=feed('0.1.4', 4), releases_json=releases_json('0.1.3'), released=True)
        result = self.run_shell()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.writes(), ['feed', 'cask'])
        # Missing remote releases.json also triggers repair rather than passing as current.
        self.state.update(feed=feed('0.1.4', 4), releases_json=None, released=True, cask_version='0.1.3')
        result = self.run_shell()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.writes(), ['feed', 'cask'])
        # Missing local sync-releases.mjs blocks before pushing site feed.
        (self.site / 'scripts/sync-releases.mjs').unlink()
        self.state.update(feed=feed('0.1.4', 4), releases_json=releases_json('0.1.3'), released=True)
        self.assert_blocked(self.run_shell())

    def test_a_feed_that_excludes_intel_is_rejected(self):
        arm_only = '<sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>'
        (self.dir / 'candidate.xml').write_text(feed('0.1.4', 4, extra=arm_only))
        result = self.run_shell()
        self.assert_blocked(result)
        self.assertIn('excludes Intel Macs', result.stderr)

    def test_the_feed_carries_the_notes_for_the_update_window(self):
        notes = 'TinySift 0.1.4 for Mac.\n\n- Faster scans & fewer prompts\n'
        (self.work / 'notes.md').write_text(notes)
        preview = self.run_shell(args='--dry-run')
        self.assertIn('- Faster scans & fewer prompts', preview.stdout.split('== Feed change')[1].split('== Cask change')[0])
        result = self.run_shell()
        self.assertEqual(result.returncode, 0, result.stderr)
        published = ET.parse(self.work / 'feed/appcast.xml').find('./channel/item/description')
        # The notes as written: the source link and the hash belong to the GitHub release only.
        self.assertEqual(published.text, notes)

    def test_a_feed_without_the_exact_markdown_notes_is_rejected(self):
        for broken in [{'feed_notes': ''}, {'feed_notes': 'Notes of another release'}, {'notes_format': ''}]:
            with self.subTest(broken=broken):
                self.state = {**self.state, 'feed_notes': 'Release notes', 'notes_format': ' sparkle:format="markdown"', **broken}
                result = self.run_shell()
                self.assert_blocked(result)
                self.assertIn('release notes', result.stderr)
        (self.work / 'notes.md').write_text('\n')
        result = self.run_shell()
        self.assert_blocked(result)
        self.assertIn('Release notes are empty', result.stderr)

    def test_a_failed_appcast_says_where_its_error_is(self):
        self.state['appcast_fail'] = 'Error generating appcast'
        result = self.run_shell()
        self.assert_blocked(result)
        self.assertIn(f'see {self.work}/appcast.log', result.stderr)
        self.assertEqual((self.work / 'appcast.log').read_text(), 'Error generating appcast\n')

    def test_the_cask_stops_refusing_intel(self):
        self.state['cask_extra'] = '  depends_on arch: :arm64\n  depends_on macos: ">= :sonoma"\n'
        preview = self.run_shell(args='--dry-run')
        self.assertIn('<   depends_on arch: :arm64', preview.stdout)
        self.assertEqual(self.run_shell().returncode, 0)
        cask = (self.dir / 'published-cask.rb').read_text()
        self.assertEqual(cask, f'cask "tinysift" do\n  version "0.1.4"\n  sha256 "{SHA}"\n  depends_on macos: ">= :sonoma"\nend\n')
        # A cask already at this version still loses the line.
        self.state.update(feed=feed('0.1.4', 4), releases_json=releases_json('0.1.4'), released=True, cask_version='0.1.4', cask_sha=SHA)
        self.assertEqual(self.run_shell().returncode, 0)
        self.assertEqual(self.writes(), ['cask'])

    def test_unknown_publish_flag_is_rejected(self):
        self.assert_blocked(self.run_shell('publish', args='--dryrun'))
        self.assert_blocked(self.run_shell('publish', args='--dry-run --extra'))

    def test_feed_push_race_stops_before_retry_or_cask_downgrade(self):
        self.state['race'] = feed('0.1.5', 5)
        result = self.run_shell()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.writes(), ['release', 'feed'])
        self.assertNotIn('UNEXPECTED EXTERNAL ACTION', result.stderr)

    def test_newer_cask_blocks_all_writes(self):
        self.state['cask_version'] = '0.1.5'
        self.assert_blocked(self.run_shell())

    # The signed build is a stand-in that leaves a DMG where package-dmg.sh does.
    MAC_BUILD = '''prepare_on_mac() { echo "mac $1 $2" >> "$RELEASE_FIXTURE/writes"; mkdir -p "$3/macos/.build/dmg"; echo built > "$3/macos/.build/dmg/TinySift-$1.dmg"; }
'''

    def test_prepare_builds_on_this_mac_with_supported_flags(self):
        mac = self.MAC_BUILD + 'native_checks() { echo "native ${2:-}" >> "$RELEASE_FIXTURE/writes"; }'
        passed = [{'context': 'mac-checks', 'state': 'success', 'creator': {'login': 'mxrsv'}}]
        # No CI run covers the commit: `git diff` is no command of the fake git.
        for args, statuses, native in [('', [], ['native ']), ('--local', [], ['native ']), ('--full', [], ['native --full']),
                                       ('--skip-checks', [], []), ('', passed, []), ('--full', passed, ['native --full'])]:
            with self.subTest(args=args, passed=bool(statuses)):
                self.state['statuses'] = statuses
                result = self.run_shell('prepare', extra=mac, args=args)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(sorted(self.writes()), ['mac 0.1.4 4', *native])
                self.assertEqual((self.work / 'TinySift-0.1.4.dmg').read_text(), 'built\n')
        self.assertNotEqual(self.run_shell('prepare', extra=mac, args='--bogus').returncode, 0)

    def test_the_checks_run_beside_the_build_and_a_failure_leaves_no_dmg(self):
        dmg = self.work / 'TinySift-0.1.4.dmg'
        # Each side waits for the other to start, so one after the other would never end.
        meet = 'meet() { : > "$RELEASE_FIXTURE/$1"; for _ in $(seq 500); do [ ! -e "$RELEASE_FIXTURE/$2" ] || return 0; ' + shutil.which('sleep') + ' 0.02; done; return 1; }\n'
        build = meet + self.MAC_BUILD.replace('{ echo', '{ meet build checks || die "the build ran alone"; echo', 1)
        for checks, passes in [('return 0', True), ('die "a check failed"', False)]:
            with self.subTest(checks=checks):
                for side in ['build', 'checks']:
                    (self.dir / side).unlink(missing_ok=True)
                result = self.run_shell('prepare', extra=build + 'native_checks() { meet checks build || die "the checks ran alone"; ' + checks + '; }')
                self.assertEqual(result.returncode == 0, passes, result.stderr)
                self.assertEqual(self.writes(), ['mac 0.1.4 4'])
                self.assertEqual(dmg.exists(), passes)
                self.assertEqual('so there is no DMG to publish' in result.stderr, not passes, result.stderr)

    def test_nothing_runs_beside_a_release_even_what_a_killed_one_left(self):
        sleep = shutil.which('sleep')
        self.run_shell('prepare', extra=self.MAC_BUILD + f'native_checks() {{ :; }}\ntake_lock; {sleep} 300 < /dev/null > /dev/null 2>&1 & echo $! > "$RELEASE_FIXTURE/left"; exit')
        left = int((self.dir / 'left').read_text())
        try:
            for command in ['prepare', 'publish', 'check']:
                with self.subTest(command=command):
                    result = self.run_shell(command, extra=self.MAC_BUILD)
                    self.assert_blocked(result)
                    self.assertIn('another release-app.sh', result.stderr)
        finally:
            os.kill(left, signal.SIGKILL)

    def test_a_failed_build_stops_the_checks_beside_it(self):
        sleep = shutil.which('sleep')
        extra = f'''native_checks() {{ {sleep} 300 & echo $! > "$RELEASE_FIXTURE/child"; wait; }}
prepare_on_mac() {{ until [ -s "$RELEASE_FIXTURE/child" ]; do {sleep} 0.02; done; die "the Mac build failed"; }}'''
        result = self.run_shell('prepare', extra=extra)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('the Mac build failed', result.stderr)
        self.assertFalse((self.work / 'TinySift-0.1.4.dmg').exists())
        child = int((self.dir / 'child').read_text())

        def running():
            state = subprocess.run(['ps', '-o', 'stat=', '-p', str(child)], text=True, capture_output=True).stdout.strip()
            return state and not state.startswith('Z')

        deadline = time.monotonic() + 10
        while running() and time.monotonic() < deadline:
            time.sleep(0.05)
        self.assertFalse(running(), 'the checks outlived the failed build')

    def test_prepare_on_github_reads_the_live_feed_and_builds_the_given_commit(self):
        mac = self.MAC_BUILD
        self.env['GITHUB_ACTIONS'] = 'true'
        self.state['statuses'] = [{'context': 'mac-checks', 'state': 'success', 'creator': {'login': 'mxrsv'}}]
        # No site checkout: any use of it fails.
        shutil.rmtree(self.site)
        self.env.update(TINY_LIVE_FEED='1', TINY_RELEASE_COMMIT='d' * 40)
        self.state['ci_commit'] = 'd' * 40
        result = self.run_shell('prepare', extra=mac)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.work / 'commit').read_text().strip(), 'd' * 40)
        self.assertEqual(self.writes(), ['mac 0.1.4 4'])
        for broken in [{'live_feed_fail': True}, {'feed': '<html></html>'}, {'not_on_main': True}, {'feed': feed('0.1.4', 4)}]:
            with self.subTest(broken=broken):
                good, self.state = self.state, {**self.state, **broken}
                self.assert_blocked(self.run_shell('prepare', extra=mac))
                self.state = good
        self.env['TINY_RELEASE_COMMIT'] = 'main'
        self.assert_blocked(self.run_shell('prepare', extra=mac))

    def test_publish_on_github_signs_the_feed_with_the_key_file_and_refuses_another_key(self):
        key = self.dir / 'sparkle-key'
        key.write_text('private')
        self.env['TINY_SPARKLE_KEY_FILE'] = self.state['key_file'] = str(key)
        keys = 'plist_value() {{ echo PUBLIC; }}\nswift() {{ [ "$SPARKLE_ED_PRIVATE_KEY" = private ] && echo {}; }}'
        result = self.run_shell(extra=keys.format('OTHER'))
        self.assert_blocked(result)
        self.assertIn('does not sign for SUPublicEDKey', result.stderr)
        result = self.run_shell(extra=keys.format('PUBLIC'))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.writes(), ['release', 'feed', 'cask'])

    def test_publish_replaces_only_the_draft_its_own_commit_left(self):
        self.state['draft_left'] = COMMIT
        result = self.run_shell()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.writes(), ['delete-draft', 'release', 'feed', 'cask'])
        self.state['draft_left'] = 'e' * 40
        self.assert_blocked(self.run_shell())

    def test_on_github_nothing_stands_in_for_ci(self):
        self.env['GITHUB_ACTIONS'] = 'true'
        self.assertEqual(self.run_shell(extra='sleep() { :; }').returncode, 0)
        self.state['ci'] = 'failure'
        cargo = 'sleep() { :; }\ncargo() { echo cargo >> "$RELEASE_FIXTURE/writes"; }'
        for command in ['prepare', 'publish']:
            with self.subTest(command=command):
                result = self.run_shell(command, extra=cargo)
                self.assert_blocked(result)
                self.assertIn('no green CI run on main', result.stderr)
        self.state['ci'] = 'success'
        result = self.run_shell('prepare', extra=self.MAC_BUILD + 'app_ci_covering() { return 1; }')
        self.assert_blocked(result)
        self.assertIn('the native checks did not pass', result.stderr)

    def test_check_records_what_the_native_checks_found_on_the_commit(self):
        src = self.dir / 'work/checks/src'
        (src / 'scripts').mkdir(parents=True)
        script = src / 'scripts/test-native.sh'
        extra = 'worktree_clean_at() { [ -z "${DIRTY:-}" ]; }\nnode() { [ "$*" = "scripts/export-site-metadata.mjs --check" ]; }'
        check = extra + '\ncmd_check; exit $?'

        def run(body, check=check):
            script.write_text('#!/bin/bash\necho "checks $*"\n' + body)
            script.chmod(0o755)
            return self.run_shell('check', extra=check)

        pending, success, failure = (f'status bbbbbbb state={state} context=mac-checks' for state in ['pending', 'success', 'failure'])
        self.state['statuses'] = [{'context': 'mac-checks', 'state': 'success', 'creator': {'login': 'mxrsv'}}]
        result = run('exit 0')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.writes(), [pending, success])
        self.assertEqual((self.dir / 'work/checks/check.log').read_text(), 'checks --quick --dev-app\n')
        result = run('exit 1')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.writes(), [pending, failure])
        # `prepare --full` runs the scenes too.
        run('exit 0', extra + f'\nnative_checks {COMMIT} --full; exit $?')
        self.assertEqual((self.dir / 'work/checks/check.log').read_text(), 'checks \n')
        # A crash of the checks is a finding.
        self.assertNotEqual(run('exit 133').returncode, 0)
        self.assertEqual(self.writes(), [pending, failure])
        # Ctrl-C reaches test-native.sh, which exits 130: no result, and no earlier success left standing.
        result = run('exit 130')
        self.assertIn('interrupted', result.stderr)
        self.assertEqual(self.writes(), [pending])
        # A record another login made is not one a release accepts.
        self.state['statuses'][0]['creator']['login'] = 'other'
        self.assertIn('would not accept the record', run('exit 0').stderr)
        self.state['status_fail'] = 'pending'
        self.assertIn("did not take the record 'pending'", run('exit 0').stderr)
        self.assertEqual(self.writes(), [pending])
        self.state['status_fail'] = 'success'
        self.assertIn("did not take the record 'success'", run('exit 0').stderr)
        del self.state['status_fail']
        self.env['DIRTY'] = '1'
        self.assertIn('changed while the checks ran', run('exit 0').stderr)
        self.assertEqual(self.writes(), [pending])
        del self.env['DIRTY']
        self.env['GITHUB_ACTIONS'] = 'true'
        self.assert_blocked(run('exit 0'))

    def test_only_github_leaves_the_rust_checks_to_another_job(self):
        self.state['ci'] = 'failure'
        extra = 'cargo() { echo cargo >> "$RELEASE_FIXTURE/writes"; return 1; }\nworktree_clean_at() { :; }\nsleep() { :; }\n'
        extra += self.MAC_BUILD
        self.env.update(GITHUB_ACTIONS='true', TINY_RUST_JOB='1')
        result = self.run_shell('prepare', extra=extra, args='--skip-checks')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.writes(), ['mac 0.1.4 4'])
        result = self.run_shell()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.writes(), ['release', 'feed', 'cask'])
        self.state['released'] = False
        self.env['TINY_RUST_JOB'] = ''
        self.assert_blocked(self.run_shell('prepare', extra=extra))
        # On the signing Mac the variable changes nothing: the Rust checks run there, and here they fail.
        self.env['TINY_RUST_JOB'] = '1'
        del self.env['GITHUB_ACTIONS']
        result = self.run_shell('prepare', extra=extra, args='--skip-checks')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('the Rust checks failed', result.stderr)

    def test_packaging_notarizes_with_the_api_key_file_before_the_profile(self):
        text = (ROOT / 'scripts/package-dmg.sh').read_text()
        login = text[text.index('NOTARY_LOGIN=()'):text.index('if [ "${#NOTARY_LOGIN[@]}"')]
        env = {'PATH': os.environ['PATH']}
        key = {'TINY_NOTARY_KEY_FILE': 'k.p8', 'TINY_NOTARY_KEY_ID': 'ID', 'TINY_NOTARY_ISSUER_ID': 'ISS'}

        def login_with(extra):
            return subprocess.run(['bash', '-uc', login + 'echo "${#NOTARY_LOGIN[@]} ${NOTARY_LOGIN[*]-}"'],
                                  env={**env, **extra}, text=True, capture_output=True)

        self.assertEqual(login_with({**key, 'TINY_NOTARY_PROFILE': 'p'}).stdout.strip(), '6 --key k.p8 --key-id ID --issuer ISS')
        self.assertEqual(login_with({'TINY_NOTARY_PROFILE': 'p'}).stdout.strip(), '2 --keychain-profile p')
        self.assertEqual(login_with({}).stdout.strip(), '0')
        self.assertNotEqual(login_with({**key, 'TINY_NOTARY_KEY_ID': ''}).returncode, 0)

    def test_release_environments_must_be_limited_to_main_and_wait_for_a_reviewer(self):
        policy_bin = self.dir / 'environments-bin'
        policy_bin.mkdir()
        (policy_bin / 'gh').write_text(
            '#!' + shutil.which('python3') + '\n'
            'import json,os,sys\n'
            'data=json.loads(os.environ["GH_ENVIRONMENTS"]); name=sys.argv[2].split("/environments/")[1]\n'
            'if name not in data: print("gh: Not Found (HTTP 404)",file=sys.stderr); sys.exit(1)\n'
            'print(json.dumps(data[name]))\n')
        (policy_bin / 'gh').chmod(0o755)
        limited = {'deployment_branch_policy': {'protected_branches': False, 'custom_branch_policies': True}, 'protection_rules': []}
        reviewed = {**limited, 'protection_rules': [{'type': 'required_reviewers', 'reviewers': [{'type': 'User'}]}]}
        main = {'branch_policies': [{'name': 'main', 'type': 'branch'}]}
        good = {'release-signing': limited, 'release-signing/deployment-branch-policies': main,
                'release-publish': reviewed, 'release-publish/deployment-branch-policies': main}

        def accepted(changes):
            data = {name: value for name, value in {**good, **changes}.items() if value is not None}
            env = {**os.environ, 'PATH': f'{policy_bin}:/usr/bin:/bin', 'GH_ENVIRONMENTS': json.dumps(data)}
            return subprocess.run([shutil.which('python3'), str(ROOT / 'scripts/release-policy.py'), 'environments'],
                                  env=env, text=True, capture_output=True).returncode == 0

        self.assertTrue(accepted({}))
        for changes in [
            {'release-signing': None}, {'release-publish': None}, {'release-publish': limited},
            {'release-publish': {**reviewed, 'protection_rules': [{'type': 'required_reviewers', 'reviewers': []}]}},
            {'release-signing': {**limited, 'deployment_branch_policy': None}},
            {'release-signing/deployment-branch-policies': {'branch_policies': [{'name': '*', 'type': 'branch'}]}},
            {'release-publish/deployment-branch-policies': {'branch_policies': main['branch_policies'] + [{'name': 'x', 'type': 'branch'}]}},
            {'release-publish/deployment-branch-policies': {'branch_policies': [{'name': 'main', 'type': 'tag'}]}},
        ]:
            with self.subTest(changes=changes):
                self.assertFalse(accepted(changes))

    def test_the_release_workflow_keeps_its_secrets_behind_the_two_environments(self):
        text = (ROOT / '.github/workflows/release.yml').read_text()
        ci = (ROOT / '.github/workflows/ci.yml').read_text()
        pinned = re.compile(r'^  RUST_TOOLCHAIN: .*$', re.M)
        self.assertEqual(pinned.search(text)[0], pinned.search(ci)[0])
        self.assertEqual(re.findall(r'^  (\w+):', text[text.index('\non:'):text.index('\npermissions:')], re.M), ['workflow_dispatch'])
        # A branch the tour tries is built as a release is.
        tour = (ROOT / '.github/workflows/try-app.yml').read_text()
        self.assertEqual(pinned.search(text)[0], pinned.search(tour)[0])
        xcode = re.compile(r'DEVELOPER_DIR: (.*)')
        self.assertEqual(set(xcode.findall(text)), set(xcode.findall(tour)))
        jobs = dict(re.findall(r'^  (\w+):\n(.*?)(?=^  \w+:\n|\Z)', text[text.index('\njobs:'):], re.M | re.S))
        self.assertEqual(sorted(jobs), ['build', 'check', 'publish', 'rust', 'try'])
        used = {name: set(re.findall(r'secrets\.(\w+)', body)) for name, body in jobs.items()}
        self.assertEqual(used['check'], set())
        self.assertEqual(used['rust'], set())
        self.assertEqual(used['build'], {'DEVELOPER_ID_P12', 'DEVELOPER_ID_P12_PASSWORD', 'NOTARY_KEY_P8', 'NOTARY_KEY_ID', 'NOTARY_ISSUER_ID'})
        self.assertEqual(used['publish'], {'RELEASE_TOKEN', 'SPARKLE_PRIVATE_KEY'})
        self.assertIn('    needs: check\n', jobs['build'])
        self.assertIn('    environment: release-signing\n', jobs['build'])
        # The app tour gets no secret, not even through `secrets: inherit`, and publish runs only on a DMG that was built.
        self.assertNotIn('secrets', jobs['try'] + tour)
        self.assertIn('    needs: [build, rust, try]\n', jobs['publish'])
        self.assertEqual(re.findall(r'^    if: (.*)$', jobs['publish'], re.M),
                         ["${{ !cancelled() && needs.build.result == 'success' && needs.rust.result == 'success' }}"])
        # Always there: `build` and `publish` leave the Rust checks to it (TINY_RUST_JOB).
        self.assertEqual(re.findall(r'^    if: (.*)$', jobs['rust'], re.M), [])
        self.assertEqual([name for name, body in jobs.items() if 'TINY_RUST_JOB: "1"' in body], ['build', 'publish'])
        for job in ['check', 'build']:
            self.assertIn('      statuses: read\n', jobs[job])
        # Only `skip_ci` releases without the native checks.
        self.assertIn('        if: ${{ !inputs.skip_ci }}\n', jobs['check'])
        self.assertIn('run: python3 scripts/release-policy.py app-ci . "$GITHUB_SHA"\n', jobs['check'])
        # Every release runs every command of CI's Rust job.
        rust = ci[ci.index('\n  rust:\n'):ci.index('\n  messages:\n')]
        self.assertEqual(re.findall(r'^      - run: (.*)$', jobs['rust'], re.M), re.findall(r'^      - run: (.*)$', rust, re.M))
        self.assertIn('    environment:\n      name: release-publish\n', jobs['publish'])
        # Another workflow run can write a cache, and an input pasted into a script would run as code.
        self.assertNotRegex(text, r'uses: (actions/cache|Swatinem/rust-cache)')
        for body in jobs.values():
            for script in re.findall(r'^ +run: (?:\|\n(?:(?: {10}.*)?\n)+|.*\n)', body, re.M):
                self.assertNotIn('${{', script)

    def test_app_ci_requires_passed_macos_job_and_tracks_all_native_inputs(self):
        repo = self.dir / 'repo'
        repo.mkdir()

        def git(*args):
            return subprocess.run(
                ['git', '-C', str(repo), '-c', 'user.name=t', '-c', 'user.email=t@t', *args],
                check=True, text=True, capture_output=True,
            ).stdout.strip()

        git('init', '-q')

        def commit(path, text=None):
            file_path = repo / path
            file_path.parent.mkdir(parents=True, exist_ok=True)
            file_path.write_text(text if text is not None else path + str(len(list(repo.rglob('*')))))
            git('add', '-A')
            git('commit', '-q', '-m', path)
            return git('rev-parse', 'HEAD')

        workflow = (ROOT / '.github/workflows/ci.yml').read_text()
        commit('.github/workflows/ci.yml', workflow)
        checked = commit('macos/Sources/a.swift')
        docs = commit('docs/notes.md')
        readme = commit('README.md')
        cli = commit('crates/tiny/src/main.rs')
        swift = commit('macos/Sources/b.swift')
        rust = commit('crates/tiny-core/src/lib.rs')
        script = commit('scripts/x.sh')
        metadata = commit('docs/app-metadata.json', '{"schemaVersion": 1}\n')
        other_flow = commit('.github/workflows/commit-messages.yml', 'name: Commit\n')
        flow = commit('.github/workflows/ci.yml', workflow + '\n')

        policy_bin = self.dir / 'policy-bin'
        policy_bin.mkdir()
        os.symlink(shutil.which('git'), policy_bin / 'git')
        (policy_bin / 'gh').write_text(
            '#!/bin/bash\n'
            'if [ "$1" = "run" ]; then\n'
            '  want="run list -R mxrsv/tinysift --workflow ci.yml --branch main --status success -L 30 --json headSha,databaseId,event"\n'
            '  [ "$*" = "$want" ] || { echo "UNEXPECTED gh $*" >&2; exit 97; }\n'
            '  [ -z "$GH_FAIL" ] || exit 1\n'
            '  printf \'%s\' "$GH_RUNS"\n'
            'elif [ "$1" = "api" ] && [ "$2" = "repos/mxrsv/tinysift/commits/$GH_TARGET/statuses?per_page=100" ]; then\n'
            '  printf \'%s\' "$GH_STATUSES"\n'
            'elif [ "$1" = "api" ]; then\n'
            '  id="${2##*runs/}"; id="${id%%/jobs}"\n'
            '  if [ "$id" = "99" ]; then\n'
            '    printf \'{"jobs":[{"name":"rust","status":"completed","conclusion":"success"},{"name":"macos","status":"completed","conclusion":"skipped"}]}\'\n'
            '  else\n'
            '    printf \'{"jobs":[{"name":"rust","status":"completed","conclusion":"success"},{"name":"macos","status":"completed","conclusion":"success"}]}\'\n'
            '  fi\n'
            'else\n'
            '  echo "UNEXPECTED gh $*" >&2; exit 97\n'
            'fi\n'
        )
        (policy_bin / 'gh').chmod(0o755)

        def app_ci(runs, target, fail='', statuses=()):
            payload = [{'event': 'workflow_dispatch', **r} if isinstance(r, dict) else {'headSha': r, 'databaseId': 1, 'event': 'workflow_dispatch'} for r in runs]
            env = {**os.environ, 'PATH': str(policy_bin), 'GH_RUNS': json.dumps(payload), 'GH_FAIL': fail,
                   'GH_TARGET': target, 'GH_STATUSES': json.dumps(statuses)}
            return subprocess.run(
                [shutil.which('python3'), str(ROOT / 'scripts/release-policy.py'), 'app-ci', str(repo), target],
                env=env, text=True, capture_output=True,
            )

        for target in [checked, docs, readme, cli]:
            with self.subTest(target=target):
                result = app_ci([checked], target)
                self.assertEqual((result.returncode, result.stdout.strip()), (0, checked), result.stderr)
        # A green run where macos was skipped (run id 99) must NOT waive native checks.
        self.assertNotEqual(app_ci([{'headSha': docs, 'databaseId': 99}], docs).returncode, 0)
        # Falls through past skipped run 99 to the earlier run that actually ran and passed macos.
        self.assertEqual(app_ci([{'headSha': docs, 'databaseId': 99}, {'headSha': checked, 'databaseId': 1}], docs).stdout.strip(), checked)
        for target in [swift, rust, script, metadata, other_flow, flow]:
            with self.subTest(target=target):
                self.assertNotEqual(app_ci([checked], target).returncode, 0)
        self.assertEqual(app_ci(['f' * 40, flow], flow).stdout.strip(), flow)
        self.assertNotEqual(app_ci([], docs).returncode, 0)
        # Push runs from before CI went manual still count; a pull_request run on the same commit never does.
        self.assertEqual(app_ci([{'headSha': checked, 'databaseId': 1, 'event': 'push'}], docs).stdout.strip(), checked)
        self.assertNotEqual(app_ci([{'headSha': checked, 'databaseId': 1, 'event': 'pull_request'}], docs).returncode, 0)
        self.assertNotEqual(app_ci([checked], docs, fail='1').returncode, 0)
        # The maintainer's Mac: its newest status on the exact commit, recorded by the maintainer's own login.
        good = {'context': 'mac-checks', 'state': 'success', 'creator': {'login': 'mxrsv'}}
        self.assertEqual(app_ci([], swift, statuses=[{**good, 'context': 'other', 'state': 'failure'}, good]).stdout.strip(), swift)
        for statuses in [[{**good, 'state': 'failure'}, good], [{**good, 'state': 'pending'}], [{**good, 'context': 'other'}],
                         [{**good, 'creator': {'login': 'github-actions[bot]'}}], [{**good, 'creator': None}]]:
            with self.subTest(statuses=statuses):
                self.assertNotEqual(app_ci([], swift, statuses=statuses).returncode, 0)
        # A green CI run counts while the Mac has no result, never against its failure.
        self.assertEqual(app_ci([swift], swift, statuses=[{**good, 'state': 'pending'}]).stdout.strip(), swift)
        self.assertNotEqual(app_ci([swift], swift, statuses=[{**good, 'state': 'failure'}]).returncode, 0)
        # Nor against a failure that a later run, stopped before its end, left behind.
        self.assertNotEqual(app_ci([swift], swift, statuses=[{**good, 'state': 'pending'}] * 2 + [{**good, 'state': 'failure'}, good]).returncode, 0)
        self.assertEqual(app_ci([swift], swift, statuses=[{**good, 'state': 'pending'}, good, {**good, 'state': 'failure'}]).stdout.strip(), swift)

    def test_core_ci_accepts_only_green_runs_on_main_for_the_exact_commit(self):
        commit = 'a' * 40
        policy_bin = self.dir / 'core-ci-bin'
        policy_bin.mkdir()
        (policy_bin / 'gh').write_text(
            '#!/bin/bash\n'
            f'want="run list -R mxrsv/tinysift --workflow ci.yml --branch main --commit {commit} -L 10 '
            '--json headSha,status,conclusion,databaseId,event"\n'
            '[ "$*" = "$want" ] || { echo "UNEXPECTED gh $*" >&2; exit 97; }\n'
            'printf \'%s\' "$GH_RUNS"\n'
        )
        (policy_bin / 'gh').chmod(0o755)

        def core_ci(*runs):
            payload = [{'headSha': commit, 'status': 'completed', 'conclusion': 'success', 'databaseId': 1, **r} for r in runs]
            env = {**os.environ, 'PATH': f'{policy_bin}:/usr/bin:/bin', 'GH_RUNS': json.dumps(payload)}
            env.pop('TINY_RELEASE_WORK_ROOT', None)
            return subprocess.run([shutil.which('python3'), str(ROOT / 'scripts/release-policy.py'), 'core-ci', commit],
                                  env=env, text=True, capture_output=True).returncode

        self.assertEqual(core_ci({'event': 'workflow_dispatch'}), 0)
        self.assertEqual(core_ci({'event': 'push'}), 0)
        self.assertNotEqual(core_ci({'event': 'pull_request'}), 0)
        self.assertNotEqual(core_ci({'event': 'workflow_dispatch', 'conclusion': 'failure'}), 0)
        self.assertNotEqual(core_ci({'event': 'workflow_dispatch', 'headSha': 'b' * 40}), 0)
        self.assertEqual(core_ci({'event': 'workflow_dispatch', 'conclusion': 'failure'}, {'event': 'workflow_dispatch'}), 0)
        self.assertNotEqual(core_ci(), 0)

    def test_the_work_folder_is_outside_the_caches_smart_clean_takes(self):
        definitions = (ROOT / 'scripts/release-app.sh').read_text().rsplit('\ncase "${1:-}" in', 1)[0]
        harness = self.app / 'scripts/work-root.sh'
        harness.write_text(definitions + '\nprintf "%s" "$WORK_ROOT"\n')
        result = subprocess.run(['/bin/bash', str(harness)], env={**self.env, 'HOME': '/Users/someone'}, text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(result.stdout.startswith('/Users/someone/'), result.stdout)
        self.assertNotIn('/Library/Caches', result.stdout)

    def test_ship_stops_on_notes_placeholders_and_otherwise_only_previews(self):
        (self.work / 'notes.md').write_text('<One sentence naming the release>')
        result = self.run_shell('ship')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('Finish the placeholders', result.stdout)
        self.assertEqual(self.writes(), [])
        (self.work / 'notes.md').write_text('Release notes')
        result = self.run_shell('ship')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('Nothing is published yet', result.stdout)
        self.assertEqual(self.writes(), [])

    def test_wrong_commit_or_pending_ci_is_rejected(self):
        for updates in [{'ci_commit': 'c' * 40}, {'ci': 'in_progress'}]:
            with self.subTest(updates=updates):
                self.state.update(updates)
                self.state['dirty'] = ' M Cargo.toml\n'
                self.assert_blocked(self.run_shell())

    def test_same_latest_version_with_different_archive_is_rejected(self):
        self.state.update(feed=feed('0.1.4', 4), releases_json=releases_json('0.1.4'), released=True, sha='d' * 64)
        self.assert_blocked(self.run_shell())

    def test_cask_is_reloaded_after_feed_publication(self):
        self.state['cask_race'] = '0.1.5'
        result = self.run_shell()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.writes(), ['release', 'feed'])

    def test_cask_cas_conflict_fails_without_retry_or_announcement(self):
        self.state['cask_cas_fail'] = True
        result = self.run_shell()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.writes(), ['release', 'feed', 'cask-conflict'])

    def test_same_cask_version_with_different_bytes_is_rejected(self):
        self.state.update(cask_version='0.1.4', cask_sha='d' * 64)
        self.assert_blocked(self.run_shell())

    def test_malformed_remote_feed_is_rejected(self):
        self.state['feed'] = '<rss><channel><item></rss>'
        self.assert_blocked(self.run_shell())

    OVERRIDES = ['TINY_UPDATE_FEED_URL', 'TINY_UPDATE_PUBLIC_KEY', 'TINY_CORE_PATH']

    def test_a_mac_build_never_takes_feed_key_or_core_path_from_the_shell(self):
        src = self.dir / 'work/src'
        (src / 'scripts').mkdir(parents=True, exist_ok=True)

        def write_script(path, body):
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('#!/bin/bash\n' + body)
            path.chmod(0o755)

        names = ' '.join(self.OVERRIDES)
        write_script(src / 'scripts/build-native-app.sh', 'for n in ' + names + '; do echo "$n=${!n-unset}"; done >> "$WRITES"; mkdir -p macos/.build/symbols/arm64\n')
        write_script(src / 'macos/.build/TinySift.app/Contents/MacOS/Tiny', '')
        write_script(src / 'scripts/package-dmg.sh', 'mkdir -p macos/.build/dmg && : > macos/.build/dmg/TinySift-0.1.4.dmg\n')
        # The symbols of an earlier try of this version.
        (self.work / 'symbols/old').mkdir(parents=True)
        os.symlink(shutil.which('head'), self.bin / 'head')
        for name in self.OVERRIDES:
            self.env[name] = 'https://test.invalid/' + name
        self.env['WRITES'] = str(self.dir / 'writes')
        stubs = f"""ditto() {{ cp -R "$1" "$2"; }}
arch() {{ [ "$1" = -x86_64 ] && {{ [ "$2" = /usr/bin/true ] || echo "intel ${{*:2}}" >> "$WRITES"; }}; }}
security() {{ echo '  1) ABC "Developer ID Application: Fixture"'; }}
xcrun() {{ :; }}
rust_builds_for_intel() {{ :; }}
prepare_on_mac 0.1.4 4 '{src}' '{self.work}' {COMMIT}; exit $?"""
        result = self.run_shell('prepare', extra=stubs)
        log = (self.work / 'build.log').read_text() if (self.work / 'build.log').exists() else ''
        self.assertEqual(result.returncode, 0, result.stderr + log)
        intel = 'intel macos/.build/TinySift.app/Contents/MacOS/Tiny --smoke-test'
        self.assertEqual(self.writes(), [f'{name}=unset' for name in self.OVERRIDES] + [intel])
        self.assertEqual([p.name for p in (self.work / 'symbols').iterdir()], ['arm64'])
        # A smoke test that fails still leaves the symbols its crash is read with.
        write_script(src / 'macos/.build/TinySift.app/Contents/MacOS/Tiny', 'exit 1\n')
        failed = self.run_shell('prepare', extra=stubs)
        self.assertIn('the Mac build failed', failed.stderr)
        self.assertEqual([p.name for p in (self.work / 'symbols').iterdir()], ['arm64'])
        write_script(src / 'macos/.build/TinySift.app/Contents/MacOS/Tiny', '')
        no_target = self.run_shell('prepare', extra=stubs.replace('rust_builds_for_intel() { :;', 'rust_builds_for_intel() { return 1;'))
        self.assertIn('rustup target add x86_64-apple-darwin', no_target.stderr)
        self.assertEqual(self.writes(), [])
        without_rosetta = self.run_shell('prepare', extra=stubs.replace('arch() {', 'arch() { return 1;'))
        self.assertEqual(without_rosetta.returncode, 0, without_rosetta.stderr)
        self.assertIn('NOT CHECKED: this Mac has no Rosetta', without_rosetta.stdout)
        self.assertEqual(self.writes(), [f'{name}=unset' for name in self.OVERRIDES])

    def test_the_dmg_must_carry_the_feed_and_key_of_its_commit(self):
        src = self.dir / 'export'
        (src / 'macos/Resources').mkdir(parents=True)
        feed_url = 'https://tinysift.app/updates/appcast.xml'
        (src / 'macos/Resources/Updates.plist').write_bytes(plistlib.dumps({'SUFeedURL': feed_url, 'SUPublicEDKey': 'KEY'}))
        expected = {'SUFeedURL': feed_url, 'SUPublicEDKey': 'KEY'}
        plist = self.dir / 'Info.plist'

        def matches(bundle):
            plist.write_bytes(plistlib.dumps(bundle))
            extra = f'[ "$(bundle_settings \'{plist}\')" = "$(commit_settings \'{src}\')" ]; exit $?'
            return self.run_shell('prepare', extra=extra).returncode == 0

        self.assertTrue(matches(expected))
        self.assertFalse(matches({**expected, 'SUFeedURL': 'https://test.invalid/feed'}))
        self.assertFalse(matches({**expected, 'SUPublicEDKey': 'WRONG'}))
        self.assertFalse(matches({'SUFeedURL': feed_url}))

    def test_export_commit_uses_detached_worktree_when_missing_or_dirty(self):
        src = self.dir / 'fresh-worktree'
        # Use real export_commit from release-app.sh (do not stub it).
        definitions = (self.app / 'scripts/release-app.sh').read_text().rsplit('\ncase "${1:-}" in', 1)[0]
        harness = self.app / 'scripts/export-harness.sh'
        (self.dir / 'state.json').write_text(json.dumps(self.state))
        harness.write_text(definitions + f'''
ROOT='{self.app}'
SITE_DIR='{self.site}'
sparkle_bin() {{ printf '%s' '{self.bin}'; }}
export_commit {COMMIT} '{src}'
''')
        result = subprocess.run(['/bin/bash', str(harness)], env=self.env, text=True, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.writes(), ['worktree-add'])

    def test_a_worktree_moves_to_the_next_commit_and_keeps_its_build(self):
        repo, src, tools = self.dir / 'repo', self.dir / 'kept/src', self.dir / 'tools'
        repo.mkdir()
        (tools / 'bin').mkdir(parents=True)
        (tools / 'bin/swift').write_text('#!/bin/bash\n')
        (tools / 'bin/swift').chmod(0o755)

        def git(*args, at=repo):
            return subprocess.run(['git', '-C', str(at), '-c', 'user.name=t', '-c', 'user.email=t@example.com', '-c', 'core.hooksPath=/dev/null', *args],
                                  check=True, text=True, capture_output=True).stdout.strip()

        def commit(text):
            (repo / 'source').write_text(text)
            (repo / '.gitignore').write_text('/target\n')
            git('add', '.')
            git('commit', '-qm', text)
            return git('rev-parse', 'HEAD')

        definitions = (self.app / 'scripts/release-app.sh').read_text().rsplit('\ncase "${1:-}" in', 1)[0]
        harness = self.app / 'scripts/export-harness.sh'

        def export(revision):
            harness.write_text(definitions + f"\nROOT='{repo}'\nexport_commit {revision} '{src}'\n")
            env = {**os.environ, 'PATH': f"{tools / 'bin'}:{os.environ['PATH']}"}
            result = subprocess.run(['/bin/bash', str(harness)], env=env, text=True, capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual((git('rev-parse', 'HEAD', at=src), git('status', '--porcelain', at=src)), (revision, ''))

        git('init', '-q')
        first, second = commit('one'), commit('two')
        export(first)
        (src / 'target').mkdir()
        (src / 'target/product').write_text('compiled')
        (src / 'source').write_text('edited')
        (src / 'stray').write_text('')
        export(second)
        self.assertEqual((src / 'source').read_text(), 'two')
        self.assertFalse((src / 'stray').exists())
        self.assertEqual((src / 'target/product').read_text(), 'compiled')
        # A folder that is no worktree is replaced: git would otherwise act on a repository around it.
        shutil.rmtree(src)
        src.mkdir()
        (src / 'target').mkdir()
        export(second)
        self.assertFalse((src / 'target').exists())


if __name__ == '__main__':
    unittest.main()
