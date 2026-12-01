"""Prepara los sonidos del juego en assets/audio/ a partir de paquetes CC0 descargados.

Uso:
    python3 tools/prepare_audio.py <carpeta_fuentes>

<carpeta_fuentes> debe contener, descomprimidos:
    impact-sounds/, sci-fi-sounds/, interface-sounds/   (Kenney, https://kenney.nl, CC0)
    guns/sounds/{cz,sks,mosin,shotty}.wav                (Tabasco, opengameart.org/content/gunshot-sounds, CC0)
    music/{war_theme.ogg,march.ogg,lament.flac}          (opengameart.org, CC0; ver assets/audio/CREDITOS.md)
    voices/wilhelm_session.flac                          (sesión original del grito Wilhelm, USC/Sunset Editorial,
                                                          CC0: archive.org/details/SSE_Library_VOICES)
    voices/{grunts,cliff,wheeze,death_scream,male_scream}.flac  (misma colección: Man Grunts, Man grunts and
                                                          falls off cliff, Wheezing of dying man who's been shot,
                                                          Man's death scream, Male scream)

Necesita ffmpeg y numpy. Recorta cada disparo de las grabaciones, normaliza el volumen, convierte los efectos
a WAV mono (Godot los comprime al importar) y la música a MP3 y sintetiza lo que no está en los paquetes: viento, grillos, barrida y
el silbido de la granada.
"""
import glob
import os
import shutil
import subprocess
import sys

import numpy as np

SRC = sys.argv[1]
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "audio")
SR = 44100


def run(*args):
    subprocess.run(["ffmpeg", "-v", "error", "-y", *args], check=True)


def load(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"],
                         capture_output=True, check=True).stdout
    return np.frombuffer(raw, dtype=np.float32).copy()


def save(sig, name, peak_db=-1.0, stereo=False):
    sig = np.asarray(sig, dtype=np.float32)
    p = np.max(np.abs(sig)) or 1.0
    sig = sig / p * (10 ** (peak_db / 20))
    path = os.path.join(OUT, name)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".f32"
    sig.tofile(tmp)
    run("-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", tmp, *(["-ac", "2"] if stereo else []),
        *(["-ar", "22050"] if name.startswith("ambient/") else []), "-c:a", "pcm_s16le", path)
    os.remove(tmp)


def fade(sig, fin=0.003, fout=0.25):
    n_in, n_out = int(fin * SR), int(fout * SR)
    sig = sig.copy()
    if n_in:
        sig[:n_in] *= np.linspace(0, 1, n_in)
    if n_out:
        sig[-n_out:] *= np.linspace(1, 0, n_out) ** 2
    return sig


