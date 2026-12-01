#!/usr/bin/env bash
here=$(dirname "$(readlink -f "$0")")
config_home=${XDG_CONFIG_HOME:-$HOME/.config}

flags=()

append_flags_file() {
  local file=$1 line safe
  [[ -r $file ]] || return 0
  while IFS= read -r line; do
    [[ $line =~ ^[[:space:]]*(#|$) ]] && continue
    case $line in
      *\$\(* | *\`*)
        echo "helium-browser: ignoring unsafe line in $file: $line" >&2
        continue
        ;;
    esac
    set -f
    safe=${line//$/\\$}
    safe=${safe//\~/\\~}
    eval "set -- $safe"
    set +f
    flags+=("$@")
  done <"$file"
}

append_flags_file /etc/helium-browser-flags.conf
append_flags_file "$config_home/helium-browser-flags.conf"

if [[ -n ${HELIUM_USER_FLAGS:-} ]]; then
  read -r -a env_flags <<<"$HELIUM_USER_FLAGS"
  flags+=("${env_flags[@]}")
fi

export LD_LIBRARY_PATH="$here${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec "$here/helium" "${flags[@]}" "$@"
