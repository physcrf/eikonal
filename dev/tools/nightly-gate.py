#!/usr/bin/env python3
"""夜间门禁（Q2-B4）：跑一次 `--full`，把 gate-report 按日期存档，坏了留落点。

为什么要有它：门禁是唯一评审，不接 GitHub Actions 是决定——但「今天本机是绿的」
不能靠记忆。nightly 每天跑一次全量，把结构化报告按日期留在 `dev/reports/`，让
「连续 7 天全绿」变成可核对的事实。

判据（documentation/engineering-roadmap.md §4 B4）：
  * 连续 7 天有报告、全绿、`:retried` 全 0；
  * 红了当晚要有 `dev/reports/<date>.note.md`（根因或工单），没有落点就算失败。

用法：
  dev/tools/nightly-gate.py --once            # 跑一次（默认 --jobs 1）
  dev/tools/nightly-gate.py --once --jobs 2
  dev/tools/nightly-gate.py --record          # 归档今天的 gate-report（当天已跑过 full）
  dev/tools/nightly-gate.py --status          # 看已有报告的连续绿天数
  dev/tools/nightly-gate.py --status --days 7 # 只看最近 7 天

注意：
  * 与白天的手工门禁串行：gate 的 flock 被占时**跳过**（不排队、不报红），
    夜里没人盯着，排队只会让下一次也占着锁；
  * 默认单路跑：--jobs 4 的并行 fasl 竞争偶尔会让审计首次失败（B3 残余），
    夜间要的是可信的每日信号，慢一点没关系；
  * 不进 `make check`（它跑十分钟以上）；由 dev/tools/install-nightly.sh 定时。
"""
import argparse
import datetime as dt
import fcntl
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
REPORTS = ROOT / "dev" / "reports"
GATE = ROOT / "dev" / "check-all.sh"
GATE_REPORT = ROOT / "dev" / "gate-report.sexp"
LOCK = ROOT / ".eikonal-gate.lock"
ENTRY_RE = re.compile(
    r'\(:name "([^"]+)" :status :([a-z-]+)[^\n]*?:retried (\d+)\)')


def parse_entries(text):
    """gate-report.sexp 里的每条审计结果（一行一条，格式由 check-all.sh 写）。"""
    entries = []
    for line in text.splitlines():
        match = ENTRY_RE.search(line)
        if match:
            entries.append({
                "name": match.group(1),
                "status": match.group(2),
                "retried": int(match.group(3)),
            })
    return entries


