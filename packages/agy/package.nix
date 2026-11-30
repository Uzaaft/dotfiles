{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  makeWrapper,
  ripgrep,
}: let
  version = "1.5.20";
  # URLs embed an upstream build number, so each system pins the full URL.
  release =
    {
      "aarch64-darwin" = {
        url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.20-6722198040346624/darwin-arm/cli_mac_arm64.tar.gz";
        hash = "sha512-BuhqbPbXojuBIoZ1YDvXVQvbXUkdePsBEA2tiICwfodDXED2Njmb80N6s3dxLV018YAEHHMkuKHEhgQo5gd5wA==";
      };
      "aarch64-linux" = {
        url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.20-6722198040346624/linux-arm/cli_linux_arm64.tar.gz";
        hash = "sha512-A7Hq02IXq1frEKt93rKVcTPaEgEbi1eXhkGaNcUalHV6ZiQK8svQ5t4gopAg+chEfUa6+OgSMw8/NR4kfzdV3w==";
      };
      "x86_64-linux" = {
        url = "https://storage.googleapis.com/antigravity-public/antigravity-cli/1.5.20-6722198040346624/linux-x64/cli_linux_x64.tar.gz";
        hash = "sha512-GPPp/eKqYFdisbCVCRX6ZnXsGcL7wgcRnvILHo/wL/aoXlx7kOPbRABBJ9wyvQtdpxcoRiTTObfFWaFDow8vTA==";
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
