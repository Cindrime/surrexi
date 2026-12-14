#!/usr/bin/env python3
"""Addestramento di Mira su PIÙ schede insieme (programma «Addestra Mira», 14/12/2026).

Una copia completa di Mira per scheda (pesi FP8 60,2 GB + attivazioni: picco misurato 69,6 GB con 4096×2 su
80 GB), ognuna su una parte diversa dei lotti; a ogni passo i gradienti dell'adattatore si sommano fra tutte le
schede (all_reduce NCCL) e si fa lo stesso passo ovunque: è lo stesso addestramento di una scheda sola con un
lotto N volte più grande, in circa 1/N del tempo.

Riusa addestra_mira.py (tokenizer, esempi, lotti, caricamento) senza cambiarlo: ogni processo vede UNA sola
scheda (CUDA_VISIBLE_DEVICES), così «cuda:0» e la mappa {"": 0} restano giusti.
Avvio (lo fa mira-pc.sh): un processo per scheda con RANK, WORLD_SIZE, MASTER_ADDR, MASTER_PORT,
CUDA_VISIBLE_DEVICES=RANK e le stesse variabili di addestra_mira.py. Solo il processo 0 scrive passi e adattatore.
"""
import json, os, random, sys, time

CODICE = os.environ.get("CODICE", os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, CODICE)
import torch
import torch.distributed as dist

RANGO_P = int(os.environ["RANK"])
N = int(os.environ["WORLD_SIZE"])
torch.manual_seed(int(os.environ.get("SEME", "7")))   # stessa inizializzazione dell'adattatore su tutte le schede
import addestra_mira as A   # noqa: E402  (legge le variabili e carica il tokenizer)

E = os.environ.get


def scrivi(riga):
    if RANGO_P != 0:
        return
    sys.__stdout__.write(riga + "\n"); sys.__stdout__.flush()
    if E("REGISTRO_PASSI", ""):
        with open(E("REGISTRO_PASSI"), "a") as f:
            f.write(riga + "\n")


def main():
    dist.init_process_group("nccl", rank=RANGO_P, world_size=N)
    torch.cuda.set_device(0)
    t0 = time.time()
    p = A.carica()
    allenabili = [x for x in p.parameters() if x.requires_grad]
    for x in allenabili:   # per sicurezza: pesi dell'adattatore identici a quelli della scheda 0
        dist.broadcast(x.data, 0)
    print(f"[scheda {RANGO_P}] caricato in {time.time()-t0:.0f}s, memoria {torch.cuda.memory_allocated()/2**30:.1f} GB", flush=True)
    opt = torch.optim.AdamW(allenabili, lr=A.LR, weight_decay=0.0)
    p.train()
    # stessi lotti e stesso ordine su ogni processo (seme fisso): ognuno prende i suoi, in numero uguale
    random.seed(int(os.environ.get("SEME", "7")))   # stesso mescolamento dei lotti su tutti i processi
    tutti = list(A.lotti())
    pari = len(tutti) // N * N
    if RANGO_P == 0 and pari < len(tutti):
        print(f"{len(tutti) - pari} lotti in più lasciati fuori per avere lo stesso numero su ogni scheda", flush=True)
    miei = tutti[RANGO_P:pari:N]
    ACC = A.ACCUMULO
    passo, t1, perdite, visti_tot = 0, time.time(), [], 0
    for i, (ids, lab) in enumerate(miei):
        ids, lab = ids.to("cuda:0"), lab.to("cuda:0")
        perdita = p(input_ids=ids, labels=lab).loss / ACC
        perdita.backward()
        perdite.append(perdita.item() * ACC)
        visti = torch.tensor([ids.shape[0]], device="cuda:0")
        dist.all_reduce(visti)
        visti_tot += int(visti.item())
        if (i + 1) % ACC and i + 1 < len(miei):
            continue
        for x in allenabili:   # media dei gradienti fra le schede
            if x.grad is None:
                x.grad = torch.zeros_like(x)
            dist.all_reduce(x.grad)
            x.grad /= N
        torch.nn.utils.clip_grad_norm_(allenabili, 1.0)
        opt.step(); opt.zero_grad(set_to_none=True); passo += 1
        media = torch.tensor([sum(perdite[-ACC:]) / len(perdite[-ACC:])], device="cuda:0")
        dist.all_reduce(media)
        picco = torch.tensor([torch.cuda.max_memory_allocated() / 2**30], device="cuda:0")
        dist.all_reduce(picco, op=dist.ReduceOp.MAX)
        dt = time.time() - t1
        scrivi(json.dumps({"passo": passo, "perdita": round(media.item() / N, 4), "s_al_passo": round(dt / passo, 1),
                           "esempi": visti_tot, "schede": N, "picco_gb": round(picco.item(), 1), "ora": time.strftime("%H:%M:%S")}))
        if A.PASSI and passo >= A.PASSI:
            break
    dist.barrier()
    if RANGO_P == 0 and A.USCITA:
        p.save_pretrained(A.USCITA)
        json.dump({"passi": passo, "esempi": visti_tot, "schede": N, "secondi": round(time.time() - t0), "dati": A.DATI,
                   "partenza": A.PARTENZA, "rango": A.RANGO, "lr": A.LR}, open(os.path.join(A.USCITA, "giro.json"), "w"), indent=1)
        print("salvato", A.USCITA, "- esempi senza ragionamento saltati:", A.SALTATI[0], flush=True)
    dist.barrier()
    dist.destroy_process_group()


if __name__ == "__main__":
    main()