def run_once(jobs, timeout):
    REPORTS.mkdir(parents=True, exist_ok=True)
    today = dt.date.today().isoformat()
    out_path = REPORTS / f"{today}.out"
    sexp_path = REPORTS / f"{today}.sexp"
    note_path = REPORTS / f"{today}.note.md"

    # 只探一下锁：check-all 自己会拿它；这里拿着不放会让门禁自己等锁。
    with open(LOCK, "a+") as lock_file:
        try:
            fcntl.flock(lock_file, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            print(f"nightly: 门禁锁被占（{LOCK}），跳过本次", file=sys.stderr)
            return 0
        fcntl.flock(lock_file, fcntl.LOCK_UN)

    started = dt.datetime.now().isoformat(timespec="seconds")
    print(f"nightly: {started} 跑 ./dev/check-all.sh --full --jobs {jobs}")
    sys.stdout.flush()
    with open(out_path, "w", encoding="utf-8") as out:
        code = subprocess.call(
            ["bash", str(GATE), "--full", "--jobs", str(jobs)],
            cwd=str(ROOT), stdout=out, stderr=subprocess.STDOUT,
            timeout=timeout)
    if not GATE_REPORT.is_file():
        print("nightly: 找不到 dev/gate-report.sexp；这次数据不可信", file=sys.stderr)
        return 1
    shutil.copyfile(GATE_REPORT, sexp_path)
    entries = parse_entries(sexp_path.read_text(encoding="utf-8"))
    failed = [e for e in entries
              if e["status"] != "ok" or e["retried"] > 0]
    retried = [e for e in entries if e["retried"] > 0]
    total = len({e["name"] for e in entries})

    if code == 0 and not failed and total:
        print(f"nightly: OK（{total} 个审计，:retried 全 0）；报告 "
              f"{sexp_path.relative_to(ROOT)}")
        if note_path.is_file() and not note_path.read_text(encoding="utf-8").strip():
            note_path.unlink()
        return 0

    note = [f"# {today} nightly 红", ""]
    if failed:
        note.append("| 审计 | 状态 | :retried |")
        note.append("| --- | --- | --- |")
        note += [f"| {e['name']} | {e['status']} | {e['retried']} |"
                 for e in failed]
    else:
        note.append("门禁退出码非零，但报告里没有失败条目（看输出）。")
    if retried:
        note += ["", f"注意：{len(retried)} 个审计是重跑通过的，"
                     "按 B3 的判据不算绿。"]
    note += [
        "",
        f"- 报告：`{sexp_path.relative_to(ROOT)}`",
        f"- 输出：`{out_path.relative_to(ROOT)}`",
        "- 定位：`dev/gate-status.sh`、`dev/.gate.log`（run 开头是 "
        f"{started}）",
        "",
        "## 根因 / 工单",
        "",
        "（填这里；没有落点就算失败——Q2-B4）",
        "",
    ]
    note_path.write_text("\n".join(note), encoding="utf-8")
    print(f"nightly: FAILED（{len(failed)} 个失败 / {len(retried)} 个重跑）；"
          f"落点 {note_path.relative_to(ROOT)}", file=sys.stderr)
    return 1


def record_current():
    """把今天已有的 full gate-report 归档；不重跑。用于没有调度器的机器。"""
    if not GATE_REPORT.is_file():
        print("nightly: 没有 dev/gate-report.sexp；先跑一次 --full", file=sys.stderr)
        return 1
    text = GATE_REPORT.read_text(encoding="utf-8")
    args = re.search(r':args "([^"]*)"', text)
    exit_code = re.search(r":exit (\d+)", text)
    started = re.search(r':started "([^"]+)"', text)
    selected = re.search(r":selected (\d+)", text)
    total = re.search(r":total (\d+)", text)
    if not (args and exit_code and started):
        print("nightly: gate-report 缺 args/exit/started", file=sys.stderr)
        return 1
    argv = args.group(1).split()
    if "--full" not in argv or "--fast" in argv:
        print(f"nightly: 只归档 --full（当前 args: {args.group(1)}）", file=sys.stderr)
        return 1
    if int(exit_code.group(1)) != 0:
        print("nightly: gate-report 的 exit 非 0", file=sys.stderr)
        return 1
    if selected and total and selected.group(1) != total.group(1):
        print(f"nightly: 只归档全量（{selected.group(1)}/{total.group(1)}）",
              file=sys.stderr)
        return 1
    entries = parse_entries(text)
    bad = [e for e in entries if e["status"] != "ok" or e["retried"] > 0]
    if not entries or bad:
        print(f"nightly: 报告里有 {len(bad)} 条非绿/重跑，不归档", file=sys.stderr)
        return 1
    day = dt.date.fromisoformat(started.group(1)[:10])
    today = dt.date.today()
    if day != today:
        print(f"nightly: 报告是 {day} 的，不是今天 {today}", file=sys.stderr)
        return 1
    REPORTS.mkdir(parents=True, exist_ok=True)
    dest = REPORTS / f"{today.isoformat()}.sexp"
    shutil.copyfile(GATE_REPORT, dest)
    count = (int(selected.group(1)) if selected
             else len({e["name"] for e in entries}))
    print(f"nightly: 归档 {dest.relative_to(ROOT)}（{count} 个审计，"
          "全绿且 :retried 0）")
    return 0


def report_days():
    """[(date, ok, total)]——按日期升序；ok = 全 :ok 且 :retried 全 0。"""
    days = []
    if not REPORTS.is_dir():
        return days
    for path in sorted(REPORTS.glob("*.sexp")):
        try:
            day = dt.date.fromisoformat(path.stem)
        except ValueError:
            continue
        entries = parse_entries(path.read_text(encoding="utf-8"))
        unique = list({e["name"]: e for e in entries}.values())
        ok = bool(unique) and all(
            e["status"] == "ok" and e["retried"] == 0 for e in unique)
        days.append((day, ok, len(unique)))
    return days


def status(window):
    entries = report_days()
    if not entries:
        print("nightly: dev/reports/ 里还没有报告（先跑 --once）")
        return 1
    if window:
        entries = entries[-window:]
    streak = 0
    previous = None
    for day, ok, total in entries:
        consecutive = previous is not None and (day - previous).days == 1
        streak = streak + 1 if (ok and consecutive) else (1 if ok else 0)
        mark = "OK  " if ok else "红  "
        print(f"{day}  {mark} {total:3d} 个审计  连续绿 {streak}")
        previous = day
    green = [d for d, ok, _ in entries if ok]
    print(f"报告 {len(entries)} 天；最近连续绿 {streak} 天；"
          f"目标 7 天（engine 见 Q2-B4）")
    return 0 if streak >= 7 else 1


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawTextHelpFormatter)
    parser.add_argument("--once", action="store_true", help="跑一次并归档")
    parser.add_argument("--record", action="store_true",
                        help="归档今天已有的 --full gate-report（不重跑）")
    parser.add_argument("--status", action="store_true", help="看连续绿天数")
    parser.add_argument("--jobs", type=int, default=1,
                        help="--full 的并行度（默认 1：夜里要的是可信信号，"
                             "并行 fasl 竞争还在 B3 排期）")
    parser.add_argument("--timeout", type=int, default=1800,
                        help="整次门禁的超时秒数（默认 30 分钟）")
    parser.add_argument("--days", type=int, default=0,
                        help="--status 只看最近 N 天")
    args = parser.parse_args()
    if args.once:
        return run_once(args.jobs, args.timeout)
    if args.record:
        return record_current()
    if args.status:
        return status(args.days)
    parser.print_help()
    return 2


if __name__ == "__main__":
    sys.exit(main())
