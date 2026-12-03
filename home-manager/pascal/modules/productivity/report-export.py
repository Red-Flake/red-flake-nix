"""Packs everything for a weekly or monthly review into one ZIP file.

  report-export week              current week, Monday to today
  report-export week last         previous week, Monday to Sunday
  report-export month             last complete month
  report-export month 2026-11
  --notify                        also show a desktop notification
  --scheduled                     (timer) week: this week on a Sunday, else the
                                  previous one, so a catch-up run after a missed
                                  Sunday still exports the finished week

Result: <REPORT_DIR>/<label>.zip and the unpacked folder next to it, holding
the ActivityWatch report (HTML/CSV/JSON), the productivity and bedtime logs and,
if beacon is set up, the journal export.
"""
import csv
import io
import json
import os
import shutil
import subprocess
import sys
import urllib.request
import zipfile
from datetime import date, datetime, timedelta

OUT = os.path.expanduser(os.environ.get("REPORT_DIR", "~/Reports"))
AW_REPORT = os.environ.get("AW_REPORT", "aw-report")
NOTIFY = os.environ.get("NOTIFY_SEND", "notify-send")
BEDTIME_LOG = os.path.expanduser(os.environ.get("BEDTIME_LOG", "~/.local/share/productivity/bedtime.log"))
PRODUCTIVITY_LOG = os.path.expanduser(os.environ.get("PRODUCTIVITY_LOG", "~/.local/share/productivity/log.csv"))
BEACON_URL = os.environ.get("BEACON_URL", "")
BEACON_TOKEN_FILE = os.path.expanduser(os.environ.get("BEACON_TOKEN_FILE", ""))
DAY_START_HOUR = 4


def journal_day(now):
    return (now - timedelta(hours=DAY_START_HOUR)).date()


def period(kind, arg, scheduled, now):
    today = journal_day(now)
    if kind == "week":
        end = today
        if arg == "last" or (scheduled and today.weekday() != 6):
            end = today - timedelta(days=today.weekday() + 1)  # last Sunday
        start = end - timedelta(days=end.weekday())
        year, week, _ = start.isocalendar()
        return start, end, f"week-{year}-W{week:02d}"
    if arg:
        y, m = map(int, arg.split("-"))
        start = date(y, m, 1)
    else:
        start = (today.replace(day=1) - timedelta(days=1)).replace(day=1)
    next_month = (start.replace(day=28) + timedelta(days=4)).replace(day=1)
    end = min(next_month - timedelta(days=1), today)
    return start, end, f"month-{start:%Y-%m}"


def bedtime_lines(start, end):
    if not os.path.exists(BEDTIME_LOG):
        return []
    out = []
    with open(BEDTIME_LOG) as f:
        for line in f:
            try:
                ts = datetime.strptime(line[:16], "%Y-%m-%d %H:%M")
            except ValueError:
                continue
            # A night belongs to the day before it (01:00 on Tuesday is Monday's night).
            if start <= journal_day(ts) <= end:
                out.append(line)
    return out


def productivity_rows(start, end):
    if not os.path.exists(PRODUCTIVITY_LOG):
        return None
    with open(PRODUCTIVITY_LOG, newline="") as f:
        reader = csv.DictReader(f)
        rows = [r for r in reader if start <= date.fromisoformat(r["date"]) <= end]
        fields = reader.fieldnames
    if not rows:
        return None
    buf = io.StringIO()
    w = csv.DictWriter(buf, fieldnames=fields)
    w.writeheader()
    w.writerows(rows)
    return buf.getvalue()


def beacon(path):
    if not (BEACON_URL and BEACON_TOKEN_FILE and os.path.exists(BEACON_TOKEN_FILE)):
        return None
    with open(BEACON_TOKEN_FILE) as f:
        token = f.read().strip()
    req = urllib.request.Request(BEACON_URL.rstrip("/") + path, headers={"Authorization": f"Bearer {token}"})
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            return r.read()
    except Exception as exc:
        return f"# beacon not reachable: {exc}\n".encode()


def main():
    if {"-h", "--help"} & set(sys.argv[1:]):
        sys.exit(__doc__)
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    kind = args[0] if args else "week"
    if kind not in ("week", "month"):
        sys.exit(__doc__)
    arg = args[1] if len(args) > 1 else None
    now = datetime.now()
    start, end, label = period(kind, arg, "--scheduled" in sys.argv, now)
    work = os.path.join(OUT, label)
    shutil.rmtree(work, ignore_errors=True)
    os.makedirs(work)

    notes = []
    r = subprocess.run([AW_REPORT, "--from", f"{start}", "--to", f"{end}", "--out", os.path.join(work, "activity")],
                       capture_output=True, text=True)
    if r.returncode != 0:
        notes.append("ActivityWatch report failed: " + (r.stderr or r.stdout).strip())

    with open(os.path.join(work, "bedtime.log"), "w") as f:
        f.writelines(bedtime_lines(start, end) or ["# no entries (bedtime off or never reached)\n"])

    rows = productivity_rows(start, end)
    if rows:
        with open(os.path.join(work, "productivity-log.csv"), "w") as f:
            f.write(rows)

    for name, path in (("journal.csv", f"/api/journal/export.csv?from={start}&to={end}"),
                       ("journal-items.csv", f"/api/journal/items/export.csv?from={start}&to={end}")):
        data = beacon(path)
        if data:
            with open(os.path.join(work, name), "wb") as f:
                f.write(data)

    with open(os.path.join(work, "info.json"), "w") as f:
        json.dump({"kind": kind, "label": label, "from": f"{start}", "to": f"{end}",
                   "created": now.isoformat(timespec="minutes"), "notes": notes,
                   "bedtime": os.environ.get("BEDTIME", "")}, f, ensure_ascii=False, indent=1)

    zip_path = os.path.join(OUT, label + ".zip")
    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as z:
        for name in sorted(os.listdir(work)):
            z.write(os.path.join(work, name), arcname=f"{label}/{name}")
    title = "Weekly report" if kind == "week" else "Monthly report"
    print(f"{title} {start} to {end}: {zip_path}")
    for note in notes:
        print(f"  {note}", file=sys.stderr)
    if "--notify" in sys.argv:
        subprocess.run([NOTIFY, "--app-name=Productivity", "--icon=chronometer", "--urgency=critical",
                        f"{title} ready", f"{zip_path}\nAttach it in a Claude chat for the review."], check=False)


if __name__ == "__main__":
    main()
