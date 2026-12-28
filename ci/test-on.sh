#!/usr/bin/env bash
# On one simulator, with what build-for-testing made (-derivedDataPath build), and with the pretend frame on port 8080:
#   test-on.sh "iPhone Duo" iphone-duo pictures     starts the app at each place and takes a picture of it: minutes, no test
#   test-on.sh "iPhone Duo" iphone-duo tests        runs all tests, and keeps the pictures that they took
#   test-on.sh "iPhone 16" iphone-16 look           only the tests that go through the screens and take a picture of each state
#   test-on.sh "iPhone 16" iphone-16 look WallTests StartTests     of these only the classes named
#   test-on.sh "iPhone 16" iphone-16 film           films some of the walks, each into <walk>.mp4: how things move no picture shows
#   test-on.sh "iPhone 16" iphone-16 starts         opens the app again and again: once it stood still right after that (ci/stuck.sh)
# An iPad's name may be given without its chip: "iPad mini".
# They go into pictures/<slug>-<the third word>. For .github/workflows. Port 8080 is the pretend frame with its drawn pieces, 8081 the
# one with paintings (--paintings).
set -euo pipefail
device=$1 slug=$2 what=$3
result="build/$slug.xcresult" pictures="pictures/$slug-$what"
mkdir -p "$pictures"

# The newest system that this Xcode knows and that has this phone.
udid="$(xcrun simctl list devices available -j | jq -r --arg device "$device" '
  [ .devices | to_entries[]
    | (.key | capture("iOS-(?<major>[0-9]+)-(?<minor>[0-9]+)")) as $v
    | .value[] | select(.name == $device or (.name | startswith($device + " (")))
    | {udid, version: [($v.major | tonumber), ($v.minor | tonumber)]}
    | select(.version <= [27, 1]) ]
  | sort_by(.version) | last | .udid // empty')"
# Xcode knows more phones than a machine has ready.
[[ -n "$udid" ]] || udid="$(xcrun simctl create "$device" "$device")" || true
if [[ -z "$udid" ]]; then
  echo "::error::This machine has no simulator called $device"
  xcrun simctl list devices available
  exit 1
fi
xcrun simctl bootstatus "$udid" -b
# Not where only the starts are tried: whoever looks at the app also holds it up a little.
if [[ "$what" == starts || "$what" == film ]]; then sleep 100000 & else ci/stuck.sh "$pictures" & fi
watcher=$!
trap 'kill "$watcher" 2> /dev/null || true; xcrun simctl shutdown "$udid" || true' EXIT

# simctl cannot fold the iPhone Duo, but it takes a picture of each of its screens (1 = outside, 3 = inside).
screens=("")
if [[ "$slug" == iphone-duo ]]; then
  xcrun simctl io "$udid" enumerate > "$pictures/duo-screens.txt" || true
  screens=(1 3)
fi

