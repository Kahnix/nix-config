{
  description = "Kacper's Nix-on-Droid setup (Porsche Design Honor Magic V2)";

  inputs = {
    # Pinned to nixos-25.11 (glibc 2.40) + nix-on-droid with proot 2024-05-04:
    # proot 2026-02-20 fails with ENOSYS on MagicOS, while proot 2024-05-04
    # breaks PTYs on glibc >= 2.42 (nix-community/nix-on-droid#495).
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.11";

    home-manager = {
      url = "github:nix-community/home-manager/release-25.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-on-droid = {
      url = "github:nix-community/nix-on-droid/55b6449b4582a4ba3ce712543c973360a026db7d";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    berkeley-mono-nerd = {
      url = "git+ssh://git@github.com/Kahnix/berkeley-mono-nerd";
      flake = false;
    };

    rex = {
      url = "https://pkgs.superlogical.com/rex/nix/preview.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Used as a non-flake source so pi builds with droid's glibc-2.40 nodejs
    # instead of pulling llm-agents' own nixpkgs (glibc >= 2.42 breaks proot PTYs).
    llm-agents = {
      url = "github:numtide/llm-agents.nix";
      flake = false;
    };

    ponytail = {
      url = "github:DietrichGebert/ponytail";
      flake = false;
    };
    taste-skill = {
      url = "github:Leonxlnx/taste-skill";
      flake = false;
    };
    cloudflare-skills = {
      url = "github:cloudflare/skills";
      flake = false;
    };
    supabase-skills = {
      url = "github:supabase/agent-skills";
      flake = false;
    };
    janestreet-skills = {
      url = "github:janestreet/agent_skills";
      flake = false;
    };
    pytholic-skills = {
      url = "github:pytholic/claude-skills";
      flake = false;
    };
  };

  outputs =
    {
      nixpkgs,
      home-manager,
      nix-on-droid,
      ...
    }@inputs:
    let
      unfreePackages = [ "claude-code" ];

      magic-v2 = nix-on-droid.lib.nixOnDroidConfiguration {
        pkgs = import nixpkgs {
          system = "aarch64-linux";
          config.allowUnfreePredicate = pkg: builtins.elem (nixpkgs.lib.getName pkg) unfreePackages;
          overlays = [ nix-on-droid.overlays.default ];
        };
        home-manager-path = home-manager.outPath;
        extraSpecialArgs = { inherit inputs; };
        modules = [ ./nix-on-droid.nix ];
      };
    in
    {
      nixOnDroidConfigurations = {
        inherit magic-v2;
        default = magic-v2;
      };
    };
}
