"""Web 导出后处理：二进制分片、中文流式进度，不修改引擎模板。
用法：python tools/web_postprocess.py build/web
"""
import hashlib
import json
import shutil
import pathlib
import re
import sys

META = ('<meta name="claude:search" content="A browser build of Avalon: Neon Dungeon, a top-down '
        'action roguelike with a cyberpunk Arthurian look. Pick a knight, fight through procedurally '
        'generated neon dungeon floors and a boss, choosing upgrades between rooms. Plays with keyboard '
        'and mouse or with on-screen touch controls on phones and tablets.">\n')

# gzip 由 GitHub Pages 按 .wasm/.js 响应协商；浏览器读取的流是解压后的字节。
SHIM = r"""
<!-- avalon-web-loader -->
<style>
html, body, canvas { touch-action: none; user-select: none; -webkit-user-select: none;
  -webkit-touch-callout: none; overscroll-behavior: none; }
html, body { overflow: hidden; margin: 0; width: 100%; height: 100%; }
#rotate-hint { display: none; position: fixed; inset: 0; z-index: 10000;
  align-items: center; justify-content: center; background: #030a16f5;
  color: #8cfaff; font: bold 26px system-ui; text-align: center; }
@media (orientation: portrait) { html.avalon-touch #rotate-hint { display: flex; } }
#safe-insets { position: fixed; visibility: hidden; pointer-events: none;
  padding: env(safe-area-inset-top) env(safe-area-inset-right) env(safe-area-inset-bottom) env(safe-area-inset-left); }
#status { background: #030a16; }
#status-splash { opacity: .16; }
#status-progress { visibility: hidden; }
#neon-loader { position: absolute; inset: 0; display: flex; flex-direction: column;
  justify-content: center; align-items: center; color: #8cfaff; font: 18px system-ui;
  background: #030a16ee; gap: 20px; }
#neon-loader progress { width: min(76vw, 560px); height: 14px; accent-color: #22e6ef; }
#neon-loader small { color: #8faaba; }
</style>
<script>
(() => {
  // 浏览器手势在引擎启动前屏蔽；不阻止普通触摸事件传给游戏。
  const viewport = document.querySelector('meta[name="viewport"]') || document.head.appendChild(document.createElement('meta'));
  viewport.name = 'viewport';
  viewport.content = 'width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover';
  for (const event of ['contextmenu', 'gesturestart', 'gesturechange', 'gestureend']) {
    document.addEventListener(event, e => e.preventDefault(), {passive: false});
  }
  document.addEventListener('touchmove', e => e.preventDefault(), {passive: false});
  const hint = document.createElement('div');
  hint.id = 'rotate-hint';
  hint.textContent = '请把手机横过来玩';
  hint.setAttribute('role', 'status');
  document.body.appendChild(hint);
  const setTouch = () => document.documentElement.classList.add('avalon-touch');
  if (navigator.maxTouchPoints > 0 || matchMedia('(pointer: coarse)').matches) setTouch();
  document.addEventListener('touchstart', () => {
    setTouch();
    (async () => {
      try { await document.documentElement.requestFullscreen?.(); } catch (_) {}
      try { await screen.orientation?.lock('landscape'); } catch (_) {}
    })();
  }, {once: true, passive: true});
  const safe = document.createElement('div');
  safe.id = 'safe-insets';
  document.body.appendChild(safe);
  window.avalonSafeArea = () => {
    const style = getComputedStyle(safe);
    const canvas = document.querySelector('canvas');
    const sx = canvas ? canvas.width / Math.max(1, canvas.clientWidth) : 1;
    const sy = canvas ? canvas.height / Math.max(1, canvas.clientHeight) : 1;
    return [parseFloat(style.paddingLeft) * sx, parseFloat(style.paddingTop) * sy,
      parseFloat(style.paddingRight) * sx, parseFloat(style.paddingBottom) * sy].map(n => Number.isFinite(n) ? n : 0);
  };
  const files = __MANIFEST__;
  const total = Object.values(files).flat().reduce((n, p) => n + p.size, 0);
  const loaded = new Map();
  const active = new Set();
  const finished = new Set();
  const status = document.getElementById('status');
  const box = document.createElement('div');
  box.id = 'neon-loader';
  box.innerHTML = '<strong>正在连接卡美洛</strong><span></span><progress max="1" value="0"></progress><small>加载完成后即可进入地牢</small>';
  status.appendChild(box);
  const label = box.querySelector('span');
  const bar = box.querySelector('progress');
  let failed = false;
  function paint() {
    if (failed) return;
    const bytes = [...loaded.values()].reduce((a, b) => a + b, 0);
    const stage = active.has('index.pck') ? '下载游戏数据' :
      active.has('index.wasm') || !finished.has('index.wasm') ? '下载引擎' : '启动中';
    label.textContent = stage + ' · ' + (bytes / 1048576).toFixed(2) +
      ' MB / ' + (total / 1048576).toFixed(2) + ' MB';
    bar.value = bytes / total;
  }
  paint();
  const realFetch = window.fetch.bind(window);
  const pending = new Map();
  async function readPart(part) {
    const response = await realFetch(part.name);
    if (!response.ok) throw new Error('无法下载 ' + part.name + '（' + response.status + '）');
    const chunks = [];
    let size = 0;
    if (response.body) {
      const reader = response.body.getReader();
      for (;;) {
        const {done, value} = await reader.read();
        if (done) break;
        chunks.push(value);
        size += value.byteLength;
        loaded.set(part.name, size);
        paint();
      }
    } else {
      const value = new Uint8Array(await response.arrayBuffer());
      chunks.push(value);
      size = value.byteLength;
      loaded.set(part.name, size);
    }
    if (size !== part.size) throw new Error('下载不完整，请刷新重试：' + part.name);
    const data = new Uint8Array(size);
    let offset = 0;
    for (const chunk of chunks) { data.set(chunk, offset); offset += chunk.byteLength; }
    return data;
  }
  async function join(name) {
    active.add(name);
    paint();
    try {
      const chunks = await Promise.all(files[name].map(readPart));
      const all = new Uint8Array(chunks.reduce((n, p) => n + p.byteLength, 0));
      let offset = 0;
      for (const chunk of chunks) { all.set(chunk, offset); offset += chunk.byteLength; }
      finished.add(name);
      return all;
    } catch (error) {
      failed = true;
      label.textContent = '加载失败：' + error.message;
      box.querySelector('small').textContent = '请检查网络后刷新页面重试';
      throw error;
    } finally { active.delete(name); paint(); }
  }
  window.fetch = function(input, options) {
    const name = new URL((input && input.url) || String(input), document.baseURI).pathname.split('/').pop();
    if (!files[name]) return realFetch(input, options);
    if (!pending.has(name)) pending.set(name, join(name));
    return pending.get(name).then(data => new Response(data, {status: 200, headers: {
      'Content-Type': name.endsWith('.wasm') ? 'application/wasm' : 'application/octet-stream',
      'Content-Length': String(data.byteLength)
    }}));
  };
  // 默认模板的错误也要露出；进入游戏时 status 本身会被隐藏。
  new MutationObserver(() => {
    if (document.getElementById('status-notice').style.display === 'block') box.style.display = 'none';
  }).observe(document.getElementById('status-notice'), {attributes: true});
})();
</script>
"""


