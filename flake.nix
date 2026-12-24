{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    zen-browser = {
      url = "github:youwen5/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { nixpkgs, zen-browser, home-manager, ... }: {
    nixosConfigurations.tint = nixpkgs.lib.nixosSystem {
      modules = [
        ./nixos/configuration.nix
        ({ pkgs, ... }: {
          environment.systemPackages = [
            zen-browser.packages.${pkgs.stdenv.hostPlatform.system}.default
          ];
        })
        home-manager.nixosModules.home-manager
        {
          home-manager.useGlobalPkgs = true;
          home-manager.useUserPackages = true;
          home-manager.users.mello = import ./home.nix;
        }
      ];
    };
  };
}
