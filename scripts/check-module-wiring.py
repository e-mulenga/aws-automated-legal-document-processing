#!/usr/bin/env python3
"""Static check: root module calls pass every required variable and no unknown ones.
Used because `tofu validate` needs provider downloads; CI runs the real validate."""
import re, sys, pathlib
root = pathlib.Path(__file__).resolve().parent.parent
def blocks(text, kw):
    out = {}
    for m in re.finditer(r'^%s\s+"([^"]+)"\s*\{' % kw, text, re.M):
        i = m.end(); d = 1
        while d:
            c = text[i]; d += (c == '{') - (c == '}'); i += 1
        out[m.group(1)] = text[m.end():i-1]
    return out
def top_keys(body):
    keys, d = set(), 0
    for line in body.splitlines():
        s = line.strip()
        if d == 0:
            m = re.match(r'([a-z_0-9]+)\s*=', s)
            if m: keys.add(m.group(1))
        d += line.count('{') + line.count('[') + line.count('(') - line.count('}') - line.count(']') - line.count(')')
    return keys
main = (root / 'main.tf').read_text()
bad = 0
for name, body in blocks(main, 'module').items():
    src = re.search(r'source\s*=\s*"\./modules/([^"]+)"', body).group(1)
    vt = (root / 'modules' / src / 'variables.tf').read_text()
    vars_ = blocks(vt, 'variable')
    required = {v for v, b in vars_.items() if 'default' not in b}
    given = top_keys(body) - {'source', 'providers', 'depends_on', 'count', 'for_each'}
    miss, unk = required - given, given - set(vars_)
    if miss or unk:
        bad += 1
        print(f'{name} ({src}): missing={sorted(miss)} unknown={sorted(unk)}')
print('wiring OK' if not bad else f'{bad} module(s) with problems')
sys.exit(bad)
