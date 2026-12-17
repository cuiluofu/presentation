#!/usr/bin/env bash
# 环境与代码校验。用法：./verify.sh [ppt-sop 目录]   （在 wish-agent 根目录运行）
# 不改任何文件；render 的输出写到临时目录。
cd "$(dirname "$0")"
PPT="${1:-$HOME/projects/ppt-sop}"
T="talks/2026-12-ai-wish"
pass=0; fail=0; warn=0
ok()   { printf '\033[32m  ✓\033[0m %s\n' "$*"; pass=$((pass+1)); }
bad()  { printf '\033[31m  ✗\033[0m %s\n' "$*"; fail=$((fail+1)); }
note() { printf '\033[33m  !\033[0m %s\n' "$*"; warn=$((warn+1)); }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

echo "== 1. 工具"
python3 -c 'import sys; assert sys.version_info >= (3,9)' && ok "python3 $(python3 -V 2>&1 | cut -d' ' -f2)" || bad "python3 版本太低或不存在"
command -v git >/dev/null && ok "git" || bad "缺 git"
command -v xdg-open >/dev/null && ok "xdg-open（自动开浏览器）" || note "缺 xdg-open：浏览器要手动打开"
command -v code >/dev/null && { code --list-extensions 2>/dev/null | grep -qi marp && ok "VS Code + Marp 插件" || note "VS Code 里没装 Marp 插件"; } || note "没有 code 命令（VS Code）"
command -v codex >/dev/null && ok "codex（彩蛋用）" || note "没有 codex：彩蛋改用 man tar | head -20"

echo "== 2. 仓库文件"
for f in act1/wish.py render.py demo.sh RUNBOOK.md data/input_v1.json data/input_v2.json data/plan_v1.json data/plan_v2.json data/plan_bad.json; do
  [ -f "$f" ] && ok "$f" || bad "缺 $f"
done
[ -x demo.sh ] && ok "demo.sh 可执行" || bad "demo.sh 不可执行：chmod +x demo.sh act1/wish.py render.py"
git ls-files --error-unmatch .env >/dev/null 2>&1 && bad ".env 被 git 跟踪了！" || ok ".env 未进 git"
[ -f .env ] && ok ".env 存在" || bad "缺 .env：见步骤说明"
[ -f act1/backup/page.html ] && [ -f act1/backup/reasoning.md ] && ok "备份 act1/backup 完整" || note "还没有 act1/backup（现场翻车时没有退路）"

echo "== 3. 代码"
python3 -m py_compile act1/wish.py render.py 2>"$tmp/c" && ok "语法检查通过" || bad "语法错误：$(cat "$tmp/c")"
for f in data/*.json; do python3 -m json.tool "$f" >/dev/null 2>&1 || bad "JSON 格式错：$f"; done; ok "JSON 格式"
chk() { # 名称 input plan 期望退出码 期望违规数
  out=$(python3 render.py "data/$2.json" "data/$3.json" -o "$tmp/$1.html" 2>&1); rc=$?
  n=$(printf '%s\n' "$out" | grep -c '✗')
  [ "$rc" = "$4" ] && [ "$n" = "$5" ] && [ -s "$tmp/$1.html" ] && ok "render $1：退出码 $rc，违规 $n 条" || bad "render $1：期望 $4/$5，实际 $rc/$n"
}
chk good  input_v1 plan_v1  0 0
chk bad   input_v1 plan_bad 1 2
chk change input_v2 plan_v1 1 2
chk fixed input_v2 plan_v2  0 0
[ "$(diff data/input_v1.json data/input_v2.json | grep -c '^[<>]')" = 1 ] && ok "input v1→v2 只差一行" || bad "input v1/v2 不是只差一行"
python3 act1/wish.py --help >/dev/null && ok "wish.py 能启动" || bad "wish.py 启动失败"
[ -f act1/backup/reasoning.md ] && { python3 act1/wish.py --decisions act1/backup >/dev/null && ok "备份的决定列表能显示" || bad "--decisions act1/backup 失败"; }

echo "== 4. DeepSeek API"
[ -f .env ] && source .env
if [ -z "${DEEPSEEK_API_KEY:-}" ]; then bad "DEEPSEEK_API_KEY 为空"
else
  models=$(timeout 20 python3 act1/wish.py --models 2>&1) && ok "API 连通，可用模型：$(echo $models)" || bad "API 不通：$models"
  [ -n "${DEEPSEEK_MODEL:-}" ] && ok "DEEPSEEK_MODEL=$DEEPSEEK_MODEL" || note "没设 DEEPSEEK_MODEL，会用默认 deepseek-reasoner"
fi

echo "== 5. 幻灯片（$PPT/$T）"
if [ -d "$PPT/$T" ]; then
  for f in $(grep -o '](img/[^)]*)' "$PPT/$T/slides.md" | sed 's/](//; s/)$//' | sort -u); do
    [ -f "$PPT/$T/$f" ] && ok "$f" || { [ "$f" = img/mvp.png ] && note "缺 img/mvp.png（现场生成后截图）" || bad "缺 $f"; }
  done
  web=$(grep -c '](https://commons.wikimedia.org' "$PPT/$T/slides.md")
  [ "$web" = 0 ] && ok "网图都已本地化" || note "还有 $web 处网图引用（没 fetch 的话放映要联网）"
  link=$(grep -o 'file://[^)]*' "$PPT/$T/slides.md" | head -1); p="${link#file://}"
  case "$p" in "$PWD"/*) ok "备份链接路径对得上：$p";; *) bad "备份链接指向 $p，与当前目录 $PWD 不符";; esac
else
  note "没找到 $PPT/$T，跳过（用法：./verify.sh <ppt-sop 目录>）"
fi

echo; echo "通过 $pass 项，警告 $warn 项，失败 $fail 项"
[ "$fail" = 0 ]
