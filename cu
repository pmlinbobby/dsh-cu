#!/usr/bin/env python3
"""dsh-cu · macOS Computer Use 命令行（后台模式：不动你的鼠标）

核心区别：
  - 全局模式（默认）：CGEventPost —— 光标真的会跑
  - 后台模式（--app X）：CGEventPostToPid + AX —— 事件只投给目标进程，光标不动、焦点不抢

用法：
  cu apps                              列出有窗口的 app 和 pid
  cu windows [--app 名字]               列出窗口（id/标题）
  cu shot [路径] [--app 名字]           截屏；带 --app 时只截那个窗口（被挡住也能截）
  cu pos / move X Y                    光标位置 / 移动光标（全局）
  cu click X Y [--right] [--app 名字]   点击；带 --app 时不动光标
  cu dclick X Y [--app 名字]
  cu drag X1 Y1 X2 Y2
  cu type "文本" [--app 名字]           输入；带 --app 时投给目标进程
  cu key "cmd+a" [--app 名字]
  cu scroll N [--app 名字]
  cu ax [深度] [--app 名字]             打印无障碍树
  cu press "按钮文字" [--app 名字]      按 AX 名字点控件（最干净，不动鼠标）

坐标是逻辑点（Retina 屏 1 点 = 2 像素）：截图坐标 / 2。
所有动作写到同目录 log.jsonl。
"""
import ctypes, json, os, subprocess, sys, time

CF = ctypes.CDLL('/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation')
CG = ctypes.CDLL('/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics')
AX = ctypes.CDLL('/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices')
AS = ctypes.CDLL('/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices')

for f, res, args in [
    (CF.CFArrayGetCount, ctypes.c_long, [ctypes.c_void_p]),
    (CF.CFArrayGetValueAtIndex, ctypes.c_void_p, [ctypes.c_void_p, ctypes.c_long]),
    (CF.CFDictionaryGetValue, ctypes.c_void_p, [ctypes.c_void_p, ctypes.c_void_p]),
    (CF.CFStringCreateWithCString, ctypes.c_void_p, [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_uint32]),
    (CF.CFStringGetCString, ctypes.c_bool, [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_long, ctypes.c_uint32]),
    (CF.CFNumberGetValue, ctypes.c_bool, [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]),
    (CF.CFGetTypeID, ctypes.c_ulong, [ctypes.c_void_p]),
    (CF.CFStringGetTypeID, ctypes.c_ulong, []),
]:
    f.restype, f.argtypes = res, args

AS.AXUIElementCreateApplication.restype = ctypes.c_void_p
AS.AXUIElementCreateApplication.argtypes = [ctypes.c_int]
AS.AXUIElementCopyAttributeValue.restype = ctypes.c_int
AS.AXUIElementCopyAttributeValue.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.POINTER(ctypes.c_void_p)]
AS.AXUIElementPerformAction.restype = ctypes.c_int
AS.AXUIElementPerformAction.argtypes = [ctypes.c_void_p, ctypes.c_void_p]

CG.CGWindowListCopyWindowInfo.restype = ctypes.c_void_p
CG.CGWindowListCopyWindowInfo.argtypes = [ctypes.c_uint32, ctypes.c_uint32]
CG.CGEventCreate.restype = ctypes.c_void_p
CG.CGEventCreate.argtypes = [ctypes.c_void_p]
CG.CGEventPost.argtypes = [ctypes.c_int32, ctypes.c_void_p]
CG.CGEventPostToPid.restype = ctypes.c_int
CG.CGEventPostToPid.argtypes = [ctypes.c_int, ctypes.c_void_p]
CG.CGEventSetFlags.argtypes = [ctypes.c_void_p, ctypes.c_uint64]
CG.CGEventCreateScrollWheelEvent.restype = ctypes.c_void_p
CG.CGEventCreateScrollWheelEvent.argtypes = [ctypes.c_void_p, ctypes.c_int32, ctypes.c_int32, ctypes.c_int32]


