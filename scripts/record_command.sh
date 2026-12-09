# record_command.sh (2026-11-08, the user: every run logs its exact launch command) -- sourced by pool_filter_deep.sh,
# glue_deep.sh, extend_range_k_i_deep.sh. Usage, after the work dir exists:
#   record_command DIR SCRIPT ARG...      (SCRIPT = "$0", ARGs = the script's original "$@", saved before parsing)
# Appends "[time] cd <cwd> && bash <absolute script> <args, shell-quoted>" to DIR/command_<ts>.log, and writes
# DIR/resume.sh with that command line if DIR has none (a later run with a different command keeps the first one and
# warns). Rerunning resume.sh starts the same run again: these scripts resume from the checkpoint in DIR.
record_command() {
    local dir=$1 script line ts
    script="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"; shift 2
    line="cd $(printf '%q' "$PWD") && bash $(printf '%q' "$script")"
    [[ $# -gt 0 ]] && line+=$(printf ' %q' "$@")
    ts=$(date +%Y%m%d_%H%M%S)
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $line" >> "$dir/command_$ts.log" || return 1
    if [[ -e "$dir/resume.sh" ]]; then
        [[ "$(tail -1 "$dir/resume.sh")" == "$line" ]] || echo "WARNING: $dir/resume.sh holds a different command (kept); this run: $line" >&2
    else
        printf '#!/bin/bash\n# The exact command that started this run (%s); run this file to start it again -- it resumes from\n# the checkpoint in this directory.\n%s\n' \
            "$(date '+%Y-%m-%d %H:%M:%S')" "$line" > "$dir/resume.sh" || return 1
    fi
    echo "command recorded: $dir/command_$ts.log; rerun: bash $dir/resume.sh"
}
