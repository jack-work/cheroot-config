{
  inputs,
  config,
  lib,
  ...
}:
{
  options.flake.wrapperModules = lib.mkOption {
    type = lib.types.lazyAttrsOf lib.types.deferredModule;
    default = { };
  };

  config = {
    flake.lib.wrapApp =
      name: pkgs:
      (inputs.wrappers.lib.evalModule config.flake.wrapperModules.${name}).config.wrap { inherit pkgs; };

    perSystem =
      { pkgs, ... }:
      {
        packages = lib.mapAttrs (name: _: config.flake.lib.wrapApp name pkgs) config.flake.wrapperModules;
      };
  };
}
