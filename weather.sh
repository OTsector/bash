#!/bin/bash

userAgent="Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.13) Gecko/20100101 Firefox/140.13"
getApiKey() {
	curl -sLgk 'https://weather.com/?Goto=Redirected' \
		--compressed -H 'Accept: text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8' \
		-H 'Accept-Language: en-US,en;q=0.9' -H 'Referer: https://weather.com/' -H 'Sec-GPC: 1' \
		-H 'Connection: keep-alive' -H 'Upgrade-Insecure-Requests: 1' -H 'Sec-Fetch-Dest: document' \
		-H 'Sec-Fetch-Mode: navigate' -H 'Sec-Fetch-Site: same-origin' -H 'Sec-Fetch-User: ?1' \
		-H 'Priority: u=0, i' -H 'TE: trailers' \
			| sed 's/\/_next\/static\/immutable\/chunks\//\n&/g;s/\\//g' \
			| grep '/_next/static/immutable/chunks/'|awk -F '"' '{print $1}'|sort -u \
				|while read jsLink; do
					curl -s  'https://weather.com'"$jsLink" --compressed -H 'Accept: */*' \
						-H 'Accept-Language: en-US,en;q=0.9' -H 'Sec-GPC: 1' -H 'Connection: keep-alive' \
						-H 'Referer: https://weather.com/?Goto=Redirected' -H 'Sec-Fetch-Dest: script' \
						-H 'Sec-Fetch-Mode: no-cors' -H 'Sec-Fetch-Site: same-origin' \
							| grep 'apiKey:"' && break
				done | sed 's/apiKey:"/\n&/g'|grep 'apiKey:"'|awk -F '"' '{print $2}'|head -n 1
}
getData() { local apiKey="$1"; local lat="$2"; local lon="$3"
	local url='https://api.weather.com/v3/wx/observations/current?geocode='
	url+="$lat"'%2C'"$lon"'&units=m&language=en-US&format=json&apiKey='"$apiKey"
	curl -s "$url" --compressed -H 'Accept: */*' \
			-H 'Accept-Language: en-US,en;q=0.9' -H 'Referer: https://weather.com/' \
			-H 'Origin: https://weather.com' -H 'Sec-GPC: 1' -H 'Connection: keep-alive' \
			-H 'Sec-Fetch-Dest: empty' -H 'Sec-Fetch-Mode: cors' -H 'Sec-Fetch-Site: same-site' \
			-H 'Priority: u=4' -H 'TE:  trailers'
}
if [ -f "$HOME""/.cache/""$(basename "$0")"".dat" ] &&
	grep -q . "$HOME""/.cache/""$(basename "$0")"".dat"; then
		apiKey="$(cat "$HOME""/.cache/""$(basename "$0")"".dat")"
else
	apiKey="$(getApiKey)"; echo "$apiKey" > "$HOME""/.cache/""$(basename "$0")"".dat"
fi
data="$(
	curl -s 'https://weather.com/?Goto=Redirected' --compressed \
	-H 'Accept: text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8' \
	-H 'Accept-Language: en-US,en;q=0.9' -H 'Sec-GPC: 1' -H 'Connection: keep-alive' \
	-H 'Upgrade-Insecure-Requests: 1' -H 'Sec-Fetch-Dest: document' \
	-H 'Sec-Fetch-Mode: navigate' -H 'Sec-Fetch-Site: none' -H 'Sec-Fetch-User: ?1' \
	-H 'Priority: u=0, i' -H 'TE: trailers' -I \
		|grep 'set-cookie'|sed 's/&/\n/g'
)"
lat="$(grep 'TWC-GeoIP-Lat=' <<< "$data"|awk -F '=' '{print $2}')"
lon="$(grep 'TWC-GeoIP-Long=' <<< "$data"|awk -F '=' '{print $2}')"
if [ -z $lat ] || [ -z $lon ]; then
	data="$(
		curl -s -X POST "https://api.beacondb.net/v1/geolocate" \
			-H "User-Agent: linux-cli-locator/1.0" -H "Content-Type: application/json" \
			-d '{
    "wifiAccessPoints": ['"$(
			first=true; while read line; do
				mac="${line:0:17}"; sig="${line##*:}"
				mac="${mac//\\/}"; [[ "$mac" =~ ^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$ \
					&& "$sig" =~ ^[0-9]+$ ]] || continue
					str="{\"macAddress\": \"$mac\", \"signalStrength\": -$sig}"
					if $first; then
						printf '%s' "$str"; first=false
					else printf ',\n%s' "$str"
					fi
			done < <(nmcli -t -e no -f BSSID,SIGNAL dev wifi list); echo)"'

    ]
  	}')"
	lat="$(jq -r '.location.lat' <<< "$data")"
	lon="$(jq -r '.location.lng' <<< "$data")"
fi
if [ -z $lat ] || [ -z $lon ]; then exit 1; fi
json="$(getData "$apiKey" "$lat" "$lon")"
jq -r '.temperature // empty' <<< "$json" 2> /dev/null | grep -q . || {
	apiKey=$(getApiKey); echo "$apiKey" > "$HOME""/.cache/""$(basename "$0")"".dat"
	json="$(getData "$apiKey" "$lat" "$lon")"
	}
jq -r '.temperature // empty' <<< "$json" 2> /dev/null | grep -q . || exit 1
temp="$(jq -r '.temperature // empty' <<< "$json")"
windKmh="$(jq -r '.windSpeed // empty' <<< "$json")"
code="$(jq -r '.iconCode // empty' <<< "$json")"
feelsLike="$(jq -r '.temperatureFeelsLike' <<< "$json")"
[ -z "$temp" ] && { echo " "; exit 0; }
case "$code" in
  31|32|33|34) icon="☀️" ;;
  26|27|28|29|30) icon="☁️" ;;
  19|20|21|22) icon="🌫️" ;;
  5|6|7|8|9|10|11|12|35|40) icon="🌧️" ;;
  13|14|15|16|17|18|41|42|43|46) icon="❄️" ;;
  3|4|37|38|39|45|47) icon="⛈️" ;;
  *) icon="🌡️" ;;
esac
if [ -n "$windKmh" ]; then
  windMs="$(LC_ALL=C awk -v w="$windKmh" 'BEGIN { printf "%.2f", w / 3.6 }')"
  printf "%s %s(%s)°C  💨 %sm/s\n" "$icon" "$temp" "$feelsLike" "$windMs"
else
  printf "%s %s(%s)°C\n" "$icon" "$temp" "$feelsLike"
fi
