"""Prepare the opaque and transparent production assets from the reviewed artwork."""

import argparse
from pathlib import Path

import cv2
import numpy as np


GAME = Path(__file__).resolve().parents[1] / "game"
UI = GAME / "assets" / "ui"
CELL = 96
COLUMNS = 4
ICON_SHEETS = (
    ("jobs", 4, 4),
    ("props", 4, 4),
    ("decisions", 3, 3),
    ("extra", 3, 1),
)
WORKSTATIONS = ("water", "wood", "lamp", "ward", "fish", "chest")


def read(path):
    image = cv2.imdecode(np.fromfile(path, dtype=np.uint8), cv2.IMREAD_UNCHANGED)
    if image is None:
        raise ValueError(f"Unreadable source: {path}")
    return image


def save(path, image, quality=None):
    path.parent.mkdir(parents=True, exist_ok=True)
    options = [cv2.IMWRITE_WEBP_QUALITY, quality] if quality is not None else []
    ok, data = cv2.imencode(path.suffix, image, options)
    if not ok:
        raise ValueError(f"Could not write {path}")
    path.write_bytes(data.tobytes())


def visible_box(image, margin=3):
    if image.ndim != 3 or image.shape[2] != 4:
        raise ValueError("The art must have an alpha channel")
    pixels = cv2.findNonZero((image[:, :, 3] > 24).astype(np.uint8))
    if pixels is None:
        raise ValueError("Empty cell in a transparent texture")
    x, y, w, h = cv2.boundingRect(pixels)
    return image[max(0, y - margin):y + h + margin, max(0, x - margin):x + w + margin]


def isolate(obj):
    """Keep the intended connected prop and its nearby separated details."""
    area = obj.shape[0] * obj.shape[1]
    count, labels, stats, centers = cv2.connectedComponentsWithStats((obj[:, :, 3] > 24).astype(np.uint8))
    if count < 2:
        raise ValueError("Transparent sheet contains an empty cell")
    main = int(stats[1:, cv2.CC_STAT_AREA].argmax()) + 1
    center = centers[main]
    good = np.zeros(obj.shape[:2], dtype=np.uint8)
    for index in range(1, count):
        if index == main or (
            stats[index, cv2.CC_STAT_AREA] > area * 0.0013
            and np.linalg.norm(center - centers[index]) < max(obj.shape[:2]) * 0.57
        ):
            good[labels == index] = 1
    band = cv2.dilate(good, np.ones((3, 3), dtype=np.uint8))
    out = obj.copy()
    out[band == 0] = 0
    return visible_box(out, 4)


def resize_alpha(image, width, height):
    """Resample with a premultiplied intermediate for clean icon edges."""
    prep = image.astype(np.float32) / 255.0
    prep[:, :, :3] *= prep[:, :, 3:4]
    resized = cv2.resize(prep, (width, height), interpolation=cv2.INTER_AREA)
    resized[:, :, :3] /= np.maximum(resized[:, :, 3:4], 1e-7)
    return np.clip(resized * 255.0 + 0.5, 0.0, 255.0).astype(np.uint8)


def fit_alpha(image, max_width, max_height):
    height, width = image.shape[:2]
    scale = min(max_width / width, max_height / height)
    return resize_alpha(image, max(1, round(width * scale)), max(1, round(height * scale)))


def objects(image, columns, rows):
    height, width = image.shape[:2]
    if image.ndim != 3 or image.shape[2] != 4:
        raise ValueError("Sprite sheet lacks alpha")
    for row in range(rows):
        for col in range(columns):
            y0, y1 = round(row * height / rows), round((row + 1) * height / rows)
            x0, x1 = round(col * width / columns), round((col + 1) * width / columns)
            yield isolate(image[y0:y1, x0:x1])


