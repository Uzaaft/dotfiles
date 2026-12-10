# jws NAME opens a Rex session in jj workspace NAME, adding it as REPO@NAME when
# missing; switching to it needs Remote Control on in Rex.app's settings.
# jwsr forgets the current workspace, deletes it, and closes its sessions.
if (( $+commands[rex] )); then
  source <(rex completion zsh)

  jws() {
    if (( $# != 1 )); then
      print -u2 'Usage: jws NAME'
      return 1
    fi
    local session
    session=$(rex do open_workspace "name=$1" "cwd=$PWD" --json | jq -er .session_id) || return
    rex do session.select session_id="$session" > /dev/null
  }

  jwsr() {
    if (( $# )); then
      print -u2 'Usage: jwsr (from inside a workspace)'
      return 1
    fi

    local dir main_root
    dir=$(jj workspace root) || return
    main_root=$(jj workspace root --name default) || return
    if [[ "${dir:A}" == "${main_root:A}" ]]; then
      print -u2 'Refusing to remove the default workspace'
      return 1
    fi

    # Same label as project_label in rex/init.lua.
    local label="${dir:h:t}/${dir:t}"
    [[ "$label" == *@* ]] && label="${label%%@*} [${label#*@}]"

    local -a sessions
    sessions=(${(f)"$(rex ls --json | jq -r --arg label "$label" \
      '.sessions[] | select(.label == $label) | .session_id')"}) || return

    # forget snapshots the working copy first, so its commit stays in the repo.
    jj workspace forget || return
    builtin cd "$main_root" || return
    rm -rf -- "$dir" || return
    print -r -- "Removed $dir (its changes stay in the repo)"
    (( ${#sessions} )) || return 0

    # Close the caller last so its terminal survives the other closures.
    sessions=("${(@)sessions:#${REX_SESSION:-}}" "${(@M)sessions:#${REX_SESSION:-}}")
    rex kill "${sessions[@]}"
  }
fi
