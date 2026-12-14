#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
for project in 'Stormey/Stormey' 'D2D CRM'
do
  xcodebuild -project "$project.xcodeproj" -scheme "${project##*/}" \
    -configuration Debug -destination 'generic/platform=iOS Simulator' \
    CODE_SIGNING_ALLOWED=NO build
done
