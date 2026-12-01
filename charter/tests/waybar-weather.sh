#!/usr/bin/env bash
set -euo pipefail

script=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/home"

cat >"$work/bin/curl" <<FAKE
#!$BASH
url=\${*: -1}
echo "\$url" >>"$work/calls"
down() {
    [[ -e "$work/\$1_down" && \$2 == -*f* ]] && { echo "curl: (22) The requested URL returned error: 500" >&2; exit 22; }
}
case \$url in
*ipinfo.io*)
    down geo "\$1"
    echo '{"ip":"203.0.113.9","city":"Atlanta","loc":"33.7490,-84.3880"}'
    ;;
*open-meteo.com*)
    down api "\$1"
    cat "$work/api_body"
    ;;
esac
FAKE
chmod +x "$work/bin/curl"

forecast() { echo "{\"current\":{\"temperature_2m\":$1,\"weather_code\":$2,\"is_day\":$3}}" >"$work/api_body"; }

calls() { [[ -f $work/calls ]] && grep -c "$1" "$work/calls" || true; }

reset() {
    rm -rf "$work/cache" "$work/calls" "$work/api_down" "$work/geo_down"
}

run() {
    env -u WEATHER_LATITUDE -u WEATHER_LONGITUDE -u XDG_CACHE_HOME \
        HOME="$work/home" XDG_CACHE_HOME="$work/cache" PATH="$work/bin:$PATH" "$@" bash "$script" 2>"$work/stderr"
}

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

age() { touch -d "$1 seconds ago" "$work/cache/waybar-weather/last"; }

reset
forecast 52.7 0 1
out=$(run)
[[ $out == "☀️ +53°F" ]] || fail "clear day at 52.7F must read as the old wttr format: got '$out'"

reset
forecast 52.7 0 0
out=$(run)
[[ $out == "🌙 +53°F" ]] || fail "clear night must show the moon: got '$out'"

reset
forecast -3.6 73 1
out=$(run)
[[ $out == "❄️ -4°F" ]] || fail "snow below zero must keep the minus sign: got '$out'"

reset
forecast -0.4 3 1
out=$(run)
[[ $out == "☁️ +0°F" ]] || fail "a temperature that rounds to zero must not read -0: got '$out'"

reset
forecast 70 1234 1
out=$(run)
[[ $out == "✨ +70°F" ]] || fail "an unknown weather code must still print the temperature: got '$out'"

reset
forecast 40 0 1
run >/dev/null
run >/dev/null
[[ $(calls ipinfo.io) == 1 ]] || fail "geolocation must be cached across runs: $(calls ipinfo.io) lookups"
grep -q 'latitude=33.7490&longitude=-84.3880' "$work/calls" || fail "the cached IP location must reach the forecast request"
[[ $(calls open-meteo.com) == 1 ]] || fail "a fresh last reading must be reused instead of asking again: $(calls open-meteo.com) requests"

reset
forecast 40 0 1
run env WEATHER_LATITUDE=40.7 WEATHER_LONGITUDE=-74 >/dev/null
[[ $(calls ipinfo.io) == 0 ]] || fail "a configured location must skip geolocation"
grep -q 'latitude=40.7&longitude=-74&' "$work/calls" || fail "the configured location must reach the forecast request"

reset
forecast 40 0 1
run >/dev/null
touch -d '8 days ago' "$work/cache/waybar-weather/location"
age 3600
run >/dev/null
[[ $(calls ipinfo.io) == 2 ]] || fail "a week-old location must be looked up again: $(calls ipinfo.io) lookups"

reset
forecast 40 0 1
run >/dev/null
touch -d '8 days ago' "$work/cache/waybar-weather/location"
age 3600
touch "$work/geo_down"
run >/dev/null
grep -c 'latitude=33.7490' "$work/calls" | grep -qx 2 || fail "a failed lookup must fall back on the stale location"

reset
forecast 40 0 1
touch "$work/api_down"
out=$(run) || fail "an HTTP error must not fail the module"
[[ -z $out ]] || fail "an HTTP error with nothing cached must print nothing: got '$out'"
[[ ! -s $work/stderr ]] || fail "curl's error text must not reach waybar: got '$(cat "$work/stderr")'"

reset
forecast 40 0 1
run >/dev/null
touch "$work/api_down"
age 3600
out=$(run)
[[ $out == "☀️ +40°F" ]] || fail "a recent reading must cover a failed refresh: got '$out'"

age 20000
out=$(run)
[[ -z $out ]] || fail "a reading hours old must not be passed off as current: got '$out'"

reset
echo '<html>502 Bad Gateway</html>' >"$work/api_body"
out=$(run)
[[ -z $out ]] || fail "a non-JSON answer must print nothing: got '$out'"
[[ ! -e $work/cache/waybar-weather/last ]] || fail "a non-JSON answer must not be remembered as a reading"

reset
echo '{"error":true,"reason":"Latitude must be in range of -90 to 90"}' >"$work/api_body"
out=$(run)
[[ -z $out ]] || fail "an API error body must print nothing: got '$out'"
