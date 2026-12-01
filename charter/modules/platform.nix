{ lib, ... }:
{
  flake.modules.homeManager.platform = {
    options.my.platform = {
      os = lib.mkOption {
        type = lib.types.enum [
          "nixos"
          "arch"
          "wsl"
        ];
        default = "nixos";
      };

      fhsMason = lib.mkOption {
        type = lib.types.bool;
        default = true;
      };
    };
  };
}
