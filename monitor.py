#!/usr/bin/env python3
"""dsh-cu 小监控窗 —— 在浏览器里实时看某个 app 的窗口，不抢鼠标、不切窗口、不动焦点。

用法：
  python3 serve.py                 # 自动挑一个窗口，端口 8765
  python3 serve.py --app Antigravity
  python3 serve.py --port 8766

原理：CGWindowList 找出窗口 id → screencapture -l <id> 按窗口抓（被挡住也能抓）
      → 浏览器里 <img> 每 700ms 拉一次新帧。目标窗口完全不受影响。
"""
import argparse, ctypes, json, os, subprocess, sys, tempfile, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

CF = ctypes.CDLL('/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation')
CG = ctypes.CDLL('/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics')
CG.CGWindowListCopyWindowInfo.restype = ctypes.c_void_p
CG.CGWindowListCopyWindowInfo.argtypes = [ctypes.c_uint32, ctypes.c_uint32]
for f, res, args in [
    (CF.CFArrayGetCount, ctypes.c_long, [ctypes.c_void_p]),
    (CF.CFArrayGetValueAtIndex, ctypes.c_void_p, [ctypes.c_void_p, ctypes.c_long]),
    (CF.CFDictionaryGetValue, ctypes.c_void_p, [ctypes.c_void_p, ctypes.c_void_p]),
    (CF.CFStringCreateWithCString, ctypes.c_void_p, [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_uint32]),
    (CF.CFStringGetCString, ctypes.c_bool, [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_long, ctypes.c_uint32]),
    (CF.CFNumberGetValue, ctypes.c_bool, [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p]),
]:
    f.restype, f.argtypes = res, args


def _s(x):
    return CF.CFStringCreateWithCString(None, x.encode(), 0x08000100)


def _cstr(v, size=256):
    if not v:
        return ''
    buf = ctypes.create_string_buffer(size)
    return buf.value.decode('utf-8', 'replace') if CF.CFStringGetCString(v, buf, size, 0x08000100) else ''


def _num(v):
    if not v:
        return 0
    n = ctypes.c_int64()
    CF.CFNumberGetValue(v, 4, ctypes.byref(n))
    return int(n.value)


def list_windows():
    arr = CG.CGWindowListCopyWindowInfo(1 | 16, 0)  # 屏幕上的 + 排除桌面元素
    out = []
    for i in range(CF.CFArrayGetCount(arr)):
        d = CF.CFArrayGetValueAtIndex(arr, i)
        layer = _num(CF.CFDictionaryGetValue(d, _s('kCGWindowLayer')))
        if layer != 0:
            continue
        owner = _cstr(CF.CFDictionaryGetValue(d, _s('kCGWindowOwnerName')))
        title = _cstr(CF.CFDictionaryGetValue(d, _s('kCGWindowName')))
        wid = _num(CF.CFDictionaryGetValue(d, _s('kCGWindowNumber')))
        if wid:
            out.append({'id': wid, 'app': owner, 'title': title})
    return out


STATE = '/tmp/cu-watch/state.json'
IDLE_SECONDS = 8.0


def read_state():
    try:
        with open(STATE, encoding='utf-8') as f:
            return json.load(f)
    except Exception:
        return {}


_cache = {'t': 0.0, 'wid': None, 'bytes': b''}


def frame(wid):
    now = time.time()
    if _cache['wid'] == wid and now - _cache['t'] < 0.5:
        return _cache['bytes']
    with tempfile.NamedTemporaryFile(suffix='.jpg', delete=False) as f:
        path = f.name
    subprocess.run(['screencapture', '-l', str(wid), '-x', '-t', 'jpg', '-o', path],
                   capture_output=True)
    try:
        with open(path, 'rb') as f:
            data = f.read()
    except Exception:
        data = b''
    try:
        import os
        os.unlink(path)
    except Exception:
        pass
    _cache.update(t=now, wid=wid, bytes=data)
    return data


