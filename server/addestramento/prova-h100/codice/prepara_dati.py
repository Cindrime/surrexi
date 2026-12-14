"""Esempi PUBBLICI solo per misurare la velocità (nessun adattatore viene salvato): smoltalk numina-cot-100k, test
(Apache-2.0). Il ragionamento = tutto tranne l'ultimo paragrafo, la risposta = l'ultimo paragrafo. 600 esempi."""
import json, sys, pyarrow.parquet as pq
righe = pq.read_table(sys.argv[1]).to_pylist()
n = 0
with open(sys.argv[2], "w", encoding="utf-8") as f:
    for r in righe:
        m = r["messages"]
        if len(m) < 2 or m[-1]["role"] != "assistant": continue
        parti = m[-1]["content"].strip().split("\n\n")
        if len(parti) < 2: continue
        msg = [{"role": "user", "content": m[0]["content"]},
               {"role": "assistant", "content": parti[-1], "reasoning_content": "\n\n".join(parti[:-1])}]
        f.write(json.dumps({"messages": msg}, ensure_ascii=False) + "\n"); n += 1
        if n >= 600: break
print("esempi pubblici:", n)
