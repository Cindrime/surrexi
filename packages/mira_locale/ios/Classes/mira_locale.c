// Mira sul telefono: ponte minimo fra Dart (dart:ffi) e llama.cpp (licenza MIT).
// Un solo modello alla volta; le funzioni sono bloccanti e vanno chiamate da un
// isolate Dart dedicato, mai dal thread dell'interfaccia.
//
// Idea per gli iPhone con poca RAM (14 Pro Max: 6 GB): il modello resta sul disco
// (mmap), gli esperti MoE stanno nel buffer della CPU e iOS ne tiene in memoria solo
// le pagine usate di recente; la tabella n-gram di Qwen4 si legge riga per riga
// (lazy mode). In memoria vera restano solo i pesi piccoli comuni a ogni parola.

#if !defined(__APPLE__) && !defined(_POSIX_C_SOURCE)
#define _POSIX_C_SOURCE 199309L
#endif

#if __has_include(<llama/llama.h>)
#include <llama/llama.h>
#include <llama/ggml-cpu.h>
#include <llama/ggml-backend.h>
#include <llama/gguf.h>
#else
#include "llama.h"
#include "ggml-cpu.h"
#include "ggml-backend.h"
#include "gguf.h"
#endif

#include <errno.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <fcntl.h>
#include <unistd.h>

#if defined(__APPLE__)
#include <TargetConditionals.h>
#include <mach/mach.h>
#if TARGET_OS_IPHONE
#include <os/proc.h>
#endif
#endif

#define ML_EXPORT __attribute__((visibility("default"))) __attribute__((used))

static struct llama_model   * g_model   = NULL;
static struct llama_context * g_ctx     = NULL;
static struct llama_sampler * g_smpl    = NULL;
static const struct llama_vocab * g_vocab = NULL;

static char   g_errore[512];
static char   g_pezzo[256];
static char   g_stato[1024];
static char   g_log[8192];
static size_t g_log_len = 0;

static int     g_generati   = 0;
static int     g_max        = 0;
static int     g_n_prompt   = 0;
static int     g_finito     = 1;
static int     g_ferma      = 0;
static double  g_t_carica   = 0;
static double  g_t_prefill  = 0;
static double  g_t_inizio_gen = 0;
static double  g_t_gen      = 0;
static size_t  g_picco      = 0;
static llama_token g_prossimo = -1;

// gli esperti MoE (ffn_*_exps) restano nella memoria della CPU, cioè nel file mappato
static struct llama_model_tensor_buft_override g_override[5];
static int g_disco = 0;
static int g_traccia_strati = 0;
static int g_domande = 0;

// Mira «disco» (patch di llama.cpp, src/llama-mira-disco.cpp): esperti e tabelle restano sul disco
// e si leggono a pezzi quando servono. Serve perché iOS non lascia mappare il file intero.
ggml_backend_buffer_type_t llama_mira_disco_buft(void);
int  llama_mira_disco_apri(const char * const * paths, int n_paths, int n_thread_lettura);
void llama_mira_disco_chiudi(void);
bool llama_mira_disco_cb_eval(struct ggml_tensor * t, bool ask, void * user_data);
void llama_mira_disco_stat(uint64_t * byte_letti, double * secondi, uint64_t * byte_staging,
                           uint64_t * esperti_letti, uint64_t * esperti_trovati);
uint64_t llama_mira_disco_mappati(void);
void llama_mira_disco_comuni(int modo);
void llama_mira_disco_stat_comuni(uint64_t * byte_ram, uint64_t * byte_origine);
ML_EXPORT const char * ml_stima(const char * percorso);
static int g_modo_comuni = 0;
void llama_mira_disco_cache(size_t byte);
void llama_mira_disco_stat_cache(uint64_t * esperti_ram, uint64_t * byte_cache);

// i pezzi del modello: «nome-00001-of-00003.gguf» -> tutti e tre
static int pezzi_modello(const char * percorso, char pezzi[][1024], int max) {
    const char * of = strstr(percorso, "-of-");
    int n = 1;
    if (of && of - percorso > 6) {
        n = atoi(of + 4);
    }
    if (n <= 1 || n > max) {
        snprintf(pezzi[0], 1024, "%s", percorso);
        return 1;
    }
    char prefisso[1024];
    if (llama_split_prefix(prefisso, sizeof prefisso, percorso, 0, n) <= 0) {
        snprintf(pezzi[0], 1024, "%s", percorso);
        return 1;
    }
    for (int i = 0; i < n; i++) {
        llama_split_path(pezzi[i], 1024, prefisso, i, n);
    }
    return n;
}

