#!/usr/bin/env python3
"""一句话许愿：调用 DeepSeek，实时回显思考链，存档回答，挑出"它替你做的决定"。

常用：
  python3 act1/wish.py --models              # 列出账号可用的模型名
  python3 act1/wish.py -p 3 --open           # 现场许愿（流式显示思考链），完成后打开网页
  python3 act1/wish.py --replay act1/backup  # 备份：按打字速度重放一次存好的运行
  python3 act1/wish.py --decisions act1/backup   # 只看它替你做的决定

模型：环境变量 DEEPSEEK_MODEL，或 -m 指定；默认 deepseek-reasoner。
只用标准库。需要先 source .env。生成的 Python 程序不会自动运行。
"""
import argparse
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request

BASE = "帮我写一个Python程序，给我排期末考前一周的复习计划，四门课：人工智能、算法设计与分析、离散数学、大学英语。结果生成一个网页，用日历的样子显示。"

PROMPTS = {
    1: BASE,
    2: BASE + "顶部要显示每门课的总复习时长和每天的总时长，每门课标出离考试还有几天。周三晚上我要打球，算法设计与分析我最差，多给点时间。",
    3: ("帮我写一个Python程序，给我排期末考前的复习计划。四门课：人工智能、算法设计与分析、离散数学、大学英语。"
        "离散数学下周二就考了，其他几门在后面。我上午有时候要去实验室，周三晚上要打球，周五下午有体育课。"
        "算法我最差，英语基本不用复习但要保持手感。每天别排太满，我晚上效率低。"
        "结果生成一个网页，用日历的样子显示，顶部显示每门课的总时长和每天的总时长，每门课标出离考试还有几天。"),
}

# 思考链里"自作主张"的信号词
DECISION_WORDS = ["假设", "默认", "算了", "就这样", "先这样", "姑且", "暂定", "随便", "不确定", "不清楚",
                  "不知道", "没说", "没有说", "没提", "未指定", "未说明", "猜", "大概", "估计", "应该是",
                  "可能是", "比如设", "就设", "我们设", "设定为", "不妨", "简化"]

API = "https://api.deepseek.com"
HERE = pathlib.Path(__file__).resolve().parent
RUNS = HERE / "runs"
DIM, YEL, RST = "\033[2m", "\033[33;1m", "\033[0m"


def key():
    k = os.environ.get("DEEPSEEK_API_KEY")
    if not k:
        sys.exit("没有 DEEPSEEK_API_KEY，先运行：source .env")
    return k


