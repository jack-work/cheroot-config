{
  config,
  lib,
  pkgs,
  wlib,
  ...
}:
let
  delta = lib.getExe pkgs.delta;
in
{
  imports = [ wlib.wrapperModules.git ];

  settings = {
    init.defaultBranch = lib.mkDefault "master";
    credential."https://github.com".helper = [
      ""
      "!gh auth git-credential"
    ];
    credential."https://gist.github.com".helper = [
      ""
      "!gh auth git-credential"
    ];
    delta = { };
    interactive.diffFilter = "${delta} --color-only";
    pager = {
      blame = delta;
      diff = delta;
      log = delta;
      show = delta;
    };
  };

  env.GIT_CONFIG_GLOBAL = lib.mkForce null;
  env.GIT_CONFIG_SYSTEM = config.configFile.path;
}
