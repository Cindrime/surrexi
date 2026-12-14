#!/usr/bin/env python3
"""Addestramento LoRA di Mira su più schede: un processo per scheda (torchrun), ognuno con la sua copia FP8 del
modello, lotti divisi fra i processi, all_reduce NCCL dei soli gradienti LoRA dopo l'accumulo. Solo misura.
Uso: torchrun --nproc_per_node N misura_ddp.py   Variabili: LOTTO_TOKEN, ACC, PASSI_MAX, USCITA_JSON"""
import json, os, sys, time
rank, mondo = int(os.environ["LOCAL_RANK"]), int(os.environ["WORLD_SIZE"])
os.environ["CUDA_VISIBLE_DEVICES"] = str(rank)   # ogni processo vede solo la sua scheda (niente device_map «auto»)
sys.path.insert(0, "/workspace/r/codice")
import torch, torch.distributed as dist
import addestra_mira as A

if os.environ.get("BACKEND") == "gloo":   # solo per la prova a secco su CPU
    dist.init_process_group("gloo")
else:
    dist.init_process_group("nccl", device_id=torch.device("cuda:0"))
DEV = "cpu" if os.environ.get("BACKEND") == "gloo" else "cuda:0"
ACC = int(os.environ.get("ACC", "2")); PASSI_MAX = int(os.environ.get("PASSI_MAX", "12"))
A.MAX_TOKEN = int(os.environ.get("MAX_TOKEN", "4096"))
t0 = time.time(); p = A.carica(); caricamento = time.time() - t0
par = [x for x in p.parameters() if x.requires_grad]
opt = torch.optim.AdamW(par, lr=1e-4, weight_decay=0.0)
p.train(); pad = A.tok.pad_token_id if A.tok.pad_token_id is not None else A.tok.eos_token_id
passi, tok, veri, persi = [], 0, 0, 0
dist.barrier(); torch.cuda.synchronize(); t = time.time()
mio = (g for i, g in enumerate(A.lotti()) if i % mondo == rank)   # stessi lotti mescolati uguali: ognuno i suoi
for i, (ids, lab) in enumerate(mio):
    ids, lab = ids.to("cuda:0"), lab.to("cuda:0")
    (p(input_ids=ids, labels=lab).loss / ACC).backward()
    tok += ids.numel(); veri += int((ids != pad).sum())
    if (i + 1) % ACC:
        continue
    piatto = torch.cat([x.grad.reshape(-1) for x in par]); dist.all_reduce(piatto); piatto /= mondo
    k = 0
    for x in par:
        n = x.numel(); x.grad.copy_(piatto[k:k + n].view_as(x)); k += n
    torch.nn.utils.clip_grad_norm_(par, 1.0); opt.step(); opt.zero_grad(set_to_none=True)
    torch.cuda.synchronize(); ora = time.time()
    passi.append({"s": ora - t, "token": tok, "veri": veri}); t = ora
    if len(passi) >= PASSI_MAX:
        break
# tutti i processi si fermano allo stesso numero di passi (il più corto)
n = torch.tensor([len(passi)], device=DEV); dist.all_reduce(n, op=dist.ReduceOp.MIN); n = int(n)
ps = passi[1:n]
sec = torch.tensor([sum(x["s"] for x in ps)], device=DEV, dtype=torch.float64)
dt = torch.tensor([ps[-1]["token"] - passi[0]["token"], ps[-1]["veri"] - passi[0]["veri"]], device=DEV, dtype=torch.float64)
dist.all_reduce(dt); dist.all_reduce(sec, op=dist.ReduceOp.MAX)
picco = torch.tensor([torch.cuda.max_memory_allocated() / 2**30], device=DEV); dist.all_reduce(picco, op=dist.ReduceOp.MAX)
if rank == 0:
    s = float(sec)
    r = {"schede": mondo, "lotto_token": int(os.environ.get("LOTTO_TOKEN", "4096")), "accumulo_per_scheda": ACC,
         "passi_misurati": len(ps), "tok_al_s_totali": round(float(dt[0]) / s), "tok_veri_al_s_totali": round(float(dt[1]) / s),
         "tok_al_s_per_scheda": round(float(dt[0]) / s / mondo), "s_al_passo": round(s / len(ps), 2),
         "picco_allocato_gb_per_scheda": round(float(picco), 1), "caricamento_s": round(caricamento),
         "metodo": "torchrun, NCCL, una copia FP8 per scheda, all_reduce dei soli gradienti LoRA"}
    print("RISULTATO", r, flush=True)
    json.dump(r, open(os.environ["USCITA_JSON"], "w"), indent=1)
dist.destroy_process_group()