def build_symbols(args):
    total = sum(w * h for _, w, h in ICON_SHEETS)
    atlas = np.zeros((CELL * ((total + COLUMNS - 1) // COLUMNS), CELL * COLUMNS, 4), dtype=np.uint8)
    size = CELL - 12
    idx = 0
    for name, cols, rows in ICON_SHEETS:
        for art in objects(read(getattr(args, name)), cols, rows):
            art = fit_alpha(art, size, size)
            h, w = art.shape[:2]
            x = (idx % COLUMNS) * CELL + (CELL - w) // 2
            y = (idx // COLUMNS) * CELL + (CELL - h) // 2
            atlas[y:y + h, x:x + w] = art
            idx += 1
    save(UI / "photo_symbols.png", atlas)


def build_plates(path):
    sheet = read(path)
    occupied = (sheet[:, :, 3] > 24).sum(axis=1) > sheet.shape[1] * 0.18
    transitions = np.diff(np.pad(occupied.astype(np.int8), (1, 1)))
    bands = [(a, b) for a, b in zip(np.flatnonzero(transitions == 1), np.flatnonzero(transitions == -1)) if b - a > sheet.shape[0] * 0.11]
    if len(bands) != 3:
        raise ValueError(f"Expected three horizontal plaques, found {bands}")
    plates = (("photo_menu_plaque.png", 560, 104), ("photo_nameplate.png", 384, 54), ("photo_leather.png", 432, 108))
    for (start, end), (name, w, h) in zip(bands, plates):
        item = visible_box(sheet[max(0, start - 5):end + 5], 3)
        save(UI / name, resize_alpha(item, w, h))


def build_stations(path, extra):
    folder = GAME / "assets" / "village" / "realistic" / "jobs"
    sheet = read(path)
    top, bottom = np.array_split(sheet, 2, axis=0)
    # The net is wider than its reference cell. The cuts follow the actual gutters.
    cuts = ([0.0, 0.318, 0.681, 1.0], [0.0, 0.214, 0.640, 1.0])
    for row, limits, names in zip((top, bottom), cuts, (WORKSTATIONS[:3], WORKSTATIONS[3:])):
        xs = [round(x * row.shape[1]) for x in limits]
        for name, left, right in zip(names, xs, xs[1:]):
            art = isolate(row[:, left:right])
            save(folder / f"{name}.png", fit_alpha(art, 220, 180))
    extra_objects = list(objects(read(extra), 3, 1))
    for name, art in zip(("ward_cracked", "ward_broken", "chest_open"), extra_objects):
        save(folder / f"{name}.png", fit_alpha(art, 210, 180))


def build_launcher(path):
    source = read(path)[:, :, :3]
    icon = GAME / "assets" / "icon"
    image = cv2.resize(source, (192, 192), interpolation=cv2.INTER_AREA)
    save(icon / "photo_launcher_192.png", image)
    # Put the important icon inside Android's 72 dp visible center with extra
    # door texture outside the foreground for launchers that apply parallax.
    foreground = np.zeros((432, 432, 4), dtype=np.uint8)
    inner = cv2.resize(source, (314, 314), interpolation=cv2.INTER_AREA)
    # Only the transition outside the safe area is feathered into the backing.
    fade = np.minimum(np.arange(314), np.arange(313, -1, -1)).clip(0, 22) * (255.0 / 22)
    foreground[59:-59, 59:-59, :3] = inner
    foreground[59:-59, 59:-59, 3] = np.minimum(fade[:, None], fade[None, :]).astype(np.uint8)
    save(icon / "photo_launcher_foreground.png", foreground)
    backing = cv2.resize(source[:, :source.shape[1] // 4], (432, 432), interpolation=cv2.INTER_AREA)
    save(icon / "photo_launcher_background.png", backing)


def build_door(key, path):
    image = read(path)[:, :, :3]
    half = image.shape[1] // 2
    prefix = "door" if key == "izba" else f"door_{key}"
    for side, left in (("closed", 0), ("open", half + 3)):
        art = image[:, left:half - 3] if left == 0 else image[:, left:]
        # Trim the shared atlas seam. Both states keep the same dimensions.
        plate = cv2.resize(art, (720, 1080), interpolation=cv2.INTER_AREA)
        save(UI / f"{prefix}_{side}.png", plate)


def build_menu_scene(key, path):
    image = read(path)[:, :, :3]
    h, w = image.shape[:2]
    plate = cv2.resize(image, (800, round(h * 800 / w)), interpolation=cv2.INTER_AREA)
    save(GAME / "assets" / "scenes" / f"menu_{key}.webp", plate, 90)


def build_porches(path):
    image = read(path)[:, :, :3]
    height, width = image.shape[:2]
    for index, key in enumerate(("izba", "mill", "cell", "wagon")):
        row, col = divmod(index, 2)
        piece = image[row * height // 2 + 2:(row + 1) * height // 2 - 2,
                      col * width // 2 + 2:(col + 1) * width // 2 - 2]
        plate = cv2.resize(piece, (768, 432), interpolation=cv2.INTER_AREA)
        save(UI / f"photo_porch_{key}.webp", plate, 92)


def main():
    parser = argparse.ArgumentParser()
    for name in ("jobs", "props", "decisions", "extra", "panels", "workstations", "logo", "menu", "launcher"):
        parser.add_argument(f"--{name}", type=Path)
    parser.add_argument("--terrain", action="append", nargs=2, metavar=("MAP", "FILE"), default=[])
    parser.add_argument("--door", action="append", nargs=2, metavar=("LOCATION", "FILE"), default=[])
    parser.add_argument("--menu-shot", action="append", nargs=2, metavar=("LOCATION", "FILE"), default=[])
    parser.add_argument("--campaign-map", type=Path)
    parser.add_argument("--porches", type=Path)
    args = parser.parse_args()
    if all(getattr(args, name) for name, _, _ in ICON_SHEETS):
        build_symbols(args)
    if args.panels:
        build_plates(args.panels)
    if args.workstations and args.extra:
        build_stations(args.workstations, args.extra)
    if args.logo:
        save(UI / "photo_logo.png", fit_alpha(visible_box(read(args.logo), 13), 1040, 250))
    if args.menu:
        image = read(args.menu)[:, :, :3]
        h, w = image.shape[:2]
        build_menu_scene("village_frost", args.menu)
        save(UI / "photo_splash.png", cv2.resize(image, (660, round(h * 660 / w)), interpolation=cv2.INTER_AREA))
    if args.launcher:
        build_launcher(args.launcher)
    for key, path in args.terrain:
        if key not in ("ground", "ground_mill", "ground_monastery", "ground_station"):
            parser.error(f"Unknown terrain map {key}")
        image = read(Path(path))[:, :, :3]
        h, w = image.shape[:2]
        plate = cv2.resize(image, (1440, round(h * 1440 / w)), interpolation=cv2.INTER_AREA)
        save(GAME / "assets" / "village" / "realistic" / "photo" / f"{key}.webp", plate, 94)
    for key, path in args.door:
        if key not in ("izba", "mill", "cell", "wagon"):
            parser.error(f"Unknown doorway {key}")
        build_door(key, Path(path))
    for key, path in args.menu_shot:
        if key not in ("ferry_frost", "pines_frost"):
            parser.error(f"Unknown menu scene {key}")
        build_menu_scene(key, Path(path))
    if args.campaign_map:
        image = read(args.campaign_map)[:, :, :3]
        save(UI / "photo_campaign_map.webp", cv2.resize(image, (960, 1440), interpolation=cv2.INTER_AREA), 93)
    if args.porches:
        build_porches(args.porches)


if __name__ == "__main__":
    main()
