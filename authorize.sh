#!/bin/bash
set -euo pipefail

account=$(/usr/bin/id -un)
if [[ ! "$account" =~ ^[a-zA-Z_][a-zA-Z0-9_-]*$ ]]; then
    printf '不支持此账户短名称：%s\n' "$account" >&2
    exit 1
fi

case ${1:-} in
    '')
        rule="$account ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1"
        /usr/bin/osascript - "$rule" "/etc/sudoers.d/lidsleep-$account" <<'APPLESCRIPT'
on run argv
    set rule to item 1 of argv
    set commandText to "set -eu; temp=$(/usr/bin/mktemp /etc/sudoers.d/lidsleep.XXXXXXXX); trap '/bin/rm -f \"$temp\"' EXIT; /usr/bin/printf '%s\\n' " & quoted form of rule & " > \"$temp\"; /usr/sbin/visudo -cf \"$temp\"; /usr/sbin/chown root:wheel \"$temp\"; /bin/chmod 0440 \"$temp\"; /bin/mv -f \"$temp\" " & quoted form of (item 2 of argv)
    do shell script commandText with administrator privileges
end run
APPLESCRIPT
        /usr/bin/sudo -n -l /usr/bin/pmset -a disablesleep 0
        /usr/bin/sudo -n -l /usr/bin/pmset -a disablesleep 1
        ;;
    --remove)
        /usr/bin/osascript - "/etc/sudoers.d/lidsleep-$account" <<'APPLESCRIPT'
on run argv
    do shell script "/bin/rm -f " & quoted form of (item 1 of argv) with administrator privileges
end run
APPLESCRIPT
        ;;
    *)
        printf '用法：%s [--remove]\n' "$0" >&2
        exit 2
        ;;
esac
