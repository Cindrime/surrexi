#!/usr/bin/env python3
"""Fonde due o più adattatori LoRA addestrati in parallelo sullo stesso modello base.
Metodo «cat»: i ranghi si affiancano, il risultato è ESATTAMENTE la somma dei cambiamenti di ogni adattatore
(niente approssimazioni). Provato in piccolo il 7/12/2026 su un Qwen4 MoE ridotto: perdita sui dati A e B
scesa insieme (6,24 → 5,74 e 6,25 → 5,75).
Non serve la scheda: gira su CPU con il modello «vuoto» (meta), legge solo gli adattatori.
Uso: fondi_adattatori.py USCITA ADATT1[:peso] ADATT2[:peso] ...
"""
import json, os, sys
import torch
from safetensors.torch import load_file, save_file

uscita, ingressi = sys.argv[1], sys.argv[2:]
os.makedirs(uscita, exist_ok=True)
pesi, cartelle = [], []
for x in ingressi:
    c, _, w = x.partition(":")
    cartelle.append(c); pesi.append(float(w or 1))
conf = [json.load(open(os.path.join(c, "adapter_config.json"))) for c in cartelle]
stati = [load_file(os.path.join(c, "adapter_model.safetensors")) for c in cartelle]
scale = [cf["lora_alpha"] / cf["r"] for cf in conf]
nuovo = {}
chiavi_a = sorted(k for k in stati[0] if ".lora_A." in k)
for ka in chiavi_a:
    kb = ka.replace(".lora_A.", ".lora_B.")
    A = [s[ka] for s in stati]; B = [s[kb] * (w * sc) for s, w, sc in zip(stati, pesi, scale)]
    nuovo[ka] = torch.cat(A, 0).contiguous()           # (r1+r2, in)
    nuovo[kb] = torch.cat(B, 1).contiguous()           # (out, r1+r2)  B·A = Σ w_i·s_i·B_i·A_i
for s in stati[1:]:
    assert set(s) == set(stati[0]), "gli adattatori devono avere gli stessi moduli"
r = sum(cf["r"] for cf in conf)
cf = dict(conf[0]); cf["r"] = r; cf["lora_alpha"] = r   # scala 1: le scale sono già dentro B
cf.pop("rank_pattern", None); cf.pop("alpha_pattern", None)
save_file(nuovo, os.path.join(uscita, "adapter_model.safetensors"))
json.dump(cf, open(os.path.join(uscita, "adapter_config.json"), "w"), indent=1)
json.dump({"fusi": cartelle, "pesi": pesi}, open(os.path.join(uscita, "fusione.json"), "w"), indent=1)
print("fuso", uscita, "rango", r, "moduli", len(chiavi_a))
