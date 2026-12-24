#!/usr/bin/env python3
"""herdr-dev 結案時記錄成效數字。

  record-metrics.py <slug> PASS|ESCALATED [--ticket <id>]   在專案根目錄執行
  record-metrics.py --report                                彙總所有紀錄

來源：.herdr-dev/state.json（round、base_sha、merge_commit）與
.herdr-dev/tasks/<slug>/events.tsv（wait-result.sh 自動寫入）。
寫到 ~/.local/share/herdr-dev/metrics.jsonl（HERDR_METRICS_FILE 可覆寫），一票一行；
同一次開發重跑會取代舊行。取不到的數字記 null，不猜。

- fix_rounds：修正輪數，不含調校輪
- interruptions：流程中斷並叫醒主控的次數，不等於真的問到人的次數
- elapsed_seconds：第一次派工到結案的時間，包含等人回覆
"""
import argparse, collections, datetime as dt, fcntl, json, os, pathlib, statistics, subprocess, sys

FILE = pathlib.Path(os.environ.get('HERDR_METRICS_FILE',
                                   pathlib.Path.home() / '.local/share/herdr-dev/metrics.jsonl'))
STOPS = ('NEEDS_REVIEW', 'BLOCKED', 'SETTLED_NO_RESULT', 'TIMEOUT')
REVIEW_EVERY = 20


def git(*args):
    r = subprocess.run(['git', *args], capture_output=True, text=True)
    return r.stdout.strip() if r.returncode == 0 else None


def reason(event, detail):
    """只留指令前兩個字；含 = 的（環境變數）略過，避免把機密寫進紀錄。"""
    words = [w for w in detail.split() if '=' not in w][:2]
    return f'{event}: {" ".join(words)}' if event == 'NEEDS_REVIEW' and words else event


def read_events(path):
    events = []
    try:
        lines = path.read_text(errors='replace').splitlines()
    except OSError:
        return events
    for line in lines:
        parts = line.split('\t')
        if len(parts) == 3 and parts[0].isdigit():
            events.append((int(parts[0]), parts[1], parts[2]))
    return events


def changed_lines(base, head):
    out = git('diff', '--numstat', f'{base}..{head}') if base and head else None
    if out is None:
        return None
    return sum(int(n) for l in out.splitlines() for n in l.split('\t')[:2] if n.isdigit())


def load():
    rows = []
    if FILE.exists():
        for line in FILE.read_text().splitlines():
            if line.strip():
                rows.append(json.loads(line))   # 壞行直接報錯，不默默丟掉紀錄
    return rows


def span(seconds):
    if seconds is None:
        return '無資料'
    h, m = divmod(round(seconds / 60), 60)
    return f'{h} 小時 {m} 分' if h else f'{m} 分'


def show(value, unit):
    return '無資料' if value is None else f'{value} {unit}'


def record(slug, outcome, ticket):
    root = pathlib.Path(git('rev-parse', '--show-toplevel') or os.getcwd())
    state = json.loads((root / '.herdr-dev/state.json').read_text())
    if state.get('slug') != slug:
        sys.exit(f'record-metrics: state.json 是 {state.get("slug")}，不是 {slug}')
    events = read_events(root / '.herdr-dev/tasks' / slug / 'events.tsv')
    now = int(dt.datetime.now().timestamp())
    stops = [reason(e, d) for _, e, d in events if e in STOPS]
    started = events[0][0] if events else None
    row = {
        'project': root.name, 'slug': slug, 'ticket': ticket, 'outcome': outcome,
        'started_at': started, 'finished_at': now,
        'fix_rounds': state.get('round'),
        'interruptions': len(stops) if events else None,
        'interruption_reasons': dict(collections.Counter(stops).most_common()),
        'elapsed_seconds': now - started if events else None,
        'changed_lines': changed_lines(state.get('base_sha'), state.get('merge_commit')),
        'worker': state.get('worker_agent'), 'reviewer': state.get('reviewer_agent'),
    }
    FILE.parent.mkdir(parents=True, exist_ok=True)
    with open(FILE.with_suffix('.lock'), 'w') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        key = lambda r: (r['project'], r['slug'], r['started_at'])
        old = load()
        rows = [r for r in old if key(r) != key(row)] + [row]
        tmp = FILE.with_suffix('.tmp')
        tmp.write_text(''.join(json.dumps(r, ensure_ascii=False) + '\n' for r in rows))
        os.replace(tmp, FILE)
    print(f'成效：修正 {show(row["fix_rounds"], "輪")}｜中斷 {show(row["interruptions"], "次")}'
          f'｜耗時 {span(row["elapsed_seconds"])}（含等待回覆）｜改動 {show(row["changed_lines"], "行")}')
    if len(rows) > len(old) and len(rows) % REVIEW_EVERY == 0:
        print(f'已累積 {len(rows)} 張票，該看一次了：record-metrics.py --report')


def report():
    rows = load()
    if not rows:
        print('還沒有紀錄。')
        return
    print(f'共 {len(rows)} 張票，未通過而上報 {sum(r["outcome"] == "ESCALATED" for r in rows)} 張\n')
    print('改動行數      票數  修正輪數(平均)  中斷(中位數)  耗時(中位數)')
    sizes = (('≤100', 0, 100), ('101–500', 101, 500), ('>500', 501, float('inf')), ('未知', None, None))
    for name, lo, hi in sizes:
        group = [r for r in rows if (r['changed_lines'] is None if lo is None else
                                     r['changed_lines'] is not None and lo <= r['changed_lines'] <= hi)]
        if not group:
            continue
        cell = lambda k, f: f(v) if (v := [r[k] for r in group if r[k] is not None]) else None
        fix, stop, sec = cell('fix_rounds', statistics.mean), cell('interruptions', statistics.median), \
            cell('elapsed_seconds', statistics.median)
        print(f'{name:<12}{len(group):>4}  {"-" if fix is None else f"{fix:.1f}":>10}'
              f'  {"-" if stop is None else f"{stop:g}":>10}  {span(sec)}')
    total = collections.Counter()
    for r in rows:
        total.update(r['interruption_reasons'])
    if total:
        print('\n最常見的中斷原因：')
        for name, n in total.most_common(10):
            print(f'  {n:>3}  {name}')


ap = argparse.ArgumentParser()
ap.add_argument('slug', nargs='?')
ap.add_argument('outcome', nargs='?', choices=('PASS', 'ESCALATED'))
ap.add_argument('--ticket')
ap.add_argument('--report', action='store_true')
a = ap.parse_args()
if a.report:
    report()
elif a.slug and a.outcome:
    record(a.slug, a.outcome, a.ticket)
else:
    ap.error('需要 <slug> PASS|ESCALATED，或 --report')