// come llama_mira_disco_cb_eval, e durante la prima domanda scrive nel registro la memoria dopo ogni strato
static void registro(const char * fmt, ...);
static bool cb_disco(struct ggml_tensor * t, bool ask, void * ud) {
    bool r = llama_mira_disco_cb_eval(t, ask, ud);
    if (r && !ask && g_traccia_strati) {
        uint64_t b = 0, l = 0, tr = 0; double sec = 0;
        llama_mira_disco_stat(&b, &sec, NULL, &l, &tr);
        registro("%s: letti %.0f MB in %.1f s (esperti %llu, già pronti %llu)", t->name, b / 1048576.0, sec,
                 (unsigned long long) l, (unsigned long long) tr);
    }
    return r;
}

static double ora(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec / 1e9;
}

static void errore(const char * fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(g_errore, sizeof g_errore, fmt, ap);
    va_end(ap);
}

// memoria che iOS attribuisce all'app (è il numero che fa chiudere l'app se supera il limite)
static size_t impronta(void) {
#if defined(__APPLE__)
    task_vm_info_data_t info;
    mach_msg_type_number_t n = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t) &info, &n) == KERN_SUCCESS) {
        return (size_t) info.phys_footprint;
    }
    return 0;
#else
    FILE * f = fopen("/proc/self/statm", "r");
    long pagine = 0, residenti = 0;
    if (f) {
        if (fscanf(f, "%ld %ld", &pagine, &residenti) != 2) residenti = 0;
        fclose(f);
    }
    return (size_t) residenti * 4096;
#endif
}

// pagine che iOS ha dovuto rileggere dal disco (pesi mappati tolti dalla RAM e ricaricati)
static long pagine_rilette(void) {
#if defined(__APPLE__)
    task_events_info_data_t ev;
    mach_msg_type_number_t n = TASK_EVENTS_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_EVENTS_INFO, (task_info_t) &ev, &n) == KERN_SUCCESS) return ev.pageins;
    return -1;
#else
    return -1;
#endif
}

static size_t disponibile(void) {
#if defined(__APPLE__) && TARGET_OS_IPHONE
    return os_proc_available_memory();
#else
    return 0;
#endif
}

static void aggiorna_picco(void) {
    size_t m = impronta();
    if (m > g_picco) g_picco = m;
}

// Registro su file (8/12): sopravvive alla chiusura forzata di iOS, l'app lo mostra all'avvio dopo.
// stderr va nello stesso file, così anche un GGML_ABORT ci finisce dentro.
static int    g_registro = 0;
static double g_t_registro = 0;
static void registro(const char * fmt, ...) {
    if (!g_registro) return;
    fprintf(stderr, "[%7.1fs %5.0f MB, libera %5.0f MB] ", ora() - g_t_registro, impronta() / 1048576.0, disponibile() / 1048576.0);
    va_list ap;
    va_start(ap, fmt);
    vfprintf(stderr, fmt, ap);
    va_end(ap);
    fputc('\n', stderr);
    fflush(stderr);
}

ML_EXPORT int ml_registro(const char * percorso) {
    int fd = open(percorso, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) return -1;
    dup2(fd, 2);
    close(fd);
    setvbuf(stderr, NULL, _IONBF, 0);
    g_registro = 1;
    g_t_registro = ora();
    registro("registro aperto");
    return 0;
}

static void ricevi_log(enum ggml_log_level livello, const char * testo, void * dati) {
    (void) dati;
    if (g_registro && livello != GGML_LOG_LEVEL_DEBUG && strncmp(testo, "llama_model_loader: - ", 22) != 0 &&
        strncmp(testo, "print_info", 10) != 0) {
        fputs(testo, stderr);
    }
    if (livello < GGML_LOG_LEVEL_WARN && livello != GGML_LOG_LEVEL_CONT) return;
    size_t n = strlen(testo);
    if (g_log_len + n >= sizeof g_log) {
        // tiene la parte finale: è quella che spiega un errore
        size_t taglio = g_log_len / 2;
        memmove(g_log, g_log + taglio, g_log_len - taglio);
        g_log_len -= taglio;
    }
    if (n >= sizeof g_log) n = sizeof g_log - 1;
    memcpy(g_log + g_log_len, testo, n);
    g_log_len += n;
    g_log[g_log_len] = 0;
}

