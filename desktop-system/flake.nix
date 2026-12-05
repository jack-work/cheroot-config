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
      url = "git+ssh://git@spain/jack/ebac.git?ref=master&allRefs=1&rev=90911b23a8eba15c4f9322c73a343b80bc80e0ee";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    merlin-figaro = {
      url = "git+ssh://git@spain/jack/figaro.git?ref=refs/heads/release&allRefs=1&rev=cf7d9a9f1e5ada6a33b65d12448060ba05280d94";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    figaro-approvals = {
      url = "git+ssh://git@spain/jack/figaro.git?ref=refs/heads/lane/approvals-release&allRefs=1&rev=d7be445a6f7eb2e3321281efc72f287658744784";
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
      url = "git+ssh://git@spain/jack/cheroot-config.git?dir=charter&allRefs=1&rev=252eba64342800920c638d7a5b27a00f4753163f";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
      inputs.flake-parts.follows = "flake-parts";
      inputs.import-tree.follows = "import-tree";
      inputs.figaro.follows = "figaro";
      inputs.hush.follows = "hush";
    };

    kingdom = {
      url = "github:jack-work/kingdom/bf9d832a4d829520c39609888a55f6b644eca958";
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
      url = "git+ssh://git@spain/var/lib/keel/jack/rou2.git?ref=refs/tags/v0.24.0&rev=e565a0e3f2d3e41e06bfc69765bababee761e830";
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
      url = "git+ssh://git@spain/jack/figscope.git?ref=refs/tags/v0.7.1&allRefs=1&rev=0346222ea96702ac9ec15a58f0d18c60c3b9b4ba";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    captains-log = {
      url = "git+ssh://git@spain/jack/captains-log.git?ref=refs/heads/main&allRefs=1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = inputs: inputs.flake-parts.lib.mkFlake { inherit inputs; } (inputs.import-tree ./modules);
}
