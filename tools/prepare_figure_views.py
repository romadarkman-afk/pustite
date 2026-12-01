"""Pack the approved full-figure and wardrobe sheets for Godot."""

import argparse
from pathlib import Path

import cv2
import numpy as np

from prepare_photo_art import fit_alpha, isolate, read, resize_alpha, save


ROOT = Path(__file__).resolve().parents[1] / "game" / "assets" / "folk" / "realistic"
CAST = {
    "hero": ["hero_m", "hero_f"],
    "village-a": ["f9", "f2", "f12", "f4"],
    "village-b": ["f10", "f13", "f7", "f3"],
    "village-c": ["f8", "f11", "f14", "f1"],
    "village-d": ["f5", "f6", "f15", "f16"],
    "visitors-a": ["guest_soldier", "guest_widow", "guest_merchant"],
    "visitors-b": ["guest_worker", "guest_clerk"],
}
HATS = ["top_hat", "beret", "straw", "ushanka", "flower", "jester"]
GAITS = {
    "gait-male": ("hero_m", "side", 280),
    "gait-female": ("hero_f", "side", 280),
    "gait-lida-side": ("f12", "side", 216),
    "gait-lida-rear": ("f12", "rear", 216),
    "gait-elder-side": ("f5", "side", 216),
    "gait-soldier-side": ("guest_soldier", "side", 216),
}
PROPS = [
    "lantern_classic", "lantern_copper", "lantern_green", "lantern_paper",
    "lantern_frost", "lantern_ghost", "brooch_sun", "brooch_bone",
    "brooch_seal", "tool_bucket", "tool_axe", "tool_can",
    "tool_oar", "tool_chalk",
]


def cuts(projection, count):
    """Keep the actual transparent gutter even when the cells vary a few pixels."""
    width = len(projection) / count
    result = [0]
    for i in range(1, count):
        center = round(i * width)
        radius = round(0.115 * width)
        candidates = range(center - radius, center + radius + 1)
        position = min(candidates, key=lambda x: (projection[x], abs(x - center)))
        result.append(position)
    return result + [len(projection)]


def sheet_objects(image, rows, cols):
    if image.ndim != 3 or image.shape[2] != 4:
        raise ValueError("Expected approved RGBA composition")
    solid = image[:, :, 3] >= 64
    x = cuts(solid.sum(axis=0), cols)
    y = cuts(solid.sum(axis=1), rows)
    for row in range(rows):
        for col in range(cols):
            source = image[y[row]:y[row + 1], x[col]:x[col + 1]]
            yield isolate(source)


def standing(art, height, walking=False):
    """Give each angle the same projected sole and horizontal support pivot."""
    old_h, old_w = art.shape[:2]
    # У шагов общий центр таза, чтобы передняя стопа не двигала персонажа.
    band = (0.59, 0.67) if walking else (0.89, 0.98)
    positions = np.where(art[round(old_h * band[0]):round(old_h * band[1]), :, 3] > 115)[1]
    center = round(float(np.median(positions))) if positions.size else old_w // 2
    scale = height / old_h
    art = resize_alpha(art, max(1, round(old_w * scale)), height)
    center = round(center * scale)
    half = max(center, art.shape[1] - center) + 2
    board = np.zeros((height + 2, 2 * half, 4), dtype=np.uint8)
    left = half - center
    board[0:height, left:left + art.shape[1]] = art
    return board


def pack_gait(image, key):
    name, view, height = GAITS[key]
    frames = [standing(sprite, height, walking=True) for sprite in sheet_objects(image, 4, 2)]
    width = max(frame.shape[1] for frame in frames)
    for i, frame in enumerate(frames):
        pad = (width - frame.shape[1]) // 2
        col = np.pad(frame, ((0, 0), (pad, pad), (0, 0)))
        save(ROOT / "gait" / name / f"{view}_{i}.png", col)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("sources", nargs="+", help="sheet-key=path.png")
    args = parser.parse_args()
    for spec in args.sources:
        key, name = spec.split("=", 1)
        uri = Path(name)
        art = read(uri)
        if key in GAITS:
            pack_gait(art, key)
            print(f"{key}: 8 registered")
            continue
        if key in ("props", "hats"):
            rows, cols = (4, 4) if key == "props" else (2, 3)
            names = PROPS if key == "props" else ["hat_" + hat for hat in HATS]
            figures = False
        else:
            rows, cols = (len(CAST[key]), 3 if key == "hero" else 2) if key in CAST else (3, 2)
            angles = ["front", "side", "rear"] if cols == 3 else ["side", "rear"]
            if key in CAST:
                actors = CAST[key]
            else:
                gender = "hero_f" if key.startswith("female-") else "hero_m"
                trio = HATS[:3] if key.endswith("-a") else HATS[3:]
                actors = [gender + "_" + hat for hat in trio]
            names = [actor + "_" + angle for actor in actors for angle in angles]
            figures = True
        result = list(sheet_objects(art, rows, cols))
        for name, sprite in zip(names, result):
            baked = standing(sprite, 280) if figures else fit_alpha(sprite, 112, 112)
            directory = "field" if figures else "items"
            save(ROOT / directory / (name + ".png"), baked)
        print(f"{key}: {len(names)} registered")


if __name__ == "__main__":
    main()
