#!/usr/bin/env python3
"""Read-only upstream release policy; never publishes or signs binaries."""
import argparse
import datetime as dt
import json
import re
import urllib.request

def version(tag):
    m = re.fullmatch(r'v?(\d+)\.(\d+)\.(\d+)', tag)
    return tuple(map(int, m.groups())) if m else None

def evaluate(releases, baseline, now):
    stable = {}
    for release in releases:
        v = version(release['tag_name'])
        if not v or v <= baseline or release['draft'] or release['prerelease']:
            continue
        if not release.get('published_at'):
            continue
        stable[v] = release
    ordered = sorted(stable)
    latest = stable[ordered[-1]] if ordered else None
    age = (now - dt.datetime.fromisoformat(latest['published_at'].replace('Z', '+00:00'))).total_seconds() / 86400 if latest else 0
    return {'baseline': '.'.join(map(str, baseline)), 'new_stable': [stable[v]['tag_name'] for v in ordered],
            'candidate': latest['tag_name'] if latest else None, 'age_days': round(age, 2),
            'eligible': len(ordered) >= 2 and age >= 7,
            'security_review_required': True, 'publication': 'manual approval required'}

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--baseline', required=True)
    args = parser.parse_args()
    baseline = version(args.baseline)
    if baseline is None:
        parser.error('Invalid baseline')
    releases = []
    for page in range(1, 21):
        req = urllib.request.Request(f'https://api.github.com/repos/rustdesk/rustdesk/releases?per_page=100&page={page}', headers={'Accept':'application/vnd.github+json','User-Agent':'Toptek-release-monitor'})
        with urllib.request.urlopen(req, timeout=30) as response:
            batch = json.load(response)
        releases.extend(batch)
        if len(batch) < 100:
            break
    else:
        raise RuntimeError('Release pagination limit reached')
    print(json.dumps(evaluate(releases, baseline, dt.datetime.now(dt.timezone.utc)), indent=2))

if __name__ == '__main__':
    main()
