"""Inspect or publish a specific eNet Remote version via App Store Connect."""
import argparse
import time

from asc import API

APP_ID = '6841670770'
PLATFORMS = {'ios': 'IOS', 'macos': 'MAC_OS'}
PENDING = 'PENDING_DEVELOPER_RELEASE'
RELEASED = {'PROCESSING_FOR_DISTRIBUTION', 'READY_FOR_DISTRIBUTION', 'READY_FOR_SALE'}


def check_version(api, platform, version):
    records = api.list(f'/apps/{APP_ID}/appStoreVersions', **{
        'filter[platform]': platform,
        'filter[versionString]': version,
    })
    if len(records) != 1:
        raise RuntimeError(f'Expected one {platform} version {version}, found {len(records)}')
    record = records[0]
    attrs = record['attributes']
    if attrs['platform'] != platform or attrs['versionString'] != version:
        raise RuntimeError('Unexpected App Store version')
    build = api.request('GET', f"/appStoreVersions/{record['id']}/build")['data']
    number = build['attributes']['version'] if build else '-'
    print('VERSION', platform, version, attrs['appStoreState'], number, attrs['releaseType'], flush=True)
    for loc in api.list(f"/appStoreVersions/{record['id']}/appStoreVersionLocalizations"):
        info = loc['attributes']
        print('SEARCH', platform, info['locale'], info['keywords'], flush=True)
        print('DESCRIPTION', platform, info['description'], flush=True)
    return record


def release(api, record):
    platform = record['attributes']['platform']
    version_id = record['id']
    api.request('POST', '/appStoreVersionReleaseRequests', {'data': {
        'type': 'appStoreVersionReleaseRequests',
        'relationships': {'appStoreVersion': {'data': {
            'type': 'appStoreVersions', 'id': version_id,
        }}},
    }})
    for _ in range(30):
        current = api.request('GET', f'/appStoreVersions/{version_id}')['data']
        state = current['attributes']['appStoreState']
        if state in RELEASED:
            print('Release requested', platform, state, flush=True)
            return
        if state != PENDING:
            raise RuntimeError(f'Unexpected state after release for {platform}: {state}')
        time.sleep(5)
    raise TimeoutError(f'Check {platform} status before retrying the release')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--version', required=True)
    parser.add_argument('--platform', choices=['all', *PLATFORMS], default='all')
    parser.add_argument('--confirm-release', action='store_true')
    args = parser.parse_args()
    api = API()
    for info in api.list(f'/apps/{APP_ID}/appInfos'):
        for loc in api.list(f"/appInfos/{info['id']}/appInfoLocalizations"):
            fields = loc['attributes']
            print('TITLE', fields['locale'], fields['name'], fields['subtitle'], flush=True)
    platforms = PLATFORMS.values() if args.platform == 'all' else [PLATFORMS[args.platform]]
    records = [check_version(api, platform, args.version) for platform in platforms]
    if args.confirm_release:
        for record in records:
            if record['attributes']['appStoreState'] == PENDING:
                release(api, record)


if __name__ == '__main__':
    main()
