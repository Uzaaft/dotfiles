{
  description = "Bobr System Flake";

  inputs = {
    # We use the unstable nixpkgs repo for some packages.
    nixpkgs.url = "https://channels.nixos.org/nixos-26.11/nixexprs.tar.xz";
    nixpkgs-unstable.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.xz";
    # Spesific nixpkgs for darwin as recommended by nix-darwin docs.

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    direnv-instant = {
      url = "github:Mic92/direnv-instant";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    determinate.url = "https://flakehub.com/f/DeterminateSystems/determinate/*";

    darwin = {
      url = "github:nix-darwin/nix-darwin/nix-darwin-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    ghostty = {
      url = "github:uzaaft/ghostty/push-xpztrnpxmwmp";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    jj-get = {
      url = "github:uzaaft/jj-get";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Follow our nixpkgs so the login server's glibc matches the system PAM
    # modules it dlopens; a mismatch fails every PAM account check.
    rex = {
      url = "https://pkgs.superlogical.com/rex/nix/snapshot.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    snowstead = {
      url = "github:Polymath-AS/snowstead";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        nixpkgs-cli.follows = "nixpkgs";
        nixpkgs-host.follows = "nixpkgs";
      };
    };
    socrates = {
      url = "git+ssh://git@github.com/Uzaaft/socrates.git";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        aedit.inputs = {
          crane.follows = "snowstead/crane";
          rust-overlay.follows = "snowstead/rust-overlay";
        };
      };
    };
    porta = {
      url = "git+ssh://git@github.com/Polymath-AS/porta.git";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        aedit.follows = "socrates/aedit";
      };
    };
  };

  outputs = {
    self,
    nixpkgs,
    home-manager,
    darwin,
    ...
  } @ inputs: let
    # Overlays is the list of overlays we want to apply from flake inputs.
    overlays = [
      (final: prev: let
        system = prev.stdenv.hostPlatform.system;
        unstable = import inputs.nixpkgs-unstable {
          inherit system;
          config.allowUnfree = true;
        };
      in {
        amp = prev.callPackage ./packages/amp {};
        agy = prev.callPackage ./packages/agy {};
        claude-code = prev.callPackage ./packages/claude-code {};
        codex = prev.callPackage ./packages/codex {};
        jj-get = inputs.jj-get.packages.${system}.jj-get;
        snowstead = inputs.snowstead.packages.${system}.default.overrideAttrs {
          # Upstream's integration tests currently assume Linux PTY behavior.
          doCheck = !prev.stdenv.isDarwin;
        };
        socrates = inputs.socrates.packages.${system}.default;
        porta = inputs.porta.packages.${system}.porta;
        jujutsu = unstable.jujutsu;
        hunk = unstable.hunk;
        nushell = unstable.nushell;
        oh-my-posh = unstable.oh-my-posh;
      })
    ];

    mkSystem = import ./lib/mksystem.nix {
      inherit overlays nixpkgs inputs;
    };
  in {
    # Expose local packages
    packages =
      nixpkgs.lib.genAttrs [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ] (system: let
        pkgs = nixpkgs.legacyPackages.${system};
      in {
        amp = pkgs.callPackage ./packages/amp {};
        agy = pkgs.callPackage ./packages/agy {};
        claude-code = pkgs.callPackage ./packages/claude-code {};
        codex = pkgs.callPackage ./packages/codex {};
      });
    nixosConfigurations.vm-aarch64 = mkSystem "vm-aarch64" {
      system = "aarch64-linux";
      user = "uzaaft";
    };

    nixosConfigurations.nvidia-workstation = mkSystem "ws-nvda-x86_64" {
      system = "x86_64-linux";
      user = "uzaaft";
    };

    darwinConfigurations.macbook-m3-max = mkSystem "macbook-m3-max" {
      system = "aarch64-darwin";
      user = "uzaaft";
      darwin = true;
    };

    darwinConfigurations.macbook-m5 = mkSystem "macbook-m5" {
      system = "aarch64-darwin";
      user = "uzaaft";
      darwin = true;
    };
  };
}
