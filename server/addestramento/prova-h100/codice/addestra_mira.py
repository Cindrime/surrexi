#!/usr/bin/env python3
"""Addestramento LoRA di Mira (Qwen4-35B-A3B) sui pesi FP8 ufficiali, su A100 (sm80) o A6000 (sm86).

Perché così (verificato il 7/12/2026):
- pesi bf16 = 113,6 GB (35B MoE + 20B n-gram + 2B MTP): non entrano in 80 GB;
- bitsandbytes 4-bit non quantizza gli esperti fusi (nn.Parameter) dei MoE: QLoRA classico non riduce nulla;
- Qwen/Qwen4-35B-A3B-FP8 = 60,2 GB: sta sulla A100; sulla A6000 solo con la tabella n-gram in RAM (NGRAM_CPU=1).
- LoRA solo sui moduli non-esperti (linear_attn, self_attn, shared_expert): sono bf16 nel checkpoint FP8 e
  llama.cpp li applica con --lora sopra il Q4_K_M di Mira senza rifare il modello.

Variabili:
  MODELLO      cartella dei pesi FP8 (default /workspace/mira-addestramento/base-fp8)
  DATI         uno o più JSONL separati da ':' (formato prepara_dataset.py: messages[...], compito)
  USCITA       cartella dell'adattatore di questo giro
  PARTENZA     adattatore da cui ripartire (facoltativo: il giro precedente)
  MAX_TOKEN    lunghezza massima di un esempio (A100 8192, A6000 2048)
  PASSI        numero massimo di passi (0 = un'epoca)
  PROVA        se >0: solo quei passi, stampa memoria e secondi/passo, non salva
  RANGO, LR, ACCUMULO, NGRAM_CPU
"""
import glob, json, os, random, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fp8_su_ampere
fp8_su_ampere.attiva()
import torch
from transformers import AutoTokenizer, AutoProcessor
from transformers.models.qwen4_moe.modeling_qwen4_moe import Qwen4MoeForConditionalGeneration
from peft import LoraConfig, PeftModel, get_peft_model

E = os.environ.get
MODELLO = E("MODELLO", "/workspace/mira-addestramento/base-fp8")
DATI = [p for d in E("DATI", "").split(":") if d for p in sorted(glob.glob(d))]
USCITA = E("USCITA", "")
PARTENZA = E("PARTENZA", "")
MAX_TOKEN = int(E("MAX_TOKEN", "8192"))
PASSI = int(E("PASSI", "0"))
PROVA = int(E("PROVA", "0"))
RANGO = int(E("RANGO", "16"))
LR = float(E("LR", "1e-4"))
ACCUMULO = int(E("ACCUMULO", "8"))
NGRAM_CPU = E("NGRAM_CPU", "0") == "1"
BERSAGLI = (r"model\.language_model\.layers\.\d+\.(linear_attn\.(in_proj_qkv|in_proj_z|out_proj)"
            r"|self_attn\.(q_proj|k_proj|v_proj|o_proj)|mlp\.shared_expert\.(gate_proj|up_proj|down_proj))")
random.seed(int(E("SEME", "7")))

try:
    tok = AutoTokenizer.from_pretrained(MODELLO, trust_remote_code=True)
except Exception as e0:
    print("tokenizer Qwen4 non caricato:", repr(e0)[:400], flush=True)
    try:
        tok = AutoProcessor.from_pretrained(MODELLO, trust_remote_code=True).tokenizer
    except Exception as e:   # prova di velocità: tokenizer compatibile con il modello Jinja (stessi token)
        print("processore non caricato:", repr(e)[:200], "-> uso tokenizer-compat", flush=True)
        tok = AutoTokenizer.from_pretrained(MODELLO, subfolder="tokenizer-compat")


try:
    CHIUDI_PENSIERO = tok.convert_tokens_to_ids("</think>")
except Exception:
    CHIUDI_PENSIERO = None
