import argparse
import os
import re
import sys
from collections import defaultdict
from pathlib import Path
from statistics import correlation, pstdev
from PIL import Image

PATTERN = re.compile(r"^(.+)_(\d{15,})_(\d+)of([2-4])\.(?:jpg|jpeg|png|webp)$", re.I)


def corr(v1, v2):
    # Measure variation along the edge, not between channels of a single color.
    a, b = (Image.frombytes("RGB", (1, len(v) // 3), v).convert("L").tobytes() for v in (v1, v2))
    sd = min(pstdev(a), pstdev(b))
    return (correlation(a, b) if sd >= 1 else 0.0), sd


def mae(v1, v2):
    return sum(abs(a - b) for a, b in zip(v1, v2)) / len(v1)


def get_col(raw, w, h, x):
    stride = w * 3
    out = bytearray(h * 3)
    base = x * 3
    for y in range(h):
        off = y * stride + base
        dst = y * 3
        out[dst : dst + 3] = raw[off : off + 3]
    return out


def get_row(raw, w, y):
    stride = w * 3
    off = y * stride
    return raw[off : off + stride]


def pair_metrics(a_im, b_im, axis):
    if axis == "h":
        h = min(a_im.height, b_im.height)
        scale = min(1.0, 300.0 / h)
        th = max(4, round(h * scale))
        a = a_im.resize((max(4, round(a_im.width * scale)), th), Image.Resampling.BILINEAR)
        b = b_im.resize((max(4, round(b_im.width * scale)), th), Image.Resampling.BILINEAR)
        ra, rb = a.convert("RGB").tobytes(), b.convert("RGB").tobytes()
        e1, e2 = get_col(ra, a.width, th, a.width - 1), get_col(rb, b.width, th, 0)
        i1, i2 = get_col(ra, a.width, th, a.width - 2), get_col(rb, b.width, th, 1)
        r1, r2 = get_col(ra, a.width, th, 0), get_col(rb, b.width, th, b.width - 1)
    else:
        w = min(a_im.width, b_im.width)
        scale = min(1.0, 300.0 / w)
        tw = max(4, round(w * scale))
        a = a_im.resize((tw, max(4, round(a_im.height * scale))), Image.Resampling.BILINEAR)
        b = b_im.resize((tw, max(4, round(b_im.height * scale))), Image.Resampling.BILINEAR)
        ra, rb = a.convert("RGB").tobytes(), b.convert("RGB").tobytes()
        e1, e2 = get_row(ra, tw, a.height - 1), get_row(rb, tw, 0)
        i1, i2 = get_row(ra, tw, a.height - 2), get_row(rb, tw, 1)
        r1, r2 = get_row(ra, tw, 0), get_row(rb, tw, b.height - 1)

    seam = mae(e1, e2)
    inner = 0.5 * (mae(e1, i1) + mae(e2, i2))
    c, sd = corr(e1, e2)
    rc, _ = corr(r1, r2)
    whole = mae(a_im.resize((48, 48)).convert("RGB").tobytes(), b_im.resize((48, 48)).convert("RGB").tobytes())
    return dict(seam=seam, ratio=seam / (inner + 0.5), std=sd, corr=c, rev_corr=rc, whole=whole)


def detect_axis(imgs):
    sizes = [(im.width, im.height) for im in imgs]
    for axis in ("h", "v"):
        same_dim, tile_dim = (1, 0) if axis == "h" else (0, 1)
        same_vals = [s[same_dim] for s in sizes]
        tile_vals = [s[tile_dim] for s in sizes]
        if max(same_vals) - min(same_vals) > 4:
            continue
        if max(tile_vals) - min(tile_vals) > max(16, int(0.02 * max(tile_vals))):
            continue
        if max(s[tile_dim] / s[same_dim] for s in sizes) > 1.05:
            continue
        ms = [pair_metrics(imgs[i], imgs[i + 1], axis) for i in range(len(imgs) - 1)]
        min_corr = min(m["corr"] for m in ms)
        max_rev = max(m["rev_corr"] for m in ms)
        if all(
            (
                min_corr >= 0.55,
                min(m["std"] for m in ms) >= 12,
                min(m["whole"] for m in ms) >= 18,
                max(m["ratio"] for m in ms) <= 6.0,
                min_corr - max_rev >= 0.25,
            )
        ):
            return axis, ms
    return None, None


def stitch(imgs, axis):
    widths = [im.width for im in imgs]
    heights = [im.height for im in imgs]
    w, h = (sum(widths), max(heights)) if axis == "h" else (max(widths), sum(heights))
    padded = len(set(heights if axis == "h" else widths)) > 1
    mode = "RGBA" if padded or any(im.mode == "RGBA" for im in imgs) else "RGB"
    canvas = Image.new(mode, (w, h))
    offset = 0
    for im in imgs:
        if axis == "h":
            canvas.paste(im, (offset, (h - im.height) // 2))
            offset += im.width
            continue
        canvas.paste(im, ((w - im.width) // 2, offset))
        offset += im.height
    return canvas


def main():
    parser = argparse.ArgumentParser(description="Detect and stitch split Twitter illustrations.")
    parser.add_argument("directory", type=Path)
    parser.add_argument("--stamp", type=Path, help="Only inspect tweet groups with files newer than this stamp file")
    parser.add_argument("--all", action="store_true", help="Inspect all multi-photo groups regardless of stamp")
    parser.add_argument("--dry-run", action="store_true", help="Report matches without modifying files")
    args = parser.parse_args()

    cutoff = 0.0
    if not args.all and args.stamp and args.stamp.exists():
        cutoff = args.stamp.stat().st_mtime

    groups = defaultdict(list)
    for p in args.directory.iterdir():
        if not p.is_file():
            continue
        m = PATTERN.match(p.name)
        if not m:
            continue
        author, tid, num, count = m.groups()
        groups[tid].append((int(num), int(count), author, p))

    stitched_count = 0
    for tid, items in sorted(groups.items()):
        items.sort()
        if any(num != i or count != len(items) for i, (num, count, _, _) in enumerate(items, 1)):
            continue
        stats = [p.stat() for _, _, _, p in items]
        if cutoff and max(s.st_ctime for s in stats) <= cutoff:
            continue
        group_mtime = max(s.st_mtime for s in stats)

        imgs = []
        try:
            for _, _, _, p in items:
                with Image.open(p) as im:
                    imgs.append(im.convert("RGBA" if im.has_transparency_data else "RGB"))
        except (OSError, SyntaxError, ValueError, Image.DecompressionBombError) as exc:
            print(f"skipping {tid}: cannot decode {p.name}: {exc}", file=sys.stderr)
            continue
        axis, ms = detect_axis(imgs)
        if not axis:
            continue

        author = items[0][2]
        out_path = args.directory / f"{author}_{tid}_stitched.png"
        if args.dry_run:
            print(f"[dry-run] [{axis.upper()} x{len(imgs)}] {out_path.name}")
            continue

        result = stitch(imgs, axis)
        tmp_path = args.directory / f".{author}_{tid}.stitch.tmp"
        result.save(tmp_path, format="PNG", compress_level=0)
        os.utime(tmp_path, (group_mtime, group_mtime))
        os.replace(tmp_path, out_path)
        for _, _, _, p in items:
            p.unlink()
        stitched_count += 1
        print(f"stitched [{axis.upper()} x{len(imgs)}] -> {out_path.name} ({result.width}x{result.height})")

    if args.stamp and not args.dry_run:
        args.stamp.parent.mkdir(parents=True, exist_ok=True)
        args.stamp.touch()

    if stitched_count == 0 and args.dry_run:
        print("no candidates matched")


if __name__ == "__main__":
    main()
