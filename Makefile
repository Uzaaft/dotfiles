# Connectivity info for Linux VM
NIXADDR ?= unset
NIXPORT ?= 22
NIXUSER ?= uzaaft

# Get the path to this Makefile and directory
MAKEFILE_DIR := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))

# SSH options that are used. These aren't meant to be overridden but are
# reused a lot so we just store them up here.
SSH_OPTIONS=-o PubkeyAuthentication=no -o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=no

# We need to do some OS switching below.
UNAME := $(shell uname)

# VM targets still default to Linux when invoked from a Mac.
ifneq ($(filter vm/%,$(MAKECMDGOALS)),)
NIXNAME ?= vm-aarch64
endif

# Select the local Mac profile; NIXNAME can always be set explicitly.
ifeq ($(UNAME), Darwin)
ifeq ($(shell scutil --get LocalHostName 2>/dev/null),macbook-m3-max)
NIXNAME ?= macbook-m3-max
else
NIXNAME ?= macbook-m5
endif
else
NIXNAME ?= vm-aarch64
endif

# The cache target always builds Linux, even when run from a Mac.
NIXCACHE_NAME ?= vm-aarch64

# Bound concurrent path uploads to Snowstead.
CACHE_JOBS ?= 4

default: switch

# Build the configuration
build:
ifeq ($(UNAME), Darwin)
	NIXPKGS_ALLOW_UNFREE=1 nix run --impure nixpkgs#nh \
	  --option extra-substituters https://install.determinate.systems \
	  --option extra-trusted-public-keys cache.flakehub.com-3:hJuILl5sVK4iKm86JzgdXW12Y2Hwd5G07qKtHTOcDCM= \
	  -- darwin build --impure ".#darwinConfigurations.${NIXNAME}"
else
	NIXPKGS_ALLOW_UNFREE=1 nix run --impure nixpkgs#nh \
	  --option extra-substituters https://install.determinate.systems \
	  --option extra-trusted-public-keys cache.flakehub.com-3:hJuILl5sVK4iKm86JzgdXW12Y2Hwd5G07qKtHTOcDCM= \
	  -- os build --impure ".#nixosConfigurations.${NIXNAME}"
endif

# Switch to the configuration
switch:
ifeq ($(UNAME), Darwin)
	NIXPKGS_ALLOW_UNFREE=1 nix run --impure nixpkgs#nh -- darwin switch --no-nom --impure ".#darwinConfigurations.${NIXNAME}"
else
	NIXPKGS_ALLOW_UNFREE=1 nix run --impure nixpkgs#nh -- os switch --no-nom --impure ".#nixosConfigurations.${NIXNAME}"
endif

vm/bootstrap0:
	ssh $(SSH_OPTIONS) -p$(NIXPORT) root@$(NIXADDR) " \
		parted /dev/nvme0n1 -- mklabel gpt; \
		parted /dev/nvme0n1 -- mkpart primary 512MB -8GB; \
		parted /dev/nvme0n1 -- mkpart primary linux-swap -8GB 100\%; \
		parted /dev/nvme0n1 -- mkpart ESP fat32 1MB 512MB; \
		parted /dev/nvme0n1 -- set 3 esp on; \
		sleep 1; \
		mkfs.btrfs -L nixos /dev/nvme0n1p1; \
		mkswap -L swap /dev/nvme0n1p2; \
		mkfs.fat -F 32 -n boot /dev/nvme0n1p3; \
		sleep 1; \
		mount /dev/disk/by-label/nixos /mnt; \
		mkdir -p /mnt/boot; \
		mount /dev/disk/by-label/boot /mnt/boot; \
		nixos-generate-config --root /mnt; \
		sed --in-place '/system\.stateVersion = .*/a \
						nix.package = pkgs.nixVersions.latest;\n \
						nix.extraOptions = \"experimental-features = nix-command flakes\";\n \
						nix.settings.substituters = [\"https://uzaaft-nixos-config.cachix.org\"];\n \
						nix.settings.trusted-public-keys = [\"uzaaft-nixos-config.cachix.org-1:Aq0SI5W8qOROEbbYHS2rfukZpaDmFsjYAfQGDyJE/Pw=\"];\n \
	 					services.openssh.enable = true;\n \
						services.openssh.settings.PasswordAuthentication = true;\n \
						services.openssh.settings.PermitRootLogin = \"yes\";\n \
						systemd.network.enable = true; \n \
						networking.networkmanager.enable = true; \n \
						users.users.root.initialPassword = \"root\";\n \
					' /mnt/etc/nixos/configuration.nix; \
		nixos-install --no-root-passwd && reboot; \
	"

