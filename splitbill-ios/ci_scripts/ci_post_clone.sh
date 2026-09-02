#!/bin/sh
set -eu

IOS_ROOT="${CI_PRIMARY_REPOSITORY_PATH:-$(pwd)}/splitbill-ios"
cd "$IOS_ROOT"

if command -v xcodegen >/dev/null 2>&1; then
  xcodegen generate
fi

test -f SplitBill.xcodeproj/project.pbxproj
