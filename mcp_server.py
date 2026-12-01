#!/usr/bin/env python3
"""DSH-CU MCP server —— 把 cu 的能力暴露成 MCP 工具，任何 agent 都能调用。

传输：stdio，newline-delimited JSON-RPC 2.0（MCP 2024-11-05 规范）

工具：
  cu_apps            列出有窗口的 app 和 pid
  cu_windows         列出窗口
  cu_see             截屏（给 app 时只截那个窗口），返回图片
  cu_click           点击（给 app 时后台点击，不动光标）
  cu_press           按 AX 名字点控件
  cu_type            输入文本（给 app 时后台输入）
  cu_key             快捷键
  cu_close           关窗口
  cu_scroll          滚动
"""
import base64, json, os, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
CU = os.path.join(HERE, 'cu')
SERVER = {'name': 'dsh-cu', 'version': '0.1.0'}

TOOLS = [
    {
        'name': 'cu_apps',
        'description': '列出当前有窗口的 macOS 应用和 pid。',
        'inputSchema': {'type': 'object', 'properties': {}},
    },
    {
        'name': 'cu_windows',
        'description': '列出屏幕上的窗口（id、应用名、标题）。',
        'inputSchema': {
            'type': 'object',
            'properties': {'app': {'type': 'string', 'description': '只看这个 app 的窗口（模糊匹配）'}},
        },
    },
    {
        'name': 'cu_see',
        'description': '截屏并返回图片。传 app 时只截那个窗口（被其他窗口挡住也能截，不会切到前台）。',
        'inputSchema': {
            'type': 'object',
            'properties': {
                'app': {'type': 'string', 'description': '应用名，如 Antigravity；不传则截全屏'},
                'path': {'type': 'string', 'description': '保存路径，默认 /tmp/cu-mcp-shot.png'},
            },
        },
    },
    {
        'name': 'cu_click',
        'description': '点击坐标。传 app 时用 CGEventPostToPid 后台点击：系统光标不动、不抢焦点。',
        'inputSchema': {
            'type': 'object',
            'properties': {
                'x': {'type': 'number'},
                'y': {'type': 'number'},
                'app': {'type': 'string'},
                'right': {'type': 'boolean', 'description': '右键'},
            },
            'required': ['x', 'y'],
        },
    },
    {
        'name': 'cu_press',
        'description': '通过无障碍(AX)按名字点控件（最干净，不动鼠标）。适合原生 app；Electron 应用可能只暴露到网页区域。',
        'inputSchema': {
            'type': 'object',
            'properties': {
                'text': {'type': 'string', 'description': '控件标题/描述，如 "Quit Antigravity"'},
                'app': {'type': 'string'},
            },
            'required': ['text', 'app'],
        },
    },
    {
        'name': 'cu_type',
        'description': '输入文本（支持中文）。传 app 时投给该进程，不抢焦点。',
        'inputSchema': {
            'type': 'object',
            'properties': {'text': {'type': 'string'}, 'app': {'type': 'string'}},
            'required': ['text'],
        },
    },
    {
        'name': 'cu_key',
        'description': '按快捷键，如 "cmd+a"、"enter"、"esc"。',
        'inputSchema': {
            'type': 'object',
            'properties': {'combo': {'type': 'string'}, 'app': {'type': 'string'}},
            'required': ['combo'],
        },
    },
    {
        'name': 'cu_close',
        'description': '关闭某个 app 的窗口（不是退出应用）。',
        'inputSchema': {
            'type': 'object',
            'properties': {'app': {'type': 'string'}},
            'required': ['app'],
        },
    },
    {
        'name': 'cu_scroll',
        'description': '滚动，正数向下。',
        'inputSchema': {
            'type': 'object',
            'properties': {'n': {'type': 'number'}, 'app': {'type': 'string'}},
            'required': ['n'],
        },
    },
]


def run_cu(args):
    proc = subprocess.run([sys.executable, CU] + args, capture_output=True, text=True, timeout=30)
    return proc.returncode, proc.stdout.strip(), proc.stderr.strip()


def call_tool(name, a):
    app = a.get('app')
    app_args = ['--app', app] if app else []

    if name == 'cu_apps':
        rc, out, err = run_cu(['apps'])
        return text(out or err)
    if name == 'cu_windows':
        rc, out, err = run_cu(['windows'] + app_args)
        return text(out or err)
    if name == 'cu_see':
        path = a.get('path') or '/tmp/cu-mcp-shot.png'
        rc, out, err = run_cu(['shot', path] + app_args)
        if rc != 0:
            return text(err or 'capture failed')
        with open(path, 'rb') as f:
            data = base64.b64encode(f.read()).decode()
        return [{'type': 'image', 'data': data, 'mimeType': 'image/png'},
                {'type': 'text', 'text': 'saved: ' + path}]
    if name == 'cu_click':
        args = ['click', str(a['x']), str(a['y'])] + app_args
        if a.get('right'):
            args.append('--right')
        rc, out, err = run_cu(args)
        return text(out or err or f"clicked {a['x']},{a['y']}")
    if name == 'cu_press':
        rc, out, err = run_cu(['press', a['text'], '--app', a['app']])
        return text(out or err)
    if name == 'cu_type':
        rc, out, err = run_cu(['type', a['text']] + app_args)
        return text(out or err or 'typed')
    if name == 'cu_key':
        rc, out, err = run_cu(['key', a['combo']] + app_args)
        return text(out or err or 'pressed ' + a['combo'])
    if name == 'cu_close':
        rc, out, err = run_cu(['close', '--app', a['app']])
        return text(out or err)
    if name == 'cu_scroll':
        rc, out, err = run_cu(['scroll', str(a['n'])] + app_args)
        return text(out or err or 'scrolled')
    return text('unknown tool: ' + name)


def text(t):
    return [{'type': 'text', 'text': str(t)[:4000]}]


def handle(msg):
    method = msg.get('method')
    mid = msg.get('id')
    if method == 'initialize':
        return {
            'jsonrpc': '2.0', 'id': mid,
            'result': {
                'protocolVersion': '2024-11-05',
                'capabilities': {'tools': {}},
                'serverInfo': SERVER,
            },
        }
    if method == 'tools/list':
        return {'jsonrpc': '2.0', 'id': mid, 'result': {'tools': TOOLS}}
    if method == 'tools/call':
        params = msg.get('params') or {}
        try:
            content = call_tool(params.get('name'), params.get('arguments') or {})
        except Exception as e:  # noqa: BLE001
            return {'jsonrpc': '2.0', 'id': mid,
                    'result': {'isError': True, 'content': text(f'error: {e}')}}
        return {'jsonrpc': '2.0', 'id': mid, 'result': {'content': content}}
    if mid is None:
        return None  # notification
    return {'jsonrpc': '2.0', 'id': mid,
            'error': {'code': -32601, 'message': 'method not found: %s' % method}}


def main():
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except Exception:
            continue
        out = handle(msg)
        if out is not None:
            sys.stdout.write(json.dumps(out, ensure_ascii=False) + '\n')
            sys.stdout.flush()


if __name__ == '__main__':
    main()
