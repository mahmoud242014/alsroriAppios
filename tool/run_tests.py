#!/usr/bin/env python3
"""Offline suite runner: one process per test case (several files hold render scenes that each
need their own EasyLocalization), exact names, no quoting problems.
Every case gets --dart-define=FX_COVER=photos/x.jpg (course/product/ad write tests need it).
Usage: python3 tool/run_tests.py [state_file] [budget_seconds]   (resumable; prints a summary)
Env: FLUTTER (flutter binary). No network. strip_viewer_render_test is local-golden only and skipped."""
import glob, os, re, subprocess, sys, time, json
flutter = os.environ.get('FLUTTER', 'flutter')
state = sys.argv[1] if len(sys.argv) > 1 else '/tmp/run_tests_state.json'
budget = float(sys.argv[2]) if len(sys.argv) > 2 else 1e9
t00 = time.time()
done = json.load(open(state)) if os.path.exists(state) else {}
pat = re.compile(r"""(?:testWidgets|test)\(\s*(?:'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)")""")
cases = []
def file_ok(f):
    # pass 1: the whole file in one process; only a failing file is split into single cases
    key = f + '::*whole'
    if key not in done:
        cmd = [flutter, 'test', f] + ['--dart-define=FX_COVER=photos/x.jpg']
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=300)
        done[key] = {'rc': r.returncode, 'last': ''}
        json.dump(done, open(state, 'w'))
    return done[key]['rc'] == 0
for f in sorted(glob.glob('test/*_test.dart')):
    if f.endswith('strip_viewer_render_test.dart'): continue
    if time.time() - t00 > budget: cases.append((f, None)); continue
    if file_ok(f): continue
    names = [a or b for a, b in pat.findall(open(f).read())]
    for n in names or [None]:
        cases.append((f, n))
t0 = time.time(); pending = False
for f, n in cases:
    key = f + '::' + (n or '*')
    if key in done: continue
    if time.time() - t0 > budget: pending = True; break
    cmd = [flutter, 'test', f] + (['--plain-name', n.replace("\\'", "'")] if n else [])
    cmd.append('--dart-define=FX_COVER=photos/x.jpg')
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=300)
    last = [l for l in re.split(r'[\r\n]', r.stdout) if re.match(r'\d\d:\d\d \+\d+', l)]
    done[key] = {'rc': r.returncode, 'last': (last[-1][:60] if last else r.stdout[-120:])}
    json.dump(done, open(state, 'w'))
fails = {k: v for k, v in done.items() if v['rc'] != 0}
print('cases', len(cases), 'run', len(done), 'failed', len(fails), 'PENDING' if pending else 'complete')
for k, v in fails.items(): print('FAIL', k)
sys.exit(1 if fails or pending else 0)
