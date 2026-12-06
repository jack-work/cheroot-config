{ inputs, ... }:
{
  flake.modules.nixos.jeez = {
    imports = [
      inputs.jeez.nixosModules.jeez
      inputs.jeez.nixosModules.jeez-proxy
    ];
  };
}
