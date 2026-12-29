#!/usr/bin/env bash
# high-risk-paths.sh - list the changed files of a pull request that are high-risk.
#
# robot-surf-fan runs this in its merge gate (Step 6a). The fan does not merge a
# pull request that changes a high-risk path: it leaves it open for the owner.
# This is the one place that knows the built-in list and how patterns match.
#
# Usage:
#   high-risk-paths.sh --pr <n> --base-ref <ref>
#   high-risk-paths.sh [--base-ref <ref> | --list-file <file>] < changed-files
#   high-risk-paths.sh --print-defaults
#
#   --pr <n>          Take the changed files of pull request <n> from GitHub with
#                     gh: gh pr diff <n> --name-only, plus the old path of every
#                     renamed file. Needs --base-ref (or --list-file).
#                     Without --pr the changed files are read from stdin, one
#                     path per line. That is the dry run: it asks GitHub nothing.
#   --base-ref <ref>  Read the list from <ref>:.claude/high-risk-paths with git,
#                     for example origin/main. If the file does not exist at
#                     <ref>, the built-in list is used. Pass the default branch
#                     here, never the pull request's own branch.
#   --list-file <f>   Read the list from a plain file instead (for tests).
#   --print-defaults  Print the built-in list and exit.
#
# With neither --base-ref nor --list-file the built-in list is used.
#
# The list has one pattern per line, in a subset of .gitignore syntax:
#   - Blank lines and lines starting with # are skipped. A # after whitespace
#     starts a comment that runs to the end of the line.
#   - * matches within one path segment and ** matches any number of
#     directories, as in **/auth/** or supabase/**. ? matches one character
#     (loosely: never fewer, sometimes more, so that it also fits one non-ASCII
#     character).
#   - A pattern with no slash matches a file or directory of that name at any
#     depth: .env* matches app/.env.local. A trailing slash does not count here.
#   - A pattern with a slash is matched from the repository root.
#   - A pattern that matches a directory covers everything under it, and dir/**
#     also matches an entry named dir itself (a symlink or submodule there). A
#     trailing slash makes the pattern match directories only.
#   - Matching ignores the case of ASCII letters.
#   - A list with no patterns, or with a line that is clearly not one pattern
#     (quoted, a "- " bullet, several patterns joined by commas), is an error:
#     exit 2. To use the built-in list, delete the file.
#   - Not supported: negation (a line starting with ! is skipped with a warning),
#     [classes] and backslash escapes ([ ] and \ match themselves).
#
# The list file itself, .claude/high-risk-paths, is always high-risk, whatever
# the list says: a pull request must not be able to loosen the list and then be
# merged on the strength of that.
#
# Output: one line per high-risk changed file: <path><TAB><pattern that matched>.
# Notes and errors go to stderr.
#
# Exit status:
#   0  no changed file is high-risk
#   1  at least one changed file is high-risk (listed on stdout)
#   2  could not tell: bad usage, gh or git failed, the list could not be read,
#      or no changed files were given. Treat 2 like 1: do not merge.
#
# Examples:
#   high-risk-paths.sh --pr 42 --base-ref origin/main
#   printf '%s\n' src/auth/login.ts README.md | high-risk-paths.sh
set -euo pipefail

# Print the comment block at the top of this file as help text.
usage() {
    awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"
}

die() {
    echo "high-risk-paths.sh: $1" >&2
    exit 2
}

note() {
    echo "high-risk-paths.sh: $1" >&2
}

