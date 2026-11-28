"""Descarga assets realistas de Poly Haven (licencia CC0, uso libre incluso comercial).

Uso:
    python3 tools/fetch_polyhaven.py <carpeta_destino>

Baja una selección fija (ver abajo) a 1k de resolución:
    <destino>/models/<id>/...       modelos glTF con sus texturas
    <destino>/textures/<id>_*.jpg   texturas PBR (diffuse, normal GL, ARM = AO/rugosidad/metal)
    <destino>/hdri/<id>_1k.hdr      cielo HDR
Solo se conecta a api.polyhaven.com y dl.polyhaven.org. Es idempotente: no repite lo ya bajado.
Fuente y licencia: https://polyhaven.com/license
"""
import json
import os
import sys
import urllib.request

OUT = sys.argv[1] if len(sys.argv) > 1 else "."
UA = "godot-prototype-asset-fetch/1.0"
ALLOWED = ("https://api.polyhaven.com/", "https://dl.polyhaven.org/")
RES = "1k"

MODELS = [
    "old_military_crate", "wooden_military_crate", "ammo_box", "wooden_crate_01",
    "concrete_road_barrier", "concrete_road_barrier_02",
    "boulder_01", "namaqualand_boulder_02", "namaqualand_boulders_01", "namaqualand_cliff_01",
    "barrel_03", "metal_jerrycan", "propane_tank", "old_military_compressor",
]
TEXTURES = ["aerial_sand", "rock_ground_02", "concrete_floor_01", "rust_coarse_01"]
TEXTURE_MAPS = [("Diffuse", "diff"), ("nor_gl", "nor"), ("arm", "arm")]
HDRIS = ["industrial_sunset_02_puresky"]


def fetch(url):
    if not url.startswith(ALLOWED):
        raise ValueError("URL no permitida: " + url)
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def manifest(asset_id):
    return json.loads(fetch("https://api.polyhaven.com/files/" + asset_id))


def save(path, url):
    if os.path.exists(path) and os.path.getsize(path) > 0:
        return 0
    os.makedirs(os.path.dirname(path), exist_ok=True)
    data = fetch(url)
    with open(path, "wb") as f:
        f.write(data)
    return len(data)


def main():
    total = 0
    for mid in MODELS:
        g = manifest(mid)["gltf"][RES]["gltf"]
        base = os.path.join(OUT, "models", mid)
        total += save(os.path.join(base, os.path.basename(g["url"])), g["url"])
        for rel, info in g.get("include", {}).items():
            total += save(os.path.join(base, rel), info["url"])
        print("modelo", mid)
    for tid in TEXTURES:
        m = manifest(tid)
        for key, short in TEXTURE_MAPS:
            info = m[key][RES]
            fmt = "jpg" if "jpg" in info else "png"
            total += save(os.path.join(OUT, "textures", "%s_%s.%s" % (tid, short, fmt)), info[fmt]["url"])
        print("textura", tid)
    for hid in HDRIS:
        info = manifest(hid)["hdri"][RES]["hdr"]
        total += save(os.path.join(OUT, "hdri", "%s_%s.hdr" % (hid, RES)), info["url"])
        print("hdri", hid)
    print("descargado: %.1f MB" % (total / 1e6))


main()
