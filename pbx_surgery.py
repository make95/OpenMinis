#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Add LegacyIOSCompat.swift to Minis/MinisShare/MinisFileProvider/AgentWidgetExtension.
Handles variable-length UUIDs (this project uses short custom IDs like E51000040)."""
import re, sys

PBX = 'src/ios/Minis.xcodeproj/project.pbxproj'
txt = open(PBX).read()
orig_len = len(txt)

FR   = 'AA15C0M00000000000000001'
BFS  = {
    'Minis':               'AA15C0M000000000000000A1',
    'MinisShare':          'AA15C0M000000000000000A2',
    'MinisFileProvider':   'AA15C0M000000000000000A3',
    'AgentWidgetExtension':'AA15C0M000000000000000A4',
}
UID = r'[A-Z0-9]+'   # variable-length object id

for u in [FR] + list(BFS.values()):
    if u in txt:
        print('UUID collision:', u); sys.exit(1)

def block_at(text, uuid):
    m = re.search(r'(?:^|\n)\s*' + re.escape(uuid) + r' /\*.*?\*/ = \{', text)
    if not m: return None
    i = text.index('{', m.start())
    depth = 0
    while i < len(text):
        c = text[i]
        if c == '{': depth += 1
        elif c == '}':
            depth -= 1
            if depth == 0: return (m.start(), i+1, text[m.start():i+1])
        i += 1
    return None

# 1. PBXFileReference
fr = f'\t\t{FR} /* LegacyIOSCompat.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = LegacyIOSCompat.swift; sourceTree = "<group>"; }};\n'
a = '/* End PBXFileReference section */'; assert a in txt
txt = txt.replace(a, fr + a, 1)

# 2. PBXBuildFile per target
bf = ''.join(f'\t\t{u} /* LegacyIOSCompat.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {FR} /* LegacyIOSCompat.swift */; }};\n' for u in BFS.values())
a = '/* End PBXBuildFile section */'; assert a in txt
txt = txt.replace(a, bf + a, 1)

# 3. wire into each target's Sources phase
def sources_phase_of(text, tname):
    for m in re.finditer(r'(?:^|\n)\s*(' + UID + r') /\* ' + re.escape(tname) + r' \*/ = \{', text):
        tup = m.group(1)
        blk = block_at(text, tup)
        if not blk or 'isa = PBXNativeTarget' not in blk[2]: continue
        bpm = re.search(r'buildPhases = \((.*?)\);', blk[2], re.S)
        if not bpm: continue
        for pu in re.findall(UID, bpm.group(1)):
            pb = block_at(text, pu)
            if pb and 'isa = PBXSourcesBuildPhase' in pb[2]:
                return pu
    return None

for t, bu in BFS.items():
    sp = sources_phase_of(txt, t)
    if not sp:
        print('!! no Sources phase for', t); sys.exit(1)
    spb = block_at(txt, sp)
    fm = re.search(r'files = \(\n', spb[2])
    assert fm, 'no files list: '+t
    at = spb[0] + fm.end()
    txt = txt[:at] + f'\t\t\t\t{bu} /* LegacyIOSCompat.swift in Sources */,\n' + txt[at:]
    print('ok:', t, '->', sp)

# 4. navigator: put FR into the Shared group
gm = re.search(r'(?:^|\n)\s*(' + UID + r') /\* Shared \*/ = \{\s*isa = PBXGroup;.*?children = \(\n', txt, re.S)
if gm:
    at = gm.start() + gm.end()
    txt = txt[:at] + f'\t\t\t\t{FR} /* LegacyIOSCompat.swift */,\n' + txt[at:]
    print('ok: Shared group navigator entry')
else:
    print('note: Shared group not found; skipped navigator entry (build unaffected)')

open(PBX, 'w').write(txt)
print('written, +%d bytes' % (len(txt)-orig_len))