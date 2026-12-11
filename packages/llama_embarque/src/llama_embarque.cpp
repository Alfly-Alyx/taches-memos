#include "llama_embarque.h"

#include <algorithm>
#include <chrono>
#include <clocale>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <vector>

#include "ggml-cpu.h"
#include "llama.h"

#if defined(__ANDROID__) && defined(__aarch64__)
#include <asm/hwcap.h>
#include <sys/auxv.h>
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

std::once_flag g_init;

void initialiser() {
  std::call_once(g_init, [] {
    std::setlocale(LC_NUMERIC, "C");
    llama_log_set(journal, nullptr);
    llama_backend_init();
  });
}

}  // namespace

struct le_moteur {
  llama_model* modele = nullptr;
  llama_context* contexte = nullptr;
  const llama_vocab* vocab = nullptr;
  llama_batch_ext* lot = nullptr;
  // Fils de calcul en priorité basse : l'ordinateur reste fluide pendant
  // que l'IA travaille (demande d'Alyx, 06/12/2026).
  ggml_threadpool* fils = nullptr;
  std::string gabarit;
  int32_t taille_lot = 512;
  std::mutex occupe;
  int64_t stats[4] = {0, 0, 0, 0};
};

extern "C" {

const char* le_version(void) { return LE_LLAMA_CPP_VERSION; }

le_moteur* le_charger(const char* chemin_modele, int32_t taille_contexte,
                      int32_t fils, char* erreur, int32_t taille_erreur) {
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
  pm.n_gpu_layers = 0;  // processeur seul
  llama_model* modele = llama_model_load_from_file(chemin_modele, pm);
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
    m->fils = ggml_threadpool_new(&parametres);
    if (m->fils != nullptr) llama_attach_threadpool(contexte, m->fils, m->fils);
  }
  m->vocab = llama_model_get_vocab(modele);
  m->taille_lot = static_cast<int32_t>(llama_n_batch(contexte));
  m->lot = llama_batch_ext_init(contexte);
  const char* gabarit = llama_model_chat_template(modele, nullptr);
  m->gabarit = gabarit != nullptr ? gabarit : "chatml";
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
  if (m->gabarit.find("<|turn>") != std::string::npos) {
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
  const int32_t n_ctx = static_cast<int32_t>(llama_n_ctx(m->contexte));
  if (max_jetons <= 0) max_jetons = 512;
  if (n_invite + max_jetons > n_ctx) {
    ecrire_erreur(erreur, taille_erreur,
                  "Texte trop long pour le modèle (" +
                      std::to_string(n_invite) + " jetons, maximum " +
                      std::to_string(n_ctx - max_jetons) + ").");
    return nullptr;
  }

  // 3. Échantillonneur : grammaire éventuelle, puis tirage.
  llama_sampler* ech =
      llama_sampler_chain_init(llama_sampler_chain_default_params());
  if (grammaire != nullptr && *grammaire != '\0') {
    llama_sampler* g = llama_sampler_init_grammar(m->vocab, grammaire, "root");
    if (g == nullptr) {
      llama_sampler_free(ech);
      ecrire_erreur(erreur, taille_erreur, "Grammaire de sortie invalide.");
      return nullptr;
    }
    llama_sampler_chain_add(ech, g);
  }
  if (temperature <= 0.0f) {
    llama_sampler_chain_add(ech, llama_sampler_init_greedy());
  } else {
    llama_sampler_chain_add(ech, llama_sampler_init_top_k(40));
    llama_sampler_chain_add(ech, llama_sampler_init_top_p(0.95f, 1));
    llama_sampler_chain_add(ech, llama_sampler_init_min_p(0.05f, 1));
    llama_sampler_chain_add(ech, llama_sampler_init_temp(temperature));
    llama_sampler_chain_add(ech, llama_sampler_init_dist(LLAMA_DEFAULT_SEED));
  }

  // 4. Lecture de l'invite par lots, puis génération jeton par jeton.
  llama_memory_clear(llama_get_memory(m->contexte), true);
  llama_pos pos = 0;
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
    if (r == 0) pos += nb;
    return r;
  };

  using horloge = std::chrono::steady_clock;
  const auto t0 = horloge::now();
  std::string reponse;
  int32_t produits = 0;
  bool ok = true;
  std::string motif;
  for (int32_t debut = 0; debut < n_invite; debut += m->taille_lot) {
    if (annuler != nullptr && *annuler != 0) {
      ok = false;
      motif = "Génération annulée.";
      break;
    }
    const int32_t nb = std::min(m->taille_lot, n_invite - debut);
    const int32_t r = traiter(jetons.data() + debut, nb);
    if (r != 0) {
      ok = false;
      motif = "Échec du calcul (code " + std::to_string(r) + ").";
      break;
    }
  }

  const auto t1 = horloge::now();
  for (int32_t i = 0; ok && i < max_jetons; ++i) {
    if (annuler != nullptr && *annuler != 0) {
      ok = false;
      motif = "Génération annulée.";
      break;
    }
    llama_token suivant = llama_sampler_sample(ech, m->contexte, -1);
    if (llama_vocab_is_eog(m->vocab, suivant)) break;
    char morceau[256];
    const int32_t lg = llama_token_to_piece(m->vocab, suivant, morceau,
                                            sizeof(morceau), 0, false);
    if (lg > 0) reponse.append(morceau, lg);
    ++produits;
    const int32_t r = traiter(&suivant, 1);
    if (r != 0) {
      ok = false;
      motif = "Échec du calcul (code " + std::to_string(r) + ").";
    }
  }
  llama_sampler_free(ech);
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
  m->stats[2] = ms(t1 - t0);
  m->stats[3] = ms(t2 - t1);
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
  for (int i = 0; i < 4; ++i) sortie[i] = m->stats[i];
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
    if (m->modele != nullptr) llama_model_free(m->modele);
  }
  delete m;
}

}  // extern "C"