# ---- PWA：可安装到主屏幕 / 桌面，二次打开走本地缓存（可离线玩） ----
PWA_HEAD = """<link rel="manifest" href="manifest.webmanifest">
<meta name="theme-color" content="#030a16">
<meta name="mobile-web-app-capable" content="yes">
<meta name="apple-mobile-web-app-capable" content="yes">
<meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">
<meta name="apple-mobile-web-app-title" content="阿瓦隆">
<link rel="apple-touch-icon" href="pwa/apple-touch-icon.png">
"""

PWA_UI = r"""
<!-- avalon-pwa -->
<style>
#pwa-install { position: fixed; z-index: 10001; left: 50%; transform: translateX(-50%); top: calc(6px + env(safe-area-inset-top));
  display: none; gap: 8px; align-items: center; padding: 8px 14px; border-radius: 22px;
  border: 1px solid #22e6ef; background: #061428e6; color: #8cfaff; font: bold 15px system-ui; }
#pwa-install button { all: unset; cursor: pointer; }
#pwa-install .x { color: #6d8798; padding-left: 6px; }
#pwa-ios { position: fixed; z-index: 10001; left: 50%; bottom: 18px; transform: translateX(-50%);
  display: none; max-width: 86vw; padding: 10px 16px; border-radius: 12px; border: 1px solid #22e6ef;
  background: #061428f0; color: #cfefff; font: 15px system-ui; text-align: center; }
</style>
<div id="pwa-install"><button id="pwa-go">⬇ 安装到桌面</button><button class="x" id="pwa-x">✕</button></div>
<div id="pwa-ios">安装到主屏幕：点浏览器的「分享」→「添加到主屏幕」，之后像 App 一样全屏打开 <span id="pwa-ios-x">✕</span></div>
<script>
(() => {
  if ('serviceWorker' in navigator) {
    addEventListener('load', () => navigator.serviceWorker.register('sw.js').catch(() => {}));
  }
  const standalone = matchMedia('(display-mode: standalone), (display-mode: fullscreen)').matches || navigator.standalone;
  if (standalone || localStorage.getItem('avalon-pwa-dismiss')) return;
  const bar = document.getElementById('pwa-install');
  let prompt = null;
  const hide = () => { bar.style.display = 'none'; };
  addEventListener('beforeinstallprompt', (e) => { e.preventDefault(); prompt = e; bar.style.display = 'flex'; });
  addEventListener('appinstalled', hide);
  document.getElementById('pwa-go').addEventListener('click', async (e) => {
    e.stopPropagation(); if (!prompt) return; prompt.prompt(); await prompt.userChoice; prompt = null; hide();
  });
  document.getElementById('pwa-x').addEventListener('click', (e) => {
    e.stopPropagation(); hide(); localStorage.setItem('avalon-pwa-dismiss', '1');
  });
  // iOS Safari 没有安装事件，只能提示手动添加；开局几秒后自动收起
  if (/iphone|ipad|ipod/i.test(navigator.userAgent) || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1)) {
    const tip = document.getElementById('pwa-ios');
    tip.style.display = 'block';
    const close = () => { tip.style.display = 'none'; localStorage.setItem('avalon-pwa-dismiss', '1'); };
    document.getElementById('pwa-ios-x').addEventListener('click', close);
    setTimeout(() => { tip.style.display = 'none'; }, 12000);
  }
})();
</script>
"""

