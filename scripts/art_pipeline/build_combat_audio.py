"""Build the two v3 fighter banks and loopable soundscapes. No music."""
import json
import math
import random
from generate_sfx import ROOT, SAMPLE_RATE, make_buffer, mix_sweep, mix_noise, write_wav


def output(package, key, samples):
    data = json.loads((ROOT / 'content' / package / ('fighter.json' if package.startswith('fighters/') else 'stage.json')).read_text('utf-8'))
    path = ROOT / data['audio'][key].removeprefix("res://")
    write_wav(path, samples)


def ambience(rail):
    # Periodic filters and integer cycle counts allow seamless looping.
    duration = 8
    rng = random.Random(890 if rail else 891)
    buf = make_buffer(duration)
    gust = rumble = 0.0
    for i in range(-SAMPLE_RATE, len(buf)):
        t = (i % len(buf)) / SAMPLE_RATE
        gust = .955 * gust + .045 * rng.uniform(-1, 1)
        rumble = .995 * rumble + .005 * rng.uniform(-1, 1)
        s = math.tau * t
        if rail:
            sound = gust * (.33 + .10 * math.sin(.5*s)) + rumble * 1.8
            sound += .038 * math.sin(69*s + 0.2*math.sin(s))
        else:
            sound = rumble * 2.2 + gust * (.16 + .12*math.cos(.25*s))
            sound += .064 * math.sin(47*s) + .025 * math.sin(94*s + math.sin(.375*s))
        if i >= 0:
            buf[i] = sound
    # Crossfade a short seam before the first mechanical transient.
    for i in range(240):
        buf[i] = buf[i] * i/240 + buf[-1] * (1-i/240)
    if rail:
        for n in range(16):
            for k in (0, 1):
                t = n*.5 + .05 + k*.086
                mix_noise(buf, .13, n*2+k, smooth=.58, start_s=t, dur_s=.06)
                mix_sweep(buf, 137, 52, .09, start_s=t, dur_s=.10)
    else:
        for t in (.84, 4.63):
            mix_noise(buf, .13, int(t*100), attack=.14, smooth=.76, start_s=t, dur_s=1.26)
    return buf


def build():
    rail, docks = "stages/sky_rail", "stages/ember_docks"
    output(rail, 'ambient_hum', ambience(True))
    output(docks, 'ambient_hum', ambience(False))
    bounce = make_buffer(.55)
    mix_sweep(bounce, 175, 43, .82, power=3)
    mix_noise(bounce, .78, 72, smooth=.24, dur_s=.19)
    for freq in [481, 743, 1147]:
        mix_sweep(bounce, freq, freq*.93, .09, start_s=.038)
    mix_noise(bounce, .28, 71, smooth=.64, start_s=.09, attack=.03)
    output(rail, 'wall_bounce', bounce)
    for key, start, end in [('hazard_warn', 460, 320), ('buff_pickup', 340, 1280)]:
        buf = make_buffer(.5)
        mix_sweep(buf, start, end, .38, 'tri', attack=.012)
        mix_sweep(buf, start*2.03, end*2.03, .12, start_s=.05)
        mix_noise(buf, .13, 46, smooth=.7)
        output(docks, key, buf)
    # (duration, transient, low-end impact, high frequency)
    specs = {
        "swing": (.17, .70, .00, 720), "heavy_swing": (.28, .83, .04, 460),
        "light_hit": (.17, .75, .46, 1550), "heavy_hit": (.36, .85, .85, 1130),
        "special": (.42, .72, .20, 1020), "launcher": (.49, .91, .55, 1440),
        "super": (.86, .87, .42, 1650), "final_hit": (.91, .98, 1.0, 1850),
    }
    for machine, name in enumerate(("yanling", "maoqi")):
        for i, (key, (dur, noise, impact, freq)) in enumerate(specs.items()):
            buf = make_buffer(dur)
            windup = .12 if key == "super" else (.035 if i < 2 else .002)
            mix_noise(buf, noise, 30*machine+i, attack=windup, smooth=.52 if machine else .28)
            if impact:
                mix_sweep(buf, 176 if machine else 236, 38 if machine else 61, impact, power=3.8)
            if machine:
                for k, hz in enumerate([freq*.39, freq*.85, freq*1.26]):
                    mix_sweep(buf, hz, hz*.87, .19/(1+k), start_s=.012*k, power=3)
                mix_noise(buf, .5, 99+i, attack=.014, smooth=.72, start_s=dur*.25)
                mix_sweep(buf, 97, 49, .33, start_s=dur*.16)
            else:
                mix_sweep(buf, freq*.43, freq, .12, attack=windup, power=1.7)
                mix_sweep(buf, freq*1.76, freq*.63, .08, start_s=dur*.08)
                mix_noise(buf, .34, 145+i, smooth=.77, start_s=dur*.1)
            if key == 'final_hit':
                mix_sweep(buf, 88, 31, .57, start_s=.08)
                mix_noise(buf, .57, 177+machine, start_s=.075, smooth=.42)
            output('fighters/'+name, key, buf)


if __name__ == '__main__':
    build()
