#!/usr/bin/env python3
"""Riaddestramento di Surrexi (LoRA a 4 bit sopra Qwen3.5-9B).

Due usi:
- ciclo automatico del pod (aehtra_avvio.py): impara gli esempi nuovi di
  FB/esempi_da_imparare.jsonl ripassando una parte di quelli già imparati;
- lotto grande (variabile DATI=file.jsonl): impara quel file per EPOCHE giri.

Corretto il 1/12/2026: con Qwen3.5 «tok» è un processore multimodale e
chiamarlo con il testo come primo argomento lo trattava da immagine
(«Incorrect image source»): il riaddestramento non era mai riuscito. Ora si
usa il suo tokenizer. I moduli LoRA sono solo quelli del modello di lingua
(niente parte visiva), con i nomi che anche vLLM sa caricare.
"""
import json, math, os, random, subprocess, sys, time
import os
# 1/12/2026: niente kernel scaricati dall'hub (chiedono un triton più nuovo di quello di torch);
# vale anche per i processi figli (addestramento, valutazione, server).
os.environ.setdefault("USE_HUB_KERNELS", "0")
os.environ.setdefault("DISABLE_KERNEL_MAPPING", "1")

try:
    import torch
    import bitsandbytes  # noqa: F401
    from peft import LoraConfig, PeftModel, get_peft_model, prepare_model_for_kbit_training
except ImportError:
    subprocess.check_call([sys.executable, "-m", "pip", "install", "-q", "peft", "transformers", "accelerate", "bitsandbytes"])
    import torch
    from peft import LoraConfig, PeftModel, get_peft_model, prepare_model_for_kbit_training

try:
    from transformers import AutoModelForMultimodalLM as _ClasseModello, AutoProcessor as _ClasseProcessore, BitsAndBytesConfig
except ImportError:
    from transformers import AutoModelForCausalLM as _ClasseModello, AutoTokenizer as _ClasseProcessore, BitsAndBytesConfig

MODELLO = os.environ["MODELLO"]
if not os.path.isdir(MODELLO):
    MODELLO = os.environ.get("MODELLO_HF", "Qwen/Qwen3.5-9B")
ADATTATORE = os.environ["ADATTATORE"]
FB = os.environ.get("FB", "")
DATI = os.environ.get("DATI", "")
EPOCHE = int(os.environ.get("EPOCHE", "1"))
PROVA = int(os.environ.get("PROVA", "0"))  # se >0: solo quel numero di passi, senza salvare
ACCUMULO = int(os.environ.get("ACCUMULO", "4"))
LR = float(os.environ.get("LR", "1e-4"))
# 8192 dal 2/12/2026: i gialli lunghi del Detective (domanda + risposta) arrivano a 6 mila token;
# con 1024 si perdeva tutta la domanda e metà della storia.
MAX_TOKEN = int(os.environ.get("MAX_TOKEN", "8192"))
PASSI_PER_ESEMPIO = 2
random.seed(int(os.environ.get("SEME", "7")))


def leggi(p):
    return [json.loads(r) for r in open(p) if r.strip()] if p and os.path.exists(p) else []


if DATI:
    base_dati = leggi(DATI)
    dati = []
    for _ in range(EPOCHE):
        giro = list(base_dati)
        random.shuffle(giro)
        dati += giro
    print(f"Esempi: {len(base_dati)} per {EPOCHE} giri", flush=True)
else:
    nuovi = leggi(FB + "/esempi_da_imparare.jsonl")
    vecchi = leggi(FB + "/esempi_imparati.jsonl")
    dati = nuovi * PASSI_PER_ESEMPIO + random.sample(vecchi, min(len(vecchi), len(nuovi)))
    random.shuffle(dati)
    print(f"Esempi: {len(nuovi)} nuovi, {min(len(vecchi), len(nuovi))} di ripasso", flush=True)
if PROVA:
    dati = dati[:PROVA]

proc = _ClasseProcessore.from_pretrained(MODELLO)
tok = getattr(proc, "tokenizer", proc)  # il tokenizer vero, non il processore di immagini
DEVICE = os.environ.get("DEVICE", "cuda")
GC = os.environ.get("GC", "1") != "0"
# 3/12/2026, modo veloce: su GPU grandi il modello intero (bf16) invece che compresso a 4 bit, ed esempi a
# gruppi invece che uno per volta. VELOCE=0 rimette esattamente il modo di prima.
VELOCE = os.environ.get("VELOCE", "1") != "0"
QUANT = os.environ.get("QUANT", "auto")  # auto | 4bit | bf16
if QUANT == "auto":
    libera = torch.cuda.mem_get_info()[0] / 2**30 if DEVICE == "cuda" and torch.cuda.is_available() else 0
    QUANT = "bf16" if VELOCE and libera >= float(os.environ.get("BF16_GB", "40")) else "4bit"
    print(f"Memoria GPU libera: {libera:.0f} GB -> modello {'intero (bf16)' if QUANT == 'bf16' else 'a 4 bit'}", flush=True)


