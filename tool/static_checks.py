#!/usr/bin/env python3
"""Static consistency checks for the app + Bridge repo (no PHP/Flutter needed).

These are NOT compile checks and do not replace `flutter analyze` / `php -l` / unit tests.
They catch the class of mistakes found in stage 1: dead duplicate code, imports/members that
do not exist, and app <-> server contract drift (error codes, permission names, versions).

Usage: python3 tool/static_checks.py [repo_root]      (exit code 1 on any failure)
"""
import os
import re
import sys

ROOT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), '..'))
APP = os.path.join(ROOT, 'app')
LIB = os.path.join(APP, 'lib')
PLUGIN = os.path.join(ROOT, 'bridge-plugin', 'vip-homee-bridge')
INC = os.path.join(PLUGIN, 'includes')

# Utilities that are intentionally not wired in yet (documented in docs/STAGE0_REPORT.md).
ALLOWED_DART_ORPHANS = {'lib/core/utils/site_url.dart', 'lib/core/utils/bale_link.dart', 'lib/core/utils/persian_digits.dart'}

failures = []


def read(p):
    with open(p, encoding='utf-8') as f:
        return f.read()


def walk(base, ext):
    out = []
    for d, _, fs in os.walk(base):
        for f in fs:
            if f.endswith(ext):
                out.append(os.path.join(d, f))
    return sorted(out)


def rel(p):
    return os.path.relpath(p, APP).replace(os.sep, '/')


def report(name, problems):
    if problems:
        print('FAIL  ' + name)
        for p in problems:
            print('        - ' + p)
        failures.append(name)
    else:
        print('PASS  ' + name)


def strip_dart_comments(s):
    s = re.sub(r'/\*.*?\*/', '', s, flags=re.S)
    return re.sub(r'(?m)(?<!:)//.*$', '', s)


# ---------------------------------------------------------------- Dart
dart_files = walk(LIB, '.dart') if os.path.isdir(LIB) else []
test_files = walk(os.path.join(APP, 'test'), '.dart')


def dart_imports(path):
    out = []
    for m in re.finditer(r"import\s+'([^']+)'", read(path)):
        t = m.group(1)
        if t.startswith('package:vip_homee_manager/'):
            out.append(os.path.join(LIB, t.split('/', 1)[1]))
        elif not t.startswith('package:') and not t.startswith('dart:'):
            out.append(os.path.normpath(os.path.join(os.path.dirname(path), t)))
    return out


problems = []
for f in dart_files + test_files:
    for t in dart_imports(f):
        if not os.path.exists(t):
            problems.append('%s imports missing file %s' % (rel(f), rel(t)))
report('Dart: every import resolves to an existing file', problems)

seen, stack = set(), [os.path.join(LIB, 'main.dart')]
while stack:
    f = stack.pop()
    if f in seen or not os.path.exists(f):
        continue
    seen.add(f)
    stack += dart_imports(f)
problems = [rel(f) for f in dart_files if f not in seen and rel(f) not in ALLOWED_DART_ORPHANS]
report('Dart: no unreachable (dead) files in lib/ (except documented utilities)', problems)

types = {}
for f in dart_files:
    for m in re.finditer(r'(?m)^(?:abstract\s+|sealed\s+|final\s+|base\s+)*(?:class|enum|mixin|typedef)\s+(\w+)', read(f)):
        if not m.group(1).startswith('_'):
            types.setdefault(m.group(1), []).append(rel(f))
report('Dart: no duplicate top-level type names',
       ['%s defined in %s' % (n, ', '.join(fs)) for n, fs in types.items() if len(fs) > 1])


# Flutter 3.50 deprecated the in-SDK Material/Cupertino libraries and their flutter_localizations delegates.
problems = []
for f in dart_files + test_files:
    for m in re.finditer(r"import\s+'(package:flutter/(?:material|cupertino)\.dart|package:flutter_localizations/[^']*)'", read(f)):
        problems.append('%s imports deprecated %s (use material_ui / cupertino_ui)' % (rel(f), m.group(1)))
report('Dart: no deprecated flutter/material.dart, flutter/cupertino.dart or flutter_localizations imports', problems)

pub = read(os.path.join(APP, 'pubspec.yaml'))
declared = set(re.findall(r'(?m)^  ([a-z_0-9]+):', pub))
problems = []
for f in dart_files + test_files:
    for m in re.finditer(r"import\s+'package:([a-z_0-9]+)/", read(f)):
        pkg = m.group(1)
        if pkg not in declared and pkg != 'vip_homee_manager':
            problems.append('%s imports package:%s which is not declared in pubspec.yaml' % (rel(f), pkg))
report('Dart: every imported package is declared in pubspec.yaml', sorted(set(problems)))