# The built-in list, used when the repo has no .claude/high-risk-paths.
default_list() {
    cat <<'EOF'
# Database migrations
**/migrations/**
supabase/**

# Auth
**/auth/**

# Payments
**/payments/**
**/billing/**
**/square/**

# CI and deploy config
.github/workflows/**
fly*.toml
vercel.json
Dockerfile*

# Environment files
.env*
EOF
}

LIST_PATH=".claude/high-risk-paths"
PR=""
BASE_REF=""
LIST_FILE=""

while [ $# -gt 0 ]; do
    case "$1" in
        --pr)
            [ $# -ge 2 ] || die "--pr needs a value"
            PR=$2
            shift 2
            ;;
        --base-ref)
            [ $# -ge 2 ] || die "--base-ref needs a value"
            BASE_REF=$2
            shift 2
            ;;
        --list-file)
            [ $# -ge 2 ] || die "--list-file needs a value"
            LIST_FILE=$2
            shift 2
            ;;
        --print-defaults)
            default_list
            exit 0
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

if [ -n "$BASE_REF" ] && [ -n "$LIST_FILE" ]; then
    die "give --base-ref or --list-file, not both"
fi

if [ -n "$PR" ]; then
    case "$PR" in
        ''|*[!0-9]*) die "--pr must be a number, got: $PR" ;;
    esac
    if [ -z "$BASE_REF" ] && [ -z "$LIST_FILE" ]; then
        die "--pr needs --base-ref <default branch ref>, for example origin/main"
    fi
fi

LIST_TMP=$(mktemp)
FILES_TMP=$(mktemp)
OUT_TMP=$(mktemp)
trap 'rm -f "$LIST_TMP" "$FILES_TMP" "$OUT_TMP"' EXIT

# 1. The list.
if [ -n "$LIST_FILE" ]; then
    [ -f "$LIST_FILE" ] || die "list file not found: $LIST_FILE"
    cat "$LIST_FILE" > "$LIST_TMP" || die "could not read $LIST_FILE"
    note "list: $LIST_FILE"
elif [ -n "$BASE_REF" ]; then
    git rev-parse --verify --quiet "$BASE_REF^{commit}" > /dev/null \
        || die "cannot resolve --base-ref $BASE_REF (run git fetch first, inside the repo)"
    # ls-tree prints nothing when the file is not there, and fails when git
    # itself fails, so a git error is never mistaken for "no list file".
    ENTRY=$(git ls-tree --full-tree "$BASE_REF" -- "$LIST_PATH") \
        || die "could not look up $LIST_PATH at $BASE_REF"
    if [ -n "$ENTRY" ]; then
        case "$ENTRY" in
            "100644 blob "*|"100755 blob "*) ;;
            *) die "$LIST_PATH at $BASE_REF is not a regular file" ;;
        esac
        git show "$BASE_REF:$LIST_PATH" > "$LIST_TMP" \
            || die "could not read $LIST_PATH at $BASE_REF"
        note "list: $LIST_PATH at $BASE_REF"
    else
        default_list > "$LIST_TMP"
        note "list: built-in defaults (no $LIST_PATH at $BASE_REF)"
    fi
else
    default_list > "$LIST_TMP"
    note "list: built-in defaults"
fi

# 2. The changed files.
if [ -n "$PR" ]; then
    command -v gh > /dev/null 2>&1 || die "gh is not installed"
    gh pr diff "$PR" --name-only > "$FILES_TMP" \
        || die "gh pr diff $PR --name-only failed"
    # A renamed file shows up above under its new path only. Its old path counts
    # too: moving a file out of a high-risk directory changes that directory.
    gh api --paginate "repos/{owner}/{repo}/pulls/$PR/files" \
        --jq '.[] | .filename, (.previous_filename // empty)' >> "$FILES_TMP" \
        || die "could not list the files of pull request $PR"
else
    if [ -t 0 ]; then
        die "no changed files on stdin (see --help)"
    fi
    cat > "$FILES_TMP"
fi

# 3. Match. awk turns each pattern into a regular expression; bash 3.2 has no
# globstar, and awk behaves the same on macOS and Linux.
AWK_STATUS=0
HRP_LIST="$LIST_TMP" HRP_SELF="$LIST_PATH" LC_ALL=C awk '
function glob_to_re(p,    n, i, c, re) {
    re = ""
    n = length(p)
    i = 1
    while (i <= n) {
        c = substr(p, i, 1)
        if (c == "*") {
            if (substr(p, i, 3) == "**/" && (i == 1 || substr(p, i - 1, 1) == "/")) {
                re = re "(.*/)?"
                i += 3
                continue
            }
            if (substr(p, i, 2) == "**") {
                while (substr(p, i, 1) == "*") {
                    i++
                }
                re = re ".*"
                continue
            }
            re = re "[^/]*"
        } else if (c == "?") {
            re = re "[^/]+"
        } else if (index(".[\\()+{|^$", c) > 0) {
            re = re "\\" c
        } else {
            re = re c
        }
        i++
    }
    return re
}

