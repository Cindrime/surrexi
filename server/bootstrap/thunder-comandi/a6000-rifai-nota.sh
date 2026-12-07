#!/usr/bin/env bash
# Rifai col metodo nuovo (la nota dell'admin guida il singolo indizio, parola giusta per gli enigmi in 6 lingue).
# Aspetta che le 8 parti di Rifai in corso finiscano, poi fa un altro giro su tutti i rimandati rimasti.
set -uo pipefail
cd /workspace/lavoro || exit 0
curl -sfL -o rifai_enigmi.py.nuovo "https://raw.githubusercontent.com/Cindrime/Affinity/91b7fa6b2b663d2069940390204a3d532aa5da4d/strumenti/mira/rifai_enigmi.py" || exit 0
cat > /workspace/rifai_attesa.sh <<'IN'
#!/usr/bin/env bash
cd /workspace/lavoro || exit 0
# Andrei 7/12: i rimandati vengono prima: si parte subito su 4 posti (2 per scheda)
mv rifai_enigmi.py.nuovo rifai_enigmi.py
set -a; . /etc/allusive-enigmi.env; set +a
echo "=== rifai metodo nuovo $(date -u)" >> /workspace/a6000.log
for k in 0 1 2 3; do
  MIRA_URL=http://127.0.0.1:$((8086 + k % 2))/v1/chat/completions ENIGMI_V2_VELOCE=1 RIFAI_PARTE=$k/4 \
    ENIGMI_V2_AVANZAMENTO=rifai_avanzamento_nota_$k.json python3 rifai_enigmi.py > rifai_nota_$k.log 2>&1 &
done
wait
echo "=== rifai metodo nuovo finito $(date -u)" >> /workspace/a6000.log
IN
pkill -f "rifai_attesa.sh" 2>/dev/null
nohup setsid bash /workspace/rifai_attesa.sh >/dev/null 2>&1 &
echo "=== rifai nota in attesa $(date -u); rifai in corso: $(pgrep -fc 'python3 [r]ifai_enigmi.py')" >> /workspace/a6000.log
