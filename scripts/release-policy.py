#!/usr/bin/env python3
"""Fail-closed release guards for the TinySift monorepo publisher."""
import base64
import binascii
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import xml.etree.ElementTree as ET

RELEASES_REPO = 'mxrsv/tinysift'
TAP_PATH = 'repos/mxrsv/homebrew-tap/contents/Casks/tinysift.rb'
FEED_REL_PATH = 'public/updates/appcast.xml'
RELEASES_JSON_REL_PATH = 'src/data/releases.json'
SPARKLE = '{http://www.andymatuschak.org/xml-namespaces/sparkle}'
# Seconds between the seven groups Sparkle offers a scheduled update to, so a bad build reaches a seventh of the Macs on
# its first day and all of them only after a week. A manual Check for Updates is never held back.
PHASED_ROLLOUT_SECONDS = 86400


def require(condition, message):
    if not condition:
        raise ValueError(message)


def command(*args):
    result = subprocess.run(args, text=True, capture_output=True)
    require(result.returncode == 0, f'{args[0]} failed; release state could not be verified')
    return result.stdout


def gh_json(endpoint, absent=False):
    result = subprocess.run(['gh', 'api', endpoint], text=True, capture_output=True)
    if absent and result.returncode and re.search(r'\(HTTP 404\)', result.stderr):
        return None
    require(result.returncode == 0, 'GitHub state could not be verified')
    return json.loads(result.stdout)