if [[ "$what" == pictures ]]; then
  app=io.github.auntiepickle.frameremote
  xcrun simctl install "$udid" build/Build/Products/Debug-iphonesimulator/FrameRemote.app
  picture() {       # picture <name> <start arguments>. One that fails does not take the others away.
    local name=$1; shift
    xcrun simctl launch --terminate-running-process "$udid" "$app" -testReset "$@" || return 0
    sleep 8
    for screen in "${screens[@]}"; do
      xcrun simctl io "$udid" screenshot ${screen:+--display="$screen"} "$pictures/$name${screen:+-screen-$screen}.png" || true
    done
  }
  frame=(-testHost localhost:8081)
  # Snow below the bar: nothing is harder for the white words on its glass.
  hang() {       # hang <the beginning of its title>
    local key; key="$(curl -fsS -m 10 http://localhost:8081/library.json | jq -r --arg title "$1" '
      [ .albums[].files[] | select((.title // "") | startswith($title)) ] | first | .key // empty')"
    [[ -n "$key" ]] && curl -fsS -m 10 -o /dev/null -H 'X-Requested-With: eo2' -G --data-urlencode "key=$key" http://localhost:8081/show || echo "no $1"
  }
  hang "Drum Bridge"
  picture wall-white "${frame[@]}" -testOpen wall
  hang "Sudden Shower"
  picture find -testFind localhost:8081
  # The wait for the pictures, in the middle: they come so slowly here that it stands still for half a minute.
  pack_speed() { curl -fsS -m 10 -o /dev/null -d "{\"packSpeed\": $1}" http://localhost:8081/_test || echo "no slow pack"; }
  pack_speed 300
  picture ready "${frame[@]}" -testReady
  pack_speed 0
  # Of the names that -testOpen takes those whose pages are there.
  places=(wall collection storage hanging games frame)
  for place in "${places[@]}"; do picture "$place" "${frame[@]}" -testOpen "$place"; done
  xcrun simctl ui "$udid" increase_contrast enabled
  for place in "${places[@]}"; do picture "$place-contrast" "${frame[@]}" -testOpen "$place"; done
  xcrun simctl ui "$udid" increase_contrast disabled
  xcrun simctl ui "$udid" content_size accessibility-extra-extra-extra-large
  for place in "${places[@]}"; do picture "$place-largest" "${frame[@]}" -testOpen "$place"; done
  pack_speed 300
  picture ready-largest "${frame[@]}" -testReady
  pack_speed 0
  xcrun simctl ui "$udid" content_size large
  exit 0
fi

if [[ "$what" == film ]]; then
  worst=0
  for walk in WallTests/testRestAndTouched WallTests/testNext WallTests/testTakeDownAndPutBack WallTests/testPlacesOpenAndClose \
      CollectionTests/testPiece CollectionTests/testHangAsWellAndTakeOff FrameTests/testNight GamesTests/testDrawnGame \
      MovingTests/testATileMoves; do
    xcrun simctl io "$udid" recordVideo --codec h264 --force "$pictures/${walk#*/}.mp4" > /dev/null 2>&1 &
    camera=$!
    sleep 2
    xcodebuild test-without-building -project FrameRemote.xcodeproj -scheme FrameRemote \
      -destination "platform=iOS Simulator,id=$udid" -derivedDataPath build "-only-testing:FrameRemoteUITests/$walk" \
      -parallel-testing-enabled NO 2>&1 | xcbeautify --renderer github-actions || worst=$?
    # It writes the end of the film only when it is asked to stop.
    kill -INT "$camera" 2> /dev/null || true
    wait "$camera" || true
  done
  exit "$worst"
fi

only=()
if [[ "$what" == look ]]; then
  for class in "${@:4}"; do only+=("-only-testing:FrameRemoteUITests/$class"); done
  [[ $# -gt 3 ]] || only=(-only-testing:FrameRemoteUITests)
elif [[ "$what" == starts ]]; then
  only=(-only-testing:FrameRemoteUITests/FrameTests/testBrightness -only-testing:FrameRemoteUITests/CollectionTests/testLostLink
        -test-iterations 12)
fi
walk() {
  passed=0
  xcodebuild test-without-building -project FrameRemote.xcodeproj -scheme FrameRemote \
    -destination "platform=iOS Simulator,id=$udid" -derivedDataPath build ${only[@]+"${only[@]}"} \
    -parallel-testing-enabled NO -test-timeouts-enabled YES -default-test-execution-time-allowance 240 \
    -resultBundlePath "$result" 2>&1 | tee "build/$slug.log" | xcbeautify --renderer github-actions || passed=$?
  # What the pictures of a clip cost here: xcbeautify leaves such lines out.
  grep -a CLIPCOST "build/$slug.log" || true
}
walk
# A slow machine sometimes ends the tests' own program, or loses the simulator, before the first test. That says nothing about the app:
# once more, from a fresh start.
if [[ "$passed" != 0 ]] && ! grep -q "Test Case .* started" "build/$slug.log"; then
  echo "::warning::No test has started. Once more."
  grep -E 'encountered an error|Unable to|error:' "build/$slug.log" | head -5 || true
  mv "$result" "$result.first" || true
  xcrun simctl shutdown "$udid" || true
  xcrun simctl bootstatus "$udid" -b > /dev/null
  walk
fi

if [[ -d "$result" ]]; then
  xcrun xcresulttool export attachments --path "$result" --output-path "exported/$slug"
  jq -r '.[].attachments[] | [.exportedFileName, .suggestedHumanReadableName] | @tsv' "exported/$slug/manifest.json" |
    while IFS=$'\t' read -r file name; do
      name="$(sed -E 's/_[0-9]+_[0-9A-Fa-f-]{36}//' <<< "$name" | tr -d '":<>|*?/')"      # the upload takes no name with these
      [[ ! -e "$pictures/$name" ]] || name="$file"
      cp "exported/$slug/$file" "$pictures/$name"
    done
fi
exit "$passed"
