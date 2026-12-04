# llama_embarque

Moteur d'IA de *Tâches et mémos* : [llama.cpp](https://github.com/ggml-org/llama.cpp)
(licence MIT) compilé dans l'application et appelé par FFI. Aucun programme
externe n'est installé ni lancé.

- `src/llama_embarque.cpp` : fine couche C (charger un modèle `.gguf`,
  générer une réponse contrainte par une grammaire GBNF, mesures, libérer).
- `src/CMakeLists.txt` : récupère llama.cpp à une version fixe (`b12889`)
  pendant la compilation et le lie en statique. Processeur seul ; sur PC,
  AVX2 + FMA (pas d'optimisation propre à la machine qui compile).
- Sans réseau à la compilation : `LLAMA_CPP_SOURCE_DIR=/chemin/llama.cpp`.
