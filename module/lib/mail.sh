#!/system/bin/sh
# PianoMax • Copyright (C) 2026 ylx9000 • PolyForm Noncommercial 1.0.0
# Called only from the explicit email button. Never send mail or upload data.
pm_mail_start() {
    _result=$(am start --user current "$@" 2>&1) || return 1
    case "$_result" in *Error:*|*Exception*|*"unable to resolve"*) return 1 ;; esac
}

pm_mail_uri() {
    # Match the exact file in the primary Downloads folder, not just its name.
    case "$1" in /sdcard/Download/*|/storage/emulated/0/Download/*) ;; *) return 1 ;; esac
    _name=${1##*/}
    case "$_name" in *[!A-Za-z0-9_.-]*|'') return 1 ;; esac
    _size=$(stat -c %s "$1" 2>/dev/null) || return 1
    pm_num "$_size" || return 1
    _tries=0
    while [ "$_tries" -lt 4 ]; do
        _row=$(content query --uri content://media/external/file --projection _id \
            --where "_data='/storage/emulated/0/Download/$_name' AND _size=$_size" 2>/dev/null)
        _id=$(printf '%s' "$_row" | sed -nE 's/^[[:space:]]*Row: 0 _id=([0-9]+)[[:space:]]*$/\1/p')
        if [ "$_id" != "$_row" ] && pm_num "$_id"; then
            printf 'content://media/external/file/%s\n' "$_id"
            return 0
        fi
        _tries=$((_tries+1))
        sleep 0.25
    done
    return 1
}

pm_mail_encode() {
    # Encode UTF-8 bytes with the unreserved ASCII set left intact.
    LC_ALL=C od -An -v -tu1 | LC_ALL=C awk '{
        for (i=1;i<=NF;i++) {
            n=$i+0
            if ((n>=48 && n<=57) || (n>=65 && n<=90) || (n>=97 && n<=122) ||
                n==45 || n==46 || n==95 || n==126) printf "%c",n
            else printf "%%%02X",n
        }
    }'
}

pm_mail_log() (
    _to=fd123666@outlook.com
    _ver=$(sed -n 's/^version=//p' "$PM_DIR/module.prop" | head -n 1)
    _subject="PianoMax $_ver"
    _path=""
    # Take the body from the private module log before the export adds its own event.
    # Bound the size of the encoded intent and discard a partial UTF-8 line.
    _text=$(pm_redact_log 2>/dev/null < "$PM_LOG" | tail -c 24001 | LC_ALL=C awk '
        { rows[NR]=$0; size+=length($0)+1 }
        END { if(size>24000) print "[Recent entries only]"
              for(i=(size>24000?2:1);i<=NR;i++) print rows[i] }')
    [ -n "$_text" ] || _text="[No recent log entries]"
    _body=$(printf '%s\n%s\n\n%s' "$_subject" "$(getprop ro.product.device)" "$_text")
    if _out=$(pm_export_log_txt); then
        case "$_out" in ok:*) _path=${_out#ok:} ;; esac
    fi
    # Only give the URI to an email app, never a generic text handler.
    _component=$(cmd package resolve-activity --brief --user current -a android.intent.action.SENDTO \
        -d "mailto:$_to" 2>/dev/null | tail -n 1)
    _pkg=${_component%%/*}
    case "$_pkg" in ''|android|*[!a-zA-Z0-9._]*) _pkg="" ;; esac
    if [ -n "$_pkg" ] && [ "$_component" != "$_pkg" ] && _uri=$(pm_mail_uri "$_path") &&
       pm_mail_start -a android.intent.action.SEND -p "$_pkg" -t text/plain --grant-read-uri-permission \
            --esa android.intent.extra.EMAIL "$_to" --es android.intent.extra.SUBJECT "$_subject" \
            --es android.intent.extra.TEXT "$_body" --eu android.intent.extra.STREAM "$_uri"; then
        printf 'attached:%s\n' "$_path"
        exit 0
    fi
    # Some clients only read mailto fields, others only read Intent extras.
    # Keep recent complete lines. Even fully escaped text stays under 6 KiB.
    _short=$(printf '%s\n' "$_text" | tail -c 1801 | LC_ALL=C awk '
        { rows[NR]=$0; size+=length($0)+1 }
        END { if(size>1800) print "[Recent entries only]"
              for(i=(size>1800?2:1);i<=NR;i++) print rows[i] }')
    _body=$(printf '%s\n%s\n\n%s' "$_subject" "$(getprop ro.product.device)" "$_short")
    _title=$(printf '%s' "$_subject" | pm_mail_encode)
    _encoded=$(printf '%s' "$_body" | pm_mail_encode)
    if [ -n "$_encoded" ] && pm_mail_start -a android.intent.action.SENDTO \
        -d "mailto:$_to?subject=$_title&body=$_encoded" \
        --es android.intent.extra.SUBJECT "$_subject" --es android.intent.extra.TEXT "$_body"; then
        printf 'inline:%s\n' "$_path"
        exit 0
    fi
    printf 'unavailable:%s\n' "$_path"
    exit 1
)