# 网页入口 network-first（上线新版本能马上拿到），其余文件 cache-first（大包只下载一次）。
SW = r"""const CACHE = 'avalon-__VERSION__';
const CORE = __CORE__;
self.addEventListener('install', (e) => {
  e.waitUntil(caches.open(CACHE).then((c) => c.addAll(CORE)).then(() => self.skipWaiting()));
});
self.addEventListener('activate', (e) => {
  e.waitUntil(caches.keys().then((keys) => Promise.all(
    keys.filter((k) => k.startsWith('avalon-') && k !== CACHE).map((k) => caches.delete(k))
  )).then(() => self.clients.claim()));
});
self.addEventListener('fetch', (e) => {
  const req = e.request;
  if (req.method !== 'GET' || new URL(req.url).origin !== location.origin) return;
  const page = req.mode === 'navigate' || req.url.endsWith('/index.html');
  if (page) {
    e.respondWith(fetch(req).then((r) => {
      const copy = r.clone(); caches.open(CACHE).then((c) => c.put(req, copy)); return r;
    }).catch(() => caches.match(req).then((r) => r || caches.match('./index.html'))));
    return;
  }
  e.respondWith(caches.open(CACHE).then((c) => c.match(req).then((hit) => hit || fetch(req).then((r) => {
    if (r.ok) c.put(req, r.clone());
    return r;
  }))));
});
"""