def _attiva_checkpointing(m):
    m.gradient_checkpointing_enable(gradient_checkpointing_kwargs={"use_reentrant": False})
    m.enable_input_require_grads()
    m.config.use_cache = False


def _carica_4bit():
    bnb = BitsAndBytesConfig(load_in_4bit=True, bnb_4bit_quant_type="nf4", bnb_4bit_compute_dtype=torch.bfloat16,
                             bnb_4bit_use_double_quant=True)
    b = _ClasseModello.from_pretrained(MODELLO, quantization_config=bnb, torch_dtype=torch.bfloat16, device_map=DEVICE)
    # GC=0 su GPU grandi (80 GB): niente gradient checkpointing, ~30% più veloce, stesso risultato (1/12/2026)
    return prepare_model_for_kbit_training(b, use_gradient_checkpointing=GC)


base = None
if QUANT == "bf16":
    try:
        base = _ClasseModello.from_pretrained(MODELLO, torch_dtype=torch.bfloat16, device_map=DEVICE)
        base.config.use_cache = False
        for p_ in base.parameters():
            p_.requires_grad_(False)
        if GC:
            _attiva_checkpointing(base)
    except Exception as e:  # di solito memoria insufficiente
        print("Modello intero non caricato (" + str(e)[:120] + "): torno a 4 bit", flush=True)
        base = None
        torch.cuda.empty_cache()
        QUANT = "4bit"
if base is None:
    base = _carica_4bit()
gc_attivo = [GC]

if os.path.exists(ADATTATORE + "/adapter_config.json"):
    model = PeftModel.from_pretrained(base, ADATTATORE, is_trainable=True)
else:
    SUFFISSI = ("q_proj", "k_proj", "v_proj", "o_proj", "gate_proj", "up_proj", "down_proj")
    bersagli = [n for n, m in base.named_modules()
                if n.split(".")[-1] in SUFFISSI and isinstance(m, torch.nn.Linear)
                and not any(x in n.lower() for x in ("visual", "vision", "audio"))]
    print(f"Moduli LoRA: {len(bersagli)} (es. {bersagli[:2]})", flush=True)
    if not bersagli:
        raise SystemExit("Nessun modulo adatto trovato per LoRA.")
    model = get_peft_model(base, LoraConfig(r=16, lora_alpha=32, lora_dropout=0.05, task_type="CAUSAL_LM",
                                            target_modules=bersagli))
