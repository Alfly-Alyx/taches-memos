import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

/// macOS et iOS : compile llama.cpp avec CMake (src/CMakeLists.txt, comme
/// les autres systèmes) et livre la bibliothèque dans l'appli, sous le nom
/// `llama_embarque.framework`. Android, Windows et Linux passent par leur
/// propre compilation (dossiers android, windows et linux) : rien ici.
///
/// Demande un Mac avec Xcode et CMake (« brew install cmake »).
void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final code = input.config.code;
    final ios = code.targetOS == OS.iOS;
    if (!ios && code.targetOS != OS.macOS) return;
    if (code.targetArchitecture != Architecture.arm64) {
      throw UnsupportedError(
        'llama_embarque : processeurs Apple (arm64) seulement. Avant de '
        'compiler pour macOS : flutter config --enable-macos-arm64-only',
      );
    }

    final sources = input.packageRoot.resolve('src/');
    final travail = Directory.fromUri(input.outputDirectory.resolve('cmake/'))
        .path;
    final version = ios
        ? code.iOS.deploymentVersion
        : code.macOS.deploymentVersion;
    final cmake = _cmake();
    await _run(cmake, [
      '-S', sources.toFilePath(), //
      '-B', travail,
      '-G', 'Unix Makefiles',
      '-DCMAKE_BUILD_TYPE=Release',
      '-DCMAKE_OSX_ARCHITECTURES=arm64',
      '-DCMAKE_OSX_DEPLOYMENT_TARGET=${version.major}.${version.minor}',
      if (ios) ...[
        '-DCMAKE_SYSTEM_NAME=iOS',
        '-DCMAKE_OSX_SYSROOT=${code.iOS.targetSdk.type}',
      ],
    ]);
    await _run(cmake, [
      '--build', travail, //
      '--target', 'llama_embarque',
      '--parallel', '${Platform.numberOfProcessors}',
    ]);

    output.assets.code.add(
      CodeAsset(
        package: input.packageName,
        name: 'llama_embarque.dart',
        linkMode: DynamicLoadingBundled(),
        file: Uri.file('$travail/libllama_embarque.dylib'),
      ),
    );
    output.dependencies.addAll([
      for (final f in [
        'CMakeLists.txt',
        'llama_embarque.cpp',
        'llama_embarque.h',
      ])
        sources.resolve(f),
    ]);
  });
}

/// Xcode ne transmet pas le PATH du terminal : emplacements habituels.
String _cmake() {
  for (final f in [
    '/opt/homebrew/bin/cmake',
    '/usr/local/bin/cmake',
    '/Applications/CMake.app/Contents/bin/cmake',
  ]) {
    if (File(f).existsSync()) return f;
  }
  return 'cmake';
}

Future<void> _run(String programme, List<String> args) async {
  final r = await Process.run(programme, args);
  if (r.exitCode != 0) {
    throw ProcessException(
      programme,
      args,
      '${r.stdout}\n${r.stderr}',
      r.exitCode,
    );
  }
}