def write_pwa(out, manifest):
    root = pathlib.Path(__file__).resolve().parent.parent
    (out / "pwa").mkdir(exist_ok=True)
    for f in (root / "assets" / "pwa").glob("*.png"):
        shutil.copy(f, out / "pwa" / f.name)
    app = {
        "name": "阿瓦隆：霓虹地牢",
        "short_name": "阿瓦隆",
        "description": "赛博亚瑟王俯视角动作肉鸽",
        "start_url": "./",
        "scope": "./",
        "display": "fullscreen",
        "orientation": "landscape",
        "background_color": "#030a16",
        "theme_color": "#030a16",
        "icons": [
            {"src": "pwa/icon-192.png", "sizes": "192x192", "type": "image/png"},
            {"src": "pwa/icon-512.png", "sizes": "512x512", "type": "image/png"},
            {"src": "pwa/maskable-192.png", "sizes": "192x192", "type": "image/png", "purpose": "maskable"},
            {"src": "pwa/maskable-512.png", "sizes": "512x512", "type": "image/png", "purpose": "maskable"},
        ],
    }
    (out / "manifest.webmanifest").write_text(json.dumps(app, ensure_ascii=False, indent=1), encoding="utf-8")
    # 小文件安装时预缓存；大分片在第一次游玩时边下边缓存，安装不必先等 57 MB
    core = ["./", "./index.html", "./index.js", "./index.audio.worklet.js",
            "./index.audio.position.worklet.js", "./index.png", "./manifest.webmanifest",
            "./pwa/icon-192.png", "./pwa/icon-512.png"]
    core = [c for c in core if c in ("./",) or (out / c[2:]).exists()]
    h = hashlib.sha1()
    for name in sorted(p.name for p in out.iterdir() if p.is_file() and p.name != "sw.js"):
        h.update(name.encode())
        h.update((out / name).read_bytes() if name.endswith((".html", ".js")) else str((out / name).stat().st_size).encode())
    sw = SW.replace("__VERSION__", h.hexdigest()[:10]).replace("__CORE__", json.dumps(core))
    (out / "sw.js").write_text(sw, encoding="utf-8", newline="\n")


def main():
    out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "build/web")
    html_path = out / "index.html"
    html = html_path.read_text(encoding="utf-8")
    marker = '<script src="index.js"></script>'
    if marker not in html:
        raise SystemExit("未找到 Godot 加载入口，请先重新导出 Web")
    if '<!-- avalon-web-loader -->' in html:
        raise SystemExit("已后处理，请先重新导出 Web")
    manifest = {}
    # wasm 仍为两个 .wasm，保留 Pages 的 gzip；pck 使用 <= 8 MiB 的 .bin 分片。
    for name, extension, chunk_size in [
        ("index.wasm", "wasm", 0),
        ("index.pck", "bin", 8 * 1024 * 1024),
    ]:
        data = (out / name).read_bytes()
        size = (len(data) + 1) // 2 if chunk_size == 0 else chunk_size
        parts = []
        for i, offset in enumerate(range(0, len(data), size), 1):
            part_name = "index.%s%d.%s" % ("w" if extension == "wasm" else "p", i, extension)
            part = data[offset:offset + size]
            (out / part_name).write_bytes(part)
            parts.append({"name": part_name, "size": len(part)})
        manifest[name] = parts
    injected = SHIM.replace("__MANIFEST__", json.dumps(manifest))
    html = html.replace("</title>", "</title>\n" + META + PWA_HEAD, 1)
    html_path.write_text(html.replace(marker, injected + PWA_UI + marker, 1), encoding="utf-8", newline="\n")
    # 只清理本工具生成的旧分片与原始包，避免发布两套数据。
    keep = {p["name"] for parts in manifest.values() for p in parts}
    for path in out.iterdir():
        if path.name in {"index.wasm", "index.pck", "index.pck.txt"} or (
            re.fullmatch(r"index\.[wp]\d+\.(wasm|bin)", path.name) and path.name not in keep
        ):
            path.unlink()
    write_pwa(out, manifest)
    core = sum(p["size"] for parts in manifest.values() for p in parts)
    print(json.dumps({"files": manifest, "core_bytes": core, "core_mib": round(core / 1048576, 2)}, ensure_ascii=False))


if __name__ == "__main__":
    main()
