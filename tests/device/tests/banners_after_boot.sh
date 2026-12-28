# After a start of the phone nothing keeps the notification banners switched off: an incoming call and every message
# show over the app that is open. (The setup wizard's process, which our boot receiver starts, did: v0.11.0 to v0.13.0.)
off=$(sh_ dumpsys statusbar | grep -o 'what1=0x[0-9A-Fa-f]* .*pkg=[^ ]*' | while read -r what _ pkg; do
  [ $(( ${what#what1=} & 0x40000 )) -ne 0 ] && echo "${pkg#pkg=}"; done)
check "nobody has switched notification alerts off (${off:-nobody})" '[ -z "$off" ]'
