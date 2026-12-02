#!/usr/bin/env python3
"""Reject archives built with an SDK older than Apple's announced requirement."""
import plistlib
import re
import sys
from pathlib import Path


def validate(info):
    sdk = info.get('DTSDKName', '')
    match = re.fullmatch(r'iphoneos(\d+)(?:\.\d+)*', sdk)
    if not match or int(match[1]) < 27 or int(info.get('DTXcode', '0')) < 2700:
        raise ValueError(f'Archive requires iOS 27+ SDK and Xcode 27+ (ITMS-90725); found SDK {sdk!r}.')
    return sdk


if __name__ == '__main__':
    archive = Path(sys.argv[1])
    info = plistlib.loads((archive / 'Products/Applications/eNet Remote.app/Info.plist').read_bytes())
    print('Verified archived SDK:', validate(info))