# Static members referenced on constant-holder classes must exist.
problems = []
all_src = {f: strip_dart_comments(read(f)) for f in dart_files + test_files}
for cls, defining in (('AppConfig', 'core/config/app_config.dart'), ('AppColors', 'core/theme/app_colors.dart'),
                      ('AppTheme', 'core/theme/app_theme.dart')):
    path = os.path.join(LIB, defining)
    if not os.path.exists(path):
        problems.append('%s file missing: %s' % (cls, defining))
        continue
    body = strip_dart_comments(read(path))
    members = set(re.findall(r'static\s+[^;=(){]*?\b(\w+)\s*(?:=|;|\(|=>|\{)', body))
    for f, src in all_src.items():
        for m in re.finditer(r'\b%s\.(\w+)' % cls, src):
            if m.group(1) not in members:
                problems.append('%s uses %s.%s which is not defined' % (rel(f), cls, m.group(1)))
report('Dart: AppConfig/AppColors/AppTheme members used all exist', sorted(set(problems)))

# ---------------------------------------------------------------- PHP
php_files = walk(INC, '.php') + [os.path.join(PLUGIN, 'vip-homee-bridge.php')]


def php_class_file(fqcn):
    p = fqcn.replace('VipHomee\\Bridge\\', '', 1).replace('\\', '/')
    return os.path.join(INC, p + '.php')


problems = []
for f in php_files:
    for m in re.finditer(r'(?m)^use\s+(VipHomee\\Bridge\\[\w\\]+);', read(f)):
        if not os.path.exists(php_class_file(m.group(1))):
            problems.append('%s uses missing class %s' % (os.path.relpath(f, PLUGIN), m.group(1)))
report('PHP: every `use VipHomee\\Bridge\\...` resolves to a file', problems)


def class_defs(path):
    s = read(path)
    funcs = set(re.findall(r'function\s+(\w+)\s*\(', s))
    consts = set(re.findall(r'\bconst\s+(\w+)\s*=', s))
    props = set(re.findall(r'\bstatic\s+(?:[\w?\\|]+\s+)?\$(\w+)', s))
    return funcs, consts, props


problems = []
for f in php_files:
    src = read(f)
    ns_m = re.search(r'(?m)^namespace\s+([\w\\]+);', src)
    ns = ns_m.group(1) if ns_m else ''
    aliases = {}
    for m in re.finditer(r'(?m)^use\s+(VipHomee\\Bridge\\[\w\\]+);', src):
        aliases[m.group(1).split('\\')[-1]] = m.group(1)
    for short in set(re.findall(r'\b([A-Z]\w+)::\w+', src)):
        if short in aliases:
            fq = aliases[short]
        elif ns and os.path.exists(php_class_file(ns + '\\' + short)):
            fq = ns + '\\' + short
        else:
            continue
        cf = php_class_file(fq)
        if not os.path.exists(cf):
            continue
        funcs, consts, props = class_defs(cf)
        for m in re.finditer(r'\b%s::(\w+)(\s*\()?' % short, src):
            name, call = m.group(1), m.group(2)
            if name == 'class':
                continue
            if call and name not in funcs:
                problems.append('%s calls %s::%s() which is not defined' % (os.path.relpath(f, PLUGIN), short, name))
            elif not call and name not in consts and name not in props and name not in funcs:
                problems.append('%s uses %s::%s which is not defined' % (os.path.relpath(f, PLUGIN), short, name))
report('PHP: every Class::member used on a Bridge class exists', sorted(set(problems)))

problems = []
php_text = {f: read(f) for f in php_files}
for f in walk(INC, '.php'):
    short = os.path.basename(f)[:-4]
    used = any(re.search(r'\b%s\b' % short, t) for g, t in php_text.items() if g != f)
    if not used:
        problems.append('%s is never referenced (dead class)' % os.path.relpath(f, PLUGIN))
report('PHP: no unreferenced (dead) classes in includes/', problems)

# ---------------------------------------------------------------- app <-> Bridge contract
php_all = '\n'.join(php_text.values())
server_codes = set(re.findall(r"WP_Error\(\s*'(vipb_\w+)'", php_all))
dart_all = '\n'.join(strip_dart_comments(read(f)) for f in dart_files)
# only codes the app compares an error against (storage keys like 'vipb_device_id' are not codes)
dart_codes = set(re.findall(r"(?:case\s+|==\s*|code:\s*)'(vipb_\w+)'", dart_all))
report('Contract: every vipb_* error code the app knows is emitted by the Bridge',
       ['app expects code %s but the Bridge never returns it' % c for c in sorted(dart_codes - server_codes)])

rm = os.path.join(INC, 'Permissions', 'RoleMapper.php')
perm_src = read(rm) if os.path.exists(rm) else ''
m = re.search(r'function all_permissions\(\)[^{]*\{(.*?)\}', perm_src, re.S)
server_perms = set(re.findall(r"'([a-z_]+\.[a-z_]+)'", m.group(1))) if m else set()
dart_perms = set(re.findall(r"\bcan\(\s*'([a-z_]+\.[a-z_]+)'\s*\)", dart_all))
report('Contract: every permission name used in the app exists in RoleMapper',
       ['app checks permission %s which the Bridge does not define' % p for p in sorted(dart_perms - server_perms)])


