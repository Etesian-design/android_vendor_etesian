#!/bin/bash
# A widget method that notifications and app widgets may call (@RemotableViewMethod) must keep that annotation where our
# patch overrides it: Java does not pass it on, and Android then refuses the whole notification. Button.setTextColor
# without it crashed the Phone app at every incoming call (v0.11.1 to v0.13.0).
cd "$(dirname "$0")/../.." || exit 1
python3 - <<'P'
import re, sys, glob
src = '../../frameworks/base/core/java/'
known = set()
for f in ('android/view/View', 'android/view/ViewGroup', 'android/widget/TextView', 'android/widget/ImageView', 'android/widget/ProgressBar', 'android/widget/CompoundButton', 'android/widget/LinearLayout', 'android/widget/FrameLayout'):
    known |= set(re.findall(r'RemotableViewMethod[^;{]*?public \S+ (\w+)\(', open(src + f + '.java').read()))
assert 'setTextColor' in known and 'setVisibility' in known
bad = []
for p in glob.glob('patches/frameworks_base/*.patch'):
    for part in open(p, errors='replace').read().split('\ndiff --git ')[1:]:
        name = part.split()[0]
        if not name.startswith('a/core/java/') or not name.endswith('.java'): continue
        new = '\n'.join(l[1:] for l in part.split('\n') if l[:1] in '+ ' and not l.startswith('+++'))
        for m in re.finditer(r'((?:^ +@[^\n]*\n)+) +public \S+ (\w+)\(', new, re.M):
            if '@Override' in m[1] and m[2] in known and 'RemotableViewMethod' not in m[1]: bad.append(name[2:] + ': ' + m[2])
print('\n'.join(['FAIL without @RemotableViewMethod: ' + b for b in bad]) or 'PASS'); sys.exit(bool(bad))
P
