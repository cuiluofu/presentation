#!/usr/bin/env bash
# 演示控制：每一步先把真实命令打印出来，再执行。用法：./demo.sh <步骤>
cd "$(dirname "$0")"
[ -f .env ] && source .env
run() { printf '\n\033[36;1m$ %s\033[0m\n' "$*"; eval "$@"; }
case "${1:-help}" in
  check)   run 'echo "key: ${DEEPSEEK_API_KEY:0:5}..."'
           run python3 act1/wish.py --models
           run 'python3 render.py data/input_v1.json data/plan_v1.json >/dev/null && echo render-ok'
           run 'ls act1/backup' ;;
  wish)    run python3 act1/wish.py -p 3 --open ;;
  backup)  run python3 act1/wish.py --replay act1/backup --open ;;
  think)   run python3 act1/wish.py --decisions "${2:-act1/latest}" ;;
  facts)   run cat data/input_v1.json ;;
  bad)     run python3 render.py data/input_v1.json data/plan_bad.json ;;
  good)    run python3 render.py data/input_v1.json data/plan_v1.json ;;
  change)  run diff data/input_v1.json data/input_v2.json
           run python3 render.py data/input_v2.json data/plan_v1.json ;;
  fixed)   run python3 render.py data/input_v2.json data/plan_v2.json
           run diff data/plan_v1.json data/plan_v2.json ;;
  page)    run 'xdg-open web/index.html >/dev/null 2>&1 &' ;;
  *)       echo "步骤：check wish backup think facts bad good change fixed page" ;;
esac
