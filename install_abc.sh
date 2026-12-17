#!/usr/bin/env bash
# 在 ~/projects/wish-agent 里运行：bash install_abc.sh
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p act1 data web
cat > 'act1/wish.py' <<'__WISH_EOF__'
#!/usr/bin/env python3
"""第 1 幕：一句话许愿。调用 DeepSeek，把回答和其中的代码存档。

用法：
  python3 act1/wish.py              # 用基础愿望（prompt 1）
  python3 act1/wish.py -p 2 -n 3    # 用更难的愿望，连续许 3 次
  DEEPSEEK_MODEL=deepseek-reasoner python3 act1/wish.py

只用标准库。需要先 source .env 设置 DEEPSEEK_API_KEY。
生成的 Python 程序不会自动运行，请先看一眼再手动执行。
"""
import argparse
import json
import os
import pathlib
import re
import sys
import time
import urllib.error
import urllib.request

BASE = "帮我写一个Python程序，给我排期末考前一周的复习计划，四门课：人工智能、算法设计与分析、离散数学、大学英语。结果生成一个网页，用日历的样子显示。"

PROMPTS = {
    1: BASE,
    2: BASE + "顶部要显示每门课的总复习时长和每天的总时长，每门课标出离考试还有几天。周三晚上我要打球，算法设计与分析我最差，多给点时间。",
}

API = "https://api.deepseek.com/chat/completions"
RUNS = pathlib.Path(__file__).resolve().parent / "runs"


