#!/usr/bin/env python3
"""Mette da parte il 5% (max 80) di ogni lotto come esempi di PROVA, mai usati per addestrare.
Uso: dividi_prova.py INGRESSO.jsonl ADDESTRA.jsonl PROVA.jsonl"""
import hashlib, sys
ing, add, pro = sys.argv[1:4]
a, p, np_ = open(add, "w"), open(pro, "w"), 0
for r in open(ing, encoding="utf-8"):
    if not r.strip():
        continue
    if int(hashlib.sha1(r.encode()).hexdigest(), 16) % 20 == 0 and np_ < 80:
        p.write(r); np_ += 1
    else:
        a.write(r)
print("prova:", np_)
