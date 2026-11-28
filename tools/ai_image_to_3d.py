import shutil, sys, time
from gradio_client import Client, handle_file

src = sys.argv[1]
out = sys.argv[2]
seed = int(sys.argv[3]) if len(sys.argv) > 3 else 0
t0 = time.time()
c = Client("trellis-community/TRELLIS", verbose=False, httpx_kwargs={"timeout": 600})
print("conectado (%.0fs)" % (time.time() - t0), flush=True)
c.predict(api_name="/start_session")
pre = c.predict(image=handle_file(src), api_name="/preprocess_image")
pre_path = pre["path"] if isinstance(pre, dict) else pre
print("fondo quitado ->", pre_path, "(%.0fs)" % (time.time() - t0), flush=True)
shutil.copy(pre_path, out.replace(".glb", "_pre.png"))
res = c.predict(image=handle_file(pre_path), multiimages=[], seed=seed,
                ss_guidance_strength=7.5, ss_sampling_steps=12,
                slat_guidance_strength=3.0, slat_sampling_steps=12,
                multiimage_algo="stochastic", mesh_simplify=0.95, texture_size=1024,
                api_name="/generate_and_extract_glb")
print("resultado:", [type(r).__name__ for r in res], flush=True)
glb = None
for r in res[::-1]:
    p = r if isinstance(r, str) else (r.get("path") if isinstance(r, dict) else None)
    if p and p.endswith(".glb"):
        glb = p
        break
if glb:
    shutil.copy(glb, out)
    print("OK GLB guardado:", out, "(%.0fs)" % (time.time() - t0))
else:
    print("no se encontró GLB en el resultado:", res)
