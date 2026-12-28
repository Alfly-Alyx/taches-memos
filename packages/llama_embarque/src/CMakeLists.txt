# Moteur d'IA embarqué : llama.cpp compilé dans une bibliothèque de l'appli
# (llama_embarque.dll sous Windows, libllama_embarque.so sous Android et
# Linux). Aucun programme externe n'est installé ni lancé.
#
# Les sources de llama.cpp sont récupérées à la compilation, à une version
# fixe. Pour compiler sans réseau, indiquer un dossier de sources déjà
# présent : variable d'environnement ou option CMake LLAMA_CPP_SOURCE_DIR.
cmake_minimum_required(VERSION 3.14)
project(llama_embarque_library VERSION 1.0.0 LANGUAGES C CXX)

set(LE_LLAMA_CPP_TAG "b12889")
set(LE_LLAMA_CPP_COMMIT "5b1ba66b59ef0e53d614ef525e6c1541855d3ca2")

# llama.cpp : bibliothèque seule, liée en statique dans llama_embarque.
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
foreach(opt LLAMA_BUILD_COMMON LLAMA_BUILD_TESTS LLAMA_BUILD_TOOLS
        LLAMA_BUILD_EXAMPLES LLAMA_BUILD_SERVER LLAMA_BUILD_APP
        LLAMA_OPENSSL LLAMA_CURL GGML_OPENMP GGML_BACKEND_DL GGML_NATIVE
        GGML_VULKAN GGML_CUDA GGML_METAL GGML_OPENCL)
  set(${opt} OFF CACHE BOOL "" FORCE)
endforeach()

# macOS et iOS : puce graphique (Metal), beaucoup plus rapide que le
# processeur, avec ses programmes de calcul rangés dans la bibliothèque.
if(APPLE)
  set(GGML_METAL ON CACHE BOOL "" FORCE)
  set(GGML_METAL_EMBED_LIBRARY ON CACHE BOOL "" FORCE)
  set(GGML_BLAS OFF CACHE BOOL "" FORCE)
  # Puces A17 et M1 au moins : l'appli vérifie l'appareil avant de charger.
  set(GGML_CPU_ARM_ARCH "armv8.2-a+dotprod+fp16" CACHE STRING "" FORCE)
endif()

# Processeur seul ailleurs. Pas d'optimisation « native » : la bibliothèque doit
# tourner sur tous les PC, pas seulement sur celui qui compile. Sur x86-64,
# AVX2 + FMA + F16C, présents depuis 2013 (Haswell), dont le Dell
# Latitude E5490 (Intel Core de 8e génération).
if(CMAKE_SYSTEM_PROCESSOR MATCHES "^(x86_64|AMD64|amd64)$" AND NOT ANDROID
   AND NOT APPLE)
  foreach(opt GGML_SSE42 GGML_AVX GGML_AVX2 GGML_FMA GGML_F16C GGML_BMI2)
    set(${opt} ON CACHE BOOL "" FORCE)
  endforeach()
  foreach(opt GGML_AVX512 GGML_AVX512_VBMI GGML_AVX512_VNNI GGML_AVX512_BF16
          GGML_AVX_VNNI GGML_AMX_TILE GGML_AMX_INT8 GGML_AMX_BF16)
    set(${opt} OFF CACHE BOOL "" FORCE)
  endforeach()
endif()

# Téléphones Android (arm64) : produit scalaire 8 bits (dotprod) et calcul
# en demi-précision (fp16), présents depuis 2018 (Cortex-A55/A75 et plus
# récents). Sans option, le NDK compile pour l'ARMv8.0 de 2013 et
# llama.cpp prend ses chemins génériques, sans les noyaux NEON optimisés
# ni le réarrangement des poids Q4_K : Pixel 8, 11/12/2026, environ
# 4 minutes par tâche et téléphone chaud. llama_embarque.cpp, lui, reste
# en ARMv8.0 et vérifie le processeur avant de charger le modèle.
if(ANDROID AND (ANDROID_ABI STREQUAL "arm64-v8a" OR
                CMAKE_ANDROID_ARCH_ABI STREQUAL "arm64-v8a"))
  set(GGML_CPU_ARM_ARCH "armv8.2-a+dotprod+fp16" CACHE STRING "" FORCE)
endif()

if(NOT LLAMA_CPP_SOURCE_DIR AND DEFINED ENV{LLAMA_CPP_SOURCE_DIR})
  set(LLAMA_CPP_SOURCE_DIR "$ENV{LLAMA_CPP_SOURCE_DIR}")
endif()

# Le projet Windows de Flutter définit UNICODE pour tout le build ;
# llama.cpp est écrit pour les fonctions Windows « A » par défaut.
remove_definitions(-DUNICODE -D_UNICODE)

if(LLAMA_CPP_SOURCE_DIR)
  add_subdirectory("${LLAMA_CPP_SOURCE_DIR}"
                   "${CMAKE_CURRENT_BINARY_DIR}/llama.cpp" EXCLUDE_FROM_ALL)
else()
  include(FetchContent)
  if(POLICY CMP0169)
    cmake_policy(SET CMP0169 OLD)
  endif()
  FetchContent_Declare(llama_cpp
    GIT_REPOSITORY https://github.com/ggml-org/llama.cpp.git
    GIT_TAG ${LE_LLAMA_CPP_TAG}
    GIT_SHALLOW TRUE
    GIT_PROGRESS TRUE)
  FetchContent_GetProperties(llama_cpp)
  if(NOT llama_cpp_POPULATED)
    FetchContent_Populate(llama_cpp)
    add_subdirectory("${llama_cpp_SOURCE_DIR}" "${llama_cpp_BINARY_DIR}"
                     EXCLUDE_FROM_ALL)
  endif()
endif()

add_library(llama_embarque SHARED "llama_embarque.cpp")
set_target_properties(llama_embarque PROPERTIES
  PUBLIC_HEADER llama_embarque.h
  OUTPUT_NAME "llama_embarque"
  CXX_STANDARD 17
  CXX_STANDARD_REQUIRED ON
  CXX_VISIBILITY_PRESET hidden
  VISIBILITY_INLINES_HIDDEN ON)
target_link_libraries(llama_embarque PRIVATE llama ggml ggml-cpu)
target_compile_definitions(llama_embarque PRIVATE
  DART_SHARED_LIB LE_LLAMA_CPP_VERSION="${LE_LLAMA_CPP_TAG}")
if(MSVC)
  target_compile_options(llama_embarque PRIVATE /wd4996 /utf-8)
else()
  target_compile_options(llama_embarque PRIVATE -Wno-deprecated-declarations)
endif()

if(ANDROID)
  # Pages de 16 Ko : exigé pour les nouvelles versions d'Android.
  target_link_options(llama_embarque PRIVATE "-Wl,-z,max-page-size=16384")
endif()
