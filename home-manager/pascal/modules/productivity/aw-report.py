"""Daily time at the computer from ActivityWatch, as an HTML page, CSV and JSON.

Every minute with keyboard or mouse input counts (awatcher's "not-afk"), in
any app. A day runs from 04:00 to 04:00, so late work after midnight belongs
to the day before.

  aw-report                                 last 30 days
  aw-report --days 14
  aw-report --from 2026-10-29 [--to 2026-11-30]
  aw-report --out ~/aw-report               writes aw-report.html, .csv and .json
"""
import argparse
import csv
import json
import os
import sys
import urllib.request
from datetime import datetime, timedelta

WD = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
DAY_START_HOUR = 4


def query(aw, periods):
    q = [
        'afk = flood(query_bucket(find_bucket("aw-watcher-afk_")));',
        'active = filter_keyvals(afk, "status", ["not-afk"]);',
        'RETURN = {"seconds": sum_durations(active), "events": active};',
    ]
    body = json.dumps({
        "timeperiods": [f"{s.isoformat()}/{e.isoformat()}" for s, e in periods],
        "query": q,
    }).encode()
    req = urllib.request.Request(aw + "/api/0/query/", data=body, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=120) as r:
        return json.load(r)


def ts(s):
    return datetime.fromisoformat(s.replace("Z", "+00:00")).astimezone()


def hm(seconds):
    m = int(round(seconds / 60))
    return f"{m // 60}:{m % 60:02d} h"


def dec(seconds):
    return f"{seconds / 3600:.1f}"


def build_days(args):
    """List of (start, end) per day, and whether the last one is today (still running)."""
    now = datetime.now().astimezone()
    today = now.replace(hour=DAY_START_HOUR, minute=0, second=0, microsecond=0)
    if now < today:
        today -= timedelta(days=1)
    if args.date_from:
        first = datetime.strptime(args.date_from, "%Y-%m-%d").replace(hour=DAY_START_HOUR).astimezone()
    else:
        first = today - timedelta(days=args.days - 1)
    last = today
    if args.date_to:
        last = min(today, datetime.strptime(args.date_to, "%Y-%m-%d").replace(hour=DAY_START_HOUR).astimezone())
    days = []
    d = first
    while d <= last:
        days.append((d, min(d + timedelta(days=1), now)))
        d += timedelta(days=1)
    return days, last == today


def svg_chart(rows, avg):
    w, h, left, bottom, top = 760, 260, 44, 34, 16
    n = len(rows)
    vmax = max([r["seconds"] for r in rows] + [avg, 3600]) / 3600
    ymax = max(2, int(vmax + 0.999))
    step = 1 if ymax <= 6 else 2
    cw = (w - left - 8) / n
    bw = max(cw * 0.68, 2)

    def y(v):
        return top + (h - top - bottom) * (1 - v / ymax)

    out = [f'<svg viewBox="0 0 {w} {h}" role="img" aria-label="Active time at the computer per day">']
    for t in range(0, ymax + 1, step):
        out.append(f'<line x1="{left}" x2="{w-8}" y1="{y(t):.1f}" y2="{y(t):.1f}" class="grid"/>')
        out.append(f'<text x="{left-6}" y="{y(t)+4:.1f}" text-anchor="end" class="ax">{t} h</text>')
    label_every = 1 if n <= 16 else (2 if n <= 32 else 7)
    for i, r in enumerate(rows):
        x = left + i * cw + (cw - bw) / 2
        v = r["seconds"] / 3600
        cls = "bar we" if r["d"].weekday() >= 5 else "bar"
        out.append(f'<rect x="{x:.1f}" y="{y(v):.1f}" width="{bw:.1f}" height="{y(0)-y(v):.1f}" rx="2" class="{cls}">'
                   f'<title>{WD[r["d"].weekday()]} {r["d"]:%Y-%m-%d}: {hm(r["seconds"])}</title></rect>')
        if i % label_every == 0:
            out.append(f'<text x="{x+bw/2:.1f}" y="{h-bottom+16}" text-anchor="middle" class="ax">{r["d"]:%m-%d}</text>')
    out.append(f'<line x1="{left}" x2="{w-8}" y1="{y(avg/3600):.1f}" y2="{y(avg/3600):.1f}" class="avg"/>')
    out.append(f'<text x="{w-10}" y="{y(avg/3600)-6:.1f}" text-anchor="end" class="avgt">avg {dec(avg)} h</text>')
    out.append("</svg>")
    return "\n".join(out)


