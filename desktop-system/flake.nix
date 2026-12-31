{
  description = "Desktop system flake (merlin, cheroot, wsl) consuming nixos-system-charter";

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
      url = "git+ssh://git@spain/jack/ebac.git?ref=refs/scratch/lane/ebac-next&rev=368df57efcdf69e2218bb091428b0f67f3b55e8b";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    merlin-figaro = {
      url = "git+ssh://git@spain/jack/figaro.git?ref=refs/tags/v0.108.0&rev=4a45bfe414172d2e9b429e2f115c90ee2927f7f5";
    };

    figaro-approvals = {
      url = "git+ssh://git@spain/jack/approvals.git?ref=refs/heads/main&rev=b8e298c4169f7e4731e0db7039f7d99dee2eb0fb";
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
    hush-system = {
      url = "git+ssh://git@spain/jack/hush.git?ref=refs/scratch/strategist/merlin-infra-units-hush&rev=b34572e735c02c58ae490bd7b4a78f35dc142957";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    merlin-hush = {
      url = "git+ssh://git@spain/jack/hush.git?ref=refs/scratch/lane/mutual-tls&rev=3de14ebcc2a61cecb8a4bfc27c6de5d1e777fbe1";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    charter = {
      url = "git+ssh://git@spain/jack/cheroot-config.git?dir=charter&rev=f682a58eb3b6304152758f5add97bd659fabb370";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
      inputs.flake-parts.follows = "flake-parts";
      inputs.import-tree.follows = "import-tree";
      inputs.figaro.follows = "figaro";
      inputs.hush.follows = "hush";
    };

    kingdom = {
      url = "github:jack-work/kingdom/eeacc8ca5f4b6ff84dcdaee5405be34094a93197";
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
      url = "git+ssh://git@spain/var/lib/keel/jack/rou2.git?ref=refs/tags/v0.36.0&rev=3f7a8f412600803ae1c54988d92fbd24ac7183ca";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    jeez = {
      url = "git+ssh://git@spain/jack/jeez.git?ref=refs/scratch/strategist/jeez-units-g1b&rev=bac8665d05b1fe51bb86b04bbee8c54302ef3c0e";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.gluck-service-lib.follows = "rou2/gluck-service-lib";
    };

    keel = {
      url = "git+ssh://git@spain/jack/keel.git?ref=refs/heads/master&rev=e186c97e94c7a1a7516c15f8d6feb1a291c254fa";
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
      url = "git+ssh://git@spain/jack/figscope.git?ref=refs/tags/v0.13.0&rev=e0829d50f0331e9403ae5085ff8400457c20e08f";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    august = {
      url = "git+ssh://git@spain/jack/august.git?ref=refs/scratch/lane/waits-for-you&rev=c4a67dc63d18a0b60d9c2550fa011d1799cdb8cb";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    figaro-credo = {
      url = "git+ssh://git@spain/jack/zapador-tools.git?ref=refs/heads/figaro-credo";
      flake = false;
    };
    captains-log = {
      url = "git+ssh://git@spain/jack/captains-log.git?ref=refs/heads/main&rev=26a094c75b983b3739b65648fef203c63c31ac3d";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = inputs: inputs.flake-parts.lib.mkFlake { inherit inputs; } (inputs.import-tree ./modules);
}
