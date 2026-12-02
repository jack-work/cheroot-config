{
  lib,
  writeTextFile,
  wallpapers,
  swaybgCommand ? "swaybg",
  jqCommand ? "jq",
}:
let
  images = lib.concatStrings (
    lib.mapAttrsToList (shape: image: " [${shape}]=${lib.escapeShellArg "${image}"}") wallpapers
  );
in
writeTextFile {
  name = "niri-wallpaper";
  executable = true;
  destination = "/bin/niri-wallpaper";
  text = ''
    #!/usr/bin/env bash
    set -euo pipefail

    declare -A image=(${images} )
    args=(-o '*' -m fill -i "''${image[landscape]}")

    while IFS=$'\t' read -r name shape; do
      args+=(-o "$name" -m fill -i "''${image[$shape]:-''${image[landscape]}}")
    done < <(
      niri msg -j outputs | ${jqCommand} -r '
        to_entries | sort_by(.key)[] | .value | select(.logical != null)
        | [.name, (if .logical.height > .logical.width then "portrait" else "landscape" end)]
        | @tsv'
    )

    exec ${swaybgCommand} "''${args[@]}"
  '';
  meta.mainProgram = "niri-wallpaper";
}
