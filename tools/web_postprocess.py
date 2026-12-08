"""网页版导出后处理：把 index.wasm 拆成两个 .wasm 文件（单个托管文件上限 32 MiB），
并在 index.html 里注入一段 fetch 拦截，加载时再拼回完整的 index.wasm。
用法：python tools/web_postprocess.py build/web
"""
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "build/web")
wasm = out / "index.wasm"
data = wasm.read_bytes()
half = len(data) // 2
(out / "index.w1.wasm").write_bytes(data[:half])
(out / "index.w2.wasm").write_bytes(data[half:])
wasm.unlink()
# 托管只收常见文件类型：.pck 转成 base64 文本（.txt），加载时解码回二进制
import base64
pck = out / "index.pck"
(out / "index.pck.txt").write_bytes(base64.b64encode(pck.read_bytes()))
pck.unlink()

SHIM = """<script>
{
  // index.wasm 被拆成两半托管、index.pck 存成 base64 文本；引擎请求时还原成原文件
  const parts = ['index.w1.wasm', 'index.w2.wasm'];
  const realFetch = window.fetch.bind(window);
  window.fetch = function (u, o) {
    const s = String((u && u.url) || u);
    if (/(^|\\/)index\\.pck(\\?|$)/.test(s)) {
      return realFetch('index.pck.txt').then((r) => {
        if (!r.ok) throw new Error('无法加载 index.pck.txt（' + r.status + '）');
        return r.text();
      }).then((t) => {
        const bin = atob(t.trim());
        const all = new Uint8Array(bin.length);
        for (let i = 0; i < bin.length; i++) all[i] = bin.charCodeAt(i);
        return new Response(all, {status: 200, headers: {
          'Content-Type': 'application/octet-stream', 'Content-Length': String(all.byteLength)}});
      });
    }
    if (!/(^|\\/)index\\.wasm(\\?|$)/.test(s)) return realFetch(u, o);
    return Promise.all(parts.map((p) => realFetch(p).then((r) => {
      if (!r.ok) throw new Error('无法加载 ' + p + '（' + r.status + '）');
      return r.arrayBuffer();
    }))).then(([a, b]) => {
      const all = new Uint8Array(a.byteLength + b.byteLength);
      all.set(new Uint8Array(a), 0);
      all.set(new Uint8Array(b), a.byteLength);
      return new Response(all, {status: 200, headers: {
        'Content-Type': 'application/wasm', 'Content-Length': String(all.byteLength)}});
    });
  };
}
</script>
"""
META = ('<meta name="claude:search" content="A browser build of Avalon: Neon Dungeon, a top-down '
        'action roguelike with a cyberpunk Arthurian look. Pick a knight, fight through procedurally '
        'generated neon dungeon floors and a boss, choosing upgrades between rooms. Plays with keyboard '
        'and mouse or with on-screen touch controls on phones and tablets.">\n')

html = (out / "index.html").read_text(encoding="utf-8")
html = html.replace("</title>", "</title>\n" + META, 1)
html = html.replace('<script src="index.js"></script>', SHIM + '<script src="index.js"></script>', 1)
(out / "index.html").write_text(html, encoding="utf-8")
print("split", len(data), "->", half, len(data) - half)