function bad_line(n, text) {
    print "high-risk-paths.sh: list line " n " is not one pattern: " text > "/dev/stderr"
    print "high-risk-paths.sh: write one pattern per line, with no quotes, bullets or commas" > "/dev/stderr"
    failed = 4
    exit failed
}

BEGIN {
    listfile = ENVIRON["HRP_LIST"]
    self = tolower(ENVIRON["HRP_SELF"])
    np = 0
    nl = 0
    while ((r = (getline line < listfile)) > 0) {
        nl++
        if (nl == 1) {
            sub(/^\357\273\277/, "", line)
        }
        sub(/\r$/, "", line)
        sub(/[ \t]+#.*$/, "", line)
        gsub(/^[ \t]+|[ \t]+$/, "", line)
        if (line == "" || substr(line, 1, 1) == "#") {
            continue
        }
        if (substr(line, 1, 1) == "!") {
            print "high-risk-paths.sh: negation is not supported, skipping: " line > "/dev/stderr"
            continue
        }
        if (line ~ /^- / || line ~ /^".*"$/ || line ~ /^\047.*\047$/ || line ~ /,[ \t]/ || line ~ /,$/) {
            bad_line(nl, line)
        }
        p = tolower(line)
        sub(/^\.\//, "", p)
        dironly = 0
        if (p ~ /\/$/) {
            dironly = 1
            sub(/\/+$/, "", p)
        }
        anchored = (index(p, "/") > 0)
        sub(/^\/+/, "", p)
        while (p ~ /\/\*\*$/) {
            sub(/\/\*\*$/, "", p)
        }
        if (p == "") {
            bad_line(nl, line)
        }
        np++
        pat_raw[np] = line
        pat_re[np] = (anchored ? "^" : "^(.*/)?") glob_to_re(p) (dironly ? "/.*$" : "(/.*)?$")
    }
    if (r < 0) {
        failed = 2
        exit failed
    }
    if (np == 0) {
        print "high-risk-paths.sh: the list has no patterns: add some, or delete the file to use the built-in list" > "/dev/stderr"
        failed = 4
        exit failed
    }
}

{
    path = $0
    sub(/\r$/, "", path)
    sub(/^\.\//, "", path)
    if (path == "") {
        next
    }
    seen++
    if (path in done) {
        next
    }
    done[path] = 1
    lower = tolower(path)
    if (lower == self) {
        printf "%s\t%s\n", path, "(the list file itself)"
        next
    }
    for (k = 1; k <= np; k++) {
        if (lower ~ pat_re[k]) {
            printf "%s\t%s\n", path, pat_raw[k]
            next
        }
    }
}

END {
    if (failed) {
        exit failed
    }
    if (seen == 0) {
        exit 3
    }
}
' "$FILES_TMP" > "$OUT_TMP" || AWK_STATUS=$?

case "$AWK_STATUS" in
    0) ;;
    3) die "no changed files given: an empty list is not a clear result" ;;
    4) die "the high-risk list could not be used (see above)" ;;
    *) die "matching failed (awk exit $AWK_STATUS)" ;;
esac

if [ -s "$OUT_TMP" ]; then
    cat "$OUT_TMP"
    exit 1
fi
exit 0
