// L'identificativo stabile permette di cambiare nome senza duplicare i dati.
export function archivioSurrexi(env) {
  const archivio = env.DATI;
  const precedente = archivio.idFromName("aethra");
  if (!env.SURREXI_ARCHIVIO_ID) return archivio.get(precedente);
  const configurato = archivio.idFromString(env.SURREXI_ARCHIVIO_ID);
  if (!configurato.equals(precedente)) throw new Error("Archivio Surrexi diverso da quello esistente");
  return archivio.get(configurato);
}