def onsets(sig, gap=0.4, thr=0.5):
    win = int(0.005 * SR)
    env = np.abs(sig[: len(sig) // win * win]).reshape(-1, win).max(axis=1)
    out, last = [], -1e9
    for i, v in enumerate(env):
        t = i * win / SR
        if v > thr * env.max() and t - last > gap:
            out.append(t)
        if v > thr * env.max():
            last = t
    return out


def cut_shots(src, name, length, count=3):
    sig = load(src)
    for k, t in enumerate(onsets(sig)[:count]):
        a = max(0, int((t - 0.004) * SR))
        save(fade(sig[a:a + int(length * SR)], fout=length * 0.45), "sfx/%s_%d.wav" % (name, k))


def kenney(pack, prefix, name, idx=range(5), peak_db=-1.0):
    files = sorted(glob.glob(os.path.join(SRC, pack, "**", prefix + "_*.ogg"), recursive=True))
    for k, i in enumerate(idx):
        save(load(files[i]), "sfx/%s_%d.wav" % (name, k), peak_db)


def noise(n, color="brown", seed=0):
    rng = np.random.default_rng(seed)
    w = rng.standard_normal(n)
    if color == "white":
        return w
    b = np.cumsum(w)
    b -= np.convolve(b, np.ones(4001) / 4001, mode="same")  # quita la deriva
    return b


def lowpass(sig, cutoff):
    a = np.broadcast_to(np.exp(-2 * np.pi * np.asarray(cutoff, dtype=float) / SR), sig.shape)
    out = np.empty_like(sig)
    acc = 0.0
    for i, x in enumerate(sig):  # un polo (cutoff puede variar en el tiempo); basta para estas texturas
        acc = (1 - a[i]) * x + a[i] * acc
        out[i] = acc
    return out


def seamless(sig, xf=2.0):
    """Hace un bucle sin corte: mezcla el final con el principio."""
    n = int(xf * SR)
    head, tail = sig[:n], sig[-n:]
    r = np.linspace(0, 1, n)
    mid = sig[n:-n]
    return np.concatenate([tail * (1 - r) + head * r, mid])


def wind(seconds, strength, seed):
    n = int(seconds * SR)
    t = np.arange(n) / SR
    base = lowpass(noise(n, "white", seed), 500)
    gust = 0.55 + 0.45 * np.sin(2 * np.pi * t / seconds * 3 + 1.3) * np.sin(2 * np.pi * t / seconds * 2)
    hiss = lowpass(noise(n, "white", seed + 1), 2500) - lowpass(noise(n, "white", seed + 1), 900)
    return seamless((base * gust + 0.25 * hiss * gust ** 2) * strength)


def crickets(seconds, seed):
    rng = np.random.default_rng(seed)
    n = int(seconds * SR)
    out = np.zeros(n)
    t = np.arange(int(0.05 * SR)) / SR
    chirp = np.sin(2 * np.pi * 4300 * t) * np.sin(np.pi * t / 0.05) ** 2
    for _ in range(int(seconds * 1.5)):
        start = rng.uniform(0, seconds - 0.6)
        amp = rng.uniform(0.15, 0.5)
        for j in range(rng.integers(2, 5)):  # ráfaga de 2 a 4 chirridos
            a = int((start + j * 0.07) * SR)
            out[a:a + len(chirp)] += chirp * amp
    return out


def main():
    for sub in ("sfx", "music", "ambient"):  # CREDITOS.md se conserva
        shutil.rmtree(os.path.join(OUT, sub), ignore_errors=True)
    g = os.path.join(SRC, "guns", "sounds")
    cut_shots(os.path.join(g, "sks.wav"), "shot_rifle", 1.1)
    cut_shots(os.path.join(g, "mosin.wav"), "shot_sniper", 1.4)
    cut_shots(os.path.join(g, "cz.wav"), "shot_pistol", 0.8)
    save(fade(load(os.path.join(g, "shotty.wav")), fout=0.3), "sfx/shot_shotgun_0.wav")

    kenney("impact-sounds", "footstep_snow", "step_soft", peak_db=-6)      # arena y tierra
    kenney("impact-sounds", "footstep_concrete", "step_hard", peak_db=-6)
    kenney("impact-sounds", "impactPunch_medium", "hit_body", range(4))
    kenney("impact-sounds", "impactSoft_heavy", "body_fall", range(3))
    kenney("impact-sounds", "impactMining", "ricochet", range(4), peak_db=-4)
    kenney("sci-fi-sounds", "forceField", "heal", range(1), peak_db=-4)
    kenney("interface-sounds", "click", "ui_click", range(2), peak_db=-6)
    kenney("interface-sounds", "select", "ui_select", range(1), peak_db=-6)
    kenney("interface-sounds", "switch", "overwatch", range(1), peak_db=-4)
    kenney("interface-sounds", "maximize", "turn_start", range(1), peak_db=-5)
    kenney("interface-sounds", "open", "ui_open", range(1), peak_db=-7)

    # Explosión: crujido de Kenney sobre su golpe grave.
    ex = sorted(glob.glob(os.path.join(SRC, "sci-fi-sounds", "**", "explosionCrunch_*.ogg"), recursive=True))
    low = sorted(glob.glob(os.path.join(SRC, "sci-fi-sounds", "**", "lowFrequency_explosion_*.ogg"), recursive=True))
    for k in range(2):
        a, b = load(ex[k]), load(low[k % len(low)])
        n = max(len(a), len(b))
        mix = np.pad(a, (0, n - len(a))) * 0.8 + np.pad(b, (0, n - len(b)))
        save(fade(mix, fout=0.5), "sfx/explosion_%d.wav" % k)

    # Barrida: roce de ruido que se apaga al frenar.
    n = int(0.55 * SR)
    t = np.arange(n) / SR
    scrape = lowpass(noise(n, "white", 7), 1800) - lowpass(noise(n, "white", 7), 250)
    env = np.minimum(1, t / 0.03) * np.exp(-t * 3.5) * (1 + 0.3 * np.sin(2 * np.pi * 23 * t))
    save(scrape * env, "sfx/slide_0.wav", peak_db=-4)

    # Silbido de la granada en el aire.
    n = int(0.6 * SR)
    t = np.arange(n) / SR
    wh = lowpass(noise(n, "white", 9), 1200 + 2000 * t)
    save(wh * np.sin(np.pi * t / 0.6) ** 2, "sfx/throw_0.wav", peak_db=-8)

    # Ambiente por escenario (bucles).
    save(wind(24, 1.0, 1), "ambient/wind.wav", peak_db=-3)
    night = wind(24, 0.5, 3)
    cr = crickets(24, 4)
    save(night / np.max(np.abs(night)) * 0.6 + seamless(cr) * 0.35,
         "ambient/night.wav", peak_db=-3)
    hum = sorted(glob.glob(os.path.join(SRC, "sci-fi-sounds", "**", "spaceEngineLow_*.ogg"), recursive=True))[0]
    h = load(hum)
    reps = int(np.ceil(20 * SR / len(h)))
    save(seamless(np.tile(h, reps) * 0.7 + wind(len(h) * reps / SR + 2.1, 0.3, 5)[: len(h) * reps]), "ambient/industrial.wav", peak_db=-3)

    # Voces: la sesión de 1951 trae seis gritos del mismo actor; la toma de 27,15 s es el Wilhelm
    # (localizada por correlación espectral). Las demás son gritos de muerte normales.
    ses = load(os.path.join(SRC, "voices", "wilhelm_session.flac"))
    for k, (a, b) in enumerate([(16.62, 17.62), (19.12, 20.80), (30.70, 31.95), (34.48, 36.20)]):
        save(fade(ses[int(a * SR):int(b * SR)], fout=0.15), "sfx/death_scream_%d.wav" % k, peak_db=-3)
    save(fade(ses[int(27.15 * SR):int(28.45 * SR)], fout=0.12), "sfx/wilhelm_0.wav", peak_db=-2)
    v = os.path.join(SRC, "voices")
    extra = [("death_scream.flac", 0.0, 2.3), ("male_scream.flac", 0.0, 2.0)]
    for k, (f, a, b) in enumerate(extra, start=4):
        x = load(os.path.join(v, f))
        save(fade(x[int(a * SR):int(b * SR)], fout=0.35), "sfx/death_scream_%d.wav" % k, peak_db=-3)

    # Estertores de muerte (cuando no grita): respiración de un herido de bala.
    wz = load(os.path.join(v, "wheeze.flac"))
    for k, (a, b) in enumerate([(0.30, 1.65), (2.04, 3.56), (6.23, 6.95)]):
        save(fade(wz[int(a * SR):int(b * SR)], fout=0.2), "sfx/death_groan_%d.wav" % k, peak_db=-4)

    # Quejidos al recibir daño: los 6 gruñidos más fuertes de "Man Grunts" (0,3 a 1,1 s) y 2 del acantilado.
    gr = load(os.path.join(v, "grunts.flac"))
    segs = [(0.298, 0.611), (1.534, 2.462), (3.653, 4.203), (4.989, 5.802), (6.889, 7.248), (7.548, 8.598),
            (9.871, 10.496), (10.513, 11.117), (13.292, 14.038), (14.378, 14.750)]
    rms = [float(np.sqrt(np.mean(gr[int(a * SR):int(b * SR)] ** 2))) for a, b in segs]
    best = sorted(range(len(segs)), key=lambda i: -rms[i])[:6]
    cl = load(os.path.join(v, "cliff.flac"))
    clips = [gr[int((segs[i][0] - 0.03) * SR):int((segs[i][1] + 0.06) * SR)] for i in sorted(best)]
    clips += [cl[int(0.50 * SR):int(1.32 * SR)], cl[int(2.43 * SR):int(3.10 * SR)]]
    for k, c in enumerate(clips):
        save(fade(c, fin=0.01, fout=0.08), "sfx/pain_%d.wav" % k, peak_db=-3)

    # Música (estéreo, tal cual).
    m = os.path.join(SRC, "music")
    os.makedirs(os.path.join(OUT, "music"), exist_ok=True)
    for src, dst in (("war_theme.ogg", "combate.mp3"), ("march.ogg", "menu.mp3"), ("lament.flac", "derrota.mp3")):
        run("-i", os.path.join(m, src), "-c:a", "libmp3lame", "-b:a", "160k", os.path.join(OUT, "music", dst))
    print("OK", sum(len(f) for _, _, f in os.walk(OUT)), "archivos en", os.path.abspath(OUT))


main()
