{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  ripgrep,
}: let
  version = "1.5.31";
  # URLs embed an upstream build number, so each system pins the full URL.
  release =
    {
      "aarch64-darwin" = {
        url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.31-6688508300099584/darwin-arm/cli_mac_arm64.tar.gz";
        hash = "sha512-ICAHXNmJFbZOnb6yNErXdOaxEZtWhHO0kulMeUPyUk2A0vmzH2hbHBqE5V2JyGSNnvjcayUiG9Pjlot7Afznaw==";
      };
      "aarch64-linux" = {
        url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.31-6688508300099584/linux-arm/cli_linux_arm64.tar.gz";
        hash = "sha512-HZNW8BEE9DrYUQCa0K/Sjt+Qn+jj0hdGlxSEGkTjj3iGF0aPpGmQuVpT0+Vrf+NgK3bch4E2QhXd1tSYzRUnuQ==";
      };
      "x86_64-linux" = {
        url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.31-6688508300099584/linux-x64/cli_linux_x64.tar.gz";
        hash = "sha512-uaxVGNEXqDoueFqdjoL5I6O5D8K6v0EvzpDTdNgmJ6G0DjtUiWQg5wsssuy92SuoPxSxQAylQ9N32hreNDe7mw==";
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
