# Owner 2026-12-04 (photo of the N9's standby screen): the notification icons with their counts sit right under the
# time, above the user's lines; they were at the bottom of the block. Read from the Settings preview (the same view),
# which also draws while the proximity sensor reads covered.
cfg0=$(sh_ settings get secure etesian_standby)
sh_ "settings put secure etesian_standby '{\"color\":-1,\"size\":19,\"align\":\"RIGHT\",\"clock\":true,\"battery\":true,\"icons\":true,\"lines\":[{\"empty\":\"\",\"parts\":[{\"i\":\"battery\"}]},{\"empty\":\"\",\"parts\":[{\"i\":\"battery_bar\"}]}]}'"
sh_ setprop log.tag.EtesianStandby DEBUG
unlock; sh_ am broadcast -n $LAUNCHER/.TestNotifyReceiver --es kind message >/dev/null; sleep 1
sh_ logcat -c; sh_ am start -n $LAUNCHER/.standby.StandbySettingsActivity >/dev/null; sleep 3
rows=$(sh_ logcat -d -s EtesianStandby:D | grep -o "rows=.*" | tail -1); shot standby_icons_under_clock
echo "       $rows"
check "icons are shown" 'echo "$rows" | grep -q IconsRow'
check "right under the clock, above the lines" 'echo "$rows" | grep -q "TextRow,IconsRow,TextRow"'
sh_ am broadcast -n $LAUNCHER/.TestNotifyReceiver --es kind cancel >/dev/null; sh_ setprop log.tag.EtesianStandby ""
if [ "$cfg0" = null ]; then sh_ settings delete secure etesian_standby >/dev/null; else sh_ "settings put secure etesian_standby '$cfg0'"; fi
home; lock
