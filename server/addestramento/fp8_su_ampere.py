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

def attiva():
    f8.fp8_linear = fp8_linear_torch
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