FINE_TURNO = tok.convert_tokens_to_ids("<|im_end|>")
# «salta» (addestramento, predefinito): esempi senza ragionamento esclusi. «maschera»: vecchio modo, solo per misurare
# la perdita sulla risposta (valuta_mira, set di controllo).
SENZA_PENSIERO = E("SENZA_PENSIERO", "salta")
SALTATI = [0]


def esempi_liste():
    righe = []
    for p in DATI:
        for r in open(p, encoding="utf-8"):
            if r.strip():
                righe.append(json.loads(r))
    random.shuffle(righe)
    for r in righe:
        msg = r.get("messages")
        if not msg or msg[-1]["role"] != "assistant":
            continue
        tutto = tok.apply_chat_template(msg, tokenize=True, return_dict=False, add_generation_prompt=False)
        if FINE_TURNO in tutto:   # il codificatore Qwen4 aggiunge comunque «<|im_start|>assistant\n<think>» in coda: via
            tutto = tutto[:len(tutto) - tutto[::-1].index(FINE_TURNO)]
        domanda = tok.apply_chat_template(msg[:-1], tokenize=True, add_generation_prompt=True, return_dict=False)
        if len(tutto) > MAX_TOKEN:
            continue   # mai tagliare: un caso a metà insegna a lasciare le storie senza fine
        etichette = [-100] * len(domanda) + tutto[len(domanda):]
        if not msg[-1].get("reasoning_content") and SENZA_PENSIERO == "salta":
            # 8/12: gli esempi senza ragionamento (pensiero vuoto mascherato) hanno insegnato a Mira a rispondere
            # DENTRO <think> e chiudere subito. Si addestra solo nel formato dell'inferenza: <think>ragionamento
            # </think> risposta (il ragionamento lo aggiunge aggiungi_pensiero.py). Contati in SALTATI.
            SALTATI[0] += 1
            continue
        if not msg[-1].get("reasoning_content") and CHIUDI_PENSIERO is not None:
            # La domanda finisce con <think>: senza ragionamento nell'esempio la risposta comincia con </think>.
            # Non insegnarlo (Mira smetterebbe di ragionare): etichette spente fino al primo </think> compreso.
            coda = tutto[len(domanda):len(domanda) + 16]
            if CHIUDI_PENSIERO in coda:
                fine = len(domanda) + coda.index(CHIUDI_PENSIERO) + 1
                etichette[:fine] = [-100] * fine
        yield tutto, etichette


def esempi():
    for tutto, etichette in esempi_liste():
        yield torch.tensor([tutto]), torch.tensor([etichette])


def lotti():
    """Più esempi nella stessa passata (riempiti a destra, etichette -100 sul riempitivo: il modello è causale, il
    riempitivo in coda non tocca i token veri). Ogni passata costa soprattutto la de-quantizzazione degli esperti,
    quindi metterne tanti insieme fino a LOTTO_TOKEN token (lunghezza × righe) è molto più veloce.
    Ordine casuale; dentro blocchi di 256 esempi si raggruppano lunghezze simili per sprecare poco riempitivo."""
    budget = int(E("LOTTO_TOKEN", str(MAX_TOKEN)))
    pad = tok.pad_token_id if tok.pad_token_id is not None else tok.eos_token_id
    tutti = list(esempi_liste())
    print(f"esempi usati: {len(tutti)}, senza ragionamento saltati: {SALTATI[0]}", flush=True)
    gruppi = []
    for b in range(0, len(tutti), 256):
        blocco = sorted(tutti[b:b + 256], key=lambda x: len(x[0]))
        cur = []
        for ex in blocco:
            lun = max([len(e[0]) for e in cur] + [len(ex[0])])
            if cur and lun * (len(cur) + 1) > budget:
                gruppi.append(cur); cur = []
            cur.append(ex)
        if cur:
            gruppi.append(cur)
    random.shuffle(gruppi)
    for g in gruppi:
        L = max(len(e[0]) for e in g)
        ids = torch.tensor([e[0] + [pad] * (L - len(e[0])) for e in g])
        lab = torch.tensor([e[1] + [-100] * (L - len(e[1])) for e in g])
        yield ids, lab


