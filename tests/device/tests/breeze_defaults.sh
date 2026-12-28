# Back is an action on a gesture hook (none by default); Breeze is off unless chosen; the toolbar's side strip is gone.
P=/data/data/$LAUNCHER/shared_prefs/com.bompotis.etesian.launcher_preferences.xml
check "no back gesture setting left over" '! grep -q "BACK_GESTURE" ~/android/lineage/packages/apps/EtesianLauncher/app/src/main/java/com/bompotis/etesian/launcher/Prefs.kt'
check "no toolbar side strip" '[ "$(sh_ settings get secure etesian_toolbar_mode)" != 1 ]'
check "launcher did not crash" '! crashed $LAUNCHER'
