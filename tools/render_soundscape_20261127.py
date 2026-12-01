"""Render quiet UI sounds, wood movement and reduced-peak rain from local sources."""

from argparse import ArgumentParser
from math import cos, pi
from pathlib import Path
from random import Random
from subprocess import run

from render_foley_20261127 import RATE, SOURCE, burst, decode, mix, write_clip


def render_location_details(ffmpeg: str) -> None:
    water = decode(ffmpeg, "amb_river", 43.0, 0.6, band="highpass=f=115,lowpass=f=2350")
    overlap = round(RATE * 1.65)
    river = water[overlap:]
    for i, sample in enumerate(water[:overlap]):
        t = 0.5 - 0.5 * cos(pi * i / (overlap - 1))
        tail_index = len(river) - overlap + i
        river[tail_index] = river[tail_index] * (1.0 - t) + sample * t
    wood_load = [decode(ffmpeg, "creak", 0.77, start, band="highpass=f=113,lowpass=f=1120")
                 for start in (0.04, 0.84, 1.6, 2.4)]
    bearing = decode(ffmpeg, "floorboard", 0.225, band="highpass=f=75,lowpass=f=780")
    rng = Random(1894)
    layers = [(0.0, 0.78, river)]
    turn = 0.85
    while turn < len(river) / RATE - 1.6:
        layers.append((turn, rng.uniform(0.17, 0.23), rng.choice(wood_load)))
        layers.append((turn + rng.uniform(0.31, 0.42), rng.uniform(0.09, 0.14), bearing))
        turn += rng.uniform(3.1, 4.6)
    write_clip(ffmpeg, "mill_wheel", mix(len(river), layers), -6.0, fade_edges=False)

    wick = decode(ffmpeg, "fire_crackle", 0.30, 0.34, band="highpass=f=930,lowpass=f=4400")
    holder = decode(ffmpeg, "latch", 0.14, band="highpass=f=470,lowpass=f=3300")
    write_clip(ffmpeg, "candle_wick", mix(round(RATE * 0.38), [
        (0.015, 0.36, holder), (0.075, 0.55, wick), (0.090, 0.09, burst(0.24, 261, 15, 0.37)),
    ]), -20.0)

    strike = decode(ffmpeg, "scratch", 0.19, 0.14, band="highpass=f=540,lowpass=f=5750")
    write_clip(ffmpeg, "match", mix(round(RATE * 0.42), [
        (0.018, 0.62, strike), (0.091, 0.65, wick), (0.03, 0.17, burst(0.17, 932, 24, 0.62)),
    ]), -16.0)

    wind = decode(ffmpeg, "amb_wind", 2.6, 16.8, band="highpass=f=85,lowpass=f=4800")
    middle = len(wind) * 0.43
    gust = [sample * min(1.0, i / middle, (len(wind) - 1 - i) / middle)
            for i, sample in enumerate(wind)]
    write_clip(ffmpeg, "wind_gust", gust, -10.0)

    snow_steps = []
    for idx, name in enumerate(("step_dirt", "step_dirt_2")):
        boot = decode(ffmpeg, name, 0.21, band="highpass=f=85,lowpass=f=590")
        step = mix(round(RATE * 0.35), [
            (0.0, 0.76, boot), (0.014, 0.18, burst(0.20, 563 + idx, 17, 0.27)),
            (0.084, 0.12, burst(0.18, 821 + idx, 20, 0.33)),
        ])
        snow_steps.append(step)
        suffix = "" if idx == 0 else "_2"
        write_clip(ffmpeg, "step_snow" + suffix, step, -15.0)
    write_clip(ffmpeg, "steps_snow", mix(RATE, [
        (0.018, 1.0, snow_steps[0]), (0.33, 0.90, snow_steps[1]), (0.67, 0.71, snow_steps[0]),
    ]), -16.0)


def main() -> None:
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("ffmpeg")
    parser.add_argument("original_sfx", nargs="?", type=Path, help="Folder with the original rain recordings")
    parser.add_argument("--location-details", action="store_true", help="Only render the wheel, candle, wind and snow")
    args = parser.parse_args()
    ffmpeg = args.ffmpeg
    if args.location_details:
        render_location_details(ffmpeg)
        return
    if args.original_sfx is None:
        parser.error("supply the original rain folder")

    wood = decode(ffmpeg, "tap", 0.26, band="highpass=f=165,lowpass=f=3200")
    latch = decode(ffmpeg, "latch", 0.23, band="highpass=f=240,lowpass=f=4600")
    strike = decode(ffmpeg, "blip", 0.27, band="highpass=f=150,lowpass=f=4400")
    soft_wood = decode(ffmpeg, "tap", 0.25, band="highpass=f=105,lowpass=f=1850")
    page = decode(ffmpeg, "page", 0.28, 0.09, band="highpass=f=190,lowpass=f=5200")
    write_clip(ffmpeg, "ui_select", wood, -20.5)
    write_clip(ffmpeg, "ui_confirm", mix(int(RATE * 0.36), [(0, 1, strike), (0.09, 0.17, latch)]), -18.0)
    write_clip(ffmpeg, "ui_cancel", soft_wood, -23.0)
    write_clip(ffmpeg, "ui_invalid", mix(int(RATE * 0.38), [(0, 1, latch), (0.13, 0.56, soft_wood)]), -21.0)
    write_clip(ffmpeg, "ui_switch", mix(int(RATE * 0.23), [(0, 0.53, wood), (0.035, 0.24, page)]), -22.0)
    write_clip(ffmpeg, "ui_notice", mix(int(RATE * 0.43), [(0, 0.26, strike), (0.06, 0.8, page)]), -21.0)

    door = decode(ffmpeg, "door_open", 0.51, band="highpass=f=90,lowpass=f=5400")
    hinge = decode(ffmpeg, "creak", 0.31, 0.14, band="highpass=f=180,lowpass=f=2450")
    write_clip(ffmpeg, "door_open_2", mix(int(RATE * 0.78), [(0, 1, door), (0.26, 0.27, hinge)]), -4.5)
    write_clip(ffmpeg, "latch_2", mix(int(RATE * 0.37), [(0, 0.8, latch), (0.13, 0.25, soft_wood)]), -6.0)
    wind = decode(ffmpeg, "amb_dusk", 0.86, 9.2, band="highpass=f=310,lowpass=f=2100")
    branch = decode(ffmpeg, "creak", 0.56, 0.28, band="highpass=f=265,lowpass=f=2850")
    branch_tail = mix(RATE, [(0.02, 0.31, wind), (0.17, 0.65, branch)])
    branch_tail = [sample * min(1.0, i / (0.19 * RATE), (RATE - 1 - i) / (0.20 * RATE))
                   for i, sample in enumerate(branch_tail)]
    write_clip(ffmpeg, "branch_creak", branch_tail, -11.0)

    for name, processing in (
        ("amb_rain_heavy", "highpass=f=55,equalizer=f=3600:t=o:w=2:g=-1.2,volume=-3.5dB"),
        ("amb_rain_drops", "highpass=f=45,volume=-3.75dB"),
    ):
        source = (args.original_sfx / f"{name}.ogg").resolve()
        destination = (SOURCE / f"{name}.ogg").resolve()
        if source == destination:
            raise ValueError(f"Supply a separate original recording for {name}")
        run([ffmpeg, "-nostdin", "-v", "error", "-y", "-i", str(source), "-af", processing, "-c:a", "libvorbis",
             "-q:a", "5", str(destination)], check=True)


if __name__ == "__main__":
    main()
