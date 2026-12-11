#!/bin/bash
# ddcutil compat wrapper for otter-bar.
#
# otter-bar 0.13.79 spawns "ddcutil detect --brief --maxtries 1" to enumerate
# DDC/CI displays, but ddcutil 2.2.x rejects a single-value --maxtries (it
# wants a comma-separated list of three) and exits 1 with empty output, so the
# bar ends up seeing zero displays on every machine. This wrapper expands a
# lone --maxtries value into a triple list and passes everything else through
# untouched, so installing it as /usr/local/bin/ddcutil (ahead of /usr/bin on
# the default PATH) repairs enumeration without changing any other behaviour.
new=()
while [ "$#" -gt 0 ]; do
  a="$1"; shift
  if [ "$a" = "--maxtries" ]; then
    if [ "$#" -eq 0 ]; then new+=("$a"); continue; fi
    v="$1"; shift
    case "$v" in
      *,*) new+=("$a" "$v") ;;
      *)   new+=("$a" "$v,1,1") ;;
    esac
    continue
  fi
  new+=("$a")
done
exec /usr/bin/ddcutil "${new[@]}"