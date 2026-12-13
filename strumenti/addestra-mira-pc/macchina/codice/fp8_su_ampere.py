"""Pesi FP8 su schede senza FP8 nativo (A100 sm80, A6000 sm86).
transformers 5.26 rifiuta l'FP8 sotto sm89 e de-quantizza TUTTO in bf16 (113 GB per Qwen4-35B-A3B: non entra).
Qui si tengono i pesi in FP8 in memoria e si de-quantizza solo il pezzo che serve al momento della moltiplicazione.
Pesi base congelati: serve solo per LoRA (il gradiente passa da _dequantize_fp8_weight, già in puro torch)."""
import torch, torch.nn.functional as F
import transformers.integrations.finegrained_fp8 as f8
import transformers.quantizers.quantizer_finegrained_fp8 as q8

def fp8_linear_torch(input, weight, weight_scale_inv, block_size=None, bias=None, activation_scale=None, allow_deepgemm=True):
    w = f8._dequantize_fp8_weight(weight, weight_scale_inv, block_size, input.dtype)
    out = F.linear(input, w, bias)
    del w
    return out

def esperti_raggruppati(self, hidden_states, top_k_index, top_k_weights):
    """Esperti MoE FP8 senza il giro Python sui 256 esperti (lentissimo: ~10.000 piccole operazioni per passata).
    Per ogni strato: de-quantizza in bf16 i pesi di tutti gli esperti (~1,6 GB, liberati subito), ordina i token per
    esperto e fa DUE moltiplicazioni raggruppate (grouped_mm, sm80+). Pesi congelati: il gradiente passa agli input
    e ai pesi del router (top_k_weights), come nell'originale."""
    from transformers.integrations.moe import _grouped_mm
    S, k = top_k_index.shape
    E = self.num_experts
    idx = top_k_index.reshape(-1)
    tok = torch.arange(S, device=idx.device).repeat_interleave(k)
    ordine = torch.argsort(idx, stable=True)
    conti = torch.bincount(idx, minlength=E + 1)[:E]
    offs = torch.cumsum(conti, 0).to(torch.int32)
    n = int(offs[-1])                       # i token con indice E (riempitivo) restano fuori
    ordine = ordine[:n]; tok_o = tok[ordine]
    x = hidden_states[tok_o]
    dt = hidden_states.dtype if hidden_states.dtype in (torch.bfloat16, torch.float16) else torch.bfloat16
    w1 = self.gate_up_proj if self.has_gate else self.up_proj
    s1 = self.gate_up_proj_scale_inv if self.has_gate else self.up_proj_scale_inv
    W = f8._dequantize_fp8_weight(w1, s1, self.block_size, dt)          # (E, 2I, H)
    h = _grouped_mm(x.to(dt), W.transpose(-1, -2), offs)               # (n, 2I)
    del W
    h = self._apply_gate(h) if self.has_gate else self.act_fn(h)
    W = f8._dequantize_fp8_weight(self.down_proj, self.down_proj_scale_inv, self.block_size, dt)   # (E, H, I)
    out = _grouped_mm(h, W.transpose(-1, -2), offs)                     # (n, H)
    del W
    out = out * top_k_weights.reshape(-1)[ordine, None].to(out.dtype)
    finale = torch.zeros(hidden_states.shape, dtype=torch.float32, device=hidden_states.device)
    finale.index_add_(0, tok_o, out.to(torch.float32))
    return finale.to(hidden_states.dtype)

def attiva():
    f8.fp8_linear = fp8_linear_torch
    import os
    if os.environ.get("ESPERTI_LENTI") != "1":   # esperti raggruppati al posto del ciclo «eager»
        f8.FP8ExpertsInterface._global_mapping["eager"] = esperti_raggruppati
        try:
            f8.ALL_FP8_EXPERTS_FUNCTIONS.register("eager", esperti_raggruppati)
        except Exception:
            pass
    orig = q8.FineGrainedFP8HfQuantizer.validate_environment
    def valida(self, *a, **k):
        try:
            orig(self, *a, **k)
        except RuntimeError:
            import os
            if os.environ.get("PROVA_CPU") != "1": raise   # solo per la prova in piccolo senza scheda
        finally:
            self.quantization_config.dequantize = False   # mai de-quantizzare tutto al caricamento
    q8.FineGrainedFP8HfQuantizer.validate_environment = valida