def request(path, body=None, timeout=60):
    req = urllib.request.Request(API + path, data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": f"Bearer {key()}", "Content-Type": "application/json"})
    return urllib.request.urlopen(req, timeout=timeout)


def list_models():
    with request("/models") as r:
        for m in json.load(r).get("data", []):
            print(m.get("id"))


def stream(prompt, model, think, timeout):
    """流式调用：思考链灰色实时打印，正文只打进度点。返回 (reasoning, content)。"""
    body = {"model": model, "stream": True, "messages": [{"role": "user", "content": prompt}]}
    if think:
        body["thinking"] = {"type": "enabled"}
    try:
        r = request("/chat/completions", body, timeout)
    except urllib.error.HTTPError as e:
        msg = e.read().decode(errors="replace")[:300]
        if think and e.code == 400:
            print(f"（服务端不接受 thinking 参数，去掉后重试：{msg}）")
            return stream(prompt, model, False, timeout)
        sys.exit(f"API 返回 {e.code}：{msg}\n模型名不对的话先运行：python3 act1/wish.py --models")
    except (urllib.error.URLError, TimeoutError) as e:
        sys.exit(f"连不上 API：{e}\n备份方案：python3 act1/wish.py --replay act1/backup")
    reasoning, content, phase = [], [], None
    with r:
        for raw in r:
            line = raw.decode("utf-8", errors="replace").strip()
            if not line.startswith("data:"):
                continue
            data = line[5:].strip()
            if data == "[DONE]":
                break
            delta = json.loads(data)["choices"][0].get("delta", {})
            rc, c = delta.get("reasoning_content"), delta.get("content")
            if rc:
                if phase != "think":
                    print(f"\n── 思考链 ──\n{DIM}", end="")
                    phase = "think"
                reasoning.append(rc)
                print(rc, end="", flush=True)
            if c:
                if phase != "write":
                    print(f"{RST}\n\n── 写代码 ──")
                    phase = "write"
                content.append(c)
                if len(content) % 40 == 0:
                    print("▮", end="", flush=True)
    print(RST)
    return "".join(reasoning), "".join(content)


def decisions(reasoning):
    sents = re.split(r"(?<=[。！？!?\n])", reasoning)
    out, seen = [], set()
    for s in sents:
        s = s.strip()
        if 4 < len(s) < 160 and any(w in s for w in DECISION_WORDS) and s not in seen:
            seen.add(s)
            out.append(s)
    return out


def show_decisions(reasoning, limit=15):
    ds = decisions(reasoning)
    print(f"\n── 它替你做的决定（思考链里找到 {len(ds)} 处，显示前 {min(limit, len(ds))} 处）──")
    for s in ds[:limit]:
        for w in DECISION_WORDS:
            s = s.replace(w, f"{YEL}{w}{RST}")
        print("  ·", s)
    return ds


def blocks(text, lang):
    return re.findall(rf"```{lang}[^\n]*\n(.*?)```", text, flags=re.S | re.I)


def save(run_dir, prompt, model, reasoning, content):
    run_dir.mkdir(parents=True)
    (run_dir / "prompt.txt").write_text(prompt + "\n", encoding="utf-8")
    (run_dir / "model.txt").write_text(model + "\n", encoding="utf-8")
    (run_dir / "response.md").write_text(content, encoding="utf-8")
    (run_dir / "reasoning.md").write_text(reasoning, encoding="utf-8")
    (run_dir / "decisions.txt").write_text("\n".join(decisions(reasoning)) + "\n", encoding="utf-8")
    html, py = blocks(content, "html"), blocks(content, "python")
    if html:
        (run_dir / "page.html").write_text(max(html, key=len), encoding="utf-8")
    if py:
        (run_dir / "program.py").write_text(max(py, key=len), encoding="utf-8")
    return bool(html), bool(py)


def finish(run_dir, has_html, has_py, open_page):
    latest = HERE / "latest"
    if latest.is_symlink() or latest.exists():
        latest.unlink() if latest.is_symlink() else shutil.rmtree(latest)
    latest.symlink_to(run_dir.resolve())
    print(f"\n存档：{run_dir}   （快捷方式 act1/latest）")
    if has_py:
        print(f"交付的是 Python 程序。先看一眼再运行：(cd {run_dir} && python3 program.py)")
    if has_html:
        page = run_dir / "page.html"
        print(f"网页：{page}")
        if open_page:
            subprocess.Popen(["xdg-open" if sys.platform.startswith("linux") else "open", str(page)],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if not has_html and not has_py:
        print("回答里没有代码块，看 response.md")


def replay(run_dir, speed, open_page):
    run_dir = pathlib.Path(run_dir)
    prompt = (run_dir / "prompt.txt").read_text(encoding="utf-8").strip()
    reasoning = (run_dir / "reasoning.md").read_text(encoding="utf-8")
    print(f"愿望：{prompt}\n\n── 思考链 ──\n{DIM}", end="")
    for i in range(0, len(reasoning), 6):
        print(reasoning[i:i + 6], end="", flush=True)
        time.sleep(6 / speed)
    print(f"{RST}\n\n── 写代码 ──")
    for _ in range(30):
        print("▮", end="", flush=True)
        time.sleep(0.05)
    print()
    show_decisions(reasoning)
    page = run_dir / "page.html"
    if page.exists() and open_page:
        subprocess.Popen(["xdg-open" if sys.platform.startswith("linux") else "open", str(page)],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    print(f"\n网页：{page}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("-p", "--prompt", type=int, default=3, choices=sorted(PROMPTS))
    ap.add_argument("-m", "--model", default=os.environ.get("DEEPSEEK_MODEL", "deepseek-reasoner"))
    ap.add_argument("--no-think", action="store_true", help="不发 thinking 参数")
    ap.add_argument("--open", action="store_true", help="完成后用浏览器打开网页")
    ap.add_argument("--timeout", type=int, default=600)
    ap.add_argument("--models", action="store_true", help="列出可用模型")
    ap.add_argument("--replay", metavar="DIR", help="重放一次存好的运行（备份方案）")
    ap.add_argument("--speed", type=float, default=300, help="重放速度，字/秒")
    ap.add_argument("--decisions", metavar="DIR", help="只显示某次运行里它替你做的决定")
    a = ap.parse_args()

    if a.models:
        return list_models()
    if a.replay:
        return replay(a.replay, a.speed, a.open)
    if a.decisions:
        return show_decisions((pathlib.Path(a.decisions) / "reasoning.md").read_text(encoding="utf-8"), 50)

    prompt = PROMPTS[a.prompt]
    print(f"模型：{a.model}\n愿望：{prompt}")
    t0 = time.time()
    reasoning, content = stream(prompt, a.model, not a.no_think, a.timeout)
    print(f"用时 {time.time() - t0:.0f}s，思考 {len(reasoning)} 字，回答 {len(content)} 字")
    if reasoning:
        show_decisions(reasoning)
    else:
        print("（这个模型没有返回思考链。换个模型试试：--models）")
    run_dir = RUNS / f"{time.strftime('%m%d-%H%M%S')}-p{a.prompt}"
    has_html, has_py = save(run_dir, prompt, a.model, reasoning, content)
    finish(run_dir, has_html, has_py, a.open)


if __name__ == "__main__":
    main()
