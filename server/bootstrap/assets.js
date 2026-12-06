// Percorso distinto per i nuovi acquisti. I pod esistenti conservano il loro avvio.
import avvio from './avvio.sh';
import inferenza from './inferenza.sh';
import agente from './archivio-agent.py';
import server from '../pubblico/pod/aehtra_server.py';
import adattatore from '../pubblico/pod/aehtra_adattatore.py';
import gateway from '../pubblico/pod/surrexi2_proxy_vision.py';
import calcolo from '../pubblico/pod/surrexi2_calcolo.py';
import significato from '../pubblico/pod/surrexi2_significato.py';
import significatoAvvio from '../pubblico/pod/surrexi2_significato.sh';
import qwen from '../pubblico/pod/surrexi2_avvio.sh';
import pesi from '../pubblico/pod/qwen4-files.tsv';
import voce from '../pubblico/pod/voce_avvia.sh';
import sintesi from '../pubblico/pod/aehtra_voce.py';
import immagini from '../pubblico/pod/mira_immagini.py';
import immaginiAvvio from '../pubblico/pod/immagini_avvia.sh';
import video from '../pubblico/pod/mira_video.py';
import videoAvvio from '../pubblico/pod/video_avvia.sh';
const file = new Map(Object.entries({
  'avvio.sh': avvio, 'inferenza.sh':inferenza, 'archivio-agent.py':agente, 'aehtra_server.py': server, 'aehtra_adattatore.py': adattatore,
  'surrexi2_proxy_vision.py': gateway, 'surrexi2_calcolo.py': calcolo, 'surrexi2_significato.py': significato, 'surrexi2_significato.sh': significatoAvvio,
  'surrexi2_avvio.sh': qwen, 'qwen4-files.tsv': pesi,
  'voce_avvia.sh': voce, 'aehtra_voce.py': sintesi,
  'mira_immagini.py': immagini, 'immagini_avvia.sh': immaginiAvvio,
  'mira_video.py': video, 'video_avvia.sh': videoAvvio,
}));
export function assetDuale(path) {
  const contenuto = file.get(path.slice('/bootstrap-duale/v1/'.length));
  return new Response(contenuto || null, {status: contenuto ? 200 : 404});
}
