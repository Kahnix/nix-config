{
  appimageTools,
  lib,
  stdenvNoCC,
  unzip,
  src,
  version,
}:

let
  pname = "vibe-desktop";

  meta = {
    description = "Mistral AI Vibe Desktop GUI client";
    homepage = "https://mistral.ai/products/vibe";
    downloadPage = "https://mistral.ai/products/vibe";
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [
      "aarch64-darwin"
      "x86_64-linux"
    ];
    mainProgram = "vibe-desktop";
  };

  darwinPkg = stdenvNoCC.mkDerivation {
    inherit
      pname
      version
      src
      meta
      ;

    nativeBuildInputs = [ unzip ];

    dontConfigure = true;
    dontBuild = true;
    # Preserve upstream code signatures and framework bundle layout.
    dontFixup = true;

    unpackPhase = ''
      runHook preUnpack
      unzip -q "$src"
      runHook postUnpack
    '';

    installPhase = ''
      runHook preInstall
      mkdir -p "$out/Applications"
      cp -a Vibe.app "$out/Applications/"
      runHook postInstall
    '';
  };

  appimageContents = appimageTools.extract {
    inherit pname version src;
  };

  linuxPkg = appimageTools.wrapType2 {
    inherit
      pname
      version
      src
      meta
      ;

    extraInstallCommands = ''
      install -Dm644 "${appimageContents}/ai.mistral.lechat.desktop.desktop" \
        "$out/share/applications/ai.mistral.lechat.desktop.desktop"
      substituteInPlace "$out/share/applications/ai.mistral.lechat.desktop.desktop" \
        --replace-fail "Exec=AppRun" "Exec=vibe-desktop"

      install -Dm644 "${appimageContents}/usr/share/icons/hicolor/512x512/apps/le-chat-desktop.png" \
        "$out/share/icons/hicolor/512x512/apps/le-chat-desktop.png"
    '';
  };
in
if stdenvNoCC.hostPlatform.isDarwin then darwinPkg else linuxPkg