ML_EXPORT const char * ml_errore(void) { return g_errore; }
ML_EXPORT const char * ml_log(void)    { return g_log; }

ML_EXPORT void ml_libera(void) {
    if (g_smpl)  { llama_sampler_free(g_smpl); g_smpl = NULL; }
    if (g_ctx)   { llama_free(g_ctx);          g_ctx  = NULL; }
    if (g_model) { llama_model_free(g_model);  g_model = NULL; }
    if (g_disco) { llama_mira_disco_chiudi(); g_disco = 0; }
    g_vocab = NULL;
    g_finito = 1;
}

// percorso: il primo file (…-00001-of-00003.gguf); llama.cpp trova da solo gli altri pezzi.
// gpu: 1 = Metal per i pesi comuni, 0 = solo CPU. esperti_cpu: 1 = esperti dal disco via CPU.
// Ritorna 0 se va, altrimenti un codice negativo e ml_errore() spiega.
ML_EXPORT int ml_carica(const char * percorso, int n_ctx, int gpu, int esperti_cpu, int n_thread, int lazy_on) {
    ml_libera();
    g_errore[0] = 0;
    g_picco = 0;
    llama_log_set(ricevi_log, NULL);
    llama_backend_init();

    struct llama_model_params mp = llama_model_default_params();
    mp.n_gpu_layers = gpu ? -1 : 0;
    mp.load_mode    = LLAMA_LOAD_MODE_MMAP;
    mp.lazy_mode    = lazy_on ? LLAMA_LAZY_MODE_ON : LLAMA_LAZY_MODE_AUTO;
    mp.load_mtp     = false;
    g_disco = esperti_cpu == 2;
    if (g_disco) {
        // tutto sul processore, niente mappatura: i pesi grandi restano sul disco
        static char pezzi[8][1024];
        const char * pp[8];
        int n = pezzi_modello(percorso, pezzi, 8);
        for (int i = 0; i < n; i++) pp[i] = pezzi[i];
        if (llama_mira_disco_apri(pp, n, 4) != 0) {
            errore("Non riesco ad aprire i pezzi del modello (%d)", n);
            return -1;
        }
        // pesi comuni: in RAM così come sono se ci stanno, altrimenti ridotti a 4 bit sul telefono,
        // altrimenti mappati (lento: iOS li toglie e li rilegge a ogni parola)
        {
            const char * st = ml_stima(percorso);
            double residente = 0, area = 0;
            const char * q = strstr(st, "\"residente_mb\":");
            if (q) residente = atof(q + 15);
            q = strstr(st, "\"area_esperti_mb\":");
            if (q) area = atof(q + 18);
            double lib = disponibile() / 1048576.0;
            double base = area + 700;
            g_modo_comuni = 1;
            if (lib > 0) {
                g_modo_comuni = residente + base < lib ? 1 : (residente * 0.6 + base < lib ? 2 : 0);
            }
            const char * forza = getenv("MIRA_COMUNI");
            if (forza && *forza) g_modo_comuni = atoi(forza);
            llama_mira_disco_comuni(g_modo_comuni);
            registro("pesi comuni %.0f MB, area esperti %.0f MB, libera %.0f MB -> modo %d (0 mappati, 1 RAM, 2 RAM 4 bit)",
                     residente, area, lib, g_modo_comuni);
        }
        mp.n_gpu_layers = 0;
        mp.load_mode    = LLAMA_LOAD_MODE_NONE;
        mp.lazy_mode    = LLAMA_LAZY_MODE_OFF;
        g_override[0].pattern = "\\.ffn_(up|down|gate|gate_up)_(ch|)exps\\.weight$";
        g_override[0].buft    = llama_mira_disco_buft();
        g_override[1].pattern = "^per_layer_token_embd\\.weight$";
        g_override[1].buft    = llama_mira_disco_buft();
        g_override[2].pattern = "^token_embd\\.weight$";
        g_override[2].buft    = llama_mira_disco_buft();
        // tutto il resto: ogni peso mappato da solo (pagine del file, iOS le può liberare e ricaricare)
        g_override[3].pattern = ".";
        g_override[3].buft    = llama_mira_disco_buft();
        g_override[4].pattern = NULL;
        g_override[4].buft    = NULL;
        mp.tensor_buft_overrides = g_override;
        gpu = 0;
    } else if (esperti_cpu) {
        g_override[0].pattern = "\\.ffn_(up|down|gate|gate_up)_(ch|)exps";
        g_override[0].buft    = ggml_backend_cpu_buffer_type();
        g_override[1].pattern = NULL;
        g_override[1].buft    = NULL;
        mp.tensor_buft_overrides = g_override;
    }

    registro("apertura %s: contesto %d, gpu %d, modo %d, thread %d", percorso, n_ctx, gpu, esperti_cpu, n_thread);
    double t0 = ora();
    g_model = llama_model_load_from_file(percorso, mp);
    aggiorna_picco();
    registro("modello caricato: %s", g_model ? "sì" : "NO");
    if (!g_model) {
        errore("Il modello non si apre (memoria o file incompleto?)");
        return -1;
    }
    g_vocab = llama_model_get_vocab(g_model);

    struct llama_context_params cp = llama_context_default_params();
    cp.n_ctx           = n_ctx > 0 ? (uint32_t) n_ctx : 4096;
    cp.n_batch         = 256;
    cp.n_ubatch        = 256;
    cp.n_seq_max       = 1;
    cp.n_threads       = n_thread > 0 ? n_thread : 4;
    cp.n_threads_batch = cp.n_threads;
    cp.offload_kqv     = gpu ? true : false;
    cp.no_perf         = false;
    if (g_disco) {
        // lotti piccoli: meno memoria di calcolo e meno esperti diversi da leggere per volta
        cp.n_batch  = 64;
        cp.n_ubatch = 64;
        cp.cb_eval           = cb_disco;
        cp.cb_eval_user_data = NULL;
    }
    g_ctx = llama_init_from_model(g_model, cp);
    aggiorna_picco();
    if (!g_ctx) {
        errore("Il contesto non si crea (memoria?)");
        ml_libera();
        return -2;
    }
    g_t_carica = ora() - t0;
    g_domande = 0;
    if (g_disco) {
        // cache degli esperti in RAM: quello che resta libero meno ~1 GB di margine, al massimo 1,2 GB
        size_t lib = disponibile();
        size_t cache = 256u << 20; // sul PC (disponibile sconosciuto)
        if (lib > 0) cache = lib > (1000u << 20) ? lib - (1000u << 20) : 0;
        if (cache > (1200u << 20)) cache = 1200u << 20;
        llama_mira_disco_cache(cache);
        registro("cache esperti: %.0f MB", cache / 1048576.0);
    }
    registro("pronta in %.1f s", g_t_carica);
    return 0;
}

