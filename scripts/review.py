from asc import API

api = API()
app = '/apps/6841670770'
for version in api.list(app + '/appStoreVersions'):
    attrs = version['attributes']
    path = '/appStoreVersions/' + version['id']
    build = api.request('GET', path + '/build')['data']
    print('VERSION', attrs['platform'], attrs['versionString'], attrs['appStoreState'], build['attributes']['version'] if build else '-', attrs['releaseType'])
    if attrs['versionString'] != '1.1.0' or attrs['appStoreState'] != 'PENDING_DEVELOPER_RELEASE':
        continue
    expected = {'MAC_OS': '125', 'IOS': '109'}
    if build['attributes']['version'] != expected[attrs['platform']]:
        raise RuntimeError('Unexpected build')
    api.request('POST', '/appStoreVersionReleaseRequests', {'data': {
        'type': 'appStoreVersionReleaseRequests',
        'relationships': {'appStoreVersion': {'data': {
            'type': 'appStoreVersions', 'id': version['id']
        }}}
    }})
    print('Release requested', attrs['platform'], api.request('GET', path)['data']['attributes']['appStoreState'])
for item in api.list(app + '/inAppPurchasesV2'):
    print('IAP', item['attributes']['productId'], item['attributes']['state'])
for submission in api.list(app + '/reviewSubmissions', limit='10'):
    print('REVIEW', submission['id'], submission['attributes']['platform'], submission['attributes']['state'])
