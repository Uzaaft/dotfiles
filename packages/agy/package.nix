{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  ripgrep,
}: let
  version = "1.6.0";
  # URLs embed an upstream build number, so each system pins the full URL.
  release =
    {
      "aarch64-darwin" = {
        url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.0-6289397793030144/darwin-arm/cli_mac_arm64.tar.gz";
        hash = "sha512-JsZGfMs1+X2LI7Qv1Koq/mXZ36kIEmv7e44+9fWyDtTBm6pHGpwHjI6pz09oC5H6WqYUFLgl3L6B6VUFSz5qTQ==";
      };
      "aarch64-linux" = {
        url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.0-6289397793030144/linux-arm/cli_linux_arm64.tar.gz";
        hash = "sha512-ym9xtRnk0AwBDcFYlcSe3fUc13Ac0qjCYpsvop1eXzg2AJiNGPJAUxz0MYVhMV4vEz5Ry5LW57KAQ6FS3opFZA==";
      };
      "x86_64-linux" = {
        url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.6.0-6289397793030144/linux-x64/cli_linux_x64.tar.gz";
        hash = "sha512-IT7EdlxtNKVwpldVq2f/s/ZIiL50geI1mHOqqoKKmb2iPouYI3WlYNBQJrUvoSpHUOeRsSm3hlmjWk/AZpyoQw==";
      };
    }.${stdenv.hostPlatform.system}
    or (throw "agy: unsupported system ${stdenv.hostPlatform.system}");
in
  stdenv.mkDerivation {
    pname = "agy";
    inherit version;

    src = fetchurl {
      inherit (release) url hash;
    };

    sourceRoot = ".";
    dontConfigure = true;
    dontBuild = true;
    # The upstream tarball holds one binary named antigravity; install it as agy.
    installPhase = ''
      runHook preInstall
      install -Dm755 antigravity $out/bin/agy
      runHook postInstall
    '';

    nativeBuildInputs =
      [makeWrapper]
      ++ lib.optionals stdenv.hostPlatform.isElf [autoPatchelfHook];

    postFixup = ''
      wrapProgram $out/bin/agy \
        --prefix PATH : ${lib.makeBinPath [ripgrep]} \
        --set ANTIGRAVITY_DISABLE_EMBEDDED_RIPGREP true \
        --set AGY_CLI_DISABLE_AUTO_UPDATE true
    '';

    passthru = {
      updateScript = ./update.sh;
    };

    meta = with lib; {
      description = "Antigravity coding agent command line tool";
      homepage = "https://antigravity.google";
      license = licenses.unfree;
      sourceProvenance = with lib.sourceTypes; [binaryNativeCode];
      maintainers = with maintainers; [];
      platforms = [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-linux"
      ];
      mainProgram = "agy";
    };
  }