static void nuovo_campionatore(float temp, float top_p, int top_k, float rip) {
    if (g_smpl) llama_sampler_free(g_smpl);
    struct llama_sampler_chain_params sp = llama_sampler_chain_default_params();
    g_smpl = llama_sampler_chain_init(sp);
    llama_sampler_chain_add(g_smpl, llama_sampler_init_top_k(top_k > 0 ? top_k : 20));
    if (rip > 1.0f) llama_sampler_chain_add(g_smpl, llama_sampler_init_penalties(llama_vocab_n_tokens(g_vocab), 64, rip, 0.0f, 0.0f));
    llama_sampler_chain_add(g_smpl, llama_sampler_init_top_p(top_p > 0 ? top_p : 0.95f, 1));
    llama_sampler_chain_add(g_smpl, llama_sampler_init_temp(temp > 0 ? temp : 0.7f));
    llama_sampler_chain_add(g_smpl, llama_sampler_init_dist((uint32_t) time(NULL)));
}

#if defined(__clang__)
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
#else
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wdeprecated-declarations"
#endif

// Legge tutto il testo (già nel formato chat di Qwen4) e prepara la prima parola.
ML_EXPORT int ml_avvia(const char * testo, int max_token, float temp, float top_p, int top_k, float rip) {
    if (!g_ctx) { errore("Modello non caricato"); return -1; }
    g_errore[0] = 0;
    g_finito = 1;
    g_ferma = 0;
    g_generati = 0;
    g_max = max_token > 0 ? max_token : 1024;
    llama_memory_clear(llama_get_memory(g_ctx), true);
    nuovo_campionatore(temp, top_p, top_k, rip);

    int32_t lung = (int32_t) strlen(testo);
    int32_t cap  = lung + 16;
    llama_token * tok = (llama_token *) malloc(sizeof(llama_token) * cap);
    if (!tok) { errore("Memoria esaurita"); return -2; }
    int32_t n = llama_tokenize(g_vocab, testo, lung, tok, cap, false, true);
    if (n < 0) {
        free(tok);
        errore("Testo troppo lungo da leggere");
        return -3;
    }
    if ((uint32_t) n + 8 >= llama_n_ctx(g_ctx)) {
        free(tok);
        errore("Conversazione troppo lunga per la memoria di Mira sul telefono (%d parole)", n);
        return -4;
    }
    g_n_prompt = n;

    double t0 = ora();
    const int32_t blocco = g_disco ? 64 : 256;
    registro("domanda: %d token, lotti da %d", n, blocco);
    g_traccia_strati = g_domande++ == 0;
    for (int32_t i = 0; i < n; i += blocco) {
        int32_t m = n - i < blocco ? n - i : blocco;
        if (llama_decode(g_ctx, llama_batch_get_one(tok + i, m)) != 0) {
            free(tok);
            errore("Lettura del testo non riuscita");
            return -5;
        }
        aggiorna_picco();
        if (g_ferma) { free(tok); return -6; }
    }
    free(tok);
    g_t_prefill = ora() - t0;
    registro("domanda letta in %.1f s", g_t_prefill);
    g_t_inizio_gen = ora();
    g_t_gen = 0;
    g_prossimo = llama_sampler_sample(g_smpl, g_ctx, -1);
    g_finito = 0;
    return n;
}

