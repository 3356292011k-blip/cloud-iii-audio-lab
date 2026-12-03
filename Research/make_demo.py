"""Create an original stereo test passage; no prerecorded or third-party audio."""
from pathlib import Path
import math
import random
import struct
import wave

root = Path(__file__).resolve().parent
output = root / "Outputs"
output.mkdir(exist_ok=True)
rate, seconds = 48000, 12
left, right = [0.0] * (rate * seconds), [0.0] * (rate * seconds)
notes = [164.81, 196.00, 246.94, 329.63, 293.66, 246.94, 196.00, 220.00]
randomizer = random.Random(31)
for event in range(24):
    frequency = notes[event % len(notes)]
    pan = (-0.85 if event % 2 == 0 else 0.85) if event < 12 else math.sin(event * 0.65) * 0.85
    gains = math.sqrt((1 - pan) / 2), math.sqrt((1 + pan) / 2)
    start = int((event * 0.45 + 0.3) * rate)
    for offset in range(int(0.85 * rate)):
        position = start + offset
        if position >= len(left):
            break
        time = offset / rate
        envelope = (1 - math.exp(-time * 550)) * math.exp(-time * 6)
        tone = (math.sin(2 * math.pi * frequency * time)
                + 0.3 * math.sin(2 * math.pi * frequency * 2 * time)
                + 0.12 * math.sin(2 * math.pi * frequency * 3 * time)) * envelope * 0.22
        tick = (randomizer.random() * 2 - 1) * math.exp(-time * 100) * 0.035
        left[position] += (tone + tick) * gains[0]
        right[position] += (tone + tick) * gains[1]
with wave.open(str(output / "stereo-source.wav"), "wb") as wav:
    wav.setparams((2, 2, rate, 0, "NONE", "not compressed"))
    wav.writeframes(b"".join(struct.pack("<hh", round(max(-1, min(1, l)) * 32767),
                                        round(max(-1, min(1, r)) * 32767))
                             for l, r in zip(left, right)))
print(output / "stereo-source.wav")