def main():
    ap = argparse.ArgumentParser(description="Daily active time at the computer from ActivityWatch.")
    ap.add_argument("--days", type=int, default=30)
    ap.add_argument("--from", dest="date_from", help="first day, YYYY-MM-DD")
    ap.add_argument("--to", dest="date_to", help="last day (inclusive), YYYY-MM-DD")
    ap.add_argument("--aw", default=os.environ.get("AW_URL", "http://127.0.0.1:5600"))
    ap.add_argument("--out", default="aw-report", help="output path without extension")
    args = ap.parse_args()

    days, ongoing = build_days(args)
    if not days:
        sys.exit("Empty period.")
    try:
        res = query(args.aw, days)
    except Exception as exc:
        sys.exit(f"ActivityWatch not reachable ({args.aw}): {exc}\n"
                 "Is it running? systemctl --user status activitywatch")

    rows = []
    for (s, _), r in zip(days, res):
        evs = r.get("events") or []
        first = min((ts(e["timestamp"]) for e in evs), default=None)
        last = max((ts(e["timestamp"]) + timedelta(seconds=e["duration"]) for e in evs), default=None)
        rows.append({"d": s, "seconds": r.get("seconds") or 0, "first": first, "last": last})

    # Drop the days before the first recorded one (before tracking was set up).
    while rows and rows[0]["seconds"] == 0:
        rows.pop(0)
    if not rows:
        sys.exit("No activity data in this period.")
    # Today is still running and stays out of the averages.
    complete = rows[:-1] if (ongoing and len(rows) > 1) else rows
    total = sum(r["seconds"] for r in complete)
    avg = total / len(complete)
    workdays = [r for r in complete if r["seconds"] >= 1800]
    avg_work = sum(r["seconds"] for r in workdays) / len(workdays) if workdays else 0
    weekdays = [r for r in complete if r["d"].weekday() < 5]
    avg_weekdays = sum(r["seconds"] for r in weekdays) / len(weekdays) if weekdays else 0
    best = max(complete, key=lambda r: r["seconds"])

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out + ".csv", "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["date", "weekday", "active_h", "active_hmm", "first_activity", "last_activity"])
        for r in rows:
            w.writerow([f'{r["d"]:%Y-%m-%d}', WD[r["d"].weekday()], dec(r["seconds"]), hm(r["seconds"]),
                        f'{r["first"]:%H:%M}' if r["first"] else "", f'{r["last"]:%H:%M}' if r["last"] else ""])

    trs = []
    for r in reversed(rows):
        span = f'{r["first"]:%H:%M}–{r["last"]:%H:%M}' if r["first"] else "–"
        note = " (today, still running)" if ongoing and r is rows[-1] and len(rows) > 1 else ""
        trs.append(f'<tr><td>{WD[r["d"].weekday()]} {r["d"]:%Y-%m-%d}{note}</td>'
                   f'<td class="n">{hm(r["seconds"])}</td><td class="n">{span}</td></tr>')

    period = f'{rows[0]["d"]:%Y-%m-%d} – {rows[-1]["d"]:%Y-%m-%d}'
    page = f"""<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Time at the computer</title>
<style>
:root{{--ink:#1d2330;--muted:#5f6b7a;--line:#e3e7ec;--bar:#3a6ea5;--we:#9db7d3;--acc:#c0562b;--bg:#fff}}
*{{box-sizing:border-box}}body{{font:15px/1.45 system-ui,-apple-system,"Segoe UI",sans-serif;color:var(--ink);background:var(--bg);margin:0;padding:32px 16px}}
main{{max-width:820px;margin:0 auto}}h1{{font-size:24px;margin:0 0 4px}}.sub{{color:var(--muted);margin:0 0 24px}}
.tiles{{display:grid;grid-template-columns:repeat(auto-fit,minmax(170px,1fr));gap:12px;margin-bottom:24px}}
.t{{border:1px solid var(--line);border-radius:10px;padding:14px 16px}}.t b{{display:block;font-size:26px;font-variant-numeric:tabular-nums}}.t span{{color:var(--muted);font-size:13px}}
.t.main{{border-color:var(--bar);background:#f2f6fb}}
svg{{width:100%;height:auto;display:block;margin-bottom:6px}}.grid{{stroke:var(--line)}}.ax{{font-size:11px;fill:var(--muted)}}
.bar{{fill:var(--bar)}}.bar.we{{fill:var(--we)}}.avg{{stroke:var(--acc);stroke-width:1.5;stroke-dasharray:5 4}}.avgt{{font-size:12px;fill:var(--acc);font-weight:600;paint-order:stroke;stroke:#fff;stroke-width:4px}}
.legend{{color:var(--muted);font-size:13px;margin:0 0 24px}}
table{{width:100%;border-collapse:collapse;font-variant-numeric:tabular-nums}}th,td{{text-align:left;padding:7px 8px;border-bottom:1px solid var(--line)}}th{{font-size:13px;color:var(--muted);font-weight:600}}.n{{text-align:right}}
.note{{color:var(--muted);font-size:13px;margin-top:20px}}
@media print{{body{{padding:0}}.t,svg{{break-inside:avoid}}}}
</style></head><body><main>
<h1>Time at the computer per day</h1>
<p class="sub">Period {period} · {len(complete)} complete days recorded · Source: ActivityWatch</p>
<div class="tiles">
<div class="t main"><b>{dec(avg)} h</b><span>avg per day (all days)</span></div>
<div class="t"><b>{dec(avg_work)} h</b><span>avg on days with work (≥ 30 min, {len(workdays)} days)</span></div>
<div class="t"><b>{dec(avg_weekdays)} h</b><span>avg Monday–Friday</span></div>
<div class="t"><b>{dec(total)} h</b><span>total · peak {dec(best["seconds"])} h on {best["d"]:%Y-%m-%d}</span></div>
</div>
{svg_chart(rows, avg)}
<p class="legend">Bars: active time per day (lighter = weekend). Dashed: average.</p>
<table><thead><tr><th>Day</th><th class="n">Active at the computer</th><th class="n">First–last activity</th></tr></thead>
<tbody>{"".join(trs)}</tbody></table>
<p class="note">Every minute with keyboard or mouse input counts, in all programs (terminal, browser, chat and so on).
After a few minutes without input the time counts as a break, so reading without input is counted too little rather than too much.
A day runs from 04:00 to 04:00. Created {datetime.now():%Y-%m-%d %H:%M}.</p>
</main></body></html>"""
    with open(args.out + ".html", "w") as f:
        f.write(page)

    with open(args.out + ".json", "w") as f:
        json.dump({
            "period": [f'{rows[0]["d"]:%Y-%m-%d}', f'{rows[-1]["d"]:%Y-%m-%d}'],
            "last_day_still_running": ongoing,
            "avg_h": round(avg / 3600, 2),
            "avg_workdays_h": round(avg_work / 3600, 2),
            "avg_mon_fri_h": round(avg_weekdays / 3600, 2),
            "total_h": round(total / 3600, 2),
            "days": [{"date": f'{r["d"]:%Y-%m-%d}', "weekday": WD[r["d"].weekday()],
                      "active_h": round(r["seconds"] / 3600, 2),
                      "first": f'{r["first"]:%H:%M}' if r["first"] else None,
                      "last": f'{r["last"]:%Y-%m-%d %H:%M}' if r["last"] else None} for r in rows],
        }, f, ensure_ascii=False, indent=1)

    print(f"Period {period} ({len(complete)} complete days)")
    print(f"avg per day:        {dec(avg)} h")
    print(f"avg on work days:   {dec(avg_work)} h ({len(workdays)} days ≥ 30 min)")
    print(f"avg Mon–Fri:        {dec(avg_weekdays)} h")
    print(f"total:              {dec(total)} h")
    print(f"Report: {args.out}.html   Table: {args.out}.csv")


if __name__ == "__main__":
    main()
