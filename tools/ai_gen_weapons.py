import os, shutil, sys, time
from gradio_client import Client

STYLE = ("Isolated sci-fi weapon, game asset concept render, side view slightly from three-quarter angle, "
         "weapon barrel pointing to the right, centered, plain light gray studio background, soft even lighting, "
         "no hands, no person, no shadows on the ground. Heavy industrial military design, matte dark steel "
         "with worn steel-blue paint, scratches and edge wear, gold trim details, small glowing cyan indicator lights, "
         "photorealistic PBR materials, high detail, 3D render. ")
WEAPONS = {
    "lancer": "Heavy assault rifle with a chainsaw bayonet mounted under the barrel, thick receiver and magazine.",
    "escopeta": "Short heavy double-barrel shotgun with two wide parallel barrels, chunky receiver and pump grip.",
    "longshot": "Very long sniper rifle with a large scope on top, long thin barrel and a folded bipod.",
    "hammerburst": "Medium-length burst assault rifle with a top rail, a muzzle brake and a curved magazine.",
    "pistola": "Large heavy sci-fi pistol, chunky slide and barrel, thick grip, glowing cyan strip.",
}
only = sys.argv[1].split(",") if len(sys.argv) > 1 and sys.argv[1] != "all" else list(WEAPONS)
seeds = [int(s) for s in sys.argv[2].split(",")] if len(sys.argv) > 2 else [7, 8]
tok_file = os.path.expanduser("~/.cache/huggingface/token")
token = open(tok_file).read().strip() if os.path.exists(tok_file) else None
print("token:", "encontrado" if token else "NO encontrado", flush=True)
c = Client("black-forest-labs/FLUX.1-schnell", token=token, verbose=False, httpx_kwargs={"timeout": 300})
for name in only:
    for seed in seeds:
        t0 = time.time()
        try:
            res = c.predict(prompt=STYLE + WEAPONS[name], seed=seed, randomize_seed=False, width=1024, height=768,
                            num_inference_steps=4, api_name="/infer")
            path = res[0] if isinstance(res, (list, tuple)) else res
            if isinstance(path, dict): path = path.get("path")
            shutil.copy(path, "weapons/%s_%d.webp" % (name, seed))
            print("OK", name, seed, "(%.0fs)" % (time.time() - t0), flush=True)
        except Exception as e:
            print("ERROR", name, seed, type(e).__name__, str(e)[:200], flush=True)
            sys.exit(1)
