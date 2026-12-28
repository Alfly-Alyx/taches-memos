#include "llama_embarque.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <clocale>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <mutex>
#include <new>
#include <string>
#include <vector>

#include "ggml-cpu.h"
#include "llama.h"

#if defined(__APPLE__)
#include <TargetConditionals.h>
#endif

#if defined(__ANDROID__) && defined(__aarch64__)
#include <asm/hwcap.h>
#include <sys/auxv.h>
#endif

#if defined(__ANDROID__)
#include <sched.h>

#include <cstdio>
#endif

#ifndef LE_LLAMA_CPP_VERSION
#define LE_LLAMA_CPP_VERSION "inconnue"
#endif

namespace {

// Derniers messages d'erreur de llama.cpp, pour expliquer un échec.
std::mutex g_journal_mutex;
std::string g_journal;

void journal(enum ggml_log_level niveau, const char* texte, void*) {
  if (niveau < GGML_LOG_LEVEL_WARN || texte == nullptr) return;
  std::lock_guard<std::mutex> verrou(g_journal_mutex);
  g_journal += texte;
  if (g_journal.size() > 4000) g_journal.erase(0, g_journal.size() - 2000);
}

std::string journal_recent() {
  std::lock_guard<std::mutex> verrou(g_journal_mutex);
  if (g_journal.size() <= 600) return g_journal;
  return g_journal.substr(g_journal.size() - 600);
}

void journal_vider() {
  std::lock_guard<std::mutex> verrou(g_journal_mutex);
  g_journal.clear();
}

void ecrire_erreur(char* erreur, int32_t taille, const std::string& message) {
  if (erreur == nullptr || taille <= 0) return;
  std::string m = message;
  const std::string detail = journal_recent();
  if (!detail.empty()) m += "\n" + detail;
  const size_t n = std::min(m.size(), static_cast<size_t>(taille - 1));
  std::memcpy(erreur, m.data(), n);
  erreur[n] = '\0';
}

// Le calcul (ggml-cpu) est compilé, sur Android arm64, avec les
// instructions ARMv8.2 « dotprod » et « fp16 » (voir CMakeLists.txt). Ce
// fichier-ci ne l'est pas : la vérification tourne sur tout processeur,
// avant le premier appel à llama.cpp.
bool processeur_compatible() {
#if defined(__ANDROID__) && defined(__aarch64__)
  const unsigned long hwcap = getauxval(AT_HWCAP);
  return (hwcap & HWCAP_ASIMDDP) != 0 && (hwcap & HWCAP_ASIMDHP) != 0;
#else
  return true;
#endif
}

// Cœurs de calcul pour CE calcul, au plus [maximum] : remplit [masque]
// (GGML_MAX_N_THREADS cases) et renvoie leur nombre, 0 si on ne sait pas
// (alors : [maximum] fils, placés par le système).
//
// Android range l'appli dans un groupe de cœurs selon son état : à l'écran
// tous les cœurs, avec le service de fond tous sauf le plus grand, en
// arrière-plan les petits seulement (relevé adb 12/12/2026 : Pixel 9
// « foreground » = cpu 0-6, soit 4 petits A520 + 3 A720 ; Pixel 8 = 0-7,
// 4 petits A510 + 4 A715). Les fils s'attendent à chaque étape de
// l'écriture d'un jeton : un seul fil posé sur un petit cœur impose son
// rythme aux autres (Pixel 8 écran éteint sur batterie, 12/12/2026 :
// 0,6-0,9 jeton/s au lieu de 4,6, un fil occupé et trois en attente). On
// garde donc les fils sur les cœurs non petits permis (Pixel 9 écran
// éteint : 3), ou, s'il n'y a que des petits cœurs, sur ceux-là.
//
// Les cœurs permis se lisent sur le fil principal de l'appli
// (/proc/self/status) : les fils de calcul, eux, sont restreints par nous.
int32_t coeurs_de_calcul(int32_t maximum, bool* masque) {
  std::memset(masque, 0, GGML_MAX_N_THREADS * sizeof(bool));
#if defined(__ANDROID__)
  bool permis[GGML_MAX_N_THREADS] = {false};
  bool lu = false;
  if (FILE* f = std::fopen("/proc/self/status", "r")) {
    char ligne[512];
    while (std::fgets(ligne, sizeof(ligne), f) != nullptr) {
      if (std::strncmp(ligne, "Cpus_allowed_list:", 18) != 0) continue;
      const char* c = ligne + 18;
      while (*c != '\0' && *c != '\n') {
        while (*c == ' ' || *c == '\t' || *c == ',') ++c;
        if (*c < '0' || *c > '9') break;
        char* fin = nullptr;
        long a = std::strtol(c, &fin, 10);
        long b = a;
        c = fin;
        if (*c == '-') b = std::strtol(c + 1, &fin, 10), c = fin;
        for (long i = a; i <= b && i < GGML_MAX_N_THREADS; ++i) {
          if (i >= 0) permis[i] = lu = true;
        }
      }
      break;
    }
    std::fclose(f);
  }
  if (!lu) {
    cpu_set_t ens;
    CPU_ZERO(&ens);
    if (sched_getaffinity(0, sizeof(ens), &ens) != 0) return 0;
    for (int i = 0; i < GGML_MAX_N_THREADS && i < CPU_SETSIZE; ++i) {
      if (CPU_ISSET(i, &ens)) permis[i] = lu = true;
    }
    if (!lu) return 0;
  }
  long freq[GGML_MAX_N_THREADS] = {0};
  int n = 0;
  long fmin = 0, fmax = 0;
  for (; n < GGML_MAX_N_THREADS; ++n) {
    char chemin[96];
    std::snprintf(chemin, sizeof(chemin),
                  "/sys/devices/system/cpu/cpu%d/cpufreq/cpuinfo_max_freq", n);
    FILE* f = std::fopen(chemin, "r");
    if (f == nullptr) break;
    long v = 0;
    if (std::fscanf(f, "%ld", &v) != 1) v = 0;
    std::fclose(f);
    freq[n] = v;
    if (v > 0 && (fmin == 0 || v < fmin)) fmin = v;
    if (v > fmax) fmax = v;
  }
  if (n == 0) return 0;
  // Cœurs non petits permis (le plus grand n'est permis qu'à l'écran).
  std::vector<int> grands, petits;
  for (int i = 0; i < n; ++i) {
    if (!permis[i]) continue;
    if (fmin < fmax && freq[i] == fmin) {
      petits.push_back(i);
    } else {
      grands.push_back(i);
    }
  }
  // Tous les cœurs de la classe choisie vont dans le masque, même s'il y a
  // moins de fils : un fil gêné par un autre programme peut changer de
  // cœur (banc Pixel 8 écran allumé, 12/12/2026 : 4 fils fixés sur 4 des 5
  // cœurs rapides, 2 cas sur 16 à 0,5-2 jetons/s).
  const std::vector<int>& choix = grands.empty() ? petits : grands;
  for (int c : choix) masque[c] = true;
  return std::min(static_cast<int32_t>(choix.size()), maximum);
#else
  (void)maximum;
  return 0;
#endif
}

std::once_flag g_init;

void initialiser() {
  std::call_once(g_init, [] {
    std::setlocale(LC_NUMERIC, "C");
    llama_log_set(journal, nullptr);
    llama_backend_init();
  });
}

}  // namespace

