"""Rebuild the sky rail and ember docks from independent source plates.

Examples:
    py scripts/art_pipeline/build_stages.py
    py scripts/art_pipeline/build_stages.py --stage sky_rail
    py scripts/art_pipeline/build_stages.py --preview <Godot console executable>
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import random
import subprocess
import tempfile

from PIL import Image, ImageDraw, ImageOps

ROOT = Path(__file__).resolve().parents[2]
STAGES = ROOT / "content/stages"
RAW = ROOT / "raw_assets/stages"
PREVIEW = ROOT / "preview"
FRAMES = 12
TRANSPARENT = (0, 0, 0, 0)


def plate(width: int, height: int):
    image = Image.new("RGBA", (width, height), TRANSPARENT)
    return image, ImageDraw.Draw(image)


def sheet(tiles: list[Image.Image]) -> Image.Image:
    w, h = tiles[0].size
    if len(tiles) != FRAMES or any(im.size != (w, h) or not im.getbbox() for im in tiles):
        raise ValueError("An animated stage layer requires 12 matching non-empty frames")
    atlas = Image.new("RGBA", (w * FRAMES, h))
    for i, tile in enumerate(tiles):
        atlas.paste(tile, (w * i, 0))
    return atlas


def steam_stack(warm: bool) -> Image.Image:
    """Overlapping puffs expand, shear downwind and dissipate at the top."""
    tiles = []
    color = (255, 248, 228) if warm else (180, 180, 220)
    rim = (244, 202, 177) if warm else (255, 142, 83)
    for frame in range(FRAMES):
        im, _ = plate(88, 96)
        for i in range(9):
            t = ((frame / FRAMES + i / 9.0) % 1.0)
            x = round(44 - 26 * t + (i % 3 - 1) * 7 * t)
            y = round(94 - 80 * t)
            radius = round(1.5 + 14.5 * t)
            alpha = round(140 * (1.0 - t) ** 1.5)
            cloud, d = plate(*im.size)
            for j, (dx, dy, scale) in enumerate([(-.7, .2, .6), (.55, -.27, .8), (0, 0, 1)]):
                r = round(radius * scale)
                xx = round(x + radius * dx)
                yy = round(y + radius * dy)
                b = (xx - r, yy - r, xx + r, yy + r)
                d.ellipse(b, (*color, alpha))
                if j != 2:
                    d.arc(b, 40, 135, (*rim, alpha), 2)
            im.alpha_composite(cloud)
        tiles.append(im)
    return sheet(tiles)


def bumper() -> Image.Image:
    im, d = plate(56, 80)
    dark, brass = "#192335", "#d48140"
    light, iron = "#ffdf80", "#34475b"
    # Bolted housing and a ridged pneumatic cylinder.
    d.polygon([(-1, 17), (16, 17), (28, 26), (28, 65), (35, 73), (35, 79), (-1, 79)], dark)
    for y, c in [(19, "#899fad"), (23, iron), (35, dark), (42, "#667f80"), (45, "#263444")]:
        d.rectangle((0, y, 20, 69), c)
    for x in range(3, 23, 5):
        d.rectangle((x, 25, x + 2, 36), dark)
    for y in [11, 48]:
        d.rectangle((20, y, 49, y + 17), dark)
        d.rectangle((22, y + 2, 44, y + 13), "#507180")
        d.rectangle((22, y + 3, 44, y + 5), "#c6dcce")
        for x in range(23, 41, 5):
            d.rectangle((x, y + 1, x + 2, y + 15), dark)
            d.line((x, y + 2, x, y + 6), "#8c9284")
    d.polygon([(36, 7), (43, 0), (52, 0), (55, 3), (55, 68), (49, 76), (35, 76)], dark)
    d.polygon([(38, 8), (44, 2), (51, 2), (53, 4), (53, 68), (47, 73), (38, 73)], brass)
    d.line([(38, 18), (38, 8), (44, 2), (51, 2)], light, 2)
    d.rectangle((46, 23, 55, 47), dark)
    d.rectangle((40, 9, 43, 65), "#854539")
    for y in [10, 16, 52, 58, 64]:
        d.polygon([(46, y), (53, y - 4), (53, y - 2), (46, y + 3)], "#452d34")
    for x, y in [(23, 12), (24, 50), (36, 9), (40, 65)]:
        d.ellipse((x, y, x + 5, y + 5), dark)
        d.rectangle((x + 1, y + 1, x + 3, y + 3), "#9db4ac")
    d.rectangle((0, 71, 49, 79), dark)
    d.rectangle((0, 72, 47, 73), "#8da490")
    d.rectangle((16, 64, 36, 72), dark)
    d.line((17, 64, 35, 64), brass)
    return im


def flywheel() -> Image.Image:
    """A 12-tooth wheel completes one pitch in 12 frames."""
    tiles = []
    for f in range(FRAMES):
        im, d = plate(88, 88)
        theta = (math.tau / 12) * f / FRAMES

        def radial(r, a):
            return (round(44 + r * math.cos(a)), round(44 + r * math.sin(a)))

        def disk(radius, color):
            d.ellipse((44-radius, 44-radius, 44+radius, 44+radius), color)

        for k in range(12):
            a = k * math.tau / 12 + theta
            tooth = [radial(r, a + off) for r, off in [(34, -.18), (43, -.11), (43, .11), (34, .18)]]
            d.polygon(tooth, "#272139", "#100e23")
            d.line([tooth[1], tooth[2]], "#da6a42" if k < 6 else "#865166", 2)
        disk(37, "#120f26")
        disk(35, "#653849")
        disk(33, "#3a253f")
        disk(28, "#151029")
        for k in range(12):
            a = k * math.tau / 12 + theta
            d.line([radial(8, a), radial(31, a)], "#442a40", 6)
            d.line([radial(14, a + .08), radial(31, a + .03)], "#835054")
            d.point(radial(31, a), "#ce6443")
        disk(13, "#160f24")
        disk(11, "#8c4141")
        disk(9, "#2c2238")
        disk(5, "#18172c")
        d.arc((10, 10, 78, 78), 12, 117, "#d87b47", 2)
        tiles.append(im)
    return sheet(tiles)


def hook() -> Image.Image:
    im, d = plate(26, 34)
    d.polygon([(1, 0), (24, 0), (24, 9), (16, 17), (9, 17), (1, 9)], "#171629")
    d.polygon([(3, 1), (22, 1), (22, 9), (16, 15), (10, 15), (3, 9)], "#996145")
    for x in [7, 14, 21]:
        d.line((x, 1, x - 5, 9), "#292139", 3)
    d.rectangle((10, 15, 15, 20), "#150d24")
    d.line([(12, 18), (16, 23), (16, 27), (13, 31), (8, 30), (6, 24)], "#100c21", 3)
    d.line([(17, 24), (17, 28), (14, 31)], "#e37945")
    return im


def molten_tap() -> Image.Image:
    """A twelve-frame overlay that tracks the actual lip and catch basin of the ornament."""
    tiles = []
    randomizer = random.Random(91)
    sparks = [(randomizer.uniform(-43.0, 43.0), randomizer.uniform(4.0, 24.0),
               randomizer.random()) for _ in range(46)]
    for i in range(FRAMES):
        im, d = plate(100, 190)
        for x, phase in [(-6, .8), (-3, .2), (0, .3), (2, .85), (5, .68)]:
            v = (i / FRAMES + phase) % 1.0
            y = round(10 + v * 64)
            d.line((50+x, y, 50+x, min(y+13, 85)), "#fffbd0" if abs(x) < 4 else "#ffab32", 2)
        for vx, height, phase in sparks:
            t = (i / FRAMES + phase) % 1.0
            x = round(50 + vx * t)
            y = round(85 - 4 * height * t * (1 - t))
            d.rectangle((x, y, x+1, y+1), (255, round(245-140*t), 75, round(255*(1-t))))
        d.ellipse((38, 83 + i%2, 62, 86), "#ffffbe")
        for k in range(6):
            size = round(14 + math.sin(k + i * math.tau / FRAMES) * 5)
            d.line((50-size, 88+k, 50+size, 88+k), (255, 176, 60, 80-11*k))
        # Flickering reflection in the rippled water below the furnace.
        for k in range(26):
            t = (i / FRAMES + k / 26.0) % 1.0
            x = round(50 + 10 * math.sin(1.88 * k) + 5 * math.sin(t * math.tau))
            y = 133 + round(47 * t)
            half = round(2 + 5 * t)
            d.line((x-half, y, x+half, y), (255, 162+k*3, 55, 132))
        tiles.append(im)
    return sheet(tiles)


def dock_pipes() -> Image.Image:
    im, d = plate(704, 396)
    for side in [0, 1]:
        sub, p = plate(116, 120)
        dark = "#0e0e20"
        # Three different pipe bores, fixed on brackets just behind the playable dock.
        for radius, left, top, outlet in [(16, 8, 16, 45), (10, 30, 48, 58), (7, 37, 77, 95)]:
            for fraction, c in [(1.0, dark), (.87, "#39273f"), (.66, "#4d3742"),
                                (.48, "#261d38"), (.25, "#181429")]:
                r = round(radius * fraction)
                p.line([(0, top), (outlet - 12, top), (outlet, top+12), (outlet, 120)],
                       c, 2*r, joint="curve")
            p.line([(0, top-radius+2), (outlet-10, top-radius+2), (outlet+radius-2, top+8)], "#ac5444", 2)
            p.line([(0, top-radius+3), (outlet-10, top-radius+3)], "#f89047", 1)
            for y in range(top+18, 119, 29):
                p.rectangle((outlet-radius-2, y, outlet+radius+2, y+6), dark)
                p.rectangle((outlet-radius, y+1, outlet+radius, y+3), "#624054")
                p.point((outlet+radius-3, y+1), "#ff954b")
        # Bronze outlet and a small warning lamp on the deck.
        x = [92, 77][side]
        p.rectangle((x-8, 74, x+7, 119), dark)
        p.rectangle((x-6, 78, x+5, 119), "#42344b")
        p.rectangle((x-3, 77, x-2, 110), "#8b5657")
        p.rectangle((x-10, 72, x+9, 79), dark)
        p.rectangle((x-9, 73, x+8, 75), "#b96946")
        p.rectangle((x-8, 73, x+7, 73), "#ffaf55")
        if side:
            sub = ImageOps.mirror(sub)
        im.alpha_composite(sub, (588 if side else 0, 217))
    # Moored chain fading into the dark middle, low enough to keep the fighters legible.
    for left in range(105, 602, 82):
        d.rectangle((left-2, 270, left+2, 306), "#121426")
        d.line((left-2, 270, left+2, 270), "#b97056")
        if left + 82 <= 603:
            for k in range(0, 83, 3):
                sag = round(9 * math.sin(k * math.pi / 82))
                d.line((left+k, 274+sag, left+k+2, 274+sag), "#121426", 2)
                d.point((left+k, 273+sag), "#815257")
    return im


def bridge() -> Image.Image:
    """A seamless, low-contrast distant viaduct with painted piers and signal lanterns."""
    im, d = plate(1152, 112)
    base, shadow, light = "#667e9e", "#4a638b", "#e7c29e"
    for left in range(-48, im.width, 96):
        d.pieslice((left-8, 46, left+104, 140), 180, 360, base)
        d.pieslice((left-3, 50, left+99, 143), 180, 360, shadow)
        d.pieslice((left+2, 53, left+94, 143), 180, 360, TRANSPARENT)
        d.arc((left-5, 47, left+101, 140), 182, 358, light)
        for x in (left-4, left+2):
            d.rectangle((x, 48, x+4, 112), shadow)
            d.line((x+3, 52, x+3, 112), "#8c9bad")
        d.rectangle((left-8, 42, left+9, 55), base)
        d.line((left-8, 44, left+9, 44), light)
        if left % 288 == 48:
            # Curved roof and gold finial.
            d.rectangle((left-10, 23, left+10, 42), "#59667b")
            d.rectangle((left-6, 27, left+6, 39), "#99afc0")
            d.polygon([(left-16, 20), (left-11, 21), (left-3, 17),
                       (left, 10), (left+3, 17), (left+11, 21),
                       (left+16, 20), (left+12, 25), (left-12, 25)], shadow)
            d.line([(left-15, 20), (left, 22), (left+15, 20)], light)
            d.line((left, 6, left, 16), light)
            d.rectangle((left-2, 27, left+2, 33), "#df9171")
            d.line((left, 28, left, 31), "#ffdaaf")
    d.rectangle((0, 43, im.width, 48), base)
    d.line((0, 44, im.width, 44), light)
    d.line((0, 48, im.width, 48), shadow)
    for x in range(0, im.width, 12):
        d.line((x, 39, x, 43), shadow, 2)
    d.line((0, 40, im.width, 40), base)
    im.putalpha(im.getchannel("A").point(lambda a: round(0.60*a)))
    return im


def pixel_plate(im: Image.Image, colors=128):
    """Quantize the shared scene before separating depth layers to preserve joins."""
    return im.convert("RGB").quantize(colors=colors, dither=Image.Dither.NONE).convert("RGBA")


def sky_layers(raw: Image.Image) -> dict[str, Image.Image]:
    # Matte islands by depth, leaving a generous guard band in the sky on both sides.
    # Camera parallax moves these foreground peaks by up to ten pixels.
    w, h = 848, 477
    source = raw.resize((w, h), Image.Resampling.LANCZOS).convert("RGB")
    source = Image.blend(source, Image.new("RGB", (w, h), "#749cbc"), .06)
    image = pixel_plate(source, 160)
    far = image.copy()
    mid = image.copy()
    alpha = Image.new("L", image.size, 0)
    d = ImageDraw.Draw(alpha)

    def silhouette(boundary):
        return [(round(x*w/1672), round(y*h/941)) for x, y in boundary]

    left = silhouette([(0,0), (405,0), (426,200), (561,258), (559,335), (651,360),
                       (626,488), (677,558), (572,703), (0,711)])
    right = silhouette([(1672,110), (1471,205), (1337,331), (1337,412), (1197,449),
                        (1197,480), (1062,460), (1030,552), (1099,613),
                        (1351,600), (1439,702), (1672,682)])
    # Dither-free soft edge confined to low-contrast sky around the silhouettes.
    from PIL import ImageFilter
    for contour in [left, right]:
        d.polygon(contour, 255)
    matte = alpha.filter(ImageFilter.GaussianBlur(4))
    mid.putalpha(matte)
    # Remove the occluded portions from the far plate; the safe rim is wider than camera travel.
    far.paste((78, 145, 192, 255), mask=alpha.filter(ImageFilter.MinFilter(53)))
    # Lower cumulus ribbon is a separate tile moving faster than the floating islands.
    ribbon = image.crop((0, 330, w, h))
    overlap = 64
    clouds = ribbon.crop((overlap, 0, w, ribbon.height))
    cross = Image.linear_gradient("L").rotate(90).resize((overlap, ribbon.height))
    clouds.paste(ribbon.crop((0, 0, overlap, ribbon.height)), (w-2*overlap, 0), cross)
    clouds = Image.blend(clouds, Image.new("RGBA", clouds.size, "#9bb2d3"), .18)
    bands = [max(0, min(255, (y - 4) * 9)) for y in range(ribbon.height)]
    opacity = Image.new("L", (1, ribbon.height))
    opacity.putdata(bands)
    clouds.putalpha(opacity.resize(clouds.size))
    return {"bg_far": far, "bg_mid": mid, "cloud": clouds}


def harbor_layers(raw: Image.Image) -> dict[str, Image.Image]:
    # The cable and tackle run as an articulated layer. Extract a column of adjacent
    # night sky to close the exposed hole at the winch, preserving the original boom.
    im = raw.convert("RGB").copy()
    patch = im.crop((1028, 119, 1068, 282))
    im.paste(patch, (1079, 119))
    base = im.resize((848, 410), Image.Resampling.LANCZOS)
    base = Image.blend(base, Image.new("RGB", base.size, "#352343"), .09)
    harbor = pixel_plate(base, 160)
    return {"bg_far": harbor}


def platform(image: Image.Image) -> Image.Image:
    # Sparse alpha specks outside the deck are not part of the playable surface.
    alpha = image.getchannel("A").point(lambda a: 255 if a > 190 else 0)
    box = alpha.getbbox()
    if not box:
        raise ValueError("platform.png has no opaque pixels")
    rows = [y for y in range(box[1], box[3]) if alpha.crop((0, y, image.width, y+1)).histogram()[255] > image.width * .96]
    if len(rows) < 50:
        raise ValueError("platform.png is missing the full-width deck")
    src = image.crop((0, min(rows), image.width, max(rows)+1)).convert("RGB")
    scaled = src.resize((848, 106), Image.Resampling.LANCZOS)
    return pixel_plate(scaled, 112)


def thumbnail(layers: dict[str, Image.Image], entries: list[dict]) -> Image.Image:
    out = Image.new("RGBA", (640, 360))
    for entry in entries:
        key, mode = entry["key"], entry["mode"]
        im = layers[key]
        x, y = entry.get("x", 0), entry.get("y", 0)
        x -= 80  # Central crop of the 800 px wide world.
        if mode == "bumper":
            continue
        if mode in {"pour", "steam", "spin"}:
            im = im.crop((0, 0, im.width // FRAMES, im.height))
            if mode in {"spin", "steam"}:
                x -= im.width // 2
                y -= im.height // 2 if mode == "spin" else im.height
        if mode == "swing":
            ImageDraw.Draw(out).line((x, y, x, y+65), "#120f23")
            x -= im.width // 2
            y += 65
        out.alpha_composite(im, (x, y))
        if mode == "scroll":
            out.alpha_composite(im, (x + im.width, y))
    return out.convert("RGB").resize((160, 90), Image.Resampling.LANCZOS)


def build(stage: str) -> None:
    target = STAGES / stage
    config = json.loads((target / "stage.json").read_text("utf-8"))
    builder = {"sky_rail": sky_layers, "ember_docks": harbor_layers}[stage]
    with Image.open(RAW / stage / "vista.png") as vista:
        layers = builder(vista)
    with Image.open(RAW / stage / "platform.png") as deck:
        layers["floor"] = platform(deck)
    # Reuse the approved mechanical details and animation strips without redrawing them.
    for key, asset in config["assets"].items():
        if key in layers or key == "thumbnail":
            continue
        path = ROOT / asset.removeprefix("res://")
        if not path.is_file():
            raise FileNotFoundError(f"{target}/stage.json assets.{key}: {path}")
        with Image.open(path) as src:
            layers[key] = src.convert("RGBA")
    layers["thumbnail"] = thumbnail(layers, config["layers"])
    if layers.keys() != config["assets"].keys():
        raise ValueError(f"{stage}/stage.json assets do not match generated keys: "
                         f"{layers.keys() ^ config['assets'].keys()}")
    for key, im in layers.items():
        path = ROOT / config["assets"][key].removeprefix("res://")
        if not im.getbbox():
            raise ValueError(f"{stage}/stage.json assets.{key} empty layer at {path}")
        path.parent.mkdir(parents=True, exist_ok=True)
        if key in {"bg_far", "floor", "thumbnail", "cloud"} or (key == "bg_mid" and stage == "sky_rail"):
            im.save(path, optimize=True)
    print(f"{stage}: wrote {len(layers)} layers and previews to {target}")


def render_previews(godot: str, stages: list[str]) -> None:
    PREVIEW.mkdir(exist_ok=True)
    subprocess.run([godot, "--headless", "--path", str(ROOT), "--import"], check=True)
    for stage in stages:
        with tempfile.TemporaryDirectory(dir=PREVIEW) as tmp:
            subprocess.run([godot, "--path", str(ROOT), "--position", "16000,16000",
                            "--resolution", "640x360", "--disable-vsync",
                            "--script", "res://src/render/stage_capture.gd", "--", stage, tmp], check=True)
            files = sorted(Path(tmp).glob("*.png"))
            if len(files) != 100:
                raise RuntimeError(f"{stage}: expected 100 rendered frames, got {len(files)}")
            images = []
            for name in files:
                with Image.open(name) as source:
                    images.append(source.convert("RGB"))
            images[0].save(PREVIEW / f"{stage}_preview.png")
            # A shared palette makes static objects stay still during quantization.
            palette = images[0].quantize(256)
            frames = [im.quantize(palette=palette, dither=Image.Dither.NONE) for im in images]
            frames[0].save(PREVIEW / f"{stage}_preview.gif", save_all=True, append_images=frames[1:],
                           duration=50, loop=0, optimize=False)


if __name__ == "__main__":
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("--stage", choices=("sky_rail", "ember_docks"))
    args.add_argument("--preview", metavar="GODOT", help="Also capture and export the in-engine previews")
    options = args.parse_args()
    selected = [options.stage] if options.stage else ["sky_rail", "ember_docks"]
    for stage_id in selected:
        build(stage_id)
    if options.preview:
        render_previews(options.preview, selected)
