#!/bin/bash
# DSH-CU 安装：把 cu / cu-monitor 装到 ~/.local/bin
set -e
SRC="$(cd "$(dirname "$0")" && pwd)"
DEST="${PREFIX:-$HOME/.local/bin}"
mkdir -p "$DEST"

install -m 755 "$SRC/cu" "$DEST/cu"
cat > "$DEST/cu-monitor" <<WRAP
#!/bin/bash
exec python3 "$SRC/monitor.py" "\$@"
WRAP
chmod 755 "$DEST/cu-monitor"

cat > "$DEST/dsh-cu-mcp" <<WRAP
#!/bin/bash
exec python3 "$SRC/mcp_server.py" "\$@"
WRAP
chmod 755 "$DEST/dsh-cu-mcp"

echo "已安装到 $DEST：cu, cu-monitor, dsh-cu-mcp"
echo
echo "下一步（只做一次）："
echo "  系统设置 → 隐私与安全性 → 辅助功能  → 勾选你的终端 / DeepSeek Harness"
echo "  系统设置 → 隐私与安全性 → 屏幕录制 → 勾选同上"
echo
echo "验证： cu apps"