// Réglages d'essai (versions de test) : fichier texte facultatif, posé par
// adb dans le dossier de l'appli, lu à chaque calcul. Lignes « clé=valeur » :
// prio=basse|normale (classe des fils), fils=N (au plus), epingle=0 (fils
// laissés au système), poll=N (attente active des fils, 0-100). Sans
// fichier : réglages de l'appli.
struct options_essai {
  int prio = GGML_SCHED_PRIO_LOW;
  int fils = 0;
  bool epingle = true;
  int poll = -1;  // -1 : valeur de llama.cpp
};

options_essai lire_options_essai() {
  options_essai o;
#if defined(__ANDROID__)
  FILE* f = std::fopen(
      "/storage/emulated/0/Android/data/fr.alyx.taches_memos/files/"
      "ia-essai.txt",
      "r");
  if (f == nullptr) return o;
  char ligne[128];
  while (std::fgets(ligne, sizeof(ligne), f) != nullptr) {
    char cle[32] = {0}, val[32] = {0};
    if (std::sscanf(ligne, " %31[^= ] = %31s", cle, val) != 2) continue;
    const std::string k = cle, v = val;
    if (k == "prio") {
      o.prio = v == "normale" ? GGML_SCHED_PRIO_NORMAL : GGML_SCHED_PRIO_LOW;
    } else if (k == "fils") {
      o.fils = std::atoi(val);
    } else if (k == "epingle") {
      o.epingle = v != "0";
    } else if (k == "poll") {
      o.poll = std::max(0, std::min(100, std::atoi(val)));
    }
  }
  std::fclose(f);
#endif
  return o;
}

