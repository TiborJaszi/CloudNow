"""Builds the app's own test signals: spoken channel names, noise and moving sounds.

    python3 build_media.py OUT      (macOS: uses `say`, ffmpeg, afconvert and encode_apac)

OUT/Media            what goes into the app
OUT/Media/media.json when each speaker plays and where each moving sound is
"""
import json, math, subprocess, sys, wave
from pathlib import Path

import numpy as np

RATE = 48_000
HERE = Path(__file__).parent
OUT = Path(sys.argv[1]).resolve()
WORK, MEDIA = OUT / "work", OUT / "Media"
RNG = np.random.default_rng(714)

# Channel orders. APAC uses the Atmos layouts; the others use the WAV/ffmpeg order.
ATMOS_714 = ["L", "R", "C", "LFE", "Ls", "Rs", "Lrs", "Rrs", "Ltf", "Rtf", "Ltr", "Rtr"]
ATMOS_916 = ["L", "R", "C", "LFE", "Ls", "Rs", "Lrs", "Rrs", "Lw", "Rw", "Ltf", "Rtf", "Ltm", "Rtm", "Ltr", "Rtr"]
WAV_20 = ["L", "R"]
WAV_51 = ["L", "R", "C", "LFE", "Ls", "Rs"]
WAV_71 = ["L", "R", "C", "LFE", "Lrs", "Rrs", "Ls", "Rs"]

NAMES = {
    "L": "Front left", "R": "Front right", "C": "Center", "LFE": "Subwoofer",
    "Ls": "Side left", "Rs": "Side right", "Lrs": "Rear left", "Rrs": "Rear right",
    "Lw": "Wide left", "Rw": "Wide right", "Ltf": "Top front left", "Rtf": "Top front right",
    "Ltm": "Top middle left", "Rtm": "Top middle right", "Ltr": "Top rear left", "Rtr": "Top rear right",
}
# Around the room at ear level, then around the ceiling.
WALK = ["L", "C", "R", "Rw", "Rs", "Rrs", "Lrs", "Ls", "Lw", "LFE", "Ltf", "Rtf", "Rtm", "Rtr", "Ltr", "Ltm"]


def run(*args):
    print(Path(str(args[0])).name, Path(str(args[-1])).name, flush=True)
    subprocess.run([str(a) for a in args], check=True, timeout=180)


# --- sounds -------------------------------------------------------------------------------------

def fade(signal, seconds=0.02):
    n = int(seconds * RATE)
    ramp = np.linspace(0, 1, n)
    signal = signal.copy()
    signal[:n] *= ramp
    signal[-n:] *= ramp[::-1]
    return signal


def pink(seconds):
    """Pink noise, 1/f shaped between 40 Hz and 16 kHz."""
    n = int(seconds * RATE)
    spectrum = np.fft.rfft(RNG.standard_normal(n))
    freq = np.fft.rfftfreq(n, 1 / RATE)
    shape = np.where((freq > 40) & (freq < 16_000), 1 / np.sqrt(np.maximum(freq, 1)), 0)
    noise = np.fft.irfft(spectrum * shape, n)
    return level(noise, -23)


def level(signal, rms_db, peak_db=-3):
    rms = np.sqrt(np.mean(signal ** 2))
    signal = signal * 10 ** (rms_db / 20) / rms
    peak = np.max(np.abs(signal))
    return signal * min(1, 10 ** (peak_db / 20) / peak)


def rumble(seconds):
    """A 35-80 Hz sweep for the subwoofer."""
    t = np.arange(int(seconds * RATE)) / RATE
    freq = 35 + 45 * t / seconds
    return 0.35 * fade(np.sin(2 * np.pi * np.cumsum(freq) / RATE), 0.1)