PAGE = """<!doctype html>
<html><head><meta charset="utf-8"><title>DSH 小监控窗</title>
<style>
 body{margin:0;background:#111;color:#ddd;font:13px -apple-system,'PingFang SC',sans-serif}
 header{display:flex;gap:10px;align-items:center;padding:8px 12px;background:#1c1c1e;border-bottom:1px solid #2c2c2e}
 select,input{background:#2c2c2e;color:#eee;border:1px solid #3a3a3c;border-radius:6px;padding:4px 8px;font-size:13px}
 .grow{flex:1}
 #stage{padding:10px;text-align:center}
 img{max-width:100%;max-height:calc(100vh - 90px);border-radius:8px;box-shadow:0 4px 24px #0008;background:#000}
 .dot{width:8px;height:8px;border-radius:50%;background:#30d158;display:inline-block;margin-right:6px}
 #meta{color:#8e8e93;font-size:12px}
</style></head>
<body>
<header>
  <span class="dot" id="dot"></span>
  <select id="win"></select>
  <span class="grow"></span>
  <span id="meta">—</span>
  <button id="pause" style="background:#2c2c2e;color:#eee;border:1px solid #3a3a3c;border-radius:6px;padding:4px 10px">暂停</button>
</header>
<div id="stage"><img id="img" alt=""></div>
<script>
let paused=false, cur=null, lastT=0;
async function refreshWindows(){
  const r=await fetch('/windows'); const list=await r.json();
  const sel=document.getElementById('win'); const keep=sel.value;
  sel.innerHTML='';
  list.forEach(w=>{const o=document.createElement('option');o.value=w.id;
    o.textContent=`${w.app} — ${w.title||'(无标题)'}`.slice(0,60); sel.appendChild(o);});
  const want=new URLSearchParams(location.search).get('wid');
  if(want){sel.value=want;} else if(keep){sel.value=keep;}
  if(!sel.value&&list.length){sel.value=list[0].id;}
}
function tick(){
  if(paused||!cur)return;
  const im=document.getElementById('img');
  im.src=`/frame?wid=${cur}&t=${Date.now()}`;
  const sel=document.getElementById('win');
  document.getElementById('meta').textContent=new Date().toLocaleTimeString('zh-CN');
  [...sel.options].forEach(o=>{if(o.value===String(cur))
    document.getElementById('dot').title=o.textContent;});
}
document.getElementById('win').onchange=e=>{cur=e.target.value;
  history.replaceState({},'','?wid='+cur); tick();};
document.getElementById('pause').onclick=e=>{paused=!paused;
  e.target.textContent=paused?'继续':'暂停';};
(async()=>{await refreshWindows();
  const want=new URLSearchParams(location.search).get('wid');
  cur=want||document.getElementById('win').value;
  tick(); setInterval(tick,700);
  setInterval(refreshWindows,5000);})();
</script></body></html>"""


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def _cors(self):
        self.send_header('Access-Control-Allow-Origin', '*')
        self.send_header('Access-Control-Allow-Headers', '*')

    def do_GET(self):
        u = urlparse(self.path)
        q = parse_qs(u.query)
        if u.path == '/':
            body = PAGE.encode()
            self.send_response(200)
            self.send_header('Content-Type', 'text/html; charset=utf-8')
            self._cors()
            self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        elif u.path == '/windows':
            body = json.dumps(list_windows()).encode()
            self.send_response(200)
            self.send_header('Content-Type', 'application/json')
            self._cors()
            self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        elif u.path == '/status':
            st = read_state()
            age = time.time() - float(st.get('ts') or 0)
            body = json.dumps({
                'ok': True,
                'active': age < IDLE_SECONDS,
                'age': round(age, 1),
                'app': st.get('app', ''),
                'wid': st.get('wid'),
                'title': st.get('title', ''),
            }).encode()
            self.send_response(200)
            self.send_header('Content-Type', 'application/json')
            self._cors()
            self.send_header('Cache-Control', 'no-store')
            self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        elif u.path == '/frame':
            raw = q.get('wid', [None])[0]
            if not raw or raw == '0':
                raw = str(read_state().get('wid') or 0)
            wid = int(raw)
            data = frame(wid) if wid else b''
            self.send_response(200 if data else 404)
            self.send_header('Content-Type', 'image/jpeg')
            self.send_header('Cache-Control', 'no-store')
            self._cors()
            self.send_header('Content-Length', str(len(data)))
            self.end_headers()
            self.wfile.write(data)
        else:
            self.send_error(404)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--port', type=int, default=8765)
    ap.add_argument('--app', default=None)
    a = ap.parse_args()
    url = f'http://127.0.0.1:{a.port}/'
    if a.app:
        for w in list_windows():
            if a.app.lower() in w['app'].lower():
                url += f'?wid={w["id"]}'
                break
    print(url, flush=True)
    ThreadingHTTPServer(('127.0.0.1', a.port), H).serve_forever()


if __name__ == '__main__':
    sys.exit(main())
