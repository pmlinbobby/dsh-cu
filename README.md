# DSH-CU · DSH Computer Use

> 给 AI agent 用的 macOS 计算机操作层：**看窗口、点按钮、打字——全程不动你的鼠标。**
> macOS computer control for AI agents: window capture, accessibility clicks, typed text — without touching your cursor.

`DSH-CU` 是在 [DeepSeek Harness](https://deepseek.com) 里长出来的一套实验性工具，目标是把「agent 操作系统」做成不打扰人的后台能力：你在前台干你的活，它在后台点它要点的东西。

---

## 为什么和别的方案不一样

| | 普通做法（`CGEventPost`） | DSH-CU |
|---|---|---|
| 点击 | 系统光标真的飞过去 | `CGEventPostToPid`，事件只投给目标进程 |
| 光标 | 被抢走 | **一动不动** |
| 焦点 | 目标窗口被拉到前面 | 不抢 |
| 截图 | 全屏录屏 | 按窗口抓，**被挡住也能抓** |

实测：对计算器按 AX 连点 `7` `8` `9`，屏幕显示 `789`，期间光标坐标 `1323.19, 343.82` 前后完全一致。

## 三层机制

1. **AX（无障碍接口）** — 找到控件直接 `AXPress`，不产生鼠标事件。最干净，原生 app 首选。
2. **`CGEventPostToPid`** — 把事件投进目标进程队列，事件自带坐标，系统光标不动。
3. **按窗口截图** — `CGWindowList` 找窗口 id → `screencapture -l <id>`，只抓那一个窗口。

## 安装

```bash
git clone https://github.com/pmlinbobby/dsh-cu.git
cd dsh-cu
./install.sh            # 装到 ~/.local/bin
```

然后给**运行命令的那个 app**（终端 / DeepSeek Harness）授权：

- 系统设置 → 隐私与安全性 → **辅助功能** → 勾选
- 系统设置 → 隐私与安全性 → **屏幕录制** → 勾选

## 用法

```bash
cu apps                                # 有哪些 app 开着、pid 多少
cu windows --app Antigravity           # 它的窗口 id/标题
cu shot out.png --app Antigravity      # 只截它那个窗口（被挡住也行）

# 后台点击：不动光标
cu click 640 480 --app Antigravity

# 后台按名字点控件（最干净）
cu press "Yes, allow this conversation" --app Antigravity
cu press "7" --app 计算器

# 关窗口（不是退应用）
cu close --app ChatGPT

# 后台打字
cu type "只读，不要编辑文档" --app Antigravity

# 快捷键
cu key "cmd+a" --app Antigravity

# 看无障碍树（调试用）
cu ax 8 --app 计算器
```

**坐标是逻辑点**：Retina 屏上 `1 点 = 2 像素`，截图里的坐标要除以 2。

### 小监控窗

```bash
python3 monitor.py --port 8899          # 打开 http://127.0.0.1:8899/
python3 monitor.py --port 8899 --app Antigravity
```

浏览器里实时看某个窗口（700ms 一帧、可暂停、可切窗口），跟 Codex 的 computer use 是一个思路：**只抓目标窗口，不抢鼠标、不切 Space。**

## 限制（说清楚，不吹）

- **Electron 应用的 AX 树很浅**：Antigravity / Cursor 这类，AX 只能到 `AXWebArea`，网页内容那层要点不了，得退回落坐标点 `cu click`。
- **最小化的窗口抓不到**：窗口必须还在（被别的窗口挡住可以）。
- 只支持 **macOS 14+**。
- 权限跟着宿主 app 走，不是独立签名 app；要独立 appearance 和独立授权，得打包成 `.app`（见 Roadmap）。

## 安全

- 每次动作写 `log.jsonl`，事后可查。
- 只读、可回滚的动作放手做；**删文件、对外发送、付费、改系统权限**这几类，agent 不该自己批——这条是使用约定，工具不替你判断。
- 截图是**按窗口**的：抓哪算哪，不会顺带抓到别的窗口和菜单栏。

## Roadmap

- [x] 后台点击 / AX 按名字点 / 按窗口抓帧
- [x] 浏览器版小监控窗
- [x] DSH 面板里的原生小窗（client plugin `plugin/cu-panel`）
- [ ] 打包成 `DSH Computer Use.app`（独立 TCC 条目）
- [ ] 视觉定位：截图 + OCR，按文字点
- [ ] Windows / Linux 后端

## License

MIT

## 应用内小窗（in-app panel）

`plugin/cu-panel` 是一个 DSH client 插件：把监控小窗挂在 **DSH 界面右上角**，
只在 `cu` 正在操作时出现，空闲 8 秒自动消失。不是桌面浮窗，不挡别的 app。

安装（把插件链进 DSH profile）：

```bash
# 1) 链接插件目录（路径改成你的 clone 位置）
ln -s "$PWD/plugin/cu-panel" ~/.dsh/profiles/desktop/node_modules/@local/cu-panel

# 2) profile package.json 里加两行
#    dependencies:  "@local/cu-panel": "link:<你的 clone 路径>/plugin/cu-panel"
#    dsh.profile.bundles: 追加 "@local/cu-panel"

# 3) 重启 DSH（界面右上角出现小窗）
```

面板从本地服务取数：`GET /status`（是否在操作）、`GET /frame?wid=`（画面帧）。
`cu` 每次动作都会写状态并自动拉起这个服务，所以不需要你手动开。
