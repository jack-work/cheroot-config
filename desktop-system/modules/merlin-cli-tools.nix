{ inputs, ... }:
{
  flake.modules.homeManager.merlin-cli-tools =
    { pkgs, ... }:
    {
      home.packages = [
        inputs.gws.packages.${pkgs.stdenv.hostPlatform.system}.default
        pkgs.rclone
        pkgs.google-cloud-sdk
        (pkgs.callPackage "${inputs.deploy-span-src}/deploy-span/package.nix" { })
      ];
    };
}
