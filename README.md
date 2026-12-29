# Second Brain Plugin: AI Memory for Claude Code, Codex and ChatGPT in Obsidian

An open source plugin that gives your AI a **second brain**: a folder of Markdown notes it reads before it answers and updates when something important happens. The notes live in your own **Obsidian vault** and sync through your own **private GitHub repository**.

No server and no database. Your notes stay in your files and your GitHub account, and the AI you use reads them from there.

## What it does

- **Remembers for you.** Decisions, promises, people, meetings and ideas go into the right note, without you saying "save this".
- **Reads before it answers.** On every message it finds the notes that match.
- **Syncs by itself.** It gets new notes at the start of a chat and pushes each change to GitHub.
- **Sets itself up.** Say "set up my second brain": it copies the [second brain template](https://github.com/Fasill/second-brain-template), makes your private repository and adds it to Obsidian.
- **Careful with your data.** It blocks common kinds of passwords and keys, keeps `Private/` on your computer, and never overwrites a note that was changed in two places.

## Where it works

| AI | How it saves | Status |
|---|---|---|
| Claude Code | Changes local files, then commits and pushes | Tested on Linux |
| Codex | Same | Built from the documentation, not tested yet |
| claude.ai | Directly to GitHub, with GitHub's own connector | Not tested yet |
| ChatGPT | Directly to GitHub, if your plan lets it write | Not tested yet |
| No way to write | Says "Not saved" and gives you the note | Tested |

macOS and Windows (Git Bash) are supported by the script but not tested yet. Reports are welcome.

## Install in Claude Code

**You need:** Git (Windows: [Git for Windows](https://git-scm.com/download/win)), the [GitHub CLI](https://cli.github.com) and, if you want it, [Obsidian](https://obsidian.md/download) (open it once, then close it).

1. Sign in to GitHub: `gh auth login --web --git-protocol https`
2. `claude plugin marketplace add https://github.com/Fasill/second-brain-plugin.git`
3. `claude plugin install second-brain@second-brain`
4. Start a new session and say: **"set up my second brain"**. It shows the GitHub account and name first, and asks if they are right.
5. In Obsidian, once: Settings > Community plugins > turn on > Browse > **Git** (`obsidian-git`) > Install > Enable. Notes you type in Obsidian then sync every 5 minutes while it is open.

On a second computer, do the same: it finds the repository you already have. Notes already somewhere in your home folder are found too.

## Install in Codex

1. `codex plugin marketplace add Fasill/second-brain-plugin`, then install `second-brain` under `/plugins`.
2. Open `/hooks` and approve the three hooks. Codex skips them until you do.
3. Start a new session and say: "set up my second brain".
4. Codex may ask before it uses the internet or writes to the notes folder. Allow it for `brain.sh`.

## Use it in claude.ai

The normal "Add from GitHub" button only reads. For saving, add GitHub's own connector:

1. Settings > Connectors > Add > Add custom connector. Address: `https://api.githubcopilot.com/mcp/`. Sign in to GitHub.
2. On your computer, run `scripts/make-web-kit.sh yourname/second-brain` from this repository.
3. Upload `dist/second-brain-skill.zip` as a skill, or paste `dist/instructions.txt` into the instructions of a Project.
4. Turn the GitHub connector on in a chat, and allow saves when it asks.

## Use it in ChatGPT

1. Settings > Plugins > GitHub, and give it only your notes repository.
2. Paste `dist/instructions.txt` into the instructions of a Project.
3. Try one save. OpenAI's help page says the GitHub app only reads, so it may answer "Not saved". Then save from Claude Code, Codex or claude.ai.

## Questions

**Who can see my notes?** People with access to your private GitHub repository, and the AI you use. Never put your notes in a fork of a public repository: forks of public repositories are public.

**What if two AIs change the same note?** Different lines are combined. If the same line changed twice, it stops, keeps both versions and tells you.

**Does it catch every password?** No, only common kinds. Don't put passwords in notes.

**How do I stop it asking to be set up?** Say "not now".

**How do I run the tests?** `bash test/run.sh`. They use a temporary folder only.

## License

MIT