struct le_moteur {
  llama_model* modele = nullptr;
  llama_context* contexte = nullptr;
  const llama_vocab* vocab = nullptr;
  llama_batch_ext* lot = nullptr;
  // Fils de calcul en priorité basse : l'ordinateur reste fluide pendant
  // que l'IA travaille (demande, 06/12/2026).
  ggml_threadpool* fils = nullptr;
  // Réserves remplacées : llama.cpp met encore l'ancienne en pause au calcul
  // suivant. Libérées avant, l'appli plantait (« destroyed mutex », Pixel 8,
  // 28/12/2026).
  std::vector<ggml_threadpool*> anciens_fils;
  int32_t n_fils = 1;  // fils demandés au chargement (maximum)
  int32_t n_actifs = 0;  // fils de la réserve actuelle
  bool masque[GGML_MAX_N_THREADS] = {false};  // cœurs de la réserve actuelle
  int prio = GGML_SCHED_PRIO_LOW;
  int poll = -1;
  std::string gabarit;
  // Dossier où l'état après la consigne est gardé d'un chargement du modèle
  // à l'autre (vide : pas de fichier), et identité du modèle pour le nom.
  std::string dossier_consigne;
  std::string identite;
  int32_t taille_lot = 512;
  std::mutex occupe;
  // jetons lus, produits, ms lecture, ms production, jetons repris du cache
  // puis fils de calcul utilisés
  // puis, pendant l'écriture : ms de calcul (modèle) et ms de tirage du
  // jeton (grammaire comprise)
  // puis nombre de jetons retirés avec la grammaire
  // puis origine de la consigne reprise (0 aucune, 1 mémoire, 2 fichier) et
  // 1 si la consigne a été écrite dans un fichier
  int64_t stats[11] = {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0};
  // Consigne déjà lue (message système) : ses jetons et l'état du modèle
  // juste après eux. Les analyses de fond envoient la même consigne pour
  // chaque tâche ; la relire coûtait 64 % du calcul (Pixel 8, 11/12/2026).
  // Une copie de l'état fonctionne aussi pour les modèles hybrides
  // (Qwen3.5), dont la mémoire récurrente ne se coupe pas en cours de
  // séquence.
  std::vector<llama_token> prefixe;
  std::vector<uint8_t> etat_prefixe;
};

namespace {
const char* const kChargementAnnule = "Chargement annulé.";
const char* const kGenerationAnnulee = "Génération annulée.";

bool annulation(const volatile int32_t* annuler) {
  return annuler != nullptr && *annuler != 0;
}
// Demandé par llama.cpp entre deux opérations d'un même lot : un lot de 512
// jetons dure jusqu'à 45 s sur un téléphone (Pixel 8, 27/12/2026).
bool arreter_calcul(void* annuler) {
  return annulation(static_cast<const volatile int32_t*>(annuler));
}
bool poursuivre_chargement(float, void* annuler) {
  return !annulation(static_cast<const volatile int32_t*>(annuler));
}
// Pose l'arrêt pour la durée d'un calcul.
struct arret_du_calcul {
  llama_context* contexte;
  arret_du_calcul(llama_context* c, volatile int32_t* annuler) : contexte(c) {
    if (annuler != nullptr) {
      llama_set_abort_callback(c, arreter_calcul,
                               const_cast<int32_t*>(annuler));
    }
  }
  ~arret_du_calcul() { llama_set_abort_callback(contexte, nullptr, nullptr); }
};

// En dessous, recopier l'état ne fait pas gagner de temps.
constexpr size_t kPrefixeMin = 256;

bool commence_par(const std::vector<llama_token>& jetons,
                  const std::vector<llama_token>& debut) {
  return !debut.empty() && debut.size() < jetons.size() &&
         std::equal(debut.begin(), debut.end(), jetons.begin());
}
// Empreinte FNV-1a 64 bits : nom du fichier de la consigne gardée.
uint64_t empreinte(const std::string& sel,
                   const std::vector<llama_token>& jetons) {
  uint64_t h = 1469598103934665603ULL;
  auto ajouter = [&](const void* p, size_t n) {
    const auto* o = static_cast<const unsigned char*>(p);
    for (size_t i = 0; i < n; ++i) {
      h ^= o[i];
      h *= 1099511628211ULL;
    }
  };
  ajouter(sel.data(), sel.size());
  ajouter(jetons.data(), jetons.size() * sizeof(llama_token));
  return h;
}

std::string chemin_consigne(const le_moteur* m,
                            const std::vector<llama_token>& jetons) {
  char nom[48];
  std::snprintf(nom, sizeof(nom), "consigne-%016llx.etat",
                static_cast<unsigned long long>(empreinte(m->identite, jetons)));
  return (std::filesystem::u8path(m->dossier_consigne) / nom).u8string();
}

// Garde seulement [garde] parmi les fichiers de consigne du dossier (la
// consigne change chaque jour avec le calendrier).
void nettoyer_consignes(const std::string& dossier, const std::string& garde) {
  std::error_code ec;
  for (const auto& e :
       std::filesystem::directory_iterator(std::filesystem::u8path(dossier), ec)) {
    const std::string nom = e.path().filename().u8string();
    if (nom.rfind("consigne-", 0) == 0 && e.path().u8string() != garde) {
      std::filesystem::remove(e.path(), ec);
    }
  }
}
}  // namespace

