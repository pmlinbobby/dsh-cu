<div align="center">

<img src="assets/banner.svg" alt="DSH-CU" width="820">

<br>

**让 AI agent 在 macOS 上干活，而不抢你的鼠标。**

[![macOS](https://img.shields.io/badge/platform-macOS%2014%2B-000?logo=apple&logoColor=white)](#)
[![Python](https://img.shields.io/badge/python-3.9%2B-3776ab?logo=python&logoColor=white)](#)
[![MCP](https://img.shields.io/badge/MCP-compatible-5ac8fa)](#-给-agent-调用)
[![License](https://img.shields.io/badge/license-MIT-30d158)](LICENSE)
[![No deps](https://img.shields.io/badge/dependencies-none-8e8e93)](#)

</div>

---

## 一句话

`DSH-CU` 给 AI agent 一套**后台操作系统**：截窗口、按控件、打字、关窗口——**光标不动、焦点不抢、你可以同时干自己的活。**

零依赖：只用 macOS 自带的 CoreGraphics / Accessibility，一个 Python 文件。

---

## 为什么不一样

普通做法用 `CGEventPost` 往系统事件流里丢事件——光标真的会飞过去，你的鼠标被抢走。
`DSH-CU` 用三条更安静的路：

| | 普通做法 | **DSH-CU** |
|---|:---:|:---:|
| 点击 | 全局事件，光标飞走 | `CGEventPostToPid`，**只投给目标进程** |
| 找控件 | 算像素坐标 | `AXPress`，**按名字点** |
| 截图 | 全屏录屏 | `screencapture -l`，**只截目标窗口** |
| 抢焦点 | 会 | **不会** |

> 实测：对计算器连按 `7 7`，屏幕显示 `77`，期间光标坐标 `1078.19, -1016.83` 前后完全一致。

---

## 60 秒上手

```bash
git clone https://github.com/pmlinbobby/dsh-cu.git
cd dsh-cu
./install.sh          # 装到 ~/.local/bin
```

然后授权（一次性）：**系统设置 → 隐私与安全性** → 钩上 **辅助功能** 和 **屏幕录制**（给终端 / 你的 agent 宿主 app）。

```bash
cu apps                              # 看有哪些 app
cu shot out.png --app Antigravity    # 只截它，不切前台
cu press "Quit Antigravity" --app Antigravity   # 按菜单项关应用
cu close --app ChatGPT               # 关窗口（不退应用）
cu click 640 480 --app Antigravity   # 后台点击，光标不动
cu type "只读，不要编辑" --app Antigravity
```

---

## 给 agent 调用

三种接法，任选：

### 1) MCP（推荐，任何 agent 都能用）

```jsonc
// Claude Desktop / Codex / DSH 的 MCP 配置
{
  "mcpServers": {
    "dsh-cu": {
      "command": "python3",
      "args": ["/absolute/path/to/dsh-cu/mcp_server.py"]
    }
  }
}
```

暴露的工具：`cu_apps` `cu_windows` `cu_see` `cu_click` `cu_press` `cu_type` `cu_key` `cu_close` `cu_scroll`。
`cu_see` 直接返回图片，agent 不用自己处理截图文件。

### 2) 命令行

```bash
cu press "Yes, allow this conversation" --app Antigravity
```

### 3) 嵌进 DSH 界面（可选）

`plugin/cu-panel` 是一个 DSH client 插件：右上角一个 170×105 的小窗，只在 CU 干活时出现、空闲 8 秒自动消失。

---

## 命令表

| 命令 | 作用 | 会动光标吗 |
|---|---|:---:|
| `cu apps` | 列出 app / pid | 否 |
| `cu windows [--app X]` | 列出窗口 | 否 |
| `cu shot [path] [--app X]` | 截屏 / 截窗口 | 否 |
| `cu click X Y [--app X]` | 点击（带 `--app` 走后台） | 带 `--app` 时**否** |
| `cu press "文字" --app X` | AX 按名字点 | 否 |
| `cu type "文本" [--app X]` | 输入（中文 OK） | 带 `--app` 时**否** |
| `cu key "cmd+a" [--app X]` | 快捷键 | 带 `--app` 时**否** |
| `cu close --app X` | 关窗口 | 否 |
| `cu scroll N [--app X]` | 滚动 | 带 `--app` 时**否** |
| `cu ax [depth] --app X` | 打印无障碍树（调试） | 否 |
| `cu-monitor --port 8899` | 浏览器实时看窗口 | 否 |

坐标是**逻辑点**：Retina 屏上 1 点 = 2 像素，截图坐标要 ÷2。

---

## 限制（不吹）

- **Electron 应用的 AX 树很浅**：Antigravity / Cursor 这类只能到 `AXWebArea`，网页内容里的按钮点不了，得退回落坐标 `cu click`。
- **最小化的窗口抓不到**（被其他窗口挡住可以）。
- 仅 **macOS 14+**。
- 权限跟着宿主 app 走，不是独立签名的 `.app`（见 Roadmap）。

## 安全

- 每个动作写 `log.jsonl`，可审计：`{"action":"axpress","text":"Quit Antigravity","rc":0}`。
- **删文件、对外发送、付费、改系统权限**这几类不该由 agent 自己批——这是使用约定，工具不替你判断。
- 截图按窗口，不会顺带抓到别的窗口和菜单栏。

---

## Roadmap

- [x] 后台点击 / AX 按名字点 / 按窗口抓帧
- [x] `cu close` 关窗口
- [x] MCP server
- [x] DSH 应用内小窗
- [ ] 打包成 `DSH Computer Use.app`（独立 TCC 条目）
- [ ] 视觉定位（截图 + OCR，按文字点）
- [ ] Windows / Linux 后端

## License

[MIT](LICENSE) © pmlinbobby
