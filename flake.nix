{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    zen-browser = {
      url = "github:youwen5/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { nixpkgs, zen-browser, ... }: {
    nixosConfigurations.tint = nixpkgs.lib.nixosSystem {
      modules = [
        ./nixos/configuration.nix
        ({ pkgs, ... }: {
          environment.systemPackages = [
            zen-browser.packages.${pkgs.stdenv.hostPlatform.system}.default
          ];
        })
      ];
    };
  };
}