model.train()
parametri = [p for p in model.parameters() if p.requires_grad]
opt = torch.optim.AdamW(parametri, lr=LR)
aggiornamenti = max(1, math.ceil(len(dati) / ACCUMULO))
riscaldo = max(1, aggiornamenti // 20)


def lr_al(passo):
    if passo < riscaldo:
        return LR * (passo + 1) / riscaldo
    return LR * 0.5 * (1 + math.cos(math.pi * (passo - riscaldo) / max(1, aggiornamenti - riscaldo)))


def testo_chat(msgs, genera):
    kw = dict(tokenize=False, add_generation_prompt=genera)
    try:
        return tok.apply_chat_template(msgs, enable_thinking=False, **kw)
    except TypeError:
        return tok.apply_chat_template(msgs, **kw)


# esempi pronti (token) nell'ordine mescolato; quelli impossibili si saltano come prima
pronti = []
for i, es in enumerate(dati):
    msgs = [{"role": m["role"], "content": m["content"]} for m in es["messages"]]
    if msgs[-1]["role"] != "assistant":
        continue
    prima = testo_chat(msgs[:-1], True)
    tutto = prima + msgs[-1]["content"] + "<|im_end|>\n"
    ids_p = tok(prima, add_special_tokens=False)["input_ids"]
    ids = tok(tutto, add_special_tokens=False)["input_ids"]
    if len(ids) - len(ids_p) > MAX_TOKEN - 64:  # risposta più lunga del massimo: tagliarla insegnerebbe storie monche
        print(f"esempio {i} saltato: risposta di {len(ids) - len(ids_p)} token", flush=True)
        continue
    if len(ids) > MAX_TOKEN:  # si taglia l'inizio della domanda, mai la risposta
        taglio = len(ids) - MAX_TOKEN
        ids, ids_p = ids[taglio:], ids_p[taglio:]
    pronti.append((i, ids, [-100] * len(ids_p) + ids[len(ids_p):]))

# gruppi: a finestre di 64 esempi (l'ordine mescolato resta), dentro la finestra per lunghezza simile,
# così il riempimento è poco. Budget = token per gruppo (righe x la più lunga).
BUDGET = [int(os.environ.get("BATCH_TOKEN", "16384" if GC else "4096"))]
MAX_GRUPPO = int(os.environ.get("MAX_GRUPPO", "8")) if VELOCE else 1


def fai_gruppi(lista):
    out = []
    for k in range(0, len(lista), 64):
        fin = sorted(lista[k:k + 64], key=lambda e: len(e[1]))
        g = []
        for e in fin:
            lung = max([len(x[1]) for x in g] + [len(e[1])])
            if g and (len(g) >= MAX_GRUPPO or lung * (len(g) + 1) > BUDGET[0]):
                out.append(g); g = []
            g.append(e)
        if g:
            out.append(g)
    return out


def gruppi_mescolati(lista):
    out = []
    for k in range(0, len(lista), 64):
        pezzo = fai_gruppi(lista[k:k + 64])
        random.shuffle(pezzo)
        out += pezzo
    return out


PAD = tok.pad_token_id if tok.pad_token_id is not None else tok.eos_token_id


def passo_gruppo(g):
    lung = max(len(e[1]) for e in g)
    x = torch.tensor([e[1] + [PAD] * (lung - len(e[1])) for e in g], device=DEVICE)
    y = torch.tensor([e[2] + [-100] * (lung - len(e[2])) for e in g], device=DEVICE)
    m = torch.tensor([[1] * len(e[1]) + [0] * (lung - len(e[1])) for e in g], device=DEVICE)
    loss = model(input_ids=x, attention_mask=m, labels=y).loss
    # ogni esempio pesa come nel modo di prima (ACCUMULO esempi per aggiornamento)
    (loss * len(g) / ACCUMULO).backward()
    return loss.item()


inizio = time.time()
somma, conta, fatti = 0.0, 0, 0
visti, da_ultimo, stampa_prossima, salva_prossimo = 0, 0, 50, 1000
coda = gruppi_mescolati(pronti)
while coda:
    g = coda.pop(0)
    try:
        l = passo_gruppo(g)
    except torch.cuda.OutOfMemoryError:
        # memoria finita: si butta il pezzo di aggiornamento in corso e si riprova più piano
        opt.zero_grad(set_to_none=True); da_ultimo = 0
        torch.cuda.empty_cache()
        if len(g) > 1:
            BUDGET[0] = max(1024, BUDGET[0] // 2)
            print(f"memoria piena con {len(g)} esempi insieme: gruppi più piccoli (budget {BUDGET[0]} token)", flush=True)
            coda = [[e] for e in g] + coda
            continue
        if not gc_attivo[0]:
            _attiva_checkpointing(base); gc_attivo[0] = True
            print("memoria piena con un esempio solo: accendo il checkpointing", flush=True)
            coda = [g] + coda
            continue
        raise
    somma += l * len(g); conta += len(g)
    visti += len(g); da_ultimo += len(g)
    fine = not coda
    if da_ultimo >= ACCUMULO or fine:
        for gr in opt.param_groups:
            gr["lr"] = lr_al(min(fatti, aggiornamenti - 1))
        torch.nn.utils.clip_grad_norm_(parametri, 1.0)
        opt.step(); opt.zero_grad(); fatti += 1; da_ultimo = 0
    # avanzamento nel formato che legge progresso.py: «passo a/b ... restano r min»
    if visti >= stampa_prossima or fine:
        trascorso = time.time() - inizio
        resta = trascorso / max(1, visti) * (len(pronti) - visti)
        print(f"passo {visti}/{len(pronti)} perdita {somma / max(1, conta):.3f} trascorsi {trascorso / 60:.1f} min, restano {resta / 60:.1f} min", flush=True)
        somma, conta = 0.0, 0
        while stampa_prossima <= visti:
            stampa_prossima += 50
    if not PROVA and visti >= salva_prossimo:
        model.save_pretrained(ADATTATORE + ".parziale")
        while salva_prossimo <= visti:
            salva_prossimo += 1000

if PROVA:
    print("Prova riuscita: nessun adattatore salvato.", flush=True)
else:
    os.makedirs(ADATTATORE, exist_ok=True)
    model.save_pretrained(ADATTATORE)
    print("Adattatore salvato in", ADATTATORE, flush=True)
