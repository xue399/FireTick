"""把 quick_add.dart 的解析逻辑用 Python 复刻一遍，验证正则与顺序。

⚠️ 这是一份**手抄镜像**（2026-12-06 版），只给"没有 Dart 环境时先把逻辑跑一遍"
用，不是权威实现：改了 `lib/services/quick_add.dart` 就要同步改这里，否则它
只会给你假的安心。真正的门禁是 `test/quick_add_test.dart`（CI 里跑）。
"""
import re
from datetime import datetime, timedelta

REL = re.compile(r"(\d{1,3}|半)\s*(分钟|分|个小时|小时|钟头)\s*(?:后|以后|之后)")
TIME = re.compile(r"(凌晨|早上|上午|中午|下午|傍晚|晚上|夜里|今晚|明早|明晚)?\s*(\d{1,2})\s*[:：]\s*(\d{2})")
POINT = re.compile(r"(凌晨|早上|上午|中午|下午|傍晚|晚上|夜里|今晚|明早|明晚)?\s*(\d{1,2})\s*[点時时]\s*(半|(\d{1,2})\s*分?)?")
PERIOD = re.compile(r"(凌晨|早上|上午|中午|下午|傍晚|晚上|夜里|今晚|明早|明晚)")
ISO = re.compile(r"(\d{4})-(\d{1,2})-(\d{1,2})(?:\s+(\d{1,2})[:：](\d{2}))?")
MONTHDAY = re.compile(r"(\d{1,2})\s*月\s*(\d{1,2})\s*[日号]")
SLASHDAY = re.compile(r"(\d{1,2})\s*[-/．.]\s*(\d{1,2})")
DAY = re.compile(r"(大后天|后天|今天|今日|明天|明日|下周[一二三四五六日天]|周[一二三四五六日天])")
SPACES = re.compile(r"\s+")