// Il pezzo di testo successivo; stringa vuota quando la risposta è finita.
ML_EXPORT const char * ml_passo(void) {
    g_pezzo[0] = 0;
    if (g_finito || !g_ctx) return g_pezzo;
    if (g_ferma || g_generati >= g_max || llama_vocab_is_eog(g_vocab, g_prossimo)) {
        g_finito = 1;
        g_t_gen = ora() - g_t_inizio_gen;
        return g_pezzo;
    }
    llama_token t = g_prossimo;
    int32_t k = llama_token_to_piece(g_vocab, t, g_pezzo, (int32_t) sizeof g_pezzo - 1, 0, false);
    g_pezzo[k > 0 ? k : 0] = 0;
    llama_sampler_accept(g_smpl, t);
    g_generati++;
    if (llama_decode(g_ctx, llama_batch_get_one(&t, 1)) != 0) {
        errore("Errore mentre Mira scriveva");
        g_finito = 1;
        g_t_gen = ora() - g_t_inizio_gen;
        return g_pezzo;
    }
    aggiorna_picco();
    if (g_generati <= 20 || g_generati % 10 == 0) registro("parola %d scritta (%.1f s dall'inizio, pagine rilette %ld)", g_generati, ora() - g_t_inizio_gen, pagine_rilette());
    if (g_generati >= 2) g_traccia_strati = 0;
    g_prossimo = llama_sampler_sample(g_smpl, g_ctx, -1);
    g_t_gen = ora() - g_t_inizio_gen;
    // un pezzo vuoto non deve sembrare la fine: un token di solo controllo diventa uno spazio nullo
    if (g_pezzo[0] == 0) { g_pezzo[0] = '\x01'; g_pezzo[1] = 0; }
    return g_pezzo;
}

#if defined(__clang__)
#pragma clang diagnostic pop
#else
#pragma GCC diagnostic pop
#endif

ML_EXPORT void ml_ferma(void) { g_ferma = 1; }

