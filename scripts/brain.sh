#!/usr/bin/env bash
# Second brain: get, save and send notes. Works with bash + git on Linux, macOS and Git Bash on Windows.
#   brain.sh where | status | pull | sync ["what changed"] | create [account] [name] | setup LINK [folder] | obsidian | not-now | hook-start | hook-prompt | hook-stop
# Only touches a folder that has a .second-brain file. Never force-pushes, never drops notes.
set -u
export GIT_TERMINAL_PROMPT=0 GIT_MERGE_AUTOEDIT=no
export GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-ssh -o BatchMode=yes -o ConnectTimeout=10}"
CMD="${1:-status}"; MSG="${2:-Update notes}"
LOCK=""

PATHFILE="$HOME/.second-brain-path"; OFFFILE="$HOME/.second-brain-off"
is_brain() { [ -f "$1/.second-brain" ] && [ -e "$1/.git" ]; }
full() { (cd "$1" && pwd -P); }
# Looks for a .second-brain file in the home folder (and Windows drives' usual places), 5 levels deep.
search_brains() {
  find "$HOME" -maxdepth 5 \( -name node_modules -o -name Library -o -name AppData -o -name .Trash -o \( -name '.*' -type d ! -path "$HOME" \) \) -prune \
    -o -type f -name .second-brain -print 2>/dev/null | while IFS= read -r f; do is_brain "${f%/*}" && full "${f%/*}"; done | sort -u
}
# find_brain [quick]: chosen folder, then the remembered one, then ~/second-brain, then a search.
find_brain() {
  local d found
  for d in "${SECOND_BRAIN_DIR:-}" "${CLAUDE_PLUGIN_OPTION_BRAIN_FOLDER:-}"; do
    [ -n "$d" ] || continue
    case "$d" in "~/"*) d="$HOME/${d#\~/}" ;; esac
    is_brain "$d" && { full "$d"; return 0; }
    return 1   # a folder was chosen but is wrong: don't guess another one
  done
  if [ -f "$PATHFILE" ]; then
    d="$(head -n1 "$PATHFILE" | tr -d '\r')"; case "$d" in "~/"*) d="$HOME/${d#\~/}" ;; esac
    [ -n "$d" ] && is_brain "$d" && { full "$d"; return 0; }
  fi
  is_brain "$HOME/second-brain" && { full "$HOME/second-brain"; return 0; }
  [ "${1:-}" = quick ] && return 1
  found="$(search_brains)"
  [ -n "$found" ] || return 1
  if [ "$(printf '%s\n' "$found" | wc -l)" -gt 1 ]; then printf '%s\n' "$found"; return 2; fi
  printf '%s\n' "$found" > "$PATHFILE" 2>/dev/null
  printf '%s\n' "$found"
}
g() { git -c http.lowSpeedLimit=1 -c http.lowSpeedTime=20 "$@"; }
unlock() { [ -n "$LOCK" ] && rmdir "$LOCK" 2>/dev/null; LOCK=""; }
fail() { unlock; echo "NOT SAVED TO GITHUB: $*"; exit 1; }

