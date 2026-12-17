#!/bin/zsh
# Test the app's matching on this Mac without reading aloud.
#
#   ./run.sh                                 all texts, Majed's voice, reading the [ ] parts
#   ./run.sh --title عاشوراء                 only texts whose title contains this
#   ./run.sh --title عاشوراء --skip-optional skip what's between [ ]
#   ./run.sh --title عاشوراء --audio ~/Downloads/reading.m4a   use your own recording
#   ./run.sh --rate 200                      faster voice (default 170 words/min)
#
# The report is written to replay-report.md in the current folder (or --out DIR).
# macOS asks once for speech-recognition permission for "Tasmee3Replay".
set -e
here=${0:A:h}
ios=${here:h:h}
build=$here/build
app=$build/Tasmee3Replay.app
mkdir -p $app/Contents/MacOS
cp $here/Info.plist $app/Contents/Info.plist
xcrun swiftc -O -o $app/Contents/MacOS/Tasmee3Replay \
  $ios/Tasmee3/Arabic.swift $ios/Tasmee3/Session.swift $here/main.swift
# Sign with the developer certificate when there is one: macOS then remembers the speech
# permission across rebuilds (an ad-hoc signature changes every build, so it asks again).
ident=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')
codesign -s "${ident:--}" --force $app 2>/dev/null

# open(1) needs absolute paths.
args=(--texts $ios/Tasmee3/texts.json --out $PWD)
while (( $# )); do
  case $1 in
    --audio|--out|--trace) args+=($1 ${2:A}); shift 2 ;;
    *) args+=($1); shift ;;
  esac
done
: > $build/stdout.txt
envs=()
[[ -n $TASMEE3_PARTIALS ]] && envs=(--env TASMEE3_PARTIALS=${TASMEE3_PARTIALS:A})
open -W $envs --stdout $build/stdout.txt --stderr $build/stderr.txt $app --args $args
cat $build/stdout.txt
