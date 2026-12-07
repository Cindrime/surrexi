import json, sys, os
sys.path.insert(0, "/workspace/mira-addestramento/codice")
from transformers import AutoTokenizer
tk = AutoTokenizer.from_pretrained("/workspace/cache-huggingface/qwen4-35b-a3b-fp8", trust_remote_code=True)
chiudi = tk.convert_tokens_to_ids("</think>"); print("id chiusura", chiudi)
for path in sys.argv[1:]:
    righe = [json.loads(r) for r in open(path) if r.strip()][:4]
    for r in righe:
        msg = r["messages"]
        t = tk.apply_chat_template(msg, tokenize=True, return_dict=False)
        d = tk.apply_chat_template(msg[:-1], tokenize=True, add_generation_prompt=True, return_dict=False)
        pref = t[:len(d)] == d
        comune = next((i for i in range(min(len(t), len(d))) if t[i] != d[i]), min(len(t), len(d)))
        print("== prefisso esatto:", pref, "lungh tutto/domanda/comune:", len(t), len(d), comune)
        print("   FINE DOMANDA:", repr(tk.decode(d[-12:])))
        print("   INIZIO RISPOSTA:", repr(tk.decode(t[comune:comune + 25])))
        print("   FINE TUTTO:", repr(tk.decode(t[-8:])))
        print("   ruoli:", [m["role"] for m in msg])
