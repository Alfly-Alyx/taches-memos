cmake_minimum_required(VERSION 3.19)
project(taches-memos-mobile VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()
include(GNUInstallDirs)
option(TESTS "Compiler les essais" ON)

# Qt 6.2 au minimum : le même code marche avec Debian 12 / PureOS Crimson
# (6.4), Debian 13 / PureOS Dawn (6.8), Fedora et openSUSE.
find_package(Qt6 6.2 REQUIRED COMPONENTS Core Gui Network Sql DBus Qml Quick QuickControls2)
find_package(PkgConfig REQUIRED)
pkg_check_modules(DEPS REQUIRED IMPORTED_TARGET libssh2 libcrypto libargon2 libsecret-1)

add_library(coeur STATIC
  src/base.cpp src/crypto.cpp src/langue.cpp src/langue.h src/magasin.cpp src/magasin.h
  src/moteur.cpp src/secrets.cpp src/sftp.cpp src/stockage.cpp src/synchro.cpp src/synchro.h
  src/webdav.cpp)
target_include_directories(coeur PUBLIC src)
target_link_libraries(coeur PUBLIC Qt6::Core Qt6::Gui Qt6::Network Qt6::Sql PkgConfig::DEPS)
target_compile_options(coeur PRIVATE -Wall -Wextra)

add_executable(taches-memos-mobile src/main.cpp src/apparence.cpp src/apparence.h src/clavier.cpp ressources.qrc)
target_compile_definitions(taches-memos-mobile PRIVATE VERSION_APPLI="${PROJECT_VERSION}")
target_link_libraries(taches-memos-mobile PRIVATE coeur Qt6::DBus Qt6::Qml Qt6::Quick Qt6::QuickControls2)

set(ID io.github.alfly_alyx.taches_memos)
install(TARGETS taches-memos-mobile DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES paquets/${ID}.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES paquets/${ID}.metainfo.xml DESTINATION ${CMAKE_INSTALL_DATADIR}/metainfo)
install(FILES qml/icone.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps RENAME ${ID}.svg)

if(TESTS)
  find_package(Qt6 REQUIRED COMPONENTS Test)
  enable_testing()
  add_executable(essais tests/essais.cpp)
  target_link_libraries(essais PRIVATE coeur Qt6::Test)
  add_test(NAME essais COMMAND essais)
  add_executable(outil-synchro tests/outil_synchro.cpp)
  target_link_libraries(outil-synchro PRIVATE coeur)
endif()
