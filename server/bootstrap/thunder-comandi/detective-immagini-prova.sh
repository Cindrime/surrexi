#!/usr/bin/env bash
# Prova: copertina e sfondo per un caso Detective vero di Allusive, con il servizio immagini di Mira (8020).
# Non riavvia nulla. Parte solo se non c'è un video in corso e se llama-server ha posti liberi.
set +e
echo "--- inizio $(date -u)"
curl -s -m 5 127.0.0.1:8021/stato; echo
curl -s -m 5 127.0.0.1:8020/stato; echo
python3 - <<'PY'
import json, urllib.request, base64, time, re
def get(u, t=20): return json.load(urllib.request.urlopen(urllib.request.Request(u, headers={'user-agent': 'Mozilla/5.0 (Mira prova)'}), timeout=t))
try:
    v = get('http://127.0.0.1:8021/stato', 5)
    if v.get('sulla_gpu') or v.get('in_coda'): print('video in corso o in coda: esco'); raise SystemExit
except SystemExit: raise
except Exception as e: print('video: nessun servizio o stato illeggibile', e)
slots = get('http://127.0.0.1:8086/slots', 5)
occupati = sum(1 for s in slots if s.get('is_processing'))
print('posti llama occupati', occupati, 'su', len(slots))
casi = get('https://affinity.sascau1607.workers.dev/api/casi')['casi']
print('casi approvati', len(casi))
if not casi:
    # nessun caso ancora approvato: uno di quelli scritti da Allusive sulla macchina (sola lettura)
    import glob, os
    for f in sorted(glob.glob('/workspace/allusive/**/caso*.json', recursive=True) + glob.glob('/workspace/allusive/**/casi*.json', recursive=True),
                    key=os.path.getmtime, reverse=True):
        try:
            d = json.load(open(f))
        except Exception:
            continue
        def trova(x, out):
            if isinstance(x, dict):
                if (x.get('titolo') or x.get('title')) and (x.get('intro') or x.get('introduzione') or x.get('capitoli')):
                    out.append(x)
                else:
                    for v in x.values(): trova(v, out)
            elif isinstance(x, list):
                for v in x: trova(v, out)
            return out
        lista = trova(d, [])
        if not lista and isinstance(d, dict): print('chiavi', f, list(d)[:15])
        print('file', f, len(lista))
        if lista: casi = lista; break
c = casi[-1]
c.setdefault('id', 'locale'); c['titolo'] = c.get('titolo') or c.get('title')
c['intro'] = c.get('intro') or c.get('introduzione') or ' '.join(str(x.get('testo', ''))[:200] for x in c.get('capitoli', [])[:2] if isinstance(x, dict))
print('CASO', c['id'], '|', c.get('tema'), '|', c['titolo'])
print('INTRO', c['intro'][:400].replace('\n', ' '))
def inglese(cosa):
    if occupati >= 2: return None
    msg = ('Write ONE English prompt (max 70 words) for an image generator. ' + cosa +
           ' Story (Italian): title "' + c['titolo'] + '", setting "' + str(c.get('tema', '')) + '", intro: ' + c['intro'][:600] +
           ' Style: dark cinematic noir mystery illustration, deep indigo and violet night, warm gold light accents, painterly, highly detailed. '
           'No people faces in close-up, no text, no letters. Reply with the prompt only.')
    corpo = json.dumps({'messages': [{'role': 'user', 'content': msg}], 'max_tokens': 160, 'temperature': 0.6,
                        'chat_template_kwargs': {'enable_thinking': False}}).encode()
    r = json.load(urllib.request.urlopen(urllib.request.Request('http://127.0.0.1:8086/v1/chat/completions', data=corpo,
                                                                 headers={'content-type': 'application/json'}), timeout=40))
    return r['choices'][0]['message']['content'].strip().strip('"')
def genera(nome, prompt, w, h):
    corpo = json.dumps({'prompt': prompt, 'larghezza': w, 'altezza': h, 'passi': 4, 'seme': 7}).encode()
    t = time.time()
    r = urllib.request.urlopen(urllib.request.Request('http://127.0.0.1:8020/genera', data=corpo, headers={'content-type': 'application/json'}), timeout=600)
    b = r.read(); print(nome, r.status, r.headers.get('content-type'), len(b), 'byte in', round(time.time() - t, 1), 's')
    if r.status == 202: print(b[:300]); return
    open('/tmp/' + nome + '.jpg', 'wb').write(b)
p1 = inglese('It is the BOOK COVER of the case: one striking central scene that sums up the mystery, vertical composition.') or \
     ('dark noir mystery book cover, ' + str(c.get('tema', '')) + ', a single striking scene, deep indigo night, gold light, painterly, no text')
p2 = inglese('It is the BACKGROUND shown behind the text while reading the case: a calm, wide view of the place where the story happens, '
             'empty middle area, low contrast, no characters.') or \
     ('atmospheric background of ' + str(c.get('tema', '')) + ', night, deep indigo and violet, soft gold lights, calm, empty center, no text')
print('PROMPT COPERTINA', p1); print('PROMPT SFONDO', p2)
genera('copertina', p1, 768, 1024)
genera('sfondo', p2, 768, 1344)
PY
cd /tmp && for n in copertina sfondo; do
  [[ -s $n.jpg ]] || continue
  /workspace/flux/venv/bin/python3 -c "from PIL import Image; im=Image.open('$n.jpg'); im.thumbnail((540,945)); im.save('$n.webp', quality=80)"
  echo "INIZIO_$n"; base64 -w0 $n.webp; echo; echo "FINE_$n"
done
echo "--- fine $(date -u)"
