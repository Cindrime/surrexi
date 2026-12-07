import os, sys
os.environ["DATI"] = sys.argv[1]; os.environ.setdefault("MAX_TOKEN", "4096")
os.environ["MODELLO"] = "/workspace/cache-huggingface/qwen4-35b-a3b-fp8"
sys.path.insert(0, "/workspace/mira-addestramento/codice")
import addestra_mira as A
for n, (t, e) in enumerate(A.esempi_liste()):
    attive = [x for x, l in zip(t, e) if l != -100]
    print("== imparato (inizio):", repr(A.tok.decode(attive[:20])), "| (fine):", repr(A.tok.decode(attive[-6:])))
    if n >= 2: break
