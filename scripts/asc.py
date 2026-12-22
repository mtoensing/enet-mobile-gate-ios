#!/usr/bin/env python3
"""Small App Store Connect client. Keys are read from the environment, never printed."""
import argparse
import base64
import hashlib
import json
import os
import subprocess
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

BUNDLE = 'de.toensing.enetmobilegate'
PROFILE = 'eNet Remote CI App Store'


def b64(data):
    return base64.urlsafe_b64encode(data).decode().rstrip('=')


def raw_signature(der):
    # OpenSSL signs ES256 as DER; JWT uses two fixed-width integers.
    offset = 2
    if der[1] & 0x80:
        offset = 2 + (der[1] & 0x7f)
    values = []
    for _ in range(2):
        if der[offset] != 2:
            raise ValueError('Invalid ECDSA signature')
        size = der[offset + 1]
        values.append(der[offset + 2:offset + 2 + size].lstrip(b'\0').rjust(32, b'\0'))
        offset += size + 2
    return b''.join(values)


class API:
    def __init__(self):
        self.key_id = os.environ['ASC_KEY_ID']
        self.issuer = os.environ['ASC_ISSUER_ID']
        self.key_path = os.environ['ASC_KEY_PATH']
        self.token = ''
        self.expiry = 0

    def request(self, method, path, body=None, query=None):
        if time.time() >= self.expiry:
            now = int(time.time())
            header = b64(json.dumps({'alg': 'ES256', 'kid': self.key_id, 'typ': 'JWT'}).encode())
            payload = b64(json.dumps({'iss': self.issuer, 'iat': now, 'exp': now + 1100, 'aud': 'appstoreconnect-v1'}).encode())
            content = (header + '.' + payload).encode()
            signature = subprocess.run(['openssl', 'dgst', '-sha256', '-sign', self.key_path], input=content, capture_output=True, check=True).stdout
            self.token = content.decode() + '.' + b64(raw_signature(signature))
            self.expiry = now + 1000
        url = 'https://api.appstoreconnect.apple.com/v1' + path
        if query:
            url += '?' + urllib.parse.urlencode(query)
        request = urllib.request.Request(url, data=json.dumps(body).encode() if body else None, method=method, headers={'Authorization': 'Bearer ' + self.token, 'Content-Type': 'application/json'})
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                data = response.read()
        except urllib.error.HTTPError as error:
            raise RuntimeError(f'Apple API {method} {path}: HTTP {error.code}: {error.read().decode()}') from None
        return json.loads(data) if data else None

    def list(self, path, **query):
        return self.request('GET', path, query=query).get('data', [])


def prepare(api, certificate, output, macos=False):
    profile_name = 'eNet Remote macOS CI App Store' if macos else PROFILE
    profile_type = 'MAC_APP_STORE' if macos else 'IOS_APP_STORE'

    bundles = api.list('/bundleIds', **{'filter[identifier]': BUNDLE})
    if bundles:
        bundle = bundles[0]
    else:
        bundle = api.request('POST', '/bundleIds', {'data': {'type': 'bundleIds', 'attributes': {'identifier': BUNDLE, 'name': 'eNet Remote', 'platform': 'IOS'}}})['data']
    cert_digest = hashlib.sha256(Path(certificate).read_bytes()).digest()
    certs = api.list('/certificates', limit='200')
    certificate = next((c for c in certs if hashlib.sha256(base64.b64decode(c['attributes'].get('certificateContent', ''))).digest() == cert_digest), None)
    if not certificate:
        raise RuntimeError('The installed distribution certificate is not available in this Apple account.')
    profiles = api.list('/profiles', **{'filter[name]': profile_name, 'include': 'bundleId,certificates', 'limit': '100'})
    profile = next((p for p in profiles if p['attributes']['profileState'] == 'ACTIVE' and p['relationships']['bundleId']['data']['id'] == bundle['id'] and any(c['id'] == certificate['id'] for c in p['relationships']['certificates']['data'])), None)
    if not profile:
        # Do not revoke old profiles or modify profiles belonging to another app.
        profile = api.request('POST', '/profiles', {'data': {'type': 'profiles', 'attributes': {'name': profile_name, 'profileType': profile_type}, 'relationships': {'bundleId': {'data': {'type': 'bundleIds', 'id': bundle['id']}}, 'certificates': {'data': [{'type': 'certificates', 'id': certificate['id']}]}}}})['data']
    target = Path(output)
    target.write_bytes(base64.b64decode(profile['attributes']['profileContent']))
    target.chmod(0o600)
    apps = api.list('/apps', **{'filter[bundleId]': BUNDLE})
    if not apps:
        raise RuntimeError('Bundle ID and profile are ready. Create the eNet Remote app record in App Store Connect before uploading.')
    print('App record:', apps[0]['id'])


