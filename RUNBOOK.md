# 汇报手册：From a Wish to Working Software

12 月 18 日，约 25 分钟。所有命令都在 `~/projects/wish-agent` 下运行。
`./demo.sh <步骤>` 会先打印真实命令，再执行；台下能看到你在敲什么。

---

## 一、今晚准备（约 1 小时）

### T1 安装并确认环境
```bash
cd ~/projects/wish-agent && bash install_v2.sh
./demo.sh check
```
看三处：key 前缀正常；`--models` 列出了模型名；`render-ok`。
最后那行 `ls act1/backup` 报错是正常的，T3 才生成备份。

### T2 选模型（关键）
`--models` 列出的名字里，挑一个**会返回思考链**的。依次试：
```bash
python3 act1/wish.py -p 1 -m deepseek-reasoner     # 先试旧名字
python3 act1/wish.py -p 1 -m <列表里的名字>          # 不行就换
```
屏幕上出现灰色的"── 思考链 ──"就说明可以。把可用的名字写进 `.env`：
```bash
echo 'export DEEPSEEK_MODEL=<可用的名字>' >> .env && source .env
```

### T3 正式许愿 2～3 次，挑一份做备份
```bash
./demo.sh wish            # 每次 1～3 分钟，思考链实时滚动
```
每次跑完看三样东西，用来挑最适合讲的那一次：
1. 底部"它替你做的决定"：`假设`、`默认`、`算了` 出现得越多越好讲
2. 网页上：考试日期是不是它编的？考完的科目还在不在复习？周五下午体育课避开了吗？
3. 交付的是 HTML 还是 Python 程序

挑中的那次存为备份（`-L` 会把快捷方式解开，复制真实文件）：
```bash
cp -rL act1/latest act1/backup
./demo.sh think act1/backup          # 确认决定列表能显示
git add act1/backup && git commit -qm "备份：现场许愿的存档" && git push
```
顺便给备份页面截一张图，放进 PPT 当最后一道保险。

### T4 把检查器那几步练一遍
```bash
./demo.sh page      # 浏览器打开 web/index.html，之后每步只按 F5
./demo.sh bad       # 标红 2 处 → F5
./demo.sh good      # 通过 → F5
./demo.sh change    # diff 只差一行；标红 2 处 → F5
./demo.sh fixed     # 通过；diff 显示计划改了哪几行 → F5
```

### T5 PPT 加演示页（见第四节），导出 HTML

### T6 计时彩排一遍，超时就砍第 5 节的口播

---

## 二、上台前 15 分钟

| # | 做什么 | 怎么做 |
|---|---|---|
| B1 | 接投影，调成镜像 | 设置 → 显示器 → 镜像；打不开就按 Super+P |
| B2 | 联网，确认 API 通 | `./demo.sh check`；校园网不行就开手机热点 |
| B3 | 终端字号放大 | gnome-terminal 里按 Ctrl+Shift+= 四五次，确认最后一排能看清 |
| B4 | 摆好三个窗口 | ① 浏览器：PPT（F11 全屏）+ 一个 `web/index.html` 标签页；② 终端；③ VS Code 打开本仓库 |
| B5 | 浏览器字号 | 在网页上按 Ctrl+= 放大到 125%～150% |

窗口切换用 Alt+Tab；浏览器标签页切换用 Ctrl+Tab。

---

## 三、台上流程

| 节 | 时长 | 说什么（一句话） | 做什么 | 翻车时 |
|---|---|---|---|---|
| 1 致谢 | 1' | 内容来自蒋炎岩老师《生成式软件工程》 | PPT | — |
| 2 许个愿 | 4' | "我就像平时一样，随口许个愿" | 切到终端：`./demo.sh wish`。思考链滚动期间，在 PPT 上念一遍 prompt，指出里面的模糊处：其他几门哪天考？哪几天去实验室？"别排太满"是几小时？ | 3 分钟还没出结果，或者报错：Ctrl+C，然后 `./demo.sh backup`，并说明"这是昨晚同一个愿望的存档" |
| 3 完成了？ | 3' | "看起来像那么回事" → 大问号 | 浏览器自动打开页面。指出：考试日期从哪来的？考完的科目还在复习吗？周五下午排课了吗？ | 页面打不开：VS Code 里打开 `act1/latest/page.html`，或者切到 PPT 截图 |
| 4 它替你做了决定 | 3' | "这些地方它本该问我" | 终端里已经打印了"它替你做的决定"，念两三条黄色高亮的。想展开就在 VS Code 打开 `act1/latest/reasoning.md`，Ctrl+F 搜"算了" | `./demo.sh think act1/backup` |
| 5 两道鸿沟 | 3' | 意图→规格：它替你做决定；规格→实现：它定的规则自己都没遵守 | PPT | — |
| 6 把事实写下来 | 2' | 已决定的写成数据，没决定的去问人 | `./demo.sh facts` | 用 PPT 上的截图 |
| 7 检查器 | 3' | 规格要能被代码检查，不靠肉眼 | `./demo.sh bad` → F5，红格出现；`./demo.sh good` → F5，全绿 | — |
| 8 需求变更 | 4' | "需求改一处，系统要改几处？" | `./demo.sh change` → F5，标红；`./demo.sh fixed` → F5，变绿。指着 diff 讲：计划要重排，这是本质复杂性；统计不用手动同步，附带复杂性被消掉了 | — |
| 9 收尾 | 1' | 代码越便宜，越要在少数关键决定上花时间 | PPT | — |

**念 prompt 时可以点出的隐含约束**（台下自己就能发现）：
- 离散数学"下周二"考：今天是哪天？
- "其他几门在后面"：具体哪天？
- "上午有时候去实验室"：哪几天？
- "别排太满""晚上效率低"：每天几小时？晚上排不排？
- 没说出口的：考完的科目就不用再复习了

---

## 四、PPT 怎么配合

在 index.md 的演示页里，把命令写成代码块，台下能跟着看。再加一个本地链接作保险：

```markdown
## 许个愿吧！

- 我就像平时一样，随口许个愿
` ` `bash
./demo.sh wish
` ` `
- [打开备份页面](file:///home/franklin/projects/wish-agent/act1/backup/page.html)
```
（上面的三个反引号之间去掉空格。用户名和路径换成你自己的，用 `pwd` 查。）

导出 HTML 后，点一下 `file://` 链接，确认能打开。有些浏览器会拦截，拦截了就别依赖它，直接 Alt+Tab 切窗口。

---

## 五、翻车总表

| 现象 | 处理 |
|---|---|
| API 报 401 | key 错了：`source .env`，再跑 `./demo.sh check` |
| API 报 400，提示模型名不对 | `./demo.sh check` 看可用模型，`-m` 换一个 |
| 只出正文，没有思考链 | 模型不支持思考；台上直接 `./demo.sh backup` |
| 交付的是 Python 程序 | `(cd act1/latest && python3 program.py)`，生成的网页在那个目录里 |
| 网络断了 | 开手机热点；还不行就 `./demo.sh backup` |
| 浏览器没自动打开 | `xdg-open act1/latest/page.html` |
| 投影看不清 | Ctrl+Shift+= 放大终端字号，Ctrl+= 放大网页 |
