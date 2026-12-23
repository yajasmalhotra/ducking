#!/bin/zsh
# Reopen the same configured simulator without erasing its keyboard settings.
set -eu
device=${1:?Pass the UDID of a simulator with Ducking enabled and selected}
xcrun simctl bootstatus "$device" -b
apps="$(xcode-select -p)/../Applications"
if [[ -d "$apps/DeviceHub.app" ]]; then
    open "$apps/DeviceHub.app"
else
    open "$apps/Simulator.app"
fi
xcrun simctl launch "$device" com.yajasmalhotra.ducking --ducking-practice
