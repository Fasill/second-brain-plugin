#!/usr/bin/env bash
# Tests brain.sh against a pretend GitHub (a local bare repository). Touches only a temp folder.
S="$(cd "$(dirname "$0")/.." && pwd)/scripts/brain.sh"; W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
export HOME="$W/home"; mkdir "$HOME"; ok=0; bad=0
t(){ if eval "$2"; then ok=$((ok+1)); echo "ok   $1"; else bad=$((bad+1)); echo "FAIL $1 | $out"; fi; }
git init -q --bare -b main "$W/hub.git"; git clone -q "$W/hub.git" "$W/a" 2>/dev/null; cd "$W/a"; git checkout -qb main 2>/dev/null
printf 'owner=Test\n' > .second-brain; echo MIT > LICENSE; printf 'Private/*\n' > .gitignore; printf 'Log/*.md merge=union\n' > .gitattributes; mkdir Log; echo base > Log/d.md; printf 'one\ntwo\nthree\nfour\nfive\nsix\n' > Now.md
export SECOND_BRAIN_DIR="$W/a"; web(){ (cd "$W/web" && git pull -q && eval "$1" && git add -A && git -c user.name=w -c user.email=w@w commit -qm web && git push -q); }
hub(){ git --git-dir="$W/hub.git" show "main:$1" 2>/dev/null; }
out="$(bash "$S" sync first)"; t "first save reaches GitHub" '[ "$(hub Log/d.md)" = base ]'
git clone -q "$W/hub.git" "$W/web"
echo hi > "My idea.md"; out="$(bash "$S" sync idea)"; t "new note with a space in its name" '[ "$(hub "My idea.md")" = hi ]'
web 'echo fromweb > web.md'; out="$(bash "$S" pull)"; t "web save arrives on the computer" '[ "$(cat web.md)" = fromweb ]'
web 'sed -i.b s/one/ONE/ Now.md; rm Now.md.b'; sed -i.b s/six/SIX/ Now.md; rm Now.md.b; out="$(bash "$S" sync x)"; t "both changed different lines: both kept" 'hub Now.md | grep -q ONE && hub Now.md | grep -q SIX'
web 'echo w >> Log/d.md'; echo l >> Log/d.md; out="$(bash "$S" sync x)"; t "both added to the daily log: both kept" 'hub Log/d.md | grep -q w && hub Log/d.md | grep -q l'
mkdir Private; echo s > Private/x.md; out="$(bash "$S" sync x)"; t "Private stays on the computer" '[ -z "$(hub Private/x.md)" ] && [ -f Private/x.md ]'
echo "ghp_$(printf 'a%.0s' $(seq 36))" > k.md; out="$(bash "$S" sync x)"; t "a key is refused and not shown" '[ -z "$(hub k.md)" ] && echo "$out" | grep -q "k.md" && ! echo "$out" | grep -q ghp_'
out="$(bash "$S" hook-stop)"; t "the hook reports it as valid JSON" 'echo "$out" | python3 -m json.tool >/dev/null'; rm k.md
echo auto > auto.md; out="$(bash "$S" hook-stop)"; t "the hook sends a forgotten note, silently" '[ -z "$out" ] && [ "$(hub auto.md)" = auto ]'
git remote set-url origin "$W/gone.git"; echo off > off.md; out="$(bash "$S" sync x)"; r=$?; t "offline: says not saved, note kept" '[ $r = 1 ] && echo "$out" | grep -q "NOT SAVED" && [ -f off.md ]'
git remote set-url origin "$W/hub.git"; out="$(bash "$S" sync x)"; t "back online: the waiting note goes up" '[ "$(hub off.md)" = off ]'
out="$(bash "$S" hook-start)"; t "session start shows folder and Now" 'echo "$out" | grep -q "Test.s second brain" && echo "$out" | grep -q ONE'
web 'sed -i.b s/three/WEB/ Now.md; rm Now.md.b'; sed -i.b s/three/HERE/ Now.md; rm Now.md.b; out="$(bash "$S" sync x)"; r=$?; t "same line changed twice: stops, both versions kept" '[ $r = 1 ] && grep -q HERE Now.md && hub Now.md | grep -q WEB && ! grep -q "<<<<" Now.md && [ -z "$(git status --porcelain)" ]'
mkdir "$W/other"; git init -q -b main "$W/other"; echo p > "$W/other/p.md"; out="$(SECOND_BRAIN_DIR="$W/other" bash "$S" hook-stop; SECOND_BRAIN_DIR="$W/other" bash "$S" sync x)"; t "a folder without the marker is never touched" '[ -z "$(git -C "$W/other" log --oneline 2>/dev/null)" ]'
cd "$W/a"; git reset -q --hard origin/main 2>/dev/null; mkdir People; echo "Promised the price" > "People/Anna K.md"; bash "$S" sync p >/dev/null
q(){ printf '{"session_id":"x","prompt":"%s","cwd":"/tmp"}' "$1" | bash "$S" hook-prompt; }
out="$(q 'What did I promise \"Anna\" \\ about\nthe price?')"; t "every message: names the matching note, valid JSON" 'echo "$out" | python3 -m json.tool >/dev/null && echo "$out" | grep -q "People/Anna K.md"'
out="$(q 'ok')"; t "every message: short message works, nothing found" 'echo "$out" | python3 -m json.tool >/dev/null && echo "$out" | grep -q "none found"'
web 'echo new > fresh.md'; rm -f .git/brain.pulled; out="$(q hello)"; t "every message: new web notes arrive" '[ -f fresh.md ]'
unset SECOND_BRAIN_DIR; cd "$W"; mkdir -p "$HOME/Documents/work"; git clone -q "$W/hub.git" "$HOME/Documents/work/my notes"
out="$(bash "$S" where)"; t "finds the folder by itself and remembers it" 'echo "$out" | grep -q "work/my notes$" && grep -q "my notes" "$HOME/.second-brain-path"'
mv "$HOME/Documents/work/my notes" "$HOME/moved"; out="$(bash "$S" where)"; t "finds it again after it was moved" 'echo "$out" | grep -q "/moved$"'
rm "$HOME/.second-brain-path"; git clone -q "$W/hub.git" "$HOME/other"; out="$(bash "$S" hook-start)"; t "two found: asks, does not guess" 'echo "$out" | grep -q "More than one" && [ ! -f "$HOME/.second-brain-path" ]'
rm -rf "$HOME/other" "$HOME/moved"; mkdir "$HOME/second-brain"; git init -q "$HOME/second-brain"; echo x > "$HOME/second-brain/x.md"; out="$(bash "$S" hook-start; q hello; bash "$S" hook-stop)"; t "another notes folder without the marker: asks for the link, folder untouched" 'echo "$out" | grep -q "offer to set it up" && [ -n "$(git -C "$HOME/second-brain" status --porcelain)" ]'
# --- first-time setup and Obsidian ---
export BRAIN_TEST=1 BRAIN_NO_OPEN=1; rm -rf "$HOME"; export HOME="$W/h2"; mkdir -p "$HOME/bin"; printf '#!/bin/sh\nexit 1\n' > "$HOME/bin/pgrep"; chmod +x "$HOME/bin/pgrep"; PATH="$HOME/bin:$PATH"
unset APPDATA XDG_CONFIG_HOME; O="$HOME/.config/obsidian/obsidian.json"
out="$(bash "$S" hook-start)"; t "not set up: tells the AI to ask for the link" 'echo "$out" | grep -q "offer to set it up"'
out="$(q hello; bash "$S" hook-stop)"; t "not set up: silent on every message" '[ -z "$out" ]'
bash "$S" not-now >/dev/null; out="$(bash "$S" hook-start)"; t "not now: never asks again" '[ -z "$out" ]'
out="$(BRAIN_TEST= bash "$S" setup 'https://evil.example/a/b')"; r=$?; t "a link that is not GitHub is refused" '[ $r = 1 ] && [ ! -e "$HOME/second-brain" ]'
git init -q --bare -b main "$W/plain.git"; git clone -q "$W/plain.git" "$W/pl" 2>/dev/null; (cd "$W/pl"; git checkout -qb main 2>/dev/null; echo c > c; git add -A; git -c user.name=a -c user.email=a@a commit -qm c; git push -q origin main)
out="$(bash "$S" setup "$W/plain")"; r=$?; t "a normal code repository is refused, nothing left behind" '[ $r = 1 ] && [ -z "$(ls -A "$HOME" | grep -v bin)" ] || { ls -A "$HOME" | grep -q second-brain-off && [ ! -e "$HOME/second-brain" ]; }'
out="$(bash "$S" setup "$W/gone")"; r=$?; t "no access: says how to sign in" '[ $r = 1 ] && echo "$out" | grep -q "gh auth login"'
mkdir "$HOME/second-brain"; echo mine > "$HOME/second-brain/mine"; out="$(bash "$S" setup "$W/hub.git")"; r=$?; t "a folder with other files is left alone" '[ $r = 1 ] && [ "$(ls -A "$HOME/second-brain")" = mine ]'; rm -rf "$HOME/second-brain"
out="$(bash "$S" setup "$W/hub.git")"; r=$?; t "setup copies the notes, says Obsidian is missing" '[ $r = 0 ] && [ -f "$HOME/second-brain/Now.md" ] && echo "$out" | grep -q "obsidian.md/download" && echo "$out" | grep -q "may save there"'
mkdir -p "${O%/*}"; echo '{"vaults":{"abc":{"path":"/old notes","ts":1,"open":true}},"theme":"x"}' > "$O"; out="$(bash "$S" obsidian)"
chk(){ python3 -c "import json,sys;d=json.load(open('$O'));p=[v['path'] for v in d['vaults'].values()];sys.exit(0 if sorted(p)==sorted($1) else 1)"; }
t "Obsidian: added next to the existing vault" 'chk "[\"/old notes\",\"$HOME/second-brain\"]" && grep -q "\"theme\":\"x\"" "$O"'
bash "$S" obsidian >/dev/null; t "Obsidian: a second run adds nothing" 'chk "[\"/old notes\",\"$HOME/second-brain\"]"'
for j in '{}' '{"vaults":{}}' '{"updateDisabled":true}'; do echo "$j" > "$O"; bash "$S" obsidian >/dev/null; t "Obsidian: settings file $j" 'chk "[\"$HOME/second-brain\"]"'; done
printf '#!/bin/sh\nexit 0\n' > "$HOME/bin/pgrep"; echo '{}' > "$O"; out="$(bash "$S" obsidian)"; t "Obsidian open: settings untouched, gives the clicks" '[ "$(cat "$O")" = "{}" ] && echo "$out" | grep -q "Open folder as vault"'
cd "$HOME/second-brain"; echo "password: hunter2222" > z.md; git add -A; git -c user.name=o -c user.email=o@o commit -qm obsidian 2>/dev/null; r=$?; t "a password saved from Obsidian is refused too" '[ $r != 0 ]'; git reset -q; rm z.md
echo "typed in obsidian" > ob.md; git add -A; git -c user.name=o -c user.email=o@o commit -qm obsidian; bash "$S" sync >/dev/null; t "a note typed in Obsidian goes up" '[ "$(hub ob.md)" = "typed in obsidian" ]'
# --- making the person's own repository, with a pretend gh ---
cd "$W"; rm -rf "$HOME"; export HOME="$W/h3" HUB="$W/gh"; mkdir -p "$HOME/bin" "$HUB/mel"; PATH="$HOME/bin:$PATH"; printf '#!/bin/sh\nexit 1\n' > "$HOME/bin/pgrep"
cat > "$HOME/bin/gh" <<'G'
#!/usr/bin/env bash
[ -n "${GH_OUT:-}" ] && exit 1
case "$1 $2" in
 "api user") case "$4" in *id*) echo "7+mel@users.noreply.github.com" ;; *) echo mel ;; esac ;;
 "repo create") echo "$*" >> "$HUB/log"; git init -q --bare -b main "$HUB/$3.git" ;;
 "auth token") echo t ;;
 api*) r="${2#repos/}"; f="${r#*/contents/}"; r="${r%%/contents/*}"; [ -d "$HUB/$r.git" ] || exit 1; case "$2" in */contents/*) git --git-dir="$HUB/$r.git" cat-file -e "main:$f" 2>/dev/null || exit 1 ;; *) echo true ;; esac ;;
esac
G
chmod +x "$HOME/bin/"*; export BRAIN_TEST=1 BRAIN_NO_OPEN=1 BRAIN_TEST_HUB="$HUB" BRAIN_TEMPLATE="$W/hub.git"; hash -r
out="$(GH_OUT=1 bash "$S" create)"; r=$?; t "create, not signed in: says how, no token asked" '[ $r = 1 ] && echo "$out" | grep -q "gh auth login"'
out="$(bash "$S" create)"; t "create first only shows account and name" 'echo "$out" | grep -q "mel/second-brain" && [ ! -e "$HUB/log" ] && [ ! -e "$HOME/second-brain" ]'
out="$(bash "$S" create someoneelse)"; r=$?; t "create for another account is refused" '[ $r = 1 ] && [ ! -e "$HUB/log" ]'
out="$(BRAIN_TEMPLATE="$W/nope" bash "$S" create mel second-brain)"; r=$?; t "no access to the template: says so, makes nothing" '[ $r = 1 ] && echo "$out" | grep -q "could not be copied" && [ ! -e "$HUB/log" ] && [ -z "$(ls -A "$HOME" | grep -v "^bin$")" ]'
out="$(bash "$S" create mel second-brain)"; r=$?; t "create: own private repository with the notes" '[ $r = 0 ] && grep -q -- "--private" "$HUB/log" && git --git-dir="$HUB/mel/second-brain.git" cat-file -e main:Now.md && echo "$out" | grep -q "is private"'
t "create: clean history, own readme, no license, no link to the template" '[ ! -e "$HOME/second-brain/LICENSE" ] && grep -q "My second brain" "$HOME/second-brain/README.md" && [ "$(git -C "$HOME/second-brain" rev-list --count HEAD)" = 1 ] && [ "$(git -C "$HOME/second-brain" remote -v | grep -c hub.git)" = 0 ]'
echo mine > "$HOME/second-brain/mine.md"; bash "$S" sync >/dev/null; t "create: the next save goes to their own repository" 'git --git-dir="$HUB/mel/second-brain.git" cat-file -e main:mine.md && [ -z "$(hub mine.md)" ]'
git init -q --bare "$HUB/mel/other.git"; out="$(bash "$S" create mel other)"; r=$?; t "create: a name used by something else is refused" '[ $r = 1 ] && echo "$out" | grep -q "something else"'
echo "$ok passed, $bad failed"; [ $bad = 0 ]