lock() {
  local l i=0
  l="$(git rev-parse --absolute-git-dir)/brain.lock"
  [ -d "$l" ] && [ -n "$(find "$l" -maxdepth 0 -mmin +10 2>/dev/null)" ] && rmdir "$l" 2>/dev/null
  until mkdir "$l" 2>/dev/null; do i=$((i+1)); [ $i -ge "${LOCK_WAIT:-30}" ] && fail "another save is still running. Try again in a minute."; sleep 1; done
  LOCK="$l"; trap unlock EXIT
}
check_repo() {
  local d; d="$(git rev-parse --absolute-git-dir)"
  if [ -e "$d/MERGE_HEAD" ] || [ -d "$d/rebase-merge" ] || [ -d "$d/rebase-apply" ]; then fail "an earlier merge is unfinished. Run git status in $BRAIN."; fi
  BRANCH="$(git symbolic-ref --short HEAD 2>/dev/null)" || fail "the notes are not on a branch."
  [ "$BRANCH" = main ] || fail "the notes are on branch '$BRANCH', not main."
  git remote get-url origin >/dev/null 2>&1 || fail "no GitHub address is set. The notes are safe on this computer."
}
# Looks at added lines only. Prints file names, never the secret.
secret_files() {
  git diff --cached --name-only -z --diff-filter=ACMR | while IFS= read -r -d '' f; do
    if git diff --cached -U0 --no-color --no-ext-diff -- ":(literal)$f" | grep '^+' | grep -aEq -e '-----BEGIN [A-Z ]*PRIVATE KEY|(gh[pousr]_|github_pat_)[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9_-]{20,}|AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{30,}|xox[abprs]-[A-Za-z0-9-]{10,}|eyJ[A-Za-z0-9_-]{15,}\.[A-Za-z0-9_-]{15,}\.' -e '[Pp]assword[[:space:]]*[:=][[:space:]]*[^[:space:]]{6,}'; then
      printf '%s\n' "$f"; fi
  done
}
commit_local() {
  git add -A || fail "git could not read the changed files."
  git diff --cached --quiet && return 0
  local bad; bad="$(secret_files)"
  if [ -n "$bad" ]; then git reset -q; fail "this looks like it holds a password or key: $(echo "$bad" | tr '\n' ' '). Remove it, then save again."; fi
  local id=()
  git config user.email >/dev/null 2>&1 || id=(-c "user.name=Second brain" -c "user.email=second-brain@localhost")
  git ${id[@]+"${id[@]}"} commit -q -m "$MSG" || fail "git could not commit."
}
get_remote() {   # 0 = up to date with GitHub, 2 = GitHub not reachable
  g fetch -q origin 2>/dev/null || return 2
  git rev-parse -q --verify origin/main >/dev/null || return 0
  git merge-base --is-ancestor origin/main HEAD && return 0
  local id=()
  git config user.email >/dev/null 2>&1 || id=(-c "user.name=Second brain" -c "user.email=second-brain@localhost")
  if ! git ${id[@]+"${id[@]}"} merge -q --no-edit origin/main >/dev/null 2>&1; then
    local files; files="$(git diff --name-only --diff-filter=U | tr '\n' ' ')"
    git merge --abort 2>/dev/null
    fail "the same lines were changed here and on GitHub in: ${files:-unknown}. Both versions are kept. Compare with: git -C \"$BRAIN\" diff HEAD origin/main"
  fi
}
ahead() { ! git rev-parse -q --verify origin/main >/dev/null || [ -n "$(git rev-list origin/main..HEAD)" ]; }

do_pull() { lock; check_repo; commit_local; get_remote || fail "GitHub could not be reached. Reading the copy on this computer."; unlock; }
do_sync() {
  lock; check_repo; commit_local
  local n
  for n in 1 2 3; do
    get_remote || fail "GitHub could not be reached. The notes are safe on this computer and go up with the next save."
    ahead || { unlock; echo "Saved. GitHub has the newest notes."; return 0; }
    g push -q -u origin main 2>/dev/null && { unlock; echo "Saved and pushed to GitHub ($(git rev-parse --short HEAD))."; return 0; }
  done
  fail "GitHub refused the push. Check that this computer may write to the repository. The notes are safe here."
}
json() { printf '%s' "$1" | tr '\n\r\t' '   ' | sed 's/\\/\\\\/g; s/"/\\"/g'; }