# after bootstrap0, run this to finalize. After this, do everything else
# in the VM unless secrets change.
vm/bootstrap:
	NIXUSER=root $(MAKE) vm/copy
	NIXUSER=root $(MAKE) vm/switch
	ssh $(SSH_OPTIONS) -p$(NIXPORT) $(NIXUSER)@$(NIXADDR) " \
		sudo reboot; \
	"

# copy the Nix configurations into the VM.
vm/copy:
	rsync -av -e 'ssh $(SSH_OPTIONS) -p$(NIXPORT)' \
	  --exclude='vendor/' \
	  --exclude='.git/' \
	  --exclude='.git-crypt/' \
	  --exclude='iso/' \
	  --rsync-path="sudo rsync" \
	  $(MAKEFILE_DIR)/ $(NIXUSER)@$(NIXADDR):/nix-config

# run the nixos-rebuild switch command. This does NOT copy files so you
# have to run vm/copy before.
vm/switch:
	ssh $(SSH_OPTIONS) -p$(NIXPORT) $(NIXUSER)@$(NIXADDR) " \
		sudo NIXPKGS_ALLOW_UNSUPPORTED_SYSTEM=1 nixos-rebuild switch --flake \"/nix-config#${NIXNAME}\" \
	"

# Test activation without making it the boot default (this changes the live system).
test:
ifeq ($(UNAME), Darwin)
	darwin-rebuild test --flake ".#${NIXNAME}"
else
	sudo nixos-rebuild test --flake ".#${NIXNAME}"
endif

# Clean build artifacts
clean:
	nix-collect-garbage -d

# Update all packages and flake inputs
update:
	$(MAKE) amp/update
	$(MAKE) agy/update
	$(MAKE) claude-code/update
	$(MAKE) codex/update
	nix flake update

# Update amp to the latest npm release
amp/update:
	nix-shell -p nodejs --run "cd packages/amp && ./update.sh"

# Update agy to the latest release
agy/update:
	cd packages/agy && ./update.sh

# Update claude-code to the latest npm release
claude-code/update:
	nix-shell -p nodejs --run "cd packages/claude-code && ./update.sh"

# Update codex to the latest GitHub release
codex/update:
	cd packages/codex && ./update.sh

# Show the current system generation
show:
	darwin-rebuild --list-generations

# Build the given NixOS configuration and push its closure to Snowstead.
# This does not alter the running system and requires prior authentication.
.PHONY: cache
cache:
	@test -n "$$SNOWSTEAD_TOKEN" || { echo "Load SNOWSTEAD_TOKEN from .envrc before running make cache." >&2; exit 1; }
	NIXPKGS_ALLOW_UNFREE=1; export NIXPKGS_ALLOW_UNFREE; \
	paths="$$(nix build --impure --no-link --print-out-paths '.#nixosConfigurations.$(NIXCACHE_NAME).config.system.build.toplevel')" && \
	printf '%s\n' "$$paths" | SNOWSTEAD_URL=https://api.snowstead.com \
	  nix run github:Polymath-AS/snowstead -- push dotfiles --jobs $(CACHE_JOBS)


help:
	@echo "Available targets:"
	@echo "  build   - Build the configuration"
	@echo "  switch  - Build and switch to the configuration"
	@echo "  test    - Test the configuration without switching"
	@echo "  cache   - Build and push a system closure to Snowstead"
	@echo "  clean   - Clean build artifacts"
	@echo "  update  - Update all packages and flake inputs"
	@echo "  amp/update - Update amp to the latest npm release"
	@echo "  agy/update - Update agy to the latest release"
	@echo "  claude-code/update - Update claude-code to the latest npm release"
	@echo "  codex/update - Update codex to the latest GitHub release"
	@echo "  show    - Show system generations"
