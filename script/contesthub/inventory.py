#!/usr/bin/env python3
"""Compare the pinned upstream tree and a release commit, without generated files."""
import json
import re
import subprocess
import sys
from pathlib import Path


def git(*args):
    return subprocess.check_output(['git', *args]).decode('utf-8')


def inventory(rev):
    commit = git('rev-parse', '--verify', rev + '^{commit}').strip()
    files = set(git('ls-tree', '-rz', '--name-only', commit).strip('\0').split('\0'))
    files = {path for path in files if not path.startswith('vendor/contesthub/')}
    summary = {'commit': commit, 'source_files': len(files)}
    for name, pattern in {
        'controllers': r'app/controllers/.*_controller\.rb$',
        'models': r'app/models/.*\.rb$',
        'jobs_and_workers': r'(?:app/(?:jobs|workers)/.*|(?:app|lib)/.*_(?:job|worker))\.rb$',
        'api_serializers': r'lib/api/v1/.*\.rb$',
        'graphql': r'app/graphql/.*\.rb$',
        'frontend': r'ui/(?:features|shared)/.*\.[jt]sx?$',
        'workspace_manifests': r'(?:packages|ui/shared)/[^/]+/package.json$|ui/engine/package.json$',
    }.items():
        summary[name] = sum(bool(re.match(pattern, path)) for path in files)
    summary['route_declarations'] = len(re.findall(r'^ +(?:get|post|patch|put|delete|match|resources?) ', git('show', commit + ':config/routes.rb'), re.M))
    summary['ruby_specs'] = len(re.findall(r'^    [\w.-]+ \([\d.]+[^)]*\)$', git('show', commit + ':Gemfile.lock'), re.M))
    summary['yarn_resolutions'] = git('show', commit + ':yarn.lock').count('\n  resolved ')
    return summary, files


contract = json.loads(Path(__file__).with_name('contract.json').read_text())
before, original = inventory(contract['canvas_baseline'])
after, current = inventory(sys.argv[1] if len(sys.argv) > 1 else 'HEAD')
report = {'baseline': before, 'candidate': after, 'removed_files': sorted(original - current), 'features': {}}
failed = False
for name, feature in contract['retired'].items():
    prefixes = tuple(feature['sources'])
    removed = sorted(path for path in original - current if path.startswith(prefixes))
    remaining = sorted(path for path in current if path.startswith(prefixes))
    report['features'][name] = {'removed': removed, 'remaining': remaining}
    failed |= bool(remaining)
print(json.dumps(report, indent=2, sort_keys=True))
sys.exit(int(failed))
