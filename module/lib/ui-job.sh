#!/system/bin/sh
# PianoMax WebUI job dispatch. Short bridge calls only, no eval, private per-boot results.
umask 077
base=/dev/.pianomax-ui
dir=${0%/*}
case "$1" in
  start)
    shift
    [ -d "$base" ] || mkdir -m 700 "$base" 2>/dev/null || [ -d "$base" ] || exit 1
    job=$(mktemp -d "$base/job.XXXXXXXX") || exit 1
    nohup /system/bin/sh "$0" work "${job##*/}" "$@" </dev/null >/dev/null 2>&1 &
    echo "${job##*/}"
    exit 0 ;;
  work|poll)
    case "$2" in *[!a-zA-Z0-9.]*|*..*) exit 2 ;; job.????????) ;; *) exit 2 ;; esac
    job="$base/$2"
    [ -d "$job" ] || exit 3 ;;
  *) exit 2 ;;
esac
if [ "$1" = poll ]; then
    if [ ! -s "$job/done" ]; then echo pending; exit 0; fi
    cat "$job/done" "$job/out" || exit 4
    rm -f "$job/done" "$job/out"
    rmdir "$job"
    exit 0
fi
shift 2
# Clear abandoned results from previous page visits, never touch running jobs.
for donefile in "$base"/job.????????/done; do
    [ -f "$donefile" ] || continue
    read -r uptime rest </proc/uptime
    read -r rc then < "$donefile" || continue
    case "$then" in ''|*[!0-9]*) continue ;; esac
    if [ $((${uptime%.*} - then)) -gt 300 ]; then
        rm -f "$donefile" "${donefile%/*}/out"
        rmdir "${donefile%/*}"
    fi
done
run_job() {
    case "$1" in
      profile) /system/bin/sh "$dir/../profile.sh" "$2" ;;
      control) shift; /system/bin/sh "$dir/../webroot/control.sh" "$@" ;;
      *) echo err:bad_command; return 2 ;;
    esac
}
# Android cmd passes its stdout fd to Binder. Services can write a pipe,
# but not the private result file. Preserve the worker status separately.
{
    run_job "$@"
    rc=$?
    read -r uptime rest </proc/uptime
    printf '%s %s\n' "$rc" "${uptime%.*}" > "$job/rc"
} | cat > "$job/out" || exit 4
mv "$job/rc" "$job/done"