// Misure per la pagina di prova, in JSON.
ML_EXPORT const char * ml_stato(void) {
    size_t m = impronta();
    if (m > g_picco) g_picco = m;
    double vel = g_t_gen > 0 ? g_generati / g_t_gen : 0;
    double vel_p = g_t_prefill > 0 ? g_n_prompt / g_t_prefill : 0;
    uint64_t d_byte = 0, d_staging = 0, d_letti = 0, d_trovati = 0;
    double d_s = 0;
    uint64_t d_ram = 0, d_cache = 0, c_ram = 0, c_orig = 0;
    if (g_disco) {
        llama_mira_disco_stat_comuni(&c_ram, &c_orig);
        llama_mira_disco_stat(&d_byte, &d_s, &d_staging, &d_letti, &d_trovati);
        llama_mira_disco_stat_cache(&d_ram, &d_cache);
    }
    int k = snprintf(g_stato, sizeof g_stato,
        "{\"disco\":%s,\"disco_mb_letti\":%.0f,\"disco_s\":%.1f,\"staging_mb\":%.0f,"
        "\"esperti_letti\":%llu,\"esperti_trovati\":%llu,\"mappati_mb\":%.0f,"
        "\"esperti_ram\":%llu,\"cache_mb\":%.0f,\"pagine_rilette\":%ld,"
        "\"comuni_modo\":%d,\"comuni_mb\":%.0f,\"comuni_origine_mb\":%.0f,",
        g_disco ? "true" : "false", d_byte / 1048576.0, d_s, d_staging / 1048576.0,
        (unsigned long long) d_letti, (unsigned long long) d_trovati,
        g_disco ? llama_mira_disco_mappati() / 1048576.0 : 0.0,
        (unsigned long long) d_ram, d_cache / 1048576.0, pagine_rilette(),
        g_modo_comuni, c_ram / 1048576.0, c_orig / 1048576.0);
    snprintf(g_stato + k, sizeof g_stato - k,
        "\"caricato\":%s,\"memoria_mb\":%.0f,\"picco_mb\":%.0f,\"disponibile_mb\":%.0f,"
        "\"carica_s\":%.1f,\"prompt_token\":%d,\"lettura_s\":%.1f,\"lettura_tps\":%.1f,"
        "\"generati\":%d,\"scrittura_s\":%.1f,\"scrittura_tps\":%.2f,\"finito\":%s}",
        g_ctx ? "true" : "false", m / 1048576.0, g_picco / 1048576.0, disponibile() / 1048576.0,
        g_t_carica, g_n_prompt, g_t_prefill, vel_p,
        g_generati, g_t_gen, vel, g_finito ? "true" : "false");
    return g_stato;
}

// Stima (8/12): quanta RAM serve in modo disco, prima di aprire. Legge solo le intestazioni dei pezzi.
static char g_stima[4096];
static int disco_famiglia(const char * nome) {
    return strstr(nome, "_exps.weight") != NULL || strcmp(nome, "per_layer_token_embd.weight") == 0 ||
           strcmp(nome, "token_embd.weight") == 0;
}
ML_EXPORT const char * ml_stima(const char * percorso) {
    static char pezzi[8][1024];
    int n = pezzi_modello(percorso, pezzi, 8);
    double residente = 0, mtp = 0, esperti_strato = 0, disco = 0;
    int max_blk = -1;
    char grandi[2048] = "";
    size_t gl = 0;
    // primo giro: blocco più alto (MTP, non caricato)
    for (int pass = 0; pass < 2; pass++) {
        double esp[4] = {0, 0, 0, 0};
        for (int i = 0; i < n; i++) {
            struct gguf_init_params gp = { true, NULL };
            struct gguf_context * g = gguf_init_from_file(pezzi[i], gp);
            if (!g) { snprintf(g_stima, sizeof g_stima, "{\"errore\":\"intestazione illeggibile: %s\"}", pezzi[i]); return g_stima; }
            int64_t nt = gguf_get_n_tensors(g);
            for (int64_t k = 0; k < nt; k++) {
                const char * nome = gguf_get_tensor_name(g, k);
                double sz = (double) gguf_get_tensor_size(g, k);
                int blk = strncmp(nome, "blk.", 4) == 0 ? atoi(nome + 4) : -1;
                if (pass == 0) { if (blk > max_blk) max_blk = blk; continue; }
                if (blk == max_blk) { mtp += sz; continue; }
                if (disco_famiglia(nome)) {
                    disco += sz;
                    if (blk == 0) {
                        int f = strstr(nome, "gate_up") ? 3 : strstr(nome, "up_") ? 0 : strstr(nome, "gate_") ? 1 : 2;
                        esp[f] += sz;
                    }
                    continue;
                }
                residente += sz;
                if (sz > 40.0 * 1048576 && gl < sizeof grandi - 120)
                    gl += snprintf(grandi + gl, sizeof grandi - gl, "%s%s %.0f MB", gl ? ", " : "", nome, sz / 1048576.0);
            }
            gguf_free(g);
        }
        if (pass == 1) esperti_strato = esp[0] + esp[1] + esp[2] + esp[3];
    }
    snprintf(g_stima, sizeof g_stima,
        "{\"pezzi\":%d,\"residente_mb\":%.0f,\"area_esperti_mb\":%.0f,\"sul_disco_mb\":%.0f,\"mtp_mb\":%.0f,"
        "\"disponibile_mb\":%.0f,\"grandi\":\"%s\"}",
        n, residente / 1048576.0, esperti_strato / 1048576.0, disco / 1048576.0, mtp / 1048576.0,
        disponibile() / 1048576.0, grandi);
    return g_stima;
}