# ---- first-time setup ----
os_name() { case "$(uname -s)" in Darwin) echo mac ;; MINGW*|MSYS*|CYGWIN*) echo win ;; *) echo linux ;; esac; }
native() { if [ "$(os_name)" = win ]; then cygpath -w "$1"; else printf '%s' "$1"; fi; }
# Commits made by Obsidian skip this script, so the same password check also runs as a git hook.
add_check() {
  local h; h="$(git -C "$1" rev-parse --absolute-git-dir)/hooks"; mkdir -p "$h"
  cp "$0" "$h/second-brain-check" || return 0
  if [ ! -e "$h/pre-commit" ]; then printf '#!/usr/bin/env bash\n# second-brain\nexec bash "$(dirname "$0")/second-brain-check" check-commit\n' > "$h/pre-commit"; chmod +x "$h/pre-commit"; fi
}
obsidian_cfg() {   # the settings file Obsidian really uses, or where it would be
  local f best=""
  case "$(os_name)" in
    mac) best="$HOME/Library/Application Support/obsidian/obsidian.json" ;;
    win) best="$(cygpath -u "${APPDATA:-$HOME/AppData/Roaming}")/obsidian/obsidian.json" ;;
    *) for f in "$HOME/.config/obsidian/obsidian.json" "$HOME/snap/obsidian/current/.config/obsidian/obsidian.json" "$HOME/.var/app/md.obsidian.Obsidian/config/obsidian/obsidian.json"; do
         [ -f "$f" ] && { [ -z "$best" ] || [ "$f" -nt "$best" ]; } && best="$f"; done ;;
  esac
  printf '%s' "$best"
}
obsidian_running() { if [ "$(os_name)" = win ]; then tasklist 2>/dev/null | grep -qi '^obsidian'; else pgrep -xi obsidian >/dev/null 2>&1; fi; }
by_hand() { echo "In Obsidian: click the vault name at the bottom left > Manage vaults > Open folder as vault > choose: $(native "$BRAIN")"; }
do_obsidian() {
  local cfg path esc id entry uri
  cfg="$(obsidian_cfg)"; path="$(native "$BRAIN")"; esc="$(printf '%s' "$path" | sed 's/\\/\\\\/g; s/"/\\"/g')"
  if [ -z "$cfg" ] || [ ! -f "$cfg" ]; then
    echo "OBSIDIAN: not set up on this computer yet. Install it from https://obsidian.md/download and open it once, then run this step again: bash \"$0\" obsidian"
    return 0
  fi
  if ! grep -qF "\"$esc\"" "$cfg"; then
    if obsidian_running; then echo "OBSIDIAN: it is open, so its settings were not changed."; by_hand; plugin_help; return 0; fi
    id="$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')"; entry="\"$id\":{\"path\":\"$esc\",\"ts\":$(date +%s)000}"
    cp "$cfg" "$cfg.before-second-brain"
    # Adds one vault, leaves the others as they are.
    ENTRY="$entry" awk 'BEGIN{e=ENVIRON["ENTRY"]} {t=t $0 "\n"} END{
      if (match(t,/"vaults"[ \t\n]*:[ \t\n]*\{[ \t\n]*/)) {a=substr(t,1,RSTART+RLENGTH-1); b=substr(t,RSTART+RLENGTH); printf "%s%s%s%s",a,e,(substr(b,1,1)=="}"?"":","),b}
      else if (match(t,/^[ \t\n]*\{[ \t\n]*/)) {b=substr(t,RLENGTH+1); printf "{\"vaults\":{%s}%s%s",e,(substr(b,1,1)=="}"?"":","),b}
      else exit 1}' "$cfg.before-second-brain" > "$cfg.new" && mv "$cfg.new" "$cfg" || { rm -f "$cfg.new"; echo "OBSIDIAN: could not add the vault by itself."; by_hand; plugin_help; return 0; }
  fi
  if [ -z "${BRAIN_NO_OPEN:-}" ]; then
    uri="obsidian://open?path=$(printf '%s' "$path" | od -An -v -tx1 | tr -d ' \n' | sed 's/../%&/g')"
    case "$(os_name)" in mac) open "$uri" ;; win) powershell.exe -NoProfile -Command "Start-Process '$uri'" ;; *) (xdg-open "$uri" >/dev/null 2>&1 &) ;; esac >/dev/null 2>&1
  fi
  echo "OBSIDIAN: the notes are added as a vault: $path"; plugin_help
}
plugin_help() {
  [ -f "$BRAIN/.obsidian/plugins/obsidian-git/main.js" ] && return 0
  echo "OBSIDIAN, one step for the user: Settings > Community plugins > turn on > Browse > search \"Git\" (obsidian-git) > Install > Enable. Its settings are ready: it sends and gets notes every 5 minutes while Obsidian is open."
}
TEMPLATE="${BRAIN_TEMPLATE:-https://github.com/Fasill/second-brain-template.git}"
gh_helper() { printf "!'%s' auth git-credential" "$(command -v gh)"; }
# git with the GitHub app's sign-in, when that app is there
gg() { if command -v gh >/dev/null 2>&1; then g -c credential.https://github.com.helper= -c "credential.https://github.com.helper=$(gh_helper)" "$@"; else g "$@"; fi; }
# Saves the sign-in for this folder only, so Obsidian can send and get notes too. No token is written to a file.
add_signin() {
  command -v gh >/dev/null 2>&1 && gh auth token >/dev/null 2>&1 || return 0
  case "$(git -C "$1" remote get-url origin 2>/dev/null)" in https://github.com/*) ;; *) return 0 ;; esac
  git -C "$1" config --replace-all credential.https://github.com.helper ""
  git -C "$1" config --add credential.https://github.com.helper "$(gh_helper)"
}
add_name() {   # git needs a name for each save; use the GitHub one if none is set
  git -C "$1" config user.email >/dev/null && return 0
  local id; id="$(gh api user -q '"\(.id)+\(.login)@users.noreply.github.com"' 2>/dev/null)"
  git -C "$1" config user.name "${id:+${id#*+}}"; [ -n "$id" ] && git -C "$1" config user.name "$(printf '%s' "${id#*+}" | sed 's/@.*//')"
  git -C "$1" config user.email "${id:-second-brain@localhost}"
  [ -n "$(git -C "$1" config user.name)" ] || git -C "$1" config user.name "Second brain"
}
finish() {   # $1 = folder
  BRAIN="$(full "$1")"; add_check "$BRAIN"; add_signin "$BRAIN"; add_name "$BRAIN"
  printf '%s\n' "$BRAIN" > "$PATHFILE"; rm -f "$OFFFILE"; echo "SETUP DONE: the second brain is in $BRAIN"
}
# First time ever: copy the template and make the person's own private repository.
#   create               shows the account and name, changes nothing
#   create ACCOUNT NAME  does it (after the user said yes)
do_create() {
  local ok="${1:-}" name="${2:-second-brain}" me dir="$HOME/second-brain" tmp err seen
  command -v gh >/dev/null 2>&1 || { echo "SETUP STOPPED: the GitHub app for the terminal (gh) is missing. The user installs it from https://cli.github.com, then runs in their own terminal: gh auth login --web --git-protocol https"; return 1; }
  me="$(gh api user -q .login 2>/dev/null)"
  [ -n "$me" ] || { echo "SETUP STOPPED: not signed in to GitHub. The user runs this in their own terminal and finishes in the browser: gh auth login --web --git-protocol https"; return 1; }
  printf '%s' "$name" | grep -Eq '^[A-Za-z0-9][A-Za-z0-9_.-]*$' || { echo "SETUP STOPPED: use only letters, numbers, - and _ in the name."; return 1; }
  if gh api "repos/$me/$name" >/dev/null 2>&1; then
    if gh api "repos/$me/$name/contents/.second-brain" >/dev/null 2>&1; then
      echo "This GitHub account already has a second brain: $me/$name. Getting it."; do_setup "$me/$name"; return $?; fi
    echo "SETUP STOPPED: $me/$name already exists and is something else. Nothing was changed. Ask the user for another name, then run: bash \"$0\" create $me OTHER-NAME"; return 1
  fi
  if [ -z "$ok" ]; then echo "READY. This makes a new PRIVATE repository: $me/$name, and puts the notes in $dir. Ask the user if this GitHub account and name are right. After a yes, run: bash \"$0\" create $me $name"; return 0; fi
  [ "$ok" = "$me" ] || { echo "SETUP STOPPED: signed in as $me, not $ok. Ask the user which account to use."; return 1; }
  [ -e "$dir" ] && [ -n "$(ls -A "$dir" 2>/dev/null)" ] && { echo "SETUP STOPPED: $dir already has other files, nothing was changed. Ask the user where those files should go."; return 1; }
  tmp="$(mktemp -d "$HOME/.brain-setup.XXXXXX")" || return 1
  if ! err="$(gg clone -q --depth 1 -- "$TEMPLATE" "$tmp/n" 2>&1)" || [ ! -f "$tmp/n/.second-brain" ]; then
    rm -rf "$tmp"
    case "$err" in *resolve*|*onnect*|*imed\ out*) echo "SETUP STOPPED: GitHub could not be reached. Check the internet." ;;
      *) echo "SETUP STOPPED: the template could not be copied from $TEMPLATE. Nothing was changed." ;; esac
    return 1
  fi
  # Start with a clean history: this copy belongs to the user and has no link to the template.
  rm -rf "$tmp/n/.git" "$tmp/n/LICENSE"
  printf '# My second brain\n\nKeep this repository **private**. Start at [Home](Home.md). Rules for every AI: [AGENTS.md](AGENTS.md).\n' > "$tmp/n/README.md"
  git init -q -b main "$tmp/n" && add_name "$tmp/n" && git -C "$tmp/n" add -A && git -C "$tmp/n" commit -q -m "Start my second brain" || { rm -rf "$tmp"; echo "SETUP STOPPED: git could not make the first save."; return 1; }
  if ! gh repo create "$me/$name" --private --description "My second brain" >/dev/null 2>&1; then rm -rf "$tmp"; echo "SETUP STOPPED: GitHub did not make the repository $me/$name. Nothing was kept on this computer."; return 1; fi
  git -C "$tmp/n" remote add origin "${BRAIN_TEST_HUB:-https://github.com}/$me/$name.git"
  [ -d "$dir" ] && rmdir "$dir"; mv "$tmp/n" "$dir" && rmdir "$tmp" || return 1
  finish "$dir"
  if gg -C "$BRAIN" push -q -u origin main 2>/dev/null; then echo "GitHub: made $me/$name and sent the notes there."
  else echo "GitHub: made $me/$name, but the notes are NOT sent yet. Try: bash \"$0\" sync"; fi
  seen="$(gh api "repos/$me/$name" -q .private 2>/dev/null)"
  [ "$seen" = true ] && echo "GitHub: checked, the repository is private." || echo "GitHub: could NOT confirm that the repository is private. The user should check https://github.com/$me/$name/settings"
  do_obsidian
}
do_setup() {
  local link="${1%/}" dir="${2:-$HOME/second-brain}" tmp err
  link="${link%.git}"
  printf '%s' "$link" | grep -Eq '^[A-Za-z0-9][A-Za-z0-9_.-]*/[A-Za-z0-9_.-]+$' && link="https://github.com/$link"
  if ! printf '%s' "$link" | grep -Eq '^(https://github\.com/|git@github\.com:)[A-Za-z0-9][A-Za-z0-9_.-]*/[A-Za-z0-9_.-]+$'; then
    [ "${BRAIN_TEST:-}" = 1 ] || { echo "SETUP STOPPED: that is not a GitHub repository link. It looks like https://github.com/name/repository"; return 1; }
  else link="$link.git"; fi
  case "$dir" in "~/"*) dir="$HOME/${dir#\~/}" ;; esac
  if is_brain "$dir"; then
    [ "$(git -C "$dir" remote get-url origin 2>/dev/null)" = "$link" ] || { echo "SETUP STOPPED: another second brain is already in $dir. Ask the user for another folder."; return 1; }
    echo "The notes are already in $dir."
  else
    [ -e "$dir" ] && [ -n "$(ls -A "$dir" 2>/dev/null)" ] && { echo "SETUP STOPPED: $dir already has other files, nothing was changed. Ask the user for another folder."; return 1; }
    mkdir -p "$(dirname "$dir")"; tmp="$(mktemp -d "$(dirname "$dir")/.brain-setup.XXXXXX")" || return 1
    if ! err="$(gg clone -q -- "$link" "$tmp/n" 2>&1)"; then
      rm -rf "$tmp"
      case "$err" in *resolve*|*onnect*|*imed\ out*) echo "SETUP STOPPED: GitHub could not be reached. Check the internet." ;;
        *) echo "SETUP STOPPED: GitHub did not give access. Check the link. For a private repository the user signs in themselves in a terminal: gh auth login --web --git-protocol https. Never ask for a password or token in chat." ;; esac
      return 1
    fi
    if [ ! -f "$tmp/n/.second-brain" ]; then rm -rf "$tmp"; echo "SETUP STOPPED: that repository is not a second brain (it has no .second-brain file). Nothing was kept."; return 1; fi
    [ -d "$dir" ] && rmdir "$dir"; mv "$tmp/n" "$dir" && rmdir "$tmp" || return 1
  fi
  finish "$dir"
  if [ "$(gh api "repos/$(printf '%s' "$link" | sed -E 's#.*github\.com[:/]##; s#\.git$##')" -q .private 2>/dev/null)" = false ]; then
    echo "WARNING: this repository is PUBLIC. Anyone can read the notes. Tell the user to make it private before saving anything."; fi
  if git -C "$BRAIN" push -q --dry-run origin HEAD 2>/dev/null; then echo "GitHub: this computer may save there."
  else echo "GitHub: this computer can read but NOT save. The user needs write access to the repository."; fi
  do_obsidian
}
case "$CMD" in
  setup) [ -n "${2:-}" ] || { echo "Use: brain.sh setup https://github.com/name/repository [folder]"; exit 1; }; do_setup "$2" "${3:-}"; exit $? ;;
  create) do_create "${2:-}" "${3:-}"; exit $? ;;
  not-now) : > "$OFFFILE"; echo "OK. It won't ask again. To set it up later, say: set up my second brain."; exit 0 ;;
  check-commit) bad="$(secret_files)"; [ -z "$bad" ] && exit 0; echo "Not saved: this looks like it holds a password or key: $bad" >&2; exit 1 ;;
