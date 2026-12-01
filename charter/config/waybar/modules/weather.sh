#!/usr/bin/env bash
set -u
set -o pipefail

cache_dir=${XDG_CACHE_HOME:-$HOME/.cache}/waybar-weather
location_file=$cache_dir/location
last_file=$cache_dir/last

reuse_seconds=900
location_seconds=604800
stale_seconds=10800

younger_than() {
    [ -s "$1" ] && [ $(($(date +%s) - $(stat -c %Y "$1"))) -lt "$2" ]
}

store() {
    local tmp
    tmp=$(mktemp "$1.XXXXXX") || return 1
    if cat >"$tmp"; then mv -f "$tmp" "$1"; else rm -f "$tmp"; return 1; fi
}

fetch() {
    if [ -t 2 ]; then
        curl -fsS --max-time 10 "$1"
    else
        curl -fsS --max-time 10 "$1" 2>/dev/null
    fi
}

geolocate() {
    fetch https://ipinfo.io/json |
        jq -er '.loc | select(test("^-?[0-9]+([.][0-9]+)?,-?[0-9]+([.][0-9]+)?$"))'
}

location() {
    if [ -n "${WEATHER_LATITUDE:-}" ] && [ -n "${WEATHER_LONGITUDE:-}" ]; then
        printf '%s,%s\n' "$WEATHER_LATITUDE" "$WEATHER_LONGITUDE"
    elif younger_than "$location_file" "$location_seconds"; then
        cat "$location_file"
    elif found=$(geolocate); then
        printf '%s\n' "$found" | store "$location_file"
        printf '%s\n' "$found"
    elif [ -s "$location_file" ]; then
        cat "$location_file"
    else
        return 1
    fi
}

render() {
    jq -er '
        def icon($code; $day):
            if $code == 0 then (if $day then "☀️" else "🌙" end)
            elif $code == 1 or $code == 2 then (if $day then "⛅" else "☁️" end)
            elif $code == 3 then "☁️"
            elif $code == 45 or $code == 48 then "🌫️"
            elif [51, 53, 55, 56, 57, 61, 80] | index($code) then "🌦️"
            elif [63, 65, 66, 67, 81, 82] | index($code) then "🌧️"
            elif [71, 77, 85] | index($code) then "🌨️"
            elif [73, 75, 86] | index($code) then "❄️"
            elif [95, 96, 99] | index($code) then "⛈️"
            else "✨" end;
        .current as $c
        | ($c.temperature_2m | round) as $t
        | "\(icon($c.weather_code; $c.is_day == 1)) \(if $t < 0 then "-" else "+" end)\($t | fabs | floor)°F"
    '
}

forecast_url() {
    echo "https://api.open-meteo.com/v1/forecast?latitude=${1%,*}&longitude=${1#*,}&current=temperature_2m,weather_code,is_day&temperature_unit=fahrenheit"
}

mkdir -p "$cache_dir" 2>/dev/null

if younger_than "$last_file" "$reuse_seconds"; then
    cat "$last_file"
elif coords=$(location) && line=$(fetch "$(forecast_url "$coords")" | render) && [ -n "$line" ]; then
    printf '%s\n' "$line" | store "$last_file"
    printf '%s\n' "$line"
elif younger_than "$last_file" "$stale_seconds"; then
    cat "$last_file"
fi
exit 0