// Diagnosi (8/12): quanto spazio di indirizzi concede iOS a questa app.
// Prova a mappare il file in sola lettura con dimensioni crescenti e poi tutti i pezzi insieme.
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

static char g_diagnosi[2048];

ML_EXPORT const char * ml_diagnosi_mmap(const char * p1, const char * p2, const char * p3) {
    const char * percorsi[3] = { p1, p2, p3 };
    int    fd[3]  = { -1, -1, -1 };
    size_t dim[3] = { 0, 0, 0 };
    size_t n = 0;
    n += snprintf(g_diagnosi + n, sizeof g_diagnosi - n, "disponibile %.0f MB; ", disponibile() / 1048576.0);
    for (int i = 0; i < 3; i++) {
        if (!percorsi[i] || !percorsi[i][0]) continue;
        fd[i] = open(percorsi[i], O_RDONLY);
        struct stat st;
        if (fd[i] >= 0 && fstat(fd[i], &st) == 0) dim[i] = (size_t) st.st_size;
    }
    // pezzo più grande: prima 1 GB, poi raddoppia, poi l'intero file
    int g = dim[1] > dim[0] ? 1 : 0;
    if (fd[g] >= 0) {
        size_t max_ok = 0;
        size_t prove[] = { 1ull<<30, 2ull<<30, 4ull<<30, 6ull<<30, 8ull<<30, 12ull<<30, 16ull<<30, 20ull<<30, dim[g] };
        for (size_t k = 0; k < sizeof prove / sizeof prove[0]; k++) {
            size_t s = prove[k] < dim[g] ? prove[k] : dim[g];
            void * a = mmap(NULL, s, PROT_READ, MAP_SHARED, fd[g], 0);
            if (a == MAP_FAILED) {
                n += snprintf(g_diagnosi + n, sizeof g_diagnosi - n, "mmap %.1f GB NO (%s); ", s / 1073741824.0, strerror(errno));
                break;
            }
            munmap(a, s);
            max_ok = s;
            if (s == dim[g]) break;
        }
        n += snprintf(g_diagnosi + n, sizeof g_diagnosi - n, "massimo un pezzo: %.1f GB; ", max_ok / 1073741824.0);
    }
    // tutti i pezzi mappati insieme (come fa llama.cpp)
    void * a[3] = { NULL, NULL, NULL };
    size_t tot = 0;
    int ok = 1;
    for (int i = 0; i < 3; i++) {
        if (fd[i] < 0 || !dim[i]) continue;
        a[i] = mmap(NULL, dim[i], PROT_READ, MAP_SHARED, fd[i], 0);
        if (a[i] == MAP_FAILED) { a[i] = NULL; ok = 0; break; }
        tot += dim[i];
    }
    n += snprintf(g_diagnosi + n, sizeof g_diagnosi - n, "tutti insieme: %s (%.1f GB); ", ok ? "OK" : "NO", tot / 1073741824.0);
    for (int i = 0; i < 3; i++) {
        if (a[i]) munmap(a[i], dim[i]);
        if (fd[i] >= 0) close(fd[i]);
    }
    // anonimo riservato senza file, per confronto
    size_t riserva = 0;
    for (size_t s = 1ull<<30; s <= (64ull<<30); s *= 2) {
        void * r = mmap(NULL, s, PROT_NONE, MAP_PRIVATE | MAP_ANON, -1, 0);
        if (r == MAP_FAILED) break;
        munmap(r, s);
        riserva = s;
    }
    snprintf(g_diagnosi + n, sizeof g_diagnosi - n, "riserva anonima max: %.0f GB", riserva / 1073741824.0);
    return g_diagnosi;
}