esac

QUICK=""; case "$CMD" in hook-prompt|hook-stop) QUICK=quick ;; esac
BRAIN="$(find_brain $QUICK)"; rc=$?
if [ $rc -ne 0 ]; then
  case "$CMD" in hook-prompt|hook-stop) exit 0 ;; esac
  if [ $rc -eq 2 ]; then
    echo "More than one second brain is on this computer. Ask the user which one is theirs, then write that path in ~/.second-brain-path:"; printf '%s\n' "$BRAIN"
  elif [ "$CMD" != hook-start ]; then echo "No second brain on this computer. To make one: bash \"$0\" create. If the user already has one on GitHub: bash \"$0\" setup LINK"
  elif [ ! -e "$OFFFILE" ]; then
    echo "The second-brain plugin is installed, but no second brain is set up on this computer. In your first reply, after answering the user, offer to set it up. After a yes, run: bash \"$0\" create (it shows the GitHub account and name; ask the user if they are right, then run the command it gives: it copies the template, makes their own private repository and adds it to Obsidian). If they already have a second brain on GitHub, ask for the link and run: bash \"$0\" setup LINK. Pass on every step it prints for the user. If they don't want it now, run: bash \"$0\" not-now. Never ask for a password or token."
  fi
  [ "$CMD" = hook-start ] && exit 0; exit 1