def speech(text):
    path = WORK / f"say-{text.replace(' ', '-').lower()}.wav"
    if not path.exists():
        run("say", "-v", "Samantha", "-r", "170", "-o", path, "--file-format=WAVE", f"--data-format=LEI16@{RATE}", text)
    with wave.open(str(path)) as f:
        data = np.frombuffer(f.readframes(f.getnframes()), dtype=np.int16) / 32768
    if len(data) < RATE // 4 or np.max(np.abs(data)) < 0.01:
        sys.exit(f"`say` gave no sound for {text!r}")
    return level(data, -20)


def identify(speaker, kind, seconds):
    """What one speaker plays while it is its turn."""
    out = np.zeros(int(seconds * RATE))
    if speaker == "LFE":
        sound = rumble(seconds * 0.7)
    elif kind == "voice":
        sound = speech(NAMES[speaker])
    else:
        burst = fade(pink(0.45))
        gap = np.zeros(int(0.25 * RATE))
        sound = np.concatenate([burst, gap, burst, gap, burst])
    start = int(0.15 * RATE)
    sound = sound[: len(out) - start]
    out[start:start + len(sound)] = sound
    return out


def roll_call(channels, kind, seconds):
    """Every speaker in turn. Returns the samples and who plays when."""
    order = [s for s in WALK if s in channels]
    n = int(seconds * RATE)
    samples = np.zeros((n * len(order), len(channels)), dtype=np.float32)
    sections = []
    for i, speaker in enumerate(order):
        samples[i * n:(i + 1) * n, channels.index(speaker)] = identify(speaker, kind, seconds)
        sections.append({"speaker": speaker, "start": i * seconds, "length": seconds})
    return samples, sections


# --- moving sounds --------------------------------------------------------------------------------

# Azimuth of the ear-level ring, clockwise from the front.
RING = [("C", 0), ("R", 30), ("Rs", 90), ("Rrs", 140), ("Lrs", 220), ("Ls", 270), ("L", 330)]


def gains(x, y, z):
    """Speaker gains for a point in the room: x left-right, y back-front, both -1..1; z 0 ear, 1 ceiling."""
    out = dict.fromkeys(ATMOS_714, 0.0)
    ear, top = math.cos(z * math.pi / 2), math.sin(z * math.pi / 2)
    azimuth = math.degrees(math.atan2(x, y)) % 360
    for (a, a_deg), (b, b_deg) in zip(RING, RING[1:] + [("C", 360)]):
        if a_deg <= azimuth <= b_deg:
            f = (azimuth - a_deg) / (b_deg - a_deg)
            out[a] += ear * math.cos(f * math.pi / 2)
            out[b] += ear * math.sin(f * math.pi / 2)
            break
    right = (min(max(x / 0.7, -1), 1) + 1) / 2 * math.pi / 2
    front = (min(max(y / 0.7, -1), 1) + 1) / 2 * math.pi / 2
    out["Ltf"] += top * math.cos(right) * math.sin(front)
    out["Rtf"] += top * math.sin(right) * math.sin(front)
    out["Ltr"] += top * math.cos(right) * math.cos(front)
    out["Rtr"] += top * math.sin(right) * math.cos(front)
    return [out[c] for c in ATMOS_714]


def rotor(seconds):
    t = np.arange(int(seconds * RATE)) / RATE
    blades = 0.25 + 0.75 * np.clip(np.sin(2 * np.pi * 9 * t), 0, 1) ** 2
    return level(pink(seconds) * blades + 0.02 * np.sin(2 * np.pi * 95 * t), -20)


def jet(seconds):
    t = np.arange(int(seconds * RATE)) / RATE
    whine = sum(np.sin(2 * np.pi * f * t) for f in (820, 1240, 1985)) * 0.006
    return level(pink(seconds) + whine, -20)


