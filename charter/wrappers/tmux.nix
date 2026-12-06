inputs:
{
  config,
  lib,
  pkgs,
  wlib,
  ...
}:
let
  tmuxPlugins = pkgs.tmuxPlugins;

  fromSource =
    {
      pluginName,
      rtpFilePath,
      src,
    }:
    tmuxPlugins.mkTmuxPlugin {
      inherit pluginName rtpFilePath src;
      version = src.shortRev or "local";
    };

  withoutContext = builtins.unsafeDiscardStringContext;

  hermetic =
    drv:
    let
      relRtp = lib.removePrefix "${withoutContext drv}/" (withoutContext drv.rtp);
    in
    {
      plugin = pkgs.runCommand "${drv.name}-hermetic" { } ''
        cp -r ${drv} $out
        chmod -R u+w $out
        patchShebangs $out
      '';
      relPath = relRtp;
      dir = builtins.dirOf relRtp;
    };

  catalogue = [
    {
      id = "sensible";
      drv = tmuxPlugins.sensible;
    }
    {
      id = "resurrect";
      drv = tmuxPlugins.resurrect;
    }
    {
      id = "extrakto";
      drv = tmuxPlugins.extrakto;
    }
    {
      id = "menus";
      drv = fromSource {
        pluginName = "tmux-menus";
        rtpFilePath = "menus.tmux";
        src = inputs.tmux-menus;
      };
    }
    {
      id = "sidebar";
      drv = tmuxPlugins.sidebar;
    }
    {
      id = "notify";
      drv = fromSource {
        pluginName = "tmux-notify";
        rtpFilePath = "tnotify.tmux";
        src = inputs.tmux-notify;
      };
    }
    {
      id = "thumbs";
      drv = tmuxPlugins.tmux-thumbs;
    }
    {
      id = "fzf";
      drv = tmuxPlugins.tmux-fzf;
    }
    {
      id = "search";
      drv = fromSource {
        pluginName = "tmux-search";
        rtpFilePath = "tmux-search.tmux";
        src = inputs.tmux-search;
      };
    }
    {
      id = "theme";
      drv = tmuxPlugins.tokyo-night-tmux;
    }
    {
      id = "popups";
      drv = fromSource {
        pluginName = "tmux-popups";
        rtpFilePath = "popups.tmux";
        src = ../config/tmux/popups;
      };
    }
    {
      id = "continuum";
      drv = tmuxPlugins.continuum;
    }
  ];

  resolved = map (entry: entry // hermetic entry.drv) catalogue;

  byId = id: lib.findFirst (e: e.id == id) (throw "no tmux plugin ${id}") resolved;

  inOrder = lib.imap0 (
    index: entry:
    {
      name = entry.id;
      inherit (entry) plugin relPath;
    }
    // lib.optionalAttrs (index > 0) { after = [ (builtins.elemAt resolved (index - 1)).id ]; }
  ) resolved;

  fzfPlugin =
    let
      fzf = byId "fzf";
    in
    "${fzf.plugin}/${fzf.dir}";

  before = builtins.replaceStrings [ "@tmuxFzf@" ] [ fzfPlugin ] (
    builtins.readFile ../config/tmux/before.conf
  );
in
{
  imports = [ wlib.wrapperModules.tmux ];

  prefix = "C-Space";
  terminal = "tmux-256color";
  terminalOverrides = ",*256col*:Tc";
  modeKeys = "vi";
  baseIndex = 0;
  paneBaseIndex = 0;
  displayPanesColour = "blue";
  disableConfirmationPrompt = false;
  updateEnvironment = [ ];

  plugins = inOrder;

  runtimePkgs = [
    config.package
    pkgs.sesh
    pkgs.fzf
    pkgs.git
  ];

  configBefore = ''
    set -g @resurrect-dir '$HOME/.local/share/tmux/resurrect'
    set -g @menus_use_cache 'No'
    bind-key R source-file -F "#{config_files}" \; display-message "Sourced #{config_files}"

    ${before}
  '';

  configAfter = builtins.readFile ../config/tmux/after.conf;
}
