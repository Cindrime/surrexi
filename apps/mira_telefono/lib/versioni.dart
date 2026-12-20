// Le versioni di Mira che si possono scaricare sul telefono.
// File pubblici di ggml-org/Qwen4-35B-A3B-GGUF (licenza Apache 2.0), stessa base della Mira del server.
// Dimensioni lette su Hugging Face il 7/12/2026: servono per riprendere lo scaricamento e controllare i file.
class FileModello {
  const FileModello(this.nome, this.byte);
  final String nome;
  final int byte;
  String get indirizzo => 'https://huggingface.co/ggml-org/Qwen4-35B-A3B-GGUF/resolve/main/$nome';
}

class VersioneMira {
  const VersioneMira(this.id, this.titolo, this.descrizione, this.file);
  final String id;
  final String titolo;
  final String descrizione;
  final List<FileModello> file;

  int get byteTotali => file.fold(0, (a, f) => a + f.byte);
  String get gb => (byteTotali / 1e9).toStringAsFixed(1);
}

const versioni = [
  VersioneMira('q2k', 'Leggera', 'Esperti a 2 bit: legge meno dal disco, quindi è più veloce.', [
    FileModello('Qwen4-35B-A3B-Q2_K-00001-of-00003.gguf', 10948256),
    FileModello('Qwen4-35B-A3B-Q2_K-00002-of-00003.gguf', 23459811904),
    FileModello('Qwen4-35B-A3B-Q2_K-00003-of-00003.gguf', 4393913760),
  ]),
  VersioneMira('q4km', 'Precisa', 'Uguale alla Mira del server (Q4_K_M): risposte migliori, più lenta.', [
    FileModello('Qwen4-35B-A3B-Q4_K_M-00001-of-00003.gguf', 10948032),
    FileModello('Qwen4-35B-A3B-Q4_K_M-00002-of-00003.gguf', 27989660224),
    FileModello('Qwen4-35B-A3B-Q4_K_M-00003-of-00003.gguf', 4897230240),
  ]),
];
