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
    flake.lib.wrapAppWith =
      name: pkgs: overrides:
      (inputs.wrappers.lib.evalModule config.flake.wrapperModules.${name}).config.wrap {
        imports = [ overrides ];
        inherit pkgs;
      };

    flake.lib.wrapApp = name: pkgs: config.flake.lib.wrapAppWith name pkgs { };

    perSystem =
      { pkgs, ... }:
      {
        packages = lib.mapAttrs (name: _: config.flake.lib.wrapApp name pkgs) config.flake.wrapperModules;
      };
  };
}