class CGPoint(ctypes.Structure):
    _fields_ = [('x', ctypes.c_double), ('y', ctypes.c_double)]


CG.CGEventCreateMouseEvent.restype = ctypes.c_void_p
CG.CGEventCreateMouseEvent.argtypes = [ctypes.c_void_p, ctypes.c_int32, CGPoint, ctypes.c_int32]
CG.CGEventCreateKeyboardEvent.restype = ctypes.c_void_p
CG.CGEventCreateKeyboardEvent.argtypes = [ctypes.c_void_p, ctypes.c_uint16, ctypes.c_bool]
CG.CGEventKeyboardSetUnicodeString.argtypes = [ctypes.c_void_p, ctypes.c_long, ctypes.c_void_p]
CG.CGWarpMouseCursorPosition.restype = ctypes.c_int
CG.CGWarpMouseCursorPosition.argtypes = [CGPoint]
CG.CGEventGetLocation.restype = CGPoint
CG.CGEventGetLocation.argtypes = [ctypes.c_void_p]

LOG = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'log.jsonl')
STATE = '/tmp/cu-watch/state.json'
MONITOR_PORT = int(os.environ.get('DSH_CU_PORT', '8899'))
HERE = os.path.dirname(os.path.abspath(__file__))
MOUSE = {'leftDown': 1, 'leftUp': 2, 'rightDown': 3, 'rightUp': 4, 'move': 5, 'drag': 6}
KEYS = {
    'enter': 36, 'return': 36, 'tab': 48, 'space': 49, 'esc': 53, 'escape': 53,
    'backspace': 51, 'delete': 117, 'up': 126, 'down': 125, 'left': 123, 'right': 124,
    'home': 115, 'end': 119, 'pageup': 116, 'pagedown': 121,
    'cmd': 55, 'shift': 56, 'option': 58, 'ctrl': 59,
    'a': 0, 'c': 8, 'v': 9, 'x': 7, 'z': 6, 's': 1, 'f': 3, 'q': 12, 'w': 13,
}
FLAGS = {'cmd': 1 << 20, 'shift': 1 << 17, 'option': 1 << 19, 'ctrl': 1 << 18}


def _s(x):
    return CF.CFStringCreateWithCString(None, x.encode(), 0x08000100)


def _cstr(v, size=512):
    if not v:
        return ''
    if CF.CFGetTypeID(v) != CF.CFStringGetTypeID():
        return ''
    buf = ctypes.create_string_buffer(size)
    return buf.value.decode('utf-8', 'replace') if CF.CFStringGetCString(v, buf, size, 0x08000100) else ''


def _num(v, kind=4):
    if not v:
        return 0
    n = ctypes.c_int64()
    CF.CFNumberGetValue(v, kind, ctypes.byref(n))
    return int(n.value)


def log(**kw):
    kw['t'] = time.strftime('%Y-%m-%d %H:%M:%S')
    try:
        with open(LOG, 'a', encoding='utf-8') as f:
            f.write(json.dumps(kw, ensure_ascii=False) + '\n')
    except Exception:
        pass


