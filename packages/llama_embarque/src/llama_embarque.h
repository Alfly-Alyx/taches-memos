// Moteur d'IA embarqué dans l'appli : une fine couche C au-dessus de
// llama.cpp, appelée depuis Dart par FFI. Aucun programme externe, aucun
// réseau : le modèle (fichier .gguf) est lu sur le disque de l'appareil.
#ifndef LLAMA_EMBARQUE_H
#define LLAMA_EMBARQUE_H

#include <stdint.h>

#if defined(_WIN32)
#define LE_API __declspec(dllexport)
#else
#define LE_API __attribute__((visibility("default"))) __attribute__((used))
#endif

#ifdef __cplusplus
extern "C" {
#endif

typedef struct le_moteur le_moteur;

// Version de llama.cpp intégrée (par exemple « b12889 »).
LE_API const char* le_version(void);

// Charge un modèle. Renvoie NULL en cas d'échec, avec le motif dans
// [erreur] (texte UTF-8 terminé par zéro, tronqué à [taille_erreur]).
// [annuler] : si non NULL et qu'il passe à une valeur non nulle, le
// chargement est abandonné.
LE_API le_moteur* le_charger(const char* chemin_modele, int32_t taille_contexte,
                             int32_t fils, volatile int32_t* annuler,
                             char* erreur, int32_t taille_erreur);

// Génère la réponse de l'assistant à un échange système + utilisateur, mis
// en forme avec le modèle de conversation du fichier .gguf. [grammaire] :
// grammaire GBNF qui contraint la sortie (NULL ou vide : texte libre).
// [annuler] : si non NULL et qu'il passe à une valeur non nulle, la
// génération s'arrête, même au milieu d'un lot. Renvoie un texte à libérer avec
// le_liberer_texte, ou NULL en cas d'échec (motif dans [erreur]).
LE_API char* le_generer(le_moteur* moteur, const char* systeme,
                        const char* utilisateur, const char* grammaire,
                        int32_t max_jetons, float temperature,
                        volatile int32_t* annuler, char* erreur,
                        int32_t taille_erreur);

LE_API void le_liberer_texte(char* texte);

// Mesures de la dernière génération réussie, dans [sortie] :
// jetons lus (invite), jetons produits, durée de lecture de l'invite et
// durée de production, en millisecondes, puis jetons de la consigne repris
// de l'appel précédent (non relus), fils de calcul utilisés, puis, pendant
// l'écriture, ms de calcul du modèle et ms de tirage des jetons (grammaire
// comprise), puis nombre de jetons retirés avec la grammaire, provenance
// de la consigne reprise (0 aucune, 1 mémoire, 2 fichier) et 1 si la
// consigne vient d'être enregistrée dans un fichier. Écrit 11 valeurs.
LE_API void le_statistiques(le_moteur* moteur, int64_t* sortie);

// Libère le modèle et toute la mémoire associée.
LE_API void le_decharger(le_moteur* moteur);

#ifdef __cplusplus
}
#endif

#endif
