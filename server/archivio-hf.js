// Archivio delle macchine su Hugging Face (dataset privato).
// Ogni backup è un commit nel dataset HF_ARCHIVIO_REPO, nella cartella della
// macchina (macchine/<provider>-<id>). Il token HF resta nel Worker; la macchina
// riceve solo HF_ARCHIVIO_TOKEN_MACCHINE, un token fine-grained limitato a quel dataset.
export const archivioConfigurato = env => Boolean(env.HF_ARCHIVIO_REPO && env.HF_ARCHIVIO_TOKEN);
export const idCommit = /^[a-f0-9]{40}$/;
export const cartellaMacchina = v => 'macchine/' + v.provider + '-' + v.id;
export const tokenMacchine = env => String(env.HF_ARCHIVIO_TOKEN_MACCHINE || env.HF_ARCHIVIO_TOKEN || '');

// Conferma che il commit esista nel dataset e che sia stato creato per questo lavoro.
export async function verificaCopia(env, sha, job) {
  if (!archivioConfigurato(env) || !idCommit.test(String(sha || ''))) return false;
  const repo = String(env.HF_ARCHIVIO_REPO).split('/').map(encodeURIComponent).join('/');
  let r;
  try {
    r = await fetch('https://huggingface.co/api/datasets/' + repo + '/commits/' + sha + '?limit=1', {
      headers: {authorization: 'Bearer ' + env.HF_ARCHIVIO_TOKEN}, redirect: 'manual', signal: AbortSignal.timeout(15000)});
  } catch { return false; }
  if (!r.ok) return false;
  const [c] = await r.json().catch(() => []);
  if (c?.id !== sha) return false;
  return !job || String(c.title || '').includes('job ' + job);
}