def call(prompt, model, timeout):
    key = os.environ.get("DEEPSEEK_API_KEY")
    if not key:
        sys.exit("没有 DEEPSEEK_API_KEY，先运行：source .env")
    body = json.dumps({"model": model, "messages": [{"role": "user", "content": prompt}]}).encode()
    req = urllib.request.Request(API, data=body, headers={
        "Authorization": f"Bearer {key}", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        sys.exit(f"API 返回 {e.code}：{e.read().decode(errors='replace')[:300]}")
    except (urllib.error.URLError, TimeoutError) as e:
        sys.exit(f"连不上 API：{e}")


def blocks(text, lang):
    return re.findall(rf"```{lang}[^\n]*\n(.*?)```", text, flags=re.S | re.I)


def save(run_dir, prompt, data):
    run_dir.mkdir(parents=True)
    msg = data["choices"][0]["message"]
    content = msg.get("content") or ""
    (run_dir / "prompt.txt").write_text(prompt + "\n", encoding="utf-8")
    (run_dir / "response.md").write_text(content, encoding="utf-8")
    if msg.get("reasoning_content"):
        (run_dir / "reasoning.md").write_text(msg["reasoning_content"], encoding="utf-8")
    html, py = blocks(content, "html"), blocks(content, "python")
    if html:
        (run_dir / "page.html").write_text(max(html, key=len), encoding="utf-8")
    if py:
        (run_dir / "program.py").write_text(max(py, key=len), encoding="utf-8")
    return bool(html), bool(py)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("-p", "--prompt", type=int, default=1, choices=sorted(PROMPTS))
    ap.add_argument("-n", type=int, default=1, help="连续许愿几次")
    ap.add_argument("--timeout", type=int, default=300)
    args = ap.parse_args()
    model = os.environ.get("DEEPSEEK_MODEL", "deepseek-chat")
    prompt = PROMPTS[args.prompt]
    print(f"模型：{model}\n愿望：{prompt}\n")
    for i in range(args.n):
        t0 = time.time()
        data = call(prompt, model, args.timeout)
        run_dir = RUNS / f"{time.strftime('%m%d-%H%M%S')}-p{args.prompt}-{i + 1}"
        has_html, has_py = save(run_dir, prompt, data)
        kind = "Python 程序" if has_py else ("HTML 页面" if has_html else "没有代码块")
        print(f"[{i + 1}/{args.n}] {time.time() - t0:.0f}s  交付：{kind}  →  {run_dir}")
        if has_py:
            print(f"    运行：(cd {run_dir} && python3 program.py)")
        if has_html and not has_py:
            print(f"    审计：python3 audit.py {run_dir}/page.html")


if __name__ == "__main__":
    main()
__WISH_EOF__
cat > 'audit.py' <<'__WISH_EOF__'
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
__WISH_EOF__
cat > 'render.py' <<'__WISH_EOF__'
#!/usr/bin/env python3
"""把 input（事实）+ plan（计划）渲染成网页日历。

所有统计都由 plan 算出来，不手写；规则违反的格子标红。
用法：python3 render.py data/input_v1.json data/plan_v1.json [-o web/index.html]
退出码：0 = 没有违规，1 = 有违规（方便 && / || 串联）。
"""
import argparse
import html
import json
import sys
from collections import defaultdict


def load(path):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def check(inp, plan):
    """返回 (violations, bad_cells)。violation 是一句话；bad_cells 是要标红的 (day, slot)。"""
    week = inp["week"]
    slots = {s["name"]: s for s in inp["slot_template"]}
    order = [(d, s) for d in week for s in slots]
    pos = {k: i for i, k in enumerate(order)}
    courses = {c["name"]: c for c in inp["courses"]}
    exam = {n: (c["exam"]["day"], c["exam"]["slot"]) for n, c in courses.items()}
    blocked = {(u["day"], u["slot"]): u["reason"] for u in inp["unavailable"]}
    for n, k in exam.items():
        blocked[k] = f"{n}考试"

    v, bad = [], set()

    def flag(msg, cell=None):
        v.append(msg)
        if cell:
            bad.add(cell)

    cell_hours, cell_courses = defaultdict(float), defaultdict(set)
    day_hours, done = defaultdict(float), defaultdict(float)
    for s in plan["sessions"]:
        k = (s["day"], s["slot"])
        if k not in pos or s["course"] not in courses:
            flag(f"无法识别：{s}")
            continue
        cell_hours[k] += s["hours"]
        cell_courses[k].add(s["course"])
        day_hours[s["day"]] += s["hours"]
        done[(s["course"], s["topic"])] += s["hours"]
        if k in blocked:
            flag(f"{s['day']}{s['slot']}不可用（{blocked[k]}），却排了{s['course']}", k)
        if pos[k] >= pos[exam[s["course"]]]:
            flag(f"{s['course']}在考试之后还在复习（{s['day']}{s['slot']}）", k)

    for k, h in cell_hours.items():
        if h > slots[k[1]]["hours"]:
            flag(f"{k[0]}{k[1]}排了 {h:g}h，超过时段容量 {slots[k[1]]['hours']}h", k)
        if len(cell_courses[k]) > 1:
            flag(f"{k[0]}{k[1]}同时排了 {'、'.join(sorted(cell_courses[k]))}", k)
    for d, h in day_hours.items():
        if h > inp["daily_max_hours"]:
            flag(f"{d}共 {h:g}h，超过每日上限 {inp['daily_max_hours']}h")
            bad.update((d, s) for s in slots if (d, s) in cell_hours)
    for n, c in courses.items():
        free = [k for k in order[:pos[exam[n]]] if k not in blocked]
        if free and n not in cell_courses.get(free[-1], set()):
            flag(f"{n}考前最后一个可用时段（{free[-1][0]}{free[-1][1]}）没有复习{n}", free[-1])
        for topic, need in c["chapters"].items():
            got = done.get((n, topic), 0)
            if abs(got - need) > 1e-9:
                flag(f"{n}·{topic} 需要 {need}h，排了 {got:g}h")
    return v, bad, blocked


COLORS = {"人工智能": "#7c5cc4", "算法设计与分析": "#2f9e6e", "离散数学": "#3b7ddd", "大学英语": "#e08a1e"}

CSS = """
body{font-family:"Noto Sans CJK SC","WenQuanYi Micro Hei",sans-serif;margin:24px;background:#f5f6f8;color:#222}
h1{font-size:26px;margin:0 0 14px}
.stats{display:flex;gap:12px;flex-wrap:wrap;margin-bottom:16px}
.stat{background:#fff;border-radius:10px;padding:10px 16px;border-left:5px solid var(--c);box-shadow:0 1px 4px #0001}
.stat b{font-size:22px;color:var(--c)}
table{border-collapse:separate;border-spacing:6px;width:100%;table-layout:fixed}
th{font-size:16px;padding:6px}
td{background:#fff;border-radius:10px;vertical-align:top;padding:8px;height:84px;border:2px solid #d8eedd}
td.blocked{background:#eceef1;border-color:#eceef1;color:#888}
td.bad{border-color:#e03131;background:#fff0f0}
.rowh{background:none;border:none;font-weight:bold;width:90px;color:#555}
.s{border-left:4px solid var(--c);padding:2px 6px;margin:3px 0;font-size:14px}
.s b{color:var(--c)}
.day{font-size:12px;color:#888;font-weight:normal}
.v{background:#fff;border-radius:10px;padding:10px 16px;margin-top:14px;border-left:5px solid #e03131}
.ok{border-left-color:#2f9e44}
"""


def render(inp, plan, violations, bad, blocked):
    week, slots = inp["week"], inp["slot_template"]
    by_cell = defaultdict(list)
    for s in plan["sessions"]:
        by_cell[(s["day"], s["slot"])].append(s)
    course_h, day_h = defaultdict(float), defaultdict(float)
    for s in plan["sessions"]:
        course_h[s["course"]] += s["hours"]
        day_h[s["day"]] += s["hours"]
    esc = html.escape
    stats = "".join(
        f'<div class="stat" style="--c:{COLORS.get(c["name"], "#555")}">{esc(c["name"])}<br>'
        f'<b>{course_h[c["name"]]:g}h</b> / 需要 {sum(c["chapters"].values())}h</div>'
        for c in inp["courses"])
    head = "".join(f'<th>{d}<br><span class="day">{day_h[d]:g}h</span></th>' for d in week)
    rows = []
    for sl in slots:
        tds = [f'<td class="rowh">{sl["name"]}<br><span class="day">{sl["start"]}–{sl["end"]}</span></td>']
        for d in week:
            k = (d, sl["name"])
            cls = "bad" if k in bad else ("blocked" if k in blocked and not by_cell[k] else "")
            inner = "".join(
                f'<div class="s" style="--c:{COLORS.get(s["course"], "#555")}"><b>{esc(s["course"])}</b> '
                f'{esc(s["topic"])} {s["hours"]:g}h</div>' for s in by_cell[k])
            if k in blocked and not by_cell[k]:
                inner = esc(blocked[k])
            tds.append(f'<td class="{cls}">{inner}</td>')
        rows.append("<tr>" + "".join(tds) + "</tr>")
    vbox = ('<div class="v ok">检查通过：0 条违规</div>' if not violations else
            '<div class="v"><b>违规 %d 条</b><br>%s</div>' % (len(violations), "<br>".join(map(esc, violations))))
    return (f'<!doctype html><html lang="zh-CN"><meta charset="utf-8"><title>复习计划</title>'
            f'<style>{CSS}</style><h1>考前一周复习计划 · 合计 {sum(course_h.values()):g}h</h1>'
            f'<div class="stats">{stats}</div><table><tr><th></th>{head}</tr>{"".join(rows)}</table>{vbox}</html>')


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("input")
    ap.add_argument("plan")
    ap.add_argument("-o", "--out", default="web/index.html")
    a = ap.parse_args()
    inp, plan = load(a.input), load(a.plan)
    violations, bad, blocked = check(inp, plan)
    with open(a.out, "w", encoding="utf-8") as f:
        f.write(render(inp, plan, violations, bad, blocked))
    print(f"已生成 {a.out}")
    for msg in violations:
        print("  ✗", msg)
    print("检查通过" if not violations else f"共 {len(violations)} 条违规")
    sys.exit(1 if violations else 0)


if __name__ == "__main__":
    main()
__WISH_EOF__
cat > 'DEMO.md' <<'__WISH_EOF__'
# 演示命令速查

## 准备
source .env

## A 一句话许愿（建议提前跑好，挑一次存为 act1/mvp.html）
python3 act1/wish.py -p 1        # 基础愿望
python3 act1/wish.py -p 2 -n 3   # 更难的愿望，许 3 次比较
# 交付 Python 程序时：(cd act1/runs/<目录> && python3 program.py)

## B 审计：不信页面统计，重新算
python3 audit.py act1/mvp.html -v

## C 需求变更：周三晚上打球
diff data/input_v1.json data/input_v2.json                                  # 需求只改了一行
python3 render.py data/input_v1.json data/plan_v1.json && xdg-open web/index.html   # 原计划：通过
python3 render.py data/input_v2.json data/plan_v1.json                       # 新需求 + 旧计划：标红
python3 render.py data/input_v2.json data/plan_v2.json                       # 修好计划：通过，统计自动更新
diff data/plan_v1.json data/plan_v2.json                                    # 计划改了什么（本质复杂性）
# 对照：在 MVP 上手改同一个需求，再看 git diff --stat act1/mvp.html（统计要手动同步 = 附带复杂性）
__WISH_EOF__
cat > 'data/golden_input.json' <<'__WISH_EOF__'
{
  "week": ["周一", "周二", "周三", "周四", "周五", "周六", "周日"],
  "slot_template": [
    {"name": "上午", "start": "08:00", "end": "11:00", "hours": 3},
    {"name": "下午", "start": "14:00", "end": "17:00", "hours": 3},
    {"name": "晚上", "start": "19:00", "end": "21:00", "hours": 2}
  ],
  "daily_max_hours": 7,
  "unavailable": [
    {"day": "周一", "slot": "下午", "reason": "上课"},
    {"day": "周三", "slot": "晚上", "reason": "打球"}
  ],
  "courses": [
    {"name": "离散数学", "exam": {"day": "周二", "slot": "下午"},
     "chapters": {"命题逻辑": 2, "集合与关系": 3, "图论": 2}},
    {"name": "人工智能", "exam": {"day": "周四", "slot": "上午"},
     "chapters": {"搜索": 3, "博弈": 2, "贝叶斯网络": 2}},
    {"name": "算法设计与分析", "exam": {"day": "周六", "slot": "下午"},
     "chapters": {"分治": 3, "动态规划": 4, "贪心": 2, "图算法": 3}},
    {"name": "大学英语", "exam": {"day": "周日", "slot": "上午"},
     "chapters": {"阅读": 2, "写作": 2}}
  ]
}
__WISH_EOF__
cat > 'data/input_v1.json' <<'__WISH_EOF__'
{
  "week": ["周一", "周二", "周三", "周四", "周五", "周六", "周日"],
  "slot_template": [
    {"name": "上午", "start": "08:00", "end": "11:00", "hours": 3},
    {"name": "下午", "start": "14:00", "end": "17:00", "hours": 3},
    {"name": "晚上", "start": "19:00", "end": "21:00", "hours": 2}
  ],
  "daily_max_hours": 7,
  "unavailable": [
    {"day": "周一", "slot": "下午", "reason": "上课"}
  ],
  "courses": [
    {"name": "离散数学", "exam": {"day": "周二", "slot": "下午"},
     "chapters": {"命题逻辑": 2, "集合与关系": 3, "图论": 2}},
    {"name": "人工智能", "exam": {"day": "周四", "slot": "上午"},
     "chapters": {"搜索": 3, "博弈": 2, "贝叶斯网络": 2}},
    {"name": "算法设计与分析", "exam": {"day": "周六", "slot": "下午"},
     "chapters": {"分治": 3, "动态规划": 4, "贪心": 2, "图算法": 3}},
    {"name": "大学英语", "exam": {"day": "周日", "slot": "上午"},
     "chapters": {"阅读": 2, "写作": 2}}
  ]
}
__WISH_EOF__
cat > 'data/input_v2.json' <<'__WISH_EOF__'
{
  "week": ["周一", "周二", "周三", "周四", "周五", "周六", "周日"],
  "slot_template": [
    {"name": "上午", "start": "08:00", "end": "11:00", "hours": 3},
    {"name": "下午", "start": "14:00", "end": "17:00", "hours": 3},
    {"name": "晚上", "start": "19:00", "end": "21:00", "hours": 2}
  ],
  "daily_max_hours": 7,
  "unavailable": [
    {"day": "周一", "slot": "下午", "reason": "上课"},
    {"day": "周三", "slot": "晚上", "reason": "打球"}
  ],
  "courses": [
    {"name": "离散数学", "exam": {"day": "周二", "slot": "下午"},
     "chapters": {"命题逻辑": 2, "集合与关系": 3, "图论": 2}},
    {"name": "人工智能", "exam": {"day": "周四", "slot": "上午"},
     "chapters": {"搜索": 3, "博弈": 2, "贝叶斯网络": 2}},
    {"name": "算法设计与分析", "exam": {"day": "周六", "slot": "下午"},
     "chapters": {"分治": 3, "动态规划": 4, "贪心": 2, "图算法": 3}},
    {"name": "大学英语", "exam": {"day": "周日", "slot": "上午"},
     "chapters": {"阅读": 2, "写作": 2}}
  ]
}
__WISH_EOF__
cat > 'data/plan_v1.json' <<'__WISH_EOF__'
{"sessions": [
  {"day": "周一", "slot": "上午", "course": "离散数学", "topic": "命题逻辑", "hours": 2},
  {"day": "周一", "slot": "上午", "course": "离散数学", "topic": "集合与关系", "hours": 1},
  {"day": "周一", "slot": "晚上", "course": "离散数学", "topic": "集合与关系", "hours": 2},
  {"day": "周二", "slot": "上午", "course": "离散数学", "topic": "图论", "hours": 2},
  {"day": "周二", "slot": "晚上", "course": "人工智能", "topic": "搜索", "hours": 2},
  {"day": "周三", "slot": "上午", "course": "人工智能", "topic": "搜索", "hours": 1},
  {"day": "周三", "slot": "上午", "course": "人工智能", "topic": "博弈", "hours": 2},
  {"day": "周三", "slot": "下午", "course": "算法设计与分析", "topic": "分治", "hours": 2},
  {"day": "周三", "slot": "晚上", "course": "人工智能", "topic": "贝叶斯网络", "hours": 2},
  {"day": "周四", "slot": "下午", "course": "算法设计与分析", "topic": "分治", "hours": 1},
  {"day": "周四", "slot": "下午", "course": "算法设计与分析", "topic": "动态规划", "hours": 2},
  {"day": "周四", "slot": "晚上", "course": "算法设计与分析", "topic": "动态规划", "hours": 2},
  {"day": "周五", "slot": "上午", "course": "算法设计与分析", "topic": "贪心", "hours": 2},
  {"day": "周五", "slot": "上午", "course": "算法设计与分析", "topic": "图算法", "hours": 1},
  {"day": "周五", "slot": "下午", "course": "大学英语", "topic": "阅读", "hours": 2},
  {"day": "周六", "slot": "上午", "course": "算法设计与分析", "topic": "图算法", "hours": 2},
  {"day": "周六", "slot": "晚上", "course": "大学英语", "topic": "写作", "hours": 2}
]}
__WISH_EOF__
cat > 'data/plan_v2.json' <<'__WISH_EOF__'
{"sessions": [
  {"day": "周一", "slot": "上午", "course": "离散数学", "topic": "命题逻辑", "hours": 2},
  {"day": "周一", "slot": "上午", "course": "离散数学", "topic": "集合与关系", "hours": 1},
  {"day": "周一", "slot": "晚上", "course": "离散数学", "topic": "集合与关系", "hours": 2},
  {"day": "周二", "slot": "上午", "course": "离散数学", "topic": "图论", "hours": 2},
  {"day": "周二", "slot": "晚上", "course": "人工智能", "topic": "搜索", "hours": 2},
  {"day": "周三", "slot": "上午", "course": "人工智能", "topic": "搜索", "hours": 1},
  {"day": "周三", "slot": "上午", "course": "人工智能", "topic": "博弈", "hours": 2},
  {"day": "周三", "slot": "下午", "course": "人工智能", "topic": "贝叶斯网络", "hours": 2},
  {"day": "周四", "slot": "下午", "course": "算法设计与分析", "topic": "分治", "hours": 1},
  {"day": "周四", "slot": "下午", "course": "算法设计与分析", "topic": "动态规划", "hours": 2},
  {"day": "周四", "slot": "晚上", "course": "算法设计与分析", "topic": "动态规划", "hours": 2},
  {"day": "周五", "slot": "上午", "course": "算法设计与分析", "topic": "贪心", "hours": 2},
  {"day": "周五", "slot": "上午", "course": "算法设计与分析", "topic": "图算法", "hours": 1},
  {"day": "周五", "slot": "下午", "course": "大学英语", "topic": "阅读", "hours": 2},
  {"day": "周五", "slot": "晚上", "course": "算法设计与分析", "topic": "分治", "hours": 2},
  {"day": "周六", "slot": "上午", "course": "算法设计与分析", "topic": "图算法", "hours": 2},
  {"day": "周六", "slot": "晚上", "course": "大学英语", "topic": "写作", "hours": 2}
]}
__WISH_EOF__
chmod +x act1/wish.py audit.py render.py
grep -qx "act1/runs/" .gitignore || echo "act1/runs/" >> .gitignore
echo "安装完成："; ls act1 data; ls *.py DEMO.md