def chime(seconds):
    """Short bright notes: easy to locate."""
    out = np.zeros(int(seconds * RATE))
    notes = [659, 784, 988, 1175]
    step = int(0.25 * RATE)
    t = np.arange(step) / RATE
    for i in range(len(out) // step):
        f = notes[i % 4]
        out[i * step:(i + 1) * step] = np.exp(-9 * t) * (np.sin(2 * np.pi * f * t) + 0.4 * np.sin(4 * np.pi * f * t) + 0.2 * np.sin(6 * np.pi * f * t))
    return level(out, -20)


def circle(height):
    return lambda p: (math.sin(2 * math.pi * p) * 0.9, math.cos(2 * math.pi * p) * 0.9, height)


def spiral(p):
    turn = 2 * math.pi * 2.5 * p
    return 0.9 * math.sin(turn), 0.9 * math.cos(turn), 0.5 - 0.5 * math.cos(2 * math.pi * p)


def fly_over(p):
    return 0.0, 1 - 2 * p, math.sin(math.pi * p) ** 0.6


def rise(p):
    up = 0.5 - 0.5 * math.cos(2 * math.pi * p)
    return 0.0, 0.9, up


MOVES = [
    # id, title, what to listen for, sound, path, seconds per pass, passes
    ("rise", "Rise", "Climbs from the TV to the ceiling and comes back down.", chime, rise, 8, 2),
    ("overhead", "Ceiling circle", "Circles above your head and never drops to ear level.", chime, circle(1), 8, 2),
    ("flyover", "Jet fly-over", "Starts at the TV, passes overhead, leaves behind you.", jet, fly_over, 6, 2),
    ("helicopter", "Helicopter", "Spirals up around the room, then back down.", rotor, spiral, 16, 1),
    ("circle", "Ear-level circle", "Goes around you at ear level: nothing from above.", chime, circle(0), 8, 2),
]


def move(sound, path, seconds, passes):
    total = seconds * passes
    source = fade(sound(total), 0.3)
    step = RATE // 100
    knots = [gains(*path((i * step / RATE / seconds) % 1)) for i in range(len(source) // step + 1)]
    at = np.arange(len(source)) / step
    table = np.array(knots)
    samples = np.stack([source * np.interp(at, np.arange(len(table)), table[:, c]) for c in range(12)], axis=1)
    points = [[round(v, 3) for v in path((i / 20 / seconds) % 1)] for i in range(int(total * 20) + 1)]
    return samples.astype(np.float32), points


def rain(seconds=16):
    """Four seconds from the ceiling, four at ear level, twice."""
    n = int(seconds * RATE)
    samples = np.zeros((n, 12), dtype=np.float32)
    t = np.arange(n) / RATE
    above = np.clip(np.interp(t % 8, [0, 0.2, 3.8, 4, 8], [0, 1, 1, 0, 0]), 0, 1)
    around = np.clip(np.interp(t % 8, [0, 4, 4.2, 7.8, 8], [0, 0, 1, 1, 0]), 0, 1)
    for channel, gate in [(c, above) for c in ATMOS_714[8:]] + [(c, around) for c in ("L", "R", "Ls", "Rs", "Lrs", "Rrs")]:
        drops = np.zeros(n)
        hits = RNG.integers(0, n - 400, size=seconds * 220)
        drops[hits] = RNG.uniform(0.2, 1, size=len(hits)) * RNG.choice([-1, 1], size=len(hits))
        ring = np.exp(-np.arange(400) / 40) * np.sin(2 * np.pi * 3200 * np.arange(400) / RATE)
        wet = np.convolve(drops, ring)[:n]
        samples[:, ATMOS_714.index(channel)] = level(wet + 0.05 * pink(seconds), -30) * gate
    return samples


# --- encoding ---------------------------------------------------------------------------------------

def apac(samples, layout, name):
    raw = WORK / f"{Path(name).stem}.f32"
    samples.astype("<f4").tofile(raw)
    run(WORK / "encode_apac", layout, raw, MEDIA / name)


def wav(samples, layout, name):
    raw = WORK / f"{name}.f32"
    samples.astype("<f4").tofile(raw)
    path = WORK / f"{name}.wav"
    ffmpeg("-f", "f32le", "-ar", RATE, "-ch_layout", layout, "-i", raw, "-c:a", "pcm_s24le", path)
    return path


def ffmpeg(*args):
    run("ffmpeg", "-hide_banner", "-loglevel", "error", "-y", *args)


def main():
    WORK.mkdir(parents=True, exist_ok=True)
    (MEDIA / "formats").mkdir(parents=True, exist_ok=True)
    (MEDIA / "bitstream").mkdir(exist_ok=True)
    run("swiftc", "-O", HERE / "encode_apac.swift", "-o", WORK / "encode_apac")

    info = {"moves": []}
    for kind in ("voice", "noise"):
        samples, info[kind] = roll_call(ATMOS_714, kind, 3.0)
        apac(samples, "7.1.4", f"{kind}-714.mp4")
    samples, info["voice916"] = roll_call(ATMOS_916, "voice", 2.5)
    apac(samples, "9.1.6", "voice-916.mp4")

    for name, title, listen, sound, path, seconds, passes in MOVES:
        samples, points = move(sound, path, seconds, passes)
        apac(samples, "7.1.4", f"move-{name}.mp4")
        info["moves"].append({"id": name, "title": title, "listen": listen, "path": points})
    apac(rain(), "7.1.4", "move-rain.mp4")
    info["moves"].append({"id": "rain", "title": "Rain", "path": [],
                          "listen": "Four seconds from the ceiling, four around you. The two must sound clearly different."})

    voices = {}
    for key, channels, layout in (("20", WAV_20, "stereo"), ("51", WAV_51, "5.1"), ("71", WAV_71, "7.1")):
        samples, info[f"voice{key}"] = roll_call(channels, "voice", 2.5)
        voices[key] = wav(samples, layout, f"voice{key}")

    formats = MEDIA / "formats"
    for key in ("51", "71"):
        ffmpeg("-i", voices[key], "-c:a", "copy", formats / f"pcm{key}.wav")
        ffmpeg("-i", voices[key], "-c:a", "flac", formats / f"flac{key}.flac")
        ffmpeg("-i", voices[key], "-c:a", "aac", "-b:a", "512k", formats / f"aac{key}.m4a")
    run("afconvert", "-f", "m4af", "-d", "alac", voices["51"], formats / "alac51.m4a")
    ffmpeg("-i", voices["20"], "-c:a", "aac", "-b:a", "256k", formats / "aac20.m4a")
    run("afconvert", "-f", "m4af", "-d", "aach", "-b", "64000", voices["20"], formats / "heaac20.m4a")
    ffmpeg("-i", voices["20"], "-c:a", "libmp3lame", "-b:a", "320k", formats / "mp320.mp3")
    ffmpeg("-i", voices["20"], "-c:a", "libopus", "-b:a", "160k", formats / "opus20.mp4")  # afconvert hangs on Opus
    ffmpeg("-i", voices["51"], "-c:a", "ac3", "-b:a", "640k", formats / "ac351.mp4")
    ffmpeg("-i", voices["51"], "-c:a", "eac3", "-b:a", "768k", formats / "eac351.mp4")

    # Elementary streams for the passthrough files, which tools/add-media.sh wraps on the host.
    streams = OUT / "streams"
    streams.mkdir(exist_ok=True)
    ffmpeg("-i", voices["51"], "-c:a", "ac3", "-b:a", "640k", streams / "ac351.ac3")
    ffmpeg("-i", voices["51"], "-c:a", "eac3", "-b:a", "768k", streams / "eac351.eac3")
    ffmpeg("-i", voices["51"], "-c:a", "dca", "-strict", "-2", "-b:a", "1509k", streams / "dts51.dts")
    ffmpeg("-i", voices["51"], "-c:a", "truehd", "-strict", "-2", streams / "truehd51.thd")

    (MEDIA / "media.json").write_text(json.dumps(info))


if __name__ == "__main__":
    main()
