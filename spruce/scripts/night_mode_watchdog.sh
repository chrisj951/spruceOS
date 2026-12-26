#!/bin/sh
# Switches the display profile at the times in Display Settings > Night Mode Times.
#
# It acts only as a set time passes while the device is on. A time that passes while it is off or
# asleep is skipped, and a profile picked by hand stays until the next set time.
# launch_night_mode_watchdog starts it, only while the schedule is on.

. /mnt/SDCARD/spruce/scripts/helperFunctions.sh

SPRUCE_CONFIG="/mnt/SDCARD/Saves/spruce/spruce-config.json"
SHARED_SYSTEM_JSON="/mnt/SDCARD/Saves/spruce/shared-system.json"
ZONEINFO_DIR="/mnt/SDCARD/spruce/zoneinfo"
DAY_MINUTES=1440
# More minutes than this between two checks is a sleep or a clock change, not a slow check.
MAX_GAP_MINUTES=3

# "HH:MM" in the timezone picked in PyUI, which sets TZ only for itself.
local_time() {
    _tz="$(jq -r '.timezone // empty' "$SHARED_SYSTEM_JSON" 2>/dev/null)"
    if [ -n "$_tz" ] && [ -f "$ZONEINFO_DIR/$_tz" ]; then
        TZ=":$ZONEINFO_DIR/$_tz" date +%H:%M
    else
        date +%H:%M
    fi
}

# "HH:MM" as minutes since midnight. Fails on anything else.
to_minutes() {
    case "$1" in
        [0-2][0-9]:[0-5][0-9]) ;;
        *) return 1 ;;
    esac
    _hour="${1%:*}"
    _minute="${1#*:}"
    echo $((${_hour#0} * 60 + ${_minute#0}))
}

# Minutes from $1 forward to $2, over midnight if need be.
minutes_between() {
    echo $((($2 - $1 + DAY_MINUTES) % DAY_MINUTES))
}

# Prints the profile whose set time is after minute $1 and not after minute $2, if any.
profile_due() {
    _times="$(jq -r '.menuOptions."Display Settings".nightModeSchedule.subMenu.options
        | "\(.start.selected) \(.end.selected)"' "$SPRUCE_CONFIG" 2>/dev/null)"
    _start="$(to_minutes "${_times% *}")" && _end="$(to_minutes "${_times#* }")" || return 1
    [ "$_start" -ne "$_end" ] || return 0

    _gap="$(minutes_between "$1" "$2")"
    [ "$(minutes_between "$_start" "$2")" -lt "$_gap" ] && echo night
    [ "$(minutes_between "$_end" "$2")" -lt "$_gap" ] && echo day
    return 0
}

last="$(to_minutes "$(local_time)")"
while true; do
    second="$(date +%S)"
    sleep $((60 - ${second#0}))

    now="$(to_minutes "$(local_time)")" || continue
    # Some devices keep running while asleep, with this marker up.
    if [ -e /tmp/sleep_helper_started ] || [ "$(minutes_between "$last" "$now")" -gt "$MAX_GAP_MINUTES" ]; then
        last="$now"
        continue
    fi
    # The config can't be read while PyUI is writing it: the next check covers this minute too.
    due="$(profile_due "$last" "$now")" || continue
    last="$now"

    [ -n "$due" ] || continue
    [ "$due" = "$(jq -r '.display_profile // "day"' "$SYSTEM_JSON")" ] && continue
    log_message "Night mode schedule: switching to the $due display profile"
    device_set_display_profile "$due"
done