def version(value):
    require(isinstance(value, str) and re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', value), 'Invalid release version')
    return tuple(map(int, value.split('.')))


def build_number(value):
    require(isinstance(value, str) and re.fullmatch(r'[0-9]+', value), 'Invalid release build number')
    return int(value)


def valid_ed_signature(value):
    if not isinstance(value, str) or not value.strip():
        return False
    try:
        decoded = base64.b64decode(value.strip(), validate=True)
    except (binascii.Error, ValueError):
        return False
    # Reject 64-byte all-zero or single-byte placeholder signatures.
    return len(decoded) == 64 and len(set(decoded)) > 1


# CI runs only by hand since 2026-12-14 (workflow_dispatch on main); push runs from before then still count.
# A pull_request run never counts: it checked the PR's merge ref, a tree that may never reach main.
MAIN_CI_EVENTS = ('workflow_dispatch', 'push')


def core_ci(commit):
    require(re.fullmatch(r'[0-9a-f]{40}', commit), 'Invalid release commit SHA')
    # release.yml runs the Rust checks in a job of its own beside the build, and `publish` waits for it.
    if os.environ.get('GITHUB_ACTIONS') == 'true' and os.environ.get('TINY_RUST_JOB') == '1':
        return
    # When hosted CI has not run on the commit, release-app.sh runs the Rust gates locally on the clean
    # detached worktree and records the commit here.
    work = os.environ.get('TINY_RELEASE_WORK_ROOT')
    if work and Path(work, 'core-checks', commit).is_file():
        return
    runs = json.loads(command('gh', 'run', 'list', '-R', RELEASES_REPO, '--workflow', 'ci.yml',
                              '--branch', 'main', '--commit', commit, '-L', '10',
                              '--json', 'headSha,status,conclusion,databaseId,event'))
    require(any(run['event'] in MAIN_CI_EVENTS and run['headSha'] == commit and run['status'] == 'completed'
                and run['conclusion'] == 'success' for run in runs),
            'CI must be green on the exact release commit, or its Rust checks must pass on this Mac')


def native_check_paths(root):
    """The inputs the native checks read: ci.yml's own NATIVE_PATHS list, so it lives in one place."""
    text = Path(root, '.github/workflows/ci.yml').read_text()
    match = re.search(r'^ +NATIVE_PATHS:\s*"([^"]+)"', text, re.M)
    require(match, 'ci.yml has no NATIVE_PATHS definition')
    paths = match.group(1).split()
    return [path[:-3] if path.endswith('/**') else path for path in paths]


def run_passed_macos_job(run_id):
    data = gh_json(f'repos/{RELEASES_REPO}/actions/runs/{run_id}/jobs')
    jobs = data.get('jobs', []) if isinstance(data, dict) else []
    def passed(name):
        return any(
            job.get('name') == name
            and job.get('status') == 'completed'
            and job.get('conclusion') == 'success'
            for job in jobs
        )

    # Since 2026-12-04 test-native.sh runs in two halves, `macos` and `macos-app`; a run that has `macos-app` needs both.
    # Older runs have only `macos`, which ran the whole script.
    names = {job.get('name') for job in jobs}
    return passed('macos') and ('macos-app' not in names or passed('macos-app'))


# The commit status `release-app.sh check` leaves after running the native checks on the maintainer's Mac.
MAC_CHECKS = 'mac-checks'


def mac_checks(commit):
    """The state of the newest `mac-checks` status on exactly COMMIT, or None when the maintainer's own login did not record it."""
    require(re.fullmatch(r'[0-9a-f]{40}', commit), 'Invalid release commit SHA')
    # GitHub lists the newest first, so a later failure withdraws an earlier success.
    statuses = gh_json(f'repos/{RELEASES_REPO}/commits/{commit}/statuses?per_page=100')
    records = [status for status in statuses if status.get('context') == MAC_CHECKS]
    newest = next(iter(records), None)
    # A run that began but recorded no end withdraws a success, never a failure.
    if newest and newest.get('state') == 'pending' and next((r['state'] for r in records if r.get('state') != 'pending'), '') == 'failure':
        return 'failure'
    if newest is None or (newest.get('creator') or {}).get('login') != RELEASES_REPO.split('/')[0]:
        return None
    return newest.get('state')


def app_ci(root, commit):
    """Print COMMIT when its native checks passed on the maintainer's Mac, or a main commit whose green CI run covers it.

    A run covers it when it is on main and actually ran and passed the macos job on COMMIT's native inputs.

    Only runs on main itself count (MAIN_CI_EVENTS).
    Requiring a successful `macos` job ensures a docs-only push (where macos was skipped) can never waive native checks.
    """
    recorded = mac_checks(commit)
    if recorded == 'success':
        print(commit)
        return
    # Not even a green CI run outweighs it: the Mac saw something CI did not.
    require(recorded != 'failure', f'the native checks failed on the maintainer\'s Mac for {commit}: fix it, or run scripts/release-app.sh check again')
    paths = native_check_paths(root)
    runs = json.loads(command('gh', 'run', 'list', '-R', RELEASES_REPO, '--workflow', 'ci.yml', '--branch', 'main',
                              '--status', 'success', '-L', '30', '--json', 'headSha,databaseId,event'))
    for run in runs:
        if run['event'] not in MAIN_CI_EVENTS:
            continue
        same = subprocess.run(['git', '-C', root, 'diff', '--quiet', run['headSha'], commit, '--', *paths],
                              capture_output=True)
        if same.returncode == 0 and run_passed_macos_job(run['databaseId']):
            print(run['headSha'])
            return
    raise ValueError(f'the native checks did not pass for {commit}: run scripts/release-app.sh check on the maintainer\'s Mac '
                     '(no green CI run on main covers its inputs either)')


# The environments of .github/workflows/release.yml: SIGNING holds the certificate, PUBLISHING the feed key and the token.
SIGNING_ENVIRONMENT, PUBLISHING_ENVIRONMENT = 'release-signing', 'release-publish'


def release_environments():
    """GitHub creates a missing environment by itself, with no protection, so the workflow checks both before it uses one."""
    for name in (SIGNING_ENVIRONMENT, PUBLISHING_ENVIRONMENT):
        path = f'repos/{RELEASES_REPO}/environments/{name}'
        data = gh_json(path, absent=True)
        require(data is not None, f'Environment {name} does not exist; see docs/operations/release.md')
        policy = data.get('deployment_branch_policy') or {}
        require(policy.get('custom_branch_policies') is True, f'Environment {name} must be limited to the main branch')
        allowed = gh_json(f'{path}/deployment-branch-policies').get('branch_policies', [])
        require([(rule.get('name'), rule.get('type', 'branch')) for rule in allowed] == [('main', 'branch')],
                f'Environment {name} must allow the main branch and nothing else')
        if name == PUBLISHING_ENVIRONMENT:
            require(any(rule.get('type') == 'required_reviewers' and rule.get('reviewers')
                        for rule in data.get('protection_rules', [])),
                    f'Environment {name} has no required reviewer: a release would publish with nobody approving it')


def current_site_state(site_dir):
    remote = os.environ.get('RELEASE_GIT_REMOTE', 'origin')
    # Explicit destination: reads and CAS commits below refer to this exact fetched branch.
    command('git', '-C', site_dir, 'fetch', '--quiet', remote, 'main:refs/remotes/origin/main')
    revision = command('git', '-C', site_dir, 'rev-parse', 'refs/remotes/origin/main').strip()
    prefix = command('git', '-C', site_dir, 'rev-parse', '--show-prefix').strip()
    feed_path = f'{prefix}{FEED_REL_PATH}'
    feed = command('git', '-C', site_dir, 'show', f'{revision}:{feed_path}')
    releases_path = f'{prefix}{RELEASES_JSON_REL_PATH}'
    releases_result = subprocess.run(['git', '-C', site_dir, 'show', f'{revision}:{releases_path}'],
                                     text=True, capture_output=True)
    releases_text = releases_result.stdout if releases_result.returncode == 0 else None
    return feed, releases_text, revision


def entries(text):
    document = ET.fromstring(text)
    require(document.tag == 'rss' and document.find('channel') is not None, 'Invalid release feed')
    result = []
    for item in document.findall('./channel/item'):
        enclosure = item.find('enclosure')
        require(enclosure is not None, 'Feed item has no archive')
        item_version = item.findtext(SPARKLE + 'shortVersionString') or enclosure.get(SPARKLE + 'shortVersionString')
        item_build = item.findtext(SPARKLE + 'version') or enclosure.get(SPARKLE + 'version')
        result.append((
            version(item_version),
            build_number(item_build),
            enclosure.get('url'),
            enclosure.get('length'),
            enclosure.get(SPARKLE + 'edSignature'),
        ))
    return result


def verify_feed_notes(feed_file, candidate_build, notes_file):
    """Without these notes in the feed, Sparkle's update window opens with no word on what changed."""
    notes = Path(notes_file).read_text(encoding='utf-8').strip()
    require(notes, 'Release notes are empty')
    item = next(item for item in ET.parse(feed_file).findall('./channel/item')
                if item.findtext(SPARKLE + 'version') == candidate_build)
    description = item.find('description')
    require(description is not None and (description.text or '').strip() == notes,
            'Generated feed does not carry the release notes')
    # Without the format Sparkle reads the notes as HTML and runs the bullets together.
    require(description.get(SPARKLE + 'format') == 'markdown', 'Generated feed does not mark the release notes as Markdown')


def verify_feed_file(feed_file, candidate_version, candidate_build, expected_url, expected_length, notes_file):
    parsed_version, parsed_build = version(candidate_version), build_number(candidate_build)
    require(re.fullmatch(r'[0-9]+', str(expected_length)) and int(expected_length) > 0, 'Invalid archive byte length')
    items = entries(Path(feed_file).read_text())
    matches = [item for item in items if item[0] == parsed_version and item[1] == parsed_build]
    require(len(matches) == 1, f'Generated feed must contain exactly one entry for {candidate_version} ({candidate_build})')
    _, _, url, length, signature = matches[0]
    require(url == expected_url, f'Generated feed enclosure URL mismatch: {url}')
    require(length == str(int(expected_length)), f'Generated feed enclosure length mismatch: {length} != {expected_length}')
    require(valid_ed_signature(signature), 'Generated feed entry is missing a valid 64-byte sparkle:edSignature')
    # generate_appcast writes this for an app without Intel code, and Sparkle then offers the update to no Intel Mac.
    require(ET.parse(feed_file).find(f'.//{SPARKLE}hardwareRequirements') is None, 'Generated feed excludes Intel Macs')
    verify_feed_notes(feed_file, candidate_build, notes_file)
    return signature.strip()


def resolve_tag_commit(tag_name, absent=False):
    ref = gh_json(f'repos/{RELEASES_REPO}/git/ref/tags/{tag_name}', absent=absent)
    if ref is None:
        return None
    obj = ref['object']
    sha = obj['sha']
    obj_type = obj['type']
    while obj_type == 'tag':
        tag_obj = gh_json(f'repos/{RELEASES_REPO}/git/tags/{sha}')
        obj = tag_obj['object']
        sha = obj['sha']
        obj_type = obj['type']
    require(obj_type == 'commit' and re.fullmatch(r'[0-9a-f]{40}', sha),
            f'Tag {tag_name} does not resolve to a commit SHA')
    return sha


def verify_release_payload(released, candidate_version, sha, commit):
    require(not released.get('draft'), f'Release app-v{candidate_version} must not be a draft')
    require(not released.get('prerelease'), f'Release app-v{candidate_version} must be a full release, not a prerelease')
    assets = released['assets']
    require(len(assets) == 1 and assets[0]['name'] == f'TinySift-{candidate_version}.dmg'
            and assets[0].get('digest') == 'sha256:' + sha,
            'Existing release does not contain the exact prepared archive')
    tag_commit = resolve_tag_commit(f'app-v{candidate_version}')
    require(tag_commit == commit,
            f'Tag app-v{candidate_version} points to {tag_commit}, not the prepared commit {commit}')


def verify_latest_release(candidate_version, sha, commit):
    version(candidate_version)
    require(re.fullmatch(r'[0-9a-f]{64}', sha), 'Invalid archive digest')
    require(re.fullmatch(r'[0-9a-f]{40}', commit), 'Invalid release commit SHA')
    released = gh_json(f'repos/{RELEASES_REPO}/releases/tags/app-v{candidate_version}')
    verify_release_payload(released, candidate_version, sha, commit)
    latest = gh_json(f'repos/{RELEASES_REPO}/releases/latest')
    require(latest.get('tag_name') == f'app-v{candidate_version}',
            f'/releases/latest points to {latest.get("tag_name")}, not app-v{candidate_version}')
    verify_release_payload(latest, candidate_version, sha, commit)


def releases_json_is_current(releases_text, candidate_version):
    # A missing remote releases.json must trigger repair, never silently count as current.
    if releases_text is None:
        return False
    rows = json.loads(releases_text)
    return isinstance(rows, list) and len(rows) > 0 and isinstance(rows[0], dict) and rows[0].get('version') == candidate_version


def publication(site_dir, candidate_version, candidate_build, sha, commit, expected_length, expected_signature):
    parsed_version, parsed_build = version(candidate_version), build_number(candidate_build)
    require(re.fullmatch(r'[0-9a-f]{64}', sha), 'Invalid archive digest')
    require(re.fullmatch(r'[0-9]+', str(expected_length)) and int(expected_length) > 0, 'Invalid archive byte length')
    require(valid_ed_signature(expected_signature), 'Invalid expected Sparkle signature')
    core_ci(commit)
    feed, releases_text, revision = current_site_state(site_dir)
    items = entries(feed)
    # Check an existing remote tag BEFORE creating any release, because GitHub ignores --target when the tag exists.
    existing_tag_commit = resolve_tag_commit(f'app-v{candidate_version}', absent=True)
    if existing_tag_commit is not None:
        require(existing_tag_commit == commit,
                f'Tag app-v{candidate_version} already exists at {existing_tag_commit}, not prepared commit {commit}')
    released = gh_json(f'repos/{RELEASES_REPO}/releases/tags/app-v{candidate_version}', absent=True)
    if released is not None:
        verify_release_payload(released, candidate_version, sha, commit)
    if items:
        latest_version, latest_build = max(item[0] for item in items), max(item[1] for item in items)
        if parsed_version == latest_version and parsed_build == latest_build:
            expected_url = f'https://github.com/{RELEASES_REPO}/releases/download/app-v{candidate_version}/TinySift-{candidate_version}.dmg'
            matching = [item for item in items if item[0] == parsed_version and item[1] == parsed_build and item[2] == expected_url]
            require(released is not None and len(matching) == 1,
                    'Idempotent publish requires the exact latest version, build and released archive')
            _, _, _, remote_length, remote_sig = matching[0]
            require(remote_length == str(int(expected_length)),
                    f'Existing feed enclosure length {remote_length} does not match prepared archive length {expected_length}')
            require(valid_ed_signature(remote_sig) and remote_sig.strip() == expected_signature.strip(),
                    'Existing feed entry signature does not match the prepared signed archive')
            if not releases_json_is_current(releases_text, candidate_version):
                return 'repair', revision
            return 'current', revision
        require(parsed_version > latest_version and parsed_build > latest_build,
                'Prepared release is stale: both version and build must exceed the latest feed')
    return 'new', revision


def cask_update(candidate_version, sha):
    data = gh_json(TAP_PATH)
    text = base64.b64decode(data['content'], validate=False).decode('utf-8')
    versions = re.findall(r'^  version "([^"]+)"$', text, flags=re.MULTILINE)
    hashes = re.findall(r'^  sha256 "([^"]+)"$', text, flags=re.MULTILINE)
    require(len(versions) == len(hashes) == 1, 'Cask version/hash could not be verified')
    old_version, new_version = version(versions[0]), version(candidate_version)
    require(new_version >= old_version, 'Cask already offers a newer release')
    if new_version == old_version:
        require(hashes[0] == sha, 'Cask has the same version with different archive bytes')
    updated = text.replace(f'  version "{versions[0]}"', f'  version "{candidate_version}"')
    updated = updated.replace(f'  sha256 "{hashes[0]}"', f'  sha256 "{sha}"')
    # The app runs on Intel too, so Homebrew must not refuse it there.
    updated = re.sub(r'^  depends_on arch: :arm64\n', '', updated, flags=re.MULTILINE)
    if updated == text:
        return None
    return {'message': f'feat(tinysift): update to {candidate_version}', 'sha': data['sha'],
            'content': base64.b64encode(updated.encode()).decode()}


def main():
    action, *args = sys.argv[1:]
    if action == 'core-ci' and len(args) == 1:
        core_ci(args[0])
    elif action == 'environments' and not args:
        release_environments()
    elif action == 'rollout-interval' and not args:
        print(PHASED_ROLLOUT_SECONDS)
    elif action == 'app-ci' and len(args) == 2:
        app_ci(*args)
    elif action == 'verify-feed' and len(args) == 6:
        print(verify_feed_file(*args))
    elif action == 'verify-release' and len(args) == 3:
        verify_latest_release(*args)
    elif action in ('publication', 'cask') and len(args) == 7:
        state, revision = publication(*args)
        if action == 'publication':
            # Also reject a newer cask before the first publication write.
            cask_update(args[1], args[3])
            print(state, revision)
        else:
            require(state == 'current', 'Publish the exact release feed and changelog before updating the cask')
            update = cask_update(args[1], args[3])
            if update is not None:
                print(json.dumps(update))
    else:
        raise ValueError(
            'Usage: release-policy.py core-ci COMMIT | environments | rollout-interval | app-ci ROOT COMMIT | '
            'verify-feed FEED_FILE VERSION BUILD URL LENGTH NOTES_FILE | verify-release VERSION SHA COMMIT | '
            'publication|cask SITE_DIR VERSION BUILD SHA COMMIT LENGTH ED_SIGNATURE'
        )


if __name__ == '__main__':
    try:
        main()
    except (ValueError, KeyError, TypeError, ET.ParseError, OSError) as error:
        sys.exit(f'Release policy: {error}')
