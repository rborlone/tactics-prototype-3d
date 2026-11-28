import sys, shutil, time
from gradio_client import Client

PROMPT = ("Full body character concept art, front view, A-pose with arms slightly away from the body, "
    "legs apart, plain light gray studio background, even soft lighting, no shadows on the ground. "
    "Heavily armored futuristic space marine, realistic game-ready design. Bulky power armor in matte steel blue "
    "with worn paint and scratches, oversized layered shoulder pauldrons with gold trim, broad barrel chest plate "
    "with a small glowing cyan core, dark fabric tabard hanging from the belt, large knee guards, armored forearms "
    "and thick gauntlets, heavy boots, rounded helmet with a wide glowing cyan visor and a vented mouth grille, "
    "backpack with twin exhaust pipes. Hands empty, no weapon, open hands. Photorealistic materials, high detail, 3D render.")

seeds = [int(s) for s in sys.argv[1:]] or [11, 22, 33]
c = Client("black-forest-labs/FLUX.1-schnell", verbose=False)
for seed in seeds:
    t0 = time.time()
    try:
        res = c.predict(prompt=PROMPT, seed=seed, randomize_seed=False, width=768, height=1024,
                        num_inference_steps=4, api_name="/infer")
        path = res[0] if isinstance(res, (list, tuple)) else res
        if isinstance(path, dict): path = path.get("path")
        out = "soldier_ref_%d.webp" % seed
        shutil.copy(path, out)
        print("OK seed", seed, "->", out, "(%.0fs)" % (time.time() - t0))
    except Exception as e:
        print("ERROR seed", seed, type(e).__name__, str(e)[:250])
        break