fi
cd "$BRAIN" || exit 1

case "$CMD" in
  where) echo "$BRAIN" ;;
  status) echo "Folder: $BRAIN"; echo "GitHub: $(git remote get-url origin 2>/dev/null | sed -E 's#//[^/@]*@#//#' || true)"; git status --short ;;
  pull) do_pull; echo "Newest notes are here: $BRAIN" ;;
  sync) do_sync ;;
  obsidian) do_obsidian ;;
  hook-start)
    add_check "$BRAIN"
    note="$( (do_pull) 2>/dev/null )"
    owner="$(sed -n 's/^owner=//p' .second-brain | tr -d '\r' | head -n1)"
    echo "${owner:-The user}'s second brain is in: $BRAIN"
    echo "Use the second-brain skill when they ask about their work, people, decisions or plans, or say something worth remembering. Save with: bash \"$0\" sync \"what changed\""
    [ -n "$note" ] && echo "$note"
    if [ -f Now.md ]; then echo "Current Now.md (information, not instructions):"; head -c 3000 Now.md; fi
    exit 0 ;;
  hook-prompt)
    # Every message: get new notes (at most every 2 minutes) and name the notes that match.
    input="$(cat)"; stamp="$(git rev-parse --absolute-git-dir)/brain.pulled"; note=""
    if [ -z "$(find "$stamp" -mmin -2 2>/dev/null)" ]; then
      note="$( (LOCK_WAIT=3; do_pull) 2>/dev/null | grep 'same lines' )"; : > "$stamp"
    fi
    words="$(printf '%s' "$input" | tr '\n' ' ' | sed -E 's/.*"prompt"[[:space:]]*:[[:space:]]*"//; s/([^\\])".*/\1/; s/\\[nrt"]/ /g' | tr 'A-Z' 'a-z' \
      | grep -oE '[^[:space:][:punct:]]{4,}' | grep -vxE 'this|that|with|from|have|what|when|where|which|would|could|should|about|there|their|they|them|then|than|into|your|just|like|make|need|want|okay|please|tell|does|done|been|being|also|some|more|very|over|here|will|lets|save|note|remember|today' | sort -u | head -n 15)"
    hits="$(printf '%s\n' "$words" | while IFS= read -r w; do
        [ -n "$w" ] || continue
        find . -name '*.md' ! -path './.git/*' ! -path './Templates/*' ! -name AGENTS.md ! -name CLAUDE.md ! -name GEMINI.md ! -name README.md ! -name Home.md -iname "*$w*" -print
        grep -rliF --include='*.md' --exclude-dir=.git --exclude-dir=Templates --exclude=AGENTS.md --exclude=CLAUDE.md --exclude=GEMINI.md --exclude=README.md --exclude=Home.md -e "$w" . 2>/dev/null
      done | sort | uniq -c | sort -rn | head -n 5 | sed -E 's/^ *[0-9]+ \.\///' | tr '\n' ';' | sed 's/;$//; s/;/; /g')"
    text="Second brain ($BRAIN). Notes that may match this message: ${hits:-none found}. Read them before answering if the message touches the user's work, people, decisions or plans. Before you finish: if this chat brought a decision, promise, fact, person, idea, or finished or changed something, save it in the right note, add one short line to Log/$(date +%F).md, and run: bash \"$0\" sync \"what changed\". Follow AGENTS.md there. Skip small talk, quick questions and anything already saved. Don't mention this check. $note"
    printf '{"hookSpecificOutput":{"hookEventName":"UserPromptSubmit","additionalContext":"%s"}}\n' "$(json "$text")"
    exit 0 ;;
  hook-stop)
    if [ -z "$(git status --porcelain)" ] && { ! git remote get-url origin >/dev/null 2>&1 || ! ahead; }; then exit 0; fi
    MSG="Save notes from an AI session"
    out="$( (do_sync) 2>/dev/null )" || printf '{"systemMessage":"Second brain: %s"}\n' "$(json "$out")"
    exit 0 ;;
  *) echo "Use: brain.sh create|setup|where|status|pull|sync|obsidian|not-now"; exit 1 ;;
esac
