{
  flake.modules.nixos.go =
    { pkgs, ... }:
    {
      environment.systemPackages = [ pkgs.go ];
    };

  flake.modules.homeManager.go =
    {
      config,
      lib,
      ...
    }:
    let
      goPath = "${config.home.homeDirectory}/go";
    in
    {
      programs.go = {
        enable = true;
        package = lib.mkIf (config.my.platform.os == "arch") (lib.mkDefault null);
        env = {
          GOPATH = goPath;
          GOFLAGS = "-buildvcs=false";
        };
      };

      home.file.".bashrc.d/env/25-go.sh".text = ''
        if [ -z "$IN_NIX_SHELL" ]; then
            case ":$PATH:" in
                *":${goPath}/bin:"*) : ;;
                *) PATH="${goPath}/bin''${PATH:+:$PATH}"; export PATH ;;
            esac
        fi
      '';
    };
}
