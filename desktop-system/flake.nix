{
  description = "Desktop system flake (gluck, cheroot, merlin) consuming nixos-system-charter";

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
      url = "github:jack-work/figaro/v0.97.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    tuiz = {
      url = "github:jack-work/tuiz/v0.1.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    ebac = {
      url = "git+ssh://git@spain/jack/ebac.git?ref=refs/scratch/lane/ebac-writes&allRefs=1&rev=58ca069720fa5c1d73c9d83fb4f5e2edfe2bd06b";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    merlin-figaro = {
      url = "git+ssh://git@spain/jack/figaro.git?ref=refs/scratch/edge/figaro-v0105000&allRefs=1&rev=9f360d40640016b4d244ec0ac1e1d7e37401e300";
    };

    figaro-approvals = {
      url = "git+ssh://git@spain/jack/approvals.git?ref=refs/heads/main&allRefs=1&rev=b8e298c4169f7e4731e0db7039f7d99dee2eb0fb";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    placet = {
      url = "github:jack-work/zanni?ref=dist/placet";
      flake = false;
    };

    hush = {
      url = "github:jack-work/hush/v0.15.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    charter = {
      url = "git+ssh://git@spain/jack/cheroot-config.git?dir=charter&allRefs=1&rev=d0399e264a58b548d0ffa48dd448045ed7fd0270";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
      inputs.flake-parts.follows = "flake-parts";
      inputs.import-tree.follows = "import-tree";
      inputs.figaro.follows = "figaro";
      inputs.hush.follows = "hush";
    };

    kingdom = {
      url = "github:jack-work/kingdom/bacdf927a2f7dff7d029319a635380e8cf51ebdd";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
      inputs.import-tree.follows = "import-tree";
      inputs.home-manager.follows = "home-manager";
    };

    cerrojo = {
      url = "github:jack-work/cerrojo";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    llm-agents = {
      url = "github:numtide/llm-agents.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    rou2 = {
      url = "git+ssh://git@spain/var/lib/keel/jack/rou2.git?ref=refs/tags/v0.33.0&rev=6c3227f47aba18509c9f3e2f966ca1bc733e6519";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    keel = {
      url = "git+ssh://git@spain/jack/keel.git?ref=refs/heads/master&allRefs=1";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    gws = {
      url = "github:googleworkspace/cli/8e945eed02a8230af122ec6247cc218d28c1f1ce";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    deploy-span-src = {
      url = "git+ssh://git@spain/jack/spain-flake.git?ref=refs/heads/master&rev=4e686747bab1b98a56e2b309c70db09eba8c8c35";
      flake = false;
    };

    figscope = {
      url = "git+ssh://git@spain/jack/figscope.git?ref=refs/tags/v0.10.1&allRefs=1&rev=7da8a0aa064d8d7453ef3dd1930ea79a954414e9";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    august = {
      url = "github:jack-work/august/e388ce42b769628a916dbb6e06ad5877c657909a";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    figaro-credo = {
      url = "git+ssh://git@spain/jack/zapador-tools.git?ref=refs/heads/figaro-credo";
      flake = false;
    };
    captains-log = {
      url = "git+ssh://git@spain/jack/captains-log.git?ref=refs/heads/main&allRefs=1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = inputs: inputs.flake-parts.lib.mkFlake { inherit inputs; } (inputs.import-tree ./modules);
}
