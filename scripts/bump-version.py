#!/usr/bin/env python3
"""Update release metadata; invoked by the Release new version workflow."""
import argparse
import re
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument('part', choices=['patch', 'minor', 'major'])
args = parser.parse_args()
version_file = Path('VERSION')
parts = [int(x) for x in version_file.read_text().strip().split('.')]
index = ['major', 'minor', 'patch'].index(args.part)
parts[index] += 1
for n in range(index + 1, 3):
    parts[n] = 0
version = '.'.join(map(str, parts))
project = Path('eNetRemote.xcodeproj/project.pbxproj')
text = project.read_text()
build = max(int(n) for n in re.findall(r'CURRENT_PROJECT_VERSION = "(\d+)";', text)) + 1
text = re.sub(r'MARKETING_VERSION = "[^"]+";', f'MARKETING_VERSION = "{version}";', text)
text = re.sub(r'CURRENT_PROJECT_VERSION = "\d+";', f'CURRENT_PROJECT_VERSION = "{build}";', text)
project.write_text(text)
version_file.write_text(version + '\n')
print(version)
