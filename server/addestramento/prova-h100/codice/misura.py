#!/usr/bin/env python3
"""Misura la velocità dell'addestramento LoRA di Mira con più configurazioni, caricando il modello UNA volta.
Usa addestra_mira.py (carica, lotti) così com'è. Nessun salvataggio di adattatori: solo numeri.
Variabili: CONFIG="nome:MAX:LOTTO:ACC,..."  SECONDI (tetto per configurazione)  USCITA_JSON  NATIVO=1 (niente patch FP8)
"""
import json, os, sys, time, types
sys.path.insert(0, "/workspace/r/codice")
NATIVO = os.environ.get("NATIVO") == "1"
if NATIVO:   # FP8 nativo di Hopper: niente de-quantizzazione fatta da noi, decide transformers
    sys.modules["fp8_su_ampere"] = types.SimpleNamespace(attiva=lambda: None)
import torch
import addestra_mira as A

USCITA = os.environ["USCITA_JSON"]
SECONDI = float(os.environ.get("SECONDI", "45"))
PASSI_MIN = int(os.environ.get("PASSI_MIN", "8"))   # passi misurati minimi dopo il primo
risultati = {"gpu": torch.cuda.get_device_name(0), "nativo_fp8": NATIVO, "configurazioni": []}

def scrivi():
    json.dump(risultati, open(USCITA, "w"), indent=1)

t0 = time.time()
p = A.carica()
risultati["caricamento_s"] = round(time.time() - t0)
risultati["memoria_dopo_caricamento_gb"] = round(torch.cuda.memory_allocated() / 2**30, 1)
print("caricato", risultati, flush=True); scrivi()
par = [x for x in p.parameters() if x.requires_grad]
opt = torch.optim.AdamW(par, lr=1e-4, weight_decay=0.0)
p.train()
pad = A.tok.pad_token_id if A.tok.pad_token_id is not None else A.tok.eos_token_id
nomi = [n for n, x in p.named_parameters() if x.requires_grad]

for voce in os.environ["CONFIG"].split(","):
    nome, mx, lotto, acc = voce.split(":"); mx, lotto, acc = int(mx), int(lotto), int(acc)
    A.MAX_TOKEN = mx; os.environ["LOTTO_TOKEN"] = str(lotto)
    torch.cuda.empty_cache(); torch.cuda.reset_peak_memory_stats()
    r = {"nome": nome, "max_token": mx, "lotto_token": lotto, "accumulo": acc, "passi": []}
    risultati["configurazioni"].append(r)
    opt.zero_grad(set_to_none=True)
    passo, tok, veri, esempi, perdite = 0, 0, 0, 0, []
    torch.cuda.synchronize(); t_passo = time.time(); inizio = t_passo
    try:
        for i, (ids, lab) in enumerate(A.lotti()):
            ids, lab = ids.to("cuda:0"), lab.to("cuda:0")
            loss = p(input_ids=ids, labels=lab).loss / acc
            loss.backward()
            tok += ids.numel(); veri += int((ids != pad).sum()); esempi += ids.shape[0]; perdite.append(loss.item() * acc)
            if (i + 1) % acc:
                continue
            if passo == 0:   # il gradiente arriva fino al primo strato? (se no, l'addestramento sarebbe sbagliato)
                g = {n: x.grad for n, x in zip(nomi, par)}
                primo = [v for n, v in g.items() if ".layers.0." in n and "lora_B" in n]   # lora_A ha gradiente 0 al via
                r["grad_primo_strato"] = bool(primo) and all(v is not None and float(v.abs().sum()) > 0 for v in primo)
            torch.nn.utils.clip_grad_norm_(par, 1.0)
            opt.step(); opt.zero_grad(set_to_none=True); passo += 1
            torch.cuda.synchronize(); ora = time.time()
            r["passi"].append({"passo": passo, "s": round(ora - t_passo, 2), "token": tok, "token_veri": veri,
                               "esempi": esempi, "perdita": round(sum(perdite[-acc:]) / acc, 4)})
            print(nome, r["passi"][-1], flush=True)
            t_passo = ora
            if passo == 1:
                inizio = ora   # il 1° passo (preparazione esempi + compilazione) non conta
            elif passo >= PASSI_MIN + 1 and ora - inizio > SECONDI:
                break
        r["esito"] = "ok"
    except torch.cuda.OutOfMemoryError:
        r["esito"] = "OOM (memoria finita)"
        opt.zero_grad(set_to_none=True); torch.cuda.empty_cache()
    except Exception as e:
        r["esito"] = f"errore: {type(e).__name__}: {str(e)[:300]}"
        opt.zero_grad(set_to_none=True); torch.cuda.empty_cache()
    ps = r["passi"][1:]   # senza il primo passo (contiene la preparazione dei lotti)
    if ps:
        sec = sum(x["s"] for x in ps)
        t = ps[-1]["token"] - r["passi"][0]["token"]; tv = ps[-1]["token_veri"] - r["passi"][0]["token_veri"]
        r.update(tok_al_s=round(t / sec), tok_veri_al_s=round(tv / sec), s_al_passo=round(sec / len(ps), 2),
                 passi_misurati=len(ps))
    r["picco_allocato_gb"] = round(torch.cuda.max_memory_allocated() / 2**30, 1)
    r["picco_riservato_gb"] = round(torch.cuda.max_memory_reserved() / 2**30, 1)
    print("RISULTATO", {k: v for k, v in r.items() if k != "passi"}, flush=True)
    scrivi()
print("MISURA_FINITA", flush=True)
