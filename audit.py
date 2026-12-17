#!/usr/bin/env python3
"""审计 MVP 网页：不相信页面上写的统计，从日历格子里把时长重新算一遍。

用法：python3 audit.py act1/mvp.html [-v]

原理：去掉 HTML 标签，按顺序找"HH:MM–HH:MM"时间段，
把它后面最先出现的课程名记为这一格的课程；把最近出现的"周X/Day N"记为这一天。
这是尽力而为的解析：页面结构千变万化，用 -v 看逐格结果，确认解析对了再相信结论。
"""
import html
import re
import sys
from collections import defaultdict

COURSES = ["人工智能", "算法设计与分析", "离散数学", "大学英语"]
ALIASES = {"算法": "算法设计与分析", "离散": "离散数学", "英语": "大学英语", "AI": "人工智能"}
WEEK_RE = re.compile(r"周[一二三四五六日天]|星期[一二三四五六日天]")
DAYN_RE = re.compile(r"Day\s*\d")
TIME_RE = re.compile(r"(\d{1,2})[:：](\d{2})\s*(?:-|–|—|~|～|至|到)\s*(\d{1,2})[:：](\d{2})")
NAME_RE = re.compile("|".join(sorted(COURSES + list(ALIASES), key=len, reverse=True)))
CLAIM_RE = re.compile(r"(\d+(?:\.\d+)?)\s*(?:h\b|小时|个小时|hrs?)", re.I)


def text_of(path):
    raw = open(path, encoding="utf-8").read()
    raw = re.sub(r"<(script|style)\b.*?</\1>", " ", raw, flags=re.S | re.I)
    raw = re.sub(r"<[^>]+>", " ", raw)
    return re.sub(r"\s+", " ", html.unescape(raw))


def canon(name):
    return ALIASES.get(name, name)


def parse_cells(text):
    times = list(TIME_RE.finditer(text))
    day_re = WEEK_RE if WEEK_RE.search(text) else DAYN_RE
    cells = []
    for i, m in enumerate(times):
        end = times[i + 1].start() if i + 1 < len(times) else len(text)
        seg = text[m.end():end]
        name = NAME_RE.search(seg[:80])
        if not name:
            continue
        before = list(day_re.finditer(text, 0, m.start()))
        day = before[-1].group() if before else "?"
        h1, m1, h2, m2 = map(int, m.groups())
        hours = (h2 * 60 + m2 - h1 * 60 - m1) / 60
        if hours <= 0:
            continue
        cells.append((day, m.group(), canon(name.group()), hours))
    return cells


def parse_claims(text):
    """页面自己声称的每门课时长：紧挨课程名（前后各 30 字、不越过别的课程名）的"X 小时/Xh"。"""
    claims = defaultdict(set)
    names = list(NAME_RE.finditer(text))
    for i, m in enumerate(names):
        nxt = names[i + 1].start() if i + 1 < len(names) else len(text)
        prv = names[i - 1].end() if i > 0 else 0
        after = CLAIM_RE.search(text[m.end():min(nxt, m.end() + 30)])
        before = CLAIM_RE.findall(text[max(prv, m.start() - 30):m.start()])
        if after:
            claims[canon(m.group())].add(float(after.group(1)))
        elif before:
            claims[canon(m.group())].add(float(before[-1]))
    return claims


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    text = text_of(sys.argv[1])
    cells = parse_cells(text)
    if not cells:
        sys.exit("没解析出任何格子：页面结构和预想的不一样，贴给 Claude 看看。")
    if "-v" in sys.argv:
        for c in cells:
            print(f"  {c[0]:<6}{c[1]:<14}{c[2]:<10}{c[3]:g}h")
        print()
    by_course, by_day = defaultdict(float), defaultdict(float)
    for day, _, course, h in cells:
        by_course[course] += h
        by_day[day] += h
    claims = parse_claims(text)
    print(f"共解析 {len(cells)} 格\n")
    print(f"{'课程':<12}{'算出来':>8}   页面写的")
    bad = 0
    for c in COURSES:
        got = by_course.get(c, 0)
        said = sorted(claims.get(c, []))
        mark = ""
        if said and all(abs(s - got) > 1e-6 for s in said):
            mark, bad = "  ← 对不上", bad + 1
        print(f"{c:<12}{got:>7g}h   {', '.join(f'{s:g}h' for s in said) or '-'}{mark}")
    print(f"{'合计':<12}{sum(by_course.values()):>7g}h")
    print("\n每天：" + "  ".join(f"{d} {h:g}h" for d, h in by_day.items()))
    print(f"\n结论：{'有 %d 门课的统计和日历对不上' % bad if bad else '没发现统计与日历不一致（不代表计划合理）'}")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
