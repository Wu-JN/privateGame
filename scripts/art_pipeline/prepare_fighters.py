"""Extract only user-provided poses. Never complete missing tracks from unrelated frames.

py -B scripts/art_pipeline/prepare_fighters.py [--material ../material]
py -B scripts/art_pipeline/prepare_fighters.py --inspect FILE --rows 2 --cols 4
"""
from pathlib import Path
import argparse
import json
import hashlib
import cv2
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
PREVIEW = ROOT / "preview"
OUTPUT = ROOT / "content/fighters"
SIZE = (192, 128)
FOOT = (96, 113)
SOURCES = ("e7c65", "9d0fd", "916e6", "4de46")


def clean(im):
    rgba = np.array(im.convert("RGBA"))
    r, g, b, a = rgba.astype(np.int16).transpose(2, 0, 1)
    # Flat magenta is reserved for the Flow key. Do not remove the red scarf.
    mask = (a > 128) & ~((r > 190) & (b > 180) & (g < 85))
    return rgba, mask.astype(np.uint8)


def poses(path, rows, cols):
    with Image.open(path) as im:
        rgba, mask = clean(im)
    h, w = mask.shape
    count, labels, stats, _ = cv2.connectedComponentsWithStats(mask, 8)
    cells = {}
    for i in range(1, count):
        x, y, dx, dy, area = map(int, stats[i])
        if area < w*h/(rows*cols)*.025:
            continue
        cell = int((y+dy/2)*rows/h)*cols + int((x+dx/2)*cols/w)
        if cell in cells:
            raise ValueError(f"{path} cell {cell+1}: multiple large components")
        # Actual connected outlines can cross nominal cell boundaries.
        cut = rgba[y:y+dy, x:x+dx].copy()
        inside = labels[y:y+dy, x:x+dx] == i
        cut[~inside] = 0
        cut[inside, 3] = 255
        cells[cell] = Image.fromarray(cut), (x, y, dx, dy)
    missing = sorted(set(range(rows*cols)) - cells.keys())
    if missing:
        raise ValueError(f"{path} missing or joined cells {[i+1 for i in missing]}")
    return [cells[i] for i in range(rows*cols)]


def limit_palette(im, colors):
    rgba = np.array(im)
    rgb = im.convert("RGB").quantize(colors=colors, dither=Image.Dither.NONE).convert("RGBA")
    rgb.putalpha(Image.fromarray(rgba[:,:,3]))
    return rgb


def portraits():
    for name in ("yanling", "maoqi"):
        src = ROOT / "raw_assets/fighters" / name / "portrait.png"
        out = OUTPUT / name / "assets"
        out.mkdir(exist_ok=True)
        im, _ = poses(src, 1, 1)[0]
        im.thumbnail((320,400), Image.Resampling.LANCZOS)
        portrait = limit_palette(im, 128)
        portrait.save(out / "portrait.png")
        # Horizontal close-up from the existing face, preserving its original orientation.
        w, h = im.size
        top = int(h*.065)
        portrait.crop((0, top, w, top+round(w*.395))).save(out / "ult_cutin.png")


def export_study(material):
    tiles = []
    report = []
    hashes = set()
    # Anchor shifts (source px): account for the leftward scarf and a forward lunge.
    for n, prefix in enumerate(SOURCES):
        matches = list(material.glob("exec-"+prefix+"*.png"))
        if len(matches) != 1:
            raise ValueError(f"{material} expected one source with prefix {prefix}")
        for i, (im, box) in enumerate(poses(matches[0], 4, 4)):
            x, y, w, h = box
            scale = 84 / (289, 285, 278, 281)[n]
            tile = im.resize((round(w*scale),round(h*scale)), Image.Resampling.NEAREST)
            # Locate contact by the bounding center of the soles, not by the scarf or blade.
            alpha = np.asarray(tile)[:,:,3]
            xs = np.flatnonzero(alpha[-4:].any(axis=0))
            center = round((int(xs[0])+int(xs[-1]))/2)
            if n == 0 and i >= 4 or n == 1 and i < 8 or n == 3 and 4 <= i <= 11:
                center = tile.width//2
            pos = FOOT[0]-center, FOOT[1]-tile.height
            if pos[0] < 0 or pos[0]+tile.width > SIZE[0] or pos[1] < 0:
                raise ValueError(f"{prefix} pose {i+1} exceeds {SIZE}")
            canvas = Image.new("RGBA", SIZE)
            canvas.paste(tile, pos)
            digest = hashlib.sha256(canvas.tobytes()).hexdigest()
            if digest in hashes:
                raise ValueError(f"duplicate pose {prefix} {i+1}")
            hashes.add(digest)
            tiles.append(canvas)
            report.append(dict(source=matches[0].name, cell=i+1, source_bounds=box,
                               anchor=FOOT, placed_at=pos, placed_size=tile.size))
    atlas = Image.new("RGBA", (SIZE[0]*8, SIZE[1]*8))
    for i, tile in enumerate(tiles):
        atlas.paste(tile, (SIZE[0]*(i%8), SIZE[1]*(i//8)))
    atlas = limit_palette(atlas, 96)
    out = OUTPUT / "yanling/assets/study"
    out.mkdir(exist_ok=True)
    atlas.save(out / "poses.png")
    (out/"sources.json").write_text(json.dumps(report,indent=2), "utf-8")
    # Review strips are deliberately separate from the release sheet.
    groups = {"idle": [0,1,2,3], "walk":list(range(4,12)), "dash":list(range(12,16)),
              "jump": list(range(16,24)), "crouch": list(range(24,28)), "guard": [28,29,30,31],
              "strike": list(range(32,36)), "heavy":list(range(36,40)),
              "lunge":list(range(40,44)), "low":list(range(44,48)),
              "hit": list(range(48,52)), "knockdown":list(range(52,56)),
              "wakeup":list(range(56,60)), "victory":list(range(60,64))}
    assert sorted(i for seq in groups.values() for i in seq) == list(range(len(tiles)))
    (out/"groups.json").write_text(json.dumps(groups,indent=2), "utf-8")
    frames, times = [], []
    for key, seq in groups.items():
        for i in seq:
            x, y = i%8*SIZE[0], i//8*SIZE[1]
            frame = atlas.crop((x,y,x+SIZE[0],y+SIZE[1]))
            back = Image.new("RGB",SIZE,(23,28,44))
            back.paste(frame, mask=frame.getchannel("A"))
            frames.append(back.resize((384,256), Image.Resampling.NEAREST))
            times.append(260 if i==seq[-1] else (160 if key=="idle" else 100))
    frames[0].save(PREVIEW/"yanling_source_review.gif",save_all=True,append_images=frames[1:],duration=times,loop=0)
    print(f"{len(hashes)} distinct source poses. Review only, no missing attacks fabricated.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--material", type=Path, default=ROOT.parent/"material")
    parser.add_argument("--inspect", type=Path)
    parser.add_argument("--rows", type=int, default=2)
    parser.add_argument("--cols", type=int, default=4)
    args = parser.parse_args()
    if args.inspect:
        for i, (_,box) in enumerate(poses(args.inspect, args.rows, args.cols)):
            print(i+1,box)
    else:
        PREVIEW.mkdir(exist_ok=True)
        portraits()
        export_study(args.material)