extern "C" {

const char* le_version(void) { return LE_LLAMA_CPP_VERSION; }

le_moteur* le_charger(const char* chemin_modele, int32_t taille_contexte,
                      int32_t fils, volatile int32_t* annuler, char* erreur,
                      int32_t taille_erreur) {
  if (!processeur_compatible()) {
    ecrire_erreur(erreur, taille_erreur,
                  "Ce processeur n'a pas les instructions de calcul "
                  "nécessaires à l'IA intégrée (ARMv8.2 : dotprod, fp16).");
    return nullptr;
  }
  initialiser();
  journal_vider();
  if (chemin_modele == nullptr || *chemin_modele == '\0') {
    ecrire_erreur(erreur, taille_erreur, "Aucun modèle indiqué.");
    return nullptr;
  }

  llama_model_params pm = llama_model_default_params();
#if defined(__APPLE__) && !TARGET_OS_SIMULATOR
  pm.n_gpu_layers = 999;  // tout sur la puce graphique (Metal)
#else
  pm.n_gpu_layers = 0;  // processeur seul
#endif
  if (annuler != nullptr) {
    pm.progress_callback = poursuivre_chargement;
    pm.progress_callback_user_data = const_cast<int32_t*>(annuler);
  }
  llama_model* modele = llama_model_load_from_file(chemin_modele, pm);
  if (annulation(annuler)) {
    if (modele != nullptr) llama_model_free(modele);
    ecrire_erreur(erreur, taille_erreur, kChargementAnnule);
    return nullptr;
  }
  if (modele == nullptr) {
    ecrire_erreur(erreur, taille_erreur,
                  "Impossible de charger le modèle (fichier absent, incomplet "
                  "ou d'un format non pris en charge).");
    return nullptr;
  }

  llama_context_params pc = llama_context_default_params();
  pc.n_ctx = taille_contexte > 0 ? static_cast<uint32_t>(taille_contexte) : 4096;
  pc.n_batch = 512;
  pc.n_ubatch = 512;
  pc.n_seq_max = 1;
  if (fils > 0) {
    pc.n_threads = fils;
    pc.n_threads_batch = fils;
  }
  pc.no_perf = true;
  llama_context* contexte = llama_init_from_model(modele, pc);
  if (contexte == nullptr) {
    llama_model_free(modele);
    ecrire_erreur(erreur, taille_erreur,
                  "Mémoire insuffisante pour préparer le modèle.");
    return nullptr;
  }

  auto* m = new le_moteur();
  m->modele = modele;
  m->contexte = contexte;
  {
    ggml_threadpool_params parametres = ggml_threadpool_params_default(
        fils > 0 ? fils : static_cast<int>(pc.n_threads));
    parametres.prio = GGML_SCHED_PRIO_LOW;
    m->n_fils = parametres.n_threads;
    m->n_actifs = parametres.n_threads;
    m->fils = ggml_threadpool_new(&parametres);
    if (m->fils != nullptr) llama_attach_threadpool(contexte, m->fils, m->fils);
  }
  m->vocab = llama_model_get_vocab(modele);
  m->taille_lot = static_cast<int32_t>(llama_n_batch(contexte));
  m->lot = llama_batch_ext_init(contexte);
  const char* gabarit = llama_model_chat_template(modele, nullptr);
  m->gabarit = gabarit != nullptr ? gabarit : "chatml";
  {
    std::error_code ec;
    const std::filesystem::path modele_p = std::filesystem::u8path(chemin_modele);
    const std::filesystem::path dossier = modele_p.parent_path() / "consigne";
    std::filesystem::create_directories(dossier, ec);
    if (!ec) m->dossier_consigne = dossier.u8string();
    char desc[128] = {0};
    llama_model_desc(modele, desc, sizeof(desc));
    m->identite = std::string(LE_LLAMA_CPP_VERSION) + "|" + desc + "|" +
                  std::to_string(llama_model_n_params(modele)) + "|" +
                  modele_p.filename().u8string() + "|" +
                  std::to_string(llama_n_ctx(contexte));
  }
  return m;
}

char* le_generer(le_moteur* m, const char* systeme, const char* utilisateur,
                 const char* grammaire, int32_t max_jetons, float temperature,
                 volatile int32_t* annuler, char* erreur,
                 int32_t taille_erreur) {
  if (m == nullptr) {
    ecrire_erreur(erreur, taille_erreur, "Modèle non chargé.");
    return nullptr;
  }
  std::lock_guard<std::mutex> verrou(m->occupe);
  const arret_du_calcul arret(m->contexte, annuler);
  journal_vider();

  // 1. Mise en forme de l'échange avec le modèle de conversation du modèle.
  const llama_chat_message messages[2] = {
      {"system", systeme != nullptr ? systeme : ""},
      {"user", utilisateur != nullptr ? utilisateur : ""},
  };
  std::vector<char> tampon(
      2 * (std::strlen(messages[0].content) + std::strlen(messages[1].content)) +
      512);
  std::string invite;
  std::string debut_systeme;  // texte de l'invite jusqu'à la fin du système
  if (m->gabarit.find("<|turn>") != std::string::npos) {
    debut_systeme = std::string("<|turn>system\n") + messages[0].content +
                    "<turn|>\n";
    // Gemma 4 : format absent de la liste intégrée de llama.cpp. Réponse
    // directe, sans phase de réflexion (canal « thought » vide).
    invite = std::string("<|turn>system\n") + messages[0].content +
             "<turn|>\n<|turn>user\n" + messages[1].content +
             "<turn|>\n<|turn>model\n<|channel>thought\n<channel|>";
  } else {
    int32_t n = llama_chat_apply_template(m->gabarit.c_str(), messages, 2,
                                          true, tampon.data(),
                                          static_cast<int32_t>(tampon.size()));
    if (n > static_cast<int32_t>(tampon.size())) {
      tampon.resize(n);
      n = llama_chat_apply_template(m->gabarit.c_str(), messages, 2, true,
                                    tampon.data(),
                                    static_cast<int32_t>(tampon.size()));
    }
    if (n < 0) {
      ecrire_erreur(erreur, taille_erreur,
                    "Modèle de conversation du fichier non reconnu.");
      return nullptr;
    }
    invite.assign(tampon.data(), n);
    std::vector<char> tampon_sys(2 * std::strlen(messages[0].content) + 512);
    int32_t ns = llama_chat_apply_template(
        m->gabarit.c_str(), messages, 1, false, tampon_sys.data(),
        static_cast<int32_t>(tampon_sys.size()));
    if (ns > static_cast<int32_t>(tampon_sys.size())) {
      tampon_sys.resize(ns);
      ns = llama_chat_apply_template(m->gabarit.c_str(), messages, 1, false,
                                     tampon_sys.data(),
                                     static_cast<int32_t>(tampon_sys.size()));
    }
    if (ns > 0) debut_systeme.assign(tampon_sys.data(), ns);
    // Qwen3 / Qwen3.5 : réponse directe, sans phase de réflexion (bloc
    // <think> vide, comme enable_thinking=false).
    if (m->gabarit.find("<|im_start|>") != std::string::npos &&
        m->gabarit.find("<think>") != std::string::npos) {
      invite += "<think>\n\n</think>\n\n";
    }
  }

  // 2. Découpage en jetons.
  const int32_t n_invite = -llama_tokenize(m->vocab, invite.c_str(),
                                           static_cast<int32_t>(invite.size()),
                                           nullptr, 0, true, true);
  if (n_invite <= 0) {
    ecrire_erreur(erreur, taille_erreur, "Texte impossible à découper.");
    return nullptr;
  }
  std::vector<llama_token> jetons(n_invite);
  if (llama_tokenize(m->vocab, invite.c_str(),
                     static_cast<int32_t>(invite.size()), jetons.data(),
                     n_invite, true, true) < 0) {
    ecrire_erreur(erreur, taille_erreur, "Texte impossible à découper.");
    return nullptr;
  }
  // Jetons du message système seul, s'ils forment bien le début de
  // l'invite (sinon, pas de reprise).
  std::vector<llama_token> systeme_jetons;
  if (!debut_systeme.empty() &&
      invite.compare(0, debut_systeme.size(), debut_systeme) == 0) {
    const int32_t ns = -llama_tokenize(
        m->vocab, debut_systeme.c_str(),
        static_cast<int32_t>(debut_systeme.size()), nullptr, 0, true, true);
    if (ns > 0) {
      systeme_jetons.resize(ns);
      if (llama_tokenize(m->vocab, debut_systeme.c_str(),
                         static_cast<int32_t>(debut_systeme.size()),
                         systeme_jetons.data(), ns, true, true) < 0 ||
          systeme_jetons.size() < kPrefixeMin ||
          !commence_par(jetons, systeme_jetons)) {
        systeme_jetons.clear();
      }
    }
  }
  const int32_t n_ctx = static_cast<int32_t>(llama_n_ctx(m->contexte));
  if (max_jetons <= 0) max_jetons = 512;
  if (n_invite + max_jetons > n_ctx) {
    ecrire_erreur(erreur, taille_erreur,
                  "Texte trop long pour le modèle (" +
                      std::to_string(n_invite) + " jetons, maximum " +
                      std::to_string(n_ctx - max_jetons) + ").");
    return nullptr;
  }

  // 3. Échantillonneur : tirage libre, puis grammaire éventuelle à part.
  // Appliquer la grammaire à tout le vocabulaire (~248 000 jetons pour
  // Qwen3.5) coûtait 74 à 121 ms par jeton, 35 à 50 % de l'écriture (Pixel 8,
  // 12/12/2026). On tire d'abord sans elle, puis on vérifie le seul jeton
  // tiré ; s'il ne convient pas, on retire avec la grammaire sur tout le
  // vocabulaire (méthode de llama.cpp, common/sampling.cpp).
  llama_sampler* grammaire_s = nullptr;
  if (grammaire != nullptr && *grammaire != '\0') {
    grammaire_s = llama_sampler_init_grammar(m->vocab, grammaire, "root");
    if (grammaire_s == nullptr) {
      ecrire_erreur(erreur, taille_erreur, "Grammaire de sortie invalide.");
      return nullptr;
    }
  }
  llama_sampler* ech =
      llama_sampler_chain_init(llama_sampler_chain_default_params());
  if (temperature <= 0.0f) {
    llama_sampler_chain_add(ech, llama_sampler_init_greedy());
  } else {
    llama_sampler_chain_add(ech, llama_sampler_init_top_k(40));
    llama_sampler_chain_add(ech, llama_sampler_init_top_p(0.95f, 1));
    llama_sampler_chain_add(ech, llama_sampler_init_min_p(0.05f, 1));
    llama_sampler_chain_add(ech, llama_sampler_init_temp(temperature));
    llama_sampler_chain_add(ech, llama_sampler_init_dist(LLAMA_DEFAULT_SEED));
  }
  const int32_t n_vocab = llama_vocab_n_tokens(m->vocab);
  std::vector<llama_token_data> candidats(static_cast<size_t>(n_vocab));
  int64_t retirages = 0;
  auto tirer = [&]() -> llama_token {
    const float* logits = llama_get_logits_ith(m->contexte, -1);
    auto remplir = [&]() {
      for (int32_t t = 0; t < n_vocab; ++t) {
        candidats[t] = llama_token_data{t, logits[t], 0.0f};
      }
      return llama_token_data_array{candidats.data(), candidats.size(), -1,
                                    false};
    };
    llama_token_data_array tous = remplir();
    llama_sampler_apply(ech, &tous);
    llama_token choisi = tous.data[tous.selected].id;
    if (grammaire_s != nullptr) {
      llama_token_data seul{choisi, 1.0f, 0.0f};
      llama_token_data_array un{&seul, 1, -1, false};
      llama_sampler_apply(grammaire_s, &un);
      if (!std::isfinite(seul.logit)) {
        ++retirages;
        tous = remplir();
        llama_sampler_apply(grammaire_s, &tous);
        llama_sampler_apply(ech, &tous);
        choisi = tous.data[tous.selected].id;
      }
      llama_sampler_accept(grammaire_s, choisi);
    }
    llama_sampler_accept(ech, choisi);
    return choisi;
  };

  // 4. Lecture de l'invite par lots, puis génération jeton par jeton.
  llama_memory_t memoire = llama_get_memory(m->contexte);
  llama_memory_clear(memoire, true);
  llama_pos pos = 0;
  int32_t repris = 0;
  if (!systeme_jetons.empty() && systeme_jetons == m->prefixe &&
      !m->etat_prefixe.empty()) {
    if (llama_state_seq_set_data(m->contexte, m->etat_prefixe.data(),
                                 m->etat_prefixe.size(), 0) > 0) {
      repris = static_cast<int32_t>(m->prefixe.size());
      pos = repris;
    } else {
      llama_memory_clear(memoire, true);
    }
  }
  // Pas en mémoire (modèle rechargé) : peut-être dans un fichier.
  int64_t origine = repris > 0 ? 1 : 0;
  int64_t ecrite = 0;
  // Temps de lecture du fichier, compté avec la lecture de l'invite.
  std::chrono::steady_clock::duration duree_fichier{0};
  std::string fichier;
  if (!systeme_jetons.empty() && !m->dossier_consigne.empty()) {
    fichier = chemin_consigne(m, systeme_jetons);
  }
  if (repris == 0 && !fichier.empty()) {
    std::error_code ec;
    if (std::filesystem::exists(std::filesystem::u8path(fichier), ec)) {
      const auto debut_fichier = std::chrono::steady_clock::now();
      std::vector<llama_token> lus(systeme_jetons.size() + 1);
      size_t n_lus = 0;
      if (llama_state_seq_load_file(m->contexte, fichier.c_str(), 0,
                                    lus.data(), lus.size(), &n_lus) > 0 &&
          n_lus == systeme_jetons.size() &&
          std::equal(systeme_jetons.begin(), systeme_jetons.end(),
                     lus.begin())) {
        repris = static_cast<int32_t>(n_lus);
        pos = repris;
        origine = 2;
        // Gardée aussi en mémoire pour les tâches suivantes.
        try {
          const size_t taille = llama_state_seq_get_size(m->contexte, 0);
          m->etat_prefixe.resize(taille);
          if (llama_state_seq_get_data(m->contexte, m->etat_prefixe.data(),
                                       taille, 0) == taille) {
            m->prefixe = systeme_jetons;
          } else {
            m->etat_prefixe.clear();
          }
        } catch (const std::bad_alloc&) {
          m->etat_prefixe.clear();
          m->etat_prefixe.shrink_to_fit();
        }
      } else {
        llama_memory_clear(memoire, true);
        std::filesystem::remove(std::filesystem::u8path(fichier), ec);
      }
      duree_fichier = std::chrono::steady_clock::now() - debut_fichier;
    }
  }
  // Consigne nouvelle : elle sera lue en premier, puis gardée.
  int32_t a_garder = 0;
  if (repris == 0 && !systeme_jetons.empty()) {
    a_garder = static_cast<int32_t>(systeme_jetons.size());
    m->prefixe.clear();
    m->etat_prefixe.clear();
  }
  auto traiter = [&](const llama_token* t, int32_t nb) -> int32_t {
    llama_batch_ext_clear(m->lot);
    int32_t dernier = -1;
    for (int32_t i = 0; i < nb; ++i) {
      dernier = llama_batch_ext_add_token(m->lot, 0, t[i]);
      if (dernier < 0) return -100;
      const llama_pos p = pos + i;
      llama_batch_ext_set_pos(m->lot, dernier, &p);
    }
    llama_batch_ext_set_output_logits(m->lot, dernier, true);
    const int32_t r = llama_process(m->contexte, LLAMA_PROCESS_TYPE_DECODE, m->lot);
    if (r == 0) {
      pos += nb;
      // Calcul fait : le moteur utilise la réserve actuelle.
      for (ggml_threadpool* f : m->anciens_fils) ggml_threadpool_free(f);
      m->anciens_fils.clear();
    }
    return r;
  };

  // Fils posés sur les bons cœurs ; la réserve est refaite quand les cœurs
  // permis changent (appli affichée, service de fond, arrière-plan).
  const options_essai opt = lire_options_essai();
  int32_t n_fils = m->n_actifs;
  {
    bool masque[GGML_MAX_N_THREADS];
    const int32_t maximum =
        opt.fils > 0 ? std::min(opt.fils, m->n_fils) : m->n_fils;
    int32_t n = coeurs_de_calcul(maximum, masque);
    if (!opt.epingle) std::memset(masque, 0, sizeof(masque));
#if defined(__ANDROID__)
    // Le fil appelant calcule aussi (fil 0) : même restriction. Dart peut
    // faire tourner l'isolat sur un autre fil d'un appel à l'autre.
    if (n > 0) {
      cpu_set_t ens;
      CPU_ZERO(&ens);
      bool vide = true;
      for (int i = 0; i < GGML_MAX_N_THREADS && i < CPU_SETSIZE; ++i) {
        if (masque[i]) {
          CPU_SET(i, &ens);
          vide = false;
        }
      }
      if (vide) {
        for (int i = 0; i < 64 && i < CPU_SETSIZE; ++i) CPU_SET(i, &ens);
      }
      sched_setaffinity(0, sizeof(ens), &ens);
    }
#endif
    if (n > 0 && (n != m->n_actifs || opt.prio != m->prio ||
                  opt.poll != m->poll ||
                  std::memcmp(masque, m->masque, sizeof(masque)) != 0)) {
      ggml_threadpool_params p = ggml_threadpool_params_default(n);
      std::memcpy(p.cpumask, masque, sizeof(masque));
      p.strict_cpu = false;  // chaque fil sur l'un de ces cœurs
      p.prio = static_cast<ggml_sched_priority>(opt.prio);
      if (opt.poll >= 0) p.poll = static_cast<uint32_t>(opt.poll);
      ggml_threadpool* nouvelle = ggml_threadpool_new(&p);
      if (nouvelle != nullptr) {
        if (m->fils != nullptr) {
          m->anciens_fils.push_back(m->fils);
        }
        m->fils = nouvelle;
        llama_attach_threadpool(m->contexte, nouvelle, nouvelle);
        m->n_actifs = n;
        m->prio = opt.prio;
        m->poll = opt.poll;
        std::memcpy(m->masque, masque, sizeof(masque));
      }
    }
    n_fils = m->n_actifs;
  }
  llama_set_n_threads(m->contexte, n_fils, n_fils);

  using horloge = std::chrono::steady_clock;
  const auto t0 = horloge::now();
  std::string reponse;
  int32_t produits = 0;
  bool ok = true;
  std::string motif;
  for (int32_t debut = repris; debut < n_invite;) {
    if (annulation(annuler)) {
      ok = false;
      motif = kGenerationAnnulee;
      break;
    }
    int32_t nb = std::min(m->taille_lot, n_invite - debut);
    // Le dernier lot de la consigne s'arrête pile à sa fin, pour en
    // copier l'état.
    if (a_garder > debut) nb = std::min(nb, a_garder - debut);
    const int32_t r = traiter(jetons.data() + debut, nb);
    if (r != 0) {
      ok = false;
      motif = annulation(annuler)
                  ? kGenerationAnnulee
                  : "Échec du calcul (code " + std::to_string(r) + ").";
      break;
    }
    debut += nb;
    if (debut == a_garder) {
      const size_t taille = llama_state_seq_get_size(m->contexte, 0);
      if (taille > 0) {
        try {
          m->etat_prefixe.resize(taille);
          if (llama_state_seq_get_data(m->contexte, m->etat_prefixe.data(),
                                       taille, 0) == taille) {
            m->prefixe = systeme_jetons;
          } else {
            m->etat_prefixe.clear();
          }
        } catch (const std::bad_alloc&) {
          m->etat_prefixe.clear();
          m->etat_prefixe.shrink_to_fit();
        }
      }
      // Et dans un fichier, pour le prochain chargement du modèle.
      if (!fichier.empty() &&
          llama_state_seq_save_file(m->contexte, fichier.c_str(), 0,
                                    systeme_jetons.data(),
                                    systeme_jetons.size()) > 0) {
        ecrite = 1;
        nettoyer_consignes(m->dossier_consigne, fichier);
      }
    }
  }

  const auto t1 = horloge::now();
  horloge::duration duree_tirage{0}, duree_calcul{0};
  for (int32_t i = 0; ok && i < max_jetons; ++i) {
    if (annulation(annuler)) {
      ok = false;
      motif = kGenerationAnnulee;
      break;
    }
    const auto ta = horloge::now();
    llama_token suivant = tirer();
    const auto tb = horloge::now();
    duree_tirage += tb - ta;
    if (llama_vocab_is_eog(m->vocab, suivant)) break;
    char morceau[256];
    const int32_t lg = llama_token_to_piece(m->vocab, suivant, morceau,
                                            sizeof(morceau), 0, false);
    if (lg > 0) reponse.append(morceau, lg);
    ++produits;
    const int32_t r = traiter(&suivant, 1);
    duree_calcul += horloge::now() - tb;
    if (r != 0) {
      ok = false;
      motif = annulation(annuler)
                  ? kGenerationAnnulee
                  : "Échec du calcul (code " + std::to_string(r) + ").";
    }
  }
  llama_sampler_free(ech);
  if (grammaire_s != nullptr) llama_sampler_free(grammaire_s);
  const auto t2 = horloge::now();

  if (!ok) {
    ecrire_erreur(erreur, taille_erreur, motif);
    return nullptr;
  }
  auto ms = [](horloge::duration d) {
    return static_cast<int64_t>(
        std::chrono::duration_cast<std::chrono::milliseconds>(d).count());
  };
  m->stats[0] = n_invite;
  m->stats[1] = produits;
  m->stats[2] = ms(t1 - t0 + duree_fichier);
  m->stats[3] = ms(t2 - t1);
  m->stats[4] = repris;
  m->stats[5] = n_fils;
  m->stats[6] = ms(duree_calcul);
  m->stats[7] = ms(duree_tirage);
  m->stats[8] = retirages;
  m->stats[9] = origine;
  m->stats[10] = ecrite;
  char* sortie = static_cast<char*>(std::malloc(reponse.size() + 1));
  if (sortie == nullptr) {
    ecrire_erreur(erreur, taille_erreur, "Mémoire insuffisante.");
    return nullptr;
  }
  std::memcpy(sortie, reponse.data(), reponse.size());
  sortie[reponse.size()] = '\0';
  return sortie;
}

void le_liberer_texte(char* texte) { std::free(texte); }

void le_statistiques(le_moteur* m, int64_t* sortie) {
  if (m == nullptr || sortie == nullptr) return;
  for (int i = 0; i < 11; ++i) sortie[i] = m->stats[i];
}

void le_decharger(le_moteur* m) {
  if (m == nullptr) return;
  {
    std::lock_guard<std::mutex> verrou(m->occupe);
    if (m->lot != nullptr) llama_batch_ext_free(m->lot);
    if (m->contexte != nullptr) {
      if (m->fils != nullptr) llama_detach_threadpool(m->contexte);
      llama_free(m->contexte);
    }
    if (m->fils != nullptr) ggml_threadpool_free(m->fils);
    for (ggml_threadpool* f : m->anciens_fils) ggml_threadpool_free(f);
    if (m->modele != nullptr) llama_model_free(m->modele);
  }
  delete m;
}

}  // extern "C"
