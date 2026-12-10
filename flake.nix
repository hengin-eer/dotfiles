{
  description = "Command-line tools for these dotfiles";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixpkgs-intel-mac.url = "github:NixOS/nixpkgs/nixpkgs-26.05-darwin";
  };

  outputs = { nixpkgs, nixpkgs-intel-mac, ... }: {
    packages = nixpkgs.lib.genAttrs [
      "x86_64-linux"
      "aarch64-linux"
      "aarch64-darwin"
      "x86_64-darwin"
    ] (system:
      let
        isIntelMac = system == "x86_64-darwin";
        pkgs = (if isIntelMac then nixpkgs-intel-mac else nixpkgs).legacyPackages.${system};
        # Use the 4.5.1 recipe with the Intel-supported package set. The
        # upstream macOS standalone binary for this release is arm64-only.
        marp = if isIntelMac then
          pkgs.callPackage "${nixpkgs}/pkgs/by-name/ma/marp-cli/package.nix" { }
        else
          pkgs.marp-cli;
        herdrVersion = "0.9.5";
        herdrAssets = {
          aarch64-linux = {
            file = "herdr-linux-aarch64";
            hash = "17d7536f2da50859523680ef279dffcac8e4a235f4e46fe8da6c2ec44141897c";
          };
          x86_64-linux = {
            file = "herdr-linux-x86_64";
            hash = "14d9e8bc8b4a9e0118d77c32266f76d461f09b40342eb23752960bd89f59929d";
          };
          aarch64-darwin = {
            file = "herdr-macos-aarch64";
            hash = "fb77c2232a05a8035421382c894392f4174e4e38a18e48af3dd0290157c3a7e2";
          };
          x86_64-darwin = {
            file = "herdr-macos-x86_64";
            hash = "5fb0a908ec7f6745e3e245738b06bfad56c46391c391ab3c0955fbead01f1369";
          };
        };
        asset = herdrAssets.${system};
        herdr = pkgs.stdenvNoCC.mkDerivation {
          pname = "herdr";
          version = herdrVersion;
          src = pkgs.fetchurl {
            url = "https://github.com/herdrdev/herdr/releases/download/v${herdrVersion}/${asset.file}";
            sha256 = asset.hash;
          };
          dontUnpack = true;
          dontStrip = true;
          nativeBuildInputs = pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.autoPatchelfHook ];
          buildInputs = pkgs.lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.stdenv.cc.cc.lib ];
          installPhase = ''
            runHook preInstall
            mkdir -p "$out/bin"
            install -m 755 "$src" "$out/bin/herdr"
            runHook postInstall
          '';
        };
      in {
        dotfiles = pkgs.buildEnv {
          name = "dotfiles";
          paths = with pkgs; [
            gh
            go
            jq
            nodejs_26 # Includes npm and npx.
            pnpm_12
            marp
            starship
            herdr
            neovim
          ];
        };
      });
  };
}