def ensure_mac_platform(api, version):
    apps = api.list('/apps', **{'filter[bundleId]': BUNDLE})
    if not apps:
        raise RuntimeError('No App Store Connect app record found.')
    app_id = apps[0]['id']
    versions = api.list(f'/apps/{app_id}/appStoreVersions', **{'filter[platform]': 'MAC_OS', 'limit': '1'})
    if not versions:
        api.request('POST', '/appStoreVersions', {'data': {
            'type': 'appStoreVersions',
            'attributes': {'platform': 'MAC_OS', 'versionString': version, 'releaseType': 'MANUAL'},
            'relationships': {'app': {'data': {'type': 'apps', 'id': app_id}}},
        }})
    print(app_id)


def clear_unused_installer(api):
    certificates = api.list('/certificates', **{'filter[certificateType]': 'MAC_INSTALLER_DISTRIBUTION'})
    if not certificates:
        return
    matches = []
    for certificate in certificates:
        der = base64.b64decode(certificate['attributes']['certificateContent'])
        serial = subprocess.run(
            ['openssl', 'x509', '-inform', 'DER', '-noout', '-serial'],
            input=der, capture_output=True, check=True,
        ).stdout.decode().strip()
        if serial == 'serial=55821B2B98448C7A7A91DC31D1824D5C':
            matches.append(certificate)
    if len(matches) != 1:
        raise RuntimeError('Could not uniquely identify the unused installer certificate from run 51098364075.')
    api.request('DELETE', f"/certificates/{matches[0]['id']}")


def issue_installer(api, directory):
    public_key = subprocess.check_output(['openssl', 'pkey', '-in', str(directory / 'installer.key'), '-pubout'])
    for certificate in api.list('/certificates', **{'filter[certificateType]': 'MAC_INSTALLER_DISTRIBUTION'}):
        der = base64.b64decode(certificate['attributes']['certificateContent'])
        result = subprocess.run(
            ['openssl', 'x509', '-inform', 'DER', '-noout', '-pubkey', '-checkend', '0'],
            input=der, capture_output=True,
        )
        if result.returncode == 0 and result.stdout.startswith(public_key):
            (directory / 'installer.cer').write_bytes(der)
            return
    certificate = api.request('POST', '/certificates', {'data': {
        'type': 'certificates',
        'attributes': {'certificateType': 'MAC_INSTALLER_DISTRIBUTION',
                       'csrContent': (directory / 'installer.csr').read_text()},
    }})['data']
    (directory / 'installer.cer').write_bytes(base64.b64decode(certificate['attributes']['certificateContent']))



def wait_for_build(api, version, build, platform="IOS"):
    apps = api.list('/apps', **{'filter[bundleId]': BUNDLE})
    if not apps:
        raise RuntimeError('No App Store Connect app record found.')
    app = apps[0]
    for _ in range(60):
        builds = api.list('/builds', **{'filter[app]': app['id'], 'filter[version]': build, 'include': 'preReleaseVersion'})
        for item in builds:
            state = item['attributes']['processingState']
            if state in {'VALID', 'INVALID', 'FAILED'}:
                detail = api.request('GET', f"/builds/{item['id']}/preReleaseVersion")['data']['attributes']
                if detail['version'] != version or detail['platform'] != platform:
                    continue
                if state != 'VALID':
                    raise RuntimeError(f'Apple rejected build processing: {state}')
                print(f'TestFlight build {version} ({build}) processed successfully: {item["id"]}')
                return
        print('Waiting for Apple build processing...', flush=True)
        time.sleep(20)
    raise RuntimeError('Upload completed but Apple processing has not finished within 20 minutes.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest='command', required=True)
    p = sub.add_parser('prepare'); p.add_argument('--certificate', required=True); p.add_argument('--output', required=True)
    p.add_argument('--macos', action='store_true')
    sub.add_parser('clear-unused-installer')
    p = sub.add_parser('issue-installer')
    p.add_argument('directory', type=Path)
    p = sub.add_parser('ensure-macos')
    p.add_argument('--version', required=True)
    p = sub.add_parser('wait'); p.add_argument('--version', required=True); p.add_argument('--build', required=True)
    p.add_argument('--platform', choices=['IOS', 'MAC_OS'], default='IOS')
    args = parser.parse_args()
    api = API()
    if args.command == 'prepare':
        prepare(api, args.certificate, args.output, args.macos)
    elif args.command == 'ensure-macos':
        ensure_mac_platform(api, args.version)
    elif args.command == 'clear-unused-installer':
        clear_unused_installer(api)
    elif args.command == 'issue-installer':
        issue_installer(api, args.directory)
    elif args.command == 'wait':
        wait_for_build(api, args.version, args.build, args.platform)
