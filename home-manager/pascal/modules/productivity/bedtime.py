"""Bedtime: warns before a fixed bedtime, then locks the screen again and again
until the end of the night window.

  bedtime check          run by the timer every minute
  bedtime off [reason]   skip tonight; logged with the reason
  bedtime status         settings and the last log entries
"""
import os
import subprocess
import sys
from datetime import datetime, timedelta

TIME = os.environ.get("BEDTIME", "01:00")
UNTIL = os.environ.get("BEDTIME_UNTIL", "05:00")
WARN = [int(x) for x in os.environ.get("BEDTIME_WARN", "45,15,5").split(",") if x]
RELOCK_MIN = int(os.environ.get("BEDTIME_RELOCK_MINUTES", "5"))
SUSPEND = os.environ.get("BEDTIME_SUSPEND", "0") == "1"
NOTIFY = os.environ.get("NOTIFY_SEND", "notify-send")
LOGINCTL = os.environ.get("LOGINCTL", "loginctl")
SYSTEMCTL = os.environ.get("SYSTEMCTL", "systemctl")
STATE = os.path.expanduser(os.environ.get("BEDTIME_STATE", "~/.local/state/productivity/bedtime"))
LOG = os.path.expanduser(os.environ.get("BEDTIME_LOG", "~/.local/share/productivity/bedtime.log"))
KEEP_DAYS = 7  # state files of older nights are removed


def hm(s):
    h, m = s.split(":")
    return int(h), int(m)


def night(now):
    """(bedtime, window end) of the night that is active now, else None.
    A night is active from the first warning until UNTIL."""
    th, tm = hm(TIME)
    uh, um = hm(UNTIL)
    lead = max(WARN + [0])
    for off in (-1, 0, 1):
        target = (now + timedelta(days=off)).replace(hour=th, minute=tm, second=0, microsecond=0)
        end = target.replace(hour=uh, minute=um)
        if end <= target:
            end += timedelta(days=1)
        if target - timedelta(minutes=lead) <= now < end:
            return target, end
    return None


def key(target):
    return target.strftime("%Y-%m-%d")


def path(name):
    os.makedirs(STATE, exist_ok=True)
    return os.path.join(STATE, name)


def done(name):
    return os.path.exists(path(name))


def mark(name):
    open(path(name), "w").close()


def prune(now):
    cutoff = key(now - timedelta(days=KEEP_DAYS))
    for name in os.listdir(STATE) if os.path.isdir(STATE) else []:
        if name[:10] < cutoff:
            os.remove(os.path.join(STATE, name))


def log(msg, now):
    os.makedirs(os.path.dirname(LOG), exist_ok=True)
    with open(LOG, "a") as f:
        f.write(f"{now:%Y-%m-%d %H:%M} {msg}\n")


def notify(title, body, critical=False):
    subprocess.run([NOTIFY, "--app-name=Bedtime", "--icon=chronometer",
                    "--urgency=" + ("critical" if critical else "normal"), title, body], check=False)


def session_locked():
    """logind's LockedHint of the graphical session (set by the screen locker)."""
    r = subprocess.run([LOGINCTL, "show-session", "auto", "--property=LockedHint", "--value"],
                       capture_output=True, text=True, check=False)
    return r.stdout.strip() == "yes"


def decide(now, target, is_locked=session_locked):
    """What to do now: a list of ("warn", minutes) or ("lock", first_lock)."""
    k = key(target)
    if done(f"{k}.off"):
        return []
    mins_left = (target - now).total_seconds() / 60
    if mins_left > 0:
        due = [w for w in sorted(WARN) if mins_left <= w and not done(f"{k}.warn{w}")]
        for w in due:
            mark(f"{k}.warn{w}")
        return [("warn", due[0])] if due else []
    # After bedtime: lock, and lock again RELOCK_MIN minutes after the screen was
    # last seen locked, so an unlock gets locked again but a sleeping night stays quiet.
    # Without a LockedHint from the locker this relocks every RELOCK_MIN minutes.
    lock_file = path(f"{k}.lastlock")
    last = datetime.fromtimestamp(os.path.getmtime(lock_file)) if os.path.exists(lock_file) else None
    if last is None:
        actions = [("lock", True)]
    elif is_locked():
        actions = []  # still locked: only remember when it was last seen locked
    elif now - last >= timedelta(minutes=RELOCK_MIN):
        actions = [("lock", False)]
    else:
        return []
    open(lock_file, "w").close()
    os.utime(lock_file, (now.timestamp(), now.timestamp()))
    return actions


def check(now):
    current = night(now)
    if not current:
        return
    target, _ = current
    prune(now)
    for action, value in decide(now, target):
        if action == "warn":
            notify("Bedtime soon",
                   f"Bedtime in {value} min ({TIME}). Wrap up now: note the next step, start nothing new.",
                   critical=value <= 15)
        elif action == "lock":
            if value:
                log("bedtime reached, locked", now)
                notify("Bedtime", f"It is {TIME}. Locking the screen, off to bed.", critical=True)
            else:
                log("locked again (got up again)", now)
            subprocess.run([LOGINCTL, "lock-session", "auto"], check=False)
            if SUSPEND:
                subprocess.run([SYSTEMCTL, "suspend"], check=False)


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else "status"
    now = datetime.now()
    if cmd == "check":
        check(now)
    elif cmd == "off":
        current = night(now)
        if current:
            target = current[0]
        else:
            th, tm = hm(TIME)
            target = now.replace(hour=th, minute=tm, second=0, microsecond=0)
            if target < now:
                target += timedelta(days=1)
        reason = " ".join(sys.argv[2:]) or "no reason given"
        mark(f"{key(target)}.off")
        log(f"SKIPPED for the night of {key(target)}: {reason}", now)
        print(f"Bedtime skipped for the night of {key(target)}. Logged to {LOG}")
    elif cmd == "status":
        print(f"Bedtime {TIME}, locked until {UNTIL}, warnings {WARN} min before, relock every {RELOCK_MIN} min"
              + (", then suspend" if SUSPEND else ""))
        if os.path.exists(LOG):
            print("Last entries:")
            with open(LOG) as f:
                for line in f.readlines()[-7:]:
                    print("  " + line.rstrip())
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
