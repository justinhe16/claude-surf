#!/usr/bin/env bash
# write-status.sh - write .claude-surf-status.json for the Claude Surf dashboard.
#
# This is the one place that knows the shape of the live status file. The surf
# skills (robot-surf and robot-surf-prompt via CORE.md, robot-surf-fan agents,
# solo-surf) call it instead of repeating a heredoc.
#
# Usage:
#   write-status.sh --dir <worktree-dir> --message <text>
#                   [--id-key <ticketId|taskId> --id <value>]
#                   [--status <status>] [--pid <n>] [--dry-run]
#
#   --dir       Worktree directory that gets .claude-surf-status.json (required)
#   --message   Short human-readable status, e.g. "Implementing..." (required)
#   --id-key    Name of the id field: ticketId (Linear ticket) or taskId (prompt task)
#   --id        Value of the id field, e.g. ENG-123
#   --status    Status value (default: active)
#   --pid       Process id to record (default: the calling shell)
#   --dry-run   Print the JSON to stdout and write nothing
#
# Examples:
#   write-status.sh --dir "$WORKTREE_DIR" --id-key ticketId --id ENG-123 --message "Planning..."
#   write-status.sh --dir "$WORKTREE_DIR" --message "Coding..."
set -euo pipefail

# Print the comment block at the top of this file as help text.
usage() {
    awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"
}

die() {
    echo "write-status.sh: $1" >&2
    exit 2
}

# Escape a string for use inside a JSON string literal. Status text is a single
# line, so newlines and tabs become spaces and other control characters are dropped.
# LC_ALL=C makes tr and sed work on bytes, so text that is not valid UTF-8 passes
# through instead of stopping the pipeline.
json_escape() {
    printf '%s' "$1" \
        | LC_ALL=C tr '\n\r\t' '   ' \
        | LC_ALL=C tr -d '\000-\037' \
        | LC_ALL=C sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}

DIR=""
MESSAGE=""
HAVE_MESSAGE=0
ID_KEY=""
ID_VALUE=""
STATUS="active"
PID_VALUE="$PPID"
DRY_RUN=0

while [ $# -gt 0 ]; do
    case "$1" in
        --dir)
            [ $# -ge 2 ] || die "--dir needs a value"
            DIR=$2
            shift 2
            ;;
        --message)
            [ $# -ge 2 ] || die "--message needs a value"
            MESSAGE=$2
            HAVE_MESSAGE=1
            shift 2
            ;;
        --id-key)
            [ $# -ge 2 ] || die "--id-key needs a value"
            ID_KEY=$2
            shift 2
            ;;
        --id)
            [ $# -ge 2 ] || die "--id needs a value"
            ID_VALUE=$2
            shift 2
            ;;
        --status)
            [ $# -ge 2 ] || die "--status needs a value"
            STATUS=$2
            shift 2
            ;;
        --pid)
            [ $# -ge 2 ] || die "--pid needs a value"
            PID_VALUE=$2
            shift 2
            ;;
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            die "unknown argument: $1 (see --help)"
            ;;
    esac
done

[ -n "$DIR" ] || die "--dir is required"
[ "$HAVE_MESSAGE" -eq 1 ] || die "--message is required"

case "$PID_VALUE" in
    ''|*[!0-9]*) die "--pid must be a number, got: $PID_VALUE" ;;
    0?*) die "--pid must not have leading zeros, got: $PID_VALUE" ;;
esac

if [ -n "$ID_KEY" ] || [ -n "$ID_VALUE" ]; then
    if [ -z "$ID_KEY" ] || [ -z "$ID_VALUE" ]; then
        die "--id-key and --id must be given together"
    fi
    case "$ID_KEY" in
        [A-Za-z]*) ;;
        *) die "--id-key must start with a letter, got: $ID_KEY" ;;
    esac
    case "$ID_KEY" in
        *[!A-Za-z0-9_]*) die "--id-key may only contain letters, digits and underscores, got: $ID_KEY" ;;
        status|lastActive|pid|statusMessage) die "--id-key may not be one of the status file's own fields, got: $ID_KEY" ;;
    esac
fi

NOW=$(date -u +"%Y-%m-%dT%H:%M:%SZ")

# Field order matches what the skills have always written:
# status, lastActive, pid, <id key>, statusMessage.
JSON=$(
    printf '{\n'
    printf '  "status": "%s",\n' "$(json_escape "$STATUS")"
    printf '  "lastActive": "%s",\n' "$NOW"
    printf '  "pid": %s,\n' "$PID_VALUE"
    if [ -n "$ID_KEY" ]; then
        printf '  "%s": "%s",\n' "$ID_KEY" "$(json_escape "$ID_VALUE")"
    fi
    printf '  "statusMessage": "%s"\n' "$(json_escape "$MESSAGE")"
    printf '}'
)

if [ "$DRY_RUN" -eq 1 ]; then
    printf '%s\n' "$JSON"
    exit 0
fi

[ -d "$DIR" ] || die "directory does not exist: $DIR"

TARGET="$DIR/.claude-surf-status.json"
TMP="$TARGET.tmp.$$"
trap 'rm -f "$TMP"' EXIT

# Write to a temp file and rename, so the dashboard never reads a half-written file.
printf '%s\n' "$JSON" > "$TMP"
mv -f "$TMP" "$TARGET"