def ensure_monitor():
    # 保证本地监控服务在跑（面板靠它拿状态和帧）
    import socket
    try:
        with socket.create_connection(('127.0.0.1', MONITOR_PORT), timeout=0.2):
            return
    except OSError:
        pass
    try:
        subprocess.Popen(
            [sys.executable, os.path.join(HERE, 'monitor.py'), '--port', str(MONITOR_PORT)],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
    except Exception:
        pass


def notify(app=None, pid=None, title=''):
    """告诉面板：CU 正在操作哪个窗口（写状态文件 + 确保服务在跑）。"""
    os.makedirs('/tmp/cu-watch', exist_ok=True)
    wid = None
    if pid is not None:
        for w in windows():
            if w['pid'] == int(pid):
                wid = w['id']
                title = w['title'] or title
                break
    st = {'ts': time.time(), 'app': app or '', 'pid': pid, 'wid': wid, 'title': title}
    try:
        with open(STATE, 'w', encoding='utf-8') as f:
            json.dump(st, f, ensure_ascii=False)
    except Exception:
        pass
    ensure_monitor()
    try:
        subprocess.run(['screencapture', '-l', str(wid), '-x', '-t', 'jpg', '-o',
                        '/tmp/cu-watch/frame.png'], capture_output=True, timeout=3)
    except Exception:
        pass


def windows():
    arr = CG.CGWindowListCopyWindowInfo(1 | 16, 0)
    out = []
    for i in range(CF.CFArrayGetCount(arr)):
        d = CF.CFArrayGetValueAtIndex(arr, i)
        if _num(CF.CFDictionaryGetValue(d, _s('kCGWindowLayer'))) != 0:
            continue
        out.append({
            'id': _num(CF.CFDictionaryGetValue(d, _s('kCGWindowNumber'))),
            'pid': _num(CF.CFDictionaryGetValue(d, _s('kCGWindowOwnerPID'))),
            'app': _cstr(CF.CFDictionaryGetValue(d, _s('kCGWindowOwnerName'))),
            'title': _cstr(CF.CFDictionaryGetValue(d, _s('kCGWindowName'))),
        })
    return out


def pid_of(app):
    for w in windows():
        if app.lower() in w['app'].lower():
            return w['pid'], w['app']
    raise SystemExit(f'找不到 app: {app}（先跑 cu apps 看看）')


def post(ev, pid=None):
    if pid:
        CG.CGEventPostToPid(int(pid), ev)
    else:
        CG.CGEventPost(0, ev)


def mouse(kind, x, y, button=0, pid=None):
    post(CG.CGEventCreateMouseEvent(None, MOUSE[kind], CGPoint(float(x), float(y)), button), pid)


def click(x, y, right=False, pid=None):
    down, up = ('rightDown', 'rightUp') if right else ('leftDown', 'leftUp')
    b = 1 if right else 0
    if pid:
        mouse('leftDown' if not right else 'rightDown', x, y, b, pid)
        time.sleep(0.04)
        mouse('leftUp' if not right else 'rightUp', x, y, b, pid)
    else:
        CG.CGWarpMouseCursorPosition(CGPoint(float(x), float(y)))
        time.sleep(0.08)
        mouse(down, x, y, b)
        time.sleep(0.05)
        mouse(up, x, y, b)
    log(action='click', x=x, y=y, right=right, pid=pid)


def type_text(text, pid=None):
    buf = ctypes.create_string_buffer(text.encode('utf-16-le'))
    for down in (True, False):
        ev = CG.CGEventCreateKeyboardEvent(None, 0, down)
        CG.CGEventKeyboardSetUnicodeString(ev, ctypes.c_long(len(text)), ctypes.addressof(buf))
        post(ev, pid)
        time.sleep(0.02)
    log(action='type', text=text, pid=pid)


def press(combo, pid=None):
    parts = [p.strip().lower() for p in combo.split('+')]
    flags = 0
    for p in parts[:-1]:
        flags |= FLAGS.get(p, 0)
    code = KEYS.get(parts[-1])
    if code is None:
        raise SystemExit(f'未知按键: {parts[-1]}')
    for down in (True, False):
        ev = CG.CGEventCreateKeyboardEvent(None, code, down)
        CG.CGEventSetFlags(ev, flags)
        post(ev, pid)
        time.sleep(0.03)
    log(action='key', combo=combo, pid=pid)


def scroll(n, pid=None):
    post(CG.CGEventCreateScrollWheelEvent(None, 1, 1, int(n)), pid)
    log(action='scroll', n=n, pid=pid)


def shot(path='/tmp/cu-shot.png', app=None):
    if app:
        pid, name = pid_of(app)
        cands = [w for w in windows() if w['pid'] == pid]
        if not cands:
            raise SystemExit(f'{name} 没有可见窗口')
        wid = cands[0]['id']
        subprocess.run(['screencapture', '-l', str(wid), '-x', '-t', 'png', '-o', path], check=True)
        log(action='shot', path=path, window=wid, app=name)
        notify(app=name, pid=pid)
    else:
        subprocess.run(['screencapture', '-x', '-t', 'png', path], check=True)
        log(action='shot', path=path)
    print(path)


def pos():
    p = CG.CGEventGetLocation(CG.CGEventCreate(None))
    print(f'{p.x} {p.y}')


def attr(el, name):
    out = ctypes.c_void_p()
    if AS.AXUIElementCopyAttributeValue(el, _s(name), ctypes.byref(out)) != 0:
        return None
    return out.value


def ax_tree(pid, maxdepth=10, limit=600):
    app_el = AS.AXUIElementCreateApplication(pid)
    lines = []

    def walk(el, depth):
        if depth > maxdepth or len(lines) > limit:
            return
        role = _cstr(attr(el, 'AXRole')) or '?'
        title = _cstr(attr(el, 'AXTitle')) or _cstr(attr(el, 'AXDescription')) or _cstr(attr(el, 'AXValue'))
        if title:
            title = ' '.join(title.split())[:70]
        lines.append(('  ' * depth + role) + (f'  "{title}"' if title else ''))
        kids = attr(el, 'AXChildren')
        if kids:
            try:
                n = CF.CFArrayGetCount(kids)
            except Exception:
                return
            for i in range(min(n, 80)):
                c = CF.CFArrayGetValueAtIndex(kids, i)
                if c:
                    walk(c, depth + 1)

    walk(app_el, 0)
    return lines


def find_element(el, text, depth=0, maxdepth=18, best=None):
    """找元素：优先 role=AXButton 且标题精确匹配，其次按钮包含匹配，最后任意元素包含匹配。"""
    if depth > maxdepth:
        return best
    role = _cstr(attr(el, 'AXRole'))
    title = _cstr(attr(el, 'AXTitle')) or _cstr(attr(el, 'AXDescription'))
    t = title.lower()
    want = text.lower()
    actionable = role.startswith('AXButton') or role.startswith('AXMenuItem')
    if t:
        if actionable and t == want:
            return el
        if actionable and want in t and best is None:
            best = el
    kids = attr(el, 'AXChildren')
    if kids:
        try:
            n = CF.CFArrayGetCount(kids)
        except Exception:
            return best
        for i in range(min(n, 200)):
            c = CF.CFArrayGetValueAtIndex(kids, i)
            if c:
                r = find_element(c, text, depth + 1, maxdepth, best)
                if r is not None:
                    if best is None or ( _cstr(attr(r, 'AXTitle')) or '' ).lower() == want:
                        best = r
    return best



def ax_windows(pid):
    app = AS.AXUIElementCreateApplication(pid)
    arr = attr(app, 'AXWindows')
    out = []
    if arr:
        try:
            n = CF.CFArrayGetCount(arr)
        except Exception:
            return out
        for i in range(n):
            w = CF.CFArrayGetValueAtIndex(arr, i)
            if w:
                out.append(w)
    return out


def find_subrole(el, subrole, depth=0, maxdepth=8):
    if depth > maxdepth:
        return None
    if (_cstr(attr(el, 'AXSubrole')) or '') == subrole:
        return el
    kids = attr(el, 'AXChildren')
    if kids:
        try:
            n = CF.CFArrayGetCount(kids)
        except Exception:
            return None
        for i in range(min(n, 100)):
            c = CF.CFArrayGetValueAtIndex(kids, i)
            if c:
                r = find_subrole(c, subrole, depth + 1, maxdepth)
                if r:
                    return r
    return None


def ax_close(pid):
    # 优先点窗口自己的红色关闭按钮；找不到再退到菜单「关闭」
    for w in ax_windows(pid):
        btn = find_subrole(w, 'AXCloseButton')
        if btn:
            rc = AS.AXUIElementPerformAction(btn, _s('AXPress'))
            log(action='axclose', pid=pid, rc=rc)
            return rc
    ax_press('关闭', pid)
    log(action='axclose-menu', pid=pid)
    return 0

def ax_press(text, pid):
    app_el = AS.AXUIElementCreateApplication(pid)
    el = find_element(app_el, text)
    if not el:
        raise SystemExit(f'AX 里找不到含「{text}」的元素')
    rc = AS.AXUIElementPerformAction(el, _s('AXPress'))
    log(action='axpress', text=text, pid=pid, rc=rc)
    print('AXPress rc =', rc)


def main(argv):
    app = None
    args = []
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == '--app':
            app = argv[i + 1]
            i += 2
            continue
        args.append(a)
        i += 1
    if not args:
        print(__doc__)
        return 0
    cmd, rest = args[0], args[1:]
    pid = None
    appname = app
    if app and cmd not in ('apps', 'windows', 'pos'):
        pid, appname = pid_of(app)

    if cmd == 'apps':
        seen = {}
        for w in windows():
            seen.setdefault((w['app'], w['pid']), 0)
            seen[(w['app'], w['pid'])] += 1
        for (name, p), n in sorted(seen.items()):
            print(f'{p:>7}  {name}  ({n} 窗口)')
    elif cmd == 'windows':
        for w in windows():
            if app and app.lower() not in w['app'].lower():
                continue
            print(f'{w["id"]:>7}  {w["app"]:<20} {w["title"][:50]}')
    elif cmd == 'shot':
        shot(rest[0] if rest else '/tmp/cu-shot.png', app)
    elif cmd == 'pos':
        pos()
    elif cmd == 'move':
        CG.CGWarpMouseCursorPosition(CGPoint(float(rest[0]), float(rest[1])))
        log(action='move', x=rest[0], y=rest[1])
    elif cmd == 'click':
        click(float(rest[0]), float(rest[1]), right='--right' in rest, pid=pid)
    elif cmd == 'dclick':
        click(float(rest[0]), float(rest[1]), pid=pid)
        time.sleep(0.08)
        click(float(rest[0]), float(rest[1]), pid=pid)
    elif cmd == 'drag':
        x1, y1, x2, y2 = map(float, rest[:4])
        CG.CGWarpMouseCursorPosition(CGPoint(x1, y1))
        time.sleep(0.05)
        mouse('leftDown', x1, y1)
        time.sleep(0.1)
        mouse('drag', x2, y2)
        time.sleep(0.1)
        mouse('leftUp', x2, y2)
        log(action='drag', **{'from': [x1, y1], 'to': [x2, y2]})
    elif cmd == 'type':
        type_text(' '.join(rest), pid)
    elif cmd == 'key':
        press(rest[0], pid)
    elif cmd == 'scroll':
        scroll(int(rest[0]), pid)
    elif cmd == 'ax':
        depth = int(rest[0]) if rest else 10
        if not app:
            raise SystemExit('ax 需要 --app')
        print('\n'.join(ax_tree(pid, depth)))
    elif cmd == 'close':
        if not app:
            raise SystemExit('close 需要 --app')
        rc = ax_close(pid)
        print('close rc =', rc)
        notify(app=appname, pid=pid)
    elif cmd == 'press':
        if not app:
            raise SystemExit('press 需要 --app')
        ax_press(' '.join(rest), pid)
    else:
        print(__doc__)
        return 2
    if cmd in ('click', 'dclick', 'type', 'key', 'scroll', 'drag', 'press'):
        notify(app=appname, pid=pid)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