def mappa_dispositivi():
    """A100 (1 scheda da 80 GB): tutto sulla scheda. A6000 doppia (2×48 GB): «auto» divide gli strati fra le due.
    NGRAM_CPU=1: la tabella n-gram (~20 GB FP8, solo ricerca per riga) resta in RAM."""
    n = torch.cuda.device_count()
    if n > 1:   # margine per attivazioni e LoRA su ogni scheda
        libero = E("MEM_SCHEDA", "36GiB")
        return {"device_map": "auto", "max_memory": {**{i: libero for i in range(n)}, "cpu": E("MEM_CPU", "24GiB")}}
    mappa = {"": 0}
    if NGRAM_CPU:
        mappa["model.language_model.layers.2.ple.ple_embedding"] = "cpu"
    return {"device_map": mappa}


def carica():
    m = Qwen4MoeForConditionalGeneration.from_pretrained(
        MODELLO, dtype=torch.bfloat16, experts_implementation="eager", **mappa_dispositivi())
    m.gradient_checkpointing_enable(gradient_checkpointing_kwargs={"use_reentrant": False})
    m.enable_input_require_grads()
    if PARTENZA:
        return PeftModel.from_pretrained(m, PARTENZA, is_trainable=True)
    return get_peft_model(m, LoraConfig(r=RANGO, lora_alpha=2 * RANGO, lora_dropout=0.05, target_modules=BERSAGLI))


def main():
    t0 = time.time()
    p = carica()
    print(f"caricato in {time.time()-t0:.0f}s, memoria scheda {torch.cuda.memory_allocated()/2**30:.1f} GB", flush=True)
    p.print_trainable_parameters()
    opt = torch.optim.AdamW([x for x in p.parameters() if x.requires_grad], lr=LR, weight_decay=0.0)
    p.train()
    passo, token, visti, perdite, t1 = 0, 0, 0, [], time.time()
    for i, (ids, lab) in enumerate(lotti()):
        ids, lab = ids.to("cuda:0"), lab.to("cuda:0")
        perdita = p(input_ids=ids, labels=lab).loss / ACCUMULO
        perdita.backward()
        token += ids.numel(); visti += ids.shape[0]
        perdite.append(perdita.item() * ACCUMULO)
        if (i + 1) % ACCUMULO:
            continue
        torch.nn.utils.clip_grad_norm_([x for x in p.parameters() if x.requires_grad], 1.0)
        opt.step(); opt.zero_grad(set_to_none=True); passo += 1
        dt = time.time() - t1
        riga = json.dumps({"passo": passo, "perdita": round(sum(perdite[-ACCUMULO:]) / ACCUMULO, 4),
                           "tok_al_s": round(token / dt), "s_al_passo": round(dt / passo, 1), "esempi": visti,
                           "picco_gb": round(torch.cuda.max_memory_allocated() / 2**30, 1),
                           "ora": time.strftime("%H:%M:%S")})
        sys.__stdout__.write(riga + "\n"); sys.__stdout__.flush()
        if E("REGISTRO_PASSI", ""):   # copia su file: i passi restano anche se l'uscita si perde
            with open(E("REGISTRO_PASSI", ""), "a") as f: f.write(riga + "\n")
        if PROVA and passo >= PROVA:
            print("PROVA finita: nessun salvataggio"); return
        if PASSI and passo >= PASSI:
            break
    if USCITA:
        p.save_pretrained(USCITA)
        json.dump({"passi": passo, "token": token, "esempi": visti, "secondi": round(time.time() - t0), "dati": DATI,
                   "partenza": PARTENZA, "rango": RANGO, "lr": LR},
                  open(os.path.join(USCITA, "giro.json"), "w"), indent=1)
        print("salvato", USCITA, "- esempi senza ragionamento saltati:", SALTATI[0])


if __name__ == "__main__":
    main()