# --- routes: registered in PHP <-> documented <-> used by the app
routes_src = read(os.path.join(INC, 'Rest', 'Routes.php'))
php_routes = {}
for m in re.finditer(r"self::add\('([^']+)',\s*'([A-Z, ]+)'", routes_src):
    path = re.sub(r'\(\?P<(\w+)>[^)]*\)', r'{\1}', m.group(1))
    php_routes[path] = m.group(2)
api_md = read(os.path.join(ROOT, 'docs', 'API.md')) if os.path.exists(os.path.join(ROOT, 'docs', 'API.md')) else ''
report('Docs: every route registered in Routes.php is documented in docs/API.md',
       ['%s %s is not documented' % (php_routes[r], r) for r in sorted(php_routes) if ('`%s`' % r) not in api_md])
# API paths are taken ONLY from the first literal argument of a call in a data-layer file
# (_dio.post('/auth/login'), _api.getJson('/orders/$id'), _cached('/orders', ...)).
# A bare "starts with /" scan is wrong: it also matches regex sources ('/+$'), the root marker ('/')
# and path-segment helpers ('/$id'). Requiring "( 'literal'" with a letter right after the slash
# excludes all of those, and calls that take a path but are not HTTP are skipped by name.
# Limitation (by design): a path built in a variable cannot be seen by a static scan.
_NOT_HTTP_CALLS = {'startsWith', 'endsWith', 'contains', 'replaceAll', 'replaceFirst', 'split', 'join',
                   'indexOf', 'lastIndexOf', 'trim', 'RegExp', 'Uri', 'parse', 'tryParse', 'print', 'debugPrint'}
_PATH_CALL = re.compile(r"\b(\w+)\s*(?:<[^<>()]*>)?\s*\(\s*(['\"])(/[A-Za-z][A-Za-z0-9_\-/${}]*)\2")
used = set()
for f in dart_files:
    if '/data/' not in f.replace(os.sep, '/'):
        continue  # API paths live only in data-layer files (repositories / api classes)
    for m in _PATH_CALL.finditer(strip_dart_comments(read(f))):
        if m.group(1) in _NOT_HTTP_CALLS:
            continue
        used.add(re.sub(r'\$\{[^}]*\}|\$\w+', '{id}', m.group(3)))
report('Contract: every API path the app calls is a route the Bridge registers',
       ['app calls %s but the Bridge has no such route' % u for u in sorted(used) if u not in php_routes]
       + ([] if used else ['no API path found in any data-layer file: this check would be blind']))
print('        paths found in the data layer: ' + ', '.join(sorted(used)))

# --- JSON keys: every key the Dart models read must be emitted by the PHP payload builders
php_payload_files = [os.path.join(INC, 'Woo', n) for n in ('OrderPresenter.php', 'DashboardData.php', 'Aggregate.php')] + \
                    [os.path.join(INC, 'Rest', n) for n in ('OrdersController.php', 'DashboardController.php')]
emitted = set()
for f in php_payload_files:
    if os.path.exists(f):
        emitted |= set(re.findall(r"'(\w+)'\s*=>", read(f)))
        emitted |= set(re.findall(r"\$\w+\['(\w+)'\]\s*=", read(f)))
read_keys = set()
for f in (os.path.join(LIB, 'features', 'orders', 'domain', 'order_models.dart'), os.path.join(LIB, 'features', 'dashboard', 'domain', 'dashboard_models.dart')):
    if os.path.exists(f):
        read_keys |= set(re.findall(r"\b(?:j|orders|customer|_m\([^)]*\))\['(\w+)'\]", strip_dart_comments(read(f))))
report('Contract: every JSON key the app models read exists in the Bridge payload code',
       ['app reads key "%s" which the Bridge never emits' % k for k in sorted(read_keys - emitted)])

main = read(os.path.join(PLUGIN, 'vip-homee-bridge.php'))
v_header = re.search(r'Version:\s+([\d.]+)', main)
v_const = re.search(r"define\('VIPB_VERSION',\s*'([\d.]+)'", main)
rd = os.path.join(PLUGIN, 'readme.txt')
v_readme = re.search(r'Stable tag:\s*([\d.]+)', read(rd)) if os.path.exists(rd) else None
vs = {'header': v_header and v_header.group(1), 'constant': v_const and v_const.group(1), 'readme': v_readme and v_readme.group(1)}
report('Bridge version is identical in plugin header, VIPB_VERSION and readme.txt',
       [] if len(set(vs.values())) == 1 and None not in vs.values() else ['mismatch: %s' % vs])

problems = []
for f in php_files:
    for m in re.finditer(r"define\(\s*'VIPB_SECRET_KEY'\s*,\s*'", php_text[f]):
        problems.append('%s hard-codes a secret key' % os.path.relpath(f, PLUGIN))
report('Security: no hard-coded VIPB_SECRET_KEY in plugin code', problems)

print()
if failures:
    print('%d STATIC CHECK(S) FAILED' % len(failures))
    sys.exit(1)
print('ALL STATIC CHECKS PASSED (static analysis only - not a compile or unit-test result)')
