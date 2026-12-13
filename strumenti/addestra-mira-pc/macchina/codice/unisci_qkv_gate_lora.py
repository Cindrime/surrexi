#!/usr/bin/env python3
"""Adatta un adattatore LoRA in GGUF al file Q4_K_M di Mira.
Nel GGUF di Qwen4 le due matrici dell'attenzione lineare che leggono lo stesso ingresso (attn_qkv e attn_gate)
sono unite in una sola, blk.N.attn_qkv_gate = [qkv | gate] (llama.cpp conversion/qwen4exp.py, _SHARED_INPUT_MERGES).
convert_lora_to_gguf le scrive separate, e llama-server rifiuta l'adattatore (verificato il 7/12/2026).
Qui si uniscono anche nell'adattatore, in modo esatto:
  A_unita = [A_qkv ; A_gate]            (rango r1+r2)
  B_unita = [[B_qkv, 0], [0, B_gate]]   (righe qkv poi gate)
così B_unita·A_unita = [B_qkv·A_qkv ; B_gate·A_gate].
Uso: unisci_qkv_gate_lora.py INGRESSO.gguf USCITA.gguf"""
import re, sys
import numpy as np
import gguf

ing, usc = sys.argv[1], sys.argv[2]
r = gguf.GGUFReader(ing)
tens = {t.name: t for t in r.tensors}
arch = r.fields["general.architecture"]
arch = bytes(arch.parts[arch.data[0]]).decode()
w = gguf.GGUFWriter(usc, arch)
for nome, campo in r.fields.items():
    if nome.startswith("GGUF.") or nome == "general.architecture":
        continue
    tipo = campo.types[0]
    if tipo == gguf.GGUFValueType.STRING:
        w.add_string(nome, bytes(campo.parts[campo.data[0]]).decode())
    elif tipo == gguf.GGUFValueType.ARRAY:
        sotto = campo.types[1]
        if sotto == gguf.GGUFValueType.STRING:
            w.add_array(nome, [bytes(campo.parts[i]).decode() for i in campo.data])
        else:
            w.add_array(nome, [campo.parts[i].tolist()[0] for i in campo.data])
    else:
        w.add_key_value(nome, campo.parts[campo.data[0]].tolist()[0], tipo)

def arr(t):
    return np.asarray(t.data).reshape([int(x) for x in reversed(t.shape)])

uniti, fatti = set(), 0
for nome in tens:
    m = re.match(r"blk\.(\d+)\.attn_qkv\.weight\.lora_a$", nome)
    if not m or f"blk.{m[1]}.attn_gate.weight.lora_a" not in tens:
        continue
    b = m[1]
    Aq, Bq = arr(tens[f"blk.{b}.attn_qkv.weight.lora_a"]), arr(tens[f"blk.{b}.attn_qkv.weight.lora_b"])
    Ag, Bg = arr(tens[f"blk.{b}.attn_gate.weight.lora_a"]), arr(tens[f"blk.{b}.attn_gate.weight.lora_b"])
    A = np.concatenate([Aq, Ag], 0)
    B = np.zeros((Bq.shape[0] + Bg.shape[0], Bq.shape[1] + Bg.shape[1]), dtype=Bq.dtype)
    B[:Bq.shape[0], :Bq.shape[1]] = Bq
    B[Bq.shape[0]:, Bq.shape[1]:] = Bg
    # llama.cpp scala ogni tensore per alpha/rango, e il rango unito è doppio: si compensa in B
    assert Aq.shape[0] == Ag.shape[0]
    B = (B.astype(np.float32) * (A.shape[0] / Aq.shape[0])).astype(Bq.dtype)
    w.add_tensor(f"blk.{b}.attn_qkv_gate.weight.lora_a", A, raw_dtype=tens[f"blk.{b}.attn_qkv.weight.lora_a"].tensor_type)
    w.add_tensor(f"blk.{b}.attn_qkv_gate.weight.lora_b", B, raw_dtype=tens[f"blk.{b}.attn_qkv.weight.lora_b"].tensor_type)
    uniti |= {f"blk.{b}.attn_qkv.weight.lora_a", f"blk.{b}.attn_qkv.weight.lora_b",
              f"blk.{b}.attn_gate.weight.lora_a", f"blk.{b}.attn_gate.weight.lora_b"}
    fatti += 1
for nome, t in tens.items():
    if nome not in uniti:
        w.add_tensor(nome, arr(t), raw_dtype=t.tensor_type)
w.write_header_to_file(); w.write_kv_data_to_file(); w.write_tensors_to_file(); w.close()
print("strati uniti:", fatti, "→", usc)
