"""把 Codex 生成的绿幕图处理成游戏可用的透明 PNG。

用法:
  python -I tools/process_sprites.py key   <in.png> <out.png> [--size 256]
      单个精灵：抠绿 → 裁边 → 放进正方形画布（脚底居中对齐）
  python -I tools/process_sprites.py sheet <in.png> <out_dir> <name1,name2,...> [--size 256]
      一张图里多个角色：抠绿 → 按连通区域切开 → 按“从上到下、从左到右”顺序命名
  python -I tools/process_sprites.py tile  <in.png> <out.png> [--size 512]
      地面/墙面贴图：取中心正方形，做四边交叉融合让它可以无缝平铺
  python -I tools/process_sprites.py attack <strip.png> <idle.png> <out_prefix> 4 [scale] [--suffix atk|die|charge|ring|rage] [--ref-frame k]
      4 帧动作条：按站立图的像素比例缩放，脚和地面线对齐站立图，输出 <out_prefix>_<suffix>_0..3.png
"""
from __future__ import annotations

import sys
from collections import deque
from pathlib import Path

from PIL import Image, ImageFilter


def key_green(im: Image.Image) -> Image.Image:
    im = im.convert("RGBA")
    px = im.load()
    w, h = im.size
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            spill = g - max(r, b)
            if spill > 30 and g > 90:
                # 绿得越纯越透明；边缘半透明并去掉绿色溢出
                alpha = max(0, min(255, int(255 - (spill - 30) * 4)))
                g2 = max(r, b)
                px[x, y] = (r, g2, b, alpha if alpha > 24 else 0)
            elif spill > 8:
                px[x, y] = (r, max(r, b) + spill // 3, b, a)
    return im


def mask_bbox(im: Image.Image, thresh: int = 40):
    return im.getchannel("A").point(lambda v: 255 if v > thresh else 0).getbbox()


def fit_square(im: Image.Image, size: int, fill: float = 0.92) -> Image.Image:
    box = mask_bbox(im)
    if box is None:
        raise SystemExit("图里没有找到前景")
    im = im.crop(box)
    w, h = im.size
    scale = size * fill / max(w, h)
    im = im.resize((max(1, round(w * scale)), max(1, round(h * scale))), Image.LANCZOS)
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    # 脚底居中：水平居中，底部留 4% 边
    x = (size - im.width) // 2
    y = size - im.height - int(size * 0.04)
    canvas.alpha_composite(im, (x, max(0, y)))
    return canvas


def components(im: Image.Image, min_area_ratio: float = 0.01):
    """在 1/4 缩小的透明度掩码上找连通区域，返回原图坐标的 bbox 列表。"""
    small = im.getchannel("A").resize((im.width // 4, im.height // 4), Image.BILINEAR)
    small = small.filter(ImageFilter.MaxFilter(5))  # 把剑尖、披风碎片并回本体
    w, h = small.size
    data = small.load()
    seen = bytearray(w * h)
    boxes = []
    for sy in range(h):
        for sx in range(w):
            if seen[sy * w + sx] or data[sx, sy] < 60:
                continue
            q = deque([(sx, sy)])
            seen[sy * w + sx] = 1
            x0 = x1 = sx
            y0 = y1 = sy
            area = 0
            while q:
                x, y = q.popleft()
                area += 1
                x0, x1, y0, y1 = min(x0, x), max(x1, x), min(y0, y), max(y1, y)
                for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
                    if 0 <= nx < w and 0 <= ny < h and not seen[ny * w + nx] and data[nx, ny] >= 60:
                        seen[ny * w + nx] = 1
                        q.append((nx, ny))
            if area >= w * h * min_area_ratio:
                boxes.append((x0 * 4, y0 * 4, (x1 + 1) * 4, (y1 + 1) * 4, area))
    # 按行排序：先按中心 y 分行（容差为平均高度一半），再按 x
    if not boxes:
        return []
    avg_h = sum(b[3] - b[1] for b in boxes) / len(boxes)
    boxes.sort(key=lambda b: (b[1] + b[3]) / 2)
    rows, cur, cur_y = [], [], None
    for b in boxes:
        cy = (b[1] + b[3]) / 2
        if cur_y is None or abs(cy - cur_y) < avg_h * 0.5:
            cur.append(b)
            cur_y = cy if cur_y is None else (cur_y + cy) / 2
        else:
            rows.append(cur)
            cur, cur_y = [b], cy
    rows.append(cur)
    out = []
    for r in rows:
        out.extend(sorted(r, key=lambda b: b[0]))
    return [b[:4] for b in out]


def feet_x(im: Image.Image) -> float:
    """最下面 12% 行里不透明像素的平均 x：用来对齐脚的位置（武器不影响）。"""
    a = im.getchannel("A")
    box = mask_bbox(im)
    y0 = box[3] - max(1, int((box[3] - box[1]) * 0.12))
    px = a.load()
    xs = [x for y in range(y0, box[3]) for x in range(box[0], box[2]) if px[x, y] > 128]
    return sum(xs) / len(xs) if xs else (box[0] + box[2]) / 2


def column_split(im: Image.Image, n: int):
    """帧挨得太近、连通区域并在一起时：在每个等分点附近找不透明像素最少的那一列切开。"""
    a = im.getchannel("A")
    w, h = a.size
    px = a.load()
    cols = [sum(1 for y in range(0, h, 2) if px[x, y] > 128) for x in range(w)]
    cuts = [0]
    for k in range(1, n):
        c = w * k // n
        lo, hi = c - w // (2 * n), c + w // (2 * n)
        cuts.append(min(range(lo, hi), key=lambda x: (cols[x], abs(x - c))))
    cuts.append(w)
    boxes = []
    for x0, x1 in zip(cuts, cuts[1:]):
        seg = Image.new("RGBA", im.size, (0, 0, 0, 0))
        seg.paste(im.crop((x0, 0, x1, h)), (x0, 0))
        boxes.append(mask_bbox(seg))
    return boxes


def make_tile(im: Image.Image, size: int) -> Image.Image:
    im = im.convert("RGB")
    s = min(im.size)
    im = im.crop(((im.width - s) // 2, (im.height - s) // 2, (im.width + s) // 2, (im.height + s) // 2))
    im = im.resize((size, size), Image.LANCZOS)
    # 偏移半格后用渐变把原图融合回去，消除四边接缝
    shifted = Image.new("RGB", im.size)
    half = size // 2
    for dx, dy in ((0, 0), (half, 0), (0, half), (half, half)):
        shifted.paste(im.crop((dx, dy, dx + half, dy + half)), ((dx + half) % size, (dy + half) % size))
    mask = Image.new("L", im.size)
    mp = mask.load()
    for y in range(size):
        for x in range(size):
            ex = min(x, size - 1 - x) / half
            ey = min(y, size - 1 - y) / half
            mp[x, y] = int(255 * max(0.0, 1.0 - min(ex, ey) * 2.2))
    return Image.composite(shifted, im, mask)


def main(argv: list[str]) -> None:
    size = 256
    suffix = "atk"
    ref_frame = -1
    if "--suffix" in argv:
        i = argv.index("--suffix")
        suffix = argv[i + 1]
        argv = argv[:i] + argv[i + 2:]
    if "--ref-frame" in argv:
        i = argv.index("--ref-frame")
        ref_frame = int(argv[i + 1])
        argv = argv[:i] + argv[i + 2:]
    if "--size" in argv:
        i = argv.index("--size")
        size = int(argv[i + 1])
        argv = argv[:i] + argv[i + 2:]
    mode = argv[0]
    if mode == "key":
        out = fit_square(key_green(Image.open(argv[1])), size)
        Path(argv[2]).parent.mkdir(parents=True, exist_ok=True)
        out.save(argv[2])
        print("saved", argv[2])
    elif mode == "sheet":
        im = key_green(Image.open(argv[1]))
        names = argv[3].split(",")
        boxes = components(im)
        print(f"found {len(boxes)} sprites, expected {len(names)}")
        if len(boxes) != len(names):
            for b in boxes:
                print("  box", b)
            raise SystemExit(1)
        outdir = Path(argv[2])
        outdir.mkdir(parents=True, exist_ok=True)
        for name, b in zip(names, boxes):
            fit_square(im.crop(b), size).save(outdir / f"{name}.png")
            print("saved", outdir / f"{name}.png", b)
    elif mode == "strip":
        # 动画帧：所有帧用同一个缩放比例、同一条地面线，避免走路时角色忽大忽小
        im = key_green(Image.open(argv[1]))
        prefix = Path(argv[2])
        n = int(argv[3])
        boxes = components(im)
        print(f"found {len(boxes)} frames, expected {n}")
        if len(boxes) != n:
            for b in boxes:
                print("  box", b)
            raise SystemExit(1)
        crops = []
        for b in boxes:
            c = im.crop(b)
            tb = mask_bbox(c)
            crops.append(c.crop(tb))
        big = max(max(c.width, c.height) for c in crops)
        scale = size * 0.92 / big
        prefix.parent.mkdir(parents=True, exist_ok=True)
        for i, c in enumerate(crops):
            c = c.resize((max(1, round(c.width * scale)), max(1, round(c.height * scale))), Image.LANCZOS)
            canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
            canvas.alpha_composite(c, ((size - c.width) // 2, size - c.height - int(size * 0.04)))
            out = f"{prefix}_{i}.png"
            canvas.save(out)
            print("saved", out)
    elif mode == "attack":
        # 攻击帧：argv = strip.png  idle.png  输出前缀  帧数
        # 按站立图的像素比例缩放（不是按画布塞满），挥出去的武器放在更大的画布里，
        # 脚的水平位置和地面线与站立图对齐，这样切到攻击帧时身体不会跳动或缩放
        im = key_green(Image.open(argv[1]))
        idle = Image.open(argv[2]).convert("RGBA")
        prefix = Path(argv[3])
        n = int(argv[4])
        boxes = components(im)
        print(f"found {len(boxes)} frames, expected {n}")
        if len(boxes) != n:
            boxes = column_split(im, n)
            print("  fallback column split:", boxes)
        ib = mask_bbox(idle)
        idle_h = ib[3] - ib[1]
        idle_bottom = ib[3]
        idle_feet_x = feet_x(idle)
        crops = []
        for b in boxes:
            c = im.crop(b)
            crops.append(c.crop(mask_bbox(c)))
        # 身体高度：取各帧里最矮的那一帧（举剑的帧会比身体高）
        # --ref-frame k：用第 k 帧当身高参考（受击/倒地序列里最矮的是躺下那帧，不能拿来比）
        body_h = crops[ref_frame].height if ref_frame >= 0 else min(c.height for c in crops)
        scale = idle_h / body_h * (float(argv[5]) if len(argv) > 5 else 1.0)
        cw, ch = size * 5 // 2, size * 3 // 2
        prefix.parent.mkdir(parents=True, exist_ok=True)
        for i, c in enumerate(crops):
            c = c.resize((max(1, round(c.width * scale)), max(1, round(c.height * scale))), Image.LANCZOS)
            fx = feet_x(c)
            x = round(cw / 2 + (idle_feet_x - size / 2) - fx)
            y = (ch - (size - idle_bottom)) - c.height
            canvas = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
            canvas.alpha_composite(c, (max(0, x), max(0, y)))
            if x < 0 or y < 0 or x + c.width > cw:
                print("  warning: frame", i, "clipped", (x, y, c.size))
            out = f"{prefix}_{suffix}_{i}.png"
            canvas.save(out)
            print("saved", out)
    elif mode == "grid":
        # 地砖网格：按行列等分切块，每块向内收一点避开砖缝错位
        im = Image.open(argv[1]).convert("RGB")
        outdir = Path(argv[2])
        rows, cols = int(argv[3]), int(argv[4])
        outdir.mkdir(parents=True, exist_ok=True)
        cw, ch = im.width / cols, im.height / rows
        k = 0
        for r in range(rows):
            for c in range(cols):
                inset = 0.05
                box = (round(c * cw + cw * inset), round(r * ch + ch * inset),
                       round((c + 1) * cw - cw * inset), round((r + 1) * ch - ch * inset))
                im.crop(box).resize((size, size), Image.LANCZOS).save(outdir / f"floor_{k:02d}.png")
                k += 1
        print("saved", k, "tiles to", outdir)
    elif mode == "tile":
        Path(argv[2]).parent.mkdir(parents=True, exist_ok=True)
        make_tile(Image.open(argv[1]), size).save(argv[2])
        print("saved", argv[2])
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
