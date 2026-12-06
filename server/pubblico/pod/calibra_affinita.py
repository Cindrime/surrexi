import json, os, re, time, urllib.request, urllib.parse
S = os.environ.get("AFFINITY_URL", "https://aehtra.giveme1m.it")
K = open("/workspace/env_avvio.txt").read().split("AFFINITY_TOKEN=")[1].split("\n")[0]
UA = {"user-agent": "Mozilla/5.0 AehtraPod/1.0", "content-type": "application/json"}
def get(u):
    return json.loads(urllib.request.urlopen(urllib.request.Request(u, headers=UA), timeout=60).read().decode())
def post(u, b, t=300):
    r = urllib.request.Request(u, data=json.dumps(b).encode(), method="POST", headers=UA)
    return json.loads(urllib.request.urlopen(r, timeout=t).read().decode())
kq = "k=" + urllib.parse.quote(K)
# vicinanza dei vettori del gioco (neural/affinity-neural-emb.bin), calcolata prima
VIC = {"0": 0.539, "1": 0.077, "2": 0.093, "3": 0.119, "4": 0.551, "5": 0.344, "6": 0.413, "7": 0.715, "8": 0.094, "9": 0.233, "10": 0.251, "11": 0.263, "12": 0.413, "13": 0.412, "14": 0.541, "15": 0.596, "16": 0.537, "17": -0.001, "18": 0.019, "19": 0.503, "20": 0.377, "21": 0.381, "22": 0.673, "23": 0.373, "24": -0.344, "25": 0.273, "26": 0.7, "27": 0.586, "28": 0.05, "29": 0.055, "30": 0.409, "31": -0.059, "32": 0.397, "33": 0.059, "34": 0.405, "35": 0.726, "36": 0.795, "37": 0.347, "38": 0.52, "39": 0.68, "40": 0.123, "41": 0.458, "42": 0.275, "43": -0.088, "44": 0.678, "45": 0.251, "46": 0.048, "47": 0.628, "48": 0.753, "49": 0.197, "50": 0.501, "51": 0.352, "52": 0.282, "53": 0.681, "54": -0.047, "55": 0.381, "56": 0.13, "57": 0.047, "58": 0.357, "59": 0.565, "60": 0.517, "61": 0.49, "62": 0.308, "63": 0.833, "64": -0.195, "65": 0.454, "66": 0.781, "67": 0.857, "68": 0.396, "69": 0.244, "70": 0.355, "71": 0.738, "72": 0.33, "73": 0.47, "74": 0.296, "75": 0.381, "76": 0.308, "77": 0.422, "78": 0.795, "79": 0.196, "80": 0.111, "81": -0.03, "82": -0.214, "83": 0.335, "84": 0.438, "85": 0.479, "86": 0.379, "87": 0.752, "88": 0.131, "89": -0.006, "90": 0.521, "91": 0.571, "92": -0.003, "93": 0.043, "94": 0.239, "95": 0.126, "96": 0.173, "97": 0.536, "98": -0.14, "99": 0.138, "100": 0.68, "101": 0.365, "102": 0.311, "103": 0.475, "104": 0.491, "105": 0.656, "106": 0.137, "107": 0.109, "108": -0.285, "109": 0.035, "110": 0.022, "111": 0.762, "112": 0.69, "113": 0.47, "114": 0.134, "115": 0.186, "116": 0.264, "117": 0.52, "118": 0.156, "119": 0.763, "120": 0.811, "121": 0.459, "122": 0.358, "123": -0.124, "124": 0.119, "125": 0.157, "126": 0.409, "127": 0.335, "128": 0.555, "129": 0.285, "130": 0.071, "131": 0.165, "132": 0.579, "133": 0.717, "134": 0.059, "135": 0.565, "136": 0.524, "137": 0.255, "138": 0.456, "139": 0.067, "140": 0.076, "141": 0.7, "142": 0.637, "143": 0.27, "144": 0.365, "145": 0.687, "146": 0.239, "147": 0.131, "148": 0.416, "149": 0.339}
coppie = [c for c in get(S + "/api/aehtra/calibra?tutti=1&" + kq)["coppie"] if c["id"] < 1000]
SISTEMA = "Sei Surrexi, l'intelligenza artificiale e regista di AFFINITY, un gioco di associazioni di parole. NOVA, ATLAS, LOKI, NYX ed ECHO sono personaggi del gioco che tu fai parlare quando serve: non sei nessuno di loro, il tuo nome resta sempre e solo Surrexi. Rispondi sempre in italiano, con frasi chiare e naturali, gentile e un po' giocosa."
fatti = 0
for c in coppie:
    if c.get("componenti"):
        continue
    try:
        v = VIC[str(c["id"])]
        dom = ("Dai i cinque voti di affinità (da 0 a 100) e il totale. Semantica: quanto si somigliano i due significati. "
               "Relazionale: se c'è un legame diretto che si può nominare, come parte, materia, luogo, strumento o effetto. "
               "Concettuale: quanto appartengono alla stessa categoria. Contestuale: quanto spesso stanno nella stessa situazione. "
               "La neurale è la vicinanza dei vettori per cento. "
               "Totale = 10% semantica + 30% contestuale + 30% relazionale + 25% concettuale + 5% neurale; 100 solo se è la stessa cosa, altrimenti al massimo 99,99. "
               "Rispondi con {\"semantica\":n,\"contestuale\":n,\"relazionale\":n,\"concettuale\":n,\"neurale\":n,\"totale\":n,\"motivo\":\"...\"}.\n"
               f"Soluzione: {c['a']}\nTentativo: {c['b']}\nVicinanza dei vettori: {str(round(v, 2)).replace('.', ',')}")
        r = post("http://127.0.0.1:8000/v1/chat/completions", {"messages": [{"role": "system", "content": SISTEMA}, {"role": "user", "content": dom}], "temperature": 0.1, "max_tokens": 200})
        t = re.sub(r"<think>[\s\S]*?</think>", "", r["choices"][0]["message"]["content"])
        # lettura tollerante: a volte Surrexi scrive il JSON senza virgolette sulle chiavi
        comp = {}
        for k in ("semantica", "contestuale", "relazionale", "concettuale", "neurale", "totale"):
            m = re.search(r'["\']?' + k + r'["\']?\s*:\s*(-?\d+(?:[.,]\d+)?)', t)
            if not m:
                raise ValueError("manca " + k)
            comp[k] = float(m.group(1).replace(",", "."))
        comp["vicinanza"] = v
        post(S + "/api/aehtra/calibra?" + kq, {"id": c["id"], "componenti": comp}, 60)
        fatti += 1
    except Exception as e:
        print("salto", c["a"], c["b"], str(e)[:80], flush=True)
    print("fatte", fatti, flush=True)
print("FINE", fatti, flush=True)
