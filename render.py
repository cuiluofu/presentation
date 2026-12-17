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