WEEKDAY = {"一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6, "日": 7, "天": 7}
PERIOD_HOUR = {"凌晨": 6, "早上": 8, "上午": 10, "中午": 12, "下午": 15,
               "傍晚": 18, "晚上": 20, "夜里": 22, "今晚": 20, "明早": 8, "明晚": 20}


def with_period(hour, period):
    if period in ("下午", "傍晚", "晚上", "夜里", "今晚", "明晚"):
        return hour + 12 if hour < 12 else hour
    if period == "中午":
        return hour + 12 if hour < 11 else hour
    if period in ("早上", "上午", "凌晨", "明早"):
        return 0 if hour == 12 else hour
    return hour


def day_for(token, now):
    today = now.replace(hour=0, minute=0, second=0, microsecond=0)
    if token in ("今天", "今日"):
        return today
    if token in ("明天", "明日"):
        return today + timedelta(days=1)
    if token == "后天":
        return today + timedelta(days=2)
    if token == "大后天":
        return today + timedelta(days=3)
    next_week = token.startswith("下周")
    target = WEEKDAY.get(token[-1], 1)
    wd = today.isoweekday()
    if next_week:
        return today + timedelta(days=(8 - wd) + (target - 1))
    ahead = (target - wd + 7) % 7
    offset = 7 if ahead == 0 else ahead
    return today + timedelta(days=max(1, offset))


def safe_date(year, month, day):
    month = max(1, min(12, month))
    if month == 12:
        last = 31
    else:
        last = (datetime(year, month + 1, 1) - timedelta(days=1)).day
    return datetime(year, month, max(1, min(last, day)))


def parse(input_text, now):
    text = input_text
    important = False
    for token in ("!重要", "！重要", "!", "！"):
        if token in text:
            important = True
            text = text.replace(token, " ", 1)
            break

    m = REL.search(text)
    if m:
        amount, unit = m.group(1), m.group(2)
        is_hour = "小时" in unit or "钟头" in unit
        if amount == "半":
            shift = timedelta(minutes=30) if is_hour else timedelta(minutes=1)
        else:
            count = int(amount)
            shift = timedelta(minutes=count * 60 if is_hour else count)
        target = now + shift
        text = text[:m.start()] + " " + text[m.end():]
        title = SPACES.sub(" ", text).strip() or input_text.strip()
        return title, important, target.replace(second=0, microsecond=0), True

    hour = minute = None
    period = None

    t = TIME.search(text)
    if t:
        period = t.group(1)
        hour = with_period(int(t.group(2)), period)
        minute = int(t.group(3))
        text = text[:t.start()] + " " + text[t.end():]
    else:
        p = POINT.search(text)
        if p:
            period = p.group(1)
            hour = with_period(int(p.group(2)), period)
            minute = 30 if p.group(3) == "半" else (int(p.group(4)) if p.group(4) else 0)
            text = text[:p.start()] + " " + text[p.end():]

    if hour is None:
        only = PERIOD.search(text)
        if only:
            period = only.group(1)
            hour = PERIOD_HOUR.get(period, 9)
            minute = 0
            text = text[:only.start()] + " " + text[only.end():]

    date = None
    forced = None
    if period == "今晚":
        forced = now.replace(hour=0, minute=0, second=0, microsecond=0)
    elif period in ("明早", "明晚"):
        forced = now.replace(hour=0, minute=0, second=0, microsecond=0) + timedelta(days=1)

    iso = ISO.search(text)
    md = None if iso else MONTHDAY.search(text)
    sd = None if (iso or md) else SLASHDAY.search(text)

    is_md = False
    if iso:
        date = datetime(int(iso.group(1)), int(iso.group(2)), int(iso.group(3)))
        text = text[:iso.start()] + " " + text[iso.end():]
        if hour is None and iso.group(4):
            hour = int(iso.group(4))
            minute = int(iso.group(5))
    elif md:
        is_md = True
        date = safe_date(now.year, int(md.group(1)), int(md.group(2)))
        text = text[:md.start()] + " " + text[md.end():]
    elif sd:
        is_md = True
        date = safe_date(now.year, int(sd.group(1)), int(sd.group(2)))
        text = text[:sd.start()] + " " + text[sd.end():]
    else:
        d = DAY.search(text)
        if d:
            date = day_for(d.group(1), now)
            text = text[:d.start()] + " " + text[d.end():]

    if date is not None and is_md:
        today = now.replace(hour=0, minute=0, second=0, microsecond=0)
        if date < today:
            date = safe_date(now.year + 1, date.month, date.day)

    if date is None:
        date = forced

    has_time = hour is not None
    due = None
    if date is not None:
        if hour is not None:
            due = date.replace(hour=hour, minute=minute or 0, second=0, microsecond=0)
        else:
            due = date.replace(hour=23, minute=59, second=0, microsecond=0)
            has_time = False
    elif hour is not None:
        today_at = now.replace(hour=hour, minute=minute or 0, second=0, microsecond=0)
        due = today_at if today_at > now else today_at + timedelta(days=1)

    title = SPACES.sub(" ", text).strip() or input_text.strip()
    return title, important, due, has_time


def fmt(due, now):
    if due is None:
        return ""
    today = now.replace(hour=0, minute=0, second=0, microsecond=0)
    days = (due.replace(hour=0, minute=0, second=0, microsecond=0) - today).days
    end = due.hour == 23 and due.minute == 59
    hm = f"{due.hour:02d}:{due.minute:02d}"
    day = {-1: "昨天", 0: "今天", 1: "明天", 2: "后天"}.get(days)
    if day is None:
        day = f"{due.month:02d}-{due.day:02d}"
    return day if end else f"{day} {hm}"


NOW = datetime(2026, 12, 6, 10, 0)
CASES = [
    ("明天 9 点交周报 !重要", "交周报", True, datetime(2026, 12, 7, 9), True),
    ("下午3点开会", "开会", False, datetime(2026, 12, 6, 15), True),
    ("2026-12-24 07:45 买礼物", "买礼物", False, datetime(2026, 12, 24, 7, 45), True),
    ("写代码", "写代码", False, None, False),
    ("晚上8点", "晚上8点", False, datetime(2026, 12, 6, 20), True),
    ("明天交周报", "交周报", False, datetime(2026, 12, 7, 23, 59), False),
    ("今天 写周报", "写周报", False, datetime(2026, 12, 6, 23, 59), False),
    ("后天 洗床单", "洗床单", False, datetime(2026, 12, 8, 23, 59), False),
    ("9点 交周报", "交周报", False, datetime(2026, 12, 7, 9), True),
    ("今天 9 点 交周报", "交周报", False, datetime(2026, 12, 6, 9), True),
    ("明天下午开会", "开会", False, datetime(2026, 12, 7, 15), True),
    ("明早跑步", "跑步", False, datetime(2026, 12, 7, 8), True),
    ("今晚看电影", "看电影", False, datetime(2026, 12, 6, 20), True),
    ("下午 3 点半 开会", "开会", False, datetime(2026, 12, 6, 15, 30), True),
    ("30分钟后 喝水", "喝水", False, datetime(2026, 12, 6, 10, 30), True),
    ("2小时后 开会", "开会", False, datetime(2026, 12, 6, 12), True),
    ("半小时后 看锅", "看锅", False, datetime(2026, 12, 6, 10, 30), True),
    ("12月24日 买礼物", "买礼物", False, datetime(2026, 12, 24, 23, 59), False),
    ("12/24 买礼物", "买礼物", False, datetime(2026, 12, 24, 23, 59), False),
    ("1月2日 交总结", "交总结", False, datetime(2027, 1, 2, 23, 59), False),
    ("12月32日 交总结", "交总结", False, datetime(2026, 12, 31, 23, 59), False),
    ("周一 开会", "开会", False, datetime(2026, 12, 7, 23, 59), False),
    ("下周三 交报告", "交报告", False, datetime(2026, 12, 9, 23, 59), False),
]

failed = 0
for raw, title, important, due, has_time in CASES:
    got = parse(raw, NOW)
    ok = got[0] == title and got[1] == important and got[2] == due and got[3] == has_time
    if not ok:
        failed += 1
        print(f"FAIL {raw!r}\n  got  title={got[0]!r} important={got[1]} due={got[2]} hasTime={got[3]}")
        print(f"  want title={title!r} important={important} due={due} hasTime={has_time}")

print(f"{len(CASES) - failed}/{len(CASES)} passed")

LABELS = [
    (datetime(2026, 12, 7, 23, 59), "明天"),
    (datetime(2026, 12, 6, 23, 59), "今天"),
    (datetime(2026, 12, 24, 23, 59), "12-24"),
    (datetime(2026, 12, 7, 9, 0), "明天 09:00"),
    (datetime(2026, 12, 24, 7, 45), "12-24 07:45"),
    (datetime(2026, 12, 5, 18, 0), "昨天 18:00"),
]
label_failed = 0
for due, want in LABELS:
    if fmt(due, NOW) != want:
        label_failed += 1
        print(f"LABEL FAIL {due} got {fmt(due, NOW)!r} want {want!r}")
print(f"{len(LABELS) - label_failed}/{len(LABELS)} labels passed")
raise SystemExit(1 if failed or label_failed else 0)
