# Sourced by the phone scripts. If the phone is short of space, a reinstall
# fails and flutter falls back to uninstalling the app, which deletes the
# models in its external files folder (this happened on 5 Dec 2026). Stop first.
need_kb=$((2 * 1024 * 1024))
free_kb=$(adb shell df /data 2>/dev/null | awk 'NR==2{print $4}')
if [ -n "$free_kb" ] && [ "$free_kb" -lt "$need_kb" ] 2>/dev/null; then
  echo "Only $((free_kb / 1024)) MB free on the phone; need 2 GB so the test build installs without an uninstall" \
    "(which would delete the models). Remove a model from the app's files folder first." >&2
  exit 1
fi
