#!/usr/bin/env python3
"""Migrate files of the editor GUI into a target package (GP1.1 helper).

Usage:
  migrate-package.py TARGET_PACKAGE PACKAGE_FILE [--bridge BRIDGE] FILE.lisp...

Reads each FILE (relative to code/gui/clim-esa/) with the target package, moves
it (in-package), exports its definitions, imports what the audit tool says and
qualifies inbound call sites in other files.

Files that load BEFORE the package definition file are handled with the runtime
BRIDGE function (default %chat-call) instead of a package-qualified symbol.
"""
import re, sys, json, subprocess, pathlib

ROOT = pathlib.Path('/home/crf/.quicklisp/local-projects/eikonal')
GUI = ROOT / 'code/gui/clim-esa'
ASD = GUI / 'eikonal.editor.asd'
AUDIT = ROOT / 'dev/tools/surface-import-audit.lisp'

DEF_PATTERNS = [
    r'^\((?:defun|defgeneric|defmacro|defclass|defvar|defparameter|defstruct|defconstant)'
    r'\s+\(?([a-z%*+][a-z0-9%*+<>=/-]*)',
]

def _drop_declaims(text):
    while True:
        i = text.find('(declaim (ftype')
        if i < 0:
            return text
        depth = 0
        for j in range(i, len(text)):
            if text[j] == '(':
                depth += 1
            elif text[j] == ')':
                depth -= 1
                if depth == 0:
                    text = text[:i] + text[j + 1:]
                    break
        else:
            return text

def defs_of(text):
    names = set()
    for pat in DEF_PATTERNS:
        for m in re.findall(pat, text, re.M):
            if m and m != 'setf':
                names.add(m)
    # command macros
    for m in re.findall(r'^\(define-(?:user|internal)-command\s+\(?([a-z][a-z0-9-]*)', text, re.M):
        names.add(m)
    return names

def audit(rel, package):
    out = subprocess.run(['sbcl', '--non-interactive', '--disable-debugger',
                          '--load', str(AUDIT), '--', rel, package],
                         capture_output=True, text=True, cwd=ROOT).stdout
    cands = set()
    for m in re.finditer(r'\(EIKONAL\.[A-Z.]+(?:\.[A-Z]+)*\n(.*?)\n\)', out, re.S):
        cands |= {s.lower() for s in re.findall(r'#:([A-Z0-9%*+<>=/-]+)', m.group(1))}
    return cands

def main():
    target = sys.argv[1]
    package_file = sys.argv[2]
    rest = sys.argv[3:]
    bridge = '%chat-call'
    if rest and rest[0] == '--bridge':
        bridge = rest[1]
        rest = rest[2:]
    files = rest
    order = [m for m in re.findall(r'\(:file "([^"]+)"\)', ASD.read_text())]
    pkg_index = order.index(pathlib.Path(package_file).stem)

    all_defs, imports = [], set()
    for rel in files:
        path = GUI / rel
        text = path.read_text()
        defs = defs_of(text)
        need = [c for c in sorted(audit(rel, target)) if c not in defs]
        imports |= set(need)
        all_defs += sorted(defs)
        for other in GUI.rglob('*.lisp'):
            if other == path:
                continue
            head = other.read_text(errors='replace')[:500]
            if f'(in-package #:{target})' in head:
                continue
            try:
                other_rel = str(other.relative_to(GUI))[:-5]
                early = other_rel in order and order.index(other_rel) < pkg_index
            except ValueError:
                early = False
            source = other.read_text(errors='replace')
            changed = source
            for name in defs:
                if early:
                    pat = re.compile(r'\(' + re.escape(name) + r'(?=[\s)])')
                    repl = f'({bridge} "{name.upper()}"'
                else:
                    pat = re.compile(r'(?<![:\w*%+-])' + re.escape(name) + r'(?![\w*%+-])')
                    repl = f'{target}:{name}'
                changed = pat.sub(repl, changed)
            if early and changed != source:
                changed = _drop_declaims(changed)
            if changed != source:
                other.write_text(changed)
        text = re.sub(r'\(cl:in-package #[^)]+\)', f'(cl:in-package #:{target})', text, count=1)
        path.write_text(text)
        print(rel, 'defs', len(defs), 'imports', len(need))

    base_pkg = GUI / 'base/packages.lisp'
    bs = base_pkg.read_text()
    st = bs.index('(:export')
    depth = 0
    for i in range(st, len(bs)):
        if bs[i] == '(':
            depth += 1
        elif bs[i] == ')':
            depth -= 1
            if depth == 0:
                en = i + 1
                break
    inner = bs[st:en].rstrip()
    extra = [n for n in sorted(imports) if ('#:' + n + '\n') not in bs and ('#:' + n + ')') not in bs]
    inner = inner[:-1].rstrip() + '\n' + '\n'.join('   #:' + n for n in extra) + ')'
    base_pkg.write_text(bs[:st] + inner + bs[en:])

    pkg_path = GUI / (pathlib.Path(package_file).stem + '.lisp')
    s = pkg_path.read_text()
    missing = [n for n in sorted(imports) if ('#:' + n + '\n') not in s and ('#:' + n + ')') not in s]
    if missing:
        s = s.replace('  (:export', '  (:import-from #:eikonal.editor.base\n'
                      + '\n'.join('                #:' + n for n in missing) + ')\n  (:export', 1)
    body = s.rstrip()
    assert body.endswith(')')
    body = body[:-1].rstrip()
    assert body.endswith(')')
    body = body[:-1].rstrip() + '\n' + '\n'.join('   #:' + d for d in all_defs) + ')\n)\n'
    pkg_path.write_text(body)
    print('exports', len(all_defs), 'imports', len(missing), 'base exports', len(extra))

if __name__ == '__main__':
    main()
