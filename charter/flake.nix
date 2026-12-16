{
  description = "nixos-system-charter: shared concern-sliced NixOS and Home Manager aspects";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };

    import-tree.url = "github:vic/import-tree";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    figaro = {
      url = "github:jack-work/figaro/release";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    hush = {
      url = "github:jack-work/hush/v0.15.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    wrappers = {
      url = "github:nix-community/nix-wrapper-modules/435c4e34a9408a7d07dc9704f92ebea82b17862f";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nvim-gluck = {
      url = "github:jack-work/nvim-gluck/6c44f0fc32deea9d783042ce679475aabd280537";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.wrappers.follows = "wrappers";
    };

    tmux-menus = {
      url = "github:jaclu/tmux-menus/dbe4a3c06df10db2e01142137022f393ff3fdd81";
      flake = false;
    };

    tmux-notify = {
      url = "github:rickstaa/tmux-notify/b713320af05837c3b44e4d51167ff3062dbeae4b";
      flake = false;
    };

    tmux-search = {
      url = "github:jack-work/tmux-search/0de64323e7c33245f902a0b678206ee6cf5ade26";
      flake = false;
    };

    figaro-forms = {
      url = "github:jack-work/figaro-forms/v0.28.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs:
    let
      lockGate = import ./lib/lock-gate.nix { inherit (inputs.nixpkgs) lib; };
    in
    assert lockGate.assertGithubOnlyLock (builtins.fromJSON (builtins.readFile ./flake.lock));
    inputs.flake-parts.lib.mkFlake { inherit inputs; } (inputs.import-tree ./modules);
}
