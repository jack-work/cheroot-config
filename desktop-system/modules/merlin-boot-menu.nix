{ ... }:
{
  flake.modules.nixos.merlin-boot-menu =
    { config, lib, ... }:
    {
      options.my.merlinBootMenu.editor = lib.mkOption {
        type = lib.types.bool;
        default = false;
      };

      config.boot.loader.systemd-boot.editor = config.my.merlinBootMenu.editor;
    };
}
