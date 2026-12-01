"""Build the village footfalls and small props using the game's licensed Foley."""

from argparse import ArgumentParser
from array import array
from math import exp, pi, sin
from pathlib import Path
from random import Random
from subprocess import run


RATE = 32000
SOURCE = Path(__file__).resolve().parent.parent / "game" / "assets" / "sfx"


def decode(ffmpeg, name, duration, start=0, band="anull"):
    cmd = [ffmpeg, "-v", "error", "-ss", str(start), "-i", str(SOURCE / f"{name}.ogg"),
           "-t", str(duration), "-af", band, "-ar", str(RATE), "-ac", "1", "-f", "s16le", "-"]
    pcm = array("h", run(cmd, check=True, capture_output=True).stdout)
    return [sample / 32768 for sample in pcm]


def write_clip(ffmpeg, name, clip, peak_db, fade_edges=True):
    if fade_edges:
        length = len(clip)
        clip = [sample * min(1.0, i / 96, (length - 1 - i) / 640)
                for i, sample in enumerate(clip)]
    gain = 32767 * 10 ** (peak_db / 20) / max(0.0001, max(map(abs, clip)))
    pcm = array("h", [round(sample * gain) for sample in clip])
    cmd = [ffmpeg, "-v", "error", "-y", "-f", "s16le", "-ar", str(RATE), "-ac", "1", "-i", "-",
           "-c:a", "libvorbis", "-q:a", "5", str(SOURCE / f"{name}.ogg")]
    run(cmd, input=pcm.tobytes(), check=True)


def burst(duration, seed, decay, damping):
    rng = Random(seed)
    pressure = 0.0
    result = []
    for i in range(round(duration * RATE)):
        pressure += (rng.uniform(-1, 1) - pressure) * damping
        result.append(pressure * exp(-i * decay / RATE))
    return result


def mix(size, layers):
    result = [0.0] * size
    for offset, amplitude, samples in layers:
        start = round(offset * RATE)
        for i, sample in enumerate(samples[:size - start], start):
            result[i] += amplitude * sample
    return result


def main():
    parser = ArgumentParser()
    parser.add_argument("ffmpeg")
    args = parser.parse_args()
    ffmpeg = args.ffmpeg
    for variant, source in enumerate(("roof_steps", "floorboard"), 1):
        suffix = "" if variant == 1 else "_2"
        wood = decode(ffmpeg, source, 0.23, band="highpass=f=96,lowpass=f=5000")
        heel = decode(ffmpeg, source, 0.11, band="highpass=f=70,lowpass=f=1050")
        grit = burst(0.12, 10 + variant, 36, 0.51)
        dirt = mix(RATE // 4, [(0, 0.82, heel), (0.009, 0.42, grit),
                              (0.078, 0.19, burst(0.09, 55 + variant, 44, 0.28))])
        splash = decode(ffmpeg, "amb_rain_drops", 0.22, 7.5 + 2.4 * variant,
                        band="highpass=f=250,lowpass=f=5500")
        wet = mix(RATE * 3 // 10, [(0, 0.65, dirt), (0.015, 0.52, splash),
                                  (0.026, 0.12, burst(0.16, 75 + variant, 22, 0.23))])
        write_clip(ffmpeg, "step_wood" + suffix, wood, -15)
        write_clip(ffmpeg, "step_dirt" + suffix, dirt, -15)
        write_clip(ffmpeg, "step_wet" + suffix, wet, -14)

    page = mix(RATE // 2, [(0.015, 0.28, burst(0.14, 35, 17, 0.23)),
                          (0.12, 0.72, burst(0.19, 42, 22, 0.58)),
                          (0.25, 0.33, burst(0.15, 62, 39, 0.32))])
    write_clip(ffmpeg, "page", page, -19)
    latch = decode(ffmpeg, "latch", 0.21, band="highpass=f=450,lowpass=f=6600")
    chain = mix(RATE * 2 // 3, [(0, 0.64, latch), (0.095, 0.35, latch),
                                 (0.21, 0.49, latch), (0.42, 0.31, latch)])
    write_clip(ffmpeg, "chain", chain, -15)
    pop_rng = Random(509)
    crackles = [(pop_rng.uniform(0, 1.5), pop_rng.uniform(0.15, 0.67),
                 burst(0.061, 60 + i, 115 + i, 0.14 + i * 0.012))
                for i in range(17)]
    write_clip(ffmpeg, "fire_crackle", mix(RATE * 17 // 10, crackles), -16)
    drops = []
    for index, start in enumerate((0.03, 0.24, 0.55)):
        sound = []
        for i in range(RATE // 12):
            t = i / RATE
            wave = sin(2 * pi * ((977 + index * 78) * t - 430 * t * t))
            sound.append(wave * exp(-t * 83) * min(1.0, t * 780))
        drops.append((start, 0.7 - index * 0.17, sound))
    write_clip(ffmpeg, "water_drip", mix(RATE * 7 // 10, drops), -17)
    glass = decode(ffmpeg, "cup_break", 0.65, band="highpass=f=140,lowpass=f=8400")
    write_clip(ffmpeg, "glass", glass, -17)


if __name__ == "__main__":
    main()
