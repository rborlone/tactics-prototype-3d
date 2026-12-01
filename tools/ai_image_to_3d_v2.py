import shutil, sys, time
from gradio_client import Client, handle_file
src, out = sys.argv[1], sys.argv[2]
res_label = sys.argv[3] if len(sys.argv) > 3 else "512"
t0 = time.time()
try:  # con sesión de Hugging Face (hf auth login) se usa la cuota de la cuenta, no la anónima
    from huggingface_hub import get_token
    token = get_token()
except ImportError:
    token = None
print("token:", "sí" if token else "no (cuota anónima)", flush=True)
c = Client("microsoft/TRELLIS.2", token=token, verbose=False, httpx_kwargs={"timeout": 600})
print("conectado (%.0fs)" % (time.time() - t0), flush=True)
c.predict(api_name="/start_session")
pre = c.predict(input=handle_file(src), api_name="/preprocess_image")
pre_path = pre["path"] if isinstance(pre, dict) else pre
print("fondo quitado (%.0fs)" % (time.time() - t0), flush=True)
c.predict(image=handle_file(pre_path), seed=0, resolution=res_label, api_name="/image_to_3d")
print("3D generado (%.0fs)" % (time.time() - t0), flush=True)
res = c.predict(decimation_target=200000, texture_size=2048, api_name="/extract_glb")
glb = None
for r in res[::-1]:
    p = r if isinstance(r, str) else (r.get("path") if isinstance(r, dict) else None)
    if p and p.endswith(".glb"):
        glb = p; break
if glb:
    shutil.copy(glb, out); print("OK GLB:", out, "(%.0fs)" % (time.time() - t0))
else:
    print("sin GLB:", res)
