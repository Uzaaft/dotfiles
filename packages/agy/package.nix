{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  ripgrep,
}: let
  version = "1.5.29";
  # URLs embed an upstream build number, so each system pins the full URL.
  release =
    {
      "aarch64-darwin" = {
        url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.29-4984632496750592/darwin-arm/cli_mac_arm64.tar.gz";
        hash = "sha512-Ji8uqt2Xq/J9J6MTJAyDoFF56hkEyFq5RU2MDaE+xP9dxA19Hgzn6hWIBcjBxcasV7VzYRmdEfTs5hiyPaWQtQ==";
      };
      "aarch64-linux" = {
        url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.29-4984632496750592/linux-arm/cli_linux_arm64.tar.gz";
        hash = "sha512-BA+9yp+LqslXROA9WGEil0WGHWlO9ZxcUtJLn8Qw4x+Z86NV3rrIaS3eip8mDiqFhCyWEdDfTcUs+SFJs+wbOw==";
      };
      "x86_64-linux" = {
        url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.29-4984632496750592/linux-x64/cli_linux_x64.tar.gz";
        hash = "sha512-wajaovuop+A9IoHFJL9I/4922D2Pkbjdok2WOLkT7tPJioO8ey0+RsooXOkIvDY6wNBDMqN7U/+iS6uYn4ksJg==";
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
