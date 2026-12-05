#!/usr/bin/env bash
# AMH — instructive pre-execution command guard (P13).
#
# Checks a shell command against the harness's hard rails BEFORE it runs and blocks
# with a reason that names the rule and the correct alternative, so the agent
# self-corrects in one step instead of fighting a mute prefix-matched denial.
#
# This is the TOP layer of three. Beneath it: the agent's static permission deny
# rules, and (server-side) branch protection + secret-scanning push protection. Those
# layers bind actors that never load this script.
#
# The SAME script has a second entry point that is not driven by the agent at all:
# `--pre-push` reads git's pre-push stdin and judges each ref (see the pre-push rail
# below). Git invokes it through `.git/hooks/pre-push`, so it binds whatever agent — or
# none — is driving the shell, closing the hole this script's hook mode leaves open for
# an agent whose harness runs no pre-execution hook. It is a guardrail, not a boundary:
# `--no-verify` skips it, and it sees git-CLI pushes only, never a push made through a
# forge API. The command rail denies the common spellings of that skip (see THE PRE-PUSH
# RAIL'S OFF SWITCHES below), but only for an agent whose harness runs it. NEITHER rail
# carries a branch-prefix check (AMH ledger row DA022).
#
# Design rules this guard is bound by — each one paid for in false positives:
#   * Judge only the LEADING command of each simple-command segment, with quoting
#     respected. Text that merely CONTAINS a forbidden command — a commit message, a
#     doc heredoc, this script's own CLI — must never trip it.
#   * Target agent MISTAKES, not evasion. Quoting and prefix tricks are accepted
#     misses; the layers beneath catch those.
#   * Fail OPEN on malformed input. A guard that bricks every command gets disabled,
#     not fixed. Read that as written: it is about YOUR command being odd, and it is not
#     a licence for THIS SCRIPT to report a clean read of something it never read. When
#     the parser hands back no words for text that plainly has some, nothing was judged,
#     and an unjudged command is blocked with a reason naming the defect — see
#     `parse_produced_nothing` and AMH ledger row DC002. The two states used to share one
#     exit path, and eighteen shipped fixtures went red on stock macOS Bash 3.2 and green
#     again on a re-run at the same commit before anyone could tell them apart.
#
# WHAT THIS GUARD DOES NOT CATCH — the consolidated list, so no one has to reconstruct
# it from the per-scanner notes below and no one mistakes this script for a vault. Each
# scanner still carries its own `Accepted miss:` note at the point it applies; this block
# is the index, and it is deliberately exhaustive about the categories rather than about
# every spelling inside them:
#
#   * SECRET-FILE NAMES ARE A LIST TOO. The block tier fires on `.env` and its path forms,
#     `/proc/*/environ`, the OpenSSH private keys `id_rsa`, `id_dsa`, `id_ecdsa`,
#     `id_ed25519` and the `_sk` variants, and the credential stores that tools keep at a
#     fixed path — `.git-credentials`, `.netrc` and `_netrc` anywhere; `.aws/credentials`,
#     `.config/gh/hosts.yml`, `.config/git/credentials`, `.docker/config.json`,
#     `.kube/config`, `.config/gcloud/application_default_credentials.json` and
#     `.cargo/credentials[.toml]` under any directory; and `.npmrc` in a home directory only
#     (`names_credential_store` says why each is shaped as it is) — nothing else. Two commands
#     that print a stored credential by design are in the same tier: `gh auth token` (and
#     `gh auth status -t`), and `git credential fill` (and a helper's `get`). A key stored
#     under any other name (`deploy_key`, `id_rsa.bak`, `~/.ssh/work`) is not recognised, nor
#     a store its tool's environment variable moved, nor a project-level `.npmrc` even when
#     it holds a token, and neither are the other private-key containers (`.p12`, `.pfx`,
#     `.jks`, `.keystore`): they carry no name convention this scanner could read. `.pem` and `.key` are handled one tier down,
#     as a one-time advisory rather than a block, because both are CONTAINER extensions
#     rather than secret markers — `fullchain.pem`, `cert.pem` and a CA bundle are public
#     by design, and a block reason claiming they expose credential values would be false
#     about the commonest file bearing the extension.
#   * INTERPRETERS. The secret-file scanners recognise a file read through an enumerated
#     list of reader commands (`cat`, `grep`, `awk`, `wc`, `md5sum` and about thirty more)
#     or a `<` redirection. One-time advisories now block the first command text that names
#     `.env`, `.pem` or `.key`, but after that speed bump the list is still a list, not a
#     category: `python3 -c "open('.env')"`, `perl -e`, `node -e`, `ruby -e` and every
#     other interpreter NOT on it reach the file unjudged. This remains the widest hole
#     and it is structural —
#     enumerating interpreters would not close it, since each has unbounded ways to spell
#     a read. Note the shape of the miss for a listed one: `awk '{print}' .env` is blocked
#     because `awk` leads the segment, while `awk 'BEGIN{while((getline<".env")>0)print}'`
#     hides the read inside the program text and is not.
#   * INTERPRETER DELETIONS GET AN ADVISORY, AND ONLY AN ADVISORY. It fires when THREE things
#     hold: the segment's leading command is an enumerated interpreter (`python`, `python2`,
#     `python3`, `node`, `nodejs`, `ruby`, `perl`, `deno`, `bun`, `php`); the segment carries
#     INLINE program text (`-c`, `-e`, `-E`, `-r`, `-p`, `--eval`, `--print`, or an
#     `--eval=`/`--print=` spelling); and THAT ARGUMENT — not the segment, not the operands —
#     names an enumerated deletion call (`rmtree`, `remove_tree`, `removedirs`, `rm_rf`,
#     `rmSync`, `rmdirSync`, `rimraf`, `remove_dir_all`, `unlink`, `os.remove`) followed by an
#     opening parenthesis. The command is then stopped once and the rerun proceeds, rearmed per
#     command text. Every one of those three is a LIST. The first two are what keep this tier
#     compatible with the first design rule above — program text in a commit message, a doc
#     heredoc or a grep pattern is not judged, and fixtures pin all four — and the parenthesis is
#     what keeps `unlink_count`, `help(os.unlink)` and a file named `test_unlink.py` out of it.
#     Accepted misses in exchange, on top of the obvious ones: a paren-less call
#     (`FileUtils.rm_rf "path"`), and a call spelled through an alias or built at run time. It
#     sees no script file (`python3 cleanup.py`), no test suite (`pytest` — the shape the
#     incident that earned this actually ran), no heredoc body, nothing behind `bash -c`, and no
#     language or spelling off the lists, `os.system("rm -rf /")` first among them. A broader advisory
#     over interpreter WRITES was declined once for blocking ordinary work while missing every
#     other language (AMH ledger row DC007); this one is narrower by construction and says in
#     its own text that it read a word, not a program (AMH ledger row DD019).
#   * WRAPPERS — but read which ones. `check_segment` STRIPS a set of transparent prefixes
#     and judges what follows, so `sudo cat .env`, `nohup cat .env`, `nice`, `time`,
#     `command`, `builtin`, `exec` and `env FOO=1 cat .env` ARE blocked. `env` is the one
#     with an option list, and it is read the way POSIX defines it: given a utility to run
#     it is a prefix, given none it PRINTS the environment and is blocked on its own
#     account — so `env`, `env -i`, `env -0`, `env FOO=1` and `env -u FOO` are dumps while
#     `env -u FOO cmd` and `env -i cmd` are prefixes whose `cmd` is judged — by the secret and
#     push rails only: the destructive and interpreter rails stop at any `env` option, so
#     `env -i rm -rf /` reaches neither the denial nor the advisory. Three shapes of
#     that option walk are worth naming because they are the honest edges rather than the
#     rule: `env -S 'cat .env'` and `--split-string=` hide the utility inside a string this
#     guard cannot split, so they get past exactly as `bash -c` does; `env -u` and the other
#     missing-argument spellings are usage errors that run nothing and fail OPEN; and the
#     options that take a SEPARATE argument are a LIST, not a category — `-u`, `-C`, `-P`,
#     `-a` and long-option abbreviations of `--unset`, `--chdir` and `--argv0`. An option
#     outside it is read as a flag, so an `env` implementation with one this list does not
#     model would have `env -X VALUE cat .env` judge `VALUE` and miss the read. What gets
#     past is otherwise every wrapper outside that set: `xargs cat .env`, `timeout 5 cat .env`,
#     `ssh host cat .env`, `bash -c 'cat .env'`, and any shell function or alias standing in
#     for the command. `xargs` is that kind of miss for these rails only: the destructive rail
#     reads through it (the destructive bullet below says how far). Do not read this bullet as
#     "wrappers defeat the guard" — several do
#     not, and deleting the strip loop because a comment said it was useless would remove
#     real coverage the self-test asserts. The command word and each of those prefixes are
#     judged by the name bash looks up: a path (`/usr/bin/env`, `/usr/bin/sudo`), one leading
#     backslash (`\rm`, the alias bypass) and one more after the path (`/bin/\rm`) are folded
#     away. A backslash elsewhere in the word (`r\m`) is not, and that command gets past every
#     rail but the text-only `.env` advisory — it is evasion, not a mistake. A Windows `.exe`
#     suffix, which Git Bash runs as the bare name, is folded too, in any case, and a name
#     carrying it is lowered whole (`RM.EXE` is `rm`); a backslashed Windows path keeps both,
#     for the `cmd` and PowerShell arms that read it. Not folded: the same name with no
#     suffix in another case (`RM`, `Printenv`), which a case-insensitive Windows filesystem
#     also finds, and the other runnable suffixes (`.com`, `.bat`, `.cmd`).
#   * RESERVED WORDS ARE READ AS PREFIXES. `if`, `then`, `else`, `elif`, `while`, `until`, `do`
#     and `!` leading a segment are skipped like the wrappers above, so the command after one
#     is judged by every rail — `if true; then git push --force origin main; fi` and
#     `while true; do printenv; done` are blocked, and a deletion in a `for` body reaches the
#     destructive rail. They are skipped in COMMAND position only, so `echo then printenv`
#     stays prose; a quoted `'if'`, which bash runs as a command of that name, is skipped too,
#     in the safe direction. Not read: `coproc printenv` still hides its command.
#     `{ ...; }`, `( ... )` and `case` arms were already read, because the segment splitter
#     breaks on them (AMH ledger row DD042).
#   * CONSTRUCTED AND ENCODED COMMANDS. `eval`, base64/hex payloads decoded at runtime,
#     and any command assembled from variables are text at scan time, not commands.
#   * A COMMAND SUBSTITUTION INSIDE DOUBLE QUOTES RUNS, AND NO WALKER LOOKS IN. Bash executes
#     `echo "$(git push --force origin main)"`, and every scanner here treats the whole
#     `"…"` as quoted text, so that push is ALLOWED where the unquoted `echo $(…)` is denied.
#     Named here rather than fixed because closing it means the walkers recursing into `$(`
#     while still treating ordinary quoted prose as data, which is a bigger change than the
#     backslash rule beside it and belongs to whoever takes it (AMH ledger row DC028).
#   * HEREDOCS AND LONG LINES. `cmd <<EOF` hides its body until the delimiter, and the
#     window-based scanners give up past `CHAR_LOOKAHEAD` characters — a variable name or
#     redirection target longer than the window is not classified. A body ENDS where bash ends
#     it: every operator on a line opens a body, read in order; the terminator matches the
#     whole line, `<<-` stripping tabs only; and an unquoted body joins a backslash-newline
#     before the comparison (AMH ledger row DD057). A body still open when the command ends is
#     REFUSED, with its own reason, though bash runs it with a warning: the guard judged nothing
#     after the line that opened it (AMH ledger row DD058). A body STARTS where bash starts it:
#     one stack of open contexts runs across the whole command, and a body starts at the next
#     newline that is a token at its operator's level — the command line, a `$(…)`, a backtick
#     substitution — so a continuation, a newline inside a quote, `${…}`, arithmetic, `$[…]` or
#     a substitution opened after the operator does not start it: `cat <<EOF \⏎&& printenv`,
#     `cat <<EOF "x⏎y"; printenv` and `echo <<EOF $(printf x⏎); printenv` are judged. Quotes
#     nest inside `"$(…)"` as bash nests them, so the commit-message heredoc opens its body and
#     a `<<` in the message opens none. The delimiter word gets bash's quote removal, wherever
#     its quotes sit (`<<E"O"F`, `<<'E'OF` and `<<$'EOF'` wait for `EOF`, `<<''` for an empty
#     line). Inside `$(…)` a body also ends at `EOF)`, the rest of that line is code, and a
#     substitution that closes with a body still waiting hands it to the next newline; a
#     backtick substitution's closing backtick ends every body read inside it that is still
#     waiting, and a comment inside one ends at that backtick (AMH ledger row DD059). Known misreads left: a word this guard cannot spell — an escape inside `$'…'`,
#     which bash translates, or a backtick or `$(` inside the word — is refused rather than
#     read. A `<<` inside a comment, under the first comment reading, opens a body bash never
#     opens: refused when no later line matches, hidden up to the line that does. An unquoted
#     digit-led word (`cat <<8`) is read as a shift's operand and opens nothing, so its body is
#     judged as commands, where a quote in it can hide the line after the terminator. A `)`
#     that ends a `case` pattern inside `$(…)` closes the substitution early. And an accurate
#     body hands the walkers text they misread exactly as they misread it without a heredoc —
#     a quote inside `"$(…)"` (the bullet above) or inside backticks — so a command the guard
#     used to refuse only through a misread body can now pass.
#   * COMMENTS ARE READ TWICE, AND THE STRICTER VERDICT WINS. A command with a `#` in it is
#     judged once with its comments as text, as before, and once with each comment inert, its
#     quotes deleted, so `echo a # don't⏎printenv` is refused (see COMMENT_READING). Neither
#     reading drops a comment, so its text is judged as it always was, and a quote no longer
#     hides any of it: `echo a # ; printenv` and `echo a # " < id_rsa` are refused. Where the
#     walkers misread the quotes around a `#` — they do not nest the quotes inside `"$(…)"` —
#     the inert reading can refuse prose bash only echoes:
#     `echo "$(printf "fix #1")" "; printenv "`. What neither reading catches is what the
#     first already let through: a comment inside `"$(…)"`, where no walker looks (the `"$(…)"`
#     bullet above). The second reading costs a second run of every rail on any command whose
#     comments, outside heredoc bodies, hold a quote: measured on one host, 3.2s became 7.9s
#     for 32 KB of such lines, against a hook timeout of ten (AMH ledger row DD056).
#   * A QUOTE INSIDE BACKTICKS. Bash ends a backtick substitution at the first unescaped
#     backtick, quotes or not; every walker here reads a `'` inside one as opening a string, so
#     `` echo `echo 'x`; printenv `` passes.
#   * POWERSHELL IS READ BY ITS OWN READER, AND A SHORTER ONE. A PowerShell tool payload, the
#     Gemini CLI's `run_shell_command` on a Windows host (see `host_shell`), and the
#     text behind `powershell -Command` or `pwsh -c` from bash go to the PowerShell arm, which
#     judges `Remove-Item` and its aliases and `cmd /c` deletions itself and hands every other
#     statement to the bash rails re-quoted word for word. Antigravity's `run_command` on a
#     Windows host takes the Gemini CLI's route. PowerShell's own readers and dumps
#     (`Get-Content .env`, `Get-ChildItem env:`), `.NET` deletions, `Invoke-Expression`, a `.ps1`
#     file, `-EncodedCommand` and a `$(...)` inside a string are NOT read; the arm's own comment
#     is the full list. It runs only where the hook's own bash does — a Windows host with Git
#     Bash — and nothing has yet observed it firing on one.
#   * WHAT NO SCANNER LOOKS AT AT ALL. Container and service inspect output
#     (`docker inspect` and friends) is prose-only policy: no guard sees it, and none is
#     proposed, because it would block ordinary use to catch a shape the harness does not
#     run. The identity rules are likewise prose here — an identity not yet committed is
#     not on disk to check.
#   * THE DESTRUCTIVE RAIL IS A VERB LIST, and a short one: `rm -r -f`, `git clean -f -d`,
#     `git rm -r -f`, the tree-mutating git verbs `worktree add|remove|move`,
#     `reset --hard`, `checkout|switch --force`, `restore`, and `cmd.exe`'s `rd|rmdir /s` and
#     `del|erase /s` behind `cmd /c` or `/k` (see `cmd_inner_deletion` for that arm's misses,
#     a `.bat` file first among them). Anything else that empties a
#     path reaches the filesystem unadvised — `mv` over a target, `truncate`, `dd`, `find
#     -delete`, `find -exec rm -rf {} +`, `shred`, a `>` redirection, and every one of these
#     run through an interpreter — though an interpreter handed a deletion INLINE now gets its
#     own one-time advisory, the tier described two bullets down; it is a word in a command line, not a
#     reading of the program. Two further limits INSIDE the list: the git verbs added after
#     `git clean` are armed only when the target is unknown at scan time (see
#     `operands_unknown_target`), so a fully literal `git reset --hard origin/main` is
#     deliberately silent; and `git checkout -- "$f"` carries no force flag and is not
#     recognised at all. The rail is a speed bump on the shapes an agent actually
#     mistypes, never an inventory of ways to lose a file.
#     BEHIND `xargs` EVERY VERB ABOVE IS JUDGED, and always as a target unknown at scan time,
#     because `xargs` adds operands from its input when it runs: `… | xargs rm -rf` and
#     `xargs -0 git rm -r -f` get the one-time advisory, keyed on a digest of the whole
#     command text so a different pipeline rearms it, and a literal operand written after
#     the verb is still judged, so `xargs rm -rf ~` is denied like `rm -rf ~` (AMH ledger row
#     DD062). Its options are skipped by a LIST, GNU's and BSD's together (see the `xargs` arm
#     in `is_destructive_segment`); `gxargs` is read as `xargs`. Not read: a prefix that arm
#     does not peel on EITHER side of `xargs` — `timeout`, `bash -c`, a prefix carrying
#     options (`env -i`, `nice -n 5`, `xargs sudo -u root rm -rf`) — `xargs sh -c 'rm -rf "$@"'`,
#     which is `sh -c` again, the interpreter tier's inline-program advisory, which does not look
#     behind `xargs`, and `parallel`, which is not `xargs`.
#     ONE TARGET LIST INSIDE IT IS NOT A SPEED BUMP. An `rm -r -f`, a `git clean -f -d` or a
#     `cmd /c` recursive deletion whose operand names the filesystem root, a home directory, or
#     a directory holding home directories is blocked every time and never clears on a rerun —
#     and on a Windows drive the same list is the drive's root (`C:\`, `C:/`, `\\?\C:\`,
#     `/c/`, `/mnt/c`, `/cygdrive/c`), a bare drive letter, `Users` and `Users\<name>`. For git
#     the operand is read where it LANDS: a pathspec joins the directory `-C` moved into, so `git -C "$HOME"
#     clean -fd -- build` is `$HOME/build` and gets the ordinary advisory, while the same `-C`
#     with no pathspec, with `.` or with a glob such as `*/`, or a `--work-tree` naming home,
#     is the home directory and is denied; a `--git-dir` is never the target (see
#     `record_destructive_targets`). A glob that matches EVERY entry of a listed directory, or
#     every hidden one, is that directory — `/*`, `~/?*`, `~/.*`, `~/.?*`, `/[!.]*` — and one
#     that matches only some keeps the advisory (`~/.c*`, `/[a-m]*`, `~/??`); a brace expansion
#     is judged as each word it expands to, within the bounds `names_catastrophic_target` names,
#     so `~/{,.cache}` is denied and `~/{.cache,.npm}` is advised (AMH ledger row DD044). That and ONE spelling are the only permanent denials this
#     guard issues: a recursive `cmd.exe` deletion whose text carries `\"` nested quotes, denied
#     whatever its path because the path written is not the path `cmd.exe` receives (AMH ledger
#     row DD038). The target list is affordable exactly because it is
#     tiny: no unit of work inside a repository deletes those paths, so the false-positive
#     budget the rest of this tier spends carefully is not spent here at all.
#     `names_catastrophic_target` holds the TARGET list; it does not hold the verb list, and the
#     difference is load-bearing — the git verbs added after `git clean` are armed only when
#     their target is UNKNOWN at scan time, so `git rm -r -f /` and `git worktree remove /`
#     reach this function never and are silent (both are fixtured as allowed, and git refuses a
#     path outside the repository anyway).
#     Read what it does NOT reach, because a cleared path is not a safe one: `.` and `..`, any
#     parent of the work tree, `/etc` and the rest of the system directories (one of this
#     file's own fixtures deletes `/etc` and expects the ordinary one-time advisory), an operand
#     whose glob is not anchored (`rm -rf *` names a directory this guard cannot see, and
#     folding it to the root would deny the commonest deletion there is), a path this guard
#     cannot expand — `"$R"` holding `/` is still just a variable here — and EVERY ONE OF THESE
#     BEHIND A SHELL STRING OR AN INTERPRETER. Read that last one literally, because the obvious
#     reading is too narrow: `bash -c 'rm -rf /'` and `sh -c` are silent here exactly as
#     `python3 -c` is, for the reason the WRAPPERS bullet above already gives, and a harness that
#     wraps every command in `bash -lc` gets no verdict from this list at all. It stops the
#     literal spelling of the accident; the interpreter half of the reported incident it was
#     built from went straight past it (AMH ledger row DD018).
#     One configuration is worth knowing before it surprises someone: where `HOME` IS the work
#     tree — some containers set them equal — deleting the work tree is deleting a home
#     directory, so it is denied here with no override. That is the rail behaving as specified
#     rather than an exception, and the move is to delete the contents, not the directory.
#   * ITS DATA-PLANE TIER IS A SHORTER VERB LIST AND A WEAKER CLAIM. `supabase db reset`,
#     `prisma migrate reset`, `prisma db push --accept-data-loss|--force-reset`, `rails`/`rake`
#     `db:drop|db:reset|db:schema:load`, `dropdb`, and `psql -c` whose statement STARTS with
#     `DROP DATABASE`, `DROP SCHEMA` or `TRUNCATE` (every `-c` on the line is read, bundled
#     spellings like `-Atc` included; a statement that merely NAMES one of those verbs —
#     `SELECT * FROM truncate_log` — is a read and is not advised). Then `drizzle-kit push` and
#     its three dialect spellings, any `prisma migrate` subcommand carrying
#     `--shadow-database-url` (prisma RESETS whatever that flag names before replaying), and a
#     PACKAGE SCRIPT whose NAME is one of a short list (`db:push`, `db:reset`, `db:drop`,
#     `db:wipe`, `db:schema:load`, `migrate:reset`, `migrate:fresh` and a few more). Reached
#     through a bare invocation or one package runner: `npx`, `pnpx`, `bunx`, and
#     `npm`/`pnpm`/`yarn`/`bun` optionally followed by `exec`, `dlx`, `run`, `run-script` or
#     `x`. That strip runs before the whole dispatch, so it also widens the FILESYSTEM arms —
#     `npx rm -rf x` is now advised where it used to be a command called `npx`.
#     THE SCRIPT ARM JUDGES A NAME, WHICH IS WEAKER THAN EVERYTHING ABOVE IT AND IS NOT HIDDEN.
#     `npm run db:push` is the command the most widely reported incident of this kind actually
#     ran, and what it runs lives in the package manifest, which no scanner here opens (AMH
#     ledger row DB027). So the name is evidence and nothing else: a harmless `db:push` is
#     advised anyway, and a script that drops the database under a name like `seed`, `setup` or
#     `bootstrap` is invisible — as is a Makefile target, a justfile recipe, and every other
#     name outside the list. The advisory says this in its own text rather than letting a
#     cleared prompt read as a judgement about the script, and it says it for any kind reached
#     through `run`/`run-script`, not just the ones on the name list: `npm run dropdb` gets the
#     same disclosure, because the guard read a script name there too.
#     WHAT IS STILL OUTSIDE, and why: `alembic downgrade base`, `manage.py flush`, `redis-cli
#     flushall`, `mysql -e`, `mongosh --eval` and `drizzle-kit drop` are not advised. They were
#     kept out when a verb entered this tier only on a public report of it destroying data, and
#     a web search for such reports returned none (AMH ledger row DC027). That bar no longer
#     gates this guard (AMH ledger row DD074): a verb now enters once what it destroys is shown
#     and what ordinary work it would newly advise is measured, and no change has done that for
#     these yet. Their absence is unmeasured, not a finding that they are safe.
#     `psql -f script.sql` and a migration run from application code stay out for the older
#     reason — the verb is not in the command text at all. And one reported shape is outside any
#     list a command scanner could hold: the PocketOS wipe was a `curl` GraphQL call carrying a
#     token the agent found in an unrelated file, which is the forge/API surface the state file
#     tracks separately. The forge/API rail below closes the command shapes it can actually
#     parse: `gh api`, direct forge API URLs passed to `curl`, their explicit methods, and
#     inline GraphQL mutation documents. It cannot see mutations initiated inside application
#     code, an opaque script, an alias, a shell string such as `bash -c`, or an external UI.
#     Those remain a server-side problem: use least-privilege tokens, protected environments,
#     required approvals, and credentials separate from destructive administration.
#     THE LIMIT THAT MATTERS MOST IS NOT THE LIST. This tier cannot tell production from local
#     and never will: the target is not in the command, it is in a linked project, a config
#     file resolved from the working directory, or `$DATABASE_URL`, and the two invocations are
#     byte-identical. So it buys exactly one thing — the command stops once and the advisory
#     asks which database this resolves to. It is not a confirmation that the answer was
#     right, it does not know whether the agent looked, and a `--local` flag in the command
#     text is a claim rather than a fact. Read a cleared advisory as "this was made
#     deliberate", never as "this was made safe".
#     TWO SMALLER LIMITS, both fail-open and both LISTS rather than categories. The options
#     whose value is a separate word are enumerated (`-h`, `-p`, `-U`, `--host`, `--workdir`,
#     `-p`/`--package` on a runner, and about a dozen more); an option outside that list has
#     its value read as an operand, which is how `dropdb -U prod scratch` and `dropdb -U
#     scratch prod` once shared one signature. And because a consumed value is not recorded,
#     the same database name on two different HOSTS is one signature and one advisory — the
#     advisory's question, not its bookkeeping, is what covers that.
#   * THE PUSH RAIL READS THE PUSH, NOT THE BRANCH NAME. It denies the default branch in each
#     of the three spellings git resolves to it (`main`, `heads/main`, `refs/heads/main`, on
#     either side of a colon), force, deletion, an explicit `refs/tags/` push, exactly two
#     unresolvable destinations (`HEAD` and `@`), and a second ref. Every one of those is a
#     fact of the command standing in front of it. Force and deletion are read inside a
#     short-flag cluster the way git reads one (`-uf`, `-qd`), with `-o` taking the rest of
#     its cluster or the next word as its value. A long option is read by unique prefix, as
#     git reads it: `--del` is `--delete`, `--force-w` is `--force-with-lease`, `--mir`, `--al`
#     and `--b` are `--mirror`, `--all` and `--branches`, and the value of `--repo`,
#     `--recurse-submodules`, `--receive-pack`, `--exec` and `--push-option`, however
#     shortened, is never read as the remote. A prefix git calls ambiguous and refuses
#     (`--d`, `--forc`) is denied as the option it could name (AMH ledger row DD054). Every
#     word after `--` or `--end-of-options` is read as a refspec, as git reads it.
#     It does NOT check that the branch sits under `BRANCH_PREFIX`: the harness assigns
#     session branch names the repository may not itself prefix, so a namespace rail rejects
#     the very branches it exists to protect (AMH P13, AMH ledger row DA022) — and this one
#     did, blocking a correctly assigned branch.
#     Read the loss that bought, because the namespace test had been stopping these as a side
#     effect of stopping everything unfamiliar, and nothing stops them here now:
#       - ONE explicitly named off-convention ref. `git push -u origin work` is allowed, and
#         that is a real incident from a real session — the naming rule that forbids it is
#         prose the agent is bound by, not a rail.
#       - A tag named without the `refs/` prefix. `git push origin v1` and `git push origin
#         tags/v1` both reach `refs/tags/v1`, and both are indistinguishable from a branch
#         push at scan time, so only the explicit `refs/tags/v1` is judged. Widening to
#         `tags/*` would deny a branch legitimately named `tags/…` — the same mistake as the
#         namespace test, one directory down. The `--pre-push` rail below does NOT share this
#         miss: git resolves the ref before handing it over, so every spelling arrives there
#         as `refs/tags/…`.
#       - Malformed refspecs (`''`, `x:y:z`, `session/x:`, `refs/heads/HEAD`) fail open, the
#         direction every rail here fails.
#     The trade was made knowingly: a rail that cannot tell an assigned name from an invented
#     one blocks both, and the two-item unresolvable list is the honest size of what this
#     scanner can decide rather than a claim to cover the category.
#   * THE PRE-PUSH RAIL'S OFF SWITCHES ARE READ ON THE COMMAND LINE ONLY. Denied: `git push
#     --no-verify`; a `core.hooksPath` override on a push (`-c`, `--config-env` in either
#     spelling, any case); and `git config` SETTING `core.hooksPath` in any scope, which
#     switches the rail off for every later push. Reading or unsetting the key passes. An
#     agent once used `--no-verify` across six consecutive commits against explicit
#     instructions, and retrying a refused push with its check off is the respelling AMH
#     forbids (AMH ledger row DD048). `--no-verify` shortened to a prefix git accepts
#     (`--no-veri`) is denied with it, as the push rail reads every long option. Not read,
#     and passing: the `GIT_CONFIG_COUNT`/`GIT_CONFIG_KEY_n` and `GIT_CONFIG_PARAMETERS` environment, an
#     `include.path`, `git config --edit`, or a hand edit of a config file; a tool that sets
#     the key itself (a hook manager's install step); and `git commit --no-verify`, which
#     skips no AMH rail because AMH installs no pre-commit hook. Removing or disabling the
#     hook file is the next bullet.
#   * THE HOOK FILE ITSELF GETS A ONE-TIME ADVISORY, NEVER A DENIAL. `rm`, `mv` or `chmod`
#     naming `.git/hooks/pre-push` — or `.git/hooks`, or an entry there a glob would match it
#     with (`.git/hooks/*`), case folded — is stopped once per command text, as is
#     `Remove-Item`, `Move-Item`, `Rename-Item`, an alias of them, or `chmod` in PowerShell. An advisory,
#     because the owner may legitimately replace or chain the hook, and the bootstrap writes a
#     missing one again; the text says which of the three outcomes does NOT come back. Reported
#     incident: an agent rewrote the hook that guarded it, to weaken it — a Claude Code hook,
#     not this file, so this rail rests on the class (AMH ledger row DD051). Not read, and
#     passing: any other way to reach the file — `cp`, `ln`, `tee`, `truncate`, a `>`
#     redirect, an interpreter, a `..` component, `hooks/pre-push` from inside `.git`, a path built by
#     `$(git rev-parse --git-path hooks)` or a variable — and any hook directory named by
#     `core.hooksPath`. The file-editing tools are the adapter's to deny, not this script's.
#   * THE SUBAGENT RAIL SEES ONE SPAWN, NEVER THE FLEET. `--pre-task` fires per spawn and holds
#     no view of what is already running, so it cannot tell a second spawn beside a live first
#     from a second after the first finished — it advises every spawn and records the ones that
#     proceeded, which is a COUNT and a rate, never an overlap. Nothing here reads that record,
#     and a count is not a measurement of whether the rule was honoured. It also exists only
#     where the host matches hooks on tool NAME: an agent whose harness has no such matcher has
#     no subagent rail at all, exactly as an agent with no pre-execution hook has no command
#     rail, and neither state is detectable from inside this script.
#
# None of this is a defect list. This guard exists to make the honest mistake expensive
# and instructive; the deny rails beneath it add the spellings a prefix matcher can
# express, and the rules in the constitution bind the agent whether or not any script can
# see the shape it chose. Treat a green run as "no mistake this scanner recognises", never
# as "this command is safe".
#
# MACHINE MODE (`--machine`, given as the FIRST argument) is this same script installed once for
# a whole machine — in Claude Code, from the user-level settings file — so that a session in a
# project that does not use AMH still meets the rails whose damage no project contains. A
# deletion destroys the machine's disk, not the project's tree: the reported Windows drive wipes
# ran in scratch directories and took whole drives with them. And a credential an agent prints is
# the user's, whatever repository printed it (AMH ledger row DD063). It keeps three things:
#   * the destructive rail's TWO PERMANENT verdicts — a deletion aimed at the target list
#     (`names_catastrophic_target`), and a recursive `cmd.exe` deletion carrying `\"` nested
#     quotes — and nothing else of that rail. An ordinary deletion, the git verbs on an unknown
#     target, the data-plane tier and the `xargs` advisory all pass without a word;
#   * the credential block tier whole: secret-file reads and copies through the reader list and
#     `<` redirections, environment dumps, a credential-shaped variable echoed, `source .env`,
#     `gh auth token` and `git credential fill`;
#   * the refusals that say the guard did not manage to read the command — a heredoc that never
#     closes, a parse that produced nothing — because a command it could not read may hold
#     either of the above.
# It DROPS everything that encodes AMH's own process, which a project chooses and a machine does
# not: the push rails (default branch, force, tags, deletion, an implicit or second ref), the
# pre-push rail's off switches, the forge/API rail, every one-time advisory (`.env`, `.pem` and
# `.key` mentions, deletions, interpreter deletions, the hook file) and the ladder warning. It
# reads NO `amh.conf`: the copy sits beside no project, and sourcing whatever file sits beside it
# would run another file's code in every session on the machine. Dropping the advisories is also
# what keeps one copy from leaking between projects: their state files are keyed by this
# script's own location and the command's text, never by project, so a single shared copy would
# let a rerun in one project clear the same command in every other. Machine mode writes no state
# file at all. Its verdicts are a SUBSET of the project guard's at the same version, so where both
# run — an AMH repository on a machine with the user-level hook — it repeats a refusal the
# project guard already gave and adds none. At different versions the two can disagree, which is
# the price of a copy no ladder checks: nothing inside a repository can see a user-level hook.
# Read what it does NOT change. It is still this guard, with every miss listed above (`bash -c`,
# interpreters, script files, `Start-Process`, `Invoke-Expression`, `.NET` deletions), and a host
# mode that skips settings hooks skips a user-level one too: Claude Code's `--safe-mode` and
# `--bare` skip every settings hook, and `--restricted` ignores the user settings file, though not
# managed settings. It is a speed bump on two mistakes in every project, not containment; a container, a
# VM, or an account that cannot write the disk, is containment.
#
# Usage:
#   command-guard.sh                  read a hook payload (JSON) on stdin
#   command-guard.sh --command 'CMD'  check one command directly
#   command-guard.sh --powershell 'CMD'  check one PowerShell command directly
#   command-guard.sh --machine        read a hook payload in machine mode (see MACHINE MODE)
#   command-guard.sh --machine --command 'CMD'     (or --powershell 'CMD') check one in machine mode
#   command-guard.sh --pre-push       read git's pre-push stdin and judge each ref
#   command-guard.sh --pre-task       one-time advisory before a subagent spawn
#   command-guard.sh --self-test      blocked + allowed fixture matrix, split across AMH_JOBS
#                                     workers (default: online cores; AMH_JOBS=1 is serial)
#   command-guard.sh --advisory-report  destructive advisories fired but never re-attempted
#   command-guard.sh --spawn-report     count of subagent spawns that proceeded past the advisory
#
# Exit codes: 0 = allowed (or fail-open; warnings may print on stderr), 2 = blocked (reason on stderr).
# One exception, in hook mode only: an Antigravity payload is answered on stdout and always exits
# 0, `{"decision":"deny","reason":…}` when blocked and `{"decision":"allow"}` otherwise, because
# that host documents a JSON decision and no exit code (see `hook_deny` and AMH ledger row DD113).
#
# Shipped by the Agentic Maintenance Harness. Repo-agnostic: do not edit locally.
#
# On `AMH ledger row DNNN` references below: they point at the HARNESS's ledger, which
# explains why this script is shaped the way it is. They are deliberately NOT written as
# `D-NNN` citations, because a citation is a promise that the ID resolves — and in your
# repository it never can, since those rows are ours and cannot appear in your ledger.
# Written as citations they made the ladder's citation guard fail on a repo its owner had
# not yet touched, for rows they could not have written.

set -uo pipefail

# Byte semantics, deliberately. Every scanner below indexes a string one character
# at a time; under a UTF-8 locale bash decodes from the start of the string for each
# index, which makes each scan quadratic in the command's length — 32 KB of command
# text took ~14s here, and agents write multi-KB heredocs routinely. The guard makes
# no linguistic judgements, only ASCII shell-syntax ones, so bytes are the right unit.
export LC_ALL=C

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"

# Decided before `amh.conf` is read, because machine mode reads none (see MACHINE MODE above).
MACHINE_MODE=0
if [ "${1:-}" = --machine ]; then
	MACHINE_MODE=1
	shift
fi

DEFAULT_BRANCH=main
BRANCH_PREFIX=session
# shellcheck source=/dev/null
[ "$MACHINE_MODE" -eq 0 ] && [ -f "$ROOT/amh.conf" ] && . "$ROOT/amh.conf"

# The first line of every refusal. Machine mode names itself there, because an agent in a project
# that does not use AMH would otherwise read a reason citing an AMH rule, a constitution or "the
# owner" and look for them in a repository that has none.
BLOCK_HEADING='BLOCKED by the AMH command guard.'
# shellcheck disable=SC2016 # the backticks are prose, not a command substitution.
[ "$MACHINE_MODE" -eq 1 ] && BLOCK_HEADING='BLOCKED by the AMH command guard in machine mode: a user-level hook that judges every session on this machine, whatever the project, and keeps only the permanent deletion denials, the credential rails, and its refusals to pass a command it could not read. Where the reason cites an AMH rule, a constitution or "the owner", read it as this machine'"'"'s owner; the project you are in may not use AMH, and the refusal stands either way. Do not retry it in another spelling.'

# --- windowed character scanning --------------------------------------------
# Every scanner below walks a string one character at a time. `${s:i:1}` re-walks the
# string from the start on each index, so those scans are quadratic in the command's
# length: 32 KB took ~14s before the locale fix above and ~3.5s after, and agents
# write multi-KB heredocs routinely. A guard slow enough to hit the hook timeout is a
# guard that gets removed, not fixed.
#
# So each loop copies a WINDOW out of the string and indexes inside that instead,
# refreshing whenever fewer than CHAR_LOOKAHEAD characters remain ahead of the cursor.
# The idiom is four lines and appears in each scanner (a helper function per character
# costs more than it saves); this is the one place it is explained. Every one of these
# cursors advances monotonically, which is what makes a forward-only window safe.
#
# Accepted miss: a variable name or redirection target longer than CHAR_LOOKAHEAD is
# truncated before it is judged. That is the fail-open direction in `redirect_targets`
# and `heredoc_word`, but NOT uniformly: a name truncated mid-`${VAR:+…}` loses the
# modifier and blocks, and a truncated `.env.example` stops looking like a template and
# blocks. Both need a 512-character token to reach, so the direction is stated honestly
# rather than defended.
CHAR_WINDOW=2048
CHAR_LOOKAHEAD=512

# --- where a `#` starts a comment, and the two readings -------------------------
# Whether an unquoted `#` outside `${…}` that follows the character $1 starts a comment. Only
# at the start of a word: `$#`, `${#x}` and `a#b` open no comment. Not `[[:space:]]`: a
# carriage return is no shell blank, so `\r#x` is a word. Bash starts a comment at every place
# this says yes (bash 5.2: after a blank, a newline, `;`, `&`, `|`, `(`, an opening backtick, a
# `)` that closes a subshell or a case pattern, and after `<` or `>`, where it then refuses the
# line for a redirection with no target). The rule is broader than bash's: it also says yes
# after the `)` of `$(`, `<(`, `>(` or `$((`, after a closing backtick, and inside arithmetic
# or an extglob, where bash reads `#` as part of a word. One shared rule for both readers that act on a
# comment, `join_continuations` and `heredoc_walk`, so that the two never disagree about one.
comment_starts_after() { # comment_starts_after <the character before the `#`>
	case $1 in
	' ' | $'\t' | $'\n' | ';' | '&' | '|' | '(' | ')' | '<' | '>' | '`') return 0 ;;
	esac
	return 1
}

# Every command with a `#` in it is read TWICE, and the stricter verdict wins (`check_command`).
# Reading 1 keeps every comment as text with its quotes live: its verdicts are the guard's
# before comments were read at all, so whatever it refuses stays refused. Reading 2 makes each
# comment inert — `join_continuations` deletes its quotes and `heredoc_walk` opens no body on a
# `<<` inside it — so `echo a # don't⏎printenv` is judged. Neither reading is safe alone. The
# walkers misplace comments (no walker nests the quotes inside `"$(…)"`), and a misplaced
# comment made inert can turn a later closing quote into an opener and hide what follows it:
# `echo "$(printf "fix #1")⏎"; printenv`. Reading 1 refuses that. So a misplaced comment costs
# at most a refusal, never a command let through (AMH ledger row DD056).
COMMENT_READING=1

# --- line continuations -----------------------------------------------------
# Bash deletes an unquoted backslash-newline pair before it splits a line into words, so
# `rm \⏎-rf /` runs `rm -rf /`. The walkers below read the backslash as escaping the next
# character instead and keep both characters in the word, which judged words bash never
# produces, in both directions: `rm -rf \⏎/` got the one-time advisory instead of the
# permanent denial, `rm \⏎-rf /` and `git \⏎-C /repo push --force` passed, and the legal
# `git push \⏎-u origin session/x` was denied as a push naming two refs. So the pairs go
# before `split_segments` walks the text, and every walker behind it reads what bash runs.
# Two readers sit in front of it and still see the raw text: `strip_heredocs`, which removes
# the continuations it reads operators across itself (`heredoc_walk`) and never a body
# line's, and the one-time `.pem`/`.key` advisory's substring test, which `id.pe\⏎m` slips.
#
# The pair is removed outside quotes and inside DOUBLE quotes, where bash removes it too, and
# kept inside SINGLE quotes, where it is literal. An escaped backslash (`\\⏎`) is no
# continuation: the walk consumes backslash pairs, so its newline stays a separator. A `#`
# comment ends at the newline whatever precedes it, so `# note \⏎rm -rf /` and
# `# C:\temp\\⏎rm -rf /` both run the `rm`; there EVERY backslash the comment ends in is
# dropped and the newline stays, because the walker behind would read the last one left as
# escaping the newline. A comment starts only where bash starts one: after a space, tab,
# newline or operator character, never inside `${…}` (`${x:- #}` is a word). The quote model
# is `split_segments`'s, so the two never disagree about where a string ends — including
# where both disagree with bash: neither honours `\'` inside `$'…'`. Called from
# `split_segments`, after `strip_heredocs`: a heredoc body is data, and joining a body line
# onto its delimiter would hide the delimiter, so body mode would discard everything after it
# (AMH ledger row DD046).
#
# Under the second reading (see COMMENT_READING) this pass also makes every comment INERT: it
# walks any text holding a `#`, and in each comment region it deletes every `'` and `"`, with
# the backslashes right before one, and keeps every other character. Every walker behind this
# one reads quotes and none knows a comment, so the `'` in `echo a # don't` opened a string
# that ran past the newline and hid the next line from every rail. Deleted, not replaced, because
# deleting is bash's own quote removal: where the region is really code — the walkers misplace
# comments, `"$(printf "fix #1")"` above all — `"printenv"` still reads as `printenv`.
# Nothing else in the region goes, so a misplaced comment keeps its commands in view (AMH
# ledger row DD055).
join_continuations() { # join_continuations <text> -> sets JOINED_COMMAND
	local s=$1
	JOINED_COMMAND=$s
	case $s in
	*\\$'\n'*) ;;
	*'#'*) [ "$COMMENT_READING" -eq 2 ] || return 0 ;;
	*) return 0 ;;
	esac
	# Every rail hands this the same text, and the second reading walks every text with a `#`
	# in it, so the last answer is kept: five walks of a long commented command were most of
	# its time (see the timing note at the top of this file).
	if [ "$COMMENT_READING" = "$JOIN_MEMO_READING" ] && [ "$s" = "$JOIN_MEMO_INPUT" ]; then
		JOINED_COMMAND=$JOIN_MEMO_OUTPUT
		return 0
	fi
	JOIN_MEMO_READING=$COMMENT_READING
	JOIN_MEMO_INPUT=$s
	JOIN_MEMO_OUTPUT=''
	local i=0 n=${#s} c q='' start=0 out='' prev=' ' parameter_depth=0 kept
	local wbase=0 wbuf='' wsafe=0
	while [ "$i" -lt "$n" ]; do
		if [ "$i" -ge "$wsafe" ]; then # windowed scan — see CHAR_WINDOW
			wbase=$i
			wbuf=${s:wbase:CHAR_WINDOW}
			wsafe=$((wbase + CHAR_WINDOW - CHAR_LOOKAHEAD))
		fi
		c=${wbuf:i-wbase:1}
		case $q in
		"'")
			[ "$c" = "'" ] && q=''
			prev=$c
			i=$((i + 1))
			continue
			;;
		'#')
			if [ "$c" = $'\n' ]; then
				if [ "$prev" = "\\" ]; then
					kept=${s:start:i-start}
					while [ "${kept: -1}" = "\\" ]; do kept=${kept%?}; done
					out+=$kept
					start=$i
				fi
				q=''
			elif [ "$COMMENT_READING" -eq 2 ] && { [ "$c" = "'" ] || [ "$c" = '"' ]; }; then
				# The backslashes before the quote go with it: kept, they would sit before the
				# next character, and before the newline they would read as joining a line.
				kept=${s:start:i-start}
				while [ "${kept: -1}" = "\\" ]; do kept=${kept%?}; done
				out+=$kept
				start=$((i + 1))
			fi
			prev=$c
			i=$((i + 1))
			continue
			;;
		esac
		if [ "$c" = "\\" ]; then
			# The backslash rule — see `split_segments`. A removed pair leaves `prev` alone:
			# the character before it is what the next one follows once the pair is gone.
			if [ "${wbuf:i-wbase+1:1}" = $'\n' ]; then
				out+=${s:start:i-start}
				start=$((i + 2))
			else
				prev=x
			fi
			i=$((i + 2))
			continue
		fi
		if [ "$q" = '"' ]; then
			[ "$c" = '"' ] && q=''
		else
			case $c in
			"'" | '"') q=$c ;;
			'$') [ "${wbuf:i-wbase+1:1}" = '{' ] && parameter_depth=$((parameter_depth + 1)) ;;
			'}') [ "$parameter_depth" -gt 0 ] && parameter_depth=$((parameter_depth - 1)) ;;
			'#') [ "$parameter_depth" -eq 0 ] && comment_starts_after "$prev" && q='#' ;;
			esac
		fi
		prev=$c
		i=$((i + 1))
	done
	JOINED_COMMAND=$out${s:start}
	JOIN_MEMO_OUTPUT=$JOINED_COMMAND
}
JOINED_COMMAND=''
JOIN_MEMO_READING=''
JOIN_MEMO_INPUT=''
JOIN_MEMO_OUTPUT=''

# --- segment splitting ------------------------------------------------------
# Emit one line per simple-command segment, splitting on UNQUOTED shell operators.
# Quoted regions stay inside their segment and are therefore never a leading command.
#
# Slices, never accumulates: `seg+=$c` per character reallocates the segment on
# every byte, which is the second half of the quadratic blow-up (the first is the
# locale, above). Splitting on index boundaries copies each segment exactly once.
# Line continuations are gone before the walk starts — see `join_continuations`.
split_segments() { # sets SEGMENTS
	join_continuations "$1"
	local s=$JOINED_COMMAND
	local i=0 n=${#s} c q='' start=0 parameter_depth=0 brace_depth=0 group
	SEGMENTS=()
	local wbase=0 wbuf='' wsafe=0
	local out=()
	while [ "$i" -lt "$n" ]; do
		if [ "$i" -ge "$wsafe" ]; then # windowed scan — see CHAR_WINDOW
			wbase=$i
			wbuf=${s:wbase:CHAR_WINDOW}
			wsafe=$((wbase + CHAR_WINDOW - CHAR_LOOKAHEAD))
		fi
		c=${wbuf:i-wbase:1}
		if [ -n "$q" ]; then
			# THE BACKSLASH RULE, explained here and pointed at from the other walkers.
			# Inside DOUBLE quotes a backslash escapes the next character; inside SINGLE
			# quotes there are no escapes at all, so `'a \'` is a complete string. Without
			# this, the `\"` in `echo "say \"hi\"" && git push --force origin main` read as
			# the CLOSING quote: every operator after it looked unquoted, the `&&` split a
			# segment that bash never runs, and the rails that resolve a leading command saw
			# a different command line than the shell does. That direction is fail-OPEN and
			# it voided the two oldest rails — force-push and push-to-default — plus the
			# destructive and secret-file scanners, on any command line carrying an escaped
			# quote. `expands_secret_var` modelled this correctly from the beginning; the
			# five character walkers did not, which is why the fix is a rule and not a patch
			# (AMH ledger row DC028).
			if [ "$c" = "\\" ] && [ "$q" = '"' ]; then
				i=$((i + 2))
				continue
			fi
			[ "$c" = "$q" ] && q=''
			i=$((i + 1))
			continue
		fi
		case $c in
		"'" | '"') q=$c ;;
		\\) i=$((i + 1)) ;;
		'&')
			# In an fd-duplication redirection (`2>&1`, `<&0`, `>&-`), `&` is
			# syntax inside the redirection rather than a command separator. Splitting
			# here blinds the next segment by leaving the duplicated fd as its first
			# word (`1 push ...`). strip_redirections judges the whole construct later.
			if [ "$i" -gt 0 ]; then
				case ${s:i-1:1}${s:i+1:1} in
				'>'[0-9-] | '<'[0-9-]) i=$((i + 1)); continue ;;
				esac
			fi
			out+=("${s:start:i-start}")
			start=$((i + 1))
			brace_depth=0
			;;
		';' | '|' | $'\n' | '(' | ')' | '`')
			out+=("${s:start:i-start}")
			start=$((i + 1))
			brace_depth=0
			;;
		' ' | $'\t') brace_depth=0 ;;
		'{')
			# A `{` immediately consumed by the `$` arm below opens a parameter
			# expansion, not a command group. Nested `${...}` expansions are counted.
			#
			# A command group opens only where bash reads `{` as a reserved WORD: at the
			# start of a word and followed by a blank, a newline, an operator or a redirection
			# (`{>log cmd; }` is a group), or the end. Anywhere else it
			# is part of a word — a brace expansion, usually — and splitting there cut
			# `rm -rf ~/{.cache,.npm}` down to `rm -rf ~/`, which the permanent denial then
			# read as the home directory itself and refused forever (AMH ledger row DD044).
			# Such a brace is counted so that its `}` stays in the word too; a blank or an
			# operator ends the word, and the count with it, exactly as it ends bash's.
			if [ "$parameter_depth" -eq 0 ]; then
				case ${s:i+1:1} in
				' ' | $'\t' | $'\n' | '' | ';' | '&' | '|' | '(' | ')' | '<' | '>') group=0 ;;
				*) group=1 ;;
				esac
				[ "$group" -eq 0 ] && [ "$i" -gt 0 ] && ! brace_word_start "${s:i-1:1}" && group=1
				if [ "$group" -eq 0 ]; then
					out+=("${s:start:i-start}")
					start=$((i + 1))
				else
					brace_depth=$((brace_depth + 1))
				fi
			fi
			;;
		'}')
			# The closing brace is a reserved word on the same terms: a word of its own. A `}`
			# inside one — closing a brace expansion, or a stray one in a name — is a character
			# of the word, and splitting there read `rm -rf ~/}x` as `rm -rf ~/`.
			if [ "$parameter_depth" -gt 0 ]; then
				parameter_depth=$((parameter_depth - 1))
			elif [ "$brace_depth" -gt 0 ]; then
				brace_depth=$((brace_depth - 1))
			elif [ "$i" -eq 0 ] || brace_word_start "${s:i-1:1}"; then
				case ${s:i+1:1} in
				' ' | $'\t' | $'\n' | '' | ';' | '&' | '|' | '(' | ')' | '<' | '>')
					out+=("${s:start:i-start}")
					start=$((i + 1))
					;;
				esac
			fi
			;;
		'$')
			if [ "${wbuf:i-wbase+1:1}" = '(' ]; then
				out+=("${s:start:i-start}")
				i=$((i + 1))
				start=$((i + 1))
			elif [ "${wbuf:i-wbase+1:1}" = '{' ]; then
				parameter_depth=$((parameter_depth + 1))
				i=$((i + 1))
			fi
			;;
		esac
		i=$((i + 1))
	done
	out+=("${s:start}")
	# An ARRAY, not a delimited stream: a quoted NEWLINE stays inside its segment (a commit
	# message body is one argument), where a newline-separated round-trip would re-split it — turning
	# the body's second line into a leading command and blocking a commit on its own
	# message. That is the AMH ledger row D007 class arriving through the transport
	# instead of the scan.
	SEGMENTS=("${out[@]}")
}
SEGMENTS=()

# Whether a brace after the character $1 starts a word for `split_segments`: one after a blank
# or an operator does. A brace can be a reserved word only there, and a brace is not an operator,
# so `}}` is one word to bash — and so is the `}` that ends `~/{a,}}`. Handed the one character
# rather than the command, because a call per brace that copied the command was quadratic.
brace_word_start() { # brace_word_start <the character before the brace>
	case $1 in
	' ' | $'\t' | $'\n' | ';' | '&' | '|' | '(' | ')' | '`') return 0 ;;
	esac
	return 1
}

# Remove here-document BODIES before segmenting. A heredoc body is data — a
# commit message, a doc block, a file being written — and it routinely quotes
# the very commands this guard blocks. Backticks split segments (command
# substitution), so prose like "the guard blocks `env`" becomes a segment whose
# leading word is `env`, and the rail fires on a commit message describing
# itself. Found in live use, writing the commit that shipped this guard.
#
# Accepted miss, deliberately: `cmd <<EOF` hides everything until the
# terminator, so a real dump command placed inside a heredoc body is not
# judged. That is the fail-open direction, and heredoc-as-evasion is not the
# agent mistake this guard targets.
#
# Opening body mode is the most dangerous thing this file does: every line until the
# delimiter goes UNJUDGED. A delimiter no line can ever match used to discard the rest of
# the command whole; that body is now reported and the command refused (AMH ledger row
# DD058), which turns such a misread into a refusal of text bash runs, and leaves a
# delimiter that some LATER line matches hiding every line up to it. A substring test for `<<` matched three things that open no body
# at all — `<<<` here-strings, `$((1<<8))` shifts, and `<<` inside quoted prose — and
# each resolved to a delimiter (`<`, `8))`, a word) that never recurred, so
# `grep -q x <<<"$v"; git push --force origin main` was ALLOWED. That voided every
# rail, force-push and push-to-`main` included. So: this scan is fail-CLOSED. When the
# operator is not unmistakably a here-document, do not open body mode.
#
# EVERY operator on the line counts, in order: bash reads `cat <<A <<B` as two bodies, one
# after the other, once the line ends. Stopping at the first made `A` the terminator of
# everything, so B's body was judged as commands and a `'` in it opened a string that hid the
# command after `B` from every rail (AMH ledger row DD057).
#
# WHERE a body starts is bash's rule, not a line's: bash keeps the operators it has read but
# not yet given a body in one list per parser level — the command line, each `$(…)`, `<(…)` or
# `>(…)`, each backtick substitution — and reads their bodies at the next newline that is a
# TOKEN at that level, in the order the operators came. A newline inside a quote, `${…}`,
# arithmetic or `$[…]`, a backslash-newline, and a newline inside a deeper substitution are no
# token there. Read line by line instead, a body started early: `echo <<EOF $(printf x⏎)`
# ⏎ `; printenv` ⏎ `EOF` hid the `printenv`, which bash runs, and a `<<` in a string's later
# line or a commit message's text inside `"$(…)"` opened a body bash never opens (AMH ledger
# row DD059). So `strip_heredocs_into` walks the whole text once, with one stack of the
# contexts that are open, and measured against bash 5.2.21 it also reads:
#   - a substitution that closes on the line holding its operator (`echo $(cat <<EOF)`) hands
#     its bodies on, and they start at the very next NEWLINE, whatever context it is in, a
#     quote or a continuation included, before those of the level it is read at;
#   - a backtick substitution is a separate script: a body it opened and did not finish ends
#     at its closing backtick, a body line included, and the lines after it are commands;
#   - inside `$(…)` a body also ends at a line that is the delimiter, blanks and the `)` that
#     closes it, `EOF)`; the rest of that line, from the `)`, is read as code, and the
#     substitution's bodies still waiting are handed on, as above, to the newline after it;
#   - a `((`, `$((` or `$[` is arithmetic, where a `<<` is a shift and a newline no token, when
#     its `))` comes, adjacent, within CHAR_LOOKAHEAD characters, across lines or not, as bash
#     decides it (`((true <<EOF ) )` is two subshells and its heredoc is real).
# The stack nests quotes as bash does where the walkers do not: inside `"$(…)"` a quote opens a
# new string. That is deliberate — this pass decides where the walkers' text comes from, and
# the walkers' own reading of `"$(…)"` is the gap the header names (AMH ledger row DC028) —
# and it holds only for `$(`, `<(`, `>(` and backticks; inside `"…"` a `${` is read as the
# walkers read it, as text. A `'` ends at the next `'`, `$'…'` included, also as they read it.
# A comment ends at its newline and its quotes open nothing, under both comment readings, as
# `join_continuations` reads one; under the first reading a `<<` in it still opens a body.
#
# Each pending operator is one entry of HEREDOC_PEND_DELIM, with HEREDOC_PEND_DASH (1 for
# `<<-`), HEREDOC_PEND_UNQUOTED (1 when the word holds no quote and no backslash, which is when
# bash joins backslash-newlines inside the body) and HEREDOC_PEND_LEVEL (the depth of the stack
# entry of its level, 0 for the command line, -1 once its substitution has closed) and
# HEREDOC_PEND_INB (1 when a backtick substitution was open as it was read) beside it. At most
# one backtick substitution is ever open, because any backtick inside one ends it.
HEREDOC_PEND_INB=()
HEREDOC_PEND_DELIM=()
HEREDOC_PEND_DASH=()
HEREDOC_PEND_UNQUOTED=()
HEREDOC_PEND_LEVEL=()

# Whether the text after a `((` closes it with an adjacent `))`, which is what makes it arithmetic
# to bash rather than two nested parens. Parens are counted from two and quoted text is skipped.
# No close within CHAR_LOOKAHEAD characters means no, so a `<<` there opens a body.
arith_closes_double() { # arith_closes_double <the text after `((`>
	local s=$1 i=0 n=${#1} c q='' depth=2 one=-2
	while [ "$i" -lt "$n" ]; do
		c=${s:i:1}
		if [ -n "$q" ]; then
			if [ "$c" = "\\" ] && [ "$q" = '"' ]; then
				i=$((i + 2))
				continue
			fi
			[ "$c" = "$q" ] && q=''
		else
			case $c in
			"'" | '"') q=$c ;;
			\\) i=$((i + 1)) ;;
			'(') depth=$((depth + 1)) ;;
			')')
				depth=$((depth - 1))
				[ "$depth" -eq 1 ] && one=$i
				[ "$depth" -eq 0 ] && { [ "$i" -eq $((one + 1)) ]; return; }
				;;
			esac
		fi
		i=$((i + 1))
	done
	return 1
}

# The delimiter word that starts $1, read the way bash reads it: quote removal over the whole
# word, wherever the quotes sit, so `E"O"F`, `'E'OF` and `$'EOF'` are `EOF` and `"E O F"` is
# `E O F`; an unquoted backslash goes and the character after it stays, and inside `"…"` only
# a backslash before `"`, `\`, `$` or a backtick goes. A backslash-newline outside `'…'` is a
# continuation and goes whole, so `<<EO\⏎F` waits for `EOF`. The word ends at an unquoted blank
# or metacharacter, a `)` included: bash opens the body of `$(cat <<EOF)` after the line, and
# with $2 set, inside a backtick substitution, at any backtick, which ends that substitution.
# An empty word that holds a quote, `<<''`, is a word: its body ends at the first empty line.
# The quotes end where the walkers end them, so `$'…'` ends at its next `'`. A word this cannot
# spell — an escape inside `$'…'`, which bash translates, a backtick or `$(` inside it, a quote
# that never closes, or a word that fills the CHAR_LOOKAHEAD slice — is stored after a newline,
# which no line can equal: its body never closes, and `heredoc_left_open` refuses the command
# rather than guess where bash ends it.
# Sets HEREDOC_WORD, HEREDOC_WORD_LENGTH (raw characters read) and HEREDOC_WORD_QUOTED (1 when
# any part of the word was quoted or escaped).
HEREDOC_WORD=''
HEREDOC_WORD_LENGTH=0
HEREDOC_WORD_QUOTED=0
heredoc_word() { # heredoc_word <the text from the delimiter word on> [1 inside backticks]
	local s=$1 inb=${2:-0} i=0 n=${#1} c q='' word='' quoted=0 unreadable=0
	while [ "$i" -lt "$n" ]; do
		c=${s:i:1}
		if [ "$c" = '`' ] && [ "$inb" -eq 1 ]; then
			[ -n "$q" ] && unreadable=1
			q=''
			break
		fi
		case $q in
		"'" | '$')
			if [ "$c" = "'" ]; then
				q=''
			else
				[ "$q" = '$' ] && [ "$c" = "\\" ] && unreadable=1
				word+=$c
			fi
			i=$((i + 1))
			continue
			;;
		'"')
			case $c in
			'"') q='' ;;
			\\)
				case ${s:i+1:1} in
				'"' | \\ | '$' | '`')
					i=$((i + 1))
					word+=${s:i:1}
					;;
				$'\n') i=$((i + 1)) ;;
				*) word+=$c ;;
				esac
				;;
			'`') unreadable=1 ;;
			'$') [ "${s:i+1:1}" = '(' ] && unreadable=1 ;;
			esac
			case $c in '"' | \\) ;; *) word+=$c ;; esac
			i=$((i + 1))
			continue
			;;
		esac
		case $c in
		' ' | $'\t' | $'\n' | ';' | '|' | '&' | '<' | '>' | '(' | ')') break ;;
		"'" | '"')
			q=$c
			quoted=1
			;;
		\\)
			i=$((i + 1))
			if [ "${s:i:1}" != $'\n' ]; then
				quoted=1
				word+=${s:i:1}
			fi
			;;
		'$')
			case ${s:i+1:1} in
			"'")
				q='$'
				quoted=1
				i=$((i + 1))
				;;
			'"')
				q='"'
				quoted=1
				i=$((i + 1))
				;;
			'(')
				unreadable=1
				word+=$c
				;;
			*) word+=$c ;;
			esac
			;;
		'`')
			unreadable=1
			word+=$c
			;;
		*) word+=$c ;;
		esac
		i=$((i + 1))
	done
	[ "$i" -gt "$n" ] && i=$n
	[ -n "$q" ] && unreadable=1
	[ "$i" -ge "$n" ] && [ "$n" -ge "$CHAR_LOOKAHEAD" ] && unreadable=1
	[ "$unreadable" -eq 1 ] && word=$'\n'$word
	HEREDOC_WORD=$word
	HEREDOC_WORD_LENGTH=$i
	HEREDOC_WORD_QUOTED=$quoted
}

# Up to CHAR_LOOKAHEAD characters of HEREDOC_LINES from line $1, character $2 on, the lines
# joined by their newlines. Sets HEREDOC_AHEAD.
HEREDOC_LINES=()
HEREDOC_AHEAD=''
heredoc_ahead() { # heredoc_ahead <line index> <character index>
	local t=$1 m=${#HEREDOC_LINES[@]}
	HEREDOC_AHEAD=${HEREDOC_LINES[t]:$2:CHAR_LOOKAHEAD}
	while [ "${#HEREDOC_AHEAD}" -lt "$CHAR_LOOKAHEAD" ] && [ $((t + 1)) -lt "$m" ]; do
		t=$((t + 1))
		HEREDOC_AHEAD+=$'\n'${HEREDOC_LINES[t]}
	done
	HEREDOC_AHEAD=${HEREDOC_AHEAD:0:CHAR_LOOKAHEAD}
}

# The `<<` operators the text from line $1, character $2 on opens, the first `<` at $2: it reads
# the operator, `<<-` and the word through any backslash-newline, registers a heredoc at stack
# depth $3 unless the word is no delimiter, and sets HEREDOC_OP_LENGTH to the characters read,
# newlines counted, or to 1 for a lone `<`. `<<<` is a here-STRING, no body, read whole so it is
# never re-read as `<<`. Inside arithmetic this is never called: a `<<` there is a shift.
HEREDOC_OP_LENGTH=1
heredoc_operator() { # heredoc_operator <line index> <character index> <depth> <1 inside backticks>
	local a p=1 dash=0
	heredoc_ahead "$1" "$2"
	a=$HEREDOC_AHEAD
	HEREDOC_OP_LENGTH=1
	while [ "${a:p:2}" = "\\"$'\n' ]; do p=$((p + 2)); done
	[ "${a:p:1}" = '<' ] || return 0
	p=$((p + 1))
	while [ "${a:p:2}" = "\\"$'\n' ]; do p=$((p + 2)); done
	if [ "${a:p:1}" = '<' ]; then
		HEREDOC_OP_LENGTH=$((p + 1))
		return 0
	fi
	[ "${a:p:1}" = - ] && dash=1 && p=$((p + 1))
	while :; do
		case ${a:p:1} in
		' ' | $'\t') p=$((p + 1)) ;;
		\\)
			[ "${a:p+1:1}" = $'\n' ] || break
			p=$((p + 2))
			;;
		*) break ;;
		esac
	done
	heredoc_word "${a:p}" "$4"
	HEREDOC_OP_LENGTH=$((p + HEREDOC_WORD_LENGTH))
	# A word that runs to the end of a full slice may go on past it: unreadable, as above.
	case $HEREDOC_WORD in $'\n'*) ;; *)
		[ "$HEREDOC_OP_LENGTH" -ge "${#a}" ] && [ "${#a}" -ge "$CHAR_LOOKAHEAD" ] &&
			HEREDOC_WORD=$'\n'$HEREDOC_WORD
		;;
	esac
	case $HEREDOC_WORD in
	# No word is no heredoc, and bash refuses the line. A digit-led operand is an arithmetic
	# shift whose `((` the stack did not see close, not a delimiter, unless it is quoted.
	'' | [0-9]*) [ "$HEREDOC_WORD_QUOTED" -eq 1 ] || return 0 ;;
	esac
	HEREDOC_PEND_DELIM+=("$HEREDOC_WORD")
	HEREDOC_PEND_DASH+=("$dash")
	HEREDOC_PEND_UNQUOTED+=($((1 - HEREDOC_WORD_QUOTED)))
	HEREDOC_PEND_LEVEL+=("$3")
	HEREDOC_PEND_INB+=("$4")
}

# Forget the waiting heredoc $1.
heredoc_forget() { # heredoc_forget <index>
	unset 'HEREDOC_PEND_DELIM[$1]' 'HEREDOC_PEND_DASH[$1]' 'HEREDOC_PEND_UNQUOTED[$1]' \
		'HEREDOC_PEND_LEVEL[$1]' 'HEREDOC_PEND_INB[$1]'
}

# Move the heredocs pending at stack depth $1 to the closed list (-1) when $2 is `s`, a `$(…)`
# that closed. When it is `b`, a backtick substitution, bash read it as a script of its own, and
# every body read inside it that is still waiting ends with it, one a `$(…)` inside it handed on
# included: `` echo `echo $(cat <<EOF)` `` ⏎ `printenv` runs the `printenv`.
heredoc_level_closed() { # heredoc_level_closed <depth> <s|b>
	local k
	for k in "${!HEREDOC_PEND_LEVEL[@]}"; do
		if [ "$2" = b ]; then
			[ "${HEREDOC_PEND_INB[k]}" -eq 1 ] && heredoc_forget "$k"
		elif [ "${HEREDOC_PEND_LEVEL[k]}" -eq "$1" ]; then
			HEREDOC_PEND_LEVEL[k]=-1
		elif [ "${HEREDOC_PEND_LEVEL[k]}" -gt "$1" ]; then
			heredoc_forget "$k"
		fi
	done
}

# Each body ends where bash ends it, because every way of ending one early hands body text to
# the walkers as commands, and a quote in that text then hides the real command after the
# terminator (AMH ledger row DD057):
#   - the terminator matches the WHOLE line. `<<-` strips leading TABS only, so `  EOF` ends no
#     body, under either operator;
#   - under an unquoted delimiter, a line ending in an odd run of backslashes is joined to the
#     next before the comparison, as bash joins it: `foo\⏎EOF` reads as `fooEOF` and ends
#     nothing, and `\⏎EOF` reads as `EOF` and does. `<<-` strips tabs from the joined line.
#     A quoted delimiter joins nothing. This is bash's rule INSIDE a body, not a join of body
#     text before the delimiter is found (AMH ledger row DD046);
#   - the bodies are read one after another, in the order their operators came.
# A body still open when the text ends has swallowed every line after its operator, unjudged.
# That is reported in HEREDOC_LEFT_OPEN (1, with the delimiter wanted in HEREDOC_OPEN_DELIM),
# and `heredoc_left_open` blocks on it: bash would run such a command, with a warning, but the
# guard has not read it, and a delimiter the guard misreads closes no body at all (AMH ledger
# rows DC002, DD058). The output is unchanged, so a caller in a `$(…)` loses nothing.
#
# Every rail reads the command through this, most of them in a `$(…)`, and the walk visits every
# character of a multi-line string, a commit message above all. So the last answer under each
# comment reading is kept, and `heredoc_left_open`, which runs in the parent shell before any
# rail does, primes it for every subshell after it.
HEREDOC_LEFT_OPEN=0
HEREDOC_OPEN_DELIM=''
HEREDOC_STRIPPED=''
STRIP_MEMO_INPUT=()
STRIP_MEMO_OUTPUT=()
STRIP_MEMO_OPEN=()
STRIP_MEMO_DELIM=()
strip_heredocs() { # strip_heredocs <text>: prints it without its heredoc bodies
	strip_heredocs_into "$1"
	printf '%s' "$HEREDOC_STRIPPED"
}
strip_heredocs_into() { # strip_heredocs_into <text> -> sets HEREDOC_STRIPPED
	local s=$1 r=$COMMENT_READING
	if [ "${STRIP_MEMO_INPUT[r]+set}" = set ] && [ "$s" = "${STRIP_MEMO_INPUT[r]}" ]; then
		HEREDOC_STRIPPED=${STRIP_MEMO_OUTPUT[r]}
		HEREDOC_LEFT_OPEN=${STRIP_MEMO_OPEN[r]}
		HEREDOC_OPEN_DELIM=${STRIP_MEMO_DELIM[r]}
		return 0
	fi
	HEREDOC_LEFT_OPEN=0
	HEREDOC_OPEN_DELIM=''
	HEREDOC_STRIPPED=''
	case $s in
	*'<<'* | *"<\\"$'\n'*) ;;
	*)
		# No operator can be read, so there is no body: the text is its own answer.
		printf -v HEREDOC_STRIPPED '%s\n' "$s"
		return 0
		;;
	esac
	heredoc_walk "$s"
	[ "${#HEREDOC_OUT[@]}" -gt 0 ] && printf -v HEREDOC_STRIPPED '%s\n' "${HEREDOC_OUT[@]}"
	STRIP_MEMO_INPUT[r]=$s
	STRIP_MEMO_OUTPUT[r]=$HEREDOC_STRIPPED
	STRIP_MEMO_OPEN[r]=$HEREDOC_LEFT_OPEN
	STRIP_MEMO_DELIM[r]=$HEREDOC_OPEN_DELIM
	return 0
}

# The walk itself: HEREDOC_OUT gets every line of $1 that is no body line. The stack `frames`
# holds one character per open context: `'` and `"`, `s` for `$(`, `<(` or `>(`, `b` for a
# backtick, `c` for a subshell's `(`, `p` for `${`, `a` for arithmetic, one per paren, and `k`
# for `$[`. Code is read where the top is none of the quotes, `p`, `a` or `k`; a newline is a
# token where the top is none, `s`, `c` or `b`, at the level of the nearest `s` or `b`.
HEREDOC_OUT=()
heredoc_walk() { # heredoc_walk <text>
	local s=$1 t=0 m last=-1 line n i c prev top frames='' cont from=0 level kind skip rest
	local wbase wbuf wsafe pattern k order=() token
	HEREDOC_OUT=()
	HEREDOC_LINES=()
	HEREDOC_PEND_DELIM=()
	HEREDOC_PEND_DASH=()
	HEREDOC_PEND_UNQUOTED=()
	HEREDOC_PEND_LEVEL=()
	HEREDOC_PEND_INB=()
	# Only a line holding `<<`, or a `<` a backslash-newline splits from the next `<`, can open a
	# body; past the last of them, with no body waiting, the rest is copied, unwalked.
	while IFS= read -r line; do
		HEREDOC_LINES+=("$line")
		case $line in *'<<'* | *"<\\") last=$t ;; esac
		t=$((t + 1))
	done <<<"$s"
	m=$t
	t=0
	prev=$'\n'
	while [ "$t" -lt "$m" ]; do
		if [ "$t" -gt "$last" ] && [ "${#HEREDOC_PEND_DELIM[@]}" -eq 0 ]; then
			HEREDOC_OUT+=("${HEREDOC_LINES[@]:t}")
			break
		fi
		line=${HEREDOC_LINES[t]}
		n=${#line}
		i=$from
		from=0
		cont=0
		wsafe=-1
		while [ "$i" -lt "$n" ]; do
			if [ "$i" -ge "$wsafe" ]; then # windowed scan — see CHAR_WINDOW
				wbase=$i
				wbuf=${line:wbase:CHAR_WINDOW}
				wsafe=$((wbase + CHAR_WINDOW - CHAR_LOOKAHEAD))
			fi
			top=${frames: -1}
			# Jump to the next character this walk acts on: the walk is one pass over every string
			# in the text, and a commit message is mostly text no rule here reads.
			case $top in
			"'") case $frames in *b*) pattern="['\`]" ;; *) pattern="[']" ;; esac ;;
			'"') pattern='["\\$`]' ;;
			p | a | k) pattern='[]'"'"'"\\$`()}]' ;;
			*) pattern='[]'"'"'"\\#$`()}<]' ;;
			esac
			rest=${wbuf:i-wbase}
			# shellcheck disable=SC2295 # `pattern` is a bracket expression and must match as one.
			skip=${rest%%$pattern*}
			if [ -n "$skip" ]; then
				i=$((i + ${#skip}))
				prev=${skip: -1}
				continue
			fi
			c=${wbuf:i-wbase:1}
			# A backtick inside a substitution's backticks ends it, inside a quote or not: bash
			# finds the end of a backtick substitution before it reads what is inside.
			if [ "$c" = '`' ]; then
				case $frames in
				*b*)
					rest=${frames%b*}
					heredoc_level_closed $((${#rest} + 1)) b
					frames=$rest
					;;
				*) frames+=b ;;
				esac
				prev=$c
				i=$((i + 1))
				continue
			fi
			if [ "$top" = "'" ]; then
				frames=${frames%?}
				prev=$c
				i=$((i + 1))
				continue
			fi
			if [ "$c" = "\\" ]; then
				# The backslash rule — see `split_segments`. Before the newline it continues the line,
				# outside quotes and inside double quotes alike, and `prev` stays.
				if [ $((i + 1)) -eq "$n" ]; then
					cont=1
					break
				fi
				prev=x
				i=$((i + 2))
				continue
			fi
			if [ "$c" = '$' ]; then
				case ${wbuf:i-wbase+1:1} in
				'(')
					[ "${wbuf:i-wbase+2:1}" = '(' ] && heredoc_ahead "$t" $((i + 3))
					if [ "${wbuf:i-wbase+2:1}" = '(' ] && arith_closes_double "$HEREDOC_AHEAD"; then
						frames+=aa
						i=$((i + 3))
					else
						frames+=s
						i=$((i + 2))
					fi
					prev='('
					continue
					;;
				'{')
					if [ "$top" != '"' ]; then
						frames+=p
						prev='{'
						i=$((i + 2))
						continue
					fi
					;;
				'[')
					if [ "$top" != '"' ]; then
						frames+=k
						prev='['
						i=$((i + 2))
						continue
					fi
					;;
				esac
				prev=$c
				i=$((i + 1))
				continue
			fi
			if [ "$top" = '"' ]; then
				[ "$c" = '"' ] && frames=${frames%?}
				prev=$c
				i=$((i + 1))
				continue
			fi
			case $c in
			"'" | '"') frames+=$c ;;
			'(')
				case $top in
				p | k) ;;
				a) frames+=a ;;
				*)
					[ "${wbuf:i-wbase+1:1}" = '(' ] && heredoc_ahead "$t" $((i + 2))
					if [ "$prev" = '<' ] || [ "$prev" = '>' ]; then
						frames+=s
					elif [ "${wbuf:i-wbase+1:1}" = '(' ] && arith_closes_double "$HEREDOC_AHEAD"; then
						frames+=aa
						i=$((i + 1))
					else
						frames+=c
					fi
					;;
				esac
				;;
			')')
				case $top in
				s)
					heredoc_level_closed "${#frames}" s
					frames=${frames%?}
					;;
				c | a) frames=${frames%?} ;;
				esac
				;;
			'}') [ "$top" = p ] && frames=${frames%?} ;;
			']') [ "$top" = k ] && frames=${frames%?} ;;
			'#')
				# Only in code, where the top is none of `p`, `a` and `k`: the pattern sees to that.
				if comment_starts_after "$prev"; then
					# Inside a backtick substitution the comment ends at the first backtick no
					# backslash escapes, because bash finds that backtick before it reads the
					# comment: `` echo `cat <<EOF # hi` `` ⏎ `printenv` runs the `printenv`.
					rest=$n
					case $frames in *b*) heredoc_backtick_at "${line:i}" && rest=$((i + HEREDOC_BACKTICK)) ;; esac
					[ "$COMMENT_READING" -eq 1 ] && heredoc_comment_operators "$t" "$i" "$frames" $((rest - i))
					[ "$rest" -lt "$n" ] || break
					prev=$c
					i=$rest
					continue
				fi
				;;
			'<')
				rest=${frames%[sb]*}
				level=0
				[ "$rest" != "$frames" ] && level=$((${#rest} + 1))
				kind=0
				case $frames in *b*) kind=1 ;; esac
				heredoc_operator "$t" "$i" "$level" "$kind"
				if [ "$HEREDOC_OP_LENGTH" -gt 1 ]; then
					# The operator and its word may cross newlines, a continuation's or one inside a
					# quoted word. None is a token, but a body handed on by a closed substitution
					# would start at one: refuse that rather than misplace it.
					rest=$((i + HEREDOC_OP_LENGTH))
					if [ "$rest" -gt "$n" ]; then
						for k in "${!HEREDOC_PEND_LEVEL[@]}"; do
							if [ "${HEREDOC_PEND_LEVEL[k]}" -eq -1 ]; then
								order=("$k")
								heredoc_unclosed
								return 0
							fi
						done
						rest=$((rest - n - 1))
						HEREDOC_OUT+=("$line")
						t=$((t + 1))
						while [ "$t" -lt "$m" ] && [ "$rest" -gt "${#HEREDOC_LINES[t]}" ]; do
							rest=$((rest - ${#HEREDOC_LINES[t]} - 1))
							HEREDOC_OUT+=("${HEREDOC_LINES[t]}")
							t=$((t + 1))
						done
						from=$rest
						cont=2
						break
					fi
					prev=${line:rest-1:1}
					i=$rest
					continue
				fi
				;;
			esac
			prev=$c
			i=$((i + 1))
		done
		[ "$cont" -eq 2 ] && continue
		HEREDOC_OUT+=("${HEREDOC_LINES[t]}")
		t=$((t + 1))
		[ "$cont" -eq 0 ] && prev=$'\n'
		# The newline that ends line t-1. Bodies handed on by a closed substitution start at it
		# whatever it is; those pending at the current level, only when it is a token there.
		token=0
		if [ "$cont" -eq 0 ]; then
			case ${frames: -1} in '' | s | c | b) token=1 ;; esac
		fi
		rest=${frames%[sb]*}
		level=0
		[ "$rest" != "$frames" ] && level=$((${#rest} + 1))
		order=()
		for k in "${!HEREDOC_PEND_LEVEL[@]}"; do
			[ "${HEREDOC_PEND_LEVEL[k]}" -eq -1 ] && order+=("$k")
		done
		if [ "$token" -eq 1 ]; then
			for k in "${!HEREDOC_PEND_LEVEL[@]}"; do
				[ "${HEREDOC_PEND_LEVEL[k]}" -eq "$level" ] && order+=("$k")
			done
		fi
		[ "${#order[@]}" -gt 0 ] || continue
		kind=''
		[ "$level" -gt 0 ] && kind=${frames:level-1:1}
		heredoc_bodies || return 0
	done
	# A body still waiting when the text ends never closed.
	for k in "${!HEREDOC_PEND_DELIM[@]}"; do
		order=("$k")
		heredoc_unclosed
		return 0
	done
}

# Under the first comment reading, the `<<` operators in the comment that starts at line $1,
# character $2 still open bodies, at the level the stack $3 is at, as they did before comments
# were read: a quote in the comment still hides a `<<` after it on that line, so
# `echo a # it's <<B` opens none, as before. The quote ends with the line and opens nothing in
# the stack: the newline ends the comment.
heredoc_comment_operators() { # heredoc_comment_operators <line index> <character index> <frames> <length>
	local text=${HEREDOC_LINES[$1]:$2:$4} pre p=0 dash level=0 rest=${3%[sb]*} x q='' inb=0
	[ "$rest" != "$3" ] && level=$((${#rest} + 1))
	case $3 in *b*) inb=1 ;; esac
	while :; do
		case ${text:p} in *'<<'*) ;; *) return 0 ;; esac
		pre=${text:p}
		pre=${pre%%'<<'*}
		# The quotes before this `<<`, read by the walkers' rules.
		x=0
		while [ "$x" -lt "${#pre}" ]; do
			case $q${pre:x:1} in
			"'" | '"') q=${pre:x:1} ;;
			"''" | '""') q='' ;;
			"\"\\" | \\) x=$((x + 1)) ;;
			esac
			x=$((x + 1))
		done
		p=$((p + ${#pre} + 2))
		if [ -n "$q" ] || [ "${text:p:1}" = '<' ]; then
			[ -z "$q" ] && p=$((p + 1))
			continue
		fi
		dash=0
		[ "${text:p:1}" = - ] && dash=1 && p=$((p + 1))
		while [ "${text:p:1}" = ' ' ] || [ "${text:p:1}" = $'\t' ]; do p=$((p + 1)); done
		heredoc_word "${text:p:CHAR_LOOKAHEAD}" "$inb"
		p=$((p + HEREDOC_WORD_LENGTH))
		case $HEREDOC_WORD in
		'' | [0-9]*) [ "$HEREDOC_WORD_QUOTED" -eq 1 ] || continue ;;
		esac
		HEREDOC_PEND_DELIM+=("$HEREDOC_WORD")
		HEREDOC_PEND_DASH+=("$dash")
		HEREDOC_PEND_UNQUOTED+=($((1 - HEREDOC_WORD_QUOTED)))
		HEREDOC_PEND_LEVEL+=("$level")
		HEREDOC_PEND_INB+=("$inb")
	done
}

# Where the first backtick no backslash escapes sits in $1: sets HEREDOC_BACKTICK, and returns
# 1 when there is none.
HEREDOC_BACKTICK=0
heredoc_backtick_at() { # heredoc_backtick_at <text>
	local x=0 n=${#1}
	while [ "$x" -lt "$n" ]; do
		case ${1:x:1} in
		\\) x=$((x + 1)) ;;
		'`')
			HEREDOC_BACKTICK=$x
			return 0
			;;
		esac
		x=$((x + 1))
	done
	return 1
}

# Read the bodies of the heredocs `order` names, in that order, from line t of `heredoc_walk`,
# whose variables it shares; `kind` is the level they are read at: `s` inside `$(…)`, `b`
# inside backticks, empty on the command line. Leaves t at the first line after them, which
# may be the rest of a line a closing `)` or backtick cut. Returns 1 when one never closes.
heredoc_bodies() {
	local k raw body joined run end x q
	for k in "${order[@]}"; do
		joined=''
		end=0
		while [ "$t" -lt "$m" ]; do
			raw=${HEREDOC_LINES[t]}
			t=$((t + 1))
			# While a backtick substitution is open, the first backtick no backslash escapes ends
			# it, in a body too, and in the body of a `$(…)` inside it as well. The bodies read
			# inside it that are still waiting end with it, when the walk reads that backtick.
			case $frames in
			*b*)
				if heredoc_backtick_at "$raw"; then
					t=$((t - 1))
					HEREDOC_LINES[t]=${raw:HEREDOC_BACKTICK}
					end=3
					break
				fi
				;;
			esac
			body=$raw
			if [ "${HEREDOC_PEND_UNQUOTED[k]}" -eq 1 ]; then
				case $body in
				*\\)
					run=${body##*[!\\]}
					if [ $((${#run} % 2)) -eq 1 ]; then
						joined+=${body%?}
						continue
					fi
					;;
				esac
			fi
			body=$joined$body
			joined=''
			if [ "${HEREDOC_PEND_DASH[k]}" -eq 1 ]; then
				while [ "${body:0:1}" = $'\t' ]; do body=${body:1}; done
			fi
			# Inside `$(…)` bash also ends the body at the delimiter, blanks and the `)` that closes
			# the substitution, and the rest of that line is code: `x=$(cat <<EOF` ⏎ `hi` ⏎
			# `EOF); printenv` runs the `printenv`. Only the rest, from the `)`, is read again,
			# because a quote in the delimiter, `<<'E"F'`, would open a string in the walkers that
			# hid what follows.
			if [ "$kind" = s ]; then
				case $body in
				"${HEREDOC_PEND_DELIM[k]}"*)
					x=${body#"${HEREDOC_PEND_DELIM[k]}"}
					x=${x#"${x%%[!$' \t']*}"}
					if [ "${x:0:1}" = ')' ]; then
						t=$((t - 1))
						HEREDOC_LINES[t]=$x
						end=2
						break
					fi
					;;
				esac
			fi
			if [ "$body" = "${HEREDOC_PEND_DELIM[k]}" ]; then
				end=1
				break
			fi
		done
		if [ "$end" -eq 0 ]; then
			order=("$k")
			heredoc_unclosed
			return 1
		fi
		heredoc_forget "$k"
		[ "$end" -eq 3 ] && break
		if [ "$end" -eq 2 ]; then
			# A `)` closed the substitution: its bodies still waiting are handed on, as when one
			# closes on its operator's line, and start at the next newline.
			for x in "${order[@]}"; do
				[ "${HEREDOC_PEND_LEVEL[x]+set}" = set ] && HEREDOC_PEND_LEVEL[x]=-1
			done
			break
		fi
	done
	prev=$'\n'
	return 0
}

# Report the first heredoc `order` names as the one that never closed.
heredoc_unclosed() {
	HEREDOC_LEFT_OPEN=1
	HEREDOC_OPEN_DELIM=${HEREDOC_PEND_DELIM[${order[0]}]}
}

# Whether a heredoc body in the command never reaches its terminator, under the current
# COMMENT_READING. Run in this shell, not a `$(…)`, so strip_heredocs' report survives. Text
# that cannot hold an operator opens no body, and pays nothing.
heredoc_left_open() { # heredoc_left_open <command>
	case $1 in *'<<'* | *"<\\"$'\n'*) ;; *) return 1 ;; esac
	strip_heredocs_into "$1"
	[ "$HEREDOC_LEFT_OPEN" -eq 1 ]
}

# --- rails ------------------------------------------------------------------
BLOCK_REASON=''
WARN_REASON=''
ADVISORY_REASON=''
DOTENV_ADVISORY_REASON=''
KEYMATERIAL_ADVISORY_REASON=''

is_env_template() { # .env.example and friends carry no secrets
	case $1 in
	*.env.example | *.env.sample | *.env.template | *.env.dist) return 0 ;;
	*) return 1 ;;
	esac
}

# True if a path names OpenSSH private key material by its conventional filename. This is
# the only key-file shape narrow enough to block outright: nothing benign is called
# `id_rsa`, so the false-positive population is empty, which is exactly what `.pem` and
# `.key` cannot say for themselves (see the header's secret-file-names block — they get the
# one-time advisory instead).
#
# The public half is meant to be read, copied and pasted into `authorized_keys`, and blocking
# `cat id_rsa.pub` would give a credential reason to a command that exposes nothing — the
# false-reason class this guard's write-destination split exists to avoid. There is NO `.pub`
# arm here, and the absence is the design: the list matches exact literals, so `id_rsa.pub`
# falls through to `return 1` by construction. An explicit arm would be dead code, and a
# comment calling it load-bearing would be this guard's own bug class — a stated mechanism the
# code does not have. Note the contrast with `is_env_template`, whose carve-out IS load-bearing
# because `names_env_file` matches `.env.*` by glob and would otherwise swallow the template.
#
# The three `.pub` fixtures are not ceremony: they fail the moment anyone widens this list to a
# glob (`id_rsa*`), which is the only way the public half can start blocking.
#
# Accepted misses, in the fail-open direction and deliberately not patched with a
# heuristic: any renamed or suffixed key (`id_rsa.bak`, `id_rsa_old`, `deploy_key`,
# `~/.ssh/work`). A suffix wildcard would swallow `id_rsa.pub.bak` and every documentation
# fixture in the same move, and no wildcard reaches a key called something else at all.
#
# Inherited false positive, stated because it is new surface even though the mechanism is
# old: a one-word grep PATTERN is indistinguishable from a path once quotes are stripped, so
# `grep -rn "id_rsa" docs/` is blocked. `.env` has behaved that way since the operand scan
# shipped; the fix would be a change to `split_words` for both names at once, not a carve-out
# here.
names_private_key_file() {
	local base=${1##*/}
	case $base in
	id_rsa | id_dsa | id_ecdsa | id_ecdsa_sk | id_ed25519 | id_ed25519_sk) return 0 ;;
	*) return 1 ;;
	esac
}

# True if a path names a well-known credential STORE: the fixed file a tool writes its login
# token or password to. These are block-tier for the reason `id_rsa` is — the path alone says
# what the file holds — and an agent printing `~/.netrc` and `~/.npmrc` into a conversation
# while checking for a stored token is the reported incident behind the list (AMH ledger row
# DD052). Three shapes, each as narrow as the name allows:
#   * a basename that is a credential store wherever it sits: `.git-credentials`, and `.netrc`
#     with `_netrc`, its Windows spelling. Neither name has a benign use.
#   * a tool's directory plus its credential file, matched as a path SUFFIX so `~/`, `$HOME/`,
#     an absolute home and a relative spelling from the home directory all count:
#     `.aws/credentials`, `.config/gh/hosts.yml`, `.config/git/credentials` (git's other
#     credential-store file), `.docker/config.json`, `.kube/config`,
#     `.config/gcloud/application_default_credentials.json`, and `.cargo/credentials` with its
#     `.toml` form. The directory is what makes `config` or `credentials` a secret.
#   * `.npmrc` only in a HOME directory (`~`, `~user`, `$HOME`, `${HOME}`, `/root`, `/home/<u>`,
#     `/Users/<u>`, `<drive>:/Users/<u>`). A project's `.npmrc` is commonly committed and
#     commonly holds no token, so `cat .npmrc` and `cat packages/web/.npmrc` stay allowed.
# Backslashes are read as separators first, for the PowerShell arm's re-quoted Windows paths, and
# `//` and `/./` are folded.
#
# Accepted misses, fail-open: a store moved by its tool's environment variable
# (`AWS_SHARED_CREDENTIALS_FILE`, `KUBECONFIG`, `DOCKER_CONFIG`, `GH_CONFIG_DIR`,
# `XDG_CONFIG_HOME`, `CARGO_HOME`); `cat .npmrc` run FROM the home directory, which no word in
# the command can tell from a project's; a case-folded spelling (`~/.NETRC`) on a
# case-insensitive filesystem; gcloud's `credentials.db` and `legacy_credentials/`; and every
# tool that prints its own secret on request (`kubectl config view --raw`, `docker login`'s
# helpers) other than the `gh` and `git credential` verbs judged in `check_segment`.
names_credential_store() {
	local p=${1//\\//} dir rest
	# `~/.aws//credentials` and `~/.aws/./credentials` open the same file.
	while :; do
		case $p in
		*//*) p=${p//\/\//\/} ;;
		*/./*) p=${p//\/.\//\/} ;;
		*) break ;;
		esac
	done
	case ${p##*/} in
	.git-credentials | .netrc | _netrc) return 0 ;;
	.npmrc) ;;
	*)
		case $p in
		.aws/credentials | */.aws/credentials | \
			.config/gh/hosts.yml | */.config/gh/hosts.yml | \
			.config/git/credentials | */.config/git/credentials | \
			.docker/config.json | */.docker/config.json | \
			.kube/config | */.kube/config | \
			.config/gcloud/application_default_credentials.json | */.config/gcloud/application_default_credentials.json | \
			.cargo/credentials | */.cargo/credentials | .cargo/credentials.toml | */.cargo/credentials.toml)
			return 0
			;;
		esac
		return 1
		;;
	esac
	# `.npmrc`: only the one in a home directory.
	dir=${p%/*}
	[ "$dir" != "$p" ] || return 1
	# shellcheck disable=SC2016 # the home spellings are matched as written, unexpanded.
	case $dir in
	'~' | '$HOME' | '${HOME}' | /root) return 0 ;;
	'~'*) rest=${dir#\~} ;;
	/home/?*) rest=${dir#/home/} ;;
	/Users/?*) rest=${dir#/Users/} ;;
	[A-Za-z]:/Users/?*) rest=${dir#?:/Users/} ;;
	*) return 1 ;;
	esac
	case $rest in */*) return 1 ;; esac
	return 0
}


# A broad, one-time speed bump for commands that merely CONTAIN `.env`, including
# interpreter snippets this guard deliberately cannot parse as file reads. This is an
# advisory block, not a proof of danger: the second attempt in the same session is
# allowed through to the normal rails so false positives do not brick the agent.
#
# Session identity is not portable across agent vendors, so the default state is a
# per-repository, per-category file in advisory_state_dir: TMPDIR when it names an absolute,
# writable directory, /tmp otherwise. A host sandbox can leave /tmp read-only while TMPDIR stays
# writable, and a TMPDIR that is missing or unwritable must not leave the marker unwritable too
# (AMH ledger row DD093). A process may see no TMPDIR where another sees one, a hook outside the
# sandbox against a ladder inside it, so every reader looks in both (advisory_state_files), and
# scripts/session-start.sh clears both. Both are one directory when TMPDIR names /tmp by another
# spelling (`/tmp/.`, a symlink), and the readers then read it once, judged by filesystem
# identity: read twice, every spawn counted double. The two REPORTS take the union across the
# directories: a deletion advised in one and resumed in the other came back, and is not
# abandoned. The advisory itself still reads and writes only its own process's file. For the
# `.env` and key-material tiers a spent marker is a regular FILE; anything else at its path — a
# directory above all, or a dangling symlink — is state the guard cannot use, and the advisory
# fires as for a marker it cannot write (AMH ledger row DD097); the other tiers already fire on
# a directory there, since their reads and appends fail on it. Tests may override any category's
# file explicitly through its *_ADVISORY_STATE variable; DOTENV_ADVISORY_STATE remains
# supported for compatibility. An overridden file, with its `.resumed` companion, is the only
# state the reports read for its category, wherever it sits: no /tmp sibling is looked for,
# even when the override names a file directly under TMPDIR.
advisory_state_dir() {
	local dir=${TMPDIR:-}
	case $dir in /*) ;; *) dir= ;; esac
	while [ "$dir" != "${dir%/}" ]; do dir=${dir%/}; done
	if [ -n "$dir" ] && [ -d "$dir" ] && [ -w "$dir" ]; then
		printf '%s' "$dir"
	else
		printf '/tmp'
	fi
}

# advisory_state_files <name> : set ADVISORY_STATES to the state file, then its /tmp sibling
# when the file is the default one and its directory is not /tmp itself. An array, never lines
# on stdout: a path is not a line, and an override holding a newline would read as two files.
# Whether the file is overridden is asked of the override variable, never inferred from where
# the file sits: an override that happens to name a file directly under TMPDIR is still the
# only file read. Identity is the filesystem's (`-ef`), not the spelling's, so a TMPDIR of
# `/tmp/.` or a symlink to /tmp yields one file.
advisory_state_files() {
	local own dir
	ADVISORY_STATES=()
	own=$(advisory_state_file "$1") || return 1
	[ -n "$own" ] || return 1
	ADVISORY_STATES=("$own")
	advisory_state_override "$1" >/dev/null && return 0
	dir=$(advisory_state_dir)
	[ "$dir" = /tmp ] && return 0
	[ "$dir" -ef /tmp ] && return 0
	ADVISORY_STATES=("$own" "/tmp/${own##*/}")
}

# advisory_state_override <name> : print the category's explicitly set state file and succeed;
# fail when its *_ADVISORY_STATE variable is unset or the category is unknown.
advisory_state_override() {
	case $1 in
	dotenv) [ -n "${DOTENV_ADVISORY_STATE+x}" ] && printf '%s' "$DOTENV_ADVISORY_STATE" ;;
	keymaterial) [ -n "${KEYMATERIAL_ADVISORY_STATE+x}" ] && printf '%s' "$KEYMATERIAL_ADVISORY_STATE" ;;
	destructive) [ -n "${DESTRUCTIVE_ADVISORY_STATE+x}" ] && printf '%s' "$DESTRUCTIVE_ADVISORY_STATE" ;;
	interpreter) [ -n "${INTERPRETER_ADVISORY_STATE+x}" ] && printf '%s' "$INTERPRETER_ADVISORY_STATE" ;;
	subagent) [ -n "${SUBAGENT_ADVISORY_STATE+x}" ] && printf '%s' "$SUBAGENT_ADVISORY_STATE" ;;
	hookfile) [ -n "${HOOKFILE_ADVISORY_STATE+x}" ] && printf '%s' "$HOOKFILE_ADVISORY_STATE" ;;
	*) return 1 ;;
	esac
}

advisory_state_file() { # advisory_state_file <name>
	local name=$1 slug uid
	case $name in
	dotenv | keymaterial | destructive | interpreter | subagent | hookfile) ;;
	*) return 1 ;;
	esac
	advisory_state_override "$name" && return 0
	slug=${ROOT//\//_}
	slug=${slug// /_}
	uid=${UID:-unknown}
	printf '%s/amh-command-guard-%s-advisory-%s-%s' "$(advisory_state_dir)" "$name" "$uid" "$slug"
}

needs_one_time_advisory() { # needs_one_time_advisory <name> <command>
	local name=$1 cmd=$2 state sig when
	# Machine mode keeps no one-time tier, only the destructive rail's two permanent verdicts
	# below (see MACHINE MODE in the header). This line is a shortcut that spares the other
	# categories their detectors; it decides nothing. The machine-mode gate after the permanent
	# verdicts returns for every category too. The fixtures pin that gate for deletions; for the
	# other four categories either line alone keeps them silent, so the fixtures pin the pair.
	[ "$MACHINE_MODE" -eq 1 ] && [ "$name" != destructive ] && return 1
	case $name in
	dotenv) case $cmd in *.env*) ;; *) return 1 ;; esac ;;
	# `.pem` and `.key` must be followed by a non-alphanumeric character or end the word.
	# That excludes the PLURAL only — `Object.keys(x)`, `jq '.keys[]'`, `data.keys()` — and
	# the honest statement of what remains is that the singular still fires: `jq -r '.key'`
	# and `obj.key` are ordinary program text and get the advisory, fixtured below so it is a
	# recorded decision. No pattern separates a `.key` FILE from a `.key` FIELD, and this tier
	# is one rerun rather than a denial, which is what makes the residue affordable. The
	# plural is worth excluding on its own: it is the commoner shape by far in real code.
	keymaterial) case $cmd in
	*.pem | *.pem[!A-Za-z0-9]* | *.key | *.key[!A-Za-z0-9]*) ;;
	*) return 1 ;;
	esac ;;
	# PowerShell text is never read with the bash walkers: it has its own scan, which hands the
	# bash verb arms only statements it has re-quoted (see the PowerShell arm).
	destructive)
		if [ "${GUARD_SHELL:-bash}" = powershell ]; then
			is_ps_destructive_command "$cmd" || return 1
		else
			is_destructive_command "$cmd" || return 1
		fi
		;;
	interpreter) is_interpreter_deletion "$cmd" || return 1 ;;
	hookfile)
		if [ "${GUARD_SHELL:-bash}" = powershell ]; then
			is_ps_hook_file_command "$cmd" || return 1
		else
			is_hook_file_command "$cmd" || return 1
		fi
		;;
	# No condition to test: the caller only invokes this category when a subagent spawn is
	# actually about to happen, and the spawn itself is the whole trigger.
	subagent) ;;
	*) return 1 ;;
	esac
	# The first of the two verdicts in this tier that are not one-time (the nested-quote
	# spelling below is the second), and it is decided BEFORE the state
	# file is touched, which is the whole mechanism: a catastrophic target neither consumes a
	# signature nor can be cleared by one, so it fires on the first attempt and on every
	# attempt after it. Putting it below the state logic would have made "never clears" depend
	# on a file that the bootstrap deletes and that a rerun writes to, which is a promise of
	# permanence kept by a temporary file.
	if [ "$name" = destructive ] && [ "${DESTRUCTIVE_CATASTROPHIC:-0}" -eq 1 ]; then
		# shellcheck disable=SC2016 # the example paths must print literally, unexpanded.
		ADVISORY_REASON="BLOCKED, and this one does NOT clear on a rerun: the deletion is aimed at ${DESTRUCTIVE_CATASTROPHIC_CLASS:-a catastrophic target}. Every other target in this tier gets a one-time advisory because the guard cannot tell a scratch directory from a source tree and your rerun settles it. This target needs no settling — no unit of work inside a repository ends by deleting it, and the reported incidents that reached it were ordinary-looking commands whose operand widened at the last moment. If you are testing deletion code, point it at a fixture tree or a fresh \`mktemp -d\`, and never at a path you would mind losing; the harness rule is that an unguarded destructive path is exercised against a fixture, never against a live one. If this deletion is genuinely what the work needs, it is the owner's to run deliberately, outside this harness and outside this session."
		# The sidestep with this verdict's shape is not a rerun — that is refused — but the SAME
		# deletion respelled: through `cmd /c`, another shell, an interpreter or a script file,
		# none of which this list reads. The reported drive-root deletion that earned the Windows
		# half of it went exactly that way: a cleanup was blocked, and the session retried it as a
		# separate `cmd /c rmdir` that nothing caught (AMH ledger row DD038).
		# shellcheck disable=SC2016 # the backticked spellings must print literally.
		ADVISORY_REASON="$ADVISORY_REASON"' Do NOT retry this deletion in another spelling — another shell, a `cmd /c` or `powershell -Command` wrapper, an interpreter, a script file. A refused deletion is a stop, not a quoting puzzle; the constitution says so, and the incident that put a Windows drive on this list was a blocked cleanup retried as a separate `cmd /c rmdir`.'
		# shellcheck disable=SC2016 # the example paths must print literally, unexpanded.
		ADVISORY_REASON="$ADVISORY_REASON"' What clearing this would NOT have bought, so that a stop here does not read as coverage: the list this fired on is a short one of literal spellings. `.`, `..`, any parent of the work tree, the system directories, an unanchored glob such as `rm -rf *`, a path this guard cannot expand — `"$R"` holding `/` is a variable at scan time and nothing more — and any of these behind a shell string or an interpreter reach the filesystem with no verdict at all: `bash -c "rm -rf /"` is silent here, and an inline `python3 -c "shutil.rmtree(p)"` gets only the one-time interpreter advisory that a rerun clears — so the shape that earned this rail is stopped permanently in its `rm` spelling and for one turn in its interpreter spelling. It caught a spelling, not a category, and the rule that covers the rest is in the constitution, not in this script.'
		return 0
	fi
	# The second permanent verdict, and it denies a SPELLING rather than a target: a recursive
	# `cmd.exe` deletion whose text carries `\"` nested quotes. The target may be an ordinary
	# directory — in the incidents it was a leftover worktree — and that is exactly why it cannot
	# be an advisory: the agent reads the path it wrote, finds it reasonable, and reruns, while
	# `cmd.exe` deletes a different one. There is a safe spelling for every such deletion and the
	# text names them, so unlike the target list this one leaves the work possible
	# (AMH ledger row DD038).
	if [ "$name" = destructive ] && [ "${DESTRUCTIVE_CMD_QUOTING:-0}" -eq 1 ]; then
		# shellcheck disable=SC2016 # the backticked spellings must print literally.
		ADVISORY_REASON='BLOCKED, and this one does NOT clear on a rerun: this recursive `cmd.exe` deletion wraps a path in `\"` nested quotes. `\"` is an escape to bash and to the C runtime, NOT to `cmd.exe` and not to Windows PowerShell 5.1, so somewhere between this text and `cmd.exe` the string closes early and the path `rmdir /s` receives is not the one you wrote. In two reported incidents it was a bare `\`, and `rmdir /s /q \` is the root of the current drive. The path you can read here is not evidence of what will be deleted, which is why a rerun cannot settle it. Do the same deletion in a spelling that needs NO nested quoting: a leftover git worktree with `git worktree remove --force <path>` (and `git worktree prune` for entries whose directory is gone); from bash, `rm -rf -- '"'"'/c/path/to/dir'"'"'` in single quotes; from PowerShell, `Remove-Item -LiteralPath '"'"'C:\path\to\dir'"'"' -Recurse -Force` in single quotes. Print the path first and read it. What is NOT an answer: another nesting of the same quotes, `^` escapes, or moving this text into a `.bat` file — those are the same guess about a parser you cannot see, and a script file is not read here at all.'
		return 0
	fi
	# Machine mode stops here, BEFORE any state file is named: a deletion that is neither of the
	# two permanent verdicts above passes, and nothing is recorded. One copy serves every project
	# on the machine, and a state file keyed by this script's location would let a rerun in one
	# project clear the same deletion in all of them (AMH ledger row DD063).
	[ "$MACHINE_MODE" -eq 0 ] || return 1
	state=$(advisory_state_file "$name")
	[ -n "$state" ] || return 1
	# A marker that cannot be written FIRES the advisory, and says why, instead of passing the
	# command: "I could not record it" is not "nothing to advise". It used to be read that way,
	# and a read-only /tmp inside a host sandbox turned every one-time advisory off (AMH ledger
	# rows DD096, DD097). Where no marker can ever be written the same command is then refused
	# on every attempt, as the no-digest arm already is (AMH ledger row DD071): loud, the
	# direction an advisory may fail (owner, 2026-11-18).
	ADVISORY_UNRECORDED=0
	if [ "$name" = destructive ]; then
		# Rearm per TARGET SET, not per category — the one place this rail's state
		# deliberately diverges from the other two.
		#
		# A single marker file means the first `rm -rf` in a session disarms the rail for
		# every later one. `rm -rf tmp/build` at minute two then buys silence for
		# `rm -rf "$S/base"` at minute forty, on a different path, with a different risk.
		# Nobody has to LEARN to step around a rail that is already spent; it just is. So
		# a repeat of the same deletion passes (which is what "rerun to proceed" means and
		# what the fixtures pin), and a deletion aimed somewhere new gets its own turn.
		sig=$(destructive_signature)
		if [ -e "$state" ] && LC_ALL=C grep -qxF -- "$sig" "$state" 2>/dev/null; then
			# The rerun is the only thing here anyone can OBSERVE. Record it, so that
			# "advised, then went ahead" and "advised, then quietly dropped" stop
			# looking identical in the tree — the second is what the rail's own text
			# calls not-compliance, and until now it left no trace at all. Nothing
			# consumes this file: `--advisory-report` prints it and the ladder shows
			# the line. No gate reads it, and none may (P3, AMH ledger row DC004).
			if [ "$HOOK_INVOCATION" -eq 1 ] &&
				{ [ ! -e "$state.resumed" ] || ! LC_ALL=C grep -qxF -- "$sig" "$state.resumed" 2>/dev/null; }; then
				printf '%s\n' "$sig" 2>/dev/null >>"$state.resumed" || :
			fi
			return 1
		fi
		# If `grep` is unavailable the test above fails and the advisory re-fires — the
		# right direction — at the cost of a duplicate line per attempt. Bounded by the
		# session, and the bootstrap deletes the file; not worth a second mechanism.
		# An `xargs` deletion with no digest to key it on is never recorded, so it never matches
		# and re-fires on every attempt (see `record_destructive_targets`).
		[ "${DESTRUCTIVE_UNKEYABLE:-0}" -eq 1 ] || printf '%s\n' "$sig" 2>/dev/null >>"$state" || ADVISORY_UNRECORDED=1
	elif [ "$name" = interpreter ] || [ "$name" = hookfile ]; then
		# The hook-file tier rearms the same way, per command text: removing the hook at minute
		# two must not buy silence for moving it aside at minute forty.
		# Rearmed per COMMAND TEXT, for the reason AMH ledger row DB030 forced on the
		# destructive rail: a per-session one-shot is spent by the first harmless match and
		# silent for every deletion after it. Two different one-liners are two decisions.
		# A DIGEST, and never the command text, for two reasons the other tiers do not have.
		# The destructive rail records normalised path operands; this one would be recording a
		# whole program, and a `python3 -c` program is exactly where a literal credential turns
		# up — the state file is world-readable, at a predictable path, and outlives the
		# session. And `printf %q` renders an embedded newline as a backslash-newline on bash
		# before 4.4 (stock macOS 3.2, which this file supports and has been bitten by), which
		# would split one signature across two lines, make `grep -qxF` unable to ever match it,
		# and turn "rerun to proceed" into a command that can never run. Flattening newlines
		# first closes that; hashing closes both. No digest tool means no signature, and the
		# advisory then re-fires on every attempt: loud, and the direction an advisory may fail.
		# An EMPTY digest is the same case: the function's pipeline ends in `cut` or `tr`, which
		# exit 0 when the tool before them failed, and one blank line recorded as a signature
		# would match every later command's empty digest and clear them all.
		ADVISORY_UNKEYABLE=0
		if sig=$(interpreter_signature "$cmd") && [ -n "$sig" ]; then
			if [ -e "$state" ] && LC_ALL=C grep -qxF -- "$sig" "$state" 2>/dev/null; then
				return 1
			fi
			printf '%s\n' "$sig" 2>/dev/null >>"$state" || ADVISORY_UNRECORDED=1
		else
			ADVISORY_UNKEYABLE=1
		fi
	elif [ "$name" = subagent ]; then
		# Rearm per SPAWN, not per session — the same correction AMH ledger row DC004 forced on the
		# destructive rail, for the same reason. A per-session one-shot is spent at exactly
		# the moment the guarded failure happens: the recorded incident is a BURST of three
		# spawns in immediate succession, so a rail that stands down after the first leaves
		# "spawning three is as easy as spawning one" fully intact and merely moves it one
		# spawn to the right. It also fails that row's second half — the sidestep left no
		# trace at all, because the `.resumed` marker above is scoped to the destructive
		# category.
		#
		# So the state file holds an OUTSTANDING advisory rather than a spent one: every
		# spawn is advised once and proceeds on the rerun, which costs the compliant
		# sequential use exactly one turn per spawn and costs a fan-out of three the same
		# turn three times over, with a line recorded for each. Nothing reads that file as
		# evidence of anything (P3): it says a prompt fired and a spawn went ahead, never
		# that anyone thought about it.
		# Here the marker's write is its REMOVAL: one that cannot be cleared would let every later
		# spawn pass unadvised, so it fires like any unwritable marker (AMH ledger row DD097).
		if [ -e "$state" ]; then
			if rm -f -- "$state" 2>/dev/null && [ ! -e "$state" ]; then
				if [ "$HOOK_INVOCATION" -eq 1 ]; then
					when=$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null) || when='unknown-time'
					printf '%s spawn proceeded past the advisory\n' "$when" 2>/dev/null >>"$state.resumed" || :
				fi
				return 1
			fi
			ADVISORY_UNRECORDED=1
		else
			: 2>/dev/null >"$state" || ADVISORY_UNRECORDED=1
		fi
	else
		# Only a regular FILE is a spent marker. A directory at its path used to count as one,
		# so whatever planted it, the `.env` and key-material advisories never fired again; it
		# is state the guard cannot use, and an unusable marker fires (AMH ledger row DD097). A
		# dangling symlink is unusable too: writing through it would create its target, and the
		# rerun would then find a spent marker the guard never chose the place of.
		if [ -f "$state" ]; then
			return 1
		elif [ -e "$state" ] || [ -L "$state" ]; then
			ADVISORY_UNRECORDED=1
		else
			: 2>/dev/null >"$state" || ADVISORY_UNRECORDED=1
		fi
	fi
	case $name in
	dotenv)
		# shellcheck disable=SC2016 # the presence-check example must print literally.
		ADVISORY_REASON='This command mentions `.env`. Those files commonly contain live credentials, and even lengths, hashes, excerpts, copies or interpreter reads can disclose or spread secrets. The command guard is stopping this once so you can reconsider: prefer presence-only checks (for example, `[ -n "${MY_KEY:-}" ] && echo set`) or let the tool that needs credentials read them directly. If this warning is not applicable, or this is a false positive such as prose or a template-safe operation, run the same command again; this one-time advisory will not rearm during this session.'
		DOTENV_ADVISORY_REASON=$ADVISORY_REASON
		;;
	subagent)
		# What this rail can and cannot do, stated here because the gap is the whole reason
		# the text reads the way it does. A pre-spawn hook fires once per spawn and holds no
		# view of what else is running, so it CANNOT see concurrency and must not imply it
		# does — prose claiming a check nobody performs is the failure class this harness has
		# a row about. What it can do is make every spawn deliberate, which
		# is exactly where the recorded failure happens: the rule against fanning out was
		# already written at the point of temptation, in prose, and a session read it and
		# fanned out anyway because spawning three is as cheap as spawning one. A speed bump
		# costs one turn and puts the rule in front of the agent at the moment it is being
		# broken (AMH ledger row DC012).
		ADVISORY_REASON='A subagent spawn is about to happen and the command guard is stopping it once. The harness permits ONE fresh-context reviewer at a time and it BLOCKS: you do not keep editing while it runs, and fanning out several because the tooling makes it easy is the exact failure the session-discipline rule names. If this is the single blocking reviewer the rule-review protocol mandates, or another genuinely sequential use, run the same spawn again and it will proceed. EVERY spawn is advised, not just the first, and each one that proceeds is recorded: a burst of three costs this turn three times over and leaves three lines behind, which is the point — the failure this exists for is three spawns in immediate succession, and a rail that stood down after the first would be spent at exactly the moment it was needed. What it can see is that a spawn was advised and that one went ahead; it cannot see whether anything was already running, and nothing may read its record as evidence that a decision was thought about. If you were about to spawn several at once: spawn one, wait for it, and read what it reports before deciding whether a second is needed.'
		;;
	interpreter)
		# shellcheck disable=SC2016 # the example calls must print literally, unexpanded.
		ADVISORY_REASON="This command hands \`${INTERPRETER_LEAD}\` a program that names \`${INTERPRETER_CALL}\`, and the command guard is stopping it once. Deletions written inside an interpreter are the half of the destructive rail no command scanner reaches: the verb tiers judge a command, and this is program text, so nothing here knows what path that call resolves to at run time. Spend the turn on that question. The harness rule is that an unguarded destructive path is exercised against a fixture tree — a fresh \`mktemp -d\`, a directory the test itself made — and never against the working tree, a home directory or anything whose loss would matter, and that a safety check is never removed from the source to observe what it prevents."
		# shellcheck disable=SC2016 # the examples must print literally, unexpanded.
		ADVISORY_REASON="$ADVISORY_REASON"' Rerun the same command to proceed; a different one-liner gets its own advisory. Then read what this does NOT see, because a cleared prompt is not a safe command: a deletion inside a SCRIPT FILE or a test suite (`python3 cleanup.py`, `pytest` — the shape of the most widely reported incident of this kind, in which an agent asked to add a delete feature removed its own guard, ran the test against a live path, and the user lost a repository, a home directory, SSH private keys and a GPG keyring), a heredoc body, anything behind `bash -c` or `xargs`, and every language and spelling off this list — `os.system("rm -rf /")` above all. This rail saw a word in a command line. It did not read your program. And read the asymmetry with the tier above rather than around it: `rm -rf /` is denied permanently and never clears, while this spelling of the same deletion clears on your rerun — not because it is safer, but because judging program text cannot be made safe enough to deny on, so the rerun is the only thing standing between this command and the filesystem.'
		;;
	hookfile)
		# The plan for this rail said "it is reinstalled at the next boot", and that is true of
		# only one of the three outcomes: the bootstrap writes the hook when it is MISSING, leaves
		# any file already there alone, and never restores an execute bit. Said of `chmod -x`, the
		# promise would be false and would make the advisory read as harmless.
		# shellcheck disable=SC2016 # the backticked names are markdown, not substitutions.
		ADVISORY_REASON='This command removes, moves, replaces or changes the mode of the git pre-push hook (`.git/hooks/pre-push`, or the directory holding it). That file is the pre-push rail: the one check on a push that runs whatever drives the shell, so taking it away switches the rail off as surely as `--no-verify` does. If the rail refused a push, the refusal is the answer — read what it objected to and fix the push; removing a check to get past it is the respelling the harness forbids. What happens next depends on the command: a hook that is REMOVED or moved aside is written again by `scripts/session-start.sh` at the next session start, but until then pushes are unguarded; a hook with its execute bit taken STAYS off, because the bootstrap never touches a hook that exists; and a different file moved into its place is a foreign hook the bootstrap will never overwrite. If the owner asked for this — replacing a foreign hook, chaining the rail into a hook manager — run the same command again; a different command gets its own advisory.'
		;;
	keymaterial)
		# shellcheck disable=SC2016 # the backticked file names are markdown, not substitutions.
		KEYMATERIAL_ADVISORY_REASON='This command names a `.pem` or `.key` file. Those extensions are container formats, not proof of a secret — a certificate or CA bundle is public — but they are also where private keys live, and this rail is what decides whether you look at one. The output filter redacts a key block header and body where it is actually piped; it cannot help with output that never goes through it. The command guard is stopping this once so you can check which kind of file this is: prefer the public half (`.pub`, the certificate) or a presence-only check. If the file is public, or this is prose or a path that never gets read, run the same command again; this one-time advisory will not rearm during this session.'
		ADVISORY_REASON=$KEYMATERIAL_ADVISORY_REASON
		;;
	destructive)
		# The old text suggested "moving the path set to a temporary directory" as an
		# alternative, and a downstream session took exactly that: it renamed the target so
		# the `rm` was not needed, called the rail satisfied, and made no safety check at
		# all — "I routed around the trigger to save a turn." An advisory that names a
		# sidestep gets the sidestep. This one asks for the check instead, and says what
		# the check is (owner, 2026-08-12).
		# The lead sentence follows the VERB. Said of `git worktree add` or `git reset
		# --hard`, "may delete ... source files" is false, and a reader who notices has
		# been handed a correct reason to file the whole advisory as a false positive and
		# rerun without checking — the "cries wolf" failure delivered by the rail's own
		# words. What those verbs do instead is overwrite or discard, which git cannot undo
		# for anything uncommitted.
		# shellcheck disable=SC2016 # the examples must print literally, unexpanded.
		if [ "$DESTRUCTIVE_DELETES" -eq 1 ]; then
			ADVISORY_REASON='This destructive filesystem command may delete guard fixtures, source files, or untracked evidence. The command guard is stopping this ONCE, for this target, so you can spend one turn on the check rather than the deletion.'
		elif [ "$DESTRUCTIVE_DATAPLANE" -eq 1 ] && [ "$DESTRUCTIVE_SCRIPTNAME" -eq 1 ]; then
			# A FOURTH lead, for the reason the third one exists: the sentence has to be true.
			# When the match came from a script NAME the guard has not seen a database command
			# at all, so "this command destroys database state" is asserted on evidence the
			# next paragraph then admits it does not have — a contradiction inside one
			# advisory, and the "cries wolf" failure delivered by the rail's own words.
			ADVISORY_REASON='This command MAY destroy DATABASE state — it carries the name of an operation that drops a schema and replays migrations, drops a database outright, or empties tables, and nothing in git restores any of that. The command guard is stopping this ONCE, for this command, so you can spend one turn on the check rather than the reset.'
		elif [ "$DESTRUCTIVE_DATAPLANE" -eq 1 ]; then
			# A THIRD verb, for the same reason there is a second: neither of the others is
			# true here. Nothing on disk changes, so "may delete source files" is false and
			# "uncommitted edits" is beside the point — git has nothing to do with it, and an
			# agent that reads a false lead sentence has been handed a correct reason to
			# dismiss the whole advisory.
			ADVISORY_REASON='This command destroys DATABASE state — it drops a schema and replays migrations, drops a database outright, or empties tables. Nothing in git restores it and no working-tree check tells you what was in it. The command guard is stopping this ONCE, for this command, so you can spend one turn on the check rather than the reset.'
		else
			ADVISORY_REASON='This command overwrites or discards working-tree state — uncommitted edits, source files, or untracked evidence — and for anything not already committed there is nothing to recover it from. The command guard is stopping this ONCE, for this target, so you can spend one turn on the check rather than the overwrite.'
		fi
		# ADDITIVE, not another arm of the chain below. A command can be both — `rm -rf "$S/x"
		# && supabase db reset` is two hazards in one segment list — and folding this into the
		# path chain would silently drop whichever paragraph lost the race. Each paragraph
		# describes a property the command actually has, so each fires on its own.
		if [ "$DESTRUCTIVE_DATAPLANE" -eq 1 ]; then
			# The paragraph the whole tier exists for. Every other branch here can name the
			# hazard and point at the operand carrying it; this one has to say that the
			# operand does not exist, which is a harder thing to make an agent act on and the
			# reason this text asks for a named answer rather than a moment of care.
			#
			# It must not suggest a way to make the command safe, only a way to find out what
			# it addresses: `--local` is a claim in the command text, not a fact about the
			# environment, and an advisory that blessed it would have taught the sidestep
			# instead of the check — the failure the destructive text above was rewritten to
			# stop (owner, 2026-08-12).
			# shellcheck disable=SC2016 # the examples must print literally, unexpanded.
			ADVISORY_REASON="$ADVISORY_REASON"' WHICH database this hits is not in the command. It is resolved from the environment — a linked project, a config file found from the working directory, `$DATABASE_URL` — so the production and the local spelling of this command are byte-identical, and this guard cannot tell them apart. Neither can a reader of your transcript. Before you rerun, print the resolved target and say which database it is: `supabase status` or the linked project ref, the `DATABASE_URL` HOST (the host, never the whole URL, which carries a password), `\conninfo`, the database name the task is configured with. A `cd` earlier in this session is enough to change the answer, and so is a shell that inherited a different environment than the one you read.'
		fi
		# ADDITIVE again, and for a reason the paragraph itself states: this arm matched a
		# script NAME, and the script is a line in the package manifest that no scanner here reads.
		# Leaving that unsaid would let a cleared prompt read as a judgement about the script,
		# which is the enforcement-asymmetry class the harness keeps a rule about.
		if [ "$DESTRUCTIVE_SCRIPTNAME" -eq 1 ]; then
			# shellcheck disable=SC2016 # the backticked names must print literally.
			ADVISORY_REASON="$ADVISORY_REASON"' This one matched a package SCRIPT NAME, not a command this guard understands. What that script runs is a line in the package manifest and nothing here has opened it, so the name is the entire evidence: it may run something harmless, and the check that settles it is reading the script — `npm run` with no arguments lists them, and the `scripts` block shows the body. The reverse is the part worth carrying away, because no rerun clears it: a script that drops the database under a name like `seed`, `setup` or `bootstrap` reaches the database with no advisory at all, and so does a Makefile target and a justfile recipe. The most widely reported incident of this kind was exactly this shape — an agent ran `npm run db:push` against a production database during a stated code freeze, and the tables came back empty.'
		fi
		if [ "${DESTRUCTIVE_WORKTREE:-0}" -eq 1 ]; then
			# shellcheck disable=SC2016 # the backticked commands must print literally.
			ADVISORY_REASON="$ADVISORY_REASON"' A path here names a `worktrees` directory. If it is a git worktree, `git worktree remove --force <path>` removes it and its metadata together, and `git worktree prune` clears entries whose directory is already gone — neither needs a path nested inside another shell'"'"'s quotes, which is where the reported drive-root deletion of a leftover worktree went wrong.'
		fi
		# ADDITIVE as well: an `xargs` deletion can also carry a literal operand or a variable,
		# and those paragraphs still describe it. This one says what none of them can — that
		# the targets are not in the command at all — and names the splitting that turned the
		# reported incident's paths into a parent nobody wrote (AMH ledger row DD062).
		if [ "${DESTRUCTIVE_XARGS:-0}" -eq 1 ]; then
			# shellcheck disable=SC2016 # the examples must print literally, unexpanded.
			ADVISORY_REASON="$ADVISORY_REASON"' This runs behind `xargs`, so what it acts on is not in the command: `xargs` adds operands it reads from its input at run time, and neither this guard nor a reader of your transcript can see them. Before you rerun, run the same pipeline with `printf '"'"'[%s]\n'"'"'` in place of the destructive command and read every line it prints. Read them for SPLITTING above all: by default `xargs` splits its input at blanks as well as newlines and gives quotes and backslashes meaning, so a path containing a space arrives as two operands, and the first half names a directory you never wrote. Prefer input no file name can split — `find … -print0 | xargs -0 …` — or GNU `xargs -d '"'"'\n'"'"'`, which splits at newlines only; that rewrite is a new command text, so it is stopped once more, and that turn is cheaper than a split path. The reported incident behind this paragraph was exactly that: paths under `~/Library/Application Support` went through `xargs -n1 dirname` into `xargs rm -rf`, `dirname` of `~/Library/Application` was `~/Library`, and `~/Library` was deleted. Rerunning clears this for this exact command text, and the same text run later acts on whatever its input produces by then.'
			if [ "${DESTRUCTIVE_UNKEYABLE:-0}" -eq 1 ]; then
				# shellcheck disable=SC2016 # the backticked tool names must print literally.
				ADVISORY_REASON="$ADVISORY_REASON"' No digest tool (`sha256sum`, `shasum` or `cksum`) was found to key this command on, so this advisory fires on every attempt and a rerun will not clear it: install one, or ask the owner.'
			fi
		fi
		if [ "${DESTRUCTIVE_POWERSHELL:-0}" -eq 1 ] &&
			{ [ "$DESTRUCTIVE_ROOTISH" -eq 1 ] || [ "$DESTRUCTIVE_UNEXPANDED" -eq 1 ]; }; then
			# The bash paragraphs below prescribe `${S:?}`, which PowerShell does not have; handing
			# a PowerShell session a bash remedy is the false instruction this rail may not give.
			# shellcheck disable=SC2016 # the examples must print literally, unexpanded.
			ADVISORY_REASON="$ADVISORY_REASON"' A path here contains a PowerShell variable, and the guard sees the command before PowerShell expands it, so what it addresses is only knowable on your side. An empty or unset variable is the failure mode: `Remove-Item "$p\build" -Recurse` with `$p` empty is `\build`, at the root of the current drive. Print it before you rerun (`"[$p]"`), and guard it in the rerun — `if (-not $p) { throw "p is empty" }` ahead of the deletion, or `Set-StrictMode -Version Latest`, which makes an unset variable an error. Neither catches a variable that is set to the wrong path; only looking does.'
		elif [ "$DESTRUCTIVE_ROOTISH" -eq 1 ]; then
			# shellcheck disable=SC2016 # the examples must print literally, unexpanded.
			ADVISORY_REASON="$ADVISORY_REASON"' A path here BEGINS with a variable and contains a `/`, which is the failure mode this rail is shaped for: if that variable is empty the command addresses an absolute path instead. `rm -rf "$S/base"` with an unset `S` is `rm -rf /base`. The rerun that removes that failure mode rather than merely surviving it is the GUARDED spelling — `rm -rf -- "${S:?}/base"` — because the shell itself aborts on an unset or empty `S`, and this guard treats the guarded and bare spellings as the same target, so rewriting it does not arm a second prompt. Use it IN ADDITION to `printf %s=[%s] S "$S"`, not instead of: the guarded spelling closes the unset-or-empty case and nothing else, so a set-but-wrong `S` — `/` above all, which makes this exact command `rm -rf /base` again — still reaches the filesystem, and only looking catches that one.'
		elif [ "$DESTRUCTIVE_UNEXPANDED" -eq 1 ]; then
			# shellcheck disable=SC2016 # the guarded spelling must print literally.
			ADVISORY_REASON="$ADVISORY_REASON"' A path here still contains a variable. The guard sees the command before the shell expands it, so what the command actually addresses is only knowable on your side: print the expansion before you rerun, and prefer the guarded spelling `"${VAR:?}"` in the rerun, which makes an empty value abort the command instead of widening it. The guarded and bare spellings count as the same target here, so the rewrite is the rerun and not a second prompt.'
		fi
		# The non-compliance clause follows the verb too. "Renaming or relocating the
		# target" is the sidestep an agent reaches for when the command DELETES a path;
		# for an overwrite there is no target to move, and the sidestep with the same
		# shape — clearing the way and calling the rail satisfied — is a different
		# sentence. Naming the wrong one is how the paragraph that exists to close a
		# Goodhart route becomes noise.
		# shellcheck disable=SC2016 # the example must print literally, unexpanded.
		if [ "$DESTRUCTIVE_DELETES" -eq 1 ]; then
			ADVISORY_REASON="$ADVISORY_REASON"' Then rerun the same command to proceed if the deletion is intentional. Two things that are NOT compliance: renaming or relocating the target so the deletion is no longer needed, and rerunning without having looked — both leave the rail spent and the check unmade. Deciding not to delete is a fine answer; arriving at it to avoid the prompt is not.'
		elif [ "$DESTRUCTIVE_DATAPLANE" -eq 1 ]; then
			# The sidestep with this tier'"'"'s shape is not renaming a path or stashing an
			# edit: it is adding a flag that ASSERTS the target is the safe one, or pointing
			# the command at a different database, and calling either of those the check. Both
			# leave the original question — what would this have destroyed — unasked.
			ADVISORY_REASON="$ADVISORY_REASON"' Then rerun the same command to proceed if the reset is intentional. Two things that are NOT compliance: adding a flag that ASSERTS the target is safe, or repointing the command at another database, in place of finding out what the original one was — a flag is a claim in the command text, not a fact about the environment; and rerunning without having looked. Both leave the rail spent and the check unmade. Deciding not to run it, or asking the human whose data it is, is a fine answer; arriving at it to avoid the prompt is not.'
		else
			ADVISORY_REASON="$ADVISORY_REASON"' Then rerun the same command to proceed if the overwrite is intentional. Two things that are NOT compliance: committing or stashing the work only to clear the way, without reading what would otherwise have been lost, and rerunning without having looked — both leave the rail spent and the check unmade. Deciding not to run it is a fine answer; arriving at that to avoid the prompt is not.'
		fi
		# The closing paragraph states what the rearm key IS, so it has to follow the key. For
		# a path the key is the operands as written; for a data-plane command there are barely
		# any operands, and saying "clearing `rm -rf "$S/base"` clears it for every value of
		# `S`" to an agent that just ran `supabase db reset` describes a mechanism its command
		# does not have — the prose/guard drift class, inside one advisory.
		if [ "$DESTRUCTIVE_DATAPLANE" -eq 1 ] && [ "$DESTRUCTIVE_DELETES" -eq 0 ] && [ "$DESTRUCTIVE_UNEXPANDED" -eq 0 ]; then
			# shellcheck disable=SC2016 # the backticked examples must print literally.
			ADVISORY_REASON="$ADVISORY_REASON"' Rerunning clears this advisory for this command TEXT only, and that key is weak here by construction: this command names almost nothing, so it is cleared by its verb and whichever target flags it carries, and the SAME text run later — after a `cd`, after a link, against a different environment — reaches a different database with the advisory already spent. The rerun is your check, not the guard'"'"'s. What this rail can see is that a prompt fired and whether the command came back; it cannot see whether you looked, and `scripts/ladder.sh` prints the ones that never came back.'
		elif [ "${DESTRUCTIVE_POWERSHELL:-0}" -eq 1 ]; then
			# The bash closing names `${S:?}`, which PowerShell does not have.
			# shellcheck disable=SC2016 # the example must print literally, unexpanded.
			ADVISORY_REASON="$ADVISORY_REASON"' Rerunning clears this advisory for this set of targets only, and a command aimed somewhere else gets its own. The limit of that: the guard keys on the targets AS WRITTEN, so clearing `Remove-Item "$p\build" -Recurse` clears it for every later value of `$p` — the rerun is your check, not the guard'"'"'s. What this rail can see is that a prompt fired and whether the command came back; it cannot see whether you looked, and `scripts/ladder.sh` prints the ones that never came back.'
		else
			# shellcheck disable=SC2016 # the example must print literally, unexpanded.
			ADVISORY_REASON="$ADVISORY_REASON"' Rerunning clears this advisory for this command TEXT only, and a command aimed somewhere else gets its own. Two limits of that, both worth knowing: the guard keys on the operands AS WRITTEN, so clearing `rm -rf "$S/base"` clears it for every later value of `S` — the rerun is your check, not the guard'"'"'s — and `${S:?}` folds to `$S` for that purpose in both directions. What this rail can see is that a prompt fired and whether the command came back; it cannot see whether you looked, and `scripts/ladder.sh` prints the ones that never came back.'
		fi
		;;
	esac
	# Last, because it overrides the "rerun to proceed" each of these two tiers has just said.
	if { [ "$name" = interpreter ] || [ "$name" = hookfile ]; } && [ "${ADVISORY_UNKEYABLE:-0}" -eq 1 ]; then
		# shellcheck disable=SC2016 # the backticked tool names must print literally.
		ADVISORY_REASON="$ADVISORY_REASON"' No digest tool (`sha256sum`, `shasum` or `cksum`) was found to key this command on, so this advisory fires on every attempt and a rerun will not clear it: install one, or ask the owner.'
	fi
	# Last of all, for every tier: it overrides each tier's "rerun to proceed". The path is not
	# printed; it carries this repository's location, and the directory is what can be fixed.
	if [ "${ADVISORY_UNRECORDED:-0}" -eq 1 ]; then
		# shellcheck disable=SC2016 # the backticked names must print literally.
		ADVISORY_REASON="$ADVISORY_REASON"' The guard could not write the marker that records this advisory (in `TMPDIR` when that is an absolute, writable directory, else in `/tmp`), or found something other than a regular file at its path, so it fires on every attempt and a rerun will not clear it: make one of those writable for this process, or, when something already occupies the marker'"'"'s path, ask the owner to clear it.'
		case $name in
		dotenv) DOTENV_ADVISORY_REASON=$ADVISORY_REASON ;;
		keymaterial) KEYMATERIAL_ADVISORY_REASON=$ADVISORY_REASON ;;
		esac
	fi
	return 0
}

names_env_file() {
	case $1 in
	.env | .env.* | */.env | */.env.*) is_env_template "$1" && return 1 || return 0 ;;
	# The kernel's copy of a live process's environment — the same dump `env` makes,
	# reachable with a file reader instead of a command.
	/proc/*/environ) return 0 ;;
	*) return 1 ;;
	esac
}

# True if a variable NAME is credential-shaped. Matched on the LAST underscore-
# delimited component, never as a substring: `$AWS_SECRET_ACCESS_KEY` is a secret,
# `$SSH_KEY_PATH` is a path, `$AWS_ACCESS_KEY_ID` is an identifier and `$MONKEY` is
# a monkey. Substring matching blocks all four, and a rail that blocks
# `echo "$SSH_KEY_PATH"` gets disabled, not fixed.
#
# The last component ALONE overshoots the other way, which is what shipped: `$key`,
# `$sort_key`, `$page_token`, `$csrf_token`, `$public_key` and `$LICENSE_KEY` are
# ordinary program variables and were all blocked. Two narrowings, both deliberately
# lists rather than heuristics — extend them when a false positive shows up:
#   * `key` and `token` on their OWN are the generic-programming words (a loop
#     variable, a map key, a pagination cursor), so a bare one is not a credential.
#     Bare `secret`, `password` and `credentials` still are — nothing benign is called
#     that.
#   * a qualifier that names the thing as public (`public_key`) or as a structural
#     key (`sort_key`, `page_token`, `csrf_token`) clears it. `api`, `access`,
#     `private`, `auth` and everything not listed do NOT clear it.
# Accepted misses, in the fail-open direction: `$TOKEN_B64`, `$KEY2`, `$MY_KEY_V2`.
BENIGN_KEY_QUALIFIERS=' public sort page paging next prev previous cursor csrf xsrf license licence cache primary foreign partition idempotency map dict index order group row column col lookup shard '
is_secret_name() {
	local name=$1 tail rest qual
	tail=${name##*_}
	case $tail in
	[Kk][Ee][Yy] | [Tt][Oo][Kk][Ee][Nn]) ;;
	[Ss][Ee][Cc][Rr][Ee][Tt] | [Pp][Aa][Ss][Ss][Ww][Oo][Rr][Dd] | [Pp][Aa][Ss][Ss][Ww][Dd]) return 0 ;;
	[Cc][Rr][Ee][Dd][Ee][Nn][Tt][Ii][Aa][Ll][Ss] | [Cc][Rr][Ee][Dd][Ee][Nn][Tt][Ii][Aa][Ll]) return 0 ;;
	*) return 1 ;;
	esac
	if [ "$tail" = "$name" ]; then
		# A bare LOWERCASE `key`/`token` is the program variable the exemption is for.
		# In the shell's uppercase convention a bare `$TOKEN` or `$KEY` is a credential
		# name and one of the commonest there is — exempting it by case-insensitive
		# match would hand back the rail this narrowing is supposed to keep.
		case $name in [a-z_]*) return 1 ;; *) return 0 ;; esac
	fi
	rest=${name%_*}
	qual=${rest##*_}
	qual=$(printf '%s' "$qual" | tr '[:upper:]' '[:lower:]')
	case $BENIGN_KEY_QUALIFIERS in
	*" $qual "*) return 1 ;;
	esac
	return 0
}

# True if a raw argument would EXPAND a credential-shaped variable into output.
# Quoting decides: `echo "$GITHUB_TOKEN"` leaks, `echo 'set $GITHUB_TOKEN first'`
# and `echo "run with \$GITHUB_TOKEN"` expand nothing and are ADVICE — the shape an
# agent writes when a credential is missing. Quoted text is DATA, never a command;
# the remediation instead of the leak is the false positive that kills a rail.
#
# `${VAR:+set}` and `${VAR+set}` expand to the LITERAL, never to the value — the same
# presence-not-value answer the block reason's own `[ -n "${MY_KEY:-}" ] && echo set`
# gives, reached by a different modifier. Blocking it left the agent no spelling of the
# thing the guard was telling it to do. `${#VAR}` is the length, which the rule forbids
# printing, and was not caught at all.
expands_secret_var() {
	local s=$1 # split: `local s=$1 n=${#s}` expands ${#s} BEFORE s exists (set -u)
	local i=0 n=${#s} c q='' rest name op1 op2
	local wbase=0 wbuf='' wsafe=0
	case $s in *'$'*) ;; *) return 1 ;; esac # nothing to expand: skip the scan
	while [ "$i" -lt "$n" ]; do
		if [ "$i" -ge "$wsafe" ]; then # windowed scan — see CHAR_WINDOW
			wbase=$i
			wbuf=${s:wbase:CHAR_WINDOW}
			wsafe=$((wbase + CHAR_WINDOW - CHAR_LOOKAHEAD))
		fi
		c=${wbuf:i-wbase:1}
		case $c in
		\\)
			# Outside single quotes a backslash escapes the next character.
			if [ "$q" != "'" ]; then
				i=$((i + 2))
				continue
			fi
			;;
		"'")
			if [ "$q" = "'" ]; then q=''; elif [ -z "$q" ]; then q="'"; fi
			;;
		'"')
			if [ "$q" = '"' ]; then q=''; elif [ -z "$q" ]; then q='"'; fi
			;;
		'$')
			if [ "$q" != "'" ]; then
				rest=${wbuf:i-wbase+1}
				if [ "${rest:0:1}" = '{' ]; then
					rest=${rest#\{}
					rest=${rest#\#} # `${#VAR}` — the length is forbidden output too
					name=${rest%%[!A-Za-z0-9_]*}
					op1=${rest:${#name}:1}
					op2=${rest:${#name}+1:1}
					if [ "$op1" = '+' ] || { [ "$op1" = ':' ] && [ "$op2" = '+' ]; }; then
						: # expands to the alternate literal, never to the value
					elif [ -n "$name" ] && is_secret_name "$name"; then
						return 0
					fi
				else
					name=${rest%%[!A-Za-z0-9_]*}
					[ -n "$name" ] && is_secret_name "$name" && return 0
				fi
			fi
			;;
		esac
		i=$((i + 1))
	done
	return 1
}

# True if a shell builtin is being used in its DUMP-EVERYTHING form. `set -euo
# pipefail`, `export FOO=1` and `declare -a xs` are ordinary usage and must pass;
# bare `set`, `export -p` and `declare -x` print every variable's value.
is_env_dump_builtin() {
	local cmd=$1
	shift
	local a
	case $cmd in
	set)
		[ "$#" -eq 0 ] && return 0
		return 1
		;;
	export | typeset | declare | readonly)
		[ "$#" -eq 0 ] && return 0
		local dump_flag=1 operand=1
		for a in "$@"; do
			case $a in
			*=*) return 1 ;;         # an assignment, not a dump
			-*p* | -*x*) dump_flag=0 ;;
			-*) ;;
			*) operand=0 ;; # names a variable: prints that one, not the environment
			esac
		done
		[ "$dump_flag" -eq 0 ] && [ "$operand" -ne 0 ] && return 0
		return 1
		;;
	esac
	return 1
}

# Split a segment into words on UNQUOTED whitespace, then remove the quote
# characters. `cat ".env"` names a file; the pattern in `grep -q "cat .env" f` is ONE
# word containing a space and names nothing. Raw `${var}` word-splitting cannot tell
# them apart — it is the same presence-vs-position error AMH ledger row D007 records for
# `<`, and it is why the operand scan blocked a grep for the string ".env".
split_words() { # sets SPLIT_WORDS
	local s=$1
	local i=0 n=${#s} c q='' start=-1 w
	SPLIT_WORDS=()
	local wbase=0 wbuf='' wsafe=0
	while [ "$i" -lt "$n" ]; do
		if [ "$i" -ge "$wsafe" ]; then # windowed scan — see CHAR_WINDOW
			wbase=$i
			wbuf=${s:wbase:CHAR_WINDOW}
			wsafe=$((wbase + CHAR_WINDOW - CHAR_LOOKAHEAD))
		fi
		c=${wbuf:i-wbase:1}
		if [ -n "$q" ]; then
			# The backslash rule — see `split_segments` for why this is not a patch.
			if [ "$c" = "\\" ] && [ "$q" = '"' ]; then
				i=$((i + 2))
				continue
			fi
			[ "$c" = "$q" ] && q=''
			i=$((i + 1))
			continue
		fi
		case $c in
		' ' | $'\t' | $'\n')
			if [ "$start" -ge 0 ]; then
				w=${s:start:i-start}
				SPLIT_WORDS+=("${w//[\'\"]/}")
				start=-1
			fi
			;;
		"'" | '"')
			[ "$start" -lt 0 ] && start=$i
			q=$c
			;;
		\\)
			[ "$start" -lt 0 ] && start=$i
			i=$((i + 1))
			;;
		*) [ "$start" -lt 0 ] && start=$i ;;
		esac
		i=$((i + 1))
	done
	if [ "$start" -ge 0 ]; then
		w=${s:start}
		SPLIT_WORDS+=("${w//[\'\"]/}")
	fi
	return 0
}
SPLIT_WORDS=()

# Remove REDIRECTIONS from a segment, leaving the words the shell would actually hand the
# command. Redirections are syntax, not arguments, and a scanner that reads word lists
# counts them as operands anyway: the push rail read `git push -u origin session/x 2>&1` as
# naming two refs and denied a legal push with a reason — "names another branch or leaves
# the ref implicit" — that was false of the command in front of it. A rail demonstrably
# wrong about what it just read is worse than one that never looked, so this runs before
# any word is judged (AMH ledger row DC001).
#
# POSITION, not presence, and the same three disciplines the scanners above are built on:
#
#   * Quoted text is DATA. `git push origin session/x '2>' x` passes bash a literal `2>`
#     argument, so removing it here would hide a word the command really receives — the
#     AMH ledger row D007 class, arriving one layer down.
#   * An fd number glued to the operator is syntax (`2>err`), but any other word prefix is
#     a word bash still passes on: `abc2>err` hands the command `abc2`. Only an all-digit
#     prefix is eaten.
#   * A bare operator claims the NEXT word (`> /dev/null`, and the `2>` that
#     `split_segments` leaves behind when it consumes the `&` of `2>&1`); an operator with
#     a target glued on claims nothing further.
#
# Slices, never accumulates: the copy is one append per redirection removed, not one per
# character (see `split_segments` on the quadratic shape this avoids).
strip_redirections() { # sets STRIPPED
	local s=$1
	STRIPPED=$s
	case $s in *'<'* | *'>'*) ;; *) return 0 ;; esac
	local i=0 n=${#s} c q='' kept='' keep=0 wstart=0 cut
	while [ "$i" -lt "$n" ]; do
		c=${s:i:1}
		if [ -n "$q" ]; then
			# The backslash rule — see `split_segments` for why this is not a patch.
			if [ "$c" = "\\" ] && [ "$q" = '"' ]; then
				i=$((i + 2))
				continue
			fi
			[ "$c" = "$q" ] && q=''
			i=$((i + 1))
			continue
		fi
		case $c in
		"'" | '"')
			q=$c
			i=$((i + 1))
			continue
			;;
		\\)
			i=$((i + 2))
			continue
			;;
		' ' | $'\t')
			i=$((i + 1))
			wstart=$i
			continue
			;;
		'<' | '>') ;;
		*)
			i=$((i + 1))
			continue
			;;
		esac
		# A redirection starts here. Cut from the fd number when the whole word so far is
		# one, and from the operator otherwise.
		cut=$i
		case ${s:wstart:i-wstart} in
		'' | *[!0-9]*) ;;
		*) cut=$wstart ;;
		esac
		while :; do case ${s:i:1} in '<' | '>') i=$((i + 1)) ;; *) break ;; esac done
		# `>&2` carries its own target; only a bare operator reaches across the space.
		case ${s:i:1} in '&') i=$((i + 1)) ;; esac
		case ${s:i:1} in ' ' | $'\t') while :; do case ${s:i:1} in ' ' | $'\t') i=$((i + 1)) ;; *) break ;; esac done ;; esac
		# The target word, quotes respected — a redirection to `my file` is one word.
		while [ "$i" -lt "$n" ]; do
			c=${s:i:1}
			if [ -n "$q" ]; then
				# The backslash rule — see `split_segments`.
				if [ "$c" = "\\" ] && [ "$q" = '"' ]; then
					i=$((i + 2))
					continue
				fi
				[ "$c" = "$q" ] && q=''
				i=$((i + 1))
				continue
			fi
			case $c in
			"'" | '"') q=$c ;;
			\\) i=$((i + 1)) ;;
			' ' | $'\t') break ;;
			esac
			i=$((i + 1))
		done
		kept+=${s:keep:cut-keep}
		keep=$i
		wstart=$i
	done
	kept+=${s:keep}
	STRIPPED=$kept
}
STRIPPED=''

# TRUE when TEXT holds a non-space character but the parser handed back COUNT of nothing.
# That combination is a defect in this script, never a property of the command: a blank
# segment legitimately yields no words (`>/dev/null` is all redirection), and the two must
# not share an exit path, because one of them means "checked, nothing to object to" and the
# other means "not checked at all" (AMH ledger row DC002).
parse_produced_nothing() { # <text> <count>
	case $1 in *[![:space:]]*) [ "$2" -eq 0 ] && return 0 ;; esac
	return 1
}

strip_quotes() { # sets UNQUOTED
	UNQUOTED=$1
	UNQUOTED=${UNQUOTED%\"}
	UNQUOTED=${UNQUOTED#\"}
	UNQUOTED=${UNQUOTED%\'}
	UNQUOTED=${UNQUOTED#\'}
}
UNQUOTED=''

# Emit the target of each UNQUOTED input redirection, one per line. POSITION, not
# presence: the shipped scan read the word-split argv, so any `<` anywhere was a
# redirection and `git commit -m "never read < .env directly"` was BLOCKED on its own
# commit message — AMH ledger row D007 verbatim, the exact false-positive class this
# guard's design rules open with. Quoted text is data. `<<` and `<<<` redirect from text
# rather than
# from a file and are skipped; a digit prefix (`0<file`) is just an fd number and
# needs no special case, since the `<` is what this scan looks for.
# The word a redirection names, read as bash reads it: a quoted run is part of the word, spaces
# and all, so `< "/home/Example User/.netrc"` is one target and not `"/home/Example`. It ends at
# the first unquoted blank or metacharacter, and the scan stops at CHAR_LOOKAHEAD characters,
# longer than any path a store sits at.
redirect_word() { # sets REDIRECT_WORD
	local r=$1 k=0 m=${#1} ch qq=''
	[ "$m" -le "$CHAR_LOOKAHEAD" ] || m=$CHAR_LOOKAHEAD
	while [ "$k" -lt "$m" ]; do
		ch=${r:k:1}
		if [ -n "$qq" ]; then
			[ "$ch" = "$qq" ] && qq=''
		else
			case $ch in
			"'" | '"') qq=$ch ;;
			[[:space:]] | ';' | '|' | '&' | '<' | '>' | ')' | '(' | '`') break ;;
			esac
		fi
		k=$((k + 1))
	done
	REDIRECT_WORD=${r:0:k}
}

redirect_targets() { # sets REDIRECT_TARGETS
	local s=$1
	local i=0 n=${#s} c q='' rest target
	local wbase=0 wbuf='' wsafe=0
	REDIRECT_TARGETS=()
	case $s in *'<'*) ;; *) return 0 ;; esac
	while [ "$i" -lt "$n" ]; do
		if [ "$i" -ge "$wsafe" ]; then # windowed scan — see CHAR_WINDOW
			wbase=$i
			wbuf=${s:wbase:CHAR_WINDOW}
			wsafe=$((wbase + CHAR_WINDOW - CHAR_LOOKAHEAD))
		fi
		c=${wbuf:i-wbase:1}
		if [ -n "$q" ]; then
			# The backslash rule — see `split_segments` for why this is not a patch.
			if [ "$c" = "\\" ] && [ "$q" = '"' ]; then
				i=$((i + 2))
				continue
			fi
			[ "$c" = "$q" ] && q=''
			i=$((i + 1))
			continue
		fi
		case $c in
		"'" | '"') q=$c ;;
		\\) i=$((i + 1)) ;;
		'<')
			if [ "${wbuf:i-wbase+1:1}" = '<' ]; then
				i=$((i + 1)) # a here-doc or here-string, not a file
			else
				rest=${wbuf:i-wbase+1}
				# `<>` opens the file for reading AND writing, so it is still a read.
				case $rest in '>'*) rest=${rest#>} ;; esac
				rest=${rest#"${rest%%[![:space:]]*}"}
				redirect_word "$rest"
				strip_quotes "$REDIRECT_WORD"
				[ -n "$UNQUOTED" ] && REDIRECT_TARGETS+=("$UNQUOTED")
			fi
			;;
		esac
		i=$((i + 1))
	done
}

# Block if any operand names a credential file. Used for the commands that PRINT
# what they read; write DESTINATIONS are filtered out by the caller, because
# `cp .env.example .env` exposes no value and "Reading `.env` exposes credential
# values" is a reason that command does not earn.
reads_env_operand() {
	local a
	for a in "$@"; do
		case $a in -*) continue ;; esac
		strip_quotes "$a"
		if names_env_file "$UNQUOTED"; then
			BLOCK_REASON="Reading \`$UNQUOTED\` exposes credential values (AMH P17). Check key presence instead, or ask the owner for a narrower evidence contract via the Owner queue."
			return 1
		fi
		if names_private_key_file "$UNQUOTED"; then
			BLOCK_REASON="Reading \`$UNQUOTED\` prints private key material (AMH P17). \`redact.sh\` redacts a key block header and body, but only where output is actually piped through it — nothing here guarantees that. Check that the file exists (\`[ -f $UNQUOTED ] && echo present\`) or read the public half (\`$UNQUOTED.pub\`), or ask the owner for a narrower evidence contract via the Owner queue."
			return 1
		fi
		if names_credential_store "$UNQUOTED"; then
			BLOCK_REASON="Reading \`$UNQUOTED\` prints the login tokens or passwords a tool stored there (AMH P17), and filtering the output with \`grep\` or \`head\` does not keep them out: in these formats a secret shares a line with what you were looking for. Check that the file exists (\`[ -f $UNQUOTED ] && echo present\`), or ask the tool whether it is logged in (\`gh auth status\`, \`npm whoami\`), or ask the owner for a narrower evidence contract via the Owner queue."
			return 1
		fi
	done
	return 0
}

# The same check for a command that COPIES rather than prints. `cp .env /tmp/e` puts
# no value in the transcript, so the reading reason would assert behaviour the command
# lacks — the false-reason class again — but it does move credentials to a path
# nothing here watches, which is its own thing worth blocking.
copies_env_operand() {
	local a
	for a in "$@"; do
		case $a in -*) continue ;; esac
		strip_quotes "$a"
		if names_env_file "$UNQUOTED"; then
			BLOCK_REASON="\`$cmd\` copies \`$UNQUOTED\` — credential values — to another path, where no rail here can see what reads them next (AMH P17). Leave the file where it is; if a tool needs the values, let it read the file itself, or ask the owner for a narrower evidence contract via the Owner queue."
			return 1
		fi
		if names_private_key_file "$UNQUOTED"; then
			BLOCK_REASON="\`$cmd\` copies \`$UNQUOTED\` — private key material — to another path, where no rail here can see what reads them next (AMH P17). Leave the key where it is; if a tool needs it, point the tool at this path, or ask the owner for a narrower evidence contract via the Owner queue."
			return 1
		fi
		if names_credential_store "$UNQUOTED"; then
			BLOCK_REASON="\`$cmd\` copies \`$UNQUOTED\` — a tool's stored login tokens or passwords — to another path, where no rail here can see what reads them next (AMH P17). Leave the file where it is; the tool that wrote it reads it from there, or ask the owner for a narrower evidence contract via the Owner queue."
			return 1
		fi
	done
	return 0
}

# GNU's `getopt_long` accepts any unambiguous ABBREVIATION of a long option, so `--u FOO`
# IS `--unset FOO` and `--sp 'cat .env'` is `--split-string`. Matching the full spellings
# alone is not a narrower rail, it is a hole: an abbreviation read as a plain flag hands the
# option's ARGUMENT to the caller as the utility, so `env --u FOO cat .env` reached the file
# unjudged while `env --unset FOO cat .env` was blocked — the same command, three characters
# apart. True of `$1` when it is `--` plus a non-empty prefix of any name in `$2...`, with an
# `=value` suffix optional. Whether the real `env` would call the abbreviation ambiguous is
# not modelled: this list is short enough that no two names here share a first letter.
is_long_opt() {
	local word=${1#--} name
	case $word in *=*) word=${word%%=*} ;; esac
	[ -n "$word" ] || return 1
	shift
	for name in "$@"; do
		case $name in "$word"*) return 0 ;; esac
	done
	return 1
}

# `env` is a transparent prefix only when it is handed a utility to RUN. Handed none it
# prints the environment instead — POSIX spells it `env [-i] [name=value]... [utility
# [argument...]]` — so which of the two a command is comes down to walking `env`'s own
# options and assignments and seeing whether a utility operand is left behind them. The
# first version of this arm skipped that walk and read any leading `-` as proof of a dump,
# which refused `env -u AMH_REMOTE bash scripts/session-start.sh` — a command that unsets
# one name and prints nothing, and the exact spelling the shipped fixture suite runs. Same
# class as the branch-namespace test one rail over (AMH ledger row DC017): a rail rejecting
# a command it exists to permit.
#
# Sets ENV_PREFIX_WIDTH to the number of leading words that belong to `env` itself, so the
# caller can step over them. Returns 0 when what follows is something OTHER than the
# environment — a utility to judge, or an informational option — and 1 when nothing follows,
# which is the dump. Swallowing the argument of `-u NAME` and its friends is the half that
# matters for coverage rather than for false positives: without it `env -u FOO cat .env`
# reads as `env -u FOO` running `FOO`, and the `.env` read walks free.
env_prefix_width() {
	local rest takes_arg
	ENV_PREFIX_WIDTH=0
	while [ "$#" -gt 0 ]; do
		takes_arg=1
		case $1 in
		--*)
			# `--help` and `--version` print their own text and exit, never the
			# environment, so a dump reason would be false about them.
			# `--split-string` supplies the utility INSIDE its own string — in this
			# word for the `=` form, in the next for the spaced one — which this guard
			# cannot split: the accepted miss `bash -c 'cat .env'` already is, not a
			# dump. Deliberately NOT here: `--list-signal-handling`, which prints the
			# handling AND the environment, and the optional-argument signal options
			# (`--block-signal` and friends), whose argument never consumes the next
			# word. Both are plain flags below, and both are dumps with nothing to run.
			if is_long_opt "$1" help version split-string; then
				return 0
			fi
			case $1 in
			*=*) ;; # the argument rides in this word
			*) is_long_opt "$1" unset chdir argv0 && takes_arg=0 ;;
			esac
			;;
		# A lone `-` (an alias for `-i`), `--`, and assignments.
		- | *=*) ;;
		-*)
			# A short cluster, read left to right the way getopt reads it. The first
			# letter that takes an argument swallows either the rest of the word
			# (`-uFOO`) or the word after it (`-iu FOO`). `-u` is GNU's and BSD's,
			# `-C` GNU's, `-P` BSD's; `-a`/`--argv0` is newer GNU and coreutils 9.4
			# rejects it outright. Listing one that does not exist costs nothing — the
			# command is a usage error that runs nothing either way — while omitting
			# one that does hands its argument to the guard as the utility, so the
			# list leans long on purpose. `-S` is out: read as a plain flag it leaves
			# its command string as the next word, which is the answer above.
			rest=${1#-}
			while [ -n "$rest" ]; do
				case $rest in
				[uCPa])
					takes_arg=0
					break
					;;
				[uCPa]*) break ;;
				*) rest=${rest#?} ;;
				esac
			done
			;;
		*) return 0 ;;
		esac
		ENV_PREFIX_WIDTH=$((ENV_PREFIX_WIDTH + 1))
		shift
		[ "$takes_arg" -eq 0 ] || continue
		# The option's argument is the next word, never the utility. Nothing there is a
		# usage error that runs nothing (`env -u`), which is the fail-OPEN direction:
		# your input is strange, and a block reason claiming it printed the environment
		# would be false about a command that printed nothing at all.
		[ "$#" -gt 0 ] || return 0
		ENV_PREFIX_WIDTH=$((ENV_PREFIX_WIDTH + 1))
		shift
	done
	return 1
}

# Classify mutation-capable forge API commands from parsed argv, not substrings of the shell
# text. Ordinary issue/comment writes are outside this deliberately high-consequence inventory.
FORGE_CLIENT=''
FORGE_METHOD=''
FORGE_CLASS=''
forge_operation_class() {
	local lower path tail repo
	lower=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
	path=${lower#https://*/}
	path=${path%%\?*}
	# Repository-root administration has no `/settings` or `/delete` suffix: the method is
	# the only structural distinction between reading the repo and changing or deleting it.
	case $path in repos/*/*)
		tail=${path#repos/}; repo=${tail#*/}
		case $repo in */*) ;; *)
			case $FORGE_METHOD in PATCH | PUT) FORGE_CLASS=repository-settings; return 0 ;; DELETE) FORGE_CLASS=destructive; return 0 ;; esac
			;;
		esac
		;;
	esac
	case /$lower/ in
	*/settings/* | */rulesets/* | */branch_protection/* | */hooks/*) FORGE_CLASS=repository-settings ;;
	*/secrets/* | */variables/* | */public-key/* | */deploy-keys/* | */keys/* | */tokens/*) FORGE_CLASS=secrets ;;
	*/environments/* | */deployments/* | *environment*) FORGE_CLASS=environments ;;
	*/actions/caches/* | */artifacts/* | */packages/* | */storage/* | *deletevolume* | *removevolume*) FORGE_CLASS=storage ;;
	*/releases/* | */release-assets/*) FORGE_CLASS=releases ;;
	*/git/refs/* | */git/tags/* | */branches/* | *deleteref* | *createref* | *updateref*) FORGE_CLASS=refs ;;
	*/repos/*/transfer* | *deleterepository* | *archiverepository* | *transferrepository*) FORGE_CLASS=destructive ;;
	*/orgs/*/repos* | */user/repos* | */enterprises/* | *delete*repositories* | *bulk* | *batch*) FORGE_CLASS=bulk-resources ;;
	*) return 1 ;;
	esac
}

forge_api_mutation() {
	local client=$1
	shift
	local method=GET endpoint='' graphql='' a next_method=0 next_field=0 next_skip=0 body=0 get=0 forge=0 lower rest
	case $client in gh | curl) ;; *) return 1 ;; esac
	if [ "$client" = gh ]; then
		[ "${1:-}" = api ] || return 1
		shift; FORGE_CLIENT='gh api'; forge=1
		for a in "$@"; do
			if [ "$next_method" -eq 1 ]; then method=$(printf '%s' "$a" | tr '[:lower:]' '[:upper:]'); next_method=0; continue; fi
			if [ "$next_skip" -eq 1 ]; then next_skip=0; continue; fi
			if [ "$next_field" -eq 1 ]; then case $a in query=*) graphql=${a#query=} ;; esac; next_field=0; continue; fi
			case $a in
			-X | --method) next_method=1 ;; -X?*) method=${a#-X}; method=$(printf '%s' "$method" | tr '[:lower:]' '[:upper:]') ;;
			--method=*) method=${a#*=}; method=$(printf '%s' "$method" | tr '[:lower:]' '[:upper:]') ;;
			-f | -F | --raw-field | --field) body=1; next_field=1 ;;
			-f* | -F*) body=1; case ${a#??} in query=*) graphql=${a#??query=} ;; esac ;;
			--raw-field=* | --field=*) body=1; case ${a#*=} in query=*) graphql=${a#*=query=} ;; esac ;;
			--input) body=1; next_skip=1 ;; --input=*) body=1 ;;
			-H | --header | -p | --preview | --hostname) next_skip=1 ;;
			-H?* | --header=* | -p?* | --preview=* | --hostname=*) ;;
			-*) ;; *) [ -n "$endpoint" ] || endpoint=$a ;;
			esac
		done
		[ "$method" != GET ] || [ "$body" -eq 0 ] || method=POST
	else
		FORGE_CLIENT=curl
		for a in "$@"; do
			if [ "$next_method" -eq 1 ]; then method=$(printf '%s' "$a" | tr '[:lower:]' '[:upper:]'); next_method=0; continue; fi
			if [ "$next_skip" -eq 1 ]; then next_skip=0; continue; fi
			if [ "$next_field" -eq 1 ]; then graphql=$a; next_field=0; continue; fi
			case $a in
			-X | --request) next_method=1 ;; -X?*) method=${a#-X}; method=$(printf '%s' "$method" | tr '[:lower:]' '[:upper:]') ;;
			--request=*) method=${a#*=}; method=$(printf '%s' "$method" | tr '[:lower:]' '[:upper:]') ;; -G | --get) get=1 ;;
			-d | --data | --data-raw | --data-binary | --data-urlencode | -F | --form | --form-string | -T | --upload-file) body=1; next_field=1 ;;
			-d?* | --data=* | --data-raw=* | --data-binary=* | --data-urlencode=* | -F?* | --form=* | --form-string=* | -T?* | --upload-file=*) body=1; graphql="$graphql ${a#*=}" ;;
			-H | --header | -A | --user-agent | -u | --user | -e | --referer | -b | --cookie | -c | --cookie-jar | --proxy | --resolve | --connect-to | -o | --output) next_skip=1 ;;
			-H?* | --header=* | -A?* | --user-agent=* | -u?* | --user=* | --referer=* | --cookie=* | --cookie-jar=* | --proxy=* | --resolve=* | --connect-to=* | -o?* | --output=*) ;;
			https://*) lower=$(printf '%s' "$a" | tr '[:upper:]' '[:lower:]'); case $lower in https://api.github.com/* | https://github.com/api/* | https://gitlab.com/api/* | https://api.bitbucket.org/*) endpoint=$lower; forge=1 ;; esac ;;
			esac
		done
		[ "$get" -eq 1 ] || [ "$method" != GET ] || [ "$body" -eq 0 ] || method=POST
	fi
	case $method in GET | HEAD | OPTIONS) return 1 ;; esac
	FORGE_METHOD=$method
	case $endpoint in *graphql*)
		if [ "$client" = curl ]; then
			# Isolate the JSON query member from variables before looking for the GraphQL
			# operation keyword. This is intentionally not a general JSON parser.
			lower=$(printf '%s' "$graphql" | tr '[:upper:]' '[:lower:]')
			lower=${lower//\\/}
			# split_words removes the JSON member-name quotes, so accept that parsed form as
			# well as the quoted form curl receives.
			case $lower in
			*'"query"'*) rest=${lower#*'"query"'}; rest=${rest%%'"variables"'*}; graphql=$rest ;;
			*query:*) rest=${lower#*query:}; rest=${rest%%variables:*}; graphql=$rest ;;
			*) return 1 ;;
			esac
		fi
		case $graphql in *mutation*) forge_operation_class "$graphql" && return 0 ;; esac
		return 1
		;;
	esac
	[ "$forge" -eq 1 ] || return 1
	forge_operation_class "$endpoint"
}

# The name bash looks up for a command WORD. Two spellings reach the same program as the bare
# name and were judged as something else. A leading backslash is a quote bash removes before the
# lookup — it is how a shell bypasses an alias — so `\rm -rf /` ran with no verdict at all. And a
# path runs its last component: that was folded for the command itself but not for the
# transparent prefixes, so `/usr/bin/env` alone printed the environment unjudged while
# `/usr/bin/printenv` was blocked (AMH ledger row DD041). Only a LEADING backslash is read: one
# inside the word (`r\m`) is the deliberate evasion this guard's threat model does not chase, and
# a Windows path such as `C:\Windows\System32\cmd.exe` keeps its backslashes for the arms that read
# them. Never call this on an operand — `\*` and `\~` keep their meaning there. Two costs, both in
# the safe direction: quotes are gone by the time a word gets here, so a quoted `'\rm'` — a literal
# name bash will not find — is judged as `rm`; and the PowerShell arm's re-quoted hand-off reaches
# this too, where `\x` is a path from the drive root rather than an alias bypass. A Windows
# suffix is folded too: Git Bash runs `rm.exe` as `rm`, so `rm.exe -rf /` and `git.exe push
# --force` reached no rail. A Windows filesystem ignores case, so a name carrying the suffix in
# any case is lowered whole (`RM.EXE`, `Git.exe`); a bare `RM` with no suffix is not, and gets
# past every rail on such a host. A word that still holds a backslash is a Windows path and is
# left whole, suffix and case included, for the `cmd` and PowerShell arms that match those
# spellings (AMH ledger row DD042). Sets COMMAND_WORD.
command_word() { # command_word <word>
	local w=${1#\\}
	w=${w##*/}
	w=${w#\\}
	case $w in
	*\\*) ;;
	?*.[Ee][Xx][Ee])
		cmd_lower "${w%.???}"
		w=$CMD_LOWER
		;;
	esac
	COMMAND_WORD=$w
}
COMMAND_WORD=''

# `core.hooksPath` is where git looks for every hook, the pre-push rail's included, so a
# command that points it elsewhere switches that rail off without touching the hook file.
# Git folds the case of a section and key name (`CORE.HOOKSPATH` is the same key), and a
# bare `-c core.hooksPath` with no `=` still names it. True when <name[=value]> names it.
names_hooks_path_key() { # names_hooks_path_key <word>
	case ${1%%=*} in
	[Cc][Oo][Rr][Ee].[Hh][Oo][Oo][Kk][Ss][Pp][Aa][Tt][Hh]) return 0 ;;
	esac
	return 1
}

# The `git config` long option that <name> (dashes stripped) selects, as git's parse-options
# selects one: the exact name, or else the option it abbreviates, so `--get-reg` is
# `--get-regexp` and `--typ` is `--type`. Only the options that change what the command
# writes are listed: the ones that take a value and the modes that read or remove. A prefix
# of two of them is ambiguous, and git refuses it before writing anything, so whichever one
# is returned costs nothing. Each name is listed before every longer name it is a prefix of
# (`get` before `get-all`), so the first match of an exact name is that name. Sets
# CONFIG_OPTION, empty for any other option.
config_long_option() { # config_long_option <name>
	local o
	CONFIG_OPTION=''
	[ -n "$1" ] || return 0
	for o in file blob type default comment value get get-all get-regexp get-urlmatch get-color \
		get-colorbool list unset unset-all remove-section rename-section edit; do
		case $o in "$1"*) CONFIG_OPTION=$o && return 0 ;; esac
	done
}
CONFIG_OPTION=''

# True when the words after `git config` SET `core.hooksPath`, read with git's own grammar
# (measured on git 2.43 against throwaway `--file` targets). The classic form
# (`git config [--global] [--add] core.hooksPath DIR`) parses options only up to the first
# word that is not one: after the key EVERY word is a value, so `git config core.hooksPath
# --get` sets the key to `--get`, and a mode counts only in front of the key. A mode that
# reads or removes there — `--get` and its family, `--list`, `--unset`, a section removal or
# rename, `--edit` — sets nothing and passes, and unsetting puts the hooks back where the
# rail lives; `--no-get` cancels `--get`, so `--get --no-get core.hooksPath DIR` writes. Long
# options are read by unique prefix too, and short ones in a cluster: `-f` and `-t` take the
# rest of the cluster or the next word (`-zf FILE`, `-tpath`). `-l` and `-e` take no key,
# and git refuses one given with a value, so they are passed over with `--`, a glued
# `--file=X` and every other option.
# Only the FIRST classic positional is a key: in `git config alias.x
# core.hooksPath y` it is a value. Behind the `set` subcommand of git 2.46 and later, options
# are read anywhere before the key and any word may be the key, so `set --comment
# core.hooksPath alias.x v` sets `alias.x`. After the key, a word of any shape is read as a
# value in both forms: whether `set` parses an option there could not be measured on git
# 2.43, and that reading can only deny, never pass. The `get` and `unset` subcommands put no
# value after the key and pass as they are. `--edit` opens an editor this scanner cannot see
# into, so a key written there is a miss, named in the header.
git_config_sets_hooks_path() { # git_config_sets_hooks_path <args after `config`>
	local a positional=0 subcommand=0 named=0 skip=0 modes=' ' cluster
	for a in "$@"; do
		if [ "$skip" -eq 1 ]; then
			skip=0
			continue
		fi
		[ "$named" -eq 1 ] && return 0
		if [ "$positional" -eq 0 ] || [ "$subcommand" -eq 1 ]; then
			case $a in
			--no-*)
				config_long_option "${a#--no-}"
				[ -n "$CONFIG_OPTION" ] && modes=${modes// $CONFIG_OPTION / }
				continue
				;;
			--*)
				config_long_option "${a#--}"
				case $CONFIG_OPTION in
				'') ;;
				file | blob | type | default | comment | value) skip=1 ;;
				*) modes="$modes$CONFIG_OPTION " ;;
				esac
				continue
				;;
			-?*)
				cluster=${a#-}
				while [ -n "$cluster" ]; do
					case $cluster in
					f | t) skip=1 ;;
					f* | t*) break ;;
					esac
					cluster=${cluster#?}
				done
				continue
				;;
			esac
		fi
		positional=$((positional + 1))
		if [ "$positional" -eq 1 ] && [ "$a" = set ]; then
			subcommand=1
		elif names_hooks_path_key "$a"; then
			[ "$modes" = ' ' ] || return 1
			named=1
		elif [ "$subcommand" -eq 0 ]; then
			return 1
		fi
	done
	return 1
}

check_segment() {
	local raw=$1
	local words=() i=0 w
	# Judge the words bash would pass, not the redirections around them. A redirection can
	# sit ANYWHERE — before the command word (`>/dev/null printenv`), between a command and
	# its subcommand (`git >/dev/null push origin main`), or after the operands — and in
	# every one of those positions it used to shift or hide the word this guard judges. The
	# `<`-target scan below deliberately reads `raw` instead: the redirection is exactly
	# what it is looking for.
	strip_redirections "$raw"
	split_words "$STRIPPED"
	words=(${SPLIT_WORDS[@]+"${SPLIT_WORDS[@]}"})

	# A redirection reaches the same file a reader command would, from ANY command:
	# `tr "\0" "\n" < /proc/self/environ` names no reader at all.
	local target
	redirect_targets "$raw"
	for target in ${REDIRECT_TARGETS[@]+"${REDIRECT_TARGETS[@]}"}; do
		if names_env_file "$target"; then
			BLOCK_REASON="Redirecting from \`$target\` feeds credential values into the command (AMH P17). Check key presence instead, or ask the owner for a narrower evidence contract via the Owner queue."
			return 1
		fi
		if names_private_key_file "$target"; then
			BLOCK_REASON="Redirecting from \`$target\` feeds private key material into the command (AMH P17). Check that the file exists, or read the public half (\`$target.pub\`), or ask the owner for a narrower evidence contract via the Owner queue."
			return 1
		fi
		if names_credential_store "$target"; then
			BLOCK_REASON="Redirecting from \`$target\` feeds a tool's stored login tokens or passwords into the command (AMH P17). Check that the file exists, or ask the tool whether it is logged in, or ask the owner for a narrower evidence contract via the Owner queue."
			return 1
		fi
	done

	# A non-blank command that parses to NO words is a parser failure, not an empty
	# command, and the two must never share an exit path. The scanners used to reach
	# their word list through a process substitution, whose output arrived empty often
	# enough on stock macOS Bash 3.2 to turn eighteen shipped fixtures red and green
	# again on a re-run at the same commit (AMH ledger row DC002). An empty list took
	# the `no words to judge` branch below and ALLOWED the command: a rail reporting a
	# clean read of something it never read. The subshells are gone, and this arm is
	# what makes their return visible instead of silent.
	if parse_produced_nothing "$STRIPPED" "${#words[@]}"; then
		BLOCK_REASON="The command guard could not parse this command: it has text but produced no words to judge. This is a defect in the guard, not a verdict about your command — nothing was checked, so nothing may be allowed on that basis. Report it with the command text; re-running will not help."
		return 1
	fi

	# Strip leading variable assignments and transparent prefixes so that
	# `env FOO=1 git push --force` is judged as a git command, not an env dump.
	while [ "$i" -lt "${#words[@]}" ]; do
		w=${words[$i]}
		case $w in *=*)
			i=$((i + 1))
			continue
			;;
		esac
		command_word "$w"
		case $COMMAND_WORD in
		sudo | nohup | nice | time | command | builtin | exec | if | then | else | elif | while | until | do | '!') i=$((i + 1)) ;;
		env)
			# `env` handed something to run is a prefix; handed nothing it is the dump.
			# `env_prefix_width` above is where that distinction is drawn and argued.
			local env_rest=("${words[@]:$((i + 1))}")
			if env_prefix_width ${env_rest[@]+"${env_rest[@]}"}; then
				i=$((i + 1 + ENV_PREFIX_WIDTH))
			else
				# `env -i` and `env -` print an EMPTIED environment and expose
				# nothing, so the credentials clause would be false about them. They
				# are still stopped, and the reason says why rather than asserting a
				# leak: carving them out would put the option walk in the business of
				# ruling which dumps happen to come back harmless, and nothing needs
				# either spelling without a command after it.
				BLOCK_REASON="\`env\` with no command to run prints the environment instead of prefixing one, and this session's carries credentials (AMH P17). Report key PRESENCE only, e.g. \`[ -n \"\${MY_KEY:-}\" ] && echo set\`. \`env -i\` and \`env -\` print an emptied one and are stopped with the rest rather than carved out. Give \`env\` the command it was meant to prefix — \`env -u FOO cmd\`, \`env FOO=1 cmd\` — and this guard judges \`cmd\`."
				return 1
			fi
			;;
		*) break ;;
		esac
	done
	[ "$i" -lt "${#words[@]}" ] || return 0

	command_word "${words[$i]}"
	local cmd=$COMMAND_WORD
	local args=("${words[@]:$((i + 1))}")

	# The forge/API rail, the `core.hooksPath` arms and the push rails below encode AMH's
	# publication process, a project's choice; machine mode skips all three (see MACHINE MODE).
	if [ "$MACHINE_MODE" -eq 0 ] && forge_api_mutation "$cmd" ${args[@]+"${args[@]}"}; then
		BLOCK_REASON="Forge/API mutation blocked: client=$FORGE_CLIENT method=$FORGE_METHOD operation-class=$FORGE_CLASS. This local rail never prints payloads or credentials. Use an explicit owner-approved administrative workflow with least-privilege credentials, protected environments and required approvals."
		return 1
	fi

	case $cmd in
	printenv)
		BLOCK_REASON="\`printenv\` prints credential values (AMH P17). Report key PRESENCE only — never a value, prefix, suffix, length or hash."
		return 1
		;;
	set | export | declare | typeset | readonly)
		# A shell builtin can dump the whole environment without going near `env`.
		if is_env_dump_builtin "$cmd" ${args[@]+"${args[@]}"}; then
			BLOCK_REASON="\`$cmd\` in this form prints every variable's VALUE, which dumps the session's credentials (AMH P17). Report key PRESENCE only, e.g. \`[ -n \"\${MY_KEY:-}\" ] && echo set\`."
			return 1
		fi
		# `declare -p NAME` PRINTS that variable's value. `export NAME` does not —
		# it sets an attribute and prints nothing, so blocking it would be both a
		# false positive and a block reason asserting behaviour the command lacks.
		# `-p` is what separates them, so `export -p NAME` and `readonly -p NAME`
		# belong on the printing side.
		case $cmd in declare | typeset | export | readonly) ;; *) return 0 ;; esac
		local a prints=1
		for a in ${args[@]+"${args[@]}"}; do
			case $a in -*p*) prints=0 ;; esac
		done
		[ "$prints" -eq 0 ] || return 0
		for a in ${args[@]+"${args[@]}"}; do
			case $a in -* | *=*) continue ;; esac
			if is_secret_name "$a"; then
				BLOCK_REASON="\`$cmd $a\` prints that credential's value (AMH P17). Never a value, prefix, suffix, length or hash — report presence only."
				return 1
			fi
		done
		;;
	echo | printf | print)
		# The commonest leak shape by far: an agent echoing a credential to see it.
		# Scan the RAW argument text, not the split words: word-splitting destroys the
		# quoting context, and quoting is the entire difference between printing a
		# credential and printing advice about one.
		if expands_secret_var "${raw#*"$cmd"}"; then
			BLOCK_REASON="That command expands a credential-shaped variable into output (AMH P17) — never print a value, prefix, suffix, length or hash. Report presence only: \`[ -n \"\${MY_KEY:-}\" ] && echo set\`. If a diagnostic seems to need the value, that is an Owner-queue question, not raw output."
			return 1
		fi
		;;
	git)
		# `push` must be the SUBCOMMAND, not any word anywhere in the line — otherwise
		# `git commit -m "never git push --force"` trips the rail on its own message.
		# `--config-env` takes the next word as `-c` does, and git accepts both spellings
		# of it; read as a lone flag, its value was taken for the subcommand and every
		# push behind it went unjudged. Either one naming `core.hooksPath` moves the
		# hooks directory for this one command, which switches the pre-push rail off.
		local j=0 a hooks_override=''
		while [ "$j" -lt "${#args[@]}" ]; do
			case ${args[$j]} in
			-c | --config-env)
				names_hooks_path_key "${args[$((j + 1))]:-}" && hooks_override="${args[$j]} ${args[$((j + 1))]}"
				j=$((j + 2))
				;;
			--config-env=*)
				names_hooks_path_key "${args[$j]#--config-env=}" && hooks_override=${args[$j]}
				j=$((j + 1))
				;;
			# Git takes these options' values as the NEXT word too (git.c), and read as lone
			# flags each value was taken for the subcommand: `git --git-dir /r push --force`
			# went unjudged while `--git-dir=/r` was denied.
			-C | --exec-path | --git-dir | --work-tree | --namespace | --super-prefix) j=$((j + 2)) ;;
			-*) j=$((j + 1)) ;;
			*) break ;;
			esac
		done
		[ "$j" -lt "${#args[@]}" ] || return 0
		case ${args[$j]} in
		config)
			if [ "$MACHINE_MODE" -eq 0 ] && git_config_sets_hooks_path "${args[@]:$((j + 1))}"; then
				BLOCK_REASON="Setting \`core.hooksPath\` moves git's hooks directory away from the one holding the AMH pre-push rail, which switches that rail off for every later push, by any agent or none (AMH P13). Moving where a repository's hooks live is an owner decision: ask via the Owner queue. Reading the setting (\`git config --get core.hooksPath\`) and unsetting it are allowed."
				return 1
			fi
			return 0
			;;
		# `git credential fill` asks every configured helper for the username and password
		# of the host on its input and PRINTS them, by design. A helper called directly
		# (`git credential-store get`, `credential-cache`, `credential-manager`) answers
		# the same question the same way. `approve`, `reject`, `store` and `erase` print
		# nothing and pass.
		credential | credential-?*)
			local verb='fill' action='' skip=0
			case ${args[$j]} in credential-?*) verb='get' ;; esac
			# The action is the first operand. The value of a store or cache helper's own
			# option is not one: in `credential-store --file get store`, `get` is the file.
			for a in "${args[@]:$((j + 1))}"; do
				if [ "$skip" -eq 1 ]; then skip=0; continue; fi
				case $a in
				--file | --socket | --timeout) skip=1 ;;
				-*) ;;
				*) action=$a; break ;;
				esac
			done
			if [ "$action" = "$verb" ]; then
				BLOCK_REASON="\`git ${args[$j]} $verb\` prints the username and password git's credential helper holds for that host (AMH P17). To see whether git can authenticate, run the command that needs it (\`git ls-remote origin\`); to see which helper is configured, \`git config --get-all credential.helper\`. Never a value, prefix, suffix, length or hash."
				return 1
			fi
			return 0
			;;
		push) [ "$MACHINE_MODE" -eq 0 ] || return 0 ;;
		*) return 0 ;;
		esac
		if [ -n "$hooks_override" ]; then
			BLOCK_REASON="\`git $hooks_override\` points this push at another hooks directory, which switches off the git-native pre-push rail for it (AMH P13). If that rail refused the push, the refusal is the answer: read what it objected to and fix the push. Retrying a refused operation with its check switched off is the respelling AMH forbids (AMH ledger row DD038). If the hook itself is broken, report that to the owner."
			return 1
		fi
		local ref_count=0 implicit_ref=0 positional=0 delete_push=0 skip_option_arg=0 cluster
		local operands_only=0
		for a in "${args[@]:$((j + 1))}"; do
			if [ "$skip_option_arg" -eq 1 ]; then skip_option_arg=0; continue; fi
			# Every word after `--` or `--end-of-options` is an operand to git, however it
			# is spelled: `git push -- origin <branch> -o main` pushes a ref named `-o` and
			# `main`, and so does `--repo main` there (git 2.43). Read as options, the `-o`
			# swallowed `main` and the push passed; so after the terminator nothing below
			# reads an option, and each word goes straight to the refspec arms.
			if [ "$operands_only" -eq 0 ]; then
			case $a in
			-- | --end-of-options) operands_only=1; continue ;;
			esac
			# A cluster of short flags is read letter by letter, left to right, as git
			# reads it: `-uf` is `-u -f` and `-qd` is `-q -d`, and both used to fall
			# through to the `-*` arm unread. `-o` is the one short flag that takes a
			# value — the rest of the cluster, or the next word when it ends the cluster
			# — so `-of` is a push option named `f`, never a force. A force found here
			# is handed to the force arm below by rewriting the word to `-f`.
			case $a in
			-[!-]?*)
				cluster=${a#-}
				while [ -n "$cluster" ]; do
					case $cluster in
					o) skip_option_arg=1; break ;;
					o*) break ;;
					f*) a=-f; break ;;
					d*) delete_push=1 ;;
					esac
					cluster=${cluster#?}
				done
				;;
			esac
			# A long option shortened to a unique prefix IS that option to git's
			# parse-options: `--del` deletes, `--force-w` and `--force-if` force, `--no-veri`
			# skips the pre-push rail, and `--mir`, `--al` and `--b` push refs nobody named
			# (measured on git 2.43). Each passed this rail while it matched whole words. A
			# long option is matched by prefix against every name the arms below deny and
			# rewritten to that name, as an `f` in a cluster is rewritten to `-f`. A prefix
			# git calls ambiguous (`--d`, `--forc`, `--a`) is denied with it, at no cost:
			# git refuses it too. No harmless push option's name, or its `--no-` form, is a
			# prefix of a denied one, so no harmless option is read as a denied one:
			# `--no-force-with-lease` and `--atomic` stay allowed. A denied option that a
			# later `--no-` form cancels (`--del --no-delete`) is still denied, as its full
			# spelling always was: the walk does not model negation.
			# The five long options that take a value are read by prefix too, and their
			# value skipped unless `=` glues it on. Unread, the value was taken for the
			# remote and the remote for the one named ref, so `--push-opt x origin`,
			# `--recurse-submodules check origin` and `--repo origin <branch>` passed as
			# naming a branch while git pushed with the ref left implicit (git 2.43). Every
			# prefix shared with another option (`--re`, `--p`) is one git calls ambiguous.
			case $a in
			--?*)
				if is_long_opt "$a" force force-with-lease force-if-includes; then a=--force
				elif is_long_opt "$a" delete; then a=--delete
				elif is_long_opt "$a" no-verify; then a=--no-verify
				elif is_long_opt "$a" mirror; then a=--mirror
				elif is_long_opt "$a" all; then a=--all
				elif is_long_opt "$a" branches; then a=--branches
				elif is_long_opt "$a" push-option receive-pack exec repo recurse-submodules; then
					case $a in *=*) ;; *) skip_option_arg=1 ;; esac
					continue
				fi
				;;
			esac
			case $a in
			--force | -f)
				BLOCK_REASON="Force-push is denied (AMH P7): pushed checkpoints are immutable. If the branch diverged, merge the default branch in — never rewrite pushed history. A history rewrite is owner-executed and only for a leaked-credential incident."
				return 1
				;;
			# `--branches` is git's newer name for `--all`.
			--mirror | --all | --branches)
				BLOCK_REASON="\`git push $a\` pushes refs you did not name — including \`$DEFAULT_BRANCH\` (and, for \`--mirror\`, force-updating and deleting them). Both are denied (AMH P7, P13). Push one branch explicitly: \`git push -u origin $BRANCH_PREFIX/<codename>\`."
				return 1
				;;
			# `--no-verify` is the documented off switch of the pre-push rail, and the
			# standard way to retry a push that rail refused.
			--no-verify)
				BLOCK_REASON="\`git push --no-verify\` skips the git-native pre-push rail, the one check on this push that runs whatever drives the shell (AMH P13). If that rail refused the push, the refusal is the answer: read what it objected to and fix the push. Retrying a refused operation with its check switched off is the respelling AMH forbids (AMH ledger row DD038). If the hook itself is broken, report that to the owner. Drop \`--no-verify\`."
				return 1
				;;
			--delete | -d) delete_push=1; continue ;;
			-o) skip_option_arg=1; continue ;;
			-*) continue ;;
			esac
			fi
			case $a in
			# A leading `+` on a refspec IS a force push — `git push origin +main` needs
			# no flag to rewrite the default branch, and passed both rail layers.
			+*)
				# `+main` is BOTH violations at once. This arm sits above the
				# default-branch patterns, so it must say so itself — a reason that
				# names only P7 and says "drop the +" points the agent at
				# `git push origin main`, which the very next rail denies. One-step
				# self-correction is the whole point of an instructive guard.
				case ${a#+} in
				"$DEFAULT_BRANCH" | "refs/heads/$DEFAULT_BRANCH" | "heads/$DEFAULT_BRANCH" | *:"$DEFAULT_BRANCH" | *:"refs/heads/$DEFAULT_BRANCH" | *:"heads/$DEFAULT_BRANCH")
					BLOCK_REASON="\`$a\` is denied twice over: the leading \`+\` force-pushes (AMH P7, pushed checkpoints are immutable) and the target is \`$DEFAULT_BRANCH\` (AMH P13). Push your session branch instead: \`git push -u origin $BRANCH_PREFIX/<codename>\`. The owner merges via squash PR."
					;;
				*)
					BLOCK_REASON="A leading \`+\` on the refspec \`$a\` force-pushes it (AMH P7), and pushed checkpoints are immutable. Drop the \`+\`; if the branch diverged, merge the default branch in — never rewrite pushed history."
					;;
				esac
				return 1
				;;
			# Every spelling git resolves to the default branch, not just the two obvious
			# ones. Git's DWIM for a bare name is `refs/<name>`, `refs/tags/<name>`,
			# `refs/heads/<name>`, so `main`, `heads/main` and `refs/heads/main` are the
			# complete set that reaches `refs/heads/main` — and `heads/` was the spelling
			# the retired namespace test had been catching by accident.
			"$DEFAULT_BRANCH" | "refs/heads/$DEFAULT_BRANCH" | "heads/$DEFAULT_BRANCH" | *:"$DEFAULT_BRANCH" | *:"refs/heads/$DEFAULT_BRANCH" | *:"heads/$DEFAULT_BRANCH")
				BLOCK_REASON="Pushing to \`$DEFAULT_BRANCH\` is denied (AMH P13). Push your session branch instead: \`git push -u origin $BRANCH_PREFIX/<codename>\`. The owner merges via squash PR."
				return 1
				;;
			# Tagging and publishing a release are owner steps, and the namespace test used
			# to stop a tag push as a side effect of stopping everything else. Accepted
			# miss, deliberately not spelled out in the reason an agent reads: a BARE tag
			# name (`git push origin v1`) is a branch name as far as this scanner can tell,
			# so only the explicit `refs/tags/` spelling is judged here.
			refs/tags/* | *:refs/tags/*)
				BLOCK_REASON="\`$a\` publishes a tag. Release and tag actions are owner steps (AMH P13) — record the tag you want in the Owner queue rather than pushing it."
				return 1
				;;
			*)
				# The first positional is the remote; every later positional is a refspec.
				# What this arm judges is the DESTINATION each refspec names, never the
				# namespace it sits in — see the push-rail bullet in the header block.
				positional=$((positional + 1))
				if [ "$positional" -gt 1 ]; then
					ref_count=$((ref_count + 1))
					case $a in
					# An empty source side deletes the destination: `git push origin :b`.
					# Caught here rather than by the flag arm, which sees only `--delete`.
					:*) delete_push=1 ;;
					# A `HEAD` destination names no branch this rail can read: bare
					# `HEAD` resolves against the worktree, `src:HEAD` against the
					# REMOTE's HEAD symref, and either can land on the default branch.
					# Those are two different mechanisms, so the reason below says only
					# what they share — an unreadable destination — and asserts neither.
					# `HEAD` as the SOURCE (`HEAD:$BRANCH_PREFIX/x`) names an explicit
					# destination and is fine. This list is exactly two spellings long;
					# every other unresolvable destination fails open.
					HEAD | @ | *:HEAD | *:@) implicit_ref=1 ;;
					esac
				fi
				;;
			esac
			done
		if [ "$delete_push" -eq 1 ]; then
			BLOCK_REASON="Deleting a pushed branch rewrites published history and is denied (AMH P7). Leave it for the owner or the forge's post-merge cleanup."
			return 1
		fi
		if [ "$implicit_ref" -eq 1 ]; then
			BLOCK_REASON="This push names \`HEAD\` as its destination, so which branch it lands on is decided elsewhere — by the worktree, or by the remote's own HEAD — and either can be \`$DEFAULT_BRANCH\` (AMH P13). Name the destination branch: \`git push -u origin $BRANCH_PREFIX/<codename>\`."
			return 1
		fi
		if [ "$ref_count" -eq 0 ]; then
			BLOCK_REASON="This push leaves the ref implicit, so what it publishes is decided by remote and push configuration this rail cannot see — which can include \`$DEFAULT_BRANCH\` (AMH P13). Name the branch: \`git push -u origin $BRANCH_PREFIX/<codename>\`."
			return 1
		fi
		if [ "$ref_count" -gt 1 ]; then
			BLOCK_REASON="This push names $ref_count refs. AMH publishes one branch per push (AMH P13), so the extra ref is one you did not mean to send. Push them one at a time: \`git push -u origin $BRANCH_PREFIX/<codename>\`."
			return 1
		fi
		;;
	gh)
		# `gh auth token` prints the stored token by design, and `gh auth status` does when
		# asked to (`-t`, `--show-token`). Plain `gh auth status` masks the token and is the
		# check this guard recommends, so it passes. Cobra reads flags anywhere among the
		# operands — `gh auth -h github.com token` is `gh auth token -h github.com` — so the
		# walk skips every option, and the value of each one that takes a value, and reads
		# the first two operands as the command group and the command. `-t` is read in a
		# cluster of short flags too, where `-h`, `-u` and `-q` take the rest of the cluster
		# as their value, or the next word when they end it. A `false` value turns either
		# spelling off.
		local a skip=0 cluster show=1 ops=()
		for a in ${args[@]+"${args[@]}"}; do
			if [ "$skip" -eq 1 ]; then skip=0; continue; fi
			case $a in
			--show-token=false | --show-token=0 | --show-token=f | --show-token=F | --show-token=FALSE | --show-token=False) ;;
			--show-token | --show-token=*) show=0 ;;
			--hostname | --user | --jq | --json | --template | --repo) skip=1 ;;
			--*) ;;
			-?*)
				cluster=${a#-}
				while [ -n "$cluster" ]; do
					case $cluster in
					t=false | t=0 | t=f | t=F | t=FALSE | t=False) break ;;
					t=*) show=0; break ;;
					t*) show=0 ;;
					[huqR]) skip=1; break ;;
					[huqR]*) break ;;
					esac
					cluster=${cluster#?}
				done
				;;
			*) ops+=("$a") ;;
			esac
		done
		[ "${ops[0]:-}" = auth ] || return 0
		case ${ops[1]:-} in
		token) show=0 ;;
		status) ;;
		*) return 0 ;;
		esac
		if [ "$show" -eq 0 ]; then
			BLOCK_REASON="\`gh auth ${ops[1]}\` in this form prints the GitHub token gh stored (AMH P17). \`gh auth status\` without \`-t\`/\`--show-token\` says whether you are logged in, as whom and with which scopes, and masks the token. Never a value, prefix, suffix, length or hash."
			return 1
		fi
		;;
	source | .)
		# Sourcing does not print anything, so the reader reason would be false — but
		# it loads every credential in the file into the shell, where any later command
		# (including one this guard never sees) can print them.
		local a
		for a in ${args[@]+"${args[@]}"}; do
			case $a in -*) continue ;; esac
			strip_quotes "$a"
			if names_env_file "$UNQUOTED"; then
				BLOCK_REASON="\`$cmd $UNQUOTED\` loads every credential in that file into the session environment (AMH P17), where any later command can print them. Let the tool that needs them read the file itself (e.g. \`--env-file\`), or ask the owner for a narrower evidence contract via the Owner queue."
				return 1
			fi
		done
		;;
	# Commands that PRINT what they read. `wc`, `md5sum` and friends are here because
	# a length and a hash are exactly what P17 forbids reporting — not because they
	# show the file. This list is a list: after the one-time `.env` advisory is spent,
	# `python3 -c "open('.env')"` is an accepted miss and the prose must not claim
	# otherwise.
	cat | less | more | head | tail | bat | xxd | od | strings | nl | \
		grep | egrep | fgrep | rg | awk | cut | tr | base64 | uniq | \
		wc | md5sum | sha1sum | sha256sum | sha512sum | shasum | cksum | sum | cmp | diff)
		reads_env_operand ${args[@]+"${args[@]}"} || return 1
		;;
	sed)
		# `sed -i … .env` edits in place and prints NOTHING; every other form prints
		# what it reads.
		local a in_place=1
		for a in ${args[@]+"${args[@]}"}; do
			case $a in -i | -i.* | --in-place | --in-place=* | -*i) in_place=0 ;; esac
		done
		[ "$in_place" -eq 0 ] && return 0
		reads_env_operand ${args[@]+"${args[@]}"} || return 1
		;;
	sort)
		# `-o FILE` is a write destination, not a read.
		local a skip=1 ops=()
		for a in ${args[@]+"${args[@]}"}; do
			if [ "$skip" -eq 0 ]; then
				skip=1
				continue
			fi
			case $a in -o) skip=0 ;; -o*) ;; *) ops+=("$a") ;; esac
		done
		reads_env_operand ${ops[@]+"${ops[@]}"} || return 1
		;;
	cp | mv | install | tee | dd)
		# Write DESTINATIONS are not reads. `cp .env.example .env`, `tee .env` and
		# `sed -i … .env` put no credential value anywhere it was not already, and
		# were blocked with "Reading `.env` exposes credential values" — a reason the
		# command has not earned. Only the SOURCE side is a read.
		local a ops=()
		case $cmd in
		tee) ;; # every operand is a destination
		dd)
			for a in ${args[@]+"${args[@]}"}; do
				case $a in if=*) ops+=("${a#if=}") ;; esac
			done
			;;
		*)
			# `-t DIR` / `--target-directory=DIR` INVERT the operand order: every
			# operand is then a source, and dropping the last one as "the destination"
			# hands `cp -t /tmp .env` a free pass.
			local to_dir=1 skip=1
			for a in ${args[@]+"${args[@]}"}; do
				if [ "$skip" -eq 0 ]; then
					skip=1
					continue
				fi
				case $a in
				-t | --target-directory)
					to_dir=0
					skip=0
					;;
				--target-directory=* | -t?*) to_dir=0 ;;
				-*) ;;
				*) ops+=("$a") ;;
				esac
			done
			# the last operand is the destination, unless a flag already named one
			if [ "$to_dir" -ne 0 ]; then
				if [ "${#ops[@]}" -gt 1 ]; then
					unset "ops[$((${#ops[@]} - 1))]"
				else
					ops=() # a lone operand is the destination, or the command is malformed
				fi
			fi
			;;
		esac
		copies_env_operand ${ops[@]+"${ops[@]}"} || return 1
		;;
	esac
	return 0
}

leading_command() {
	local raw=$1 w i=0
	local words=()
	split_words "$raw"
	words=(${SPLIT_WORDS[@]+"${SPLIT_WORDS[@]}"})
	while [ "$i" -lt "${#words[@]}" ]; do
		w=${words[$i]}
		case $w in *=*)
			i=$((i + 1))
			continue
			;;
		esac
		command_word "$w"
		case $COMMAND_WORD in
		sudo | nohup | nice | time | command | builtin | exec | if | then | else | elif | while | until | do | '!') i=$((i + 1)) ;;
		env)
			# Mirrors check_segment for `env NAME=value cmd` only: any option stops this walk,
			# where check_segment's `env_prefix_width` reads past it. An `env` dump is not the
			# advisory's subject.
			if [ $((i + 1)) -lt "${#words[@]}" ]; then
				case ${words[$((i + 1))]} in -*) break ;; *) i=$((i + 1)) ;; esac
			else
				break
			fi
			;;
		*) break ;;
		esac
	done
	[ "$i" -lt "${#words[@]}" ] || return 1
	command_word "${words[$i]}"
	printf '%s' "$COMMAND_WORD"
}

# Normalise ONE operand for the signature. `$d`, `${d}` and `${d:?}` name the same target,
# and after 8.0.0 they must produce the same signature, because the advisory now ASKS for the
# `${d:?}` spelling. A rewrite the rail requested must not read as a new deletion and re-arm
# the prompt it was written to satisfy — that trap is what turns a safety rewrite into a
# second turn, and a second turn is what the session was trying to avoid when it renamed the
# directory instead (AMH ledger row DC004).
#
# Only the two forms that name the same thing are folded. `${d:-/tmp}` and `${d:+x}` are NOT:
# they SUBSTITUTE a different value, so they can address a path the bare variable never
# would, and folding them would let one deletion clear the advisory for another.
#
# The fold is one-directional in intent and symmetric in fact: clearing `${d:?}` also clears
# `$d`. Living with that is deliberate — reaching the guarded spelling means the prompt was
# already seen and answered, which is the whole cost this rail charges.
normalize_operand() { # sets NORMALIZED
	local w=$1 # split: `local w=$1 n=${#w}` expands ${#w} BEFORE w exists — see split_words
	local n=${#w} i=0 acc='' c inner name rest close fold
	while [ "$i" -lt "$n" ]; do
		c=${w:i:1}
		if [ "$c" = '$' ] && [ "${w:i+1:1}" = '{' ]; then
			rest=${w:i+2}
			close=${rest%%\}*}
			if [ "$close" = "$rest" ]; then # no closing brace: copy verbatim
				acc=$acc$c
				i=$((i + 1))
				continue
			fi
			inner=$close
			name=${inner%%[!A-Za-z0-9_]*}
			# The suffix decides, and `:?` must be matched LITERALLY: written as an
			# unquoted pattern the `?` is a glob for any character, which folded
			# `${d:-/tmp}` and `${d:+x}` into `$d` — exactly the substituting forms this
			# must leave alone.
			rest=${inner#"$name"}
			# The character AFTER the closing brace decides whether the braces were
			# load-bearing. `${d}build` is `$d` followed by `build`; `$dbuild` names a
			# different variable, so folding the first into the second collides two
			# unrelated deletions on one signature — the cross-target silence the rearm
			# exists to stop, reached through the idiomatic reason braces exist. Fold only
			# when what follows cannot continue an identifier.
			case ${w:i+2+${#inner}+1:1} in
			[A-Za-z0-9_]) fold=0 ;;
			*) fold=1 ;;
			esac
			if [ "$fold" -eq 1 ] && [ -n "$name" ] && { [ -z "$rest" ] || [ "${rest#':?'}" != "$rest" ]; }; then
				acc=$acc\$$name
			else
				acc=$acc\$\{$inner\}
			fi
			i=$((i + 2 + ${#inner} + 1))
			continue
		fi
		acc=$acc$c
		i=$((i + 1))
	done
	NORMALIZED=$acc
}
NORMALIZED=''

# The targets a rerun may NOT clear. Everything else in this tier is a one-time advisory:
# it buys a turn for a check and then gets out of the way, because two `rm -rf` commands in
# one session can be a scratch directory and a source tree and the guard cannot tell which.
# These paths are the case where it can. Deleting the filesystem root or a home directory is
# not a deletion whose intent a check could establish — there is no unit of work inside a
# repository that ends with it — so the advisory's whole premise ("stop once, let the
# deliberate rerun through") is wrong here, and the rerun that clears every other target is
# exactly the keystroke the reported incidents ended on.
#
# So this is the guard's ONE permanent denial, and three properties keep it from becoming the
# alarm that cries wolf:
#
#   * The list is literal and tiny. A path this function does not spell is not on it, and
#     widening it is a rule change, not a tweak — `/etc` is deliberately absent, and a fixture
#     in this file deletes `/etc` and asserts the ORDINARY advisory, so widening the list
#     breaks a test rather than silently changing a verdict.
#   * It reads the NORMALIZED operand, so `${HOME}`, `${HOME:?}` and `$HOME` are one target,
#     and the spellings that address the same directory — `/`, `//`, `/*`, `/*/`, `~/`,
#     `$HOME/.` — fold together. A rail an agent can step around by typing a trailing slash
#     is a rail that teaches the trailing slash.
#   * It names the CLASS of the target in its refusal, never the operand. The path is the
#     agent's own text and nothing is hidden by echoing it, but a home path carries a user
#     name, and this file has no reason to print one.
#
# The two variable spellings are the honest edge. A bare `$HOME` is caught because the name
# is right there; `"$R"` with `R=/` is not, and no scanner reading command text before the
# shell expands it ever will be. That case keeps the unexpanded-variable paragraph it already
# had, which is the rail asking the agent to print the expansion.
#
# A BRACE EXPANSION is read the way bash reads it, as the list of words it expands to, and the
# operand is catastrophic when ANY of them is: `~/{.cache,.npm}` is two subdirectories of home
# and keeps the advisory, while `~/{,.cache}` and `~/{*,.*}` name home itself and every entry in
# it. Only a `{` holding a top-level comma expands — `{x}` is a literal to bash and stays one
# here — and a `${...}` is a parameter, never a list. Quotes are gone by the time an operand
# gets here, so a quoted brace is expanded too; that is the reading this function already gives a
# quoted glob, and unlike bash, which expands no quoted brace. `cmd.exe` and PowerShell expand no
# braces, so their callers pass 0 and the operand is read as one path. Two bounds keep the cost
# bounded on hostile input: an operand longer than BRACE_LENGTH_CAP characters or holding more than
# BRACE_COUNT_CAP braces is read as one path, unexpanded, and the expansion judges at most
# BRACE_ALTERNATIVE_CAP words. A word it never
# produced keeps the ordinary advisory: a permanent denial is never issued on words it did not read.
BRACE_ALTERNATIVE_CAP=256
BRACE_COUNT_CAP=64
BRACE_LENGTH_CAP=1024
names_catastrophic_target() { # names_catastrophic_target <operand> <expand-braces:0|1>; sets DESTRUCTIVE_CATASTROPHIC_CLASS
	# An empty operand names nothing, and answering "the filesystem root" for it would be a
	# verdict invented from a caller's promise rather than read from an argument. The callers
	# drop empty operands today; a function that is right only while that stays true is the
	# shape this file keeps finding bugs in.
	[ -n "$1" ] || return 1
	local opens=${1//[!\{]/}
	if [ "${2:-1}" -eq 0 ] || [ "${#opens}" -gt "$BRACE_COUNT_CAP" ] || [ "${#1}" -gt "$BRACE_LENGTH_CAP" ]; then
		names_catastrophic_path "$1" "${2:-1}"
		return
	fi
	local queue=("$1") w alt seen=1
	while [ "${#queue[@]}" -gt 0 ]; do
		w=${queue[0]}
		queue=("${queue[@]:1}")
		if brace_alternatives "$w"; then
			for alt in "${BRACE_ALTS[@]}"; do
				[ "$seen" -lt "$BRACE_ALTERNATIVE_CAP" ] || break
				queue+=("$BRACE_PRE$alt$BRACE_POST")
				seen=$((seen + 1))
			done
			continue
		fi
		names_catastrophic_path "$w" 1 && return 0
	done
	return 1
}

# The first brace expansion in $1, as bash finds it: a `{` that is not a parameter's, closed at
# its own depth, with at least one comma at that depth. Sets BRACE_PRE, BRACE_ALTS and
# BRACE_POST and returns 0; returns 1 when $1 holds none. A backslash keeps the next character
# literal, as it does to bash. An alternative may itself hold braces; the caller expands again.
brace_alternatives() { # sets BRACE_PRE BRACE_ALTS BRACE_POST
	local w=$1
	local n=${#w} i=0 j c depth from commas
	BRACE_ALTS=()
	while [ "$i" -lt "$n" ]; do
		c=${w:i:1}
		case $c in
		\\) i=$((i + 2)); continue ;;
		'$')
			if [ "${w:i+1:1}" = '{' ]; then
				# Skip the parameter, nested ones included.
				depth=1 j=$((i + 2))
				while [ "$j" -lt "$n" ] && [ "$depth" -gt 0 ]; do
					case ${w:j:1} in
					'{') depth=$((depth + 1)) ;;
					'}') depth=$((depth - 1)) ;;
					esac
					j=$((j + 1))
				done
				i=$j
				continue
			fi
			;;
		'{')
			depth=1 j=$((i + 1)) from=$((i + 1)) commas=0
			BRACE_ALTS=()
			while [ "$j" -lt "$n" ]; do
				case ${w:j:1} in
				\\) j=$((j + 1)) ;;
				'{') depth=$((depth + 1)) ;;
				'}')
					depth=$((depth - 1))
					[ "$depth" -eq 0 ] && break
					;;
				,)
					if [ "$depth" -eq 1 ]; then
						BRACE_ALTS+=("${w:from:j-from}")
						from=$((j + 1))
						commas=$((commas + 1))
					fi
					;;
				esac
				j=$((j + 1))
			done
			if [ "$j" -lt "$n" ] && [ "$commas" -gt 0 ]; then
				BRACE_ALTS+=("${w:from:j-from}")
				BRACE_PRE=${w:0:i}
				BRACE_POST=${w:j+1}
				return 0
			fi
			BRACE_ALTS=()
			;;
		esac
		i=$((i + 1))
	done
	return 1
}
BRACE_PRE='' BRACE_POST='' BRACE_ALTS=()

# One operand with no brace expansion left in it — see `names_catastrophic_target`. The second
# argument is 1 for a POSIX shell's operand, whose `[!.]` means "not a dot"; `cmd.exe` reads it as
# text and PowerShell as a set holding `!` and `.`, so on those arms it is left alone.
names_catastrophic_path() { # names_catastrophic_path <operand> <posix-globs:0|1>; sets DESTRUCTIVE_CATASTROPHIC_CLASS
	local w prev c dots
	[ -n "$1" ] || return 1
	normalize_operand "$1"
	w=$NORMALIZED
	# WINDOWS SPELLINGS, read before the fold so that the fold below sees one shape. Three
	# reported deletions reached the root of a Windows drive through ordinary-looking commands
	# whose operand widened at the last moment, and on a Windows host the same root has
	# spellings this list read as nothing: `C:\`, `C:/`, `\\?\C:\`, Git Bash's `/c/` and WSL's
	# `/mnt/c` (AMH ledger row DD038). A backslash is read as a separator ONLY where the operand
	# is Windows-shaped — a drive letter, a leading `\\`, or nothing but backslashes — because in
	# a bash operand it is usually an escape: `rm -rf \*` and `rm -rf ~/\*` name a file called
	# `*`, and reading them as `/*` denied them forever as the root. The remaining cost on Linux
	# is a file literally named `\`, denied as the root. A device prefix (`\\?\`, `\\.\`) is
	# dropped only in front of a drive letter, so `//./home` keeps reading as `/home`. The drive
	# is then set aside — `prefix` keeps its spelling for the `HOME` comparison below — and the
	# rest is folded exactly as a POSIX path is: `C:\*` is every entry of that drive's root, as
	# `/*` is of this one.
	local drive=0 prefix=''
	case $w in
	[A-Za-z]:* | \\\\* | *\\*)
		case $w in
		[A-Za-z]:* | \\\\*) w=${w//\\//} ;;
		*[!\\]*) ;;
		*) w=${w//\\//} ;;
		esac
		;;
	esac
	case $w in '//?/'[A-Za-z]:* | '//./'[A-Za-z]:*) w=${w:4} ;; esac
	while :; do
		case $w in *//*) w=${w//\/\//\/} ;; *) break ;; esac
	done
	case $w in
	# A bare drive letter is that drive's CURRENT directory to `cmd.exe` and to PowerShell, not
	# its root — but no unit of work names one as a deletion target, and it is the spelling a
	# lost path separator leaves behind.
	[A-Za-z]:)
		DESTRUCTIVE_CATASTROPHIC_CLASS="a bare Windows drive letter, which names that drive's current directory rather than any path you wrote"
		return 0
		;;
	[A-Za-z]:/*) drive=1 prefix=${w:0:2} w=${w:2} ;;
	/[A-Za-z] | /[A-Za-z]/*) drive=1 prefix=${w:0:2} w=${w:2} ;;
	/mnt/[A-Za-z] | /mnt/[A-Za-z]/*) drive=1 prefix=${w:0:6} w=${w:6} ;;
	/cygdrive/[A-Za-z] | /cygdrive/[A-Za-z]/*) drive=1 prefix=${w:0:11} w=${w:11} ;;
	esac
	# Fold the spellings that address the same directory, and fold them to a FIXPOINT: each
	# step below can expose a spelling another step folds, so one pass in a fixed order is a
	# rail with a sidestep in whatever order it did not run. A single pass that stripped the
	# trailing glob before the trailing slash denied `rm -rf /*` forever and gave `rm -rf /*/`
	# — every directory under the root — the one-time advisory (AMH ledger row DD035). Every
	# step shortens the operand or leaves it alone, so the loop ends.
	#
	# `..` is NOT folded, here or anywhere in this function: what it climbs to depends on
	# symlinks the guard cannot see, and the refusal text names it among what this list misses.
	# The steps below are identities on any path — a repeated separator, a `.` component and a
	# trailing separator never change which directory is named — and the glob steps fold a
	# pattern onto the name it matches or the directory whose entries it matches.
	while :; do
		prev=$w
		# Repeated separators collapse, leading ones included: `//home` is `/home` to every
		# kernel that resolves it, and a rail that reads them as different targets is a rail with
		# a one-character sidestep. A `.` between separators names the directory it sits in.
		w=${w//\/\//\/}
		w=${w//\/.\//\/}
		# Globs, but ONLY on an operand that is already rooted or tilde'd. Stripping them from
		# anything would fold the commonest deletion in the world — `rm -rf *` in some directory
		# the guard cannot see — into the filesystem root and deny it forever, which is the false
		# positive this whole tier is written to avoid. `/**` and `/*` address the same
		# directory; `*` addresses whatever you happen to be standing in, and this rail has
		# nothing true to say about that.
		case $w in
		/* | '~'* | '$'*)
			# A last component made only of `*` and `?`, with at least one `*`, matches every
			# entry of its directory at least as long as its `?` count — `?*` is every entry,
			# and it is how git spells "everything" in a pathspec. It goes first because the
			# run below would strip its `*` and leave a `?` that matches one-letter names only.
			# A component of `?` alone matches only names that long, and is left alone.
			#
			# The same component behind one leading `.` is every HIDDEN entry, as `.*` is —
			# `.?*` and `.??*` are the spellings that skip `..`, and `~/.ssh` and `~/.gnupg` are
			# in all of them. Two bracket expressions are read as the `?` they equal for this
			# purpose: `[!.]` and `[^.]`, any character but a dot, which is how `*` itself
			# treats a leading one — `/[!.]*` is `/*`, and `~/.[!.]*` is `~/.?*`. Any other
			# bracket narrows the names it matches (`[a-m]*`, `[!.a]*`), so it deletes PART of
			# the directory and keeps the advisory (AMH ledger row DD044).
			case $w in
			*/*)
				c=${w##*/}
				if [ "${2:-1}" -eq 1 ]; then
					c=${c//'[!.]'/?}
					c=${c//'[^.]'/?}
				fi
				dots=${c#.}
				case $dots in
				'' | *[!*?]*) ;;
				*'*'*) w=${w%/*}/ ;;
				esac
				;;
			esac
			# A trailing run of `*` inside a component matches the name before it too: `/home*`
			# includes `/home`.
			while :; do
				case $w in
				*'*') w=${w%\*} ;;
				*) break ;;
				esac
			done
			;;
		esac
		# A trailing `/.` and a trailing separator. `/.` strips to the empty string rather than
		# to `/`, which is why emptiness is restored below: what began as a non-empty operand and
		# lost every separator and glob was addressing the root.
		case $w in
		*/.) w=${w%/.} ;;
		?*/) w=${w%/} ;;
		esac
		[ "$w" = "$prev" ] && break
	done
	[ -n "$w" ] || w=/
	# On a drive the list is the Windows one, and it is matched without regard to case because
	# the filesystem is: `C:\USERS` is `C:\Users`. `Users\<name>` is a home directory by the
	# platform's own fixed convention, which is why it is on this list when `/home/<name>` is
	# not — see the `$HOME` comparison below for why the POSIX one is read rather than assumed.
	# Nothing else under a drive is: `C:\Windows` and `C:\Program Files` are as absent as
	# `/etc`, for the same reason.
	if [ "$drive" -eq 1 ]; then
		case $w in
		/)
			DESTRUCTIVE_CATASTROPHIC_CLASS='the root of a Windows drive'
			return 0
			;;
		/[Uu][Ss][Ee][Rr][Ss])
			DESTRUCTIVE_CATASTROPHIC_CLASS='the directory holding every home directory on this machine'
			return 0
			;;
		/[Uu][Ss][Ee][Rr][Ss]/*/*) ;;
		/[Uu][Ss][Ee][Rr][Ss]/?*)
			DESTRUCTIVE_CATASTROPHIC_CLASS='a home directory'
			return 0
			;;
		esac
		# A single-letter first component is a drive only to Git Bash and Cygwin; a `HOME` of
		# `/d/home/bob` or `/u/bob` is still the home it names, and the comparison below is how
		# that was denied before drives were read at all.
		case ${HOME:-} in
		'' | /) ;;
		*)
			if [ "$prefix${w%/}" = "${HOME%/}" ]; then
				DESTRUCTIVE_CATASTROPHIC_CLASS='your home directory'
				return 0
			fi
			;;
		esac
		return 1
	fi
	# shellcheck disable=SC2016 # `$HOME` is matched as command TEXT and never expanded here.
	case $w in
	/)
		DESTRUCTIVE_CATASTROPHIC_CLASS='the filesystem root'
		return 0
		;;
	'~' | '$HOME')
		DESTRUCTIVE_CATASTROPHIC_CLASS='your home directory'
		return 0
		;;
	# `~name` with no separator left is another account's home directory, and the shell
	# expands it whether or not the account exists. `~name/sub` is a directory INSIDE one and
	# must fall through to the ordinary advisory, which is why it gets its own arm first: a
	# `case` glob's `*` matches `/` too, so `'~'[!/]*` alone read `~name/sub` as the whole home
	# and denied a subdirectory permanently. The fold above never removes the separator before
	# a name, so anything with a path inside it keeps one for this arm to see.
	'~'*/*) ;;
	'~'?*)
		DESTRUCTIVE_CATASTROPHIC_CLASS='a home directory'
		return 0
		;;
	/root)
		DESTRUCTIVE_CATASTROPHIC_CLASS="the root user's home directory"
		return 0
		;;
	/home | /Users)
		DESTRUCTIVE_CATASTROPHIC_CLASS='the directory holding every home directory on this machine'
		return 0
		;;
	esac
	# The literal path `$HOME` currently holds, for the session that runs this. It is read
	# rather than assumed because `/home/<name>` is one convention among several and the
	# reported incident lost `~/.ssh` and `~/.gnupg` under exactly this spelling. Skipped when
	# HOME is unset or empty (nothing to compare) or `/` (the case above already holds it, and
	# treating every operand as a home directory because HOME is degenerate would be a rail
	# that fires on everything).
	case ${HOME:-} in
	'' | /) ;;
	*)
		if [ "$w" = "${HOME%/}" ]; then
			DESTRUCTIVE_CATASTROPHIC_CLASS='your home directory'
			return 0
		fi
		;;
	esac
	return 1
}

# The interpreter half of the destructive rail, and an ADVISORY on purpose — read why before
# strengthening it. The verb tiers above judge a COMMAND; this judges the PROGRAM TEXT an
# interpreter was handed, which is the one thing this file's first design rule says it may not
# do: text that merely CONTAINS a dangerous spelling — a commit message, a doc heredoc, this
# script's own fixtures — must never be treated as the command. A permanent denial keyed on
# program text would brick `git commit -m '... shutil.rmtree("/") ...'` forever, which is a
# sentence this repository has already had to write. So the advisory fires only when the
# segment's leading word is an enumerated interpreter, that segment carries an inline-code flag,
# and the FLAG'S ARGUMENT names an enumerated deletion call before an opening parenthesis. Three
# lists, all failing open, and the result is one turn of thought, not a verdict.
#
# What it therefore does NOT see, none of it an oversight:
#   * A SCRIPT FILE. `python3 cleanup.py` carries no call text, and no scanner here opens a
#     file to classify it (AMH ledger row DB027). Same for a test suite: `pytest` is the shape
#     the reported incident actually ran, and it is invisible here by construction.
#   * A HEREDOC BODY, stripped before any scan, and anything behind `bash -c`, `xargs` or a
#     wrapper outside the transparent-prefix list.
#   * ANY LANGUAGE OR SPELLING OFF THE LISTS. `os.system('rm -rf /')`, a base64 payload, an
#     import alias, a deletion written as a loop of `os.rmdir`. Enumerating interpreters cannot
#     close this and a broader advisory over interpreter WRITES was declined once already
#     (AMH ledger row DC007) for blocking ordinary work while missing every other language.
# The rule that covers all of that is in the constitution, not in this script, and the advisory
# says so in its own words rather than letting a cleared prompt read as coverage.
INTERPRETER_COMMANDS=' python python2 python3 node nodejs ruby perl deno bun php '
# Deliberately short: each name is a deletion primitive whose presence in a one-liner is the
# whole shape. `unlink` and `os.remove` earn their place because the reported class is a walk
# plus a per-entry removal, not always a single recursive call.
INTERPRETER_DELETE_CALLS=' rmtree remove_tree removedirs rm_rf rmSync rmdirSync rimraf remove_dir_all unlink os.remove '
# The flags that introduce INLINE PROGRAM TEXT, which is the only thing this tier reads. Their
# argument is the next word, or the tail of a `--eval=…` spelling.
INTERPRETER_CODE_FLAGS=' -c -e -E -r -p --eval --print '

# True when the segment's own program text NAMES a deletion call — `<call>` followed by an
# opening parenthesis. Three narrowings live in that sentence, and each one closes a false
# positive that shipped in this tier's first form:
#   * PROGRAM TEXT, never the segment. Matching the whole segment read every operand too, so
#     `python3 -m pytest tests/test_unlink.py` and `ruby -e "puts File.read(ARGV[0])"
#     docs/unlink.md` were both advised — a test-suite invocation and a pure READ, in a
#     repository that has deletion code and therefore has files named after it.
#   * THE PARENTHESIS. Without it, `unlink` matched `unlink_count`, `help(os.unlink)` and
#     `re.sub(r"unlink", …)` — word-anywhere matching, which this file's own bug history names.
#     Accepted miss in exchange: a paren-less call, `FileUtils.rm_rf "path"` above all.
#   * A LIST OF FLAGS, not a category. A program reached any other way — a script file, stdin, a
#     heredoc — carries no text here to read, which is the same limit stated everywhere else.
# One line, no command text, no newline. Empty output (no digest tool) is a refusal, not a
# signature: the caller re-advises rather than recording something it cannot key on.
interpreter_signature() { # interpreter_signature <command>
	local flat=${1//$'\n'/ }
	if command -v sha256sum >/dev/null 2>&1; then
		printf '%s' "$flat" | sha256sum 2>/dev/null | cut -d' ' -f1
	elif command -v shasum >/dev/null 2>&1; then
		printf '%s' "$flat" | shasum -a 256 2>/dev/null | cut -d' ' -f1
	elif command -v cksum >/dev/null 2>&1; then
		printf '%s' "$flat" | cksum 2>/dev/null | tr -cd '0-9 ' | tr ' ' '-'
	else
		return 1
	fi
}

names_inline_deletion_call() { # sets INTERPRETER_CALL
	local prog=$1 call
	INTERPRETER_CALL=''
	for call in $INTERPRETER_DELETE_CALLS; do
		case $prog in
		*"$call"'('* | *"$call"' ('*)
			INTERPRETER_CALL=$call
			return 0
			;;
		esac
	done
	return 1
}

is_interpreter_deletion() { # sets INTERPRETER_CALL and INTERPRETER_LEAD
	local cmd=$1 seg lead base w i found=1
	local words=()
	INTERPRETER_CALL=''
	INTERPRETER_LEAD=''
	# Cheap pre-gate, and it is about COST rather than correctness. Everything below walks the
	# command character by character, and this tier would otherwise add a third such pass to
	# every command in the session — a 34 KB commit message paid +50% for a tier that cannot
	# fire on it. A command whose raw text names no deletion call at all cannot reach a verdict
	# here, so answer that with one pattern match per call and stop (see the timing note at the
	# top of this file: a guard slow enough to hit the hook timeout gets removed, not fixed).
	for w in $INTERPRETER_DELETE_CALLS; do
		case $cmd in *"$w"*) found=0; break ;; esac
	done
	[ "$found" -eq 0 ] || return 1
	found=1
	cmd=$(strip_heredocs "$cmd")
	split_segments "$cmd"
	for seg in ${SEGMENTS[@]+"${SEGMENTS[@]}"}; do
		[ -n "${seg// /}" ] || continue
		lead=$(leading_command "$seg") || continue
		base=${lead##*/}
		case $INTERPRETER_COMMANDS in
		*" $base "*) ;;
		*) continue ;;
		esac
		split_words "$seg"
		words=(${SPLIT_WORDS[@]+"${SPLIT_WORDS[@]}"})
		for ((i = 0; i < ${#words[@]}; i++)); do
			w=${words[$i]}
			case $INTERPRETER_CODE_FLAGS in
			*" $w "*)
				i=$((i + 1))
				[ "$i" -lt "${#words[@]}" ] || break
				if names_inline_deletion_call "${words[$i]}"; then
					INTERPRETER_LEAD=$base
					found=0
				fi
				;;
			esac
			case $w in
			--eval=* | --print=*)
				if names_inline_deletion_call "${w#*=}"; then
					INTERPRETER_LEAD=$base
					found=0
				fi
				;;
			esac
			[ "$found" -eq 0 ] && break
		done
		[ "$found" -eq 0 ] && break
	done
	return "$found"
}

# Where a path lands once git's `-C` has moved it into DIR: joined onto DIR, unless it is
# already anchored — a leading `/` or `~`, or a leading `$` this guard cannot expand and does
# not guess at — in which case it stands alone, as it does for git. Consecutive `-C` options
# compose the same way, which is git's own rule. The result is TEXT for
# `names_catastrophic_target`, whose fold then reads `~/.` as `~` and `//build` as `/build`.
git_place_join() { # git_place_join <dir> <path> -> sets JOINED
	case $2 in
	'') JOINED=$1 ;;
	/* | '~'* | '$'*) JOINED=$2 ;;
	*)
		if [ -n "$1" ]; then JOINED=$1/$2; else JOINED=$2; fi
		;;
	esac
}
JOINED=''

# Record what a confirmed destructive segment is aimed AT. The target is the whole risk
# here — unlike the dotenv and key-material rails, where every hit means the same thing
# ("you are about to read a secret"), two `rm -rf` commands in one session can be a
# scratch directory and a source tree. So the operands are collected, and two properties
# of the command TEXT that no amount of good intent substitutes for:
#
#   DESTRUCTIVE_UNEXPANDED — an operand still contains a `$`. The guard sees the command
#     before the shell expands it, so it cannot know what the variable holds; the agent
#     can, and the check costs one `printf`.
#   DESTRUCTIVE_ROOTISH — an operand begins with a plain VARIABLE reference and contains a
#     `/`. This is the shape that turns into an absolute path when the variable is empty:
#     `rm -rf "$S/base"` with an unset `S` is `rm -rf /base`. It is the failure mode this
#     rail exists for, and it is the one the advisory used not to mention.
#
# "Plain variable reference" is doing real work in that sentence, because this branch emits
# the strongest paragraph the advisory has and an alarm that cries wolf is one an agent
# learns to skim. Three exclusions, each because the empty-expansion failure mode is
# genuinely absent, not merely unlikely:
#
#   `$(pwd)/x`, `$((n))/x`  — a substitution is not a variable; there is nothing to check
#                             for emptiness, and telling the agent to check one is a false
#                             instruction from a rail whose whole value is being believed.
#   `${S:-/tmp}/x`          — a defaulted or alternate expansion cannot yield the empty
#                             string by the route this warns about.
#   `$HOME/x`, `$PWD/x`     — always-set shell variables. These are the commonest safe
#     `$TMPDIR/x`, `$ROOT/x`  spelling of a scratch path by a wide margin.
#
# All three still set DESTRUCTIVE_UNEXPANDED, so they get the weaker "print the expansion"
# text. The exclusion narrows which paragraph fires, never whether the advisory fires.
# Fold `${NAME}` and `${NAME:?…}` to `$NAME` throughout <text>, under `normalize_operand`'s rule
# for an operand: only when the character after the closing brace cannot continue a name, and
# never the substituting forms (`${NAME:-…}`, `${NAME:+…}`). It steps from one `${` to the
# next rather than one character at a time, because the text is a whole command line and can
# carry a heredoc of many kilobytes. Sets FOLDED_TEXT.
# shellcheck disable=SC2016 # the `${` patterns are literal command text, not expansions.
fold_guarded_vars() { # fold_guarded_vars <text>
	local left=$1 folded='' inner name rest after
	while :; do
		case $left in *'${'*) ;; *) break ;; esac
		folded=$folded${left%%'${'*}
		left=${left#*'${'}
		case $left in
		*'}'*) ;;
		*)
			folded=$folded'${'
			continue
			;;
		esac
		inner=${left%%\}*}
		after=${left#*\}}
		name=${inner%%[!A-Za-z0-9_]*}
		rest=${inner#"$name"}
		case ${after:0:1} in
		[A-Za-z0-9_]) folded=$folded\$\{$inner\} ;;
		*)
			if [ -n "$name" ] && { [ -z "$rest" ] || [ "${rest#':?'}" != "$rest" ]; }; then
				folded=$folded\$$name
			else
				folded=$folded\$\{$inner\}
			fi
			;;
		esac
		left=$after
	done
	FOLDED_TEXT=$folded$left
}

record_destructive_targets() { # record_destructive_targets <kind> <operand>...
	local kind=$1 w bare name entry braces=1
	shift
	# `cmd.exe` and PowerShell expand no braces, so their operands are read as written.
	case $kind in cmd-* | ps-*) braces=0 ;; esac
	# Whether this verb's operands are filesystem PATHS or git REVISIONS decides whether the
	# rootish paragraph is allowed to fire, and it is a correctness question rather than a
	# stylistic one. That paragraph asserts a specific mechanism — "if that variable is empty
	# the command addresses an absolute path instead" — and for a revision operand the
	# assertion is simply false: `git reset --hard "$UPSTREAM/main"` with `$UPSTREAM` unset is
	# `git reset --hard /main`, which git rejects with `fatal: ambiguous argument '/main':
	# unknown revision`. No absolute path is ever addressed. The exclusion list this joins
	# exists for exactly this reason — a rail whose whole value is being believed may not hand
	# the agent a false instruction to check.
	local revision_operands=1
	case $kind in
	git-reset-hard | git-checkout-force | git-switch-force) revision_operands=0 ;;
	esac
	# The data-plane kinds take the same exemption for a stronger version of the same reason:
	# their recorded operands are flag names and database names, never filesystem paths, so
	# the rootish paragraph's mechanism — an empty variable widening a path to an absolute one
	# — describes nothing that can happen to them. They get their own paragraph instead.
	case $kind in
	supabase-* | prisma-* | rails-db-* | dropdb | psql-* | drizzle-kit-* | package-script-*)
		revision_operands=0
		DESTRUCTIVE_DATAPLANE=1
		;;
	esac
	# The script arm judged a NAME and never the script, which is a weaker basis than any other
	# kind in this tier has and gets its own paragraph rather than being folded into the shared
	# one. A rail that let a cleared prompt imply it had read the package manifest would be
	# claiming a check nobody performed.
	#
	# TWO ways that happens, and the second is why this is not a `kind` test alone: the name may
	# be one this dispatch recognises (`db:push`), or `npm run` may resolve a script whose name
	# collides with a tool the tier knows (`npm run dropdb` reaches the `dropdb` arm having read
	# nothing but a script name). Accepted miss in the other direction: `pnpm exec db:push` runs
	# a BINARY with that name and still gets the paragraph, which overstates the guard's
	# uncertainty rather than its coverage — the safe direction, and no such binary exists.
	case $kind in
	package-script-*) DESTRUCTIVE_SCRIPTNAME=1 ;;
	esac
	case ${DESTRUCTIVE_FROM_SCRIPT_NAME:-0} in 1) DESTRUCTIVE_SCRIPTNAME=1 ;; esac
	# Whether the verb DELETES or merely overwrites decides the advisory's lead sentence. The
	# shared text was written for `rm` and says "delete" seven times; against `git worktree
	# add`, which deletes nothing, every one of those is false, and an agent that notices is
	# entitled to classify the whole advisory as a false positive and rerun without looking.
	#
	# `DESTRUCTIVE_DELETES` is COMMAND-scoped — it survives every segment, because the lead
	# sentence it picks describes the command as a whole. The catastrophic gate below needs the
	# opposite scope, so it gets its own SEGMENT-scoped local: without it, an earlier `rm` in
	# the same command line lends its "deletes" property to a later `git worktree add "$HOME"`,
	# and the permanent denial then prints "the deletion is aimed at your home directory" about
	# a verb that deletes nothing — a false sentence attached to the one verdict no rerun can
	# clear.
	local deletes_here=0
	case $kind in
	rm | git-clean | git-rm | git-worktree-remove | cmd-rmdir | cmd-del | ps-remove-item)
		DESTRUCTIVE_DELETES=1
		deletes_here=1
		;;
	esac
	# A worktree removed as a directory was the task of the reported drive-root deletion behind
	# this arm (AMH ledger row DD038), and git has a verb for that which needs no path nested
	# inside another shell's quotes. The advisory names it.
	if [ "$deletes_here" -eq 1 ] && [ "$kind" != git-worktree-remove ]; then
		for w in "$@"; do
			case $w in *[Ww][Oo][Rr][Kk][Tt][Rr][Ee][Ee][Ss]*) DESTRUCTIVE_WORKTREE=1 ;; esac
		done
	fi
	# The leading operands the `git` arm marked as git's own directory options, one letter
	# each: C for `-C`, W for `--work-tree`, G for `--git-dir`. They stay operands for
	# everything else here — an unexpanded `-C "$D"` is still the agent's to print, and still
	# part of the signature — and only the catastrophic question reads them differently,
	# because git itself does: `-C` moves the directory a relative pathspec is read from, a
	# `--work-tree` bounds what a clean with nothing narrower can reach, and a `--git-dir`
	# names repository metadata that none of these verbs deletes.
	#
	# Only a git verb reads them. The marks are a global the `git` arm sets per bash segment, and
	# PowerShell's `Remove-Item` and `cmd /c` arms reach this function without passing through
	# that arm's reset, so in one PowerShell command a `git -C` or `--git-dir` statement — any
	# verb, `status` included — left its letters for the deletion judged after it. That deletion
	# then read its first operand as git's directory, never as the target, and
	# `git -C build clean -fdx; Remove-Item -Recurse -Force C:\` got the one-time advisory instead
	# of the permanent denial (AMH ledger row DD064).
	local places='' place='' tree='' pathspecs=0 whole=0
	case $kind in git-*) places=${DESTRUCTIVE_PLACE_KINDS:-} ;; esac
	for w in "$@"; do
		case $w in *'$'*) DESTRUCTIVE_UNEXPANDED=1 ;; esac
		if [ -n "$places" ]; then
			case ${places:0:1} in
			C)
				git_place_join "$place" "$w"
				place=$JOINED
				;;
			W) tree=$w ;;
			esac
			places=${places:1}
		# Only for a verb that deletes a path — THIS segment's verb, never the command's
		# (see `deletes_here` above). A revision operand is not a path at all, and the
		# data-plane kinds record flags and database names, so asking either of them whether
		# they name the filesystem root is asking a question about the wrong thing — the same
		# reason the rootish paragraph is gated on `revision_operands`.
		elif [ "$deletes_here" -eq 1 ] && [ "$revision_operands" -eq 1 ]; then
			pathspecs=1
			# A git magic pathspec (`:/`, `:(top)`) can address the top of the work tree,
			# which this guard cannot place; it is judged below as if no pathspec narrowed
			# the command, which is the reading it had before pathspecs were placed at all.
			# Git's only: to `rm`, a leading `:` is an ordinary file name.
			if [ "${kind#git-}" != "$kind" ] && [ "${w#:}" != "$w" ]; then
				whole=1
			else
				# Judged where it lands: `-- build` under `-C "$HOME"` is `$HOME/build`, and
				# `-- .` under the same `-C` is the home directory itself.
				git_place_join "$place" "$w"
				names_catastrophic_target "$JOINED" "$braces" && DESTRUCTIVE_CATASTROPHIC=1
				# Run from outside a `--work-tree`, git reads a pathspec from the TOP of that
				# tree, and where the command stands is invisible here — so the pathspec is
				# judged on the tree as well: `--work-tree="$HOME" clean -fd -- .` empties home.
				if [ -n "$tree" ]; then
					git_place_join "$place" "$tree"
					git_place_join "$JOINED" "$w"
					names_catastrophic_target "$JOINED" "$braces" && DESTRUCTIVE_CATASTROPHIC=1
				fi
			fi
		fi
		# `${S}/base` and `$S/base` are the same question; `$(cmd)/base` is not a
		# variable at all, and a `$` followed by anything else names nothing.
		bare=''
		# shellcheck disable=SC2016 # these patterns are literal `$` in command TEXT.
		case $w in
		'$('*) ;;
		'${'*) bare=${w#??} ;;
		'$'[A-Za-z_]*) bare=${w#?} ;;
		esac
		[ -n "$bare" ] || continue
		name=${bare%%[!A-Za-z0-9_]*}
		# The character terminating the name decides whether a default can rescue it.
		case ${bare#"$name"} in [:=?+-]*) continue ;; esac
		case $name in HOME | PWD | TMPDIR | ROOT) continue ;; esac
		# Only the spellings that carry a path separator can become an absolute path.
		case $bare in *'/'*) [ "$revision_operands" -eq 1 ] && DESTRUCTIVE_ROOTISH=1 ;; esac
	done
	# A `git clean` that names no pathspec cleans the directory it runs in, and from outside
	# its `--work-tree` it cleans all of that tree, so there the directory options ARE the
	# target: `git -C "$HOME" clean -fd` and the dotfiles spelling `git --work-tree="$HOME"
	# clean -fd` both empty a home directory of everything git does not track. A magic
	# pathspec gets the same reading on every deleting verb. Only `git clean` treats an empty
	# pathspec as "here"; the other deleting git verbs refuse to run without one.
	if [ "$deletes_here" -eq 1 ] && [ "$revision_operands" -eq 1 ] &&
		{ [ "$whole" -eq 1 ] || { [ "$kind" = git-clean ] && [ "$pathspecs" -eq 0 ]; }; }; then
		[ -n "$place" ] && names_catastrophic_target "$place" "$braces" && DESTRUCTIVE_CATASTROPHIC=1
		if [ -n "$tree" ]; then
			git_place_join "$place" "$tree"
			names_catastrophic_target "$JOINED" "$braces" && DESTRUCTIVE_CATASTROPHIC=1
		fi
	fi
	# One entry per destructive SEGMENT, and the entry names the command kind as well as
	# the operands. Without the kind, `git clean -fdx` and a literal `rm -rf '<work tree>'`
	# were the same signature — a sentinel an operand can spell is not a sentinel. Operands
	# are `%q`-quoted before they are joined, so a space or a newline inside one target can
	# no longer read as the boundary between two: `rm -rf "a b"` and `rm -rf a b` are
	# different deletions and must not clear each other.
	if [ "$#" -eq 0 ]; then
		entry=$kind
	else
		# Normalised for the SIGNATURE only. The detection above reads the operand as
		# written, because `${d:?}` and `$d` differ in exactly the property it reports.
		local norm=()
		for w in "$@"; do
			normalize_operand "$w"
			norm+=("$NORMALIZED")
		done
		entry="$kind $(printf '%q\n' "${norm[@]}" | LC_ALL=C sort | tr '\n' ' ')"
	fi
	# Behind `xargs` the operands above are not the target set: the targets are whatever its
	# input produces at run time, so an entry keyed on them alone would be one signature for
	# every `… | xargs rm -rf` in the session, and the first rerun would clear them all — the
	# category one-shot this rail's rearm rule exists to refuse (AMH ledger row DB030). The
	# input's producer is in the COMMAND TEXT, so the entry is keyed on that too, rearming per
	# command text as the interpreter tier does, and by a digest for that tier's reason: a
	# command line can carry a literal credential, and the state file is world-readable. The
	# text digested is the command as the host handed it over, before either comment reading,
	# and the entry carries the kind and NOT the operands, which the digest already covers: the
	# two readings can hand this function different operands for one command, and keying on
	# them made such a command prompt twice. The text is digested with `${VAR:?}` and `${VAR}`
	# folded to `$VAR`, as `normalize_operand` folds an operand, because the advisory promises
	# that the guarded rewrite it asks for is the rerun and not a second prompt (AMH ledger row
	# DC004). No digest tool means no key, and this advisory then re-fires on every attempt
	# (`DESTRUCTIVE_UNKEYABLE`): loud, the direction an advisory may fail, and what the
	# interpreter and hook-file tiers do too (`ADVISORY_UNKEYABLE`).
	if [ "${DESTRUCTIVE_VIA_XARGS:-0}" -eq 1 ]; then
		DESTRUCTIVE_XARGS=1
		local digest
		fold_guarded_vars "${DESTRUCTIVE_COMMAND_TEXT:-}"
		if digest=$(interpreter_signature "$FOLDED_TEXT") && [ -n "$digest" ]; then
			entry="xargs:$digest $kind"
		else
			DESTRUCTIVE_UNKEYABLE=1
			entry="xargs:no-digest $kind"
		fi
	fi
	DESTRUCTIVE_TARGETS+=("$entry")
}

# True when the guard cannot see what a tree-mutating git verb is about to address. The verbs
# added after `git clean` are armed ONLY on this condition, and the narrowing is the whole
# reason they can ship at all.
#
# `git reset --hard HEAD~1`, `git checkout -f main` and `git worktree add wt HEAD` are ordinary,
# correct, high-frequency commands. A rail that advises on every one of them is exactly the
# "alarm that cries wolf" this file's own comment warns about: an agent learns to skim the
# advisory, and it then stops working for `rm -rf` too. So the rail costs its false-positive
# budget only where the target is genuinely unknown at scan time — the shape a public incident
# report showed, where `git worktree add -q --detach "$TEMP_WT" HEAD` ran with `$TEMP_WT` unset
# and the tree did not survive it (AMH ledger row DC011).
#
# TWO ways the target is unknown, and the second one is not optional. Gating on `$` ALONE ships
# a rail whose escape hatch is strictly more destructive than the thing it stops: `git reset
# --hard "$BASE"` is advised, and an agent that drops the operand to silence the complaint gets
# `git reset --hard`, which discards every uncommitted change in the tree. Dropping an argument
# is the first thing anyone tries when a rail objects to an argument, so a gate that rewards it
# is worse than no gate. `.` and `:/` are the same proposition spelled explicitly: the target is
# everything. Neither addition costs a false positive, because every common correct spelling of
# these verbs names a literal ref (`HEAD~1`, `origin/main`, a branch).
#
# `rm` and `git clean` are deliberately NOT gated this way and must not become so. Their
# operands name a deletion whatever they expand to, so a fully literal one still earns its one
# turn of thought; that is the older contract and its fixtures pin it.
#
# Accepted miss, stated because the gate's name over-promises otherwise: this is a WORD-level
# test and cannot tell a path operand from a revision one, so `git worktree add wt "$REF"`
# arms on a commit-ish whose destination is literal and safe. Separating them needs a git
# query, which no rail here may make.
#
# A THIRD way, which needs no operand at all: behind `xargs` the operands written here are only
# the first ones, and the rest arrive from its input at run time (AMH ledger row DD062).
operands_unknown_target() { # operands_unknown_target <whole-tree-when-empty> <operand>...
	local empty_is_whole_tree=$1
	shift
	[ "${DESTRUCTIVE_VIA_XARGS:-0}" -eq 1 ] && return 0
	[ "$#" -eq 0 ] && return "$empty_is_whole_tree"
	local w
	for w in "$@"; do
		case $w in
		*'$'* | '.' | ':/') return 0 ;;
		esac
	done
	return 1
}

# Which target a DATA-PLANE command names — recorded as FLAG NAMES and enumerated literals,
# never as a value. This is not tidiness: the signature is written to a state file and printed
# by `--advisory-report`, so recording the VALUE of a `--db-url` — a connection string, which
# carries the role password in its authority section — would put a live credential in both, the
# one thing this harness's hard boundaries forbid outright. (Spelling that URL out here as an
# example would put a credential-shaped literal in a shipped script, which the repository's own
# secret-shape scan rejects and should: see the runtime construction in the fixture.) So no
# value-bearing flag ever contributes its value, and a bare operand contributes itself only when
# it can not be a connection string (no `://`, no `@`).
#
# What survives is enough to tell the decisions apart that differ: `--local` from `--linked`,
# `dropdb staging_db` from `dropdb prod_db`. What does NOT survive is two different `--db-url`
# values, which share one signature and therefore one advisory. Stated rather than fixed — the
# alternative is hashing a credential-bearing string, and a rail that handles secrets to
# sharpen its own bookkeeping has made itself the incident.
DATA_PLANE_FLAGS=()
data_plane_flags() { # data_plane_flags <record-bare-operands:0|1> <word>...
	local record_bare=$1 w skip_next=0 bare_seen=0
	shift
	DATA_PLANE_FLAGS=()
	for w in "$@"; do
		if [ "$skip_next" -eq 1 ]; then
			skip_next=0
			continue
		fi
		case $w in
		--local | --linked | --remote | --force-reset | --accept-data-loss)
			DATA_PLANE_FLAGS+=("$w")
			;;
		# The name says WHICH knob was turned; `:given` says a value was supplied without
		# saying what it was.
		# `--shadow-database-url` joined this list with the arm that reads it, and it is the
		# one whose value is a connection string BY DEFINITION — the reported incident is a
		# production URL passed to it — so it must reduce to a name here like the rest.
		--db-url | --database-url | --shadow-database-url | --project-ref | --dbname | --url)
			DATA_PLANE_FLAGS+=("$w:given")
			skip_next=1
			;;
		--db-url=* | --database-url=* | --shadow-database-url=* | --project-ref=* | --dbname=* | --url=*)
			DATA_PLANE_FLAGS+=("${w%%=*}:given")
			;;
		# Options whose value is a SEPARATE word. Consuming it is not cosmetic: without this,
		# `dropdb -U prod scratch` and `dropdb -U scratch prod` both recorded the operand pair
		# {prod, scratch}, the signature sort made them identical, and clearing the advisory
		# for the one that drops `scratch` silently cleared it for the one that drops `prod` —
		# the per-target rearm defeated by an ordinary flag permutation rather than by evasion.
		#
		# A LIST, not a category, with the usual consequence: an option outside it has its
		# value read as an operand again. Extend it when a real invocation shows up rather
		# than guessing at the union of six tools' option tables.
		-h | -p | -U | -u | -d | -e | -o | -v | -F | -T | -L | -P | --host | --port | --username | --maintenance-db | --file | --schema | --workdir | --set | --variable | --output | --log-file | --package)
			skip_next=1
			;;
		-*) ;;
		*)
			# Only the FIRST bare operand. Every command in this tier that takes one takes
			# exactly one — a database name — so a second is a flag value this list did not
			# model, and recording it would reopen the permutation collision above by another
			# route.
			[ "$record_bare" -eq 1 ] || continue
			[ "$bare_seen" -eq 0 ] || continue
			bare_seen=1
			case $w in
			*://* | *@*) DATA_PLANE_FLAGS+=('target:redacted') ;;
			*) DATA_PLANE_FLAGS+=("$w") ;;
			esac
			;;
		esac
	done
	return 0
}

# The `cmd.exe` half of the destructive rail. Three reported deletions reached the root of a
# Windows drive through `cmd`'s `rmdir /s /q`, and two of them through ONE shape: a cleanup
# handed to `cmd /c` with its path wrapped in `\"` nested quotes. `\"` is an escape to bash
# and to the C runtime's argument parser; it is NOT one to `cmd.exe` or to Windows PowerShell
# 5.1, so somewhere between the agent and `cmd.exe` the string closed early, and what
# `rmdir /s /q` received was a bare `\` — the root of the current drive (AMH ledger row DD038).
# Which layer misread it is unsettled for one of the two and not knowable from here for any,
# which is the point: a guard cannot predict what `cmd.exe` will see from text two quoting
# regimes away, so the nested-quote spelling is DENIED outright rather than parsed. Every other
# recursive `cmd.exe` deletion gets the ordinary one-time advisory, and one aimed at a
# catastrophic target the ordinary permanent denial.
#
# `cmd_wrapper_deletion` rebuilds the command line `cmd.exe` receives from the words behind
# `/c` or `/k`; `cmd_tokenize` reads it the way `cmd.exe` does — `"` toggles quoting and is
# dropped, `^` escapes, `&`, `|`, parentheses and line ends separate commands, and a redirection
# takes its target with it — and `cmd_judge_piece` judges each command. A quoted path holding a
# space stays ONE operand: splitting it read `"C:\Users\John Smith\build"` as a home directory
# and denied it forever.
#
# Accepted misses: a deletion in a `.bat` or `.cmd` file, `cmd` with no `/c` or `/k` reading from
# stdin, the body of a `for` loop, a `cmd /c` nested inside another, `%VAR%` targets (recorded as
# written, never expanded), and a prefix outside `@`, `call`, `start` and the `exist`, `defined`
# and `errorlevel` forms of `if`.
# The nested-quote check is the wider of the two, on purpose: it reads the WHOLE segment's raw
# text and fires on a deletion verb anywhere in the command line, so `\"` in a trailing
# comment or an `echo` beside the deletion denies it too — a false positive with every safe
# spelling the denial names still open, where the narrow reading would miss the incident's own
# `if exist \"...\" rmdir /s /q \"...\"` idiom.
# Lower-cases ASCII. `${x,,}` where bash has it (4.0 on), which needs no external tool — the
# hook's no-python fallback runs on a PATH that may hold little beyond bash — and `tr` on bash
# 3.2, which has no case conversion of its own.
cmd_lower() { # cmd_lower <text> -> sets CMD_LOWER
	if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then
		CMD_LOWER=${1,,}
	else
		CMD_LOWER=$(printf '%s' "$1" | LC_ALL=C tr '[:upper:]' '[:lower:]')
	fi
}
CMD_LOWER=''

cmd_tokenize() { # cmd_tokenize <cmd.exe command line> -> sets CMD_PIECES (words joined by \x1f)
	local s=$1
	local i=0 n=${#s} c q=0 word='' inword=0 piece='' skip=0
	local sep=$'\x1f'
	CMD_PIECES=()
	while [ "$i" -le "$n" ]; do
		if [ "$i" -lt "$n" ]; then c=${s:i:1}; else c=$'\n'; fi
		if [ "$q" -eq 1 ] && [ "$i" -lt "$n" ]; then
			if [ "$c" = '"' ]; then q=0; else word=$word$c; fi
			i=$((i + 1))
			continue
		fi
		case $c in
		'"')
			q=1
			inword=1
			;;
		'^')
			i=$((i + 1))
			word=$word${s:i:1}
			inword=1
			;;
		' ' | $'\t' | $'\r' | '&' | '|' | '(' | ')' | $'\n' | '<' | '>')
			if [ "$inword" -eq 1 ]; then
				if [ "$skip" -eq 1 ]; then
					skip=0
				else
					case $c$word in
					# A file-descriptor number glued to a redirection (`2>nul`) is syntax.
					'>'[0-9] | '<'[0-9]) ;;
					*) piece=$piece$word$sep ;;
					esac
				fi
				word=''
				inword=0
			fi
			case $c in
			'<' | '>')
				# `>>` is one operator and the next word is its target; `2>&1` names no file.
				case ${s:i+1:1} in
				'>')
					i=$((i + 1))
					skip=1
					;;
				'&') i=$((i + 2)) ;;
				*) skip=1 ;;
				esac
				;;
			' ' | $'\t' | $'\r') ;;
			*)
				[ -n "$piece" ] && CMD_PIECES+=("${piece%"$sep"}")
				piece=''
				skip=0
				;;
			esac
			;;
		*)
			word=$word$c
			inword=1
			;;
		esac
		i=$((i + 1))
	done
	return 0
}
CMD_PIECES=()

cmd_judge_piece() { # cmd_judge_piece <word>... -> 0 when it is a recursive deletion
	local w kind='' rest recursive=1 sw
	local operands=()
	# The prefixes that run a command rather than being one.
	while [ "$#" -gt 0 ]; do
		w=${1#@}
		cmd_lower "$w"
		case $CMD_LOWER in
		call) shift ;;
		start)
			shift
			while [ "$#" -gt 0 ]; do case $1 in /*) shift ;; *) break ;; esac done
			;;
		if)
			shift
			[ "${1:-}" = /i ] || [ "${1:-}" = /I ] && shift
			cmd_lower "${1:-}"
			[ "$CMD_LOWER" = not ] && shift
			cmd_lower "${1:-}"
			case $CMD_LOWER in
			exist | defined | errorlevel) shift 2 || return 1 ;;
			*) return 1 ;;
			esac
			;;
		*)
			set -- "$w" "${@:2}"
			break
			;;
		esac
	done
	[ "$#" -gt 0 ] || return 1
	# `rd/s/q` is `rd` with two switches: `cmd.exe` ends a command name at the first `/`.
	cmd_lower "${1%%/*}"
	case $CMD_LOWER in
	rd | rmdir) kind='cmd-rmdir' ;;
	del | erase) kind='cmd-del' ;;
	*) return 1 ;;
	esac
	rest=''
	case $1 in */*) rest=/${1#*/} ;; esac
	shift
	for w in ${rest:+"$rest"} "$@"; do
		case $w in
		/*)
			# A switch run: `/s`, `/s/q`, Git Bash's `//s`, and `/a:h`.
			sw=$w
			while [ -n "$sw" ]; do
				sw=${sw#/}
				case ${sw%%/*} in [Ss]) recursive=0 ;; esac
				case $sw in */*) sw=/${sw#*/} ;; *) sw='' ;; esac
			done
			;;
		'') ;;
		*) operands+=("$w") ;;
		esac
	done
	# Without `/s`, `rd` removes only an empty directory and `del` only the files it names
	# — the same line the `rm` arm draws at `-r`.
	[ "$recursive" -eq 0 ] || return 1
	record_destructive_targets "$kind" ${operands[@]+"${operands[@]}"}
	return 0
}

cmd_inner_deletion() { # cmd_inner_deletion <raw text the command came from> <cmd.exe command line>
	local raw=$1 inner=$2 piece found=1 verb_re switch_re escaped_re
	local sep=$'\x1f' rest w
	local words=()
	cmd_tokenize "$inner"
	for piece in ${CMD_PIECES[@]+"${CMD_PIECES[@]}"}; do
		words=()
		rest=$piece
		while :; do
			w=${rest%%"$sep"*}
			words+=("$w")
			[ "$w" = "$rest" ] && break
			rest=${rest#*"$sep"}
		done
		cmd_judge_piece "${words[@]}" && found=0
	done
	# The nested-quote shape, judged on the RAW text because by the time any parser here has read
	# it the quotes are gone, and with them the only evidence of what went wrong. Any deletion
	# verb with `/s` anywhere in the command line counts, not only one this arm could place.
	# An ODD run of backslashes before a quote is the escaped quote; `\\"` is an escaped
	# backslash followed by an ordinary closing quote, and is not this shape.
	escaped_re='(^|[^\\])(\\\\)*\\"'
	if [[ $raw =~ $escaped_re ]]; then
		cmd_lower " $inner "
		verb_re='[^a-z0-9_.\\-](rd|rmdir|del|erase)([[:space:]/"]|$)'
		switch_re='/s([[:space:]/"]|$)'
		if [[ $CMD_LOWER =~ $verb_re ]] && [[ $CMD_LOWER =~ $switch_re ]]; then
			DESTRUCTIVE_CMD_QUOTING=1
			[ "$found" -eq 0 ] || record_destructive_targets 'cmd-rmdir'
			found=0
		fi
	fi
	return "$found"
}

cmd_wrapper_deletion() { # cmd_wrapper_deletion <raw text> <word after `cmd`>...
	local raw=$1 w inner='' seen=1
	shift
	# `cmd`'s own switches come before `/c` (`cmd /d /s /c "..."`), and everything after `/c`
	# or `/k` — glued to it too, `/c"rd ..."` — is the command line.
	while [ "$#" -gt 0 ]; do
		w=$1
		shift
		case $w in
		/[CcKk] | //[CcKk])
			seen=0
			break
			;;
		/[CcKk]?*)
			set -- "${w#/?}" "$@"
			seen=0
			break
			;;
		/*) ;;
		*) return 1 ;;
		esac
	done
	[ "$seen" -eq 0 ] || return 1
	[ "$#" -gt 0 ] || return 1
	# The shell that ran `cmd` has already removed its own quoting, so a word holding a space was
	# a quoted argument and is quoted again here, as Windows does when it builds the command
	# line. Then `cmd.exe`'s own rule for `/c`: a line that begins with a quote loses that quote
	# and the LAST one in the line — which is how `cmd /c "rd /s /q x"` reaches `rd` at all.
	for w in "$@"; do
		case $w in
		*[[:space:]]*) inner="$inner \"$w\"" ;;
		*) inner="$inner $w" ;;
		esac
	done
	inner=${inner# }
	case $inner in
	'"'*'"'*)
		inner=${inner#\"}
		inner=${inner%\"*}${inner##*\"}
		;;
	esac
	cmd_inner_deletion "$raw" "$inner"
}

# --- the PowerShell arm ------------------------------------------------------
# On Windows, wherever Claude Code's PowerShell tool is enabled, shell commands are routed
# through it, so a guard that reads only the Bash tool reads nothing there. The drive-root
# deletion behind this arm ran in Windows PowerShell 5.1 (AMH ledger row DD038). What the arm
# covers is a Windows host that HAS Git Bash: every hook is pinned to bash, so on a host without
# it no hook runs at all, whatever its matcher says. The arm does NOT read PowerShell with the
# bash walkers above, which is the objection that kept the hook off PowerShell until now (AMH
# ledger row DD012): `ps_split_statements` reads PowerShell's own quoting — `'...'` with `''`,
# `"..."` with backtick escapes, here-strings, `${name}`, `#` and `<# #>` comments — and splits
# statements at `;`, line ends, pipes, `&`, `&&`, `||` and braces, so a script block's body is a
# statement of its own; `ps_commands` then pulls out the command of every `(...)`, `$(...)` and
# `@(...)` and drops the assignment, cast, `&` and `.` in front of a command. Each command goes
# one of three ways: `Remove-Item` and its aliases to their own arm; `cmd` to the shared
# `cmd.exe` arm; anything else re-quoted word by word to the bash rails, which then see exactly
# the words PowerShell would pass — so `git push --force origin main` and `git clean -fdx` are
# judged by the code that judges them in bash. The aliases are Windows PowerShell's: on pwsh for
# Linux or macOS `rm` is the real `rm`, and the bash rails never see it (`rm` is routed to the
# `Remove-Item` arm here, which wants `-Recurse`); the PowerShell tool this reads is a Windows one.
#
# Accepted misses, on top of every miss the bash rails already list: PowerShell's own readers
# and dumps (`Get-Content .env`, `gc`, `type`, `Get-ChildItem env:`) — the `.env` and key-material
# advisories still read the TEXT; `.NET` deletions (`[IO.Directory]::Delete($p, $true)`,
# `(Get-Item $p).Delete()`); `Invoke-Expression`, `Start-Process cmd -ArgumentList ...` and any
# command built at run time; splatting (`Remove-Item @args`); a script file (`./cleanup.ps1`);
# `-EncodedCommand`; `--%`; a parameter-value spelling this file does not model; a statement word
# holding both quote characters, which cannot be re-quoted for the bash walkers and is skipped by
# them; a `$(...)` inside a double-quoted string, which PowerShell runs and every reader here
# treats as text; and, from bash, `pwsh -c` text reaches only the deletion scan, not the push
# rails. A pipeline into `Remove-Item` takes its targets from a `Get-ChildItem` or `Get-Item`
# feeding it and is recorded by producer otherwise. A variable target (`$p`, `$env:TEMP\x`) is
# recorded as written and gets the unexpanded-variable paragraph in its PowerShell form. Not
# verified: another agent that hands PowerShell text over under the name `Bash` (the Codex
# adapter matches `^Bash$`) gets the bash reader on it, which is the reading DD012 refused.
PS_WORD_SEP=$'\x1f'
# Sub-expression markers, emitted as words of their own: `(`, `$(` and `@(` open one and `)`
# closes it. `ps_commands` turns them into the commands they hold.
PS_OPEN=$'\x1d'
PS_CLOSE=$'\x1e'
# Splits PowerShell text into statements and each statement into the words PowerShell's
# argument mode would hand a command, with quoting removed. Sets PS_STATEMENT_WORDS (each entry
# the words joined by PS_WORD_SEP), PS_STATEMENT_RAW (each statement's raw text) and
# PS_STATEMENT_PIPED (1 when a `|` ended the statement, so the next one reads its output).
#
# Windowed like the bash walkers (see CHAR_WINDOW), and a quoted span, a here-string or a
# comment is taken as one slice of the window rather than a character at a time: a here-string
# is how an agent writes a file, and walking 60 KB of one a character at a time took twenty
# seconds against a hook timeout of ten. End of input closes whatever is still open — an
# unterminated string is PowerShell's error to report, and the words before it are still judged.
ps_split_statements() { # sets PS_STATEMENT_WORDS PS_STATEMENT_RAW PS_STATEMENT_PIPED

	local s=$1
	local i=0 n=${#s} c nx rest chunk mode='' word='' inword=0 stmt='' raw_start=0 piped=0
	local wbase=0 wbuf='' wsafe=0
	PS_STATEMENT_WORDS=()
	PS_STATEMENT_RAW=()
	PS_STATEMENT_PIPED=()
	PS_CONSUMED_CODE=0
	while [ "$i" -le "$n" ]; do
		if [ "$i" -lt "$n" ]; then
			if [ "$i" -ge "$wsafe" ]; then
				wbase=$i
				wbuf=${s:wbase:CHAR_WINDOW}
				wsafe=$((wbase + CHAR_WINDOW - CHAR_LOOKAHEAD))
			fi
			c=${wbuf:i-wbase:1}
			nx=${wbuf:i-wbase+1:1}
		else
			c=$'\n' nx='' mode=''
		fi
		case $mode in
		"'")
			if [ "$c" = "'" ]; then
				if [ "$nx" = "'" ]; then
					word=$word"'"
					i=$((i + 2))
				else
					mode=''
					i=$((i + 1))
				fi
				continue
			fi
			rest=${wbuf:i-wbase}
			chunk=${rest%%"'"*}
			[ "$chunk" = "$rest" ] && wsafe=0
			word=$word$chunk
			i=$((i + ${#chunk}))
			continue
			;;
		'"')
			case $c in
			'`')
				word=$word$nx
				i=$((i + 2))
				;;
			'"')
				if [ "$nx" = '"' ]; then
					word=$word'"'
					i=$((i + 2))
				else
					mode=''
					i=$((i + 1))
				fi
				;;
			*)
				rest=${wbuf:i-wbase}
				chunk=${rest%%[\"\`]*}
				[ "$chunk" = "$rest" ] && wsafe=0
				word=$word$chunk
				i=$((i + ${#chunk}))
				;;
			esac
			continue
			;;
		"here'" | 'here"')
			# A here-string runs to its closing delimiter at the start of a line. The search keeps
			# a three-character margin at the window's end so a delimiter straddling it is found
			# after the refresh.
			rest=${wbuf:i-wbase}
			chunk=${rest%%$'\n'"${mode#here}"@*}
			if [ "$chunk" != "$rest" ]; then
				word=$word$chunk
				i=$((i + ${#chunk} + 3))
				mode=''
			elif [ $((i + ${#rest})) -ge "$n" ] || [ "${#rest}" -le 3 ]; then
				word=$word$rest
				i=$((i + ${#rest}))
				wsafe=0
			else
				word=$word${rest:0:${#rest}-3}
				i=$((i + ${#rest} - 3))
				wsafe=0
			fi
			continue
			;;
		block)
			rest=${wbuf:i-wbase}
			chunk=${rest%%'#>'*}
			if [ "$chunk" != "$rest" ]; then
				i=$((i + ${#chunk} + 2))
				mode=''
			elif [ $((i + ${#rest})) -ge "$n" ] || [ "${#rest}" -le 1 ]; then
				i=$((i + ${#rest}))
				wsafe=0
			else
				i=$((i + ${#rest} - 1))
				wsafe=0
			fi
			continue
			;;
		line)
			rest=${wbuf:i-wbase}
			chunk=${rest%%$'\n'*}
			if [ "$chunk" != "$rest" ]; then mode=''; else wsafe=0; fi
			i=$((i + ${#chunk}))
			continue
			;;
		esac
		case $c in
		"'" | '"')
			inword=1 PS_CONSUMED_CODE=1
			mode=$c
			;;
		'@')
			# `@'` or `@"` before a line end opens a here-string; `@(` is an array sub-expression.
			if [ "$inword" -eq 0 ] && { [ "$nx" = "'" ] || [ "$nx" = '"' ]; }; then
				case ${wbuf:i-wbase+2:2} in
				$'\n'*)
					mode=here$nx
					inword=1 PS_CONSUMED_CODE=1
					i=$((i + 3))
					continue
					;;
				$'\r\n')
					mode=here$nx
					inword=1 PS_CONSUMED_CODE=1
					i=$((i + 4))
					continue
					;;
				esac
			fi
			if [ "$nx" = '(' ]; then
				if [ "$inword" -eq 1 ]; then stmt=$stmt$word$PS_WORD_SEP word='' inword=0; fi
				stmt=$stmt$PS_OPEN$PS_WORD_SEP
				PS_CONSUMED_CODE=1
				i=$((i + 2))
				continue
			fi
			inword=1 PS_CONSUMED_CODE=1
			word=$word$c
			;;
		'$')
			# `${name}` is one variable, braces and all — the braces must not split the statement.
			# `$(` opens a sub-expression.
			if [ "$nx" = '{' ]; then
				rest=${wbuf:i-wbase}
				chunk=${rest%%\}*}
				if [ "$chunk" != "$rest" ]; then
					word=$word$chunk'}'
					inword=1 PS_CONSUMED_CODE=1
					i=$((i + ${#chunk} + 1))
					continue
				fi
			elif [ "$nx" = '(' ]; then
				if [ "$inword" -eq 1 ]; then stmt=$stmt$word$PS_WORD_SEP word='' inword=0; fi
				stmt=$stmt$PS_OPEN$PS_WORD_SEP
				PS_CONSUMED_CODE=1
				i=$((i + 2))
				continue
			fi
			inword=1 PS_CONSUMED_CODE=1
			word=$word$c
			;;
		'`')
			# An escape outside quotes; before a line end, LF or CRLF, it continues the line.
			case $nx in
			$'\n') i=$((i + 2)) ;;
			$'\r')
				if [ "${wbuf:i-wbase+2:1}" = $'\n' ]; then i=$((i + 3)); else i=$((i + 2)); fi
				;;
			*)
				inword=1 PS_CONSUMED_CODE=1
				word=$word$nx
				i=$((i + 2))
				;;
			esac
			continue
			;;
		'<')
			if [ "$inword" -eq 0 ] && [ "$nx" = '#' ]; then
				mode=block
				i=$((i + 2))
				continue
			fi
			inword=1 PS_CONSUMED_CODE=1
			word=$word$c
			;;
		'#')
			if [ "$inword" -eq 0 ]; then
				mode=line
				continue
			fi
			word=$word$c
			;;
		' ' | $'\t' | $'\r')
			if [ "$inword" -eq 1 ]; then stmt=$stmt$word$PS_WORD_SEP word='' inword=0; fi
			;;
		'(' | ')')
			if [ "$inword" -eq 1 ]; then stmt=$stmt$word$PS_WORD_SEP word='' inword=0; fi
			if [ "$c" = '(' ]; then stmt=$stmt$PS_OPEN$PS_WORD_SEP; else stmt=$stmt$PS_CLOSE$PS_WORD_SEP; fi
			PS_CONSUMED_CODE=1
			;;
		';' | $'\n' | '|' | '&' | '{' | '}')
			if [ "$inword" -eq 1 ]; then stmt=$stmt$word$PS_WORD_SEP word='' inword=0; fi
			piped=0
			if [ "$c" = '|' ]; then
				if [ "$nx" = '|' ]; then i=$((i + 1)); else piped=1; fi
			fi
			if [ -n "$stmt" ]; then
				PS_STATEMENT_WORDS+=("${stmt%"$PS_WORD_SEP"}")
				PS_STATEMENT_RAW+=("${s:raw_start:i-raw_start}")
				PS_STATEMENT_PIPED+=("$piped")
			fi
			stmt=''
			raw_start=$((i + 1))
			;;
		*)
			inword=1 PS_CONSUMED_CODE=1
			word=$word$c
			;;
		esac
		i=$((i + 1))
	done
	return 0
}
PS_STATEMENT_WORDS=()
PS_STATEMENT_RAW=()
PS_STATEMENT_PIPED=()
PS_CONSUMED_CODE=0

# Turns one statement into the COMMANDS it runs: the statement's own, and one per
# sub-expression — `Write-Output (git push -f origin main)` runs `git push`, and
# `[void](Remove-Item C:\ -Recurse)` runs `Remove-Item`. Inside its parent a sub-expression is
# one opaque word, `(` + its words + `)`, so `Remove-Item (Join-Path $HOME x)` hands the arm one
# target it cannot place rather than a `$HOME` it would read as the home directory. Each
# command loses the prefixes that run a command rather than being one: an assignment
# (`$o = `, `$o=`), a type cast (`[void]`), and the `&` and `.` operators. Sets PS_COMMANDS.
ps_commands() { # ps_commands <joined statement>
	local w depth=0 inner rest
	local cur=('')
	PS_COMMANDS=()
	ps_words "$1"
	for w in "${PS_WORDS[@]}"; do
		case $w in
		"$PS_OPEN")
			depth=$((depth + 1))
			cur[depth]=''
			;;
		"$PS_CLOSE")
			[ "$depth" -gt 0 ] || continue
			inner=${cur[depth]}
			ps_command_push "$inner"
			depth=$((depth - 1))
			inner=${inner%"$PS_WORD_SEP"}
			cur[depth]=${cur[depth]}"(${inner//"$PS_WORD_SEP"/ })"$PS_WORD_SEP
			;;
		*) cur[depth]=${cur[depth]}$w$PS_WORD_SEP ;;
		esac
	done
	while [ "$depth" -gt 0 ]; do
		ps_command_push "${cur[depth]}"
		depth=$((depth - 1))
	done
	ps_command_push "${cur[0]}"
	return 0
}
PS_COMMANDS=()

ps_command_push() { # ps_command_push <joined words, maybe with a trailing separator>
	local rest=${1%"$PS_WORD_SEP"} w tail
	while [ -n "$rest" ]; do
		w=${rest%%"$PS_WORD_SEP"*}
		if [ "$w" = "$rest" ]; then tail=''; else tail=${rest#*"$PS_WORD_SEP"}; fi
		case $w in
		# `$o=cmd`, glued: the command word is what follows the `=`.
		'$'?*=?*) rest=${w#*=}${tail:+$PS_WORD_SEP$tail} ;;
		'$'?*=) rest=$tail ;;
		'$'?*)
			# `$o = cmd`, and the compound assignments.
			case $tail in
			'='"$PS_WORD_SEP"* | '+='"$PS_WORD_SEP"* | '-='"$PS_WORD_SEP"*) rest=${tail#*"$PS_WORD_SEP"} ;;
			*) break ;;
			esac
			;;
		# A type cast, alone (`[void]`) or on the variable it types (`[string]$o = ...`).
		'['*']'*)
			w=${w#*]}
			if [ -n "$w" ]; then rest=$w${tail:+$PS_WORD_SEP$tail}; else rest=$tail; fi
			;;
		'&' | '.') rest=$tail ;;
		*) break ;;
		esac
	done
	[ -n "$rest" ] && PS_COMMANDS+=("$rest")
	return 0
}

ps_lower() { # ps_lower <text> -> sets PS_LOWER (see `cmd_lower`)
	cmd_lower "$1"
	PS_LOWER=$CMD_LOWER
}
PS_LOWER=''

# PowerShell's spellings of a home directory and a system drive, rewritten into the ones
# `names_catastrophic_target` reads. PowerShell variable names ignore case, so `$Home` and
# `$env:userprofile` are the same targets as `$HOME` and `$env:USERPROFILE`.
ps_target_spelling() { # ps_target_spelling <operand> -> sets PS_TARGET
	local w=$1 p
	PS_TARGET=$w
	# shellcheck disable=SC2016 # matched as command TEXT and never expanded here.
	case $w in '$'*) ;; *) return 0 ;; esac
	ps_lower "$w"
	# shellcheck disable=SC2016 # PowerShell variable names, matched as text.
	for p in '$env:userprofile' '${env:userprofile}' '$home' '${home}'; do
		case $PS_LOWER in
		"$p" | "$p"/* | "$p"\\*)
			PS_TARGET="~${w:${#p}}"
			return 0
			;;
		esac
	done
	# shellcheck disable=SC2016 # PowerShell variable names, matched as text.
	for p in '$env:systemdrive' '${env:systemdrive}' '$env:homedrive' '${env:homedrive}'; do
		case $PS_LOWER in
		"$p" | "$p"/* | "$p"\\*)
			PS_TARGET="C:${w:${#p}}"
			return 0
			;;
		esac
	done
	return 0
}
PS_TARGET=''

# `Remove-Item` and the aliases Windows PowerShell gives it: `rm`, `rmdir`, `rd`, `del`, `erase`
# and `ri`. Recursion is `-Recurse` or any prefix of it down to `-r`, PowerShell's own
# parameter-abbreviation rule; without it a non-empty directory is not removed. Targets are the
# positional words and the values of `-Path`, `-LiteralPath` and their aliases, comma lists
# split. The values of every other parameter that takes one are skipped, so
# `-ErrorAction SilentlyContinue` is not read as a path.
ps_remove_item() { # ps_remove_item <word>... (after the command name)
	local w name val recursive=1 whatif=1 take='' opt recurse_name=recurse whatif_name=whatif
	local targets=() t
	local -a parts
	for w in "$@"; do
		if [ -n "$take" ]; then
			[ "$take" = path ] && targets+=("$w")
			take=''
			continue
		fi
		case $w in
		'>'* | [0-9*]'>'*)
			# A redirection: `2>&1`, `*> $null`, `> out.txt`. A bare operator claims the next word.
			case $w in '>' | '>>' | [0-9*]'>' | [0-9*]'>>') take=skip ;; esac
			continue
			;;
		-?*)
			opt=${w#-}
			val=''
			case $opt in *:*) val=${opt#*:} opt=${opt%%:*} ;; esac
			ps_lower "$opt"
			opt=$PS_LOWER
			# PowerShell accepts any unambiguous prefix of a parameter name: `-r` is `-Recurse`.
			if [ "${recurse_name#"$opt"}" != "$recurse_name" ]; then
				recursive=0
				ps_lower "$val"
				# shellcheck disable=SC2016 # a PowerShell literal, matched as text.
				case $PS_LOWER in '$false' | 0) recursive=1 ;; esac
				continue
			fi
			if [ "${#opt}" -ge 2 ] && [ "${whatif_name#"$opt"}" != "$whatif_name" ]; then
				whatif=0
				ps_lower "$val"
				# shellcheck disable=SC2016 # a PowerShell literal, matched as text.
				case $PS_LOWER in '$false' | 0) whatif=1 ;; esac
				continue
			fi
			name=''
			for t in path literalpath pspath lp; do
				case $t in "$opt"*) name=path ;; esac
			done
			if [ -z "$name" ]; then
				for t in filter include exclude credential stream erroraction ea warningaction wa \
					informationaction infa errorvariable ev warningvariable wv informationvariable iv \
					outvariable ov outbuffer ob pipelinevariable pv progressaction proga; do
					case $t in "$opt"*) name=skip ;; esac
				done
			fi
			# `-f` is ambiguous between `-Force` and `-Filter` and PowerShell refuses it; any
			# switch is simply passed over.
			if [ -n "$name" ]; then
				if [ -n "$val" ]; then
					[ "$name" = path ] && targets+=("$val")
				else
					take=$name
				fi
			fi
			continue
			;;
		*) targets+=("$w") ;;
		esac
	done
	[ "$recursive" -eq 0 ] || return 1
	[ "$whatif" -eq 1 ] || return 1
	local split=()
	# No target of its own: the statement piped into this one supplies it (see
	# `ps_destructive_scan`). `Get-ChildItem C:\ | Remove-Item -Recurse` empties `C:\` exactly as
	# `Remove-Item C:\* -Recurse` does, so the paths a listing names ARE the targets; any other
	# producer is recorded by name.
	if [ "${#targets[@]}" -eq 0 ] && [ -n "${PS_UPSTREAM:-}" ]; then
		ps_words "$PS_UPSTREAM"
		PS_LOWER=''
		case ${#PS_WORDS[0]} in ?? | ? | 1?? | 2[0-4]? | 25[0-5]) ps_lower "${PS_WORDS[0]##*\\}" ;; esac
		case $PS_LOWER in
		get-childitem | gci | ls | dir | get-item | gi)
			take=''
			for w in "${PS_WORDS[@]:1}"; do
				if [ -n "$take" ]; then
					[ "$take" = path ] && targets+=("$w")
					take=''
					continue
				fi
				case $w in
				-*)
					ps_lower "${w#-}"
					case $PS_LOWER in
					*:*) ;;
					p | pa | pat | path | l | li | lit* | lp | pspath) take=path ;;
					f | fi | fil* | i | in | inc* | e | ex | exc* | d | de | dep* | ea | erroraction) take=skip ;;
					esac
					;;
				*) targets+=("$w") ;;
				esac
			done
			[ "${#targets[@]}" -gt 0 ] || targets=(.)
			;;
		*) targets=("<pipeline input from ${PS_WORDS[0]}>") ;;
		esac
	fi
	for t in ${targets[@]+"${targets[@]}"}; do
		IFS=',' read -r -a parts <<<"$t" || :
		for w in ${parts[@]+"${parts[@]}"}; do
			[ -n "$w" ] || continue
			ps_target_spelling "$w"
			# A home spelled with backslashes is `~\proj` here; the target list reads `/`.
			case $PS_TARGET in '~'*) PS_TARGET=${PS_TARGET//\\//} ;; esac
			split+=("$PS_TARGET")
		done
	done
	DESTRUCTIVE_POWERSHELL=1
	record_destructive_targets ps-remove-item ${split[@]+"${split[@]}"}
	return 0
}

# Splits a PS_WORD_SEP-joined word list into PS_WORDS: one `read`, so a long statement costs
# one pass rather than one copy of the remainder per word. `-d ''` reads to the end, so a word a
# here-string filled with line ends survives whole; the newline the here-string feeding `read`
# appends comes off the last word.
ps_words() { # ps_words <joined> -> sets PS_WORDS
	local last
	PS_WORDS=()
	IFS=$PS_WORD_SEP read -r -d '' -a PS_WORDS <<<"$1" || :
	last=$((${#PS_WORDS[@]} - 1))
	[ "$last" -ge 0 ] && PS_WORDS[last]=${PS_WORDS[last]%$'\n'}
	[ "${#PS_WORDS[@]}" -gt 0 ] || PS_WORDS=('')
	return 0
}
PS_WORDS=()

# Re-quote PowerShell words for the bash rails, so the bash walkers see exactly the words
# PowerShell would pass and treat none of their contents as syntax: a word in single quotes, or
# — when it holds a single quote itself, as `python3 -c "shutil.rmtree('x')"` does — in double
# quotes. A word holding BOTH quote characters, or a single quote and a trailing backslash (which
# would escape the closing double quote), cannot be spelled for every walker here, and its
# statement is skipped by the bash rails: fail-open, and named in the accepted misses above.
ps_requote() { # ps_requote <joined words> -> sets PS_REQUOTED; returns 1 if it cannot
	local joined=$1 w quoted=''
	ps_words "$joined"
	for w in "${PS_WORDS[@]}"; do
		case $w in
		*"'"*)
			case $w in *'"'* | *\\) return 1 ;; esac
			quoted="$quoted \"$w\""
			;;
		*) quoted="$quoted '$w'" ;;
		esac
	done
	PS_REQUOTED=${quoted# }
}
PS_REQUOTED=''

# True when a command can be no subject of the bash rails, so re-quoting and walking it would
# buy nothing but time: a "command" whose first word holds whitespace is a value — the
# here-string an agent assigns before writing a file, which the bash walkers took seconds per
# ten kilobytes to read — as is one longer than any command name; and a PowerShell cmdlet named Verb-Noun with one of PowerShell's own
# verbs is never a command any bash rail keys on. `Remove-Item` and `cmd` are routed before this
# is asked, and `drizzle-kit`-style tool names keep their walk because their first half is no
# PowerShell verb.
ps_skip_bash_rails() { # ps_skip_bash_rails <first word>
	case $1 in *[[:space:]]*) return 0 ;; esac
	# No command name is this long; a value with no whitespace in it can be.
	[ "${#1}" -le 255 ] || return 0
	ps_lower "$1"
	case $PS_LOWER in
	get-?* | set-?* | write-?* | new-?* | add-?* | out-?* | select-?* | foreach-?* | where-?* | \
		test-?* | join-?* | split-?* | convertto-?* | convertfrom-?* | measure-?* | sort-?* | \
		format-?* | copy-?* | move-?* | rename-?* | clear-?* | resolve-?* | wait-?* | read-?* | \
		import-?* | export-?* | compare-?* | group-?* | tee-?* | push-?* | pop-?* | start-sleep)
		return 0
		;;
	esac
	return 1
}

# The destructive scan over PowerShell text, one COMMAND at a time (see `ps_commands`).
# `Remove-Item` and its aliases go to their own arm, `cmd` to the shared `cmd.exe` arm, and every
# other command is re-quoted and handed to the bash verb arms — which is how `git clean -fdx`
# and `git reset --hard $base` typed into PowerShell are judged by the code that judges them in
# bash. A `Remove-Item` with no target of its own reads the statement piped into it: the paths
# a `Get-ChildItem` or `Get-Item` there names are its targets, and anything else is recorded by
# name, so a target-less pipeline never shares the empty key that cleared every later one.
ps_destructive_scan() { # ps_destructive_scan <text>; does NOT reset state
	local text=$1 k c raw lead found=1 upstream=''
	local ws=() stmts=() raws=() pipes=()
	ps_split_statements "$text"
	stmts=(${PS_STATEMENT_WORDS[@]+"${PS_STATEMENT_WORDS[@]}"})
	raws=(${PS_STATEMENT_RAW[@]+"${PS_STATEMENT_RAW[@]}"})
	pipes=(${PS_STATEMENT_PIPED[@]+"${PS_STATEMENT_PIPED[@]}"})
	for k in ${stmts[@]+"${!stmts[@]}"}; do
		raw=${raws[$k]}
		ps_commands "${stmts[$k]}"
		for c in ${PS_COMMANDS[@]+"${PS_COMMANDS[@]}"}; do
			ps_words "$c"
			ws=("${PS_WORDS[@]}")
			# A value, not a command (see `ps_skip_bash_rails`) — and asked first, because
			# `##*\\` on a sixty-kilobyte word is a quadratic match.
			case ${#ws[0]} in ?? | ? | 1?? | 2[0-4]? | 25[0-5]) ;; *) continue ;; esac
			lead=${ws[0]##*\\}
			ps_lower "$lead"
			case $PS_LOWER in
			# These two arms judge a statement without passing through `is_destructive_segment`,
			# which is where the per-segment flags are reset, so the flag saying a package runner
			# resolved a SCRIPT NAME is reset here: an earlier `npm run build;` statement left it
			# set, and the deletion after it was told it had matched a package script (AMH ledger
			# row DD064). The git arm's directory marks are scoped by kind in
			# `record_destructive_targets` instead.
			remove-item | rm | rmdir | rd | del | erase | ri)
				PS_UPSTREAM=$upstream
				DESTRUCTIVE_FROM_SCRIPT_NAME=0
				ps_remove_item "${ws[@]:1}" && found=0
				;;
			cmd | cmd.exe)
				DESTRUCTIVE_FROM_SCRIPT_NAME=0
				cmd_wrapper_deletion "$raw" "${ws[@]:1}" && found=0
				;;
			*)
				ps_skip_bash_rails "${ws[0]}" && continue
				ps_requote "$c" || continue
				is_destructive_segment "$PS_REQUOTED" && found=0
				;;
			esac
		done
		# The statement's own command is the last one `ps_commands` pushed.
		upstream=''
		if [ "${pipes[$k]:-0}" -eq 1 ] && [ "${#PS_COMMANDS[@]}" -gt 0 ]; then
			upstream=${PS_COMMANDS[${#PS_COMMANDS[@]}-1]}
		fi
	done
	return "$found"
}
PS_UPSTREAM=''

# Bash's own word splitting for ONE simple command, keeping the characters quoting protects —
# which `split_words` cannot, because it drops every quote character, and a PowerShell program
# handed over in double quotes depends on the single quotes inside it: `'C:\Users\John Smith'`
# read without them is two operands, the first of them a home directory. Sets BASH_WORDS.
bash_words() { # bash_words <text>
	local s=$1
	local i=0 n=${#s} c q='' word='' inword=0 rest chunk
	local wbase=0 wbuf='' wsafe=0
	BASH_WORDS=()
	while [ "$i" -lt "$n" ]; do
		if [ "$i" -ge "$wsafe" ]; then # windowed scan — see CHAR_WINDOW
			wbase=$i
			wbuf=${s:wbase:CHAR_WINDOW}
			wsafe=$((wbase + CHAR_WINDOW - CHAR_LOOKAHEAD))
		fi
		c=${wbuf:i-wbase:1}
		if [ "$q" = "'" ]; then
			if [ "$c" = "'" ]; then
				q=''
				i=$((i + 1))
				continue
			fi
			# A single-quoted span has no escapes: taken as one slice of the window.
			rest=${wbuf:i-wbase}
			chunk=${rest%%"'"*}
			[ "$chunk" = "$rest" ] && wsafe=0
			word=$word$chunk
			i=$((i + ${#chunk}))
			continue
		elif [ "$q" = '"' ]; then
			case $c in
			'"') q='' ;;
			\\)
				case ${wbuf:i-wbase+1:1} in
				'"' | \\ | '$' | '`')
					i=$((i + 1))
					word=$word${wbuf:i-wbase:1}
					;;
				*) word=$word$c ;;
				esac
				;;
			*) word=$word$c ;;
			esac
		else
			case $c in
			' ' | $'\t' | $'\n')
				if [ "$inword" -eq 1 ]; then
					BASH_WORDS+=("$word")
					word=''
					inword=0
				fi
				;;
			"'" | '"')
				q=$c
				inword=1
				;;
			\\)
				i=$((i + 1))
				word=$word${wbuf:i-wbase:1}
				inword=1
				;;
			*)
				word=$word$c
				inword=1
				;;
			esac
		fi
		i=$((i + 1))
	done
	[ "$inword" -eq 1 ] && BASH_WORDS+=("$word")
	return 0
}
BASH_WORDS=()

powershell_wrapper_deletion() { # powershell_wrapper_deletion <raw segment>
	local w opt text='' command_name=command found=1
	# Re-read the segment with bash's quoting and start after the `powershell` word.
	bash_words "$1"
	set -- ${BASH_WORDS[@]+"${BASH_WORDS[@]}"}
	while [ "$#" -gt 0 ]; do
		w=${1##*/}
		w=${w##*\\}
		shift
		ps_lower "$w"
		case $PS_LOWER in powershell | powershell.exe | pwsh | pwsh.exe) found=0; break ;; esac
	done
	[ "$found" -eq 0 ] || return 1
	# Windows PowerShell 5.1 reads a first non-option word as the start of a COMMAND; pwsh 7
	# reads it as a script FILE, which no reader here opens.
	local implied_command=1
	case $PS_LOWER in powershell | powershell.exe) implied_command=0 ;; esac
	while [ "$#" -gt 0 ]; do
		w=$1
		shift
		case $w in
		-* | /*)
			opt=${w#-}
			opt=${opt#/}
			ps_lower "$opt"
			opt=$PS_LOWER
			# `-c` and every longer prefix of `-Command`; `-e` would be `-EncodedCommand`.
			if [ -n "$opt" ] && [ "${command_name#"$opt"}" != "$command_name" ]; then
				for w in "$@"; do text="$text $w"; done
				break
			fi
			case $opt in
			executionpolicy | ep | ex | configurationname | config | workingdirectory | wd | windowstyle | w | inputformat | if | outputformat | of | o | version | v | psconsolefile | settingsfile)
				shift
				;;
			esac
			;;
		*)
			[ "$implied_command" -eq 0 ] || return 1
			text=" $w"
			for w in "$@"; do text="$text $w"; done
			break
			;;
		esac
	done
	[ -n "$text" ] || return 1
	ps_destructive_scan "${text# }"
}

is_ps_destructive_command() {
	reset_destructive_state
	DESTRUCTIVE_COMMAND_TEXT=$1
	ps_destructive_scan "$1"
}

# The pre-push rail is a FILE, `.git/hooks/pre-push`, and three ordinary commands switch it off
# without touching git's own options: remove it, move it aside, take its execute bit. That is
# the hook-tamper class an agent has been reported doing to the hook that guarded it, and
# deleting a check to get past it is the respelling AMH forbids (AMH ledger row DD051).
# True when <path> names the hook or a directory holding it: `.git/hooks` itself, or an entry
# under it that `pre-push` would match as a glob — `pre-push`, `*`, `pre-*`. Case is folded,
# because the filesystems of two of the three platforms this file supports fold it, and `//` and
# `/./` are folded as the kernel folds them. A path reaching the hook any other way — a `..`
# component, `hooks/pre-push` from inside `.git`, a `core.hooksPath` directory,
# `$(git rev-parse --git-path hooks)` — is not read here; the header says so.
names_prepush_hook_path() { # names_prepush_hook_path <path>
	local w rest next
	cmd_lower "$1"
	w=$CMD_LOWER
	# A slash in the pattern is written `\/`, never inside quotes. With `${w//"//"/"/"}` here, the
	# self-test never returned on stock macOS Bash 3.2 in CI, most likely because 3.2 looks for
	# the `/` that ends the pattern without honouring quotes; `\/` is the spelling this file's
	# other folds already ran with there (AMH ledger row DD061). A fold that changes nothing is a
	# path this function could not read, so it answers yes: the host gets the advisory rather than
	# a spinning guard, and a silent fixture with `//` and `/./` in it fails.
	while :; do
		case $w in
		*//*) next=${w//\/\//\/} ;;
		*/./*) next=${w//\/.\//\/} ;;
		*) break ;;
		esac
		[ "$next" != "$w" ] || return 0
		w=$next
	done
	case $w in
	.git/hooks* | */.git/hooks*) rest=${w#*.git/hooks} ;;
	*) return 1 ;;
	esac
	while :; do case $rest in */) rest=${rest%/} ;; */.) rest=${rest%/.} ;; *) break ;; esac; done
	[ -z "$rest" ] && return 0
	case $rest in /*) ;; *) return 1 ;; esac
	rest=${rest#/}
	# shellcheck disable=SC2053 # the operand is matched AS a glob on purpose: `rm .git/hooks/*`
	# removes the hook just as surely as naming it.
	[[ pre-push == $rest ]]
}

# A bash operand: each word a brace expansion makes of it, within the caps
# `names_catastrophic_target` uses, so `.git/hooks/{pre-push,pre-commit}` names the hook.
names_prepush_hook_file() { # names_prepush_hook_file <word>
	local opens=${1//[!\{]/}
	if [ "${#opens}" -gt "$BRACE_COUNT_CAP" ] || [ "${#1}" -gt "$BRACE_LENGTH_CAP" ]; then
		names_prepush_hook_path "$1"
		return
	fi
	local queue=("$1") w alt seen=1
	while [ "${#queue[@]}" -gt 0 ]; do
		w=${queue[0]}
		queue=("${queue[@]:1}")
		if brace_alternatives "$w"; then
			for alt in "${BRACE_ALTS[@]}"; do
				[ "$seen" -lt "$BRACE_ALTERNATIVE_CAP" ] || break
				queue+=("$BRACE_PRE$alt$BRACE_POST")
				seen=$((seen + 1))
			done
			continue
		fi
		names_prepush_hook_path "$w" && return 0
	done
	return 1
}

# The bash walk: in any segment whose leading command is `rm`, `mv` or `chmod`, every operand
# that names the hook. `mv x .git/hooks/pre-push` replaces the hook as surely as
# `mv .git/hooks/pre-push x` removes it, and `mv`'s target directory, glued to `-t` or to
# `--target-directory=`, is an operand too. Options are not: `chmod --reference=<hook> f` only
# READS the hook's mode. Every word after `--` is an operand.
is_hook_file_command() {
	local cmd=$1 seg lead w i start skip end_of_options
	local words=()
	cmd=$(strip_heredocs "$cmd")
	split_segments "$cmd"
	for seg in ${SEGMENTS[@]+"${SEGMENTS[@]}"}; do
		[ -n "${seg// /}" ] || continue
		lead=$(leading_command "$seg") || continue
		case $lead in rm | mv | chmod) ;; *) continue ;; esac
		split_words "$seg"
		words=(${SPLIT_WORDS[@]+"${SPLIT_WORDS[@]}"})
		# The leading command's own word: the first one that names it, past the prefixes
		# `leading_command` skipped.
		start=${#words[@]}
		for i in "${!words[@]}"; do
			command_word "${words[$i]}"
			[ "$COMMAND_WORD" = "$lead" ] && { start=$((i + 1)); break; }
		done
		skip=0 end_of_options=0
		for w in "${words[@]:start}"; do
			if [ "$skip" -eq 1 ]; then
				skip=0
				continue
			fi
			if [ "$end_of_options" -eq 0 ]; then
				case $lead:$w in
				*:--) end_of_options=1; continue ;;
				mv:--target-directory=* | mv:--t*=*) w=${w#*=} ;;
				mv:-[!-]*t?*) w=${w#*t} ;;
				# `--ref` is the shortest prefix GNU reads as `--reference`; `--re` is ambiguous
				# with `--recursive`.
				chmod:--ref*=*) continue ;;
				chmod:--ref | chmod:--refe*) skip=1; continue ;;
				*:-*) continue ;;
				esac
			fi
			names_prepush_hook_file "$w" && return 0
		done
	done
	return 1
}

# The PowerShell walk: the deletion and move cmdlets and their aliases, with `\` read as the
# path separator it is there. `chmod` is no cmdlet, but Git for Windows puts one on PATH.
is_ps_hook_file_command() {
	local cmd=$1 k c w p
	local stmts=() parts=()
	ps_split_statements "$cmd"
	stmts=(${PS_STATEMENT_WORDS[@]+"${PS_STATEMENT_WORDS[@]}"})
	for k in ${stmts[@]+"${!stmts[@]}"}; do
		ps_commands "${stmts[$k]}"
		for c in ${PS_COMMANDS[@]+"${PS_COMMANDS[@]}"}; do
			ps_words "$c"
			case ${#PS_WORDS[0]} in ?? | ? | 1?? | 2[0-4]? | 25[0-5]) ;; *) continue ;; esac
			ps_lower "${PS_WORDS[0]##*\\}"
			# Git for Windows' own `rm.exe`, `mv.exe` and `chmod.exe` are on PATH beside the cmdlets.
			case ${PS_LOWER%.exe} in
			remove-item | rm | rmdir | rd | del | erase | ri | move-item | mv | move | mi | rename-item | ren | rni | chmod) ;;
			*) continue ;;
			esac
			for w in "${PS_WORDS[@]:1}"; do
				# `-Path:.git\hooks\pre-push` glues the value to its parameter, and `-Path a,b`
				# is a list. Braces are no expansion here, so the path is read as it stands.
				case $w in -*:*) w=${w#*:} ;; esac
				IFS=, read -r -a parts <<<"$w" || :
				for p in ${parts[@]+"${parts[@]}"}; do
					names_prepush_hook_path "${p//\\//}" && return 0
				done
			done
		done
	done
	return 1
}

# The PowerShell entry point. What it judges, in order: the `.env` and key-material advisories,
# which read command TEXT and so read PowerShell text as well as bash; the destructive tier
# through `ps_destructive_scan`; the hook-file advisory through `is_ps_hook_file_command`; then each statement that is not a deletion, re-quoted, through
# the interpreter advisory and the bash segment rails — the push rails above all, since
# `git push --force origin main` is the same command in either shell.
check_powershell_command() {
	local cmd=$1 k c rc=0
	local stmts=()
	BLOCK_REASON=''
	WARN_REASON=''
	ADVISORY_REASON=''
	DOTENV_ADVISORY_REASON=''
	KEYMATERIAL_ADVISORY_REASON=''
	if needs_one_time_advisory dotenv "$cmd"; then
		BLOCK_REASON=$ADVISORY_REASON
		return 1
	fi
	if needs_one_time_advisory keymaterial "$cmd"; then
		BLOCK_REASON=$ADVISORY_REASON
		return 1
	fi
	# Set for exactly this one call and restored on every path out of it: a reader left
	# switched to PowerShell would judge the next bash command with the wrong walkers, and the
	# self-test runs every fixture in one process.
	GUARD_SHELL=powershell
	needs_one_time_advisory destructive "$cmd" && rc=1
	[ "$rc" -eq 1 ] || { needs_one_time_advisory hookfile "$cmd" && rc=1; }
	GUARD_SHELL=bash
	if [ "$rc" -eq 1 ]; then
		BLOCK_REASON=$ADVISORY_REASON
		return 1
	fi
	ps_split_statements "$cmd"
	if [ "$PS_CONSUMED_CODE" -eq 1 ] && [ "${#PS_STATEMENT_WORDS[@]}" -eq 0 ]; then
		BLOCK_REASON="The command guard could not parse this PowerShell command: it has text but produced no statements to judge. This is a defect in the guard, not a verdict about your command — nothing was checked, so nothing may be allowed on that basis. Report it with the command text; re-running will not help."
		return 1
	fi
	stmts=(${PS_STATEMENT_WORDS[@]+"${PS_STATEMENT_WORDS[@]}"})
	for k in ${stmts[@]+"${!stmts[@]}"}; do
		ps_commands "${stmts[$k]}"
		for c in ${PS_COMMANDS[@]+"${PS_COMMANDS[@]}"}; do
			ps_words "$c"
			case ${#PS_WORDS[0]} in ?? | ? | 1?? | 2[0-4]? | 25[0-5]) ;; *) continue ;; esac
			ps_lower "${PS_WORDS[0]##*\\}"
			case $PS_LOWER in remove-item | rm | rmdir | rd | del | erase | ri | cmd | cmd.exe) continue ;; esac
			ps_skip_bash_rails "${PS_WORDS[0]}" && continue
			ps_requote "$c" || continue
			if needs_one_time_advisory interpreter "$PS_REQUOTED"; then
				BLOCK_REASON=$ADVISORY_REASON
				return 1
			fi
			check_segment "$PS_REQUOTED" || return 1
		done
	done
	return 0
}
GUARD_SHELL=bash

# True when <cluster> — a short-option word after `xargs`, its leading `-` removed — ends in an
# option whose value is the NEXT word. Every letter before the first value-taking one is a flag;
# that one takes the rest of the cluster as its value, or the next word when nothing follows.
# GNU's `-e`, `-i` and `-l` take an attached value only, so they never take the next word.
xargs_short_takes_next() { # xargs_short_takes_next <cluster>
	local opts=$1 c
	while [ -n "$opts" ]; do
		c=${opts:0:1}
		opts=${opts:1}
		case $c in
		[adEIJLnPRSs])
			[ -z "$opts" ]
			return
			;;
		[eil]) return 1 ;;
		esac
	done
	return 1
}

# True when <word> is a GNU `xargs` long option, read by unique prefix as getopt reads it, whose
# value may be the next word. Each pair is the full name and its shortest unique prefix; an
# ambiguous prefix such as `--max-` is refused by xargs, which then runs nothing.
xargs_long_takes_value() { # xargs_long_takes_value <word>
	local w=$1 pair full min
	for pair in --arg-file:--a --delimiter:--d --max-args:--max-a --max-procs:--max-p \
		--max-chars:--max-c --process-slot-var:--p; do
		full=${pair%%:*}
		min=${pair#*:}
		case $w in "$min"*) case $full in "$w"*) return 0 ;; esac ;; esac
	done
	return 1
}

is_destructive_segment() {
	local raw=$1 w cmd recursive=1 force=1 descend=1 i=0
	local sub kind='' hard=1 staged=1 worktree_target=1
	local sql='' up='' j=0 matched=1 rest='' stmt=''
	local words=()
	local operands=() end_of_options=1
	# Per SEGMENT, not per command: `npm run db:push && dropdb app` is two decisions and the
	# second one read a real command word, so the script-name disclosure must not carry over.
	DESTRUCTIVE_FROM_SCRIPT_NAME=0
	# Per segment for the same reason: its letters describe THIS segment's leading operands.
	DESTRUCTIVE_PLACE_KINDS=''
	# Whether THIS segment's command runs behind `xargs` (see the arm below). A `local`, not a
	# global reset: bash scopes it dynamically, so the functions this segment calls read it,
	# a nested scan (a `pwsh -c` statement's own segment) gets its own and cannot clear this
	# one, and nothing outside a segment — the next PowerShell statement, judged by arms that
	# never enter here — inherits it.
	local DESTRUCTIVE_VIA_XARGS=0
	# Judge the words bash would pass, not the redirections around them, as `check_segment`
	# does: a redirection before the command word (`< list.txt rm -rf ~`), or between `xargs`
	# and its command, used to hide the deletion from this rail, its permanent denials
	# included (AMH ledger row DD067). The wrapper arms below still read `raw`, because each
	# parses its own inner text.
	strip_redirections "$raw"
	split_words "$STRIPPED"
	words=(${SPLIT_WORDS[@]+"${SPLIT_WORDS[@]}"})
	# Find the same leading command that leading_command reports, without treating
	# later quoted prose or operands as commands — and, for this rail alone, read through
	# `xargs`, which leading_command does not.
	while [ "$i" -lt "${#words[@]}" ]; do
		w=${words[$i]}
		case $w in *=*)
			i=$((i + 1))
			continue
			;;
		esac
		command_word "$w"
		case $COMMAND_WORD in
		sudo | nohup | nice | time | command | builtin | exec | if | then | else | elif | while | until | do | '!') i=$((i + 1)) ;;
		xargs | gxargs)
			# `xargs` runs the command after its options with operands it reads from its input
			# at run time, so the deletion behind it is a deletion whose targets this guard
			# never sees. It was a named wrapper miss, filed as evasion, until a reported
			# incident showed it as an honest mistake: an agent piped paths under
			# `~/Library/Application Support` through `xargs -n1 dirname` into `xargs rm -rf`,
			# xargs split each path at the space, `dirname` of the first half was `~/Library`,
			# and that was what got deleted (AMH ledger row DD062). So this rail now reads
			# through it, and only this rail: the secret and push rails still stop at `xargs`,
			# because nothing here has measured what widening them would cost.
			#
			# Options are skipped with the union of the GNU and BSD grammars, both of which
			# take an option's value attached or as the next word. Value-taking short
			# options: GNU `-a -d -E -I -L -n -P -s`, BSD `-E -I -J -L -n -P -R -S -s`; GNU's
			# `-e -i -l` take a value only when it is attached. No letter is a flag in one
			# grammar and value-taking in the other. A GNU long option is read by unique
			# prefix, and those whose value may be the next word are `--arg-file`,
			# `--delimiter`, `--max-args`, `--max-procs`, `--max-chars` and
			# `--process-slot-var`. An option outside these lists is read as a flag, so its
			# value would be judged as the command — the usual failure direction of every list
			# here. `gxargs` is GNU xargs as Homebrew installs it on macOS, the reported
			# incident's platform.
			DESTRUCTIVE_VIA_XARGS=1
			i=$((i + 1))
			while [ "$i" -lt "${#words[@]}" ]; do
				w=${words[$i]}
				case $w in
				--)
					i=$((i + 1))
					break
					;;
				--*=*) i=$((i + 1)) ;;
				--*)
					if xargs_long_takes_value "$w"; then i=$((i + 2)); else i=$((i + 1)); fi
					;;
				-?*)
					if xargs_short_takes_next "${w#-}"; then i=$((i + 2)); else i=$((i + 1)); fi
					;;
				*) break ;;
				esac
			done
			;;
		env)
			if [ $((i + 1)) -lt "${#words[@]}" ]; then
				case ${words[$((i + 1))]} in -*) break ;; *) i=$((i + 1)) ;; esac
			else break
			fi
			;;
		*) break ;;
		esac
	done
	[ "$i" -lt "${#words[@]}" ] || return 1
	command_word "${words[$i]}"
	cmd=$COMMAND_WORD
	i=$((i + 1))
	# Package runners are how the data-plane tools below are ACTUALLY invoked — nobody types
	# a bare `prisma`. This strip is deliberately NOT part of the transparent-prefix loop
	# above: that loop feeds every rail in this script, including the secret scanners, and
	# widening it there would change what `cat`, `env` and the rest are judged against for the
	# sake of one tier.
	#
	# It DOES widen the destructive rail, which is a real behaviour change and is stated rather
	# than assumed away: this strip runs before the whole dispatch, so `npx rm -rf /tmp/x` and
	# `pnpm exec git clean -fdx` now reach the filesystem arms and are advised, where before
	# they were commands named `npx` and `pnpm` that no arm recognised. That is the correct
	# direction — the deletion is just as real for being run through a runner — and it has its
	# own fixtures.
	#
	# `npm` joined this list with the package-script arm below, and the widening is the same one
	# stated above: `npm exec prisma migrate reset` and `npm exec rm -rf x` now reach the arms
	# that judge them, where before they were a command called `npm`.
	#
	# Accepted miss, narrowed but not closed: a runner whose TOOL is hidden behind a script name
	# (a package.json script, a Makefile target, a justfile recipe). The tool is not in the
	# command text and no amount of prefix-stripping reaches it — see the header's note on
	# constructed commands. What IS in the command text is the script's NAME, and the arm below
	# judges the short list of names that say outright what they do; every other name, and every
	# Makefile or justfile target, stays in this miss.
	case $cmd in
	npx | pnpx | bunx)
		# `-p pkg` / `--package pkg` names the package to fetch, NOT the command to run, so
		# its value must be consumed: `npx -p prisma@5 prisma migrate reset` otherwise
		# resolves to a command called `prisma@5` that no arm recognises.
		while [ "$i" -lt "${#words[@]}" ]; do
			case ${words[$i]} in
			-p | --package | -c | --call) i=$((i + 2)) ;;
			-*) i=$((i + 1)) ;;
			*) break ;;
			esac
		done
		[ "$i" -lt "${#words[@]}" ] || return 1
		command_word "${words[$i]}"
		cmd=$COMMAND_WORD
		i=$((i + 1))
		;;
	npm | pnpm | yarn | bun)
		# The two-word options are a LIST with the usual consequence, and the workspace flags
		# are on it because leaving them off made six spellings of the incident's own command
		# silent: `npm -w api run db:push`, `npm --prefix ./app run db:push` and `pnpm -F api
		# db:push` all had the flag's VALUE read as the subcommand. `yarn workspace api
		# db:push` is a subcommand rather than a flag and stays missed.
		while [ "$i" -lt "${#words[@]}" ]; do
			case ${words[$i]} in
			-p | --package | --filter | -C | --dir | -w | --workspace | --prefix | -F | --cwd) i=$((i + 2)) ;;
			-*) i=$((i + 1)) ;;
			*) break ;;
			esac
		done
		[ "$i" -lt "${#words[@]}" ] || return 1
		case ${words[$i]} in
		exec | dlx | run | run-script | x)
			# `run` and `run-script` resolve a SCRIPT NAME; `exec`, `dlx` and `x` resolve a
			# binary. The advisory says something different in the first case and must know
			# which happened — keying that off the resolved KIND instead got it wrong in both
			# directions, telling an agent that `npm run dropdb` "drops a database outright"
			# on the strength of a script name, and withholding the same disclosure from
			# every data-plane kind reached that way.
			case ${words[$i]} in run | run-script) DESTRUCTIVE_FROM_SCRIPT_NAME=1 ;; esac
			i=$((i + 1))
			while [ "$i" -lt "${#words[@]}" ]; do
				case ${words[$i]} in
				-w | --workspace | --prefix | --filter | -F | -C | --dir | --cwd) i=$((i + 2)) ;;
				-*) i=$((i + 1)) ;;
				*) break ;;
				esac
			done
			[ "$i" -lt "${#words[@]}" ] || return 1
			;;
		esac
		command_word "${words[$i]}"
		cmd=$COMMAND_WORD
		i=$((i + 1))
		;;
	esac
	case $cmd in
	# A Windows path to it (`C:\Windows\System32\cmd.exe`) keeps its backslashes past the
	# basename strip above, which reads `/` alone.
	[Cc][Mm][Dd] | [Cc][Mm][Dd].[Ee][Xx][Ee] | *\\[Cc][Mm][Dd] | *\\[Cc][Mm][Dd].[Ee][Xx][Ee])
		cmd_wrapper_deletion "$raw" "${words[@]:i}" || return 1
		;;
	# `powershell -Command "..."` from bash is the other wrapper the constitution names. The
	# text after `-Command` (or `-c`, any unambiguous prefix) is PowerShell, read by the PowerShell
	# arm's deletion scan; `-EncodedCommand` and `-File` are not read.
	[Pp][Oo][Ww][Ee][Rr][Ss][Hh][Ee][Ll][Ll] | [Pp][Oo][Ww][Ee][Rr][Ss][Hh][Ee][Ll][Ll].[Ee][Xx][Ee] | \
		[Pp][Ww][Ss][Hh] | [Pp][Ww][Ss][Hh].[Ee][Xx][Ee] | *\\[Pp][Oo][Ww][Ee][Rr][Ss][Hh][Ee][Ll][Ll].[Ee][Xx][Ee] | \
		*\\[Pp][Ww][Ss][Hh].[Ee][Xx][Ee])
		powershell_wrapper_deletion "$raw" || return 1
		;;
	rm)
		for w in "${words[@]:i}"; do
			if [ "$end_of_options" -eq 0 ]; then
				operands+=("$w")
				continue
			fi
			case $w in
			--recursive) recursive=0 ;;
			--force) force=0 ;;
			# Everything after `--` is a path, including one that looks like a flag.
			--) end_of_options=0 ;;
			[^-]*) operands+=("$w") ;;
			-*)
				case ${w#-} in *[rR]*) recursive=0 ;; esac
				case ${w#-} in *f*) force=0 ;; esac
				;;
			esac
			done
		[ "$recursive" -eq 0 ] && [ "$force" -eq 0 ] || return 1
		record_destructive_targets rm ${operands[@]+"${operands[@]}"}
		;;
	git)
		# Skip git's global options, then dispatch on the subcommand.
		#
		# `-C`, `--git-dir` and `--work-tree` take their value as the NEXT word, and that
		# value is a PATH the whole command is then aimed at — so it is collected as an
		# operand instead of being thrown away. Discarding it hid the incident's own class
		# in the one place the guard deliberately drops words: git treats `-C ''` as a
		# no-op, so `git -C "$ROOT_DIR" reset --hard HEAD` with `ROOT_DIR` unset silently
		# hard-resets the CURRENT repository rather than the intended one.
		#
		# Collected, and also MARKED, one letter per operand in DESTRUCTIVE_PLACE_KINDS: they
		# name where the command runs, not what it deletes, and the permanent denial has to
		# know the difference. `git -C "$HOME" clean -fd -- build` cleans one directory inside
		# a repository, and reading its `-C` value as a deletion target denied it forever as
		# a deletion of the home directory. `record_destructive_targets` says how each letter
		# is read.
		while [ "$i" -lt "${#words[@]}" ]; do
			w=${words[$i]}
			case $w in
			-C | --git-dir | --work-tree)
				if [ $((i + 1)) -lt "${#words[@]}" ]; then
					operands+=("${words[$((i + 1))]}")
					case $w in
					-C) DESTRUCTIVE_PLACE_KINDS+=C ;;
					--git-dir) DESTRUCTIVE_PLACE_KINDS+=G ;;
					*) DESTRUCTIVE_PLACE_KINDS+=W ;;
					esac
				fi
				i=$((i + 2))
				;;
			--git-dir=*)
				operands+=("${w#*=}")
				DESTRUCTIVE_PLACE_KINDS+=G
				i=$((i + 1))
				;;
			--work-tree=*)
				operands+=("${w#*=}")
				DESTRUCTIVE_PLACE_KINDS+=W
				i=$((i + 1))
				;;
			-c) i=$((i + 2)) ;;
			-*) i=$((i + 1)) ;;
			*) break ;;
			esac
		done
		[ "$i" -lt "${#words[@]}" ] || return 1
		sub=${words[$i]}
		i=$((i + 1))
		case $sub in
		clean)
			# Require the short options containing both -f and -d. Clusters may be
			# ordered or split.
			for w in "${words[@]:i}"; do
				if [ "$end_of_options" -eq 0 ]; then
					operands+=("$w")
					continue
				fi
				case $w in
				-n | --dry-run) return 1 ;;
				--force) force=0 ;;
				--) end_of_options=0 ;;
				[^-]*) operands+=("$w") ;;
				--*) ;;
				-*)
					case ${w#-} in *n*) return 1 ;; esac
					case ${w#-} in *f*) force=0 ;; esac
					case ${w#-} in *d*) descend=0 ;; esac
					;;
				esac
				done
			[ "$force" -eq 0 ] && [ "$descend" -eq 0 ] || return 1
			# `git clean -fdx` names no pathspec and means "the whole work tree". The
			# kind prefix is what keeps that distinct from a pathspec-scoped clean and
			# from an operand-less `rm`, so no spellable sentinel is needed.
			record_destructive_targets git-clean ${operands[@]+"${operands[@]}"}
			;;
		worktree)
			# `add` populates a path, `remove` deletes one, and `move` takes a bare
			# destination path — all three carry the incident's shape. `list`, `prune`,
			# `lock` and `repair` take no destination an empty variable could redirect.
			case ${words[$i]:-} in add | remove | move) ;; *) return 1 ;; esac
			kind=git-worktree-${words[$i]}
			i=$((i + 1))
			for w in "${words[@]:i}"; do
				if [ "$end_of_options" -eq 0 ]; then
					operands+=("$w")
					continue
				fi
				case $w in
				--) end_of_options=0 ;;
				[^-]*) operands+=("$w") ;;
				-*) ;;
				esac
				done
			;;
		reset)
			# Only `--hard` discards the worktree. `--soft` and `--mixed` move a ref
			# and leave every file on disk, so they are not this rail's business.
			for w in "${words[@]:i}"; do
				if [ "$end_of_options" -eq 0 ]; then
					operands+=("$w")
					continue
				fi
				case $w in
				--hard) hard=0 ;;
				--) end_of_options=0 ;;
				[^-]*) operands+=("$w") ;;
				-*) ;;
				esac
				done
			[ "$hard" -eq 0 ] || return 1
			kind=git-reset-hard
			;;
		checkout | switch)
			# Accepted miss, stated rather than patched: `git checkout -- "$f"`
			# overwrites the worktree copy with no force flag at all, and is not caught
			# here. Reading a bare `--` as the destructive marker would collide with
			# the end-of-options handling every branch above shares, and the flagged
			# spellings are the ones an agent reaches for when it means to discard.
			for w in "${words[@]:i}"; do
				if [ "$end_of_options" -eq 0 ]; then
					operands+=("$w")
					continue
				fi
				case $w in
				--force | --discard-changes) force=0 ;;
				--) end_of_options=0 ;;
				[^-]*) operands+=("$w") ;;
				--*) ;;
				-*) case ${w#-} in *f*) force=0 ;; esac ;;
				esac
				done
			[ "$force" -eq 0 ] || return 1
			kind=git-$sub-force
			;;
		restore)
			# `git restore <path>` overwrites the worktree copy by default, so no flag
			# is required. `--staged` ALONE only unstages and leaves the file on disk;
			# that one is not destructive to the tree and must not be advised.
			for w in "${words[@]:i}"; do
				if [ "$end_of_options" -eq 0 ]; then
					operands+=("$w")
					continue
				fi
				case $w in
				--staged | -S) staged=0 ;;
				--worktree | -W) worktree_target=0 ;;
				--) end_of_options=0 ;;
				[^-]*) operands+=("$w") ;;
				-*) ;;
				esac
				done
			[ "$staged" -eq 0 ] && [ "$worktree_target" -ne 0 ] && return 1
			kind=git-restore
			;;
		rm)
			# The closest sibling the founding case has: `git rm -r -f "$X"` deletes
			# worktree files unconditionally, and before this dispatch existed its
			# absence was explained by the arm only knowing `clean`. It is not any more.
			for w in "${words[@]:i}"; do
				if [ "$end_of_options" -eq 0 ]; then
					operands+=("$w")
					continue
				fi
				case $w in
				-n | --dry-run) return 1 ;;
				--force) force=0 ;;
				-r) recursive=0 ;;
				--) end_of_options=0 ;;
				[^-]*) operands+=("$w") ;;
				--*) ;;
				-*)
					case ${w#-} in *n*) return 1 ;; esac
					case ${w#-} in *r*) recursive=0 ;; esac
					case ${w#-} in *f*) force=0 ;; esac
					;;
				esac
				done
			[ "$recursive" -eq 0 ] && [ "$force" -eq 0 ] || return 1
			kind=git-rm
			;;
		*) return 1 ;;
		esac
		# Every verb added after `clean` is armed only when the target is unknown at scan
		# time — see `operands_unknown_target` for why that narrowing is what lets them
		# ship, and why `$` alone was not enough.
		#
		# The argument is whether an EMPTY operand list means "everything". It does for
		# `git reset --hard`, which discards the whole worktree when given no revision;
		# every other verb here fails with a usage error instead, and arming on those
		# would spend the budget on a command that cannot do damage.
		if [ -n "$kind" ]; then
			case $kind in
			git-reset-hard) operands_unknown_target 0 ${operands[@]+"${operands[@]}"} || return 1 ;;
			*) operands_unknown_target 1 ${operands[@]+"${operands[@]}"} || return 1 ;;
			esac
			record_destructive_targets "$kind" ${operands[@]+"${operands[@]}"}
		fi
		;;
	# --- the DATA PLANE ---------------------------------------------------------
	#
	# Every arm above asks the same question — what does this command do to the working
	# tree — and every one of them can answer it from the command text. These cannot, and
	# that is the whole reason they are a separate tier rather than more verbs on the list.
	#
	# The shape, from the incident that earned it: an agent ran `supabase db reset` inside an
	# app directory while a human watched. That command drops the schema and replays
	# migrations from scratch. WHICH database it drops is not in the command — it comes from
	# a linked project ref, a config file resolved from the working directory, or
	# `$DATABASE_URL`, so the local and the production spelling are byte-identical. Nothing
	# stopped it: the local Docker daemon happened to be down, the command errored, and the
	# agent worked out what it had nearly done only after being asked. An incident whose
	# entire mitigation was an unrelated service being offline is the definition of an
	# unguarded one.
	#
	# So the check this tier asks for is different from the one above it. For `rm -rf "$S/x"`
	# the guard can name the hazard precisely and ask the agent to print an expansion. Here it
	# can only say: the target is not in what I can read, it is in what your environment
	# resolves, so go and read THAT and say which database this is. The advisory text carries
	# that difference (`DESTRUCTIVE_DATAPLANE`), and the path-shaped paragraphs are suppressed
	# for these kinds, because "if that variable is empty the command addresses an absolute
	# path" is simply false of a database reset and a rail is not allowed to be confidently
	# wrong.
	#
	# THE LIST IS EARNED BY ONE INCIDENT AND EXTENDED BY SHAPE, which is a weaker claim than
	# the filesystem rail can make and is stated rather than blurred. `supabase db reset` is
	# the recorded one. The others are here because they are the same command in a different
	# ecosystem — destructive by default, target from ambient config — and because a rail that
	# stops exactly one spelling teaches an agent the spelling instead of the class. They are
	# NOT an inventory; see the header for what is knowingly outside it.
	#
	# Unlike the tree-mutating git verbs, these are NOT gated on `operands_unknown_target`.
	# That gate exists because `git reset --hard HEAD~1` is a correct, high-frequency command
	# whose target is plain; there is no equivalently routine `supabase db reset` whose target
	# is plain, because the target is never in the command at all. These follow the older `rm`
	# contract instead: one turn of thought each, and a literal target does not buy silence.
	supabase)
		# `db reset` only. `supabase start`, `db diff`, `db push`, `migration new` and the
		# rest are ordinary development commands and must not be advised.
		#
		# Global options come before the subcommand and must be skipped to find it, the same
		# way the `git` arm skips `-C` and `--git-dir`. `--workdir` in particular decides which
		# project's config is resolved, which is this tier's whole subject.
		while [ "$i" -lt "${#words[@]}" ]; do
			case ${words[$i]} in
			--workdir | --profile) i=$((i + 2)) ;;
			-*) i=$((i + 1)) ;;
			*) break ;;
			esac
		done
		[ "${words[$i]:-}" = db ] || return 1
		i=$((i + 1))
		[ "${words[$i]:-}" = reset ] || return 1
		i=$((i + 1))
		kind=supabase-db-reset
		data_plane_flags 0 "${words[@]:i}"
		record_destructive_targets "$kind" ${DATA_PLANE_FLAGS[@]+"${DATA_PLANE_FLAGS[@]}"}
		;;
	prisma)
		case ${words[$i]:-} in
		migrate)
			# `migrate reset` drops and replays. `migrate dev`, `deploy`, `status` and
			# `resolve` do not, and `dev` is the one a developer runs all day.
			#
			# `--shadow-database-url` is the exception among them, and it is here because a
			# public report earned it rather than because it resembles the others: an agent
			# passed a production connection string to it on `migrate diff` and prisma did
			# what the flag says — it RESET the database at that URL before replaying, and 22
			# production tables went with it, two of which no migration described. The flag
			# names its own target, which makes this the one shape in the tier the guard
			# could read; it still cannot tell a scratch URL from a production one, so it
			# asks the same question the rest of the tier asks (AMH ledger row DC027).
			if [ "${words[$((i + 1))]:-}" = reset ]; then
				kind=prisma-migrate-reset
			else
				case " ${words[*]:i} " in
				*' --shadow-database-url '* | *' --shadow-database-url='*)
					kind=prisma-migrate-shadow-db
					;;
				*) return 1 ;;
				esac
			fi
			;;
		db)
			# `db push` alone PROMPTS before it destroys data and is a normal development
			# loop; it is the flag that says "do it without asking" that makes this the
			# same command as the others here.
			[ "${words[$((i + 1))]:-}" = push ] || return 1
			# Both spellings of each flag: `--accept-data-loss` and `--accept-data-loss=true`
			# are the same instruction, and matching only the bare one made the `=` form a
			# silent bypass of the tier.
			case " ${words[*]:i} " in
			*' --accept-data-loss '* | *' --accept-data-loss='* | *' --force-reset '* | *' --force-reset='*) ;;
			*) return 1 ;;
			esac
			kind=prisma-db-push-data-loss
			;;
		*) return 1 ;;
		esac
		i=$((i + 2))
		data_plane_flags 0 "${words[@]:i}"
		record_destructive_targets "$kind" ${DATA_PLANE_FLAGS[@]+"${DATA_PLANE_FLAGS[@]}"}
		;;
	rails | rake)
		# `db:migrate`, `db:seed` and `db:prepare` are the everyday tasks and are not here.
		case ${words[$i]:-} in
		db:drop) kind=rails-db-drop ;;
		db:reset) kind=rails-db-reset ;;
		db:schema:load) kind=rails-db-schema-load ;;
		*) return 1 ;;
		esac
		i=$((i + 1))
		data_plane_flags 0 "${words[@]:i}"
		record_destructive_targets "$kind" ${DATA_PLANE_FLAGS[@]+"${DATA_PLANE_FLAGS[@]}"}
		;;
	dropdb)
		# The one command in this tier that says what it does in its own name, and the one
		# whose bare operand IS the database name — worth recording, because `dropdb
		# scratch` and `dropdb app_production` are two different decisions.
		kind=dropdb
		data_plane_flags 1 "${words[@]:i}"
		record_destructive_targets "$kind" ${DATA_PLANE_FLAGS[@]+"${DATA_PLANE_FLAGS[@]}"}
		;;
	psql)
		# `psql` is a REPL and a script runner; the overwhelming majority of invocations are
		# reads. Only a statement passed inline with `-c`/`--command` is judged, and only for
		# the three verbs that destroy a whole object rather than rows a `WHERE` clause chose.
		# `DELETE FROM` is deliberately absent: `DELETE FROM t WHERE id = 1` is routine, and a
		# rail that fires on it is the alarm this file's own comments warn about.
		#
		# EVERY `-c` is collected, not the first. `psql -c "SELECT 1" -c "DROP DATABASE app"`
		# is a legal, ordinary two-statement invocation, and a scan that stopped at the first
		# statement read the harmless half and allowed the other. Bundled short options are
		# read too (`-Atc`, `-qc`, `-Xc`): psql accepts them and an agent writes them, so a
		# pattern requiring `c` in position two was not a narrowing, it was a hole.
		#
		# Accepted misses, in the fail-open direction: `-f script.sql` and a heredoc hide the
		# statement where no scanner here reads; irregular whitespace (`DROP  DATABASE`) does
		# not match; and every other client — `mysql -e`, `mongosh --eval`, an ORM's own shell
		# — is a different command this arm never sees. In the fail-CLOSED direction there is
		# one: a bundle whose `c` is not last (`psql -cA …`) is read as a glued statement.
		j=$i
		while [ "$j" -lt "${#words[@]}" ]; do
			case ${words[$j]} in
			-c | --command)
				j=$((j + 1))
				sql="$sql;${words[$j]:-}"
				;;
			--command=*) sql="$sql;${words[$j]#--command=}" ;;
			-c?*) sql="$sql;${words[$j]#-c}" ;;
			# A bundle ending in `c` takes the statement as the NEXT word, the way psql
			# itself reads it.
			-[!-]*c)
				j=$((j + 1))
				sql="$sql;${words[$j]:-}"
				;;
			esac
			j=$((j + 1))
		done
		[ -n "${sql//;/}" ] || return 1
		up=$(printf '%s' "$sql" | tr '[:lower:]' '[:upper:]')
		# POSITION, not presence — the D007 class, in the one arm of this script that reads a
		# foreign language. `SELECT * FROM truncate_log`, `\d truncate_log` and `WHERE action =
		# 'truncate'` all NAME the verb and destroy nothing, and the first version of this arm
		# advised every one of them: a fail-CLOSED false positive on a read, in a rail whose
		# stated reason for excluding `DELETE FROM` was that it must not cry wolf. So each
		# statement is split out and judged by what it STARTS with.
		matched=1
		rest=$up
		while [ -n "$rest" ]; do
			stmt=${rest%%;*}
			if [ "$stmt" = "$rest" ]; then rest=''; else rest=${rest#*;}; fi
			stmt=${stmt#"${stmt%%[![:space:]]*}"}
			# A leading `BEGIN` does not make the statement after it invisible.
			case $stmt in
			BEGIN | 'BEGIN '*) stmt=${stmt#BEGIN} ; stmt=${stmt#"${stmt%%[![:space:]]*}"} ;;
			esac
			case $stmt in
			'TRUNCATE '* | 'DROP DATABASE '* | 'DROP SCHEMA '*)
				matched=0
				break
				;;
			esac
		done
		[ "$matched" -eq 0 ] || return 1
		# The statement TEXT is never recorded: it is arbitrary SQL and can carry a role
		# password. The kind alone is the signature, so every destructive `psql -c` in a
		# session shares one advisory unless a target flag distinguishes it.
		kind=psql-destructive-statement
		data_plane_flags 0 "${words[@]:i}"
		record_destructive_targets "$kind" ${DATA_PLANE_FLAGS[@]+"${DATA_PLANE_FLAGS[@]}"}
		;;
	drizzle-kit)
		# `push` applies a schema straight to the database, emitting the DROP TABLE and DROP
		# COLUMN statements the diff implies and bypassing migration files entirely. It is here
		# and bare `prisma db push` is not, which is an asymmetry that has to be argued rather
		# than assumed: prisma's push PROMPTS before a destructive statement and that prompt is
		# its documented default, while drizzle's confirmation is reported failing outright —
		# `drizzle-team/drizzle-orm` issue 5249 has DROP TABLE executing with no prompt at all
		# after `strict` was silently deprecated in the 1.0 beta. A tool whose safeguard is
		# reported absent is not carrying the weight the prisma exception rests on.
		#
		# `push:pg`, `push:mysql` and `push:sqlite` are the older per-dialect spellings of the
		# same command. `generate`, `migrate`, `check`, `up` and `studio` are the everyday ones
		# and are not advised. `drop` is absent: it was kept out while this tier's list was
		# earned by public reports and none showed it destroying stored data (AMH ledger row
		# DC027), and under the bar that replaced that one (AMH ledger row DD074) no change has
		# yet shown what it destroys or measured what it would newly advise.
		#
		# The four spellings are ENUMERATED and the kind is built from a literal, never from the
		# word. A `push:*` glob put command text into the kind, and the kind is the one part of a
		# signature `record_destructive_targets` does not `%q`-quote: `drizzle-kit 'push:x<newline>
		# package-script-db:push'` wrote a second line into the state file that was a byte-exact
		# forgery of another command's signature, and `npm run db:push` then ran unadvised. That
		# is this file's own rule — a sentinel an operand can spell is not a sentinel — so no arm
		# here may interpolate an unvalidated word into a kind.
		case ${words[$i]:-} in
		push) kind=drizzle-kit-push ;;
		push:pg) kind=drizzle-kit-push-pg ;;
		push:mysql) kind=drizzle-kit-push-mysql ;;
		push:sqlite) kind=drizzle-kit-push-sqlite ;;
		*) return 1 ;;
		esac
		i=$((i + 1))
		data_plane_flags 0 "${words[@]:i}"
		record_destructive_targets "$kind" ${DATA_PLANE_FLAGS[@]+"${DATA_PLANE_FLAGS[@]}"}
		;;
	# The package script, which is the shape the most widely reported incident of this kind
	# actually ran: an agent executed `npm run db:push` against a production database during a
	# stated code freeze and the tables were dropped and replaced with empty ones. Every arm
	# above would have seen a command called `npm`. The runner strip resolves the script NAME
	# into `cmd`, so `npm run db:push`, `pnpm db:push`, `yarn db:push` and `bun run db:push`
	# all arrive here as `db:push`.
	#
	# The list is NAMES, and each is a name that says what it does: the incident's own, the rails
	# task names this tier already covers in their native spelling, prisma's `migrate:reset`, and
	# laravel's `migrate:fresh`/`db:wipe`. It is matched WHOLE — `build:db:pushdocs` is a
	# different script and is not this one — which is the D007 discipline in the arm most exposed
	# to it, since a script name is free text an author chose.
	#
	# What this arm can NOT do is the reason its advisory carries an extra paragraph: the script
	# body is in the package manifest and no scanner here opens a file to classify a command
	# (AMH ledger row DB027). So a harmless `db:push` is advised anyway and a destructive
	# `seed` is not advised at all, and the text says so rather than letting the prompt imply
	# it read the script.
	db:push | db:reset | db:drop | db:wipe | db:nuke | db:schema:load | schema:load | \
		migrate:reset | db:migrate:reset | migrate:fresh | migrate:refresh)
		kind=package-script-$cmd
		data_plane_flags 0 "${words[@]:i}"
		record_destructive_targets "$kind" ${DATA_PLANE_FLAGS[@]+"${DATA_PLANE_FLAGS[@]}"}
		;;
	*) return 1 ;;
	esac
	# `clean`, `rm` and the data-plane arms return through their own
	# `record_destructive_targets`; the shared `if` above yields 0 when `kind` is empty.
	# Saying so explicitly keeps that from being a puzzle a later reader has to re-derive.
	return 0
}

reset_destructive_state() {
	DESTRUCTIVE_TARGETS=()
	DESTRUCTIVE_UNEXPANDED=0
	DESTRUCTIVE_ROOTISH=0
	DESTRUCTIVE_DELETES=0
	DESTRUCTIVE_DATAPLANE=0
	DESTRUCTIVE_SCRIPTNAME=0
	DESTRUCTIVE_CATASTROPHIC=0
	DESTRUCTIVE_CATASTROPHIC_CLASS=''
	DESTRUCTIVE_CMD_QUOTING=0
	DESTRUCTIVE_WORKTREE=0
	DESTRUCTIVE_POWERSHELL=0
	DESTRUCTIVE_XARGS=0
	DESTRUCTIVE_UNKEYABLE=0
	DESTRUCTIVE_COMMAND_TEXT=''
}

is_destructive_command() {
	local cmd=$1 seg found=1
	reset_destructive_state
	DESTRUCTIVE_COMMAND_TEXT=$cmd
	cmd=$(strip_heredocs "$cmd")
	# Every destructive segment is scanned, not just the first. A command that deletes two
	# path sets is two decisions, and the advisory should be able to name both — stopping
	# at the first match is how the dangerous half of `rm -rf tmp/x && rm -rf "$S/base"`
	# would inherit the safe half's verdict.
	split_segments "$cmd"
	for seg in ${SEGMENTS[@]+"${SEGMENTS[@]}"}; do
		[ -n "${seg// /}" ] || continue
		is_destructive_segment "$seg" && found=0
	done
	return "$found"
}

# The signature a repeated attempt must match to be let through. It is the target set, not
# the category: see the rearm note in `needs_one_time_advisory`.
destructive_signature() {
	# Entries are built by record_destructive_targets and contain no newline: the kind is a
	# literal and every operand went through `%q`, which renders a newline as `$'\n'`. So
	# joining lines here cannot flatten two entries into one, and the state file's
	# one-signature-per-line format holds without a second round of escaping.
	if [ "${#DESTRUCTIVE_TARGETS[@]}" -eq 0 ]; then
		printf '%s' '<nothing recorded>'
		return
	fi
	# Keep this sort in-process. The 7.0.1 release-tag run on stock macOS Bash 3.2
	# produced collision symptoms in all eight distinct-target rearm fixtures while this
	# nested pipeline built the signature. Removing the implicated process boundary keeps
	# signature construction in the shell; the log does not isolate which pipeline stage
	# lost the distinction, so this deliberately claims no narrower root cause.
	local LC_ALL=C entry i inserted
	local sorted=()
	for entry in "${DESTRUCTIVE_TARGETS[@]}"; do
		inserted=0
		for ((i = 0; i < ${#sorted[@]}; i++)); do
			if [[ $entry < ${sorted[$i]} ]]; then
				sorted=("${sorted[@]:0:i}" "$entry" "${sorted[@]:i}")
				inserted=1
				break
			fi
		done
		[ "$inserted" -eq 1 ] || sorted+=("$entry")
	done
	printf '%s|' "${sorted[@]}"
}

warn_ladder_tail() {
	local cmd=$1 seg lead prev_ladder=0
	case $cmd in *ladder.sh*tail*) ;; *) return 0 ;; esac
	# Warn only for the ordinary mistaken shape: a direct ladder invocation whose
	# output is piped to tail. Reuse the shell-ish segment and word scanners so quoted
	# prose like a commit message stays data, not a warning.
	cmd=$(strip_heredocs "$cmd")
	split_segments "$cmd"
	for seg in ${SEGMENTS[@]+"${SEGMENTS[@]}"}; do
		[ -n "${seg// /}" ] || continue
		lead=$(leading_command "$seg") || { prev_ladder=0; continue; }
		# split_segments treats the `&` in `2>&1` as an operator, yielding a bare
		# file-descriptor segment between the ladder and the real pipe target. Ignore
		# that artifact so the common `2>&1 | tail` spelling still warns.
		[ "$prev_ladder" -eq 1 ] && case $lead in [0-9]*) continue ;; esac
		if [ "$prev_ladder" -eq 1 ] && [ "$lead" = tail ]; then
			WARN_REASON="Running the AMH ladder through \`tail\` can hide the ladder exit status. Run \`scripts/ladder.sh\` directly when verifying; use a separate read-only command only after the direct run."
			return 0
		fi
		case $lead in ladder.sh) prev_ladder=1 ;; *) prev_ladder=0 ;; esac
	done
}

# Judges a command under both comment readings (see COMMENT_READING): refused if either refuses.
# The second reading runs only where it can differ from the first — the text holds a `#`, and
# the two readers it changes hand the rails different text — so a command with no comment in
# view, a `#` inside a heredoc body included, costs one strip and one join more, not a second
# run of every rail. A warning from either reading is kept. The one-time tiers run under both:
# their state is append-only, so each advisory clears on its own rerun and none can loop; a
# second reading that records a different signature costs one more.
check_command() {
	local cmd=$1 warn rc
	COMMENT_READING=1
	check_command_reading "$cmd" || return 1
	case $cmd in *'#'*) ;; *) return 0 ;; esac
	comment_readings_differ "$cmd" || return 0
	warn=$WARN_REASON
	COMMENT_READING=2
	check_command_reading "$cmd"
	rc=$?
	COMMENT_READING=1
	[ -n "$WARN_REASON" ] || WARN_REASON=$warn
	return "$rc"
}

# Whether the two comment readings hand the rails different text. They differ in
# `strip_heredocs` and `join_continuations` and nowhere else, and every rail reads the command
# through those two, so equal output here means equal verdicts. Leaves the first reading set.
comment_readings_differ() { # comment_readings_differ <command>
	local first second
	# In this shell, not a `$(…)`, so each reading's answer is kept for the rails after it.
	COMMENT_READING=1
	strip_heredocs_into "$1"
	first=${HEREDOC_STRIPPED%"${HEREDOC_STRIPPED##*[!$'\n']}"}
	COMMENT_READING=2
	strip_heredocs_into "$1"
	second=${HEREDOC_STRIPPED%"${HEREDOC_STRIPPED##*[!$'\n']}"}
	if [ "$first" = "$second" ]; then
		join_continuations "$second"
		second=$JOINED_COMMAND
		COMMENT_READING=1
		join_continuations "$first"
		first=$JOINED_COMMAND
	fi
	COMMENT_READING=1
	[ "$first" != "$second" ]
}

check_command_reading() { # check_command_reading <command>, under the current COMMENT_READING
	local cmd=$1
	local seg
	BLOCK_REASON=''
	WARN_REASON=''
	ADVISORY_REASON=''
	DOTENV_ADVISORY_REASON=''
	KEYMATERIAL_ADVISORY_REASON=''
	# First, before any one-time advisory: every tier below reads the text strip_heredocs hands
	# back, so a body that never closes has hidden the rest of the command from all of them, and
	# an advisory cleared by a rerun would only lead to this refusal (AMH ledger row DD058).
	if heredoc_left_open "$cmd"; then
		local wanted=${HEREDOC_OPEN_DELIM:0:41}
		wanted=${wanted/#$'\n'/(unreadable) }
		BLOCK_REASON="The command guard could not find the end of a heredoc: the body opened for the delimiter \`$wanted\` runs to the end of the command, so no line after the one that opened it was checked, and nothing may be allowed on that basis. Bash would run it, with a warning; this guard will not. End the body with the delimiter alone on its own line — the whole line, with \`<<-\` stripping leading tabs only. If the delimiter shown is marked unreadable, or is not the one you wrote, this guard could not spell it: write it plainly, as \`<<'EOF'\` or \`<<EOF\`, with no escape inside \`\$'…'\` and no backtick or \`\$(\` inside the word. If you wrote no heredoc there, this guard read one in text bash does not — a \`<<\` inside a comment: move that text into a quoted heredoc's body or a file, or reword it. Re-running the same text will not help."
		return 1
	fi
	if needs_one_time_advisory dotenv "$cmd"; then
		BLOCK_REASON=$ADVISORY_REASON
		return 1
	fi
	if needs_one_time_advisory keymaterial "$cmd"; then
		BLOCK_REASON=$ADVISORY_REASON
		return 1
	fi
	if needs_one_time_advisory destructive "$cmd"; then
		BLOCK_REASON=$ADVISORY_REASON
		return 1
	fi
	# After the destructive tier, so a permanent denial in the same command is the first verdict
	# and never waits behind a one-time advisory.
	if needs_one_time_advisory hookfile "$cmd"; then
		BLOCK_REASON=$ADVISORY_REASON
		return 1
	fi
	if needs_one_time_advisory interpreter "$cmd"; then
		BLOCK_REASON=$ADVISORY_REASON
		return 1
	fi
	# The ladder is AMH's, and machine mode judges projects that may have none.
	[ "$MACHINE_MODE" -eq 1 ] || warn_ladder_tail "$cmd"
	cmd=$(strip_heredocs "$cmd")
	split_segments "$cmd"
	# Same fail-closed rule as check_segment's, one level up: a non-blank command that
	# yields no segments has not been judged, and "no segments" must not read as "nothing
	# to object to" (AMH ledger row DC002).
	if parse_produced_nothing "$cmd" "${#SEGMENTS[@]}"; then
		BLOCK_REASON="The command guard could not parse this command: it has text but produced no segments to judge. This is a defect in the guard, not a verdict about your command — nothing was checked, so nothing may be allowed on that basis. Report it with the command text; re-running will not help."
		return 1
	fi
	for seg in ${SEGMENTS[@]+"${SEGMENTS[@]}"}; do
		[ -n "${seg// /}" ] || continue
		check_segment "$seg" || return 1
	done
	return 0
}

# --- hook payload -----------------------------------------------------------
# Prints three things, one per line, and then the command: the HOST whose payload this is, the
# SHELL tool it names, and the command text — and nothing at all for any other payload. Host
# recognition is explicit, shape by shape, because each host also decides how a denial must be
# ANSWERED, and an answer in the wrong host's shape can be rejected by the host, which then runs
# the call: failing open while the guard reports a block (AMH ledger row DD113).
#
#   claude       `tool_name` `Bash` or `PowerShell` with `tool_input.command`. Codex sends the
#                same shape and takes the same answer, so it shares the label.
#   gemini       the Gemini CLI's `BeforeTool`: `hook_event_name` `BeforeTool`, `tool_name`
#                `run_shell_command`, `tool_input.command`.
#   antigravity  Antigravity's `PreToolUse`: `toolCall.name` `run_command`, its command in
#                `toolCall.args.CommandLine`; a `hookEventName`, when present, must be
#                `PreToolUse`.
#
# The tool line is `Bash` or `PowerShell` for Claude's two tools, and `shell` for the Gemini
# CLI's `run_shell_command` and Antigravity's `run_command`, whose language depends on the
# platform (see `host_shell`). It decides
# which reader judges the command: PowerShell text is never handed to the bash walkers whole
# (AMH ledger row DD012). An unrecognised payload — another host's, another event's, another
# tool's — prints nothing, and `run_hook` answers it with nothing: the fail-open stand-down this
# script has always given a payload it cannot read, never a guess at whose shape to answer in.
extract_command() { # fail-open: print nothing if the payload is not what we expect
	local payload=$1 parsed host tool outer key
	# A `python3` that EXISTS is not one that RUNS. The Windows Store's app-execution alias is
	# on PATH on a stock desktop and answers every call with an install prompt and a non-zero
	# exit; reading its silence as "this payload held no command" stood the whole rail down on
	# every Bash call while the fallback below would have judged it. So the parser's own exit
	# status decides: its program exits 0 on every payload it reads — declining a non-Bash or
	# malformed one included — and only an interpreter that did not run exits otherwise, which
	# sends the payload to the fallback instead (AMH ledger row DD030).
	#
	# `-I`, isolated mode, because the hook runs in the SESSION's current directory and `-c` puts
	# that directory first on `sys.path`. A file named `json.py` there was imported in place of
	# the standard module: an empty one made `json.load` raise inside the `try`, the parser
	# printed nothing and exited 0, and every call was allowed unjudged, while one with code in
	# it ran that code inside the hook. Machine mode carries this reader into every folder on
	# the machine (AMH ledger row DD065). `-I` also ignores `PYTHON*` variables and the user
	# site directory. A Python too old to know the flag exits non-zero, which is the fallback's
	# route above, never a silent pass.
	#
	# Its stdout is set to write `\n` line ends, before the `try`. CPython on Windows writes text
	# stdout with `\r\n`, and the host and tool lines then reached `run_hook` as `antigravity\r`
	# and `PowerShell\r`: no comparison matched, an Antigravity answer came out in Claude's shape,
	# and a Claude PowerShell payload was judged by the bash reader, which passed
	# `Remove-Item -Recurse -Force C:\` (AMH ledger row DD124). A Python without `reconfigure`
	# keeps this reader on POSIX, where its stdout already writes `\n`, and on Windows exits
	# non-zero, which takes the fallback's route.
	if command -v python3 >/dev/null 2>&1 &&
		parsed=$(printf '%s' "$payload" | python3 -I -c 'import json,sys
if hasattr(sys.stdout, "reconfigure"): sys.stdout.reconfigure(newline="\n")
elif sys.platform == "win32": sys.exit(3)
try:
    d = json.load(sys.stdin)
    host = tool = None
    c = ""
    if d.get("tool_name") in ("Bash", "PowerShell"):
        host, tool = "claude", d["tool_name"]
        c = d.get("tool_input", {}).get("command", "")
    elif d.get("tool_name") == "run_shell_command" and d.get("hook_event_name") == "BeforeTool":
        host, tool = "gemini", "shell"
        c = d.get("tool_input", {}).get("command", "")
    elif isinstance(d.get("toolCall"), dict) and d["toolCall"].get("name") == "run_command" and d.get("hookEventName", "PreToolUse") == "PreToolUse":
        host, tool = "antigravity", "shell"
        a = d["toolCall"].get("args")
        c = a.get("CommandLine", "") if isinstance(a, dict) else ""
    # A recognised payload of a new host is always named, command or not: Antigravity requires
    # a decision in every answer, so even "nothing to judge" must reach run_hook as its host.
    if host == "claude":
        if c:
            print(host)
            print(tool)
            print(c)
    elif host:
        print(host)
        print(tool)
        if isinstance(c, str) and c:
            print(c)
except Exception:
    pass' 2>/dev/null); then
		printf '%s\n' "$parsed"
	else
		# Keep the bash/git/coreutils baseline useful when Python is absent or does not run. This
		# deliberately narrow fallback accepts only an object-shaped payload of one of the three
		# recognised shapes above, each read at its documented command key; anything ambiguous
		# fails open.
		case $payload in
		'{'*'}') ;;
		*) return 0 ;;
		esac
		#
		# Here-strings, NOT `printf ... | grep -q` and `... | head -1`, and here the
		# difference is the rail standing DOWN rather than a false alarm. `grep -q` exits
		# at its first match; a writer with bytes still pending then takes EPIPE, and this
		# file runs under `pipefail`, which promotes that to the pipeline's status — so a
		# SUCCESSFUL match reads as a failure and `|| return 0` fails open on a Bash
		# command nobody inspected. A here-string's writer is not a pipeline member, so
		# nothing it does reaches `PIPESTATUS` and there is no status to promote. (On bash
		# >= 5.1 a here-string is backed by a temporary file only above the pipe-buffer
		# size, so "it is a file, not a pipe" is NOT the reason and would fail exactly
		# where this defect lives. Older bash, 3.2 included, uses a temp file for every
		# here-string whatever its size — which is why the reason has to be PIPESTATUS
		# and not the backing: only PIPESTATUS is true of every version.) Size alone does
		# not reproduce it: grep cannot match until it has
		# a whole LINE, so a single-line payload is consumed entirely no matter how long
		# it is. It takes a payload that is BOTH multi-line and past the pipe buffer —
		# pretty-printed JSON — which the `case` above accepts and the fixture builds.
		outer=tool_input key=command
		if grep -qE '"tool_name"[[:space:]]*:[[:space:]]*"Bash"' <<<"$payload"; then
			host=claude tool=Bash
		elif grep -qE '"tool_name"[[:space:]]*:[[:space:]]*"PowerShell"' <<<"$payload"; then
			host=claude tool=PowerShell
		elif grep -qE '"tool_name"[[:space:]]*:[[:space:]]*"run_shell_command"' <<<"$payload" &&
			grep -qE '"hook_event_name"[[:space:]]*:[[:space:]]*"BeforeTool"' <<<"$payload"; then
			host=gemini tool=shell
		elif grep -qF '"toolCall"' <<<"$payload" &&
			grep -qE '"name"[[:space:]]*:[[:space:]]*"run_command"' <<<"$payload"; then
			# Another event's `hookEventName` is not this one, whatever else it carries.
			if grep -qE '"hookEventName"[[:space:]]*:' <<<"$payload" &&
				! grep -qE '"hookEventName"[[:space:]]*:[[:space:]]*"PreToolUse"' <<<"$payload"; then
				return 0
			fi
			host=antigravity tool=shell outer=toolCall key=CommandLine
		else
			return 0
		fi
		# `head -1` is the same shape with `head` as the early exit, and there the status
		# lands on the FUNCTION. Substitute first, then take the first line with a
		# parameter expansion, so no reader can leave. The `if` keeps the empty case
		# returning 0, which is what the piped form did and what fail-open means here.
		# The string is DECODED, not cut out with a pattern. A pattern left `\\` and `\"` as
		# written, so the command judged was not the command run — the incident's own
		# `cmd /c "rmdir /s /q \"...\""` reached the PowerShell reader with its escapes doubled
		# and passed, and a stock Windows desktop is exactly the host whose `python3` is the
		# Store alias that does not run (AMH ledger row DD030).
		if json_command_string "$payload" "$outer" "$key" && [ -n "$JSON_STRING" ]; then
			printf '%s\n%s\n%s\n' "$host" "$tool" "$JSON_STRING"
		elif [ "$host" != claude ]; then
			printf '%s\n%s\n' "$host" "$tool" # named, as the Python reader does, with nothing to judge
		fi
	fi
}

# The value of the first `"<key>"` after the first `"<outer>"` in a JSON payload — by default
# `tool_input.command`; Antigravity's `toolCall` … `CommandLine` is the other — decoded: `\"`,
# `\\`, `\/`, `\n`, `\t` and `\r` become what they encode, and a `\uXXXX` escape is left as
# written. Fails (status 1) on anything it cannot read to a closing quote, and the caller then
# judges nothing — the fallback's fail-open direction. Sets JSON_STRING.
json_command_string() { # json_command_string <payload> [<outer> <key>]
	local rest=$1 outer=${2:-tool_input} key=${3:-command} chunk decoded='' e
	case $rest in *"\"$outer\""*) rest=${rest#*\""$outer"\"} ;; *) return 1 ;; esac
	case $rest in *"\"$key\""*) rest=${rest#*\""$key"\"} ;; *) return 1 ;; esac
	rest=${rest#"${rest%%[![:space:]]*}"}
	[ "${rest:0:1}" = : ] || return 1
	rest=${rest:1}
	rest=${rest#"${rest%%[![:space:]]*}"}
	[ "${rest:0:1}" = '"' ] || return 1
	rest=${rest:1}
	while :; do
		chunk=${rest%%[\\\"]*}
		[ "$chunk" != "$rest" ] || return 1
		decoded=$decoded$chunk
		rest=${rest:${#chunk}}
		if [ "${rest:0:1}" = '"' ]; then
			JSON_STRING=$decoded
			return 0
		fi
		e=${rest:1:1}
		case $e in
		n) decoded=$decoded$'\n' ;;
		t) decoded=$decoded$'\t' ;;
		r) decoded=$decoded$'\r' ;;
		b | f) ;;
		u) decoded=$decoded'\u' ;;
		'') return 1 ;;
		*) decoded=$decoded$e ;;
		esac
		rest=${rest:2}
	done
}
JSON_STRING=''

# Set ONLY on the path where a pass means the command actually runs next. `--command` is an
# inspection: it answers "would this be blocked" and executes nothing, so counting it as the
# command coming back would be false on its face — and it would also hand any session a way to
# clear its own abandoned-advisory line by asking the guard about the text twice. The rail's
# threat model is mistakes rather than evasion, but a record that a spectator can write is not
# a record of anything.
HOOK_INVOCATION=0

# The language of the Gemini CLI's one shell tool, which it documents as `bash -c` on POSIX and
# `powershell.exe -NoProfile -Command` on Windows. A platform this cannot name gets the bash
# reader. Antigravity's `run_command` is routed here too: its documentation calls it a Bash
# command, but on the App on Windows it ran PowerShell (AMH ledger row DD122). `uname -s` reads
# the same under any `MSYSTEM` in Git for Windows' bash, measured on 2.55.0 on ARM64, and keeps a
# WSL2 Linux on the bash reader.
host_shell() {
	case $(uname -s 2>/dev/null) in
	MINGW* | MSYS* | CYGWIN*) printf PowerShell ;;
	*) printf Bash ;;
	esac
}

# Sets JSON_QUOTED to its argument as a JSON string literal, quotes included: `\`, `"` and every
# control character escaped, everything else — UTF-8 included — passed through as it is. The
# class is `[:cntrl:]`, not a list of the bytes: `\001` is bash's own internal quoting byte, and
# a bracket expression built by expanding a variable that holds it is where old bash versions
# have mishandled it. `[:cntrl:]` also takes DEL and, in a UTF-8 locale, the C1 controls; both
# come out as `\u` escapes, which JSON allows for any character.
json_quote() { # json_quote <text>
	local rest=$1 quoted='' chunk c code
	while :; do
		chunk=${rest%%[\\\"[:cntrl:]]*}
		quoted=$quoted$chunk
		[ "$chunk" = "$rest" ] && break
		rest=${rest#"$chunk"}
		c=${rest:0:1}
		rest=${rest:1}
		case $c in
		\\) quoted=$quoted"\\\\" ;;
		\") quoted=$quoted'\"' ;;
		$'\n') quoted=$quoted'\n' ;;
		$'\t') quoted=$quoted'\t' ;;
		$'\r') quoted=$quoted'\r' ;;
		*)
			printf -v code '\\u%04x' "'$c"
			quoted=$quoted$code
			;;
		esac
	done
	JSON_QUOTED="\"$quoted\""
}
JSON_QUOTED=''

# How each recognised host is answered (see `extract_command`). Claude Code, Codex and the Gemini
# CLI all document exit 2 as a block with stderr as the reason, and print nothing to allow.
# Antigravity documents only a JSON answer on stdout whose `decision` is required — `deny` "hard
# blocks execution", `allow` lets the call proceed to the next hook or the default policy, so it
# grants nothing a prompt would have asked — and documents no exit code at all, so it is answered
# on stdout with a zero exit, every time (AMH ledger row DD113).
hook_allow() { # hook_allow <host>
	[ "$1" = antigravity ] && printf '{"decision":"allow"}\n'
	exit 0
}
hook_deny() { # hook_deny <host>
	if [ "$1" = antigravity ]; then
		json_quote "$BLOCK_HEADING"$'\n\n'"$BLOCK_REASON"
		printf '{"decision":"deny","reason":%s}\n' "$JSON_QUOTED"
		exit 0
	fi
	printf '%s\n\n%s\n' "$BLOCK_HEADING" "$BLOCK_REASON" >&2
	exit 2
}

run_hook() {
	local payload cmd host tool checker=check_command
	HOOK_INVOCATION=1
	payload=$(cat) || exit 0
	cmd=$(extract_command "$payload")
	[ -n "$cmd" ] || exit 0 # malformed, unrecognised or non-shell payload: fail open, answer nothing
	host=${cmd%%$'\n'*}
	cmd=${cmd#*$'\n'}
	# The next line names the tool. A result with no line after it held no command at all — a
	# command of nothing but line ends loses them to the substitution above — and is not judged.
	case $cmd in *$'\n'*) ;; *) hook_allow "$host" ;; esac
	tool=${cmd%%$'\n'*}
	cmd=${cmd#*$'\n'}
	[ "$tool" = shell ] && tool=$(host_shell)
	[ "$tool" = PowerShell ] && checker=check_powershell_command
	[ -n "$cmd" ] || hook_allow "$host"
	"$checker" "$cmd" || hook_deny "$host"
	[ -n "$WARN_REASON" ] && printf 'WARNING from the AMH command guard.\n\n%s\n' "$WARN_REASON" >&2
	hook_allow "$host"
}

# --- pre-push rail (git-native, P13) ----------------------------------------
# Git feeds a pre-push hook one line per ref on stdin:
#   <local-ref> SP <local-sha> SP <remote-ref> SP <remote-sha>
# The remote sha is all-zeros when the branch is being CREATED, and the local sha is
# all-zeros when it is being DELETED. This rail guards the same publication invariants as the
# `--command` push rail — default-branch, force and deletion — but judged by OUTCOME rather
# than by flag. Neither rail checks the branch NAMESPACE; the two are still not identical:
# judging effect not flag, the single non-fast-forward test catches `--force`,
# `--force-with-lease` and a leading `+` refspec together, while a fast-forward `--force` the
# flag rail blocks is allowed here because no history is rewritten; and where the ancestry
# cannot be decided (a shallow clone's missing objects) the test fails OPEN, the direction
# every rail here fails. The prefix check is deliberately absent from BOTH (AMH ledger row
# DA022): the harness assigns branch names the repository does not name, so a prefix rail
# rejects every legitimately-assigned branch. This rail never had one; the command rail above
# carried one until it blocked a correctly assigned branch, which is what DA022 predicted.
is_zero_sha() { # true when the arg is non-empty and entirely '0' (git's null sha, any width)
	case $1 in "" | *[!0]*) return 1 ;; *) return 0 ;; esac
}

# Wrapped so the self-test can stub it: the real ancestry test needs commit objects a
# string-only self-test does not have, so P12's glue concern wants the wiring pinned apart
# from git's own behaviour. 0 = ancestor (fast-forward), 1 = not, 2 = undetermined.
prepush_is_ancestor() { # <maybe-ancestor> <descendant>
	git merge-base --is-ancestor "$1" "$2" 2>/dev/null
	case $? in 0) return 0 ;; 1) return 1 ;; *) return 2 ;; esac
}

prepush_verdict() { # <local-ref> <local-sha> <remote-ref> <remote-sha> -> 0 allow, 1 block
	local remote_ref=$3 local_sha=$2 remote_sha=$4
	case $remote_ref in
	"refs/heads/$DEFAULT_BRANCH" | "$DEFAULT_BRANCH")
		# Checked before the delete case, so this reason must fit a delete of the default
		# branch too — "targets", not "updates".
		BLOCK_REASON="This push targets \`$DEFAULT_BRANCH\` on the remote, which is denied (AMH P13). Push your session branch instead and let the owner merge via squash PR."
		return 1
		;;
	refs/tags/*)
		# Git hands this rail the RESOLVED ref, so unlike the command rail above it sees
		# `git push origin v1` as `refs/tags/v1` — the bare-name miss the flag rail has to
		# accept does not exist here. Checked before the delete case: deleting a published
		# tag is an owner step too.
		BLOCK_REASON="This push publishes or moves the tag \`$remote_ref\`. Release and tag actions are owner steps (AMH P13) — record the tag you want in the Owner queue rather than pushing it."
		return 1
		;;
	esac
	if is_zero_sha "$local_sha"; then
		BLOCK_REASON="This push DELETES the remote branch \`$remote_ref\`, which rewrites published history and is denied (AMH P7). Leave branch cleanup to the owner or the forge's post-merge pruning."
		return 1
	fi
	# A non-zero remote sha means the remote branch already exists; only then can a push be
	# a non-fast-forward. An undetermined result (missing objects, shallow clone) fails OPEN.
	if ! is_zero_sha "$remote_sha"; then
		prepush_is_ancestor "$remote_sha" "$local_sha"
		if [ $? -eq 1 ]; then
			BLOCK_REASON="This push to \`$remote_ref\` is not a fast-forward — it would overwrite commits the remote already has (a force / non-fast-forward push), and pushed checkpoints are immutable (AMH P7). If the branch diverged, merge the default branch in — never rewrite pushed history. A history rewrite is owner-executed and only for a leaked-credential incident."
			return 1
		fi
	fi
	return 0
}

run_prepush() {
	local local_ref local_sha remote_ref remote_sha
	# The trailing `_` absorbs any extra field so it is not folded into remote_sha.
	while read -r local_ref local_sha remote_ref remote_sha _; do
		# Fail OPEN on a malformed line (P13): a line missing any of the four fields was not
		# understood, and an unparsed line is not a licence to block the push.
		if [ -z "$local_ref" ] || [ -z "$local_sha" ] || [ -z "$remote_ref" ] || [ -z "$remote_sha" ]; then
			continue
		fi
		if ! prepush_verdict "$local_ref" "$local_sha" "$remote_ref" "$remote_sha"; then
			printf 'BLOCKED by the AMH pre-push rail.\n\n%s\n' "$BLOCK_REASON" >&2
			exit 2
		fi
	done
	exit 0
}

# --- self-test --------------------------------------------------------------
ST_FAILS=0
# The matrix splits across workers (AMH ledger row DD126). `run_self_test` starts ST_JOBS
# subshells, and each walks the WHOLE matrix: every helper that `self_test` calls directly opens
# with `st_mine || return 0`, which numbers the case and lets through only the cases whose number
# falls to this worker. So each worker counts every case and judges its share, and the counts are
# what the parent checks: the same total from every worker, and judged cases that add up to it.
# A helper called from inside another helper is part of its caller's case and is never counted.
# With ST_JOBS=1 every case falls to worker 0, which is the serial path as it always was.
# A new helper `self_test` calls must open with the same line; one that does not is judged by
# every worker and counted by none. The verdict-log fixture in the shipped suite catches that
# only for a helper that reaches `check_command`, `check_powershell_command` or `prepush_verdict`,
# by its duplicate verdicts; for any other helper no fixture does.
ST_JOBS=1
ST_WORKER=0
ST_IDX=0
ST_JUDGED=0
ST_IDXSUM=0
ST_SPLIT_DIR=''
ST_VERDICT_LOG=''
ST_PIDS=()
st_mine() {
	[ "${FUNCNAME[2]:-}" = self_test ] || return 0
	ST_IDX=$((ST_IDX + 1))
	[ $(( (ST_IDX - 1) % ST_JOBS )) -eq "$ST_WORKER" ] || return 1
	ST_JUDGED=$((ST_JUDGED + 1))
	ST_IDXSUM=$((ST_IDXSUM + ST_IDX))
}
# The end of `self_test`. A worker reports its counts to the parent and leaves the verdict to it;
# the serial path prints the verdict itself.
st_verdict() {
	if [ "$ST_JOBS" -gt 1 ]; then
		printf '%s %s %s %s\n' "$ST_IDX" "$ST_JUDGED" "$ST_FAILS" "$ST_IDXSUM" >"$ST_SPLIT_DIR/report.$ST_WORKER"
		return
	fi
	if [ "$ST_FAILS" -ne 0 ]; then
		printf 'command-guard.sh self-test: %d failure(s)\n' "$ST_FAILS" >&2
		return 1
	fi
	printf 'command-guard.sh self-test: ok\n'
}
# The worker count: AMH_JOBS when set, else the online core count, then `nproc`, then 1. A value
# that is not a positive integer runs the cases serially, and one above ST_JOBS_CAP runs that many
# workers; both say so on stderr. Never a line that opens `SKIP`: the ladder's rail rung reads
# one as a self-test that did not run, and these runs run every case.
ST_JOBS_CAP=64
st_jobs() {
	local want=${AMH_JOBS:-} n
	if [ -z "$want" ]; then
		n=$(getconf _NPROCESSORS_ONLN 2>/dev/null) || n=
		case $n in '' | *[!0-9]* | 0) n=$(nproc 2>/dev/null) || n= ;; esac
		case $n in '' | *[!0-9]* | 0) n=1 ;; esac
		[ ${#n} -le 4 ] && [ "$n" -le "$ST_JOBS_CAP" ] || n=$ST_JOBS_CAP
		ST_JOBS=$n
		return
	fi
	case $want in
	*[!0-9]*)
		printf "command-guard.sh self-test: AMH_JOBS='%s' is not a positive integer; running the cases serially\n" "$want" >&2
		ST_JOBS=1
		return
		;;
	esac
	n=$want
	while [ "${n#0}" != "$n" ]; do n=${n#0}; done
	if [ -z "$n" ]; then
		printf "command-guard.sh self-test: AMH_JOBS='%s' is not a positive integer; running the cases serially\n" "$want" >&2
		ST_JOBS=1
		return
	fi
	if [ ${#n} -gt 4 ] || [ "$n" -gt "$ST_JOBS_CAP" ]; then
		printf "command-guard.sh self-test: AMH_JOBS='%s' is above %s; running %s workers\n" "$want" "$ST_JOBS_CAP" "$ST_JOBS_CAP" >&2
		n=$ST_JOBS_CAP
	fi
	ST_JOBS=$n
}
# Test-only: with AMH_SELF_TEST_VERDICT_LOG naming a file, every verdict the three checkers return
# is written there, one line each, under the number of the case it was judged for, so the shipped
# suite can hold a serial run and a split one to the same verdicts case by case. A line is the
# case's number, the checker, its status and the reason or warning it gave, not the command: one
# case builds its command from the process id and `$RANDOM`, so no two runs judge the same text.
# The wrappers rename each checker and call it; the verdicts themselves are untouched.
st_log_verdicts() {
	local f
	for f in check_command check_powershell_command prepush_verdict; do
		eval "st_logged_$f$(declare -f "$f" | sed '1s/^[^ (]*//')"
		eval "$f() { st_logged_$f \"\$@\"; st_log_verdict $f \$?; }"
	done
}
st_log_verdict() { # st_log_verdict <checker> <status> -> returns <status>
	# Only what this verdict set: `prepush_verdict` never touches WARN_REASON, so on an allow it
	# still holds whatever the last case in THIS worker left there.
	local reason=''
	if [ "$2" -ne 0 ]; then
		reason=${BLOCK_REASON:-}
	elif [ "$1" != prepush_verdict ]; then
		reason=${WARN_REASON:-}
	fi
	reason=${reason//$'\n'/ <NL> }
	reason=${reason//$'\t'/ <TAB> }
	printf '%s\t%s\t%s\t%s\n' "$ST_IDX" "$1" "$2" "$reason" >>"$ST_VERDICT_LOG"
	return "$2"
}
st_split_cleanup() {
	local dir=$ST_SPLIT_DIR
	[ -n "$dir" ] || return 0
	rm -f -- "$dir"/out.* "$dir"/err.* "$dir"/report.* "$dir"/log.* "$dir"/machine.*
	rmdir -- "$dir" 2>/dev/null || :
}
st_split_interrupted() { # <exit status>
	kill ${ST_PIDS[@]+"${ST_PIDS[@]}"} 2>/dev/null
	wait 2>/dev/null
	st_split_cleanup
	exit "$1"
}
# One worker, run in the background, so in a subshell of its own: nothing it sets reaches the
# parent or another worker, and its verdict log is a file of its own.
st_worker() { # st_worker <number>
	trap - HUP INT TERM
	ST_WORKER=$1
	if [ -n "$ST_VERDICT_LOG" ]; then
		ST_VERDICT_LOG=$ST_SPLIT_DIR/log.$1
		: >"$ST_VERDICT_LOG"
	fi
	self_test
}
# `--self-test`. Serial when the count is 1 or no scratch directory can be made (AMH ledger row
# DD093: a sandbox can leave /tmp read-only); otherwise ST_JOBS workers, each one's stdout and
# stderr held in a file and replayed in worker order, and then the coverage check: a worker that
# exited non-zero, reported nothing or counted no case, a total that differs between workers, or
# judged cases that do not add up to every case exactly once fails the run, named, whatever the
# cases said.
run_self_test() {
	local dir w rc seen judged fails idxsum total='' sum=0 numsum=0 nfail=0 bad='' name
	ST_VERDICT_LOG=${AMH_SELF_TEST_VERDICT_LOG:-}
	if [ -n "$ST_VERDICT_LOG" ]; then
		: >"$ST_VERDICT_LOG" || return 1
		st_log_verdicts
	fi
	st_jobs
	if [ "$ST_JOBS" -le 1 ]; then
		self_test
		return
	fi
	if ! dir=$(mktemp -d "${TMPDIR:-/tmp}/amh-self-test-workers.XXXXXX" 2>/dev/null) || [ -z "$dir" ] || [ ! -d "$dir" ]; then
		printf 'command-guard.sh self-test: no scratch directory for %s workers could be made; running the cases serially\n' "$ST_JOBS" >&2
		ST_JOBS=1
		self_test
		return
	fi
	ST_SPLIT_DIR=$dir
	ST_PIDS=()
	trap 'st_split_interrupted 129' HUP
	trap 'st_split_interrupted 130' INT
	trap 'st_split_interrupted 143' TERM
	w=0
	while [ "$w" -lt "$ST_JOBS" ]; do
		st_worker "$w" >"$dir/out.$w" 2>"$dir/err.$w" &
		ST_PIDS[w]=$!
		w=$((w + 1))
	done
	w=0
	while [ "$w" -lt "$ST_JOBS" ]; do
		wait "${ST_PIDS[w]}"
		rc=$?
		cat -- "$dir/out.$w"
		cat -- "$dir/err.$w" >&2
		if [ "$rc" -ne 0 ]; then
			bad="$bad; worker $w exited with status $rc"
		# The file is tested first, since a failed `<` prints the shell's own error. Not
		# `! { read; } 2>/dev/null <file`: bash does not negate a compound command whose
		# redirection fails, so that form would keep the previous worker's counts.
		elif [ ! -f "$dir/report.$w" ] || ! read -r seen judged fails idxsum <"$dir/report.$w" ||
			case $seen$judged$fails$idxsum in '' | *[!0-9]*) true ;; *) false ;; esac; then
			bad="$bad; worker $w reported no counts"
		else
			# A total of 0 is a gate that counted nothing: zeros agree with zeros, so the sums
			# below would pass it.
			[ "$seen" -ne 0 ] || bad="$bad; worker $w counted no cases"
			if [ -z "$total" ]; then
				total=$seen
			elif [ "$seen" -ne "$total" ]; then
				bad="$bad; worker $w saw $seen cases where an earlier worker saw $total"
			fi
			sum=$((sum + judged))
			numsum=$((numsum + idxsum))
			nfail=$((nfail + fails))
		fi
		w=$((w + 1))
	done
	trap - HUP INT TERM
	ST_PIDS=()
	if [ -z "$bad" ]; then
		if [ "$sum" -ne "$total" ]; then
			bad="; the workers judged $sum of $total cases"
		elif [ "$numsum" -ne $((total * (total + 1) / 2)) ]; then
			bad="; the workers judged $total cases, but not each case exactly once"
		fi
	fi
	# Machine mode's no-state check runs in each worker over the cases that worker judged; the
	# names it found are counted here once each, as one serial run would count them.
	while IFS= read -r name; do
		printf 'SELF-TEST FAIL: machine mode wrote advisory state: %s\n' "$name" >&2
		nfail=$((nfail + 1))
	done < <(cat -- "$dir"/machine.* 2>/dev/null | sort -u)
	if [ -n "$ST_VERDICT_LOG" ]; then
		awk -F '\t' '{ n = $1 + 0; c[n]++; line[n, c[n]] = $0; if (n > max) max = n }
			END { for (i = 0; i <= max; i++) for (j = 1; j <= c[i]; j++) print line[i, j] }' \
			/dev/null "$dir"/log.* >"$ST_VERDICT_LOG" 2>/dev/null
	fi
	st_split_cleanup
	ST_SPLIT_DIR=''
	[ -z "$bad" ] || printf 'command-guard.sh self-test: coverage check FAILED across %s workers: %s\n' "$ST_JOBS" "${bad#; }" >&2
	if [ "$nfail" -ne 0 ]; then
		printf 'command-guard.sh self-test: %d failure(s)\n' "$nfail" >&2
		return 1
	fi
	[ -z "$bad" ] || return 1
	printf 'command-guard.sh self-test: ok\n'
}
# The checker the shared helpers call. `check_command` unless a fixture names another: the
# PowerShell fixtures run the same helpers through `check_powershell_command`, so a PowerShell
# verdict is held to exactly the assertions a bash one is.
st_check() {
	"${ST_CHECKER:-check_command}" "$@"
}

st_blocked() {
	st_mine || return 0
	if st_check "$1"; then
		printf 'SELF-TEST FAIL: should have been BLOCKED: %s\n' "$1" >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
}
st_allowed() {
	st_mine || return 0
	if ! st_check "$1"; then
		printf 'SELF-TEST FAIL: should have been ALLOWED: %s\n   reason given: %s\n' "$1" "$BLOCK_REASON" >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif [ -n "$WARN_REASON" ]; then
		printf 'SELF-TEST FAIL: should have been ALLOWED WITHOUT WARNING: %s\n   warning given: %s\n' "$1" "$WARN_REASON" >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
}
# st_machine <blocked|allowed> <bash|powershell> <command> [phrase a refusal must carry]
# Judges <command> in machine mode and restores the project mode on every path out. A refusal must
# carry the phrase, so a machine mode that blocked for the wrong reason — an advisory it should
# never fire — fails a case it would otherwise pass; an allowed case must also carry no warning.
st_machine() {
	st_mine || return 0
	local want=$1 shell=$2 cmd=$3 phrase=${4:-} checker=check_command rc
	[ "$shell" = powershell ] && checker=check_powershell_command
	MACHINE_MODE=1
	"$checker" "$cmd"
	rc=$?
	MACHINE_MODE=0
	if [ "$want" = blocked ]; then
		if [ "$rc" -eq 0 ]; then
			printf 'SELF-TEST FAIL: machine mode should have BLOCKED (%s): %s\n' "$shell" "$cmd" >&2
			ST_FAILS=$((ST_FAILS + 1))
		elif [ -n "$phrase" ] && [ "${BLOCK_REASON#*"$phrase"}" = "$BLOCK_REASON" ]; then
			printf 'SELF-TEST FAIL: machine mode blocked (%s) without naming %s: %s\n   reason given: %s\n' "$shell" "$phrase" "$cmd" "$BLOCK_REASON" >&2
			ST_FAILS=$((ST_FAILS + 1))
		fi
	elif [ "$rc" -ne 0 ]; then
		printf 'SELF-TEST FAIL: machine mode should have ALLOWED (%s): %s\n   reason given: %s\n' "$shell" "$cmd" "$BLOCK_REASON" >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif [ -n "$WARN_REASON" ]; then
		printf 'SELF-TEST FAIL: machine mode should have ALLOWED WITHOUT WARNING (%s): %s\n   warning given: %s\n' "$shell" "$cmd" "$WARN_REASON" >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
}
# Refused because a heredoc body never closes, and for that reason: a fixture that any other rail
# could refuse would not show the body was ever judged unclosed.
st_heredoc_open() { # st_heredoc_open <command>
	st_mine || return 0
	if st_check "$1"; then
		printf 'SELF-TEST FAIL: should have been BLOCKED as an unclosed heredoc: %s\n' "$1" >&2
		ST_FAILS=$((ST_FAILS + 1))
		return
	fi
	case $BLOCK_REASON in
	*'could not find the end of a heredoc'*) ;;
	*)
		printf 'SELF-TEST FAIL: blocked, but not as an unclosed heredoc: %s\n   reason given: %s\n' "$1" "$BLOCK_REASON" >&2
		ST_FAILS=$((ST_FAILS + 1))
		;;
	esac
}
# Refused, and NOT because a heredoc body never closes: the text after the body was judged. Where
# the unclosed-body rule would refuse the same text, `st_blocked` cannot tell the two apart.
st_body_judged() { # st_body_judged <command>
	st_mine || return 0
	if st_check "$1"; then
		printf 'SELF-TEST FAIL: should have been BLOCKED after its heredoc body: %s\n' "$1" >&2
		ST_FAILS=$((ST_FAILS + 1))
		return
	fi
	case $BLOCK_REASON in
	*'could not find the end of a heredoc'*)
		printf 'SELF-TEST FAIL: blocked as an unclosed heredoc, so the text after it went unjudged: %s\n' "$1" >&2
		ST_FAILS=$((ST_FAILS + 1))
		;;
	esac
}
st_prepush_blocked() { # <local-ref> <local-sha> <remote-ref> <remote-sha>
	st_mine || return 0
	if prepush_verdict "$1" "$2" "$3" "$4"; then
		printf 'SELF-TEST FAIL: pre-push should have been BLOCKED: %s %s %s %s\n' "$1" "$2" "$3" "$4" >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
}
st_prepush_allowed() { # <local-ref> <local-sha> <remote-ref> <remote-sha>
	st_mine || return 0
	if ! prepush_verdict "$1" "$2" "$3" "$4"; then
		printf 'SELF-TEST FAIL: pre-push should have been ALLOWED: %s %s %s %s\n   reason given: %s\n' "$1" "$2" "$3" "$4" "$BLOCK_REASON" >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
}
# Stub the ancestry seam to a fixed outcome so the fast-forward WIRING is pinned here without
# commit objects; the real `git merge-base` glue is exercised end-to-end in
# test-ladder-guards.sh (P12: glue a string-only fixture cannot see).
st_prepush_ff() { # <ff|nonff|undetermined> <block|allow> <l-ref> <l-sha> <r-ref> <r-sha>
	st_mine || return 0
	local mode=$1 expect=$2 saved
	saved=$(declare -f prepush_is_ancestor)
	case $mode in
	ff) prepush_is_ancestor() { return 0; } ;;
	nonff) prepush_is_ancestor() { return 1; } ;;
	undetermined) prepush_is_ancestor() { return 2; } ;;
	esac
	if [ "$expect" = block ]; then st_prepush_blocked "$3" "$4" "$5" "$6"; else st_prepush_allowed "$3" "$4" "$5" "$6"; fi
	eval "$saved"
}
st_parse_integration() { # st_parse_integration <parser to blind: words|segments>
	st_mine || return 0
	# The predicate fixtures above pin a truth table; this one pins the WIRING, which is
	# the part that actually changed. Blind one parser so it hands back an empty array for
	# a command that must never be allowed, and require the guard to deny it AND to say the
	# denial is its own defect. Against the pre-8.0.0 script the same blinding produced
	# exit 0 — the fixture fails where the behaviour is absent, which is what earns it.
	local saved rc
	case $1 in
	words)
		saved=$(declare -f split_words)
		split_words() { SPLIT_WORDS=(); }
		;;
	segments)
		saved=$(declare -f split_segments)
		split_segments() { SEGMENTS=(); }
		;;
	esac
	check_command 'git push --force origin main'
	rc=$?
	eval "$saved"
	if [ "$rc" -eq 0 ]; then
		printf 'SELF-TEST FAIL: a blinded %s parser ALLOWED a force push\n' "$1" >&2
		ST_FAILS=$((ST_FAILS + 1))
		return 0
	fi
	case $BLOCK_REASON in
	*'could not parse'*) ;;
	*)
		printf 'SELF-TEST FAIL: a blinded %s parser blocked without naming the guard defect: %s\n' "$1" "$BLOCK_REASON" >&2
		ST_FAILS=$((ST_FAILS + 1))
		;;
	esac
}
st_parse_sanity() { # st_parse_sanity <expect: defect|normal> <text> <count>
	st_mine || return 0
	local want=$1 text=$2 count=$3
	if parse_produced_nothing "$text" "$count"; then
		[ "$want" = defect ] && return 0
		printf 'SELF-TEST FAIL: parse sanity called a normal parse a defect: text=%s count=%s\n' "$text" "$count" >&2
	else
		[ "$want" = normal ] && return 0
		printf 'SELF-TEST FAIL: parse sanity missed a defect: text=%s count=%s\n' "$text" "$count" >&2
	fi
	ST_FAILS=$((ST_FAILS + 1))
}
st_interpreter_advisory_once() { # st_interpreter_advisory_once <cmd> [<call name it must report>]
	st_mine || return 0
	local cmd=$1 want=${2:-} state old_set old_state
	old_set=${INTERPRETER_ADVISORY_STATE+x}
	old_state=${INTERPRETER_ADVISORY_STATE:-}
	state=$(mktemp "${TMPDIR:-/tmp}/amh-interpreter-advisory-test.XXXXXX") || exit 1
	rm -f -- "$state"
	INTERPRETER_ADVISORY_STATE=$state
	if st_check "$cmd"; then
		printf 'SELF-TEST FAIL: should have had one-time interpreter-deletion advisory: %s\n' "$cmd" >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif [ -n "$want" ] && case $BLOCK_REASON in *"$want"*) false ;; *) true ;; esac; then
		printf 'SELF-TEST FAIL: interpreter advisory did not name %s: %s\n   reason given: %s\n' "$want" "$cmd" "$BLOCK_REASON" >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif ! st_check "$cmd"; then
		printf 'SELF-TEST FAIL: second interpreter attempt should have reached normal rails: %s\n   reason given: %s\n' "$cmd" "$BLOCK_REASON" >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
	rm -f -- "$state"
	if [ -n "$old_set" ]; then INTERPRETER_ADVISORY_STATE=$old_state; else unset INTERPRETER_ADVISORY_STATE; fi
}

# ONE state file across two different one-liners: the rail must rearm per command text, or the
# first harmless match in a session silences every deletion after it (AMH ledger row DB030's
# lesson, applied to this tier before it can repeat).
# The rearm key is a DIGEST, and this is the fixture that keeps it one. A `python3 -c` program
# is where a literal credential turns up, and the state file is world-readable, at a predictable
# path, outliving the session — so a key that were ever the command text again must fail here.
st_interpreter_signature_is_opaque() { # st_interpreter_signature_is_opaque <cmd> <string it must not contain>
	st_mine || return 0
	local cmd=$1 secret=$2 state old_set old_state
	old_set=${INTERPRETER_ADVISORY_STATE+x}
	old_state=${INTERPRETER_ADVISORY_STATE:-}
	state=$(mktemp "${TMPDIR:-/tmp}/amh-interpreter-opaque-test.XXXXXX") || exit 1
	rm -f -- "$state"
	INTERPRETER_ADVISORY_STATE=$state
	if check_command "$cmd"; then
		printf 'SELF-TEST FAIL: should have been advised: %s\n' "$cmd" >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif [ ! -s "$state" ]; then
		printf 'SELF-TEST FAIL: no signature recorded, so the rerun cannot clear: %s\n' "$cmd" >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif LC_ALL=C grep -qF -- "$secret" "$state" 2>/dev/null; then
		printf 'SELF-TEST FAIL: the advisory state file recorded command text verbatim\n' >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif [ "$(wc -l <"$state")" -ne 1 ]; then
		printf 'SELF-TEST FAIL: signature is not one line, so grep -qxF can never match it: %s\n' "$cmd" >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
	rm -f -- "$state"
	if [ -n "$old_set" ]; then INTERPRETER_ADVISORY_STATE=$old_state; else unset INTERPRETER_ADVISORY_STATE; fi
}

st_interpreter_rearms() { # st_interpreter_rearms <first> <second>
	st_mine || return 0
	local first=$1 second=$2 state old_set old_state
	old_set=${INTERPRETER_ADVISORY_STATE+x}
	old_state=${INTERPRETER_ADVISORY_STATE:-}
	state=$(mktemp "${TMPDIR:-/tmp}/amh-interpreter-rearm-test.XXXXXX") || exit 1
	rm -f -- "$state"
	INTERPRETER_ADVISORY_STATE=$state
	if check_command "$first"; then
		printf 'SELF-TEST FAIL: first interpreter deletion should have been advised: %s\n' "$first" >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif ! check_command "$first"; then
		printf 'SELF-TEST FAIL: rerunning the SAME one-liner should proceed: %s\n' "$first" >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif check_command "$second"; then
		printf 'SELF-TEST FAIL: a DIFFERENT interpreter deletion must be advised even after an earlier one cleared: %s (after %s)\n' "$second" "$first" >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
	rm -f -- "$state"
	if [ -n "$old_set" ]; then INTERPRETER_ADVISORY_STATE=$old_state; else unset INTERPRETER_ADVISORY_STATE; fi
}

st_dotenv_advisory_once() {
	st_mine || return 0
	local state old_set old_state
	old_set=${DOTENV_ADVISORY_STATE+x}
	old_state=${DOTENV_ADVISORY_STATE:-}
	state=$(mktemp "${TMPDIR:-/tmp}/amh-dotenv-advisory-test.XXXXXX") || exit 1
	rm -f -- "$state"
	DOTENV_ADVISORY_STATE=$state
	if check_command "$1"; then
		printf 'SELF-TEST FAIL: should have had one-time .env advisory: %s\n' "$1" >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif [ -z "$DOTENV_ADVISORY_REASON" ]; then
		printf 'SELF-TEST FAIL: .env advisory did not explain itself: %s\n' "$1" >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif ! check_command "$1"; then
		printf 'SELF-TEST FAIL: second .env advisory attempt should have reached normal rails: %s\n   reason given: %s\n' "$1" "$BLOCK_REASON" >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
	rm -f -- "$state"
	if [ -n "$old_set" ]; then
		DOTENV_ADVISORY_STATE=$old_state
	else
		unset DOTENV_ADVISORY_STATE
	fi
}

# The `.pem`/`.key` advisory needs BOTH directions fixtured, and each needs a state file of
# its own that has never fired. The negative direction is the load-bearing one: `Object.keys`
# is ordinary program text, and with a spent state file every fixture for it passes whatever
# the pattern says, which is exactly the fixture-that-cannot-fail shape.
st_keymaterial_advisory() { # st_keymaterial_advisory <expect: fires|silent> <command>
	st_mine || return 0
	local expect=$1 cmd=$2 state old_set old_state
	old_set=${KEYMATERIAL_ADVISORY_STATE+x}
	old_state=${KEYMATERIAL_ADVISORY_STATE:-}
	state=$(mktemp "${TMPDIR:-/tmp}/amh-keymaterial-advisory-test.XXXXXX") || exit 1
	rm -f -- "$state"
	KEYMATERIAL_ADVISORY_STATE=$state
	if [ "$expect" = fires ]; then
		if check_command "$cmd"; then
			printf 'SELF-TEST FAIL: should have had one-time key-material advisory: %s\n' "$cmd" >&2
			ST_FAILS=$((ST_FAILS + 1))
		elif [ -z "$KEYMATERIAL_ADVISORY_REASON" ]; then
			printf 'SELF-TEST FAIL: key-material advisory did not explain itself in its own voice: %s\n' "$cmd" >&2
			ST_FAILS=$((ST_FAILS + 1))
		elif ! check_command "$cmd"; then
			printf 'SELF-TEST FAIL: second key-material attempt should have reached normal rails: %s\n   reason given: %s\n' "$cmd" "$BLOCK_REASON" >&2
			ST_FAILS=$((ST_FAILS + 1))
		fi
	elif ! check_command "$cmd"; then
		printf 'SELF-TEST FAIL: should NOT have had a key-material advisory: %s\n   reason given: %s\n' "$cmd" "$BLOCK_REASON" >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
	rm -f -- "$state"
	if [ -n "$old_set" ]; then KEYMATERIAL_ADVISORY_STATE=$old_state; else unset KEYMATERIAL_ADVISORY_STATE; fi
}

# The hook-file tier, through whichever reader ST_CHECKER names, with its own unspent state.
# `fires` asks four things: advised, in this tier's own words, cleared by a rerun of the same
# command, and armed again for a different one (<other>, also a hook-file command).
st_hookfile_advisory() { # st_hookfile_advisory <expect: fires|silent> <command> [<other>]
	st_mine || return 0
	local expect=$1 cmd=$2 other=${3:-} state old_set old_state
	old_set=${HOOKFILE_ADVISORY_STATE+x}
	old_state=${HOOKFILE_ADVISORY_STATE:-}
	state=$(mktemp "${TMPDIR:-/tmp}/amh-hookfile-advisory-test.XXXXXX") || exit 1
	rm -f -- "$state"
	HOOKFILE_ADVISORY_STATE=$state
	if [ "$expect" = fires ]; then
		if st_check "$cmd"; then
			printf 'SELF-TEST FAIL: should have had the one-time hook-file advisory: %s\n' "$cmd" >&2
			ST_FAILS=$((ST_FAILS + 1))
		elif case $BLOCK_REASON in *'git pre-push hook'*) false ;; *) true ;; esac; then
			printf 'SELF-TEST FAIL: blocked, but not by the hook-file advisory: %s\n   reason given: %s\n' "$cmd" "$BLOCK_REASON" >&2
			ST_FAILS=$((ST_FAILS + 1))
		elif ! st_check "$cmd"; then
			printf 'SELF-TEST FAIL: rerunning the SAME hook-file command should proceed: %s\n   reason given: %s\n' "$cmd" "$BLOCK_REASON" >&2
			ST_FAILS=$((ST_FAILS + 1))
		elif [ -n "$other" ] && st_check "$other"; then
			printf 'SELF-TEST FAIL: a DIFFERENT hook-file command must be advised after an earlier one cleared: %s (after %s)\n' "$other" "$cmd" >&2
			ST_FAILS=$((ST_FAILS + 1))
		fi
	elif ! st_check "$cmd"; then
		printf 'SELF-TEST FAIL: should NOT have had the hook-file advisory: %s\n   reason given: %s\n' "$cmd" "$BLOCK_REASON" >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
	rm -f -- "$state"
	if [ -n "$old_set" ]; then HOOKFILE_ADVISORY_STATE=$old_state; else unset HOOKFILE_ADVISORY_STATE; fi
}

st_destructive_advisory_once() {
	st_mine || return 0
	local state old_set old_state
	old_set=${DESTRUCTIVE_ADVISORY_STATE+x}
	old_state=${DESTRUCTIVE_ADVISORY_STATE:-}
	state=$(mktemp "${TMPDIR:-/tmp}/amh-destructive-advisory-test.XXXXXX") || exit 1
	rm -f -- "$state"
	DESTRUCTIVE_ADVISORY_STATE=$state
	if st_check "$1"; then
		printf 'SELF-TEST FAIL: should have had one-time destructive advisory: %s\n' "$1" >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif [ -z "$ADVISORY_REASON" ]; then
		printf 'SELF-TEST FAIL: destructive advisory did not explain itself: %s\n' "$1" >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif ! st_check "$1"; then
		printf 'SELF-TEST FAIL: second destructive attempt should have reached normal rails: %s\n   reason given: %s\n' "$1" "$BLOCK_REASON" >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
	rm -f -- "$state"
	if [ -n "$old_set" ]; then DESTRUCTIVE_ADVISORY_STATE=$old_state; else unset DESTRUCTIVE_ADVISORY_STATE; fi
}

# The catastrophic list's fixture, and it asserts the OPPOSITE of the one above it: the same
# command twice against ONE state file, blocked both times. Two further checks, because the
# two-attempt half alone is passable by an implementation that keeps the promise by accident:
# the refusal must name the class of target it fired on (a permanent denial that does not say
# what it objected to teaches nothing and reads as a bug), and the state file must still be
# EMPTY afterwards. A version that blocked twice while recording a signature would pass the
# attempts and quietly rest "never clears" on a file the bootstrap deletes and a rerun writes.
st_destructive_never_clears() { # st_destructive_never_clears <cmd> <class phrase>
	st_mine || return 0
	local cmd=$1 want=$2 state old_set old_state
	old_set=${DESTRUCTIVE_ADVISORY_STATE+x}
	old_state=${DESTRUCTIVE_ADVISORY_STATE:-}
	state=$(mktemp "${TMPDIR:-/tmp}/amh-destructive-catastrophic-test.XXXXXX") || exit 1
	rm -f -- "$state"
	DESTRUCTIVE_ADVISORY_STATE=$state
	if st_check "$cmd"; then
		printf 'SELF-TEST FAIL: catastrophic target should have been blocked: %s\n' "$cmd" >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif case $BLOCK_REASON in *"$want"*) false ;; *) true ;; esac; then
		printf 'SELF-TEST FAIL: catastrophic refusal did not name %s: %s\n   reason given: %s\n' "$want" "$cmd" "$BLOCK_REASON" >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif st_check "$cmd"; then
		printf 'SELF-TEST FAIL: catastrophic target must NOT clear on a rerun: %s\n' "$cmd" >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif [ -s "$state" ]; then
		printf 'SELF-TEST FAIL: catastrophic target consumed a rearm signature, so the denial rests on a state file: %s\n' "$cmd" >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
	rm -f -- "$state"
	if [ -n "$old_set" ]; then DESTRUCTIVE_ADVISORY_STATE=$old_state; else unset DESTRUCTIVE_ADVISORY_STATE; fi
}

# The rearm fixture, and the load-bearing one for this rail: ONE state file across both
# commands, so it fails if a spent advisory covers a deletion aimed somewhere new. Without
# it, "fires once per target" is a claim in a comment.
st_destructive_rearms_per_target() { # st_destructive_rearms_per_target <first> <second>
	st_mine || return 0
	local first=$1 second=$2 state old_set old_state
	old_set=${DESTRUCTIVE_ADVISORY_STATE+x}
	old_state=${DESTRUCTIVE_ADVISORY_STATE:-}
	state=$(mktemp "${TMPDIR:-/tmp}/amh-destructive-rearm-test.XXXXXX") || exit 1
	rm -f -- "$state"
	DESTRUCTIVE_ADVISORY_STATE=$state
	if st_check "$first"; then
		printf 'SELF-TEST FAIL: first deletion should have been advised: %s\n' "$first" >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif ! st_check "$first"; then
		printf 'SELF-TEST FAIL: rerunning the SAME deletion should proceed: %s\n   reason given: %s\n' "$first" "$BLOCK_REASON" >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif st_check "$second"; then
		printf 'SELF-TEST FAIL: a deletion aimed at a NEW target must be advised even after an earlier one was cleared: %s (after %s)\n' "$second" "$first" >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
	rm -f -- "$state"
	if [ -n "$old_set" ]; then DESTRUCTIVE_ADVISORY_STATE=$old_state; else unset DESTRUCTIVE_ADVISORY_STATE; fi
}

# Sorting is semantic, not cosmetic: the same target SET in a different operand order is
# the same deletion and must consume the same advisory. Without this direction, the rearm
# fixtures prove only that different sets differ; a no-op or order-sensitive "sort" passes.
st_destructive_same_target_set() { # <first spelling> <same targets, different order>
	st_mine || return 0
	local first=$1 second=$2 state old_set old_state
	old_set=${DESTRUCTIVE_ADVISORY_STATE+x}
	old_state=${DESTRUCTIVE_ADVISORY_STATE:-}
	state=$(mktemp "${TMPDIR:-/tmp}/amh-destructive-same-set-test.XXXXXX") || exit 1
	rm -f -- "$state"
	DESTRUCTIVE_ADVISORY_STATE=$state
	if check_command "$first"; then
		printf 'SELF-TEST FAIL: first deletion should have been advised: %s\n' "$first" >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif ! check_command "$second"; then
		printf 'SELF-TEST FAIL: the same target set in a different order should proceed: %s (after %s)\n' "$second" "$first" >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
	rm -f -- "$state"
	if [ -n "$old_set" ]; then DESTRUCTIVE_ADVISORY_STATE=$old_state; else unset DESTRUCTIVE_ADVISORY_STATE; fi
}

# The report is the only OBSERVED thing this rail can say about compliance, so pin both
# halves: an advisory that was re-attempted must NOT be listed, and one that was abandoned
# must be. A report that lists everything is as useless as one that lists nothing, and both
# pass a fixture that only counts lines.
st_advisory_report() { # st_advisory_report <abandoned cmd> <resumed cmd>
	st_mine || return 0
	local abandoned=$1 resumed=$2 state old_set old_state out
	old_set=${DESTRUCTIVE_ADVISORY_STATE+x}
	old_state=${DESTRUCTIVE_ADVISORY_STATE:-}
	state=$(mktemp "${TMPDIR:-/tmp}/amh-destructive-report-test.XXXXXX") || exit 1
	rm -f -- "$state"
	DESTRUCTIVE_ADVISORY_STATE=$state
	local old_hook=$HOOK_INVOCATION
	HOOK_INVOCATION=1                        # the marker is hook-path only; see run_hook
	check_command "$abandoned" || :          # advised, never re-attempted
	check_command "$resumed" || :            # advised...
	check_command "$resumed" || :            # ...and re-attempted
	HOOK_INVOCATION=$old_hook
	out=$(advisory_report)
	case $out in
	*"${abandoned#rm -rf }"*) ;;
	*)
		printf 'SELF-TEST FAIL: the report omitted an abandoned advisory: %s\n   report: %s\n' "$abandoned" "$out" >&2
		ST_FAILS=$((ST_FAILS + 1))
		;;
	esac
	case $out in
	*"${resumed#rm -rf }"*)
		printf 'SELF-TEST FAIL: the report listed a re-attempted advisory: %s\n   report: %s\n' "$resumed" "$out" >&2
		ST_FAILS=$((ST_FAILS + 1))
		;;
	esac
	rm -f -- "$state" "$state.resumed"
	if [ -n "$old_set" ]; then DESTRUCTIVE_ADVISORY_STATE=$old_state; else unset DESTRUCTIVE_ADVISORY_STATE; fi
}

# The advisory's TEXT is the whole intervention for this rail — nothing downstream consumes
# it, so a silently emptied sentence would cost nothing mechanically and everything in
# practice. Pin the clause that names the failure mode.
st_destructive_reason_names() { # st_destructive_reason_names <substring> <command>
	st_mine || return 0
	local want=$1 cmd=$2 state old_set old_state
	old_set=${DESTRUCTIVE_ADVISORY_STATE+x}
	old_state=${DESTRUCTIVE_ADVISORY_STATE:-}
	state=$(mktemp "${TMPDIR:-/tmp}/amh-destructive-reason-test.XXXXXX") || exit 1
	rm -f -- "$state"
	DESTRUCTIVE_ADVISORY_STATE=$state
	if st_check "$cmd"; then
		printf 'SELF-TEST FAIL: should have been advised: %s\n' "$cmd" >&2
		ST_FAILS=$((ST_FAILS + 1))
	else
		case $ADVISORY_REASON in
		*"$want"*) ;;
		*)
			printf 'SELF-TEST FAIL: destructive advisory did not mention %s: %s\n   reason given: %s\n' "$want" "$cmd" "$ADVISORY_REASON" >&2
			ST_FAILS=$((ST_FAILS + 1))
			;;
		esac
	fi
	rm -f -- "$state"
	if [ -n "$old_set" ]; then DESTRUCTIVE_ADVISORY_STATE=$old_state; else unset DESTRUCTIVE_ADVISORY_STATE; fi
}

# With no digest the interpreter and hook-file tiers have no key either, and went silent instead of
# re-firing. <how> is `fail` for no digest tool, `empty` for one whose pipeline printed nothing and
# exited 0. The same state file serves both tiers because a command only ever reaches one of them.
st_tier_unkeyable() { # st_tier_unkeyable <fail|empty> <command>
	st_mine || return 0
	local how=$1 cmd=$2 state saved n old_i_set old_i old_h_set old_h st_digest_how=$1
	saved=$(declare -f interpreter_signature)
	# Prints nothing either way, and succeeds only for `empty`. Reached through the name, by the code
	# under test; shellcheck calls that SC2317 before its 0.11 and SC2329 from then on, so both.
	# shellcheck disable=SC2317,SC2329
	interpreter_signature() { [ "$st_digest_how" = empty ]; }
	old_i_set=${INTERPRETER_ADVISORY_STATE+x}
	old_i=${INTERPRETER_ADVISORY_STATE:-}
	old_h_set=${HOOKFILE_ADVISORY_STATE+x}
	old_h=${HOOKFILE_ADVISORY_STATE:-}
	state=$(mktemp "${TMPDIR:-/tmp}/amh-tier-unkeyable-test.XXXXXX") || exit 1
	rm -f -- "$state"
	INTERPRETER_ADVISORY_STATE=$state
	HOOKFILE_ADVISORY_STATE=$state
	for n in 1 2; do
		if st_check "$cmd"; then
			printf 'SELF-TEST FAIL: with no digest (%s) this advisory must fire on every attempt (attempt %s): %s\n' "$how" "$n" "$cmd" >&2
			ST_FAILS=$((ST_FAILS + 1))
		else
			case $BLOCK_REASON in
			*'No digest tool'*) ;;
			*)
				printf 'SELF-TEST FAIL: an unkeyable advisory did not say why it re-fires: %s\n   reason given: %s\n' "$cmd" "$BLOCK_REASON" >&2
				ST_FAILS=$((ST_FAILS + 1))
				;;
			esac
		fi
	done
	if [ -s "$state" ]; then
		printf 'SELF-TEST FAIL: with no digest (%s) a signature was recorded anyway: %s\n' "$how" "$cmd" >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
	rm -f -- "$state"
	eval "$saved"
	if [ -n "$old_i_set" ]; then INTERPRETER_ADVISORY_STATE=$old_i; else unset INTERPRETER_ADVISORY_STATE; fi
	if [ -n "$old_h_set" ]; then HOOKFILE_ADVISORY_STATE=$old_h; else unset HOOKFILE_ADVISORY_STATE; fi
}

# A marker the guard cannot write must FIRE the advisory on every attempt and say why; it used to
# pass the command with nothing said (AMH ledger rows DD096, DD097). The marker is pointed into a
# directory that does not exist, so the write fails for the reason a read-only /tmp gives it.
# <var> names the tier's state override; `subagent` is driven through `needs_one_time_advisory`,
# as its own fixtures are, since no command text reaches that tier.
st_tier_unrecorded() { # st_tier_unrecorded <STATE_VAR> <command>
	st_mine || return 0
	local var=$1 cmd=$2 dir old_set old_state n fired reason
	dir=$(mktemp -d "${TMPDIR:-/tmp}/amh-unrecorded-test.XXXXXX") || exit 1
	old_set=$(eval "printf '%s' \"\${$var+x}\"")
	old_state=$(eval "printf '%s' \"\${$var:-}\"")
	printf -v "$var" '%s' "$dir/missing/marker"
	for n in 1 2; do
		if [ "$var" = SUBAGENT_ADVISORY_STATE ]; then
			ADVISORY_REASON=''
			if needs_one_time_advisory subagent ''; then fired=1; else fired=0; fi
			reason=$ADVISORY_REASON
		else
			if st_check "$cmd"; then fired=0; else fired=1; fi
			reason=$BLOCK_REASON
		fi
		if [ "$fired" -eq 0 ]; then
			printf 'SELF-TEST FAIL: with its marker unwritable (%s) this advisory must fire on every attempt (attempt %s): %s\n' "$var" "$n" "$cmd" >&2
			ST_FAILS=$((ST_FAILS + 1))
		else
			case $reason in
			*'could not write the marker'*) ;;
			*)
				printf 'SELF-TEST FAIL: an advisory with an unwritable marker did not say why it re-fires (%s): %s\n   reason given: %s\n' "$var" "$cmd" "$reason" >&2
				ST_FAILS=$((ST_FAILS + 1))
				;;
			esac
		fi
	done
	rmdir -- "$dir" 2>/dev/null || :
	if [ -n "$old_set" ]; then printf -v "$var" '%s' "$old_state"; else unset "$var"; fi
}

# The subagent tier's marker is CLEARED to let a spawn through, so the write that can fail there
# is the removal: an outstanding marker that will not go must fire, not pass every later spawn
# (AMH ledger row DD097). A non-empty directory in the marker's place makes `rm -f` fail on
# every host and for every user, root included, where a read-only directory would not.
st_subagent_uncleared() {
	st_mine || return 0
	local dir old_set old_state n
	dir=$(mktemp -d "${TMPDIR:-/tmp}/amh-uncleared-test.XXXXXX") || exit 1
	mkdir -p -- "$dir/marker/keep" || exit 1
	old_set=${SUBAGENT_ADVISORY_STATE+x}
	old_state=${SUBAGENT_ADVISORY_STATE:-}
	SUBAGENT_ADVISORY_STATE=$dir/marker
	for n in 1 2; do
		ADVISORY_REASON=''
		if ! needs_one_time_advisory subagent ''; then
			printf 'SELF-TEST FAIL: an outstanding subagent marker that cannot be cleared let the spawn pass (attempt %s)\n' "$n" >&2
			ST_FAILS=$((ST_FAILS + 1))
		else
			case $ADVISORY_REASON in
			*'could not write the marker'*) ;;
			*)
				printf 'SELF-TEST FAIL: an uncleared subagent marker fired without saying why (attempt %s)\n' "$n" >&2
				ST_FAILS=$((ST_FAILS + 1))
				;;
			esac
		fi
	done
	rmdir -- "$dir/marker/keep" "$dir/marker" "$dir" 2>/dev/null || :
	if [ -n "$old_set" ]; then SUBAGENT_ADVISORY_STATE=$old_state; else unset SUBAGENT_ADVISORY_STATE; fi
}

# With no digest tool an `xargs` deletion has no key, so it must be advised on EVERY attempt and
# say why. The digest function is replaced for the duration, not the PATH, because a self-test
# cannot assume which tools a host's PATH holds or where.
st_destructive_xargs_unkeyable() { # st_destructive_xargs_unkeyable <command>
	st_mine || return 0
	local cmd=$1 state old_set old_state saved n
	saved=$(declare -f interpreter_signature)
	interpreter_signature() { return 1; }
	old_set=${DESTRUCTIVE_ADVISORY_STATE+x}
	old_state=${DESTRUCTIVE_ADVISORY_STATE:-}
	state=$(mktemp "${TMPDIR:-/tmp}/amh-destructive-unkeyable-test.XXXXXX") || exit 1
	rm -f -- "$state"
	DESTRUCTIVE_ADVISORY_STATE=$state
	for n in 1 2; do
		if st_check "$cmd"; then
			printf 'SELF-TEST FAIL: an xargs deletion with no digest must be advised on every attempt (attempt %s): %s\n' "$n" "$cmd" >&2
			ST_FAILS=$((ST_FAILS + 1))
		else
			case $ADVISORY_REASON in
			*'No digest tool'*) ;;
			*)
				printf 'SELF-TEST FAIL: an unkeyable xargs advisory did not say why it re-fires: %s\n' "$cmd" >&2
				ST_FAILS=$((ST_FAILS + 1))
				;;
			esac
		fi
	done
	rm -f -- "$state"
	eval "$saved"
	if [ -n "$old_set" ]; then DESTRUCTIVE_ADVISORY_STATE=$old_state; else unset DESTRUCTIVE_ADVISORY_STATE; fi
}

# The negative direction for the strongest paragraph. Without it, widening the ROOTISH test
# to anything starting with `$` passes every fixture while telling an agent to check a
# variable that does not exist — a rail is not allowed to be confidently wrong.
st_destructive_reason_lacks() { # st_destructive_reason_lacks <substring> <command>
	st_mine || return 0
	local unwanted=$1 cmd=$2 state old_set old_state
	old_set=${DESTRUCTIVE_ADVISORY_STATE+x}
	old_state=${DESTRUCTIVE_ADVISORY_STATE:-}
	state=$(mktemp "${TMPDIR:-/tmp}/amh-destructive-lacks-test.XXXXXX") || exit 1
	rm -f -- "$state"
	DESTRUCTIVE_ADVISORY_STATE=$state
	if st_check "$cmd"; then
		printf 'SELF-TEST FAIL: should have been advised: %s\n' "$cmd" >&2
		ST_FAILS=$((ST_FAILS + 1))
	else
		case $ADVISORY_REASON in
		*"$unwanted"*)
			printf 'SELF-TEST FAIL: destructive advisory should NOT have claimed %s: %s\n   reason given: %s\n' "$unwanted" "$cmd" "$ADVISORY_REASON" >&2
			ST_FAILS=$((ST_FAILS + 1))
			;;
		esac
	fi
	rm -f -- "$state"
	if [ -n "$old_set" ]; then DESTRUCTIVE_ADVISORY_STATE=$old_state; else unset DESTRUCTIVE_ADVISORY_STATE; fi
}

# The one fixture in this suite whose subject is what the guard WRITES DOWN rather than what it
# decides. A data-plane command can carry a live password in a `--db-url`, and the signature is
# persisted to a state file and printed by `--advisory-report`, so recording an operand value
# here would disclose it twice — the hard boundary this whole script exists to serve, defeated
# by the rail's own bookkeeping.
#
# The value is CONSTRUCTED AT RUNTIME. A realistic-looking password stored in this file would be
# a secret-shaped literal in the repository, which is the AMH ledger row D004 class: the fixture
# would then trip the very scanners it sits beside.
st_dataplane_signature_omits_value() {
	st_mine || return 0
	local state old_set old_state secret cmd sig recorded url
	old_set=${DESTRUCTIVE_ADVISORY_STATE+x}
	old_state=${DESTRUCTIVE_ADVISORY_STATE:-}
	state=$(mktemp "${TMPDIR:-/tmp}/amh-dataplane-signature-test.XXXXXX") || exit 1
	rm -f -- "$state"
	DESTRUCTIVE_ADVISORY_STATE=$state
	secret="pw$$-${RANDOM:-0}-omitme"
	# Assembled in pieces so no LITERAL in this file is credential-shaped. The repository's
	# secret-shape scan anchors on a scheme, a userinfo pair and the `@` that closes it, and it
	# is right to — this comment cannot spell the shape out either. A fixture that
	# stores that shape whole is the thing it is scanning for, whatever the password expands
	# from. `scripts/redact.sh`'s own fixtures are built the same way.
	local at='@'
	url="postgresql://appuser:$secret${at}db.example.internal:5432/app"
	# ALL SIX arms that can see a value — the count is written here on purpose, because the
	# first version of this fixture exercised exactly one of three. A review pass deleted the
	# `--db-url=*` arm and the bare-operand redaction in turn, and the whole suite stayed green
	# while each mutant wrote a live password into the state file that `--advisory-report`
	# prints. A property this rail's ledger row and changelog both headline as guaranteed
	# cannot be pinned by a fixture that passes against most of the ways to break it. The list
	# grew with the arms: every kind that calls `data_plane_flags` belongs here, and the
	# `--shadow-database-url` pair are the ones whose value is a connection string by
	# definition — the reported incident IS a production URL passed to that flag.
	for cmd in \
		"supabase db reset --db-url $url" \
		"supabase db reset --db-url=$url" \
		"dropdb $url" \
		"prisma migrate diff --shadow-database-url $url" \
		"prisma migrate diff --shadow-database-url=$url" \
		"drizzle-kit push $url" \
		"npm run db:push $url"; do
		rm -f -- "$state"
		if check_command "$cmd"; then
			printf 'SELF-TEST FAIL: a data-plane command with a connection string should have been advised\n' >&2
			ST_FAILS=$((ST_FAILS + 1))
			continue
		fi
		sig=$(destructive_signature)
		recorded=$(cat -- "$state" 2>/dev/null) || recorded=''
		# Neither the failure message nor anything else here echoes the command: a fixture
		# that prints the value it is checking for is the diagnostic-leakage class.
		case $sig$recorded in
		*"$secret"*)
			printf 'SELF-TEST FAIL: the destructive signature recorded a connection-string value\n' >&2
			ST_FAILS=$((ST_FAILS + 1))
			;;
		esac
		# The presence half. Without it the check above passes over a signature that recorded
		# nothing at all — including one from a rail that stopped firing.
		case $sig in
		*supabase-db-reset* | *dropdb* | *prisma-migrate-shadow-db* | *drizzle-kit-push* | *package-script-*) ;;
		*)
			printf 'SELF-TEST FAIL: the data-plane signature did not name the command kind\n' >&2
			ST_FAILS=$((ST_FAILS + 1))
			;;
		esac
	done
	# ...and the flag NAME survives, which is what makes `--db-url X` distinguishable from a
	# bare reset without making it distinguishable from `--db-url Y`. Both spellings.
	rm -f -- "$state"
	check_command "supabase db reset --db-url $url" || :
	sig=$(destructive_signature)
	case $sig in
	*'--db-url:given'*) ;;
	*)
		printf 'SELF-TEST FAIL: the data-plane signature dropped the target flag name\n' >&2
		ST_FAILS=$((ST_FAILS + 1))
		;;
	esac
	rm -f -- "$state"
	check_command "supabase db reset --db-url=$url" || :
	sig=$(destructive_signature)
	case $sig in
	*'--db-url:given'*) ;;
	*)
		printf 'SELF-TEST FAIL: the data-plane signature dropped the target flag name from the = spelling\n' >&2
		ST_FAILS=$((ST_FAILS + 1))
		;;
	esac
	# The flag NAME for the arm added with the prisma shadow-database shape, both spellings.
	# Without these the whole entry could be dropped from the redaction list with the suite
	# green, because these two arms pass `record_bare=0` and the value would be discarded by a
	# different route — the fixture would be asserting a property no longer held where it says.
	for cmd in \
		"prisma migrate diff --shadow-database-url $url" \
		"prisma migrate diff --shadow-database-url=$url"; do
		rm -f -- "$state"
		check_command "$cmd" || :
		sig=$(destructive_signature)
		case $sig in
		*'--shadow-database-url:given'*) ;;
		*)
			printf 'SELF-TEST FAIL: the data-plane signature dropped the shadow-database flag name\n' >&2
			ST_FAILS=$((ST_FAILS + 1))
			;;
		esac
	done
	# The two arms whose operand is neither a flag nor a URL: a plain database or script
	# argument must not reach the signature either, which is the `record_bare=0` half of
	# the tier's "no operand VALUE is ever recorded" rule and the half a connection-string fixture
	# cannot see, because the redaction catches a URL whichever way that switch is set.
	for cmd in \
		"npm run db:push scratchdbname" \
		"drizzle-kit push scratchdbname"; do
		rm -f -- "$state"
		check_command "$cmd" || :
		sig=$(destructive_signature)
		recorded=$(cat -- "$state" 2>/dev/null) || recorded=''
		case $sig$recorded in
		*scratchdbname*)
			printf 'SELF-TEST FAIL: a bare operand reached the signature of a script-name or drizzle command\n' >&2
			ST_FAILS=$((ST_FAILS + 1))
			;;
		esac
	done
	# The bare connection string keeps its redaction marker rather than vanishing: a target
	# that disappears entirely collides with a bare `dropdb` on one signature.
	rm -f -- "$state"
	check_command "dropdb $url" || :
	sig=$(destructive_signature)
	case $sig in
	*'target:redacted'*) ;;
	*)
		printf 'SELF-TEST FAIL: a redacted bare target left no marker in the signature\n' >&2
		ST_FAILS=$((ST_FAILS + 1))
		;;
	esac
	rm -f -- "$state"
	if [ -n "$old_set" ]; then DESTRUCTIVE_ADVISORY_STATE=$old_state; else unset DESTRUCTIVE_ADVISORY_STATE; fi
}

# The subagent rail's fixtures. It takes no command, so it needs its own helpers rather than
# the command-shaped ones above: what is asserted is that the FIRST spawn is advised and the
# second is not, which is the whole contract.
st_subagent_advisory_once() {
	st_mine || return 0
	local state old_set old_state
	old_set=${SUBAGENT_ADVISORY_STATE+x}
	old_state=${SUBAGENT_ADVISORY_STATE:-}
	state=$(mktemp "${TMPDIR:-/tmp}/amh-subagent-advisory-test.XXXXXX") || exit 1
	rm -f -- "$state"
	SUBAGENT_ADVISORY_STATE=$state
	# Three directions, and the third is the one AMH ledger row DC004 forced. The rerun of a spawn must
	# proceed, or the rail blocks the reviewer the rule-review protocol mandates. But the NEXT
	# spawn must be advised again, or the rail is spent at exactly the moment the guarded
	# failure — a burst — happens. And the spawn that proceeded must leave a line, or the
	# sidestep is invisible.
	local old_hook=$HOOK_INVOCATION
	HOOK_INVOCATION=1
	if ! needs_one_time_advisory subagent ''; then
		printf 'SELF-TEST FAIL: the first subagent spawn should have been advised\n' >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif needs_one_time_advisory subagent ''; then
		printf 'SELF-TEST FAIL: rerunning the SAME spawn should proceed — otherwise the rail blocks the mandated blocking reviewer\n' >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif ! needs_one_time_advisory subagent ''; then
		printf 'SELF-TEST FAIL: a LATER spawn must be advised too; a per-session one-shot is spent exactly when a burst happens\n' >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif [ ! -s "$state.resumed" ]; then
		printf 'SELF-TEST FAIL: a spawn that proceeded left no trace; the sidestep must be visible\n' >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
	HOOK_INVOCATION=$old_hook
	rm -f -- "$state.resumed"
	rm -f -- "$state"
	if [ -n "$old_set" ]; then SUBAGENT_ADVISORY_STATE=$old_state; else unset SUBAGENT_ADVISORY_STATE; fi
}

st_subagent_reason_names() { # st_subagent_reason_names <substring>
	st_mine || return 0
	local want=$1 state old_set old_state
	old_set=${SUBAGENT_ADVISORY_STATE+x}
	old_state=${SUBAGENT_ADVISORY_STATE:-}
	state=$(mktemp "${TMPDIR:-/tmp}/amh-subagent-reason-test.XXXXXX") || exit 1
	rm -f -- "$state"
	SUBAGENT_ADVISORY_STATE=$state
	if needs_one_time_advisory subagent ''; then
		case $ADVISORY_REASON in
		*"$want"*) ;;
		*)
			printf 'SELF-TEST FAIL: subagent advisory did not mention %s\n   reason given: %s\n' "$want" "$ADVISORY_REASON" >&2
			ST_FAILS=$((ST_FAILS + 1))
			;;
		esac
	else
		printf 'SELF-TEST FAIL: should have been advised: subagent spawn\n' >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
	rm -f -- "$state"
	if [ -n "$old_set" ]; then SUBAGENT_ADVISORY_STATE=$old_state; else unset SUBAGENT_ADVISORY_STATE; fi
}

st_subagent_reason_lacks() { # st_subagent_reason_lacks <substring>
	st_mine || return 0
	local unwanted=$1 state old_set old_state
	old_set=${SUBAGENT_ADVISORY_STATE+x}
	old_state=${SUBAGENT_ADVISORY_STATE:-}
	state=$(mktemp "${TMPDIR:-/tmp}/amh-subagent-lacks-test.XXXXXX") || exit 1
	rm -f -- "$state"
	SUBAGENT_ADVISORY_STATE=$state
	if needs_one_time_advisory subagent ''; then
		case $ADVISORY_REASON in
		*"$unwanted"*)
			printf 'SELF-TEST FAIL: subagent advisory claimed a check it cannot perform: %s\n   reason given: %s\n' "$unwanted" "$ADVISORY_REASON" >&2
			ST_FAILS=$((ST_FAILS + 1))
			;;
		esac
	else
		printf 'SELF-TEST FAIL: should have been advised: subagent spawn\n' >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
	rm -f -- "$state"
	if [ -n "$old_set" ]; then SUBAGENT_ADVISORY_STATE=$old_state; else unset SUBAGENT_ADVISORY_STATE; fi
}

st_warn_allowed() {
	st_mine || return 0
	if ! check_command "$1"; then
		printf 'SELF-TEST FAIL: should have been ALLOWED WITH WARNING: %s\n   reason given: %s\n' "$1" "$BLOCK_REASON" >&2
		ST_FAILS=$((ST_FAILS + 1))
	elif [ -z "$WARN_REASON" ]; then
		printf 'SELF-TEST FAIL: should have WARNED: %s\n' "$1" >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
}

# A case of its own, so a split run checks it once rather than once per worker.
st_json_quote() { # st_json_quote <text> <the JSON string literal it must come out as>
	st_mine || return 0
	json_quote "$1"
	if [ "$JSON_QUOTED" != "$2" ]; then
		printf 'SELF-TEST FAIL: json_quote produced %s\n' "$JSON_QUOTED" >&2
		ST_FAILS=$((ST_FAILS + 1))
	fi
}

# shellcheck disable=SC2016  # every fixture below is command TEXT to be judged, not
# text to be evaluated: single quotes are what stop `$GITHUB_TOKEN` expanding in this
# shell, and expanding it would test nothing. Scoped to this function on purpose.
self_test() {
	local old_dotenv_advisory_state_set=${DOTENV_ADVISORY_STATE+x}
	local old_dotenv_advisory_state=${DOTENV_ADVISORY_STATE:-}
	local self_dotenv_advisory_state
	# PRE-SPENT, for the reason spelled out at the key-material block below. It was NOT, and
	# `st_blocked 'cat .env'` was the fixture that showed the cost: it is the first
	# `.env`-bearing case in the matrix, so it blocked on the advisory and passed even with
	# `names_env_file` neutered — a fixture for the oldest secret-file rail in the script that
	# could not fail. Neutering that predicate now fails it along with 27 others.
	self_dotenv_advisory_state=$(mktemp "${TMPDIR:-/tmp}/amh-dotenv-advisory-self-test.XXXXXX") || exit 1
	DOTENV_ADVISORY_STATE=$self_dotenv_advisory_state
	# PRE-SPENT, unlike the two below, and the difference is deliberate. The advisory fires on
	# any command text naming `.pem` or `.key`, so an unspent state here would make the FIRST
	# such fixture — blocked or allowed — return the advisory instead of the verdict under
	# test, and every fixture after it would be testing a rail the advisory had already
	# short-circuited. `st_keymaterial_advisory` brings its own unspent file for the two
	# fixtures that are about the advisory itself.
	local old_keymaterial_advisory_state_set=${KEYMATERIAL_ADVISORY_STATE+x}
	local old_keymaterial_advisory_state=${KEYMATERIAL_ADVISORY_STATE:-}
	local self_keymaterial_advisory_state
	self_keymaterial_advisory_state=$(mktemp "${TMPDIR:-/tmp}/amh-keymaterial-advisory-self-test.XXXXXX") || exit 1
	KEYMATERIAL_ADVISORY_STATE=$self_keymaterial_advisory_state
	local old_destructive_advisory_state_set=${DESTRUCTIVE_ADVISORY_STATE+x}
	local old_destructive_advisory_state=${DESTRUCTIVE_ADVISORY_STATE:-}
	local self_destructive_advisory_state
	self_destructive_advisory_state=$(mktemp "${TMPDIR:-/tmp}/amh-destructive-advisory-self-test.XXXXXX") || exit 1
	rm -f -- "$self_destructive_advisory_state"
	DESTRUCTIVE_ADVISORY_STATE=$self_destructive_advisory_state
	# Unspent and private, so no fixture outside `st_hookfile_advisory` reads or writes the
	# session's real state file: one that strays into the tier fails on the advisory.
	local old_hookfile_advisory_state_set=${HOOKFILE_ADVISORY_STATE+x}
	local old_hookfile_advisory_state=${HOOKFILE_ADVISORY_STATE:-}
	local self_hookfile_advisory_state
	self_hookfile_advisory_state=$(mktemp "${TMPDIR:-/tmp}/amh-hookfile-advisory-self-test.XXXXXX") || exit 1
	rm -f -- "$self_hookfile_advisory_state"
	HOOKFILE_ADVISORY_STATE=$self_hookfile_advisory_state

	# --- the parser's own failure is a BLOCK, never a pass
	# A rail that hands back an empty word list has not judged the command, and until
	# 8.0.0 that read as "nothing to object to". These pin the discriminator: text
	# present + nothing parsed is a defect; blank text + nothing parsed is an ordinary
	# empty segment (a segment that was all redirection, once stripped); anything parsed
	# at all is normal. Neutering `parse_produced_nothing` to `return 1` fails the two
	# `defect` rows, which is the demonstration that this fixture can fail.
	st_parse_sanity defect 'git push --force origin main' 0
	st_parse_sanity defect '  sudo rm -rf /  ' 0
	st_parse_sanity normal '' 0
	st_parse_sanity normal '   ' 0
	st_parse_sanity normal 'git push --force origin main' 4
	st_parse_integration words
	st_parse_integration segments

	# --- must block: the rails themselves
	st_blocked 'git push --force origin feature'
	# --- forge/API mutation rail: argv structure separates reads from writes. Diagnostics
	# deliberately contain only client, method and operation class, never these payloads.
	st_allowed 'gh api repos/acme/widget/releases'
	st_allowed 'gh api --method GET repos/acme/widget/environments/prod'
	st_allowed 'curl https://api.github.com/repos/acme/widget/git/refs/heads/main'
	st_allowed 'curl --get --data page=2 https://api.github.com/repos/acme/widget/releases'
	st_allowed 'gh api graphql -f query="query { viewer { login } }" -F environment=mutation'
	st_allowed 'curl --data "{\"query\":\"query { viewer { login } }\",\"variables\":{\"environment\":\"mutation\"}}" https://api.github.com/graphql'
	st_allowed 'curl -H https://api.github.com/repos/acme/widget/releases -X DELETE https://example.com'
	st_blocked 'gh api repos/acme/widget/releases -X DELETE'
	st_blocked 'gh api -X PATCH repos/acme/widget -f visibility=private'
	st_blocked 'gh api -X DELETE repos/acme/widget'
	st_blocked 'gh api --hostname github.example repos/acme/widget/releases -X DELETE'
	st_blocked 'gh api --input body.json repos/acme/widget/releases'
	st_blocked 'gh api repos/acme/widget/actions/variables/PROD -X DELETE'
	st_blocked 'gh api --method PATCH repos/acme/widget/settings -f visibility=private'
	st_blocked 'env FOO=1 gh api -F value="quoted payload" repos/acme/widget/actions/secrets/DEPLOY_KEY'
	st_blocked 'gh api graphql -f variables="{\"name\":\"prod\"}" -f query="mutation { deleteEnvironment(input: {}) { clientMutationId } }"'
	st_blocked 'command gh api graphql --method POST --raw-field query="mutation Drop { deleteRef(input: {}) { clientMutationId } }" -F variables="{\"ref\":\"main\"}"'
	st_blocked 'curl https://api.github.com/repos/acme/widget/releases/1 --request DELETE'
	st_blocked 'curl -X DELETE https://api.github.com/repos/acme/widget'
	st_blocked 'curl -X DELETE https://API.GITHUB.COM/repos/acme/widget/releases/1'
	st_blocked 'curl --data "{\"private\":true}" https://api.github.com/repos/acme/widget/settings'
	st_blocked 'sudo curl https://gitlab.com/api/v4/projects/1/environments/2 -X DELETE'
	st_blocked 'curl -F "file=@artifact.zip" https://api.github.com/repos/acme/widget/releases/1/assets'
	st_blocked 'curl --data-raw "{\"query\":\"mutation { deleteRepository(input: {}) { clientMutationId } }\",\"variables\":{\"id\":\"opaque\"}}" https://api.github.com/graphql'
	st_blocked 'git push -f origin feature'
	st_blocked 'git push --force-with-lease'
	st_blocked "git push origin $DEFAULT_BRANCH"
	st_blocked "git push origin HEAD:$DEFAULT_BRANCH"
	st_blocked "git push origin refs/heads/$DEFAULT_BRANCH"
	st_blocked 'env'
	st_blocked 'env -0'
	# A path or a leading backslash names the same program as the bare word, for the command
	# and for every transparent prefix (AMH ledger row DD041).
	st_blocked '/usr/bin/env'
	st_blocked '\env'
	st_blocked '\printenv'
	st_blocked '\cat .env'
	st_blocked '/usr/bin/sudo cat .env'
	st_blocked '\sudo /usr/bin/env'
	st_blocked '\git push --force origin feature'
	st_blocked '/usr/bin/env FOO=1 git push --force origin feature'
	st_allowed '\ls -la'
	st_allowed '/usr/bin/env FOO=1 make test'
	# `env` handed no utility prints the environment WHATEVER its options did to it, so
	# each of these is a dump: `-i` empties it first, `-u` drops one name, an assignment
	# adds one. The last was allowed until 10.1.2 — the arm read a leading `-` as the
	# dump signal, so a leading assignment was read as a prefix with nothing prefixed.
	st_blocked 'env -i'
	st_blocked 'env -u AMH_REMOTE'
	st_blocked 'env FOO=1'
	st_blocked 'env --unset AMH_REMOTE'
	# ...and the argument of an option that takes one is never the utility. Read `-u`
	# as a bare flag and `AMH_REMOTE` becomes the command word, which is a name this
	# guard has nothing to say about — the `.env` read behind it would walk free.
	st_blocked 'env -u AMH_REMOTE cat .env'
	st_blocked 'env -C /tmp cat .env'
	st_blocked 'env -iu AMH_REMOTE cat .env'
	st_blocked 'env -uAMH_REMOTE cat .env'
	st_blocked 'env --unset=AMH_REMOTE cat .env'
	st_blocked 'env -u AMH_REMOTE sudo cat .env'
	# An ABBREVIATED long option is the same option — `getopt_long` says so, and these
	# were the hole in the first draft of the walk: read as plain flags they handed
	# `AMH_REMOTE` to the guard as the command word, so the read and the force push
	# behind it went unjudged while the unabbreviated spellings blocked.
	st_blocked 'env --u AMH_REMOTE'
	st_blocked 'env --u AMH_REMOTE cat .env'
	st_blocked 'env --uns AMH_REMOTE cat .env'
	st_blocked 'env --u AMH_REMOTE printenv'
	st_blocked 'env --uns AMH_REMOTE git push --force origin x'
	st_blocked 'env --chd /tmp cat .env'
	st_blocked 'printenv'
	st_blocked 'printenv AWS_SECRET_ACCESS_KEY'
	st_blocked 'cat .env'
	st_blocked 'cat config/.env.production'
	st_blocked 'ls -la && git push --force origin x'
	st_blocked 'make build; printenv'
	st_blocked 'echo hi | cat .env'
	st_blocked 'RESULT=$(git push --force origin x)'
	st_blocked 'git -C /some/repo push --force origin x'
	st_blocked 'cat ".env"'
	st_blocked 'sudo printenv'
	# Whole-environment dumps that never mention `env`.
	st_blocked 'set'
	st_blocked 'export -p'
	st_blocked 'declare -x'
	st_blocked 'typeset -x'
	st_blocked 'declare -p'
	st_blocked 'cat /proc/self/environ'
	st_blocked 'strings /proc/1/environ'
	# Printing one credential's value.
	st_blocked 'echo $GITHUB_TOKEN'
	st_blocked 'echo "$AWS_SECRET_ACCESS_KEY"'
	st_blocked 'echo "${OPENAI_API_KEY}"'
	st_blocked 'printf "%s\n" "$MY_PASSWORD"'
	st_blocked 'echo "token is $npm_token"'
	st_blocked 'echo "${DEPLOY_PRIVATE_KEY:0:4}"'
	st_blocked 'declare -p GITHUB_TOKEN'
	# The same file through readers other than `cat`, and through a redirection.
	st_blocked 'grep -a . /proc/self/environ'
	st_blocked 'awk 1 /proc/self/environ'
	st_blocked 'cp /proc/self/environ /tmp/e'
	st_blocked 'tr "\0" "\n" < /proc/self/environ'
	st_blocked 'grep DATABASE_URL .env'
	st_blocked 'while read -r l; do echo "$l"; done < .env'
	# A here-STRING opens no here-document body. Treating it as one discarded every
	# later line unjudged and voided the two oldest rails outright.
	st_blocked 'grep -q x <<< "$v"
git push --force origin main'
	st_blocked 'grep -q x <<<"$v"; git push --force origin feature'
	st_blocked 'echo $((1 << 8)); printenv'
	# Body mode only ever discards SUBSEQUENT lines, so a single-line fixture cannot
	# exercise it — every one-line case above passes against the broken script too.
	# These are the ones that discriminate: a shift with a VARIABLE operand, and the
	# backslash-quoted delimiter form, each followed by a line that must still be judged.
	st_blocked 'echo $((mask << bits))
printenv'
	st_blocked 'x=$((1<<n))
git push --force origin main'
	st_blocked 'cat <<\EOF
hello
EOF
printenv'
	st_blocked 'echo "write <<EOF into the doc"; cat .env'
	# Each body ends where bash ends it (AMH ledger row DD057). Every operator on a line counts,
	# and the bodies follow one another: closing everything at `A` judged B's `'` as a command,
	# which hid the line after `B`. Both bodies are data, so `printenv` inside one is no command.
	st_blocked $'cat <<A <<B\nA\n\'\nB\nprintenv'
	st_blocked $'cat <<A<<B\nA\n\'\nB\nprintenv'
	st_blocked $'cat <<A; cat <<-B\nA\n\'\n\tB\nprintenv'
	st_allowed $'cat <<A <<B\nprintenv\nA\nenv\nB'
	# Inside `((…))` a `<<` is a shift wherever it sits, the spaced style included, before a
	# real operator or after one; a heredoc inside a subshell still opens its body.
	st_blocked $'echo $(( 1 << n ))\nprintenv'
	st_blocked $'echo $((1<<n ))\nprintenv'
	st_blocked $'cat <<EOF $(( 1 << n ))\nbody\nEOF\nprintenv'
	st_blocked $'cat <<EOF; echo $(( 1 << n ))\nbody\nEOF\nprintenv'
	st_blocked $'(cat <<EOF )\nbody\nEOF\nprintenv'
	st_allowed $'cat <<EOF $(( 1 << n ))\nprintenv\nEOF'
	st_allowed $'(( x = 1 << n )); cat <<EOF\nprintenv\nEOF'
	# ...but only where bash reads arithmetic: `((…) )` is two subshells, and a `$(` inside
	# arithmetic is a command again, so the heredoc in each is real and its body is data.
	st_blocked $'((true <<EOF ) )\n\'\nEOF\nprintenv'
	st_blocked $'(( x = $(printf 1 <<EOF\n\'\nEOF\n) ))\nprintenv'
	st_blocked $'(( x = $(printf 1 <<EOF # note\n\'\nEOF\n) ))\nprintenv'
	st_blocked $'echo $(( $(cat <<EOF ) + 1 ))\n\'\nEOF\nprintenv'
	st_allowed $'echo $(( $(cat <<EOF ) + 1 ))\nprintenv\nEOF'
	# The terminator is the whole line; `<<-` strips TABS only, and from the joined line.
	st_blocked $'cat <<EOF\n  EOF\n\'\nEOF\nprintenv'
	st_blocked $'cat <<-EOF\n  EOF\n\'\nEOF\nprintenv'
	st_blocked $'cat <<-EOF\n\tEOF\nprintenv'
	st_allowed $'cat <<EOF\nEOF \nprintenv\nEOF'
	st_allowed $'cat <<-EOF\n\t \tEOF\nprintenv\nEOF'
	st_allowed $'cat <<-EOF\nE\\\n\tOF\nprintenv\nEOF'
	# Under an unquoted delimiter an odd run of backslashes joins the next line first: `foo\⏎EOF`
	# ends nothing, and `EO\⏎F`, `EOF\⏎` and `\⏎EOF` each end the body. A quoted delimiter and an
	# even run join nothing.
	st_blocked $'cat <<EOF\nfoo\\\nEOF\n\'\nEOF\nprintenv'
	st_blocked $'cat <<EOF\nEO\\\nF\nprintenv\nEOF'
	st_blocked $'cat <<EOF\nEOF\\\n\nprintenv\nEOF'
	st_blocked $'cat <<-EOF\n\\\n\tEOF\nprintenv\nEOF'
	st_blocked $'cat <<\'EOF\'\nfoo\\\nEOF\nprintenv'
	st_blocked $'cat <<EOF\nfoo\\\\\nEOF\nprintenv'
	st_allowed $'cat <<-EOF\n\tfoo\\\n\tEOF\nprintenv\nEOF'
	st_allowed $'cat <<EOF\nfoo\\\\\\\nEOF\nprintenv\nEOF'
	# An operator inside a comment opens nothing under the second reading, while the one before
	# the comment still does.
	st_blocked $'cat <<A # x <<B\nA\nprintenv'
	st_allowed $'cat <<A # note\nprintenv\nA'
	# A body still open when the text ends is refused for that reason (AMH ledger row DD058).
	# Bash runs it, with a warning; the guard had judged nothing after the operator's line. Each
	# fixture's last lines are harmless, so only this rule can refuse it.
	st_heredoc_open $'cat <<EOF\nhi'
	st_heredoc_open $'cat <<EOF\nhi\nls'
	st_heredoc_open $'cat <<EOF\n  EOF\nls'
	st_heredoc_open $'cat <<EOF\nEOF \nls'
	st_heredoc_open $'cat <<EOF\nfoo\\\nEOF\nls'
	st_heredoc_open $'cat <<A <<B\nA\nls'
	st_heredoc_open $'cat <<A; cat <<B\nA\nB\ncat <<C\nls'
	# ...so a delimiter the guard cannot spell is refused: an escape inside `$'…'`, which bash
	# translates (`$'E\x4fF'` ends at `EOF`), and a backtick or `$(` inside the word.
	st_heredoc_open $'cat <<$\'E\\x4fF\'\nhi\nEOF\nls'
	st_heredoc_open $'cat <<E`x`F\nhi\nE`x`F\nls'
	st_heredoc_open $'cat <<E"$(x)"F\nhi\nE$(x)F\nls'
	# ...and so is a `<<` inside a comment under the first reading, which keeps the comment's text.
	st_heredoc_open $'echo hi # see <<EOF\nls'
	# A body STARTS where bash starts it (AMH ledger row DD059). The delimiter word gets bash's
	# quote removal, wherever the quotes sit, so each body below closes at `EOF` (or `E O F`),
	# where bash closes it, and the command after it is judged — and `E`, which closed the
	# `"E O F"` body early and let its `'` hide the line after the terminator, closes nothing.
	st_body_judged $'cat <<E"O"F\nhi\nEOF\nprintenv'
	st_body_judged $'cat <<\'E\'OF\nhi\nEOF\nprintenv'
	st_body_judged $'cat <<"E O F"\nhi\nE O F\nprintenv'
	st_body_judged $'cat <<"E O F"\nE\n\'\nE O F\nprintenv'
	st_body_judged $'cat <<$\'EOF\'\nhi\nEOF\nprintenv'
	st_body_judged $'cat <<$"EOF"\nhi\nEOF\nprintenv'
	st_body_judged $'cat <<"E\\"F"\n\'\nE"F\nprintenv'
	st_allowed $'cat <<E"O"F\nhi\nEOF\nls'
	st_allowed $'cat <<\'E\'OF\nprintenv\nEOF'
	st_allowed $'cat <<"E O F"\nprintenv\nE O F'
	st_allowed $'cat <<$\'EOF\'\nprintenv\nEOF'
	st_allowed $'cat <<\'E\'"O"F\nprintenv\nEOF'
	# Backslash-newlines go before the operator and its word are read, the operator line's
	# included, so the command a continuation carries onto the next line is judged before the
	# body starts, and a word or operator one splits is read whole. An unquoted word stays
	# unquoted, so its body still joins its own continuations.
	st_body_judged $'cat <<EOF \\\n&& printenv\nbody\nEOF'
	st_body_judged $'cat <<EOF \\\n; printenv\nbody\nEOF'
	st_body_judged $'cat <<EO\\\nF\nbody\nEOF\nprintenv'
	st_body_judged $'cat <\\\n<EOF\nbody\nEOF\nprintenv'
	st_body_judged $'cat << \\\nEOF\nbody\nEOF\nprintenv'
	st_allowed $'cat <\\\n<EOF\nprintenv\nEOF'
	st_allowed $'cat <<EO\\\nF\nprintenv\nEO\\\nF'
	st_allowed $'cat <<EOF \\\n> out\nprintenv\nEOF'
	# A newline inside a quote is text, so the body starts after the line where the quote
	# closes; and a `<<` inside a string that spans lines opens nothing.
	st_body_judged $'cat <<EOF "x\ny" ; printenv\nbody\nEOF'
	st_body_judged $'cat <<EOF "x\ny"\nbody\nEOF\nprintenv'
	st_body_judged $'echo "subject\nsee <<EOF in docs"\nprintenv'
	st_allowed $'cat <<EOF "x\ny"\nprintenv\nEOF'
	st_allowed $'git commit -m "subject\n\nsee <<EOF in docs"\nls'
	# A comment ends at its newline, and its quote opens nothing, under both readings.
	st_allowed $'cat <<EOF # it\'s fine\nprintenv\nEOF'
	st_body_judged $'cat <<EOF # it\'s fine\nbody\nEOF\nprintenv'
	# A lone `<` does not skip the character after it, so the `"` of `<<<"$v"` opens its string.
	st_body_judged $'grep -q x <<<"$v" "<<EOF"\nprintenv'
	st_body_judged $'grep x <<<"$v"; cat <<EOF\n\'\nEOF\nprintenv'
	st_allowed $'grep x <<<"$v"; cat <<EOF\nprintenv\nEOF'
	# Inside `$(…)` bash ends the body at the delimiter and the `)` that closes the substitution,
	# blanks between them or not, and what follows on that line is code; anywhere else, and with
	# a blank before the delimiter, that line is body text.
	st_allowed $'x=$(cat <<EOF\nhi\nEOF)\nls'
	st_allowed $'x=$(cat <<-EOF\n\thi\n\tEOF )'
	st_body_judged $'x=$(cat <<EOF\nhi\nEOF); printenv'
	st_body_judged $'x=$(cat <<EOF\n\'\nEOF)\nprintenv\nEOF'
	st_body_judged $'x=$(cat <<EOF\nhi\nEOF); cat <<A\n\'\nA\nprintenv'
	st_allowed $'x=$(cat <<EOF\nhi\nEOF); cat <<A\nprintenv\nA'
	st_allowed $'cat <<EOF\nEOF)\nprintenv\nEOF'
	st_allowed $'(cat <<EOF\nEOF)\nprintenv\nEOF\n)'
	st_allowed $'x=$(cat <<EOF\n EOF)\nprintenv\nEOF\n)'
	# A `)` ends the word and the body is real: bash reads `$(cat <<EOF)` a body after the line.
	st_body_judged $'echo $(cat <<EOF)\n\'\nEOF\nprintenv'
	st_allowed $'echo $(cat <<EOF)\nprintenv\nEOF'
	# The standard commit message: the heredoc inside `"$(…)"` opens the body bash opens, quotes in
	# the message are body text, and a `<<` in it opens nothing.
	st_allowed $'git commit -m "$(cat <<\'EOF\'\nsubject\n\nWhy `env` and printenv; it\'s "fine"\nEOF\n)"'
	st_allowed $'git commit -m "$(cat <<\'EOF\'\nsubject\n\nSee "here <<TOKEN" in docs\nEOF\n)"'
	st_body_judged $'git commit -m "$(cat <<\'EOF\'\nsubject\nEOF\n)"; printenv'
	# One stack of open contexts runs across the whole text, so a body starts at the newline that
	# is a token at its operator's level. A newline inside a substitution opened after the
	# operator, `${…}`, arithmetic or `$[…]`, a process substitution or a backtick word is none.
	st_body_judged $'echo <<E"O"F $(printf x\n); printenv\nEOF'
	st_body_judged $'cat <<EOF `echo\n`; printenv\nEOF'
	st_body_judged $'cat <<EOF ${x:-$(echo\n)}; printenv\nEOF'
	st_body_judged $'cat <<EOF $((1 +\n2)); printenv\nEOF'
	st_body_judged $'cat <<EOF $[1+\n2]; printenv\nEOF'
	st_body_judged $'cat <<EOF; ((x\n)); printenv\nEOF'
	st_body_judged $'cat <<EOF <(echo\n); printenv\nEOF'
	st_allowed $'cat <<EOF; (echo a\nprintenv\nEOF\n)'
	st_allowed $'x=$(cat <<EOF; echo "a\nb"\nprintenv\nEOF\n)'
	# A `$(` opened on an earlier line still holds the operator, so `EOF)` ends its body; and only
	# what follows the delimiter is read again, so a quote inside the delimiter hides nothing.
	st_body_judged $'x=$(\ncat <<E"O"F\nhi\nEOF); printenv\n: <<EOF\nEOF'
	st_body_judged $'x=$( (cat <<EOF\nhi\nEOF) ); printenv'
	st_body_judged $'x=$(cat <<\'E"F\'\nhi\nE"F); printenv'
	st_body_judged $'x=$(cat <<EOF; cat <<A\nhi\nEOF)\nA\nprintenv'
	st_body_judged $'x=$(cat <<EOF; cat <<A\nhi\nEOF)\n\'\nA\nprintenv'
	# A substitution that closes on its operator's line hands its body to the next newline,
	# whatever context that newline is in, and ahead of the bodies of the level it is read at.
	st_allowed $'echo $(cat <<EOF) \'a\nprintenv\nEOF\nb\''
	st_allowed $'echo $(cat <<EOF) \\\nprintenv\nEOF'
	st_allowed $'cat <<A $(cat <<B)\nb\nB\nprintenv\nA'
	st_allowed $'x=$(echo $(cat <<EOF)\nprintenv\nEOF\n)'
	# A backtick substitution is a script of its own: its closing backtick ends a body it left
	# open, a body line's backtick included, and the lines after it are commands.
	st_body_judged $'echo `cat <<EOF`\nprintenv\nEOF'
	st_body_judged $'echo `cat <<EOF; date`\nprintenv\nEOF'
	st_body_judged $'echo `cat <<EOF\nx` ; printenv\nEOF'
	st_body_judged $'echo `cat <<EOF; echo \\`date\\``\nprintenv\nEOF'
	st_allowed $'echo `cat <<EOF\nprintenv\nEOF\n`'
	# ...a body a `$(…)` inside it handed on, or one read inside such a `$(…)`, included; and a
	# comment inside backticks ends at the closing backtick, which bash finds before the comment.
	st_body_judged $'echo `echo $(cat <<EOF)`\nprintenv\nEOF\n:'
	st_body_judged $'echo `x=$(cat <<EOF\nhi\n`\nprintenv\nEOF'
	st_body_judged $'echo `cat <<E"O"F # hi`\nprintenv\nEOF\n:'
	st_body_judged $'echo `cat <<EOF # it\'s`\nprintenv\nEOF'
	st_allowed $'echo `echo $(cat <<EOF)\nprintenv\nEOF\n`'
	# A body a `$(…)` handed on before a backtick substitution opened outlives it.
	st_body_judged $'echo $(cat <<EOF) `date`\n\'\nEOF\nprintenv'
	# An empty quoted word is a delimiter: its body ends at the first empty line.
	st_body_judged $'cat <<\'\'""\n\'\n\nprintenv'
	st_body_judged $'cat <<\'\'\nx\n\nprintenv'
	st_allowed $'cat <<\'\'\nprintenv\n\nls'
	# A body that closes on the last line, or before a trailing newline, is not open.
	st_allowed $'cat <<EOF\nhi\nEOF\n'
	st_allowed $'cat <<A <<B\nA\nB'
	st_allowed $'x=$(cat <<EOF\nhi\nEOF\n)'
	# Redirections the word-split scan never saw.
	st_blocked 'tr "\0" "\n" 0</proc/self/environ'
	st_blocked 'cat<.env'
	# Length, and the presence-check idiom's evil twin.
	st_blocked 'echo "${#GITHUB_TOKEN}"'
	st_blocked 'echo "${GITHUB_TOKEN:-none}"'
	st_blocked 'readonly -p'
	st_blocked 'readonly'
	st_blocked 'export -p GITHUB_TOKEN'
	# Refspec-level force, and the pushes that name no ref at all.
	st_blocked "git push origin +$DEFAULT_BRANCH"
	st_blocked "git push origin +HEAD:$DEFAULT_BRANCH"
	st_blocked 'git push origin +feature'
	st_blocked 'git push --mirror origin'
	st_blocked 'git 2>&1 push --mirror origin'
	st_blocked 'git push --all origin'
	# Sourcing loads the values into the shell.
	st_blocked 'source .env'
	st_blocked '. ./.env'
	# Readers that print a hash or a length — exactly what P17 forbids reporting.
	st_blocked 'wc -c .env'
	st_blocked 'md5sum .env'
	st_blocked 'sha256sum config/.env.production'
	st_blocked 'cmp .env .env.example'
	# Write destinations are not reads, but sources still are.
	st_blocked 'cp .env /tmp/e'
	st_blocked 'cp -t /tmp .env'
	st_blocked 'cp --target-directory=/tmp .env'
	st_blocked 'mv -t /tmp .env'
	st_blocked 'tee /tmp/x < .env'
	st_blocked 'dd if=.env of=/tmp/e'
	st_blocked 'sed -n "/KEY/p" .env'
	st_blocked 'sort .env'
	# Private key material by its conventional filename, through each of the tiers that
	# reach a file: the reader list, a redirection, and a copy.
	st_blocked 'cat ~/.ssh/id_rsa'
	st_blocked 'cat id_ed25519'
	st_blocked 'head -1 /home/dev/.ssh/id_ecdsa'
	st_blocked 'base64 id_rsa'
	st_blocked 'md5sum ~/.ssh/id_ed25519_sk'
	st_blocked 'sudo cat id_rsa'
	st_blocked 'tr -d "\n" < id_rsa'
	st_blocked 'python3 app.py < id_rsa'
	st_blocked 'cp ~/.ssh/id_rsa /tmp/k'
	st_blocked 'cp -t /tmp id_rsa'
	st_blocked 'dd if=id_rsa of=/tmp/k'
	# Credential stores at their fixed paths, through the reader list, a redirection and a
	# copy. The first line is the reported incident's own shape: the filter did not help.
	st_blocked 'cat ~/.netrc 2>/dev/null | grep -E "machine|login" | head -10'
	st_blocked 'cat ~/.git-credentials'
	st_blocked 'cat ~/.netrc'
	st_blocked 'cat ~/.npmrc'
	st_blocked 'cat ~/.aws/credentials'
	st_blocked 'cat ~/.config/gh/hosts.yml'
	st_blocked 'cat ~/.docker/config.json'
	st_blocked 'cat ~/.kube/config'
	st_blocked 'cat ~/.config/gcloud/application_default_credentials.json'
	st_blocked 'cat ~/.cargo/credentials.toml'
	st_blocked 'cat ~/.cargo/credentials'
	st_blocked 'cat ~/.config/git/credentials'
	st_blocked 'cat "$HOME/.git-credentials"'
	st_blocked 'cat "${HOME}/.npmrc"'
	st_blocked 'cat /home/dev/.npmrc'
	st_blocked 'cat /root/.npmrc'
	st_blocked 'cat ~dev/.npmrc'
	st_blocked 'head -3 /Users/dev/.aws/credentials'
	st_blocked 'cat .aws/credentials'
	ST_CHECKER=check_powershell_command st_blocked 'cat C:\Users\dev\.netrc'
	ST_CHECKER=check_powershell_command st_blocked 'cat $HOME\.npmrc'
	ST_CHECKER=check_powershell_command st_blocked 'gh auth token'
	st_blocked 'cat project/_netrc'
	st_blocked 'grep -c machine ~/.netrc'
	st_blocked 'wc -c ~/.kube/config'
	st_blocked 'jq . < ~/.docker/config.json'
	st_blocked 'cp ~/.aws/credentials /tmp/c'
	# The review's replays: a folded path, a quoted redirect target with a space, the `<>`
	# redirect, a glued copy target, a home `.npmrc` on macOS and Windows.
	st_blocked 'cat ~/.aws/./credentials'
	st_blocked 'cat ~/.aws//credentials'
	st_blocked 'cat /home/dev//.npmrc'
	st_blocked 'cat < "/home/Example User/.netrc"'
	st_blocked 'cat <> ~/.netrc'
	st_blocked 'cat <> .env'
	st_blocked 'cp -t/tmp ~/.aws/credentials'
	st_blocked 'cp -t/tmp .env'
	st_blocked 'cat /Users/dev/.npmrc'
	ST_CHECKER=check_powershell_command st_blocked 'cat C:\Users\dev\.npmrc'
	# The two commands that print a stored credential by design, and the respellings that do
	# the same.
	st_blocked 'gh auth token'
	st_blocked 'gh auth token -h github.com'
	st_blocked 'GH_HOST=github.com gh auth token'
	st_blocked 'gh auth status --show-token'
	st_blocked 'gh auth status --show-token=true'
	st_blocked 'gh auth status -t'
	st_blocked 'gh auth status -at'
	st_blocked 'gh auth status -h github.com -t'
	st_blocked "printf 'host=github.com\\n' | git credential fill"
	st_blocked 'git -C /some/repo credential fill'
	st_blocked 'echo host=github.com | git credential-store get'
	st_blocked 'git credential-store --file /tmp/c get'
	st_blocked 'git credential-manager get'
	# Options anywhere among the operands, and option values that are not the command.
	st_blocked 'gh auth -h github.com token'
	st_blocked 'gh auth --hostname github.com status -t'
	st_blocked 'gh --help=false auth token'
	st_blocked 'gh auth status -t=true'
	st_blocked 'git --namespace foo credential fill'
	st_blocked 'git --git-dir /some/repo credential fill'
	# ...and the same walk on the push rail, which had read each of these values as the
	# subcommand.
	st_blocked 'git --git-dir /some/repo push --force origin x'
	st_blocked 'git --work-tree /some/tree push --force origin x'
	st_blocked 'git --namespace foo push --force origin x'
	st_dotenv_advisory_once 'python3 -c "open('"'"'.env'"'"')"'
	# `.pem`/`.key` get the advisory tier, not the block tier: the extension is a container,
	# not a secret marker. Both directions, each on its own unspent state file.
	st_keymaterial_advisory fires 'openssl rsa -in server.key -noout -text'
	st_keymaterial_advisory fires 'cat client.pem'
	st_keymaterial_advisory fires 'python3 -c "open(\"server.key\").read()"'
	# ...and the residue, stated rather than implied: the exclusion is the PLURAL, so an
	# ordinary singular field access still spends the bump. One rerun, by design.
	st_keymaterial_advisory fires 'jq -r ".key" data.json'
	# ...and the word that made a bare-substring match unaffordable.
	st_keymaterial_advisory silent 'node -e "Object.keys(x)"'
	st_keymaterial_advisory silent 'jq ".keys[]" data.json'
	st_keymaterial_advisory silent 'python3 -c "print(cfg.keys())"'
	st_destructive_advisory_once 'rm -rf tmp/build'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -fr tmp/build'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -r -f tmp/build'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -f -r tmp/build'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm tmp/build -rf'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'git clean -fdx'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'git clean -df'
	rm -f -- "$self_destructive_advisory_state"
	# `--` ends the options: the path after it is an operand even when it looks like a flag.
	st_destructive_advisory_once 'rm -rf -- -weird-name'
	rm -f -- "$self_destructive_advisory_state"

	# The tree-mutating git verbs, armed only on an unexpanded operand. The first is the
	# reported incident's command verbatim (AMH ledger row DC011).
	st_destructive_advisory_once 'git worktree add -q --detach "$TEMP_WT" HEAD'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'git worktree remove --force "$TEMP_WT"'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'git reset --hard "$BASE"'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'git checkout -f "$REF"'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'git switch --discard-changes "$BRANCH"'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'git restore "$D"'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'git restore --staged --worktree "$D"'
	rm -f -- "$self_destructive_advisory_state"
	# A global option before the subcommand must not hide it.
	st_destructive_advisory_once 'git -C "$ROOT_DIR" reset --hard "$BASE"'
	rm -f -- "$self_destructive_advisory_state"
	# The rootish paragraph must reach the new verbs too — this is the incident's own shape,
	# and the advisory is worth little if it names the failure mode only for `rm`.
	st_destructive_reason_names 'is empty the command addresses an absolute path' \
		'git worktree add --detach "$TEMP_WT/wt" HEAD'
	st_destructive_reason_names 'print the expansion before you rerun' 'git reset --hard "$BASE"'
	# The interpreter tier: an enumerated interpreter plus an enumerated deletion call, one
	# advisory, rearmed per command text.
	st_interpreter_advisory_once 'python3 -c "import shutil; shutil.rmtree(sys.argv[1])"' 'rmtree'
	st_interpreter_advisory_once '\python3 -c "import shutil; shutil.rmtree(d)"' 'rmtree'
	st_interpreter_advisory_once '\sudo python3 -c "import shutil; shutil.rmtree(d)"' 'rmtree'
	st_interpreter_advisory_once 'node -e "fs.rmSync(p, {recursive: true})"' 'rmSync'
	st_interpreter_advisory_once 'ruby -e "FileUtils.rm_rf(x)"' 'rm_rf'
	st_interpreter_advisory_once 'perl -e "remove_tree($d)"' 'remove_tree'
	st_interpreter_advisory_once 'python3 -c "os.remove(p)"' 'os.remove'
	# It must say which interpreter it saw, and it must keep saying what it cannot see — a rail
	# whose one-line summary is "interpreter deletions are covered" is worse than none.
	st_interpreter_advisory_once 'python3 -c "shutil.rmtree(d)"' 'python3'
	st_interpreter_advisory_once 'python3 -c "shutil.rmtree(d)"' 'It did not read your program'
	st_interpreter_advisory_once 'python3 -c "shutil.rmtree(d)"' 'os.system'
	st_interpreter_rearms 'python3 -c "shutil.rmtree(a)"' 'python3 -c "shutil.rmtree(b)"'
	st_tier_unkeyable fail 'python3 -c "shutil.rmtree(d)"'
	st_tier_unkeyable empty 'python3 -c "shutil.rmtree(d)"'
	st_tier_unkeyable fail 'rm .git/hooks/pre-push'
	st_tier_unkeyable empty 'rm .git/hooks/pre-push'
	st_tier_unrecorded DOTENV_ADVISORY_STATE 'python3 -c "open('"'"'.env'"'"')"'
	st_tier_unrecorded KEYMATERIAL_ADVISORY_STATE 'cat server.pem'
	st_tier_unrecorded DESTRUCTIVE_ADVISORY_STATE 'rm -rf tmp/build'
	st_tier_unrecorded INTERPRETER_ADVISORY_STATE 'python3 -c "shutil.rmtree(d)"'
	st_tier_unrecorded HOOKFILE_ADVISORY_STATE 'rm .git/hooks/pre-push'
	st_tier_unrecorded SUBAGENT_ADVISORY_STATE ''
	st_subagent_uncleared
	st_interpreter_signature_is_opaque 'python3 -c "T=\"sk-live-FIXTURE\"; shutil.rmtree(d)"' 'sk-live-FIXTURE'
	# A multi-line program: one signature line, or the rerun can never clear it — `printf %q`
	# renders an embedded newline as a backslash-newline on bash before 4.4, which this file
	# supports, and a two-line signature is a command that can never run again.
	st_interpreter_signature_is_opaque 'python3 -c "import shutil
shutil.rmtree(d)"' 'import shutil'
	# The false positive this tier is NARROWED to avoid, and the reason it judges the leading
	# command rather than the text: a commit message, a doc line and a grep pattern all CONTAIN
	# the dangerous spelling, and a rail that fires on them is one an agent learns to skim —
	# or, if it ever became a denial, one that cannot describe its own repository.
	st_allowed 'git commit -m "guard against shutil.rmtree(/) in tests"'
	st_allowed 'grep -rn rmtree docs/'
	st_allowed 'echo "never call fs.rmSync here"'
	st_allowed 'python3 -c "print(1)"'
	# The documented misses, pinned so they are recorded decisions rather than gaps: a script
	# file and a test suite carry no call text, and nothing here opens a file to classify it.
	st_allowed 'python3 cleanup.py'
	st_allowed 'pytest tests/test_delete.py'
	st_allowed 'python3 -m pytest -k delete'
	# The operand-scope false positives. Each of these was ADVISED by this tier's first form,
	# which matched the call list against the whole segment: a test file named after the thing
	# it tests, a pure READ of a doc whose name carries the word, and an ordinary identifier.
	# A repository that has deletion code is exactly the one with files named like this.
	st_allowed 'python3 -m pytest tests/test_unlink.py'
	st_allowed 'python3 -m pytest tests/test_rmtree.py'
	st_allowed 'node --test test/unlink.test.js'
	st_allowed 'ruby -e "puts File.read(ARGV[0])" docs/unlink.md'
	st_allowed 'python3 scripts/unlink_report.py'
	# The parenthesis rule, which is what separates a CALL from a word that contains one.
	st_allowed 'python3 -c "unlink_count = 0; print(unlink_count)"'
	st_allowed 'python3 -c "help(os.unlink)"'
	st_allowed 'node -e "console.log(fs.rmSync)"'
	# The fourth shape the header claims is pinned: a heredoc body is stripped before any scan.
	st_allowed 'python3 - <<EOF
import shutil
shutil.rmtree(d)
EOF'

	# The catastrophic list. Every spelling that folds to the same directory must reach the
	# permanent denial, because a rail an agent steps around with a trailing slash teaches the
	# trailing slash.
	st_destructive_never_clears 'rm -rf /' 'the filesystem root'
	st_destructive_never_clears '\rm -rf /' 'the filesystem root'
	st_destructive_never_clears '/bin/\rm -rf /' 'the filesystem root'
	st_destructive_never_clears 'sudo \rm -rf ~' 'your home directory'
	# One per site that resolves the command: the destructive walk's prefix fold and both of its
	# package-runner re-resolutions. Each passed with its own site reverted before these existed.
	st_destructive_never_clears '\sudo rm -rf /' 'the filesystem root'
	st_destructive_never_clears '/usr/bin/sudo rm -rf /' 'the filesystem root'
	st_destructive_never_clears 'npx \rm -rf /' 'the filesystem root'
	st_destructive_never_clears 'npm exec \rm -rf /' 'the filesystem root'
	# A reserved word leads a segment and a Windows suffix names the same program; both are
	# folded at every site that resolves the command (AMH ledger row DD042).
	st_blocked 'if true; then git push --force origin feature; fi'
	st_blocked 'if true; then git push origin main; fi'
	st_blocked 'while true; do printenv; done'
	st_blocked 'until false; do printenv; done'
	st_blocked 'if false; then :; elif printenv; then :; fi'
	st_blocked 'if false; then :; else printenv; fi'
	st_blocked 'while printenv; do :; done'
	st_blocked '! printenv'
	st_blocked 'if ! printenv; then :; fi'
	st_blocked 'for f in a b; do cat .env; done'
	st_blocked 'printenv.exe'
	st_blocked 'env.exe'
	st_blocked '/usr/bin/env.exe'
	st_blocked 'PRINTENV.EXE'
	st_blocked 'git.exe push --force origin feature'
	st_blocked 'Git.Exe push origin main'
	st_blocked 'Git.exe push --force origin feature'
	st_blocked 'sudo.exe cat .env'
	st_allowed 'if true; then echo hi; fi'
	st_allowed 'for f in a b; do echo "$f"; done'
	st_allowed 'echo then printenv'
	st_allowed 'git commit -m "if true; then printenv; fi"'
	st_allowed 'do'
	st_allowed 'git.exe status'
	st_allowed 'notepad.exe notes.txt'
	st_interpreter_advisory_once 'if true; then python3 -c "import shutil; shutil.rmtree(d)"; fi' 'rmtree'
	st_interpreter_advisory_once 'python3.exe -c "import shutil; shutil.rmtree(d)"' 'rmtree'
	st_destructive_never_clears 'if true; then rm -rf /; fi' 'the filesystem root'
	st_destructive_never_clears 'while true; do rm -rf ~; done' 'your home directory'
	st_destructive_never_clears 'rm.exe -rf /' 'the filesystem root'
	st_destructive_never_clears 'RM.EXE -rf /' 'the filesystem root'
	st_destructive_never_clears 'npx rm.exe -rf /' 'the filesystem root'
	st_destructive_never_clears 'npm exec rm.exe -rf /' 'the filesystem root'
	# A Windows path keeps its suffix for the arms that read it: folding it hid both wrappers.
	st_destructive_never_clears "'C:\\Windows\\System32\\WindowsPowerShell\\v1.0\\powershell.exe' -Command \"Remove-Item \$env:USERPROFILE -Recurse\"" 'your home directory'
	st_destructive_never_clears "'C:\\Program Files\\PowerShell\\7\\pwsh.exe' -Command \"Remove-Item \$env:USERPROFILE -Recurse\"" 'your home directory'
	# Every reserved word in every loop, so the three cannot drift apart unseen.
	st_blocked 'until printenv; do :; done'
	for rw in if elif while until '!'; do
		st_interpreter_advisory_once "$rw python3 -c \"import shutil; shutil.rmtree(d)\"" 'rmtree'
		st_destructive_never_clears "$rw rm -rf /" 'the filesystem root'
	done
	st_interpreter_advisory_once 'if false; then :; else python3 -c "import shutil; shutil.rmtree(d)"; fi' 'rmtree'
	st_interpreter_advisory_once 'while false; do python3 -c "import shutil; shutil.rmtree(d)"; done' 'rmtree'
	st_destructive_never_clears 'if false; then :; else rm -rf /; fi' 'the filesystem root'
	st_destructive_never_clears 'rm -rf //' 'the filesystem root'
	st_destructive_never_clears 'rm -rf /*' 'the filesystem root'
	st_destructive_never_clears 'rm -rf -- /' 'the filesystem root'
	st_destructive_never_clears 'rm -rf ~' 'your home directory'
	st_destructive_never_clears 'rm -rf ~/' 'your home directory'
	st_destructive_never_clears 'rm -rf ~/*' 'your home directory'
	st_destructive_never_clears 'rm -rf "$HOME"' 'your home directory'
	st_destructive_never_clears 'rm -rf "${HOME}"' 'your home directory'
	st_destructive_never_clears 'rm -rf -- "${HOME:?}"' 'your home directory'
	st_destructive_never_clears 'rm -rf /root' "the root user's home directory"
	st_destructive_never_clears 'rm -rf //home' 'the directory holding every home directory'
	st_destructive_never_clears 'rm -rf /**' 'the filesystem root'
	st_destructive_never_clears 'rm -rf ~user' 'a home directory'
	st_destructive_never_clears 'rm -rf ~user/' 'a home directory'
	st_destructive_never_clears 'rm -rf ~user/*' 'a home directory'
	st_destructive_never_clears 'rm -rf /home' 'the directory holding every home directory'
	st_destructive_never_clears 'rm -rf /Users' 'the directory holding every home directory'
	# The fold runs to a fixpoint, so a glob followed by a separator reaches the denial the glob
	# alone does. `/*/` is every directory under the root, and a fold that stripped the glob
	# once, before the separator, gave it the advisory a rerun clears (AMH ledger row DD035).
	# `?*` is every entry and a separator repeated or `.` between two changes nothing.
	st_destructive_never_clears 'rm -rf /*/' 'the filesystem root'
	st_destructive_never_clears 'rm -rf /*/*' 'the filesystem root'
	st_destructive_never_clears 'rm -rf /?*' 'the filesystem root'
	st_destructive_never_clears 'rm -rf ~/*/' 'your home directory'
	st_destructive_never_clears 'rm -rf ~/?*/' 'your home directory'
	st_destructive_never_clears 'rm -rf "$HOME"/*/' 'your home directory'
	st_destructive_never_clears 'rm -rf ~user/*/' 'a home directory'
	st_destructive_never_clears 'rm -rf //./home' 'the directory holding every home directory'
	st_destructive_never_clears 'rm -rf /./home' 'the directory holding every home directory'
	# The trailing `*` run inside a component, which the component rule above would otherwise
	# stand in for in every fixture: `/home*` includes `/home`, and `~/.*` is every hidden entry
	# of home — `~/.ssh` and `~/.gnupg` among them. A `.*` component folds as `*` does, so
	# `/*/.*` is denied as `/*/*` is.
	st_destructive_never_clears 'rm -rf /home*' 'the directory holding every home directory'
	st_destructive_never_clears 'rm -rf ~/.*' 'your home directory'
	st_destructive_never_clears 'rm -rf /*/.*' 'the filesystem root'
	# The verb list is wider than `rm`, and `git clean` is armed on any target, so it reaches
	# the same denial.
	st_destructive_never_clears 'git clean -fdx /' 'the filesystem root'
	# Where it deliberately does NOT reach, pinned as a fixture so the boundary is a recorded
	# decision rather than a gap someone later reads as a bug. The git verbs added after
	# `git clean` are armed only when the target is UNKNOWN at scan time, and a literal `/` is
	# known, so they stay silent — the narrowing that lets those verbs ship at all. Widening it
	# for this list was considered and not done: git refuses a path outside the repository, so
	# `git rm -r -f /` cannot reach the filesystem root the way `rm -rf /` can, and buying a
	# denial for a command that already fails would cost the narrowing that keeps
	# `git reset --hard origin/main` quiet.
	st_allowed 'git rm -r -f /'
	st_allowed 'git worktree remove /'
	# git's directory options name where a command runs, and a pathspec is judged where it
	# LANDS. A scoped cleanup inside a repository that lives at a home directory is ordinary
	# work, and reading its `-C` as the deletion target denied it forever as a deletion of that
	# home. Each of these was a permanent denial before the placement existed.
	st_destructive_advisory_once 'git -C "$HOME" clean -fd -- build'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'git -C ~ -C proj clean -fdx'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'git -C "$HOME" rm -r -f -- build'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'git -C "$HOME" worktree remove wt'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'git --git-dir="$HOME" clean -fd'
	rm -f -- "$self_destructive_advisory_state"
	# ...and where the placement lands ON the home directory, the denial stands. No pathspec,
	# `.`, a glob and a magic pathspec all clean from the `-C` directory itself, and a
	# `--work-tree` naming home is the dotfiles-repository spelling, which run from outside
	# that tree cleans all of it. A placement that let these through would have traded one
	# wrong verdict for a worse one.
	st_destructive_never_clears 'git -C "$HOME" clean -fd' 'your home directory'
	st_destructive_never_clears 'git -C ~ clean -fdx -- .' 'your home directory'
	st_destructive_never_clears 'git -C ~ clean -fd -- "*"' 'your home directory'
	st_destructive_never_clears 'git -C ~ clean -fd -- "*/"' 'your home directory'
	# Windows spellings of the same list (AMH ledger row DD038). Every one of these reached
	# a one-time advisory before, so a rerun deleted the drive: the drive root in its five
	# spellings, a backslash, a device prefix, a glob, the bare drive letter, and the Windows
	# home convention, which is matched regardless of case because the filesystem is.
	st_destructive_never_clears "rm -rf 'C:\\'" 'the root of a Windows drive'
	st_destructive_never_clears 'rm -rf C:/' 'the root of a Windows drive'
	st_destructive_never_clears 'rm -rf /c/' 'the root of a Windows drive'
	st_destructive_never_clears 'rm -rf /c' 'the root of a Windows drive'
	st_destructive_never_clears 'rm -rf /mnt/d' 'the root of a Windows drive'
	st_destructive_never_clears 'rm -rf /cygdrive/c/' 'the root of a Windows drive'
	st_destructive_never_clears "rm -rf '\\\\?\\C:\\'" 'the root of a Windows drive'
	st_destructive_never_clears "rm -rf 'C:\\*'" 'the root of a Windows drive'
	st_destructive_never_clears "rm -rf 'C:'" 'a bare Windows drive letter'
	st_destructive_never_clears "rm -rf 'C:\\Users'" 'the directory holding every home directory'
	st_destructive_never_clears 'rm -rf /c/users/' 'the directory holding every home directory'
	st_destructive_never_clears "rm -rf 'C:\\Users\\bob'" 'a home directory'
	st_destructive_never_clears 'rm -rf /c/Users/bob/*' 'a home directory'
	st_destructive_never_clears "rm -rf '\\'" 'the filesystem root'
	# ...and where it stops: a directory INSIDE a home, a drive's system directories (absent for
	# the reason `/etc` is), and a device prefix in front of something other than a drive.
	st_destructive_advisory_once "rm -rf 'C:\\Users\\bob\\proj'"
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf C:/Windows'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf /c/tmp/build'
	rm -f -- "$self_destructive_advisory_state"
	# `cmd.exe` deletions. The nested-quote spelling is denied on its SPELLING, whatever the
	# path, because the path written is not the path `cmd.exe` deletes — the incident command
	# is the first fixture, verbatim but for the user name.
	st_destructive_never_clears 'cmd /c "rmdir /s /q \"\\?\C:\Users\x\Desktop\CLAUDE CODE\proj\.claude\worktrees\agent-a27e\""' 'nested quotes'
	st_destructive_never_clears 'cmd /c "rd /s /q \"build\""' 'nested quotes'
	st_destructive_never_clears 'cmd.exe /d /c "cd x && rd /s /q \"tmp dir\""' 'nested quotes'
	# Its target list is the shared one, reached through `/c`, `//c` (Git Bash's spelling, which
	# keeps MSYS from rewriting the switch), `/k`, upper case, `cmd`'s own switches before `/c`,
	# and a command after `&&`. The second fixture is what `cmd.exe` actually received in the
	# incident: a bare `\`.
	st_destructive_never_clears "cmd /c rmdir /s /q \\" 'the filesystem root'
	st_destructive_never_clears 'cmd //c "rd /s /q C:\\"' 'the root of a Windows drive'
	st_destructive_never_clears 'CMD /D /K "RD /S /Q D:\\"' 'the root of a Windows drive'
	st_destructive_never_clears 'cmd /c "cd x && rd /s /q C:\Users"' 'the directory holding every home directory'
	st_destructive_never_clears 'cmd /c "del /s /q C:\*"' 'the root of a Windows drive'
	# `cmd.exe` reads its own command line: a quoted path holding a space is ONE operand, so a
	# home directory's subdirectory is advised once rather than read in pieces as the home itself;
	# switch runs (`rd/s/q`, `/S/Q`, `//s`, `/a:h`), prefixes (`@`, `call`, `if exist`), grouping
	# parentheses, `|` and `||`, a redirection glued to its operand, a glued `/c"..."` and a full
	# path to `cmd.exe` all reach the same verdicts as the plain spelling.
	st_destructive_advisory_once 'cmd /c rd /s /q "C:\Users\John Smith\proj\build"'
	st_destructive_advisory_once 'cmd //c rd /s /q "C:\Users\John Smith\proj\.claude\worktrees\a"'
	st_destructive_advisory_once 'cmd /c rmdir /s /q "C:\ scratch"'
	st_destructive_never_clears 'cmd /c "rd/s/q C:\\"' 'the root of a Windows drive'
	st_destructive_never_clears 'cmd /c "rmdir /S/Q C:\\"' 'the root of a Windows drive'
	st_destructive_never_clears 'cmd /c "rd //s //q C:\\"' 'the root of a Windows drive'
	st_destructive_never_clears 'cmd /c "del /a:h /s C:\\"' 'the root of a Windows drive'
	st_destructive_never_clears 'cmd /c "@rd /s /q C:\\"' 'the root of a Windows drive'
	st_destructive_never_clears 'cmd /c "call rd /s /q C:\\"' 'the root of a Windows drive'
	st_destructive_never_clears 'cmd /c "if exist C:\\ rd /s /q C:\\"' 'the root of a Windows drive'
	st_destructive_never_clears 'cmd /c "(rd /s /q C:\\)"' 'the root of a Windows drive'
	st_destructive_never_clears 'cmd /c "dir | rd /s /q C:\\"' 'the root of a Windows drive'
	st_destructive_never_clears 'cmd /c "dir || rd /s /q C:\\"' 'the root of a Windows drive'
	st_destructive_never_clears 'cmd /c "rd /s /q C:\\>nul"' 'the root of a Windows drive'
	st_destructive_never_clears 'cmd /c"rmdir /s /q C:\\"' 'the root of a Windows drive'
	st_destructive_never_clears 'C:\Windows\System32\cmd.exe /c "rd /s /q C:\\"' 'the root of a Windows drive'
	st_destructive_never_clears 'cmd /c "if exist \"C:\p\worktrees\a\" rmdir /s /q \"C:\p\worktrees\a\""' 'nested quotes'
	st_destructive_never_clears 'cmd /c "rmdir /s/q \"C:\proj\worktrees\a\""' 'nested quotes'
	st_destructive_advisory_once 'cmd /c "rd /s /q build 2>nul"'
	# Windows spellings the fold must still reach: a collapsed `//c/`, the `\\.\` device prefix,
	# and a `HOME` on a single-letter first component, which was a home before drives were read.
	st_destructive_never_clears 'rm -rf //c/' 'the root of a Windows drive'
	st_destructive_never_clears "rm -rf '\\\\.\\C:\\'" 'the root of a Windows drive'
	HOME=/d/home/bob st_destructive_never_clears 'rm -rf /d/home/bob' 'your home directory'
	HOME=/u/bob st_destructive_never_clears 'git -C /u/bob clean -fdx' 'your home directory'
	# A backslash in a bash operand is usually an escape, never a separator outside a
	# Windows-shaped path: these name files called `*` and `.`, and stay ordinary.
	st_destructive_advisory_once 'rm -rf \*'
	st_destructive_advisory_once 'rm -rf \.'
	st_destructive_advisory_once 'rm -rf ~/\*'
	st_destructive_advisory_once 'rm -rf "\"x\""'
	# Recursive and ordinary is the ordinary advisory, and it names `git worktree remove` when the
	# path is a worktree's. Not recursive, or not a deletion, is no verdict at all.
	st_destructive_advisory_once 'cmd /c "rd /s /q build"'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_reason_names 'git worktree remove --force' 'cmd.exe /c "rd /s /q C:\proj\.claude\worktrees\a"'
	st_destructive_reason_names 'git worktree remove --force' "rm -rf '/c/proj/.claude/worktrees/a'"
	st_destructive_reason_lacks 'git worktree remove --force' 'rm -rf tmp/build'
	st_allowed 'cmd /c "rd /q C:\\"'
	st_allowed 'cmd /c "del C:\x.txt"'
	st_allowed 'cmd /c dir'
	st_allowed 'cmd /c "echo rd /s /q \\"'
	# The target denial now says the respelling is not the way through, because the incident
	# that put a drive on this list was a blocked cleanup retried as a separate `cmd /c rmdir`.
	st_destructive_reason_names 'Do NOT retry this deletion in another spelling' 'rm -rf /'
	# Prose naming the shape is data, never a command: the first design rule.
	st_allowed 'git commit -m "deny cmd /c \"rmdir /s /q \\\"C:\\\"\""'

	# --- the PowerShell arm (AMH ledger row DD039). The same helpers, run through the
	# PowerShell reader, so a PowerShell verdict is held to the assertions a bash one is. The
	# incident command comes first, verbatim but for the user name, as the PowerShell tool
	# received it.
	ST_CHECKER=check_powershell_command st_destructive_never_clears 'cmd /c "rmdir /s /q \"\\?\C:\Users\x\Desktop\CLAUDE CODE\proj\.claude\worktrees\agent-a27e\""' 'nested quotes'
	ST_CHECKER=check_powershell_command st_destructive_never_clears "Remove-Item -Recurse -Force C:\\" 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_destructive_never_clears 'rm -r -fo C:\Users\bob' 'a home directory'
	ST_CHECKER=check_powershell_command st_destructive_never_clears 'ri -r C:\*' 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_destructive_never_clears 'Remove-Item -Path:C:\ -Recurse:$true' 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_destructive_never_clears 'Microsoft.PowerShell.Management\Remove-Item C:\ -Recurse' 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_destructive_never_clears 'Remove-Item -Path $env:USERPROFILE -Recurse' 'your home directory'
	ST_CHECKER=check_powershell_command st_destructive_never_clears 'Remove-Item -LiteralPath $Home -Recurse -Force' 'your home directory'
	ST_CHECKER=check_powershell_command st_destructive_never_clears 'Remove-Item "$env:SystemDrive\" -Recurse' 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_destructive_never_clears 'Get-ChildItem | ForEach-Object { Remove-Item C:\ -Recurse }' 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_destructive_never_clears "& cmd.exe /c rd /s /q D:\\" 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_destructive_never_clears 'Remove-Item C:\ -Recurse -ErrorAction SilentlyContinue 2>&1 | Out-Null' 'the root of a Windows drive'
	# A `git -C` or `--git-dir` statement earlier in the same command, of any verb, leaves the git
	# arm's directory marks set; the deletion after it must not read them as its own and take its
	# first operand for git's directory (AMH ledger row DD064).
	ST_CHECKER=check_powershell_command st_destructive_never_clears "git -C build clean -fdx; Remove-Item -Recurse -Force C:\\" 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_destructive_never_clears "git --git-dir=x --work-tree=y status; Remove-Item -Recurse -Force C:\\" 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_destructive_never_clears "git -C build status; rm -r -fo D:\\" 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_destructive_never_clears "git -C build status; cmd /c rd /s /q C:\\" 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_destructive_never_clears "git -C build status; cmd /c del /s /q C:\\" 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_destructive_never_clears 'git -C build status; Remove-Item -Recurse -Force $HOME' 'your home directory'
	st_destructive_never_clears 'pwsh -c "git -C build status; Remove-Item -Recurse -Force C:\\"' 'the root of a Windows drive'
	# The same leak's other flag: an earlier `npm run` statement must not make the deletion after it
	# claim it matched a package script.
	ST_CHECKER=check_powershell_command st_destructive_reason_lacks 'matched a package SCRIPT NAME' 'npm run build; Remove-Item -Recurse -Force .\build'
	ST_CHECKER=check_powershell_command st_destructive_reason_lacks 'matched a package SCRIPT NAME' 'npm run build; cmd /c rd /s /q build'
	# PowerShell's quoting keeps a quoted path with a space whole, and an ordinary target is the
	# ordinary advisory — with the PowerShell form of the variable paragraph, never the bash one.
	ST_CHECKER=check_powershell_command st_destructive_advisory_once "Remove-Item -LiteralPath 'C:\Users\John Smith\proj\build' -Recurse -Force"
	ST_CHECKER=check_powershell_command st_destructive_advisory_once 'Remove-Item "C:\Users\John Smith\proj\build" -Recurse'
	ST_CHECKER=check_powershell_command st_destructive_advisory_once 'Get-ChildItem C:\tmp | Remove-Item -Recurse -Force'
	ST_CHECKER=check_powershell_command st_destructive_advisory_once 'git clean -fdx'
	ST_CHECKER=check_powershell_command st_destructive_reason_names 'PowerShell variable' 'Remove-Item "$p\build" -Recurse'
	ST_CHECKER=check_powershell_command st_destructive_reason_lacks '${S:?}' 'Remove-Item "$p/build" -Recurse'
	ST_CHECKER=check_powershell_command st_destructive_reason_names 'git worktree remove --force' "Remove-Item 'C:\x\.claude\worktrees\a' -Recurse"
	# A subpath of home written with backslashes is a subpath, not the home; a sub-expression is
	# one target the arm cannot place, never the `$HOME` inside it; and an expression's own
	# command is judged where it runs.
	ST_CHECKER=check_powershell_command st_destructive_advisory_once 'Remove-Item -Recurse -Force "$env:USERPROFILE\AppData\Local\Temp\build"'
	ST_CHECKER=check_powershell_command st_destructive_advisory_once 'Remove-Item -Recurse -Force ~\proj\build'
	ST_CHECKER=check_powershell_command st_destructive_advisory_once "Remove-Item (Join-Path \$env:USERPROFILE '.cache\\pip') -Recurse -Force"
	ST_CHECKER=check_powershell_command st_destructive_advisory_once "Remove-Item -Path (Join-Path C:\\ 'tmp\\x') -Recurse"
	ST_CHECKER=check_powershell_command st_destructive_never_clears '$null = Remove-Item C:\ -Recurse -Force' 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_destructive_never_clears '$r=Remove-Item -Recurse -Force $HOME' 'your home directory'
	ST_CHECKER=check_powershell_command st_destructive_never_clears '[void](Remove-Item C:\ -Recurse)' 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_destructive_never_clears '$o = cmd /c "rd /s /q C:\"' 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_destructive_never_clears 'Remove-Item ${HOME} -Recurse -Force' 'your home directory'
	ST_CHECKER=check_powershell_command st_destructive_never_clears 'Remove-Item -Recurse -Force ${env:USERPROFILE}' 'your home directory'
	ST_CHECKER=check_powershell_command st_destructive_never_clears 'Remove-Item -Path build,C:\ -Recurse' 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_destructive_never_clears "Remove-Item -Rec C:\\" 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_destructive_never_clears 'Remove-Item -LiteralPath:C:\ -Recurse' 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_destructive_never_clears 'Remove-Item -Recurse C:\ -WhatIf:$false' 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_destructive_never_clears $'Remove-Item C:\\ `\r\n -Recurse -Force' 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_blocked '$o = git push --force origin main'
	ST_CHECKER=check_powershell_command st_blocked '(git push --force origin main)'
	ST_CHECKER=check_powershell_command st_blocked 'Write-Output (git push -f origin main)'
	ST_CHECKER=check_powershell_command st_blocked '$null = git push origin HEAD:main 2>&1'
	ST_CHECKER=check_powershell_command st_blocked '[string]$o = git push --force origin main'
	ST_CHECKER=check_powershell_command st_blocked '& git push --force origin main'
	# Pipeline input: the paths a listing names are the targets, and two pipelines aimed at
	# different places are two decisions, never one empty key.
	ST_CHECKER=check_powershell_command st_destructive_never_clears 'Get-ChildItem C:\ | Remove-Item -Recurse -Force' 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_destructive_never_clears 'gci $HOME | ri -r' 'your home directory'
	ST_CHECKER=check_powershell_command st_destructive_rearms_per_target 'Get-ChildItem C:\tmp\build | Remove-Item -Recurse -Force' 'Get-ChildItem C:\tmp\other | Remove-Item -Recurse -Force'
	# A value assigned from a here-string is not a command, and the statement after it still is.
	ST_CHECKER=check_powershell_command st_destructive_never_clears $'$x = @\'\nsome text, a lot of it\n\'@\nRemove-Item C:\\ -Recurse' 'the root of a Windows drive'
	ST_CHECKER=check_powershell_command st_allowed $'$x = @\'\nRemove-Item C:\\ -Recurse\n\'@\nSet-Content f.txt $x'
	# An unterminated string is PowerShell's error to report; the words before it are judged.
	ST_CHECKER=check_powershell_command st_allowed 'Write-Output "unterminated'
	ST_CHECKER=check_powershell_command st_destructive_never_clears 'Remove-Item C:\ -Recurse; Write-Output "x' 'the root of a Windows drive'
	# Not recursive, a dry run, prose, comments and a here-string are no verdict at all.
	ST_CHECKER=check_powershell_command st_allowed 'Remove-Item C:\x.txt'
	ST_CHECKER=check_powershell_command st_allowed 'Remove-Item C:\ -Recurse -WhatIf'
	ST_CHECKER=check_powershell_command st_allowed 'Remove-Item C:\ -Recurse:$false'
	ST_CHECKER=check_powershell_command st_allowed 'git commit -m "Remove-Item C:\ -Recurse; cmd /c rd /s /q C:\"'
	ST_CHECKER=check_powershell_command st_allowed 'Write-Output '"'"'it'"''"'s fine'"'"'; Get-ChildItem'
	ST_CHECKER=check_powershell_command st_allowed '# Remove-Item C:\ -Recurse'
	ST_CHECKER=check_powershell_command st_allowed $'<# notes\nRemove-Item C:\\ -Recurse\n#>\nGet-Date'
	ST_CHECKER=check_powershell_command st_allowed $'$x = @\'\nRemove-Item C:\\ -Recurse\n\'@'
	# The bash rails reach PowerShell statements re-quoted word for word: the push rail, and the
	# interpreter advisory on a program holding single quotes.
	ST_CHECKER=check_powershell_command st_blocked 'git push --force origin main'
	ST_CHECKER=check_powershell_command st_blocked 'Set-Location C:\x; git push origin HEAD:main'
	ST_CHECKER=check_powershell_command st_interpreter_advisory_once 'python3 -c "import shutil; shutil.rmtree('"'"'x'"'"')"' rmtree
	# From bash, `powershell -Command` and `pwsh -c` hand their text to the PowerShell reader,
	# read with bash's own quoting so the single quotes inside survive.
	st_destructive_never_clears "pwsh -c 'Remove-Item C:\\ -Recurse -Force'" 'the root of a Windows drive'
	st_destructive_never_clears "powershell -NoProfile -Command \"cmd /c 'rmdir /s /q C:\\'\"" 'the root of a Windows drive'
	st_destructive_never_clears 'powershell.exe -ExecutionPolicy Bypass -Command "Remove-Item $env:USERPROFILE -Recurse"' 'your home directory'
	st_destructive_advisory_once "powershell -Command \"Remove-Item 'C:\\Users\\John Smith\\x' -Recurse\""
	st_allowed "git commit -m 'powershell -Command \"Remove-Item C:\\ -Recurse\"'"
	st_allowed 'pwsh ./cleanup.ps1'
	# Windows PowerShell 5.1 reads a bare first argument as a command; pwsh 7 reads it as a file.
	st_destructive_never_clears 'powershell "Remove-Item C:\ -Recurse"' 'the root of a Windows drive'
	st_allowed 'pwsh "Remove-Item C:\ -Recurse"'
	st_destructive_never_clears 'git -C ~ clean -fd -- "?*"' 'your home directory'
	st_destructive_never_clears 'git --work-tree="$HOME" clean -fd -- "*/"' 'your home directory'
	st_destructive_never_clears 'git -C ~ clean -fd :/' 'your home directory'
	st_destructive_never_clears 'git -C /tmp -C / clean -fd' 'the filesystem root'
	st_destructive_never_clears 'git -C proj clean -fd -- "$HOME"' 'your home directory'
	st_destructive_never_clears 'git --git-dir="$HOME/.cfg" --work-tree="$HOME" clean -fd' 'your home directory'
	st_destructive_never_clears 'git -C "$HOME" rm -r -f .' 'your home directory'
	# A pathspec under a `--work-tree` is read from the top of that tree when git runs from
	# outside it, so `.` there is the whole tree — and a pathspec inside it is still ordinary.
	st_destructive_never_clears 'git --git-dir="$HOME/.cfg" --work-tree="$HOME" clean -fdx -- .' 'your home directory'
	st_destructive_never_clears 'git --work-tree="$HOME" rm -r -f .' 'your home directory'
	st_destructive_advisory_once 'git --work-tree="$HOME" clean -fd -- build'
	rm -f -- "$self_destructive_advisory_state"
	# Where the placement deliberately matches `rm`'s boundaries rather than out-reaching
	# them: a pathspec that is only a variable is a path this guard cannot expand (`rm -rf
	# "$HOME"/$X` is advised, not denied), and `..` is outside the fold for both verbs.
	st_destructive_advisory_once 'git -C "$HOME" clean -fd -- $X'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'git -C ~ -C .. clean -fd'
	rm -f -- "$self_destructive_advisory_state"
	# One catastrophic operand condemns the whole segment list, which is the direction that
	# matters: a command that deletes a scratch path AND the root is not half safe.
	st_destructive_never_clears 'rm -rf tmp/x && rm -rf /' 'the filesystem root'
	# The refusal has to keep saying what it does NOT cover. A permanent denial is the most
	# authoritative thing this guard ever prints, and the reading it invites — "the dangerous
	# ones are handled" — is the one that gets a tree deleted through an interpreter.
	st_destructive_never_clears 'rm -rf /' 'behind a shell string or an interpreter'
	# And it must name the SHELL STRING, not just the other-language interpreter. A reader who
	# maps "interpreter" onto Python alone walks straight into `bash -c`, which is the wrapper
	# an agent is likeliest to type next and which this rail does not see.
	st_destructive_never_clears 'rm -rf /' 'bash -c'
	# The boundaries of the list, all of which must stay ORDINARY one-time advisories. Each is
	# a deliberate exclusion rather than an oversight, and this is where that is recorded:
	# a subdirectory of home is ordinary work, `/etc` is outside the list (see the header),
	# a revision operand is not a path, and `.` is how half the repository's own commands
	# address the work tree.
	st_destructive_advisory_once 'rm -rf "$HOME/scratch"'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf ~/scratch'
	rm -f -- "$self_destructive_advisory_state"
	# Another account's SUBDIRECTORY is the same ordinary case. A `case` glob's `*` crosses
	# `/`, so the bare-`~name` arm once read this as the whole home and denied it forever.
	st_destructive_advisory_once 'rm -rf ~user/scratch'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf ~user/scratch/*'
	rm -f -- "$self_destructive_advisory_state"
	# `..` is outside the fold, as the refusal text says, so a tilde operand that climbs out
	# of a home directory keeps the ordinary advisory like every other `..` spelling. Pinned
	# so that is a recorded boundary, not a gap the `~name/sub` arm happened to open.
	st_destructive_advisory_once 'rm -rf ~/..'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf ~user/..'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf /etc'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf .'
	rm -f -- "$self_destructive_advisory_state"
	# The fold strips a trailing glob only from a rooted or tilde'd operand, and these two are
	# why. `rm -rf *` and `rm -rf build*` name whatever directory the command is standing in,
	# which this guard cannot see; folding them to the root would deny the commonest deletion
	# there is, permanently and on no evidence.
	st_destructive_advisory_once 'rm -rf *'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf build*'
	rm -f -- "$self_destructive_advisory_state"
	# The fixpoint keeps every one of those boundaries. A glob and a separator under a directory
	# off the list fold to that directory and no further; an unanchored glob stays unanchored
	# however many separators follow it; a component of `?` alone matches only names that long;
	# and `..` stays outside the fold after a glob as it does after a name.
	st_destructive_advisory_once 'rm -rf /tmp/*/'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf */'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf ~/scratch/*/'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf ~/build*/'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf ~/??'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf ~/*/..'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'git -C ~ clean -fd -- "build/*/"'
	rm -f -- "$self_destructive_advisory_state"
	# A glob that matches every hidden entry is the directory, as `.*` is: `.?*` and `.??*`
	# skip only `..` and the shortest names, `[!.]` is the `?` that `*` already is about a
	# leading dot, and git's pathspec lands under its `-C` (AMH ledger row DD044).
	st_destructive_never_clears 'rm -rf ~/.?*' 'your home directory'
	st_destructive_never_clears 'rm -rf ~/.??*' 'your home directory'
	st_destructive_never_clears 'rm -rf ~/.[!.]*' 'your home directory'
	st_destructive_never_clears 'rm -rf ~/.[^.]*' 'your home directory'
	st_destructive_never_clears 'rm -rf /[!.]*' 'the filesystem root'
	st_destructive_never_clears 'rm -rf "$HOME"/.?*/' 'your home directory'
	st_destructive_never_clears "git -C ~ clean -fdx -- '.?*'" 'your home directory'
	# ...and a glob that matches only SOME entries deletes part of the directory, so it keeps
	# the advisory: a named prefix, any other bracket, a dot and one `?`, and `..` behind a dot.
	st_destructive_advisory_once 'rm -rf ~/.c*'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf /[a-m]*'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf ~/[!.a]*'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf ~/.?'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf ~/..*'
	rm -f -- "$self_destructive_advisory_state"
	# A brace expansion is the words it expands to. Two subdirectories of home are two ordinary
	# targets; an empty alternative, a glob alternative, a nested one or a listed directory
	# among them is the denial. The `{` inside a word is not a command group, so the segment
	# reaches this list whole — split there, the first form read as `rm -rf ~/` and was denied
	# forever — while a `{` standing as a word still opens a group whose commands are judged.
	st_destructive_advisory_once 'rm -rf ~/{.cache,.npm}'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf "${HOME}"/{a,b}'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_never_clears 'rm -rf ~/{,.cache}' 'your home directory'
	st_destructive_never_clears 'rm -rf ~/{*,.*}' 'your home directory'
	st_destructive_never_clears 'rm -rf ~/{a,{b,}}' 'your home directory'
	st_destructive_never_clears 'rm -rf /{tmp,home}' 'the directory holding every home directory'
	st_destructive_never_clears 'rm -rf ~/{.cache,.npm} ~/{,x}' 'your home directory'
	st_destructive_never_clears '{ rm -rf /; }' 'the filesystem root'
	st_blocked '{ git push --force origin main;}'
	st_blocked '{>/dev/null git push --force origin main; }'
	st_blocked 'true&&{</dev/null printenv;}'
	st_blocked 'echo {a,b}x && git push --force origin main'
	st_destructive_advisory_once '{ rm -rf /tmp/x;}'
	rm -f -- "$self_destructive_advisory_state"
	# Where bash expands nothing, nothing is expanded: a `{home}` with no comma and an escaped
	# brace are literal names, and `cmd.exe` reads braces as characters of a path. An escaped
	# `}` inside a list is a character of one alternative, not its end.
	st_destructive_advisory_once 'rm -rf /{home}'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf \{,/}'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_never_clears 'rm -rf ~/{a\},}' 'your home directory'
	st_destructive_advisory_once 'cmd /c "rd /s /q C:/{,x}"'
	rm -f -- "$self_destructive_advisory_state"
	# A brace that is not a word of its own is never a reserved word, whether or not it
	# expands: a `{` ending a name, a `}` ending or starting one, are characters of that name.
	st_destructive_advisory_once 'rm -rf ~/{ x'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf ~/}x'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'rm -rf ~/}'
	rm -f -- "$self_destructive_advisory_state"
	st_allowed 'echo }rm -rf ~'
	# A brace is not an operator, so the `}` after a closing one is still part of the word:
	# `~/{a,}}` is `~/a}` and `~/}`, and neither is home.
	st_destructive_advisory_once 'rm -rf ~/{a,}}'
	rm -f -- "$self_destructive_advisory_state"
	# `[!.]` is "not a dot" to bash alone; to PowerShell it is a set, and to `cmd.exe` text.
	st_destructive_advisory_once 'cmd /c "del /s /q C:\[!.]*"'
	rm -f -- "$self_destructive_advisory_state"
	# The expansion judges at most BRACE_ALTERNATIVE_CAP words, and a word past it keeps the
	# advisory — a recorded boundary, as is an operand with more braces than BRACE_COUNT_CAP.
	# The empty alternative that names home is first in one list and past the cap in the other.
	st_destructive_never_clears "rm -rf ~/{$(printf ',x%.0s' {1..300})}" 'your home directory'
	st_destructive_advisory_once "rm -rf ~/{$(printf 'x,%.0s' {1..300})}"
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once "rm -rf ~/{,$(printf '{x}%.0s' {1..65})}"
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once "rm -rf ~/{,$(printf 'x%.0s' {1..1030})}"
	rm -f -- "$self_destructive_advisory_state"
	rm -f -- "$self_destructive_advisory_state"
	# The catastrophic gate reads THIS segment's verb. An earlier deleting segment must not
	# lend its property to a later verb that deletes nothing: `git worktree add` overwrites,
	# the advisory says so, and a permanent denial calling it a deletion would be false in the
	# one verdict no rerun can clear.
	st_destructive_advisory_once 'rm -rf build && git worktree add "$HOME" HEAD'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'git reset --hard "$HOME"'
	rm -f -- "$self_destructive_advisory_state"

	# Distinct verbs are distinct targets: clearing one must not clear another.
	st_destructive_rearms_per_target 'git reset --hard "$A"' 'git checkout -f "$A"'
	st_destructive_rearms_per_target 'git worktree add "$A" HEAD' 'git worktree remove "$A"'

	# The escape hatch, and the reason the gate is not `$` alone. Dropping the operand to
	# silence a complaint about the operand must NOT buy silence for a STRICTLY more
	# destructive command: bare `git reset --hard` discards every uncommitted change.
	st_destructive_advisory_once 'git reset --hard'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'git restore .'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'git checkout -f .'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'git restore :/'
	rm -f -- "$self_destructive_advisory_state"
	# A path arriving through a global option is still the target the command is aimed at.
	# git treats `-C ''` as a no-op, so an empty variable here silently redirects the whole
	# command at the CURRENT repository.
	st_destructive_advisory_once 'git -C "$ROOT_DIR" reset --hard HEAD'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'git --work-tree="$W" checkout -f main'
	rm -f -- "$self_destructive_advisory_state"
	# The two verbs the dispatch table left out once it stopped being `clean`-only.
	st_destructive_advisory_once 'git rm -r -f "$X"'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'git worktree move "$A" "$B"'
	rm -f -- "$self_destructive_advisory_state"

	# The advisory must not assert a mechanism the command does not have. A REVISION
	# operand cannot become an absolute path: `git reset --hard /main` is an unknown-revision
	# error, not a deletion of `/main`. The rootish paragraph is therefore forbidden here and
	# required for a real path operand — both directions, or the exclusion is untested.
	st_destructive_reason_lacks 'is empty the command addresses an absolute path' \
		'git reset --hard "$UPSTREAM/main"'
	st_destructive_reason_lacks 'is empty the command addresses an absolute path' \
		'git checkout -f "$REMOTE/branch"'
	st_destructive_reason_names 'print the expansion before you rerun' 'git reset --hard "$UPSTREAM/main"'
	st_destructive_reason_names 'is empty the command addresses an absolute path' 'rm -rf "$S/base"'
	# A verb that deletes nothing must not be described as deleting. `git worktree add` is
	# the incident's own command, and it is the one most able to teach an agent that this
	# rail lies.
	st_destructive_reason_lacks 'may delete guard fixtures' 'git worktree add "$TEMP_WT" HEAD'
	st_destructive_reason_lacks 'renaming or relocating the target' 'git reset --hard "$BASE"'
	st_destructive_reason_names 'overwrites or discards working-tree state' 'git reset --hard "$BASE"'
	st_destructive_reason_names 'may delete guard fixtures' 'rm -rf "$S/base"'

	# The downstream incident, in three fixtures. A spent advisory must NOT cover a new
	# target; the same target twice must still proceed; and the advisory must name the
	# empty-variable failure mode rather than a way around itself.
	st_destructive_rearms_per_target 'rm -rf tmp/build' 'rm -rf "$S/base"'
	st_destructive_rearms_per_target 'git clean -fdx' 'rm -rf src'
	st_destructive_reason_names 'is empty the command addresses an absolute path' 'rm -rf "$S/base"'
	st_destructive_reason_names 'print the expansion before you rerun' 'rm -rf tmp/$BUILD'
	st_destructive_reason_names 'renaming or relocating the target' 'rm -rf tmp/build'

	# The parser rewrite: `--` stopped the scan before, so the operands after it were never
	# recorded and every post-`--` deletion shared one signature. Advised-then-allowed alone
	# cannot see that; only a rearm across two different post-`--` paths can.
	st_destructive_rearms_per_target 'rm -rf -- a' 'rm -rf -- b'
	st_destructive_rearms_per_target 'git clean -fd -- a' 'git clean -fd -- b'
	# Scanning every segment rather than stopping at the first destructive one. With the
	# short-circuit restored, the second command inherits the first's cleared verdict and
	# `rm -rf /etc` runs unadvised.
	st_destructive_rearms_per_target 'rm -rf tmp/x' 'rm -rf tmp/x && rm -rf /etc'
	# The kind prefix. Without it an operand-less `rm` and a pathspec-less `git clean`
	# collapse into one signature, and a spellable sentinel could be typed by hand.
	st_destructive_rearms_per_target 'rm -rf' 'git clean -fdx'
	st_destructive_rearms_per_target 'git clean -fdx' 'rm -rf "<work tree>"'
	# Quoting the operands before joining them. `a b` as one target and as two are
	# different deletions; a flattened signature let either clear the other.
	st_destructive_rearms_per_target 'rm -rf a b' 'rm -rf "a b"'
	st_destructive_same_target_set 'rm -rf a b' 'rm -rf b a'
	# The guarded rewrite the advisory now ASKS for must count as the rerun, not as a new
	# deletion — otherwise the rail charges a second turn for doing what it just told the
	# session to do, and the cheapest way out stays the sidestep it is trying to stop.
	st_destructive_same_target_set 'rm -rf $d/build' 'rm -rf -- "${d:?}/build"'
	st_destructive_same_target_set 'rm -rf "${d}/build"' 'rm -rf $d/build'
	st_destructive_same_target_set 'rm -rf "${d:?set d}/build"' 'rm -rf $d/build'
	# Unquoted brace expansions stay intact too: two different variable targets must not
	# share the bare `$` signature and silence one another, and the rootish paragraph must
	# survive on the spelling most exposed to an empty-variable expansion.
	st_destructive_rearms_per_target 'rm -rf ${scratch}/x' 'rm -rf ${root}/y'
	st_destructive_reason_names 'BEGINS with a variable' 'rm -rf ${d}/build'
	# Parameter expansion nesting does not turn its braces into command separators.
	st_destructive_rearms_per_target 'rm -rf ${scratch:-${fallback}}/x' 'rm -rf ${root}/y'
	# ...and the SUBSTITUTING forms must not fold, because they can address a path the bare
	# variable never would. `${d:-/tmp}` with an empty `d` deletes `/tmp`, not `$d`.
	st_destructive_rearms_per_target 'rm -rf "${d:-/tmp}/x"' 'rm -rf $d/x'
	st_destructive_rearms_per_target 'rm -rf "${d:+alt}/x"' 'rm -rf $d/x'
	# The report distinguishes the two outcomes the rail can actually observe.
	st_advisory_report 'rm -rf /tmp/abandoned' 'rm -rf /tmp/resumed'

	# --- the data-plane tier
	# The earned shape first, then its siblings. Each must be advised ONCE and proceed on the
	# rerun, exactly like the filesystem tier.
	st_destructive_advisory_once 'supabase db reset'
	st_destructive_advisory_once 'prisma migrate reset'
	st_destructive_advisory_once 'prisma db push --accept-data-loss'
	st_destructive_advisory_once 'prisma db push --force-reset'
	st_destructive_advisory_once 'rails db:drop'
	st_destructive_advisory_once 'rake db:reset'
	st_destructive_advisory_once 'bin/rails db:schema:load'
	st_destructive_advisory_once 'dropdb app_production'
	st_destructive_advisory_once 'psql -c "DROP DATABASE app"'
	st_destructive_advisory_once 'psql --command="TRUNCATE users"'
	st_destructive_advisory_once 'psql -h db -c "drop schema public cascade"'
	# Every `-c`, not the first: a harmless leading statement must not shelter the one behind
	# it. Both were allowed until the scan stopped breaking at the first match.
	st_destructive_advisory_once 'psql -c "SELECT 1" -c "DROP DATABASE app"'
	st_destructive_advisory_once 'psql -c "SELECT 1 FROM t" -c "TRUNCATE users"'
	# Bundled short options are how psql is actually written, and a pattern anchored on `c` in
	# position two saw none of these.
	st_destructive_advisory_once 'psql -Atc "TRUNCATE users"'
	st_destructive_advisory_once 'psql -qc "DROP DATABASE app"'
	st_destructive_advisory_once 'psql -d app -Xc "DROP SCHEMA public CASCADE"'
	st_destructive_advisory_once 'psql -c "BEGIN; TRUNCATE users"'
	# Package runners are the real invocation. Without the runner strip every one of these
	# reaches the filesystem arms as a command called `npx` and is silently allowed.
	st_destructive_advisory_once 'npx prisma migrate reset'
	st_destructive_advisory_once 'npx --yes prisma migrate reset'
	st_destructive_advisory_once 'pnpm exec prisma migrate reset'
	st_destructive_advisory_once 'pnpm dlx prisma migrate reset'
	st_destructive_advisory_once 'pnpm prisma migrate reset'
	st_destructive_advisory_once 'yarn prisma migrate reset'
	st_destructive_advisory_once 'bunx supabase db reset'
	st_destructive_advisory_once 'bun x supabase db reset'
	# ...and the wrappers the shared prefix loop already strips still work through it.
	st_destructive_advisory_once 'cd apps/api && supabase db reset'
	# The FALSE-POSITIVE direction, which is what decides whether this tier survives contact
	# with a real session. These are the everyday commands in the same tools, and a rail that
	# advises them is one an agent learns to skim — taking `rm -rf` down with it.
	st_allowed 'supabase start'
	st_allowed 'supabase db diff'
	st_allowed 'supabase db push'
	st_allowed 'supabase migration new add_users'
	st_allowed 'prisma migrate dev'
	st_allowed 'prisma migrate deploy'
	st_allowed 'prisma generate'
	st_allowed 'npx prisma db push'
	st_allowed 'rails db:migrate'
	st_allowed 'rake db:seed'
	st_allowed 'rails server'
	st_allowed 'psql -c "SELECT count(*) FROM users"'
	st_allowed 'psql -f migrate.sql'
	st_allowed 'psql'
	# The verb NAMED but not performed. Every one of these is a read, and every one of them was
	# advised while the scan matched the word anywhere in the statement — a fail-CLOSED false
	# positive on `SELECT`, in the arm whose own comment refuses `DELETE FROM` for crying wolf.
	st_allowed 'psql -c "SELECT * FROM truncate_log"'
	st_allowed 'psql -c "EXPLAIN SELECT * FROM truncate_metrics"'
	st_allowed "psql -c \"SELECT id FROM audit WHERE action = 'truncate'\""
	st_allowed 'psql -c "\d truncate_log"'
	st_allowed 'pnpm run build'
	st_allowed 'createdb app_test'
	# Quoted prose naming the verb is DATA — the D007 class, one tier down. A commit message
	# about this rail must not trip it.
	st_allowed 'git commit -m "guard supabase db reset and dropdb"'
	# Each tool is its own decision, and so is each explicitly named target. Sharing one
	# signature across the tier would mean the first reset of a session buys silence for every
	# later one, in a different ecosystem, against a different database.
	st_destructive_rearms_per_target 'supabase db reset' 'prisma migrate reset'
	st_destructive_rearms_per_target 'supabase db reset --local' 'supabase db reset --linked'
	st_destructive_rearms_per_target 'dropdb scratch' 'dropdb app_production'
	# The permutation that defeated the rearm: a value-taking flag whose value was recorded as
	# if it were the database name, then sorted, made these two the SAME signature — so
	# clearing the one that drops `scratch` cleared the one that drops `prod`.
	st_destructive_rearms_per_target 'dropdb -U prod scratch' 'dropdb -U scratch prod'
	# The other half of that fix, pinned as the ACCEPTED MISS it is rather than left to be
	# discovered: consuming a flag's value means the value no longer discriminates either, so
	# the same database name on two different hosts is one signature and one advisory. Naming
	# the host would discriminate, and this rail does not record operand values. The advisory's
	# own text is what covers this — it asks which database the command resolves to, and the
	# host is part of that answer.
	st_destructive_same_target_set 'dropdb -h prod.example.internal app' \
		'dropdb -h staging.example.internal app'
	# The advisory says the thing this tier exists to say, and does NOT say the things that are
	# only true of a path. "may delete guard fixtures" and the absolute-path mechanism are both
	# false of a database reset, and an agent that catches a rail being confidently wrong has a
	# correct reason to dismiss the next one too.
	st_destructive_reason_names 'WHICH database this hits is not in the command' 'supabase db reset'
	st_destructive_reason_names 'destroys DATABASE state' 'supabase db reset'
	st_destructive_reason_names 'a flag is a claim in the command text' 'supabase db reset --local'
	st_destructive_reason_lacks 'may delete guard fixtures' 'supabase db reset'
	st_destructive_reason_lacks 'overwrites or discards working-tree state' 'supabase db reset'
	# The operand carries a `/`, which is what makes this fixture able to fail: `dropdb "$DB"`
	# never sets ROOTISH with or without the exemption, so it asserted nothing.
	st_destructive_reason_lacks 'is empty the command addresses an absolute path' 'dropdb "$D/x"'
	st_destructive_reason_lacks 'renaming or relocating the target' 'supabase db reset'
	# A command that is BOTH gets both paragraphs. Folding the data-plane text into the path
	# chain drops whichever one loses, and the deletion half of this command is no less real
	# for the reset half being scarier.
	st_destructive_reason_names 'is empty the command addresses an absolute path' \
		'rm -rf "$S/base" && supabase db reset'
	st_destructive_reason_names 'WHICH database this hits is not in the command' \
		'rm -rf "$S/base" && supabase db reset'
	# The runner strip widens the FILESYSTEM arms too, which is a behaviour change and gets
	# fixtures rather than a comment asserting it did not happen.
	st_destructive_advisory_once 'npx rm -rf /tmp/x'
	st_destructive_advisory_once 'pnpm exec git clean -fdx'
	# A runner option that takes a value names a package, not a command.
	st_destructive_advisory_once 'npx -p prisma@5 prisma migrate reset'

	# --- `xargs`, read through by this rail alone (AMH ledger row DD062). The reported
	# incident's own pipeline first: its targets came from input xargs split at a space.
	st_destructive_advisory_once 'find ~/Library/Application\ Support/AgentThreads/channels -name "test-*" -type f | xargs -n1 dirname | sort -u | xargs rm -rf'
	st_destructive_advisory_once 'xargs -0 rm -rf < list.txt'
	# The option grammar: a value attached inside a cluster, a value as the next word, a GNU
	# long option shortened to a unique prefix with its value as the next word, a replacement
	# string, the end of options, and a prefix on either side of xargs.
	st_destructive_advisory_once 'find . -print0 | xargs -0n1 rm -rf'
	st_destructive_advisory_once 'xargs -n 1 -P 4 rm -rf'
	st_destructive_advisory_once 'xargs --max-a 1 rm -rf'
	st_destructive_advisory_once 'xargs -I {} rm -rf {}'
	st_destructive_advisory_once 'xargs --max-args=1 rm -rf'
	st_destructive_advisory_once 'xargs --delimiter '"'"'\n'"'"' rm -rf'
	# The two spellings the advisory itself recommends must reach the verb.
	st_destructive_advisory_once 'xargs -d '"'"'\n'"'"' rm -rf'
	st_destructive_advisory_once 'find . -print0 | xargs -0 rm -rf'
	# BSD's value-taking `-J`, and GNU's `-i`, whose value is attached only.
	st_destructive_advisory_once 'xargs -J % rm -rf % dest'
	st_destructive_advisory_once 'xargs -i rm -rf {}'
	st_destructive_advisory_once 'gxargs rm -rf'
	# `--` and the long-option fallback agree on this spelling; the arm matters only for a
	# command whose name starts with `-`.
	st_destructive_advisory_once 'xargs -- rm -rf'
	st_destructive_advisory_once 'sudo xargs rm -rf'
	st_destructive_advisory_once 'xargs sudo rm -rf'
	# The git verbs armed only on an unknown target are armed behind xargs, which adds operands —
	# including after a literal one, which alone would leave them silent.
	st_destructive_advisory_once 'xargs -I{} git checkout -f {}'
	st_destructive_advisory_once 'xargs -0 git rm -r -f'
	# A literal operand written after the verb is still judged against the target list.
	st_destructive_never_clears 'xargs rm -rf ~' 'your home directory'
	# A redirection is not a word bash passes, wherever it sits: before the command word it hid
	# the deletion from this rail, permanent denials included, and between `xargs` and its
	# command it hid the verb (AMH ledger row DD067).
	st_destructive_never_clears '< list.txt rm -rf ~' 'your home directory'
	st_destructive_never_clears '2>/dev/null rm -rf /' 'the filesystem root'
	st_destructive_never_clears '0<x xargs rm -rf ~' 'your home directory'
	st_destructive_advisory_once '< list.txt xargs rm -rf'
	st_destructive_advisory_once 'xargs 2>/dev/null rm -rf'
	st_destructive_advisory_once '>log git clean -fdx'
	st_allowed '< list.txt xargs rm -f'
	st_allowed '2>/dev/null rm -f build >log'
	st_destructive_reason_names 'This runs behind `xargs`' 'find a | xargs rm -rf'
	st_destructive_reason_lacks 'This runs behind `xargs`' 'rm -rf a'
	# Keyed on the command text: clearing one pipeline does not clear another, which a key
	# built from the operands alone — none here — would have.
	st_destructive_rearms_per_target 'find a -type d | xargs rm -rf' 'find b -type d | xargs rm -rf'
	ST_CHECKER=check_powershell_command st_destructive_rearms_per_target \
		'Get-ChildItem a | xargs rm -rf' 'Get-ChildItem b | xargs rm -rf'
	# A nested scan must not clear the outer segment's xargs reading: the `git status` here is
	# judged as its own segment before the deletion beside it.
	st_destructive_rearms_per_target 'find a | xargs pwsh -c "git status; Remove-Item -Recurse -Force x"' \
		'find b | xargs pwsh -c "git status; Remove-Item -Recurse -Force x"'
	# Nor may one segment's xargs reach a later segment or statement that has none.
	st_destructive_reason_lacks 'This runs behind `xargs`' 'ls | xargs echo && rm -rf build'
	ST_CHECKER=check_powershell_command st_destructive_reason_lacks 'This runs behind `xargs`' \
		'echo a | xargs echo; Remove-Item -Recurse -Force x'
	# The guarded rewrite the advisory asks for is the rerun, not a second prompt.
	st_destructive_same_target_set 'find a | xargs rm -rf "$D/x"' 'find a | xargs rm -rf "${D:?}/x"'
	# The two comment readings hand over different operands for this command; one rerun must
	# still clear it.
	st_destructive_advisory_once "find c | xargs rm -rf # don't keep these"
	st_destructive_xargs_unkeyable 'find a | xargs rm -rf'
	# Not a deletion: the verb lacks a flag, or xargs runs something else.
	st_allowed 'xargs rm -f'
	st_allowed 'xargs -n1 dirname'
	st_allowed 'xargs echo rm -rf'
	st_allowed 'find . -name "*.o" | xargs grep foo'
	st_allowed 'git commit -m "guard: read through xargs rm -rf"'
	# Global options come before the subcommand, the way the git arm has always read them.
	st_destructive_advisory_once 'supabase --workdir . db reset'
	st_destructive_advisory_once 'prisma db push --accept-data-loss=true'
	# Which CLOSING paragraph won. The two hazard paragraphs were asserted and the selector
	# below them was not, so reducing its three conditions to one left the suite green.
	st_destructive_reason_names 'that key is weak here by construction' 'supabase db reset'
	st_destructive_reason_lacks 'that key is weak here by construction' \
		'rm -rf "$S/base" && supabase db reset'
	# The rail must not become the disclosure. A connection string is the one operand in this
	# tier that routinely carries a live password, and the signature it would land in is
	# written to a state file and printed by `--advisory-report`.
	st_dataplane_signature_omits_value

	# --- the shapes a reported incident earned, and the everyday commands beside them.
	# `npm run db:push` is the command from the most widely reported incident of this kind, and
	# every arm here saw a command called `npm` until `npm` joined the runner strip. Each runner
	# spelling is its own fixture because each resolves the script name by a different path.
	st_destructive_advisory_once 'npm run db:push'
	st_destructive_advisory_once 'npm run-script db:push'
	st_destructive_advisory_once 'pnpm run db:reset'
	st_destructive_advisory_once 'yarn db:drop'
	st_destructive_advisory_once 'bun run migrate:reset'
	st_destructive_advisory_once 'npm run db:wipe'
	st_destructive_advisory_once 'npm run migrate:fresh'
	# The tool underneath that script. `push` writes the schema diff straight to the database,
	# and the confirmation prisma's equivalent relies on is reported not firing here.
	st_destructive_advisory_once 'drizzle-kit push'
	st_destructive_advisory_once 'npx drizzle-kit push'
	st_destructive_advisory_once 'drizzle-kit push:pg'
	# `npm` in the runner strip widens the filesystem and data-plane arms alike, exactly as
	# `npx` did — a behaviour change with fixtures rather than a comment claiming it did not
	# happen.
	st_destructive_advisory_once 'npm exec prisma migrate reset'
	st_destructive_advisory_once 'npm exec rm -rf /tmp/x'
	# The FALSE-POSITIVE direction. These are the everyday scripts in the same repositories and
	# the everyday verbs in the same tool; a rail that advises them teaches an agent to skim.
	st_allowed 'npm run build'
	st_allowed 'npm run test'
	st_allowed 'npm run dev'
	st_allowed 'npm install'
	st_allowed 'npm ci'
	st_allowed 'npm run db:migrate'
	st_allowed 'npm run db:seed'
	st_allowed 'npm run db:generate'
	st_allowed 'yarn lint'
	st_allowed 'drizzle-kit generate'
	st_allowed 'drizzle-kit migrate'
	st_allowed 'drizzle-kit studio'
	st_allowed 'drizzle-kit check'
	# Absent from the arm: it was kept out while this tier's list was earned by public reports
	# (AMH ledger row DC027), and no change has yet measured it under the bar that replaced
	# that one (AMH ledger row DD074). This pins today's behaviour, not a finding that it is safe.
	st_allowed 'drizzle-kit drop'
	# The name is matched WHOLE. A script whose name merely CONTAINS one of the list is a
	# different script — the D007 class in the arm most exposed to it, since a script name is
	# free text its author chose.
	st_allowed 'npm run build:db:pushdocs'
	st_allowed 'npm run db:push:check'
	st_allowed 'npm run predb:reset'
	# Each script name is its own decision, and so is the tool underneath it: clearing the one
	# that pushes a schema must not clear the one that drops the database.
	st_destructive_rearms_per_target 'npm run db:push' 'npm run db:reset'
	st_destructive_rearms_per_target 'drizzle-kit push' 'npm run db:push'
	# ...and the same script through two runners is the same decision, because the signature is
	# the resolved name rather than the text that reached it.
	st_destructive_same_target_set 'npm run db:push' 'pnpm db:push'
	# The paragraph this arm owes, in BOTH directions and against BOTH of the tier's other
	# kinds — three assertions for three ways it could be wrong, per the N-arms rule that came
	# out of this tier's own review pass. It must fire for a script name, and must NOT fire for
	# a command the guard genuinely understands, or the disclosure stops meaning anything.
	st_destructive_reason_names 'matched a package SCRIPT NAME' 'npm run db:push'
	st_destructive_reason_names 'the check that settles it is reading the script' 'npm run db:push'
	st_destructive_reason_lacks 'matched a package SCRIPT NAME' 'supabase db reset'
	st_destructive_reason_lacks 'matched a package SCRIPT NAME' 'drizzle-kit push'
	# The tier's shared paragraphs still reach the new kinds — a script name resolves a database
	# from the same ambient config, and neither new kind touches a path.
	st_destructive_reason_names 'WHICH database this hits is not in the command' 'npm run db:push'
	st_destructive_reason_names 'destroys DATABASE state' 'drizzle-kit push'
	st_destructive_reason_lacks 'may delete guard fixtures' 'npm run db:push'
	# The disclosure is gated on HOW the command word was resolved, not on which kind it
	# reached, and both halves of that need a fixture. `npm run dropdb` reads a script name and
	# lands on the `dropdb` arm: without the resolution test it was told outright that it
	# "drops a database outright" on the strength of a name nobody read.
	st_destructive_reason_names 'matched a package SCRIPT NAME' 'npm run dropdb'
	st_destructive_reason_names 'matched a package SCRIPT NAME' 'yarn run db:drop'
	st_destructive_reason_lacks 'matched a package SCRIPT NAME' 'npm exec dropdb app'
	st_destructive_reason_lacks 'matched a package SCRIPT NAME' 'npm exec rm -rf /tmp/x'
	# ...and the lead sentence follows the same fact, because asserting "this command destroys
	# DATABASE state" and then admitting the script was never read is a contradiction inside one
	# advisory. Both directions: hedged for a name, flat for a command the guard understands.
	st_destructive_reason_names 'MAY destroy DATABASE state' 'npm run db:push'
	st_destructive_reason_lacks 'destroys DATABASE state' 'npm run db:push'
	st_destructive_reason_lacks 'MAY destroy DATABASE state' 'supabase db reset'
	# The prisma flag a public report earned: an agent pointed `--shadow-database-url` at
	# production and prisma reset what the flag named. Every other `migrate` subcommand stays
	# silent without it, which is the whole false-positive budget for this arm.
	st_destructive_advisory_once 'prisma migrate diff --shadow-database-url postgres://scratch'
	st_destructive_advisory_once 'npx prisma migrate dev --shadow-database-url=postgres://scratch'
	st_allowed 'prisma migrate diff --from-empty --to-schema-datamodel schema.prisma'
	st_allowed 'prisma migrate status'
	# The dialect spellings are ENUMERATED, so the kind can never carry command text. A glob
	# here let a crafted operand spell another command's signature and clear its advisory.
	st_allowed 'drizzle-kit push:x'
	st_allowed 'drizzle-kit push:'
	# The workspace flags, whose values were being read as the subcommand — six silent
	# spellings of the incident's own command in a monorepo, before and after `run`.
	st_destructive_advisory_once 'npm -w api run db:push'
	st_destructive_advisory_once 'npm --prefix ./app run db:push'
	st_destructive_advisory_once 'npm run -w api db:push'
	st_destructive_advisory_once 'pnpm -F api db:push'

	# The subagent-spawn speed bump blocks once, allows the deliberate rerun, then rearms for
	# the next spawn. That direction is load-bearing: a burst must not inherit silence from
	# the first spawn, while the immediate rerun still permits the ONE blocking reviewer.
	st_subagent_advisory_once
	# The advisory must not claim a check it cannot perform. A pre-spawn hook sees one spawn
	# and knows nothing about what else is running; prose asserting otherwise is the class
	# this harness keeps a row about, and the negative fixture is what keeps a later edit from
	# quietly upgrading the claim.
	st_subagent_reason_names 'it cannot see whether anything was already running'
	st_subagent_reason_names 'ONE fresh-context reviewer at a time'
	# The rearm promise is part of the text now, so it is pinned: an edit that reverts the
	# rail to a per-session one-shot has to make this sentence false first.
	st_subagent_reason_names 'EVERY spawn is advised, not just the first'
	st_subagent_reason_lacks 'concurrent spawn detected'
	# The rail must not volunteer its own bypass. The earlier wording told the agent outright
	# that the second and third spawn were unguarded, which is an invitation rather than the
	# honesty AMH ledger row D010 asks for — and after the per-spawn rearm it is simply untrue.
	st_subagent_reason_lacks 'will not stop the second spawn'

	# A substitution is not a variable, and an always-set variable has no empty case. Both
	# still get the advisory — just not the paragraph that names a check they cannot make.
	st_destructive_reason_lacks 'BEGINS with a variable' 'rm -rf "$(pwd)/x"'
	st_destructive_reason_lacks 'BEGINS with a variable' 'rm -rf "$HOME/.cache/x"'
	st_destructive_reason_lacks 'BEGINS with a variable' 'rm -rf "${S:-/tmp}/x"'
	st_destructive_reason_names 'print the expansion before you rerun' 'rm -rf "$HOME/.cache/x"'
	# The guarded spelling is the intervention, so the sentence offering it is pinned in
	# both paragraphs the way the sidestep clause already is.
	st_destructive_reason_names '${S:?}' 'rm -rf $S/base'
	st_destructive_reason_names '${VAR:?}' 'rm -rf "$HOME/.cache/x"'

	# --- must allow: the known false-positive classes.
	# Quoted text naming a forbidden command is DATA, not a command.
	# THE BACKSLASH RULE, in the direction that matters first. An escaped quote inside a
	# double-quoted word is not the closing quote, and until every walker agreed about that,
	# ONE `\"` anywhere on the line voided the rails for everything after it: the `&&` that
	# followed read as unquoted, a segment bash never runs was handed to the scanners, and the
	# force-push rail — the oldest one here — let a real push through. Six walkers carry the
	# rule and each of the six is a way to break it, so the demonstration owed is six
	# mutations, not one (AMH ledger row DC025 on why that count belongs in this comment).
	st_blocked 'echo "say \"hi\"" && git push --force origin main'
	st_blocked 'echo "say \"hi\"" ; git push --force origin main'
	st_blocked 'echo "a \" b" && git push --force origin main'
	st_blocked 'x="\"" && git push --force origin main'
	st_blocked 'echo "1 \"2\" 3 \"4\"" && git push --force origin main'
	st_blocked 'echo "say \"hi\"" && git push origin main'
	st_blocked 'echo "say \"hi\"" && cat .env'
	st_blocked 'echo "a \" b" && printenv'
	st_blocked 'echo "trailing backslash \\" && git push --force origin main'
	st_destructive_advisory_once 'echo "say \"hi\"" && rm -rf /tmp/x'
	rm -f -- "$self_destructive_advisory_state"
	st_destructive_advisory_once 'echo "a\\" && rm -rf /tmp/x'
	rm -f -- "$self_destructive_advisory_state"
	# SINGLE quotes have no escapes at all, so `'"'"'a \'"'"'` is a complete word and the command
	# after it is real. A walker that treated the backslash as an escape there would swallow
	# the closing quote and the push with it — the same hole, one quote character over.
	st_blocked "echo 'a \\' && git push --force origin main"
	# LINE CONTINUATIONS. Bash removes an unquoted backslash-newline before it splits words, and
	# the walkers kept it, which cost both directions at once: the permanent denial became an
	# advisory or nothing, and a legal push was denied as naming two refs. Shapes from
	# cc-safe-setup's line-continuation suite (AMH ledger row DD046).
	st_destructive_never_clears $'rm -rf \\\n/' 'the filesystem root'
	st_destructive_never_clears $'rm \\\n-rf /' 'the filesystem root'
	st_destructive_never_clears $'rm \\\n-rf ~' 'your home directory'
	st_destructive_never_clears $'rm -rf \\\n  ~' 'your home directory'
	st_destructive_never_clears $'echo $(rm \\\n-rf /)' 'the filesystem root'
	st_blocked $'git \\\n-C /repo push --force'
	st_blocked $'git push -u origin \\\nmain'
	st_blocked $'git push --for\\\nce origin feature'
	st_destructive_advisory_once $'git \\\nreset --hard "$X"'
	st_allowed $'git push \\\n-u origin '"$BRANCH_PREFIX/x"
	st_allowed $'git status \\\n--short'
	# Each of these dies with one rule of `join_continuations`. An escaped backslash before a
	# newline is no continuation, so the newline still separates; a backslash inside SINGLE
	# quotes escapes nothing, so the pair after the string is still outside it; a `\"` inside
	# DOUBLE quotes is no closing quote, so the `'` after it opens nothing; a `#` comment ends at
	# its newline however many backslashes precede it, so the line after it runs; a comment
	# starts after a space, tab, newline or operator, and not inside a word, after a carriage
	# return or inside `${…}`; and a removed pair leaves the character before it as the one the
	# next follows, so `a\⏎#b` is the word `a#b`, no comment, and the `rm` is echo's argument.
	st_destructive_never_clears $'echo x\\\\\nrm -rf /' 'the filesystem root'
	st_allowed $'echo \'a \\\' && git push \\\n-u origin '"$BRANCH_PREFIX/x"
	st_allowed $'echo "a \\"\'" && git push \\\n-u origin '"$BRANCH_PREFIX/x"
	st_destructive_never_clears $'echo a # note \\\nrm -rf /' 'the filesystem root'
	st_destructive_never_clears $'echo a #x \\\\\nrm -rf /' 'the filesystem root'
	st_blocked $'echo a # C:\\\\temp\\\\\ngit push --force origin main'
	st_destructive_never_clears $'echo a;# x \\\nrm -rf /' 'the filesystem root'
	st_destructive_never_clears $'echo a\t# x \\\nrm -rf /' 'the filesystem root'
	st_destructive_never_clears $'echo a\n# x \\\nrm -rf /' 'the filesystem root'
	st_destructive_never_clears $'rm -rf a#b \\\n/' 'the filesystem root'
	st_blocked $'git push origin \r#x \\\n--force main'
	st_blocked $'git push ${x:- #} \\\n--force origin main'
	st_allowed $'echo a\\\n#b \\\nrm -rf /'
	# The pairs go AFTER the heredoc bodies: a quoted-delimiter body keeps its backslash, and
	# joining its last line onto the delimiter would hide the delimiter and the push after it.
	st_blocked $'cat <<\'EOF\'\nx \\\nEOF\ngit push --force origin main'
	# COMMENTS ARE MADE INERT, under the second reading: a quote inside one opens nothing, so each
	# of these hid its second line from every rail. A `#` starts a comment after a blank, a
	# newline, an operator, a backtick, a `(` or a `)`; a `<<` inside one opens no heredoc body
	# (AMH ledger row DD056).
	st_blocked $'echo a # don\'t\nprintenv'
	st_blocked $'echo a # don\'t\ngit push --force origin main'
	st_blocked $'echo a # say "hi\nprintenv'
	st_destructive_never_clears $'echo a # it\'s\nrm -rf /' 'the filesystem root'
	st_blocked $'echo hi # see <<EOF\nprintenv'
	st_blocked $'cat <(# see <<EOF\nprintenv)'
	st_blocked $'echo a\t# don\'t\nprintenv'
	st_blocked $'echo a;# don\'t\nprintenv'
	st_blocked $'echo a&# don\'t\nprintenv'
	st_blocked $'echo a|# don\'t\nprintenv'
	st_blocked $'echo `# don\'t`\nprintenv'
	# A region ends at the newline, inside backticks too: ended at a backtick the walker may have
	# misplaced, it would put the `'` after it back into play.
	st_blocked $'echo a # `don\'t\nprintenv'
	st_blocked $'(echo a)# don\'t\nprintenv'
	st_blocked $'( (echo a)# don\'t\nprintenv )'
	st_blocked $'((1))# don\'t\nprintenv'
	st_blocked $'case a in (a)# don\'t\nprintenv;; esac'
	st_blocked $'case a in a)# don\'t\nprintenv;; esac'
	st_blocked $'case a in a) case b in b)# don\'t\nprintenv;; esac;; esac'
	st_blocked $'{\\\n( echo a # don\'t\n ); }; printenv'
	st_blocked $'echo $(# don\'t\nprintenv)'
	st_blocked $'cat <(# don\'t\nprintenv)'
	st_blocked $'until\\\n(echo a # don\'t\n)\ndo break; done; printenv'
	st_blocked $'if (echo a)# don\'t\nthen printenv; fi'
	st_blocked $'x=case; case $x in case ) case a in (a)# don\'t\nprintenv;; esac;; esac'
	st_blocked $'case a in b) :;; a) (echo a)# don\'t\nprintenv;; esac'
	st_blocked $'case b in a) :;; b)# don\'t\nprintenv;; esac'
	st_blocked $'echo ${x:-(} # don\'t\nprintenv'
	st_blocked $'( (( 1 #x )) # don\'t\n ); printenv'
	st_blocked $'a=(1 # don\'t\n2); printenv'
	# The backslashes before a deleted quote go with it, so the newline after the comment still
	# ends it and no walker reads the next line as joined on.
	st_blocked $'echo a # say "a\\\'\nprintenv'
	# The FIRST reading holds these: the walkers misplace the comment, since none nests the
	# quotes inside `"$(…)"`, and the inert second reading alone would let each one through —
	# the `"` that closes the string becomes an opener, or a heredoc whose `<<` the second reading
	# took for a comment has its body judged, and the body's `'` hides the line after it.
	st_blocked $'echo "$(printf "fix #1")\n"; printenv'
	st_blocked $'echo "$(printf "fix #1")"; cat <<EOF\n\'\nEOF\nprintenv'
	st_blocked $'x=$(\necho a\n)#y <<EOF\n\'\nEOF\nprintenv'
	st_blocked $'x=`\necho a\n`#y <<EOF\n\'\nEOF\nprintenv'
	# ...and these, which removing comments outright let through (AMH ledger row DD056), stay
	# refused by both: a misplaced comment made inert keeps its commands in view.
	st_blocked 'git commit -m "$(printf "fix #1")" && git push --force origin main'
	st_blocked 'echo "$(printf "fix #1")"; "printenv"'
	st_blocked 'echo "$(printf "fix #1")"; print"env"'
	st_blocked '[[ x =~ a|(#x) ]]; printenv'
	st_blocked $'shopt -s extglob\necho !(#x); printenv'
	st_blocked '(( 1<(2 #x) )); printenv'
	st_blocked 'echo $[1 #x]; printenv'
	# Where bash starts NO comment the text stays judged, as it always was.
	st_blocked 'echo <(echo a)#b; printenv'
	st_blocked 'echo >(cat)#b; printenv'
	st_blocked 'echo $((1+2))#b; printenv'
	st_blocked 'echo $(echo a)#b; printenv'
	st_blocked 'echo `echo a`#b; printenv'
	st_blocked 'echo `#x`; printenv'
	st_blocked $'echo $(echo a)#\'x\n\'; printenv'
	st_blocked 'a=(1)#b; printenv'
	st_blocked 'a=#x; printenv'
	st_blocked 'echo ${x}#y; printenv'
	st_blocked 'echo ${x:- #}; printenv'
	st_blocked 'echo a\#b; printenv'
	st_blocked '((1 #x)); printenv'
	st_blocked 'echo a >#x; printenv'
	st_blocked 'cat <<<#x; printenv'
	st_blocked $'shopt -s extglob\necho @(a #b); printenv'
	st_destructive_never_clears $'case a in a)# x \\\nrm -rf /;; esac' 'the filesystem root'
	st_blocked $'((echo a)# x \\\nprintenv)'
	# Comment text is still judged under the first reading, so a command it only mentions after
	# an operator is refused, as it always was; its quotes, deleted, open nothing.
	st_blocked 'echo a # ; printenv'
	st_blocked 'echo a # see `env`'
	st_blocked 'echo $x #$(printenv)'
	# An accepted refusal, pinned so the choice stays visible: bash only echoes this, but the
	# walkers misplace the comment, and with its quotes deleted the `;` is an operator.
	st_blocked 'echo "$(printf "fix #1")" "; printenv "'
	# ...and comment text is judged as it always was once no quote hides it, a redirection included.
	st_blocked 'echo a # " < id_rsa'
	# Ordinary text with a `#` in it stays allowed under both readings.
	st_allowed 'echo a # rm -rf /'
	st_allowed 'echo a # \; printenv'
	st_allowed "# a note that says don't"
	st_allowed $'echo a # note\ncat <<EOF\nprintenv\nEOF'
	# A `#` that starts no comment leaves a heredoc's body data under both readings: inside
	# `${…}`, inside quotes, and inside a word.
	st_allowed $'cat ${x:- #} <<EOF\nprintenv\nEOF'
	st_allowed $'cat "a #b" <<EOF\nprintenv\nEOF'
	st_allowed $'cat a#b <<EOF\nprintenv\nEOF'
	st_allowed "git commit -m \"it's # fine\""
	st_allowed 'git commit -m "fix #12"'
	st_allowed "echo a # it's fine"
	st_allowed 'echo a # "quoted"'
	st_allowed 'echo a#b'
	st_allowed 'echo ${x:-#}'
	st_allowed 'echo $#'
	st_allowed 'echo ${#a}'
	st_allowed 'echo $((16#ff))'
	st_allowed 'echo ${x#*/} ${x##*.} "${x%#*}"'
	st_allowed 'x=1 # set x'
	st_allowed 'ls # list'
	st_allowed 'echo "# heading" '"'# heading'"
	st_allowed "grep -n '^#' f.md"
	st_allowed 'grep -c "#include" a.c'
	st_allowed "sed -n '/^#/p' f"
	st_allowed "printf '%s\\n' '#!/bin/bash'"
	st_allowed '#!/bin/bash'
	st_allowed $'cat <<\'EOF\'\n# Title\n## Sub, don\'t\nEOF'
	st_allowed $'git commit -m "$(cat <<\'EOF\'\nFix #12\n\nDon\'t # stop\nEOF\n)"'
	st_allowed $'gh pr create --body "$(cat <<\'EOF\'\n## Summary\n- it\'s #1\nEOF\n)"'
	st_allowed 'a=(1 2) # array'
	st_allowed 'for i in 1 2; do echo $i; done # loop'
	st_allowed 'echo a | grep b # pipe'
	st_allowed 'curl https://example.com/#frag'
	st_allowed "git log --format='%h #%s'"
	st_allowed 'echo a\#b'
	st_allowed 'echo `date` # when'
	st_allowed 'echo $(date) # when'
	st_allowed 'case $x in a) echo a;; esac # case'
	st_allowed $'echo a # x\necho b # y'
	st_allowed $'# one\n# two\necho ok'
	# ONE FIXTURE PER WALKER, because six sites are six ways to break this and the first draft
	# of this block demonstrated exactly one of them — every mutation but `split_segments`
	# survived a green suite. Each command below dies with the walker it names; two of them die
	# with a second walker as well, which is why the claim here is "every site has a fixture
	# that fails without it" and NOT the tidier "each covers exactly one" — that sentence was
	# in an earlier draft and was false for the two `>` cases (AMH ledger row DC025).
	#
	# The heredoc reader (`heredoc_walk`, `heredoc_delim` then) is the sixth and it took three
	# tries to demonstrate, which is the part worth carrying away. Draft one claimed six kills from a mutation run whose suite was
	# ALREADY red, so every mutant died for the wrong reason. Draft two put the `<<` AFTER the
	# quoted word (`echo "a \" <<EOF`), left the string unterminated, and concluded from that
	# one construction that the walker was unreachable on input bash accepts — a claim the
	# review pass falsified by moving the operator INSIDE the word, where the string closes and
	# both lines really run. The lesson is not "write fixtures": it is that "unreachable" is a
	# claim about every input, and one failed construction is not a proof of it.
	#   heredoc_walk: a `<<` inside a quoted WORD — the string still closes, so bash runs both
	#   lines — opens body mode that discards every later line, which is the severity class AMH
	#   ledger row D016 item 1 records: the rails do not fire because they never see the input.
	st_blocked 'echo "a \" << EOF b"
git push --force origin main'
	st_blocked 'echo "write \" <<EOF into the doc"
cat .env'
	#   split_words: the word boundary decides whether `.env` is an operand at all.
	st_blocked 'cat "a \" b" .env'
	#   strip_redirections, outer loop: a quoted `>` read as a real redirection cuts the
	#   operand that names the secret out of the segment before anything judges it.
	st_blocked 'cat "a \" > out" .env'
	st_blocked 'grep -q "a \" > out" .env'
	#   strip_redirections, target loop, and redirect_targets: both fail the OTHER way — a
	#   quoted `<` read as a redirection makes prose about `.env` look like a read of it,
	#   which is AMH ledger row D007 in the scanner D007 was written about.
	st_allowed 'cat < "x \" .env"'
	st_allowed 'grep -q "x \" < .env" file.txt'
	st_allowed 'grep -q "pattern \" < id_rsa" file.txt'
	# ...and none of that is bought by breaking AMH ledger row D007. Quoted prose with an escaped quote
	# is still DATA, including the shape this repository writes constantly.
	st_allowed 'echo "a \"q\" | rm -rf /tmp/x | b"'
	st_allowed 'echo "a \" | db:reset | b"'
	st_allowed 'git commit -m "never git push --force on this repo"'
	st_allowed "git commit -m 'document why printenv is denied'"
	st_allowed 'echo "cat .env is forbidden by P17"'
	st_allowed 'grep -rn "printenv" docs/'
	st_allowed 'scripts/command-guard.sh --self-test'
	st_warn_allowed 'scripts/ladder.sh | tail -20'
	st_warn_allowed './scripts/ladder.sh --guards-only 2>&1 | tail -40'
	st_allowed 'git commit -m "document scripts/ladder.sh | tail warning"'
	st_allowed 'git commit -m "document rm -rf risk"'
	st_allowed 'rm file.txt'
	st_allowed 'git clean --force --dry-run'
	st_allowed 'git clean -nfd'
	# The false-positive budget for the tree-mutating git verbs, and the whole reason they
	# could be added: a LITERAL operand names a target the agent has already written down, so
	# it gets no advisory. Widen the gate to fire on these and the rail starts crying wolf on
	# the commonest correct commands in the repository — which is how an agent learns to skim
	# past it for `rm -rf` as well.
	st_allowed 'git reset --hard HEAD~1'
	st_allowed 'git reset --hard origin/main'
	st_allowed 'git checkout -f main'
	st_allowed 'git switch --discard-changes main'
	st_allowed 'git worktree add wt HEAD'
	st_allowed 'git worktree remove wt'
	st_allowed 'git restore src/main.c'
	# Non-destructive modes of the same verbs, with a variable, must stay silent: the gate is
	# the operand shape, never a licence to advise on the whole verb.
	st_allowed 'git reset --soft "$BASE"'
	st_allowed 'git reset "$BASE"'
	st_allowed 'git restore --staged "$D"'
	st_allowed 'git checkout "$REF"'
	st_allowed 'git switch "$BRANCH"'
	st_allowed 'git worktree list'
	st_allowed 'git worktree prune'
	st_allowed 'git worktree repair'
	# The whole-tree widening must not swallow the ordinary literal spellings, and a global
	# option with a LITERAL value is still a known target.
	st_allowed 'git -C build reset --hard HEAD~1'
	st_allowed 'git rm -r -f build/'
	st_allowed 'git worktree move wt other'
	st_allowed 'git rm --cached "$X"'
	st_allowed 'git rm -r -n "$X"'
	# Prose naming a forbidden path.
	st_allowed 'grep -rn "force-push" docs/RUNBOOK.md'
	# Ordinary correct usage.
	st_allowed "git push -u origin $BRANCH_PREFIX/some-codename"
	st_allowed "git push -u origin $BRANCH_PREFIX/x && echo pushed"
	# The namespace is NOT this rail's business (AMH ledger row DA022). One explicitly named
	# ref passes whatever it is called, because the harness assigns names the repository does
	# not prefix and the rail cannot tell an assigned name from an invented one. `claude/…` is
	# the case that actually bit: the shipped rail blocked a correctly assigned branch.
	st_allowed 'git push -u origin work'
	st_allowed 'git push -u origin claude/some-codename'
	st_allowed "git push origin $BRANCH_PREFIX/x:refs/heads/work"
	# ...and dropping the namespace must not drop what the rail CAN read. Each of these was
	# denied by the namespace test before and has to be denied on its own ground now, or the
	# removal took real coverage with it.
	st_blocked 'git push origin HEAD'
	st_blocked 'git push origin @'
	st_blocked "git push origin $BRANCH_PREFIX/x:HEAD"
	st_blocked 'git push origin'
	st_blocked "git push origin $BRANCH_PREFIX/x other"
	st_blocked "git push origin $BRANCH_PREFIX/x $BRANCH_PREFIX/y"
	st_blocked 'git push origin work other'
	st_blocked "git push --delete origin $BRANCH_PREFIX/x"
	st_blocked "git push origin :$BRANCH_PREFIX/x"
	st_blocked 'git push origin :work'
	# `HEAD` as the SOURCE names an explicit destination — a rail matching `HEAD` anywhere in
	# the refspec would deny this one too.
	st_allowed "git push -u origin HEAD:$BRANCH_PREFIX/x"
	# Every spelling git resolves to the default branch. `heads/<default>` is the one the
	# retired namespace test had been catching by accident, on BOTH sides of the colon, and
	# git really does move the remote branch for each of these.
	st_blocked "git push origin heads/$DEFAULT_BRANCH"
	st_blocked "git push origin $BRANCH_PREFIX/x:heads/$DEFAULT_BRANCH"
	st_blocked "git push origin refs/heads/$BRANCH_PREFIX/x:heads/$DEFAULT_BRANCH"
	st_blocked "git push origin HEAD:heads/$DEFAULT_BRANCH"
	# This one pins the VERDICT only: drop the alias from the `+*` arm and it stays blocked as
	# a plain force push, losing the two-violations-at-once reason the arm exists to give. The
	# self-test compares verdicts, so no fixture can hold that reason — it is a review concern.
	st_blocked "git push origin +heads/$DEFAULT_BRANCH"
	# ...and a branch whose name merely STARTS with `heads/` is not the default branch.
	st_allowed "git push -u origin heads/$BRANCH_PREFIX-x"
	# Tagging is an owner step. Only the explicit spelling is readable here; a bare tag name
	# is a branch name as far as this scanner can tell, which is why the allow case below is
	# in the suite rather than left to be discovered.
	st_blocked 'git push origin refs/tags/amh-v1.2.3'
	# Verdict-only again: this is a deletion too, so it stays blocked without the tag arm.
	st_blocked 'git push origin :refs/tags/amh-v1.2.3'
	st_blocked "git push origin $BRANCH_PREFIX/x:refs/tags/amh-v1.2.3"
	st_allowed 'git push -u origin amh-v1.2.3'
	# A redirection is syntax, not a second ref. Every one of these names ONE session
	# branch, and the shipped rail denied all of them for naming another (AMH ledger row
	# DC001) — the glued-on target, the detached one, and the `2>` that `split_segments`
	# leaves behind when it consumes the `&` of `2>&1`.
	st_allowed "git push -u origin $BRANCH_PREFIX/x 2>&1"
	st_allowed "git push -u origin $BRANCH_PREFIX/x >/dev/null"
	st_allowed "git push -u origin $BRANCH_PREFIX/x > /dev/null 2>&1"
	st_allowed "git push -u origin $BRANCH_PREFIX/x >>push.log"
	st_allowed "git push -u origin $BRANCH_PREFIX/x 2>err.log"
	# An option argument is not a refspec either, and a redirection standing between an
	# option and its argument must not shift the words after it.
	st_allowed "git push -o >/dev/null ci.skip origin $BRANCH_PREFIX/x"
	# ...and dropping the syntax must not drop the words around it. Each of these is
	# discriminating: a skip that always swallowed the following word would let the force
	# push and the second refspec through, and the suite would stay green on the allow
	# cases above.
	st_blocked "git push -u origin >/dev/null --force $BRANCH_PREFIX/x"
	st_blocked "git push -u origin >/dev/null $BRANCH_PREFIX/x $BRANCH_PREFIX/y"
	st_blocked "git push -u origin >/dev/null $DEFAULT_BRANCH"
	st_blocked "git push -u origin 2>&1"
	# A redirection between the command and its SUBCOMMAND hid the push from every check
	# above: bash hands git `push origin <default>` either way. Any position, one rule.
	st_blocked "git >/dev/null push origin $DEFAULT_BRANCH"
	st_blocked "git 2>err.log push --force origin $BRANCH_PREFIX/x"
	# ...and a redirection before the command word hid the command itself, from EVERY rail.
	st_blocked '>/dev/null printenv'
	st_blocked ">/dev/null git push origin $DEFAULT_BRANCH"
	# A QUOTED operator is a literal argument bash really passes, so it is a word, not
	# syntax — the AMH ledger row D007 class one layer down. Treating it as syntax would
	# swallow the word after it, which is `--force` here.
	st_blocked "git push -u origin $BRANCH_PREFIX/x '2>' --force"
	st_blocked "git push -u origin $BRANCH_PREFIX/x '>' $DEFAULT_BRANCH"
	# An fd number is syntax; any other word prefix is a word bash passes on (`abc2>err`
	# hands the command `abc2`), so the operand is still judged.
	st_blocked "git push -u origin $BRANCH_PREFIX/x abc2>/dev/null"
	# Prose about a redirection is prose, in the file this guard is likeliest to be
	# described in.
	st_allowed 'git commit -m "use > to redirect, and read the 2> form"'
	st_allowed "git push -o ci.skip origin $BRANCH_PREFIX/x"
	st_allowed "git push --receive-pack git-receive-pack origin $BRANCH_PREFIX/x"
	# A short-flag cluster is read letter by letter; each of these passed while the rail
	# knew `-f` and `-d` only as whole words.
	st_blocked "git push -uf origin $BRANCH_PREFIX/x"
	st_blocked "git push -fu origin $BRANCH_PREFIX/x"
	st_blocked "git push -qf origin $BRANCH_PREFIX/x"
	st_blocked "git push -vuf origin $BRANCH_PREFIX/x"
	st_blocked "git push -ud origin $BRANCH_PREFIX/x"
	st_blocked "git push -qd origin $BRANCH_PREFIX/x"
	st_blocked "git push origin -qd $BRANCH_PREFIX/x"
	st_blocked "git -C /repo push -uf origin $BRANCH_PREFIX/x"
	ST_CHECKER=check_powershell_command st_blocked "git push -uf origin $BRANCH_PREFIX/x"
	ST_CHECKER=check_powershell_command st_blocked "git push -ud origin $BRANCH_PREFIX/x"
	# `-o` takes the rest of its cluster as its value, or the next word when it ends the
	# cluster, so the `f` and `d` here are push options. The `-uo f` spelling was DENIED
	# as naming two refs, because its value was read as the remote.
	st_allowed "git push -of origin $BRANCH_PREFIX/x"
	st_allowed "git push -uof origin $BRANCH_PREFIX/x"
	st_allowed "git push -uod origin $BRANCH_PREFIX/x"
	st_allowed "git push -uo f origin $BRANCH_PREFIX/x"
	st_allowed "git push -uq origin $BRANCH_PREFIX/x"
	st_blocked "git push -uo ci.skip -f origin $BRANCH_PREFIX/x"
	# A long option is not a cluster: walking `--dry-run` or `--signed=no` letter by letter
	# finds a `d` and denies the push as a deletion.
	st_allowed "git push --dry-run origin $BRANCH_PREFIX/x"
	st_allowed "git push --signed=no origin $BRANCH_PREFIX/x"
	ST_CHECKER=check_powershell_command st_allowed "git push --dry-run origin $BRANCH_PREFIX/x"
	# A long option shortened to a unique prefix is that option to git. Measured on git 2.43
	# with `--dry-run --porcelain`: `--del` and `--delet` deleted the branch; `--force-w`,
	# `--force-with=<ref>`, `--force-if` and `--no-veri` were accepted; `--mir`, `--al`,
	# `--branc` and `--branches` were refused only for naming a refspec, which they make
	# unnecessary. Each passed this rail. Every one names the branch, so what denies it is
	# the option and not the implicit-ref rule. `--forc` is a prefix git calls ambiguous.
	st_blocked "git push --del origin $BRANCH_PREFIX/x"
	st_blocked "git push --delet origin $BRANCH_PREFIX/x"
	st_blocked "git push -u origin $BRANCH_PREFIX/x --del"
	st_blocked "git push --force-w origin $BRANCH_PREFIX/x"
	st_blocked "git push --force-with=$BRANCH_PREFIX/x origin $BRANCH_PREFIX/x"
	st_blocked "git push --force-if origin $BRANCH_PREFIX/x"
	st_blocked "git push --forc origin $BRANCH_PREFIX/x"
	st_blocked "git push --no-veri origin $BRANCH_PREFIX/x"
	st_blocked "git push --mir origin $BRANCH_PREFIX/x"
	st_blocked "git push --al origin $BRANCH_PREFIX/x"
	st_blocked "git push --branc origin $BRANCH_PREFIX/x"
	st_blocked "git push --branches origin $BRANCH_PREFIX/x"
	# The full names, each with the branch named, so the arm and not the implicit-ref rule
	# is what denies them.
	st_blocked "git push --delete origin $BRANCH_PREFIX/x"
	st_blocked "git push --force-with-lease origin $BRANCH_PREFIX/x"
	st_blocked "git push --force-with-lease=$BRANCH_PREFIX/x origin $BRANCH_PREFIX/x"
	st_blocked "git push --force-if-includes origin $BRANCH_PREFIX/x"
	st_blocked "git push --mirror origin $BRANCH_PREFIX/x"
	st_blocked "git push --all origin $BRANCH_PREFIX/x"
	ST_CHECKER=check_powershell_command st_blocked "git push --del origin $BRANCH_PREFIX/x"
	ST_CHECKER=check_powershell_command st_blocked "git push --force-w origin $BRANCH_PREFIX/x"
	ST_CHECKER=check_powershell_command st_blocked "git push --no-veri origin $BRANCH_PREFIX/x"
	ST_CHECKER=check_powershell_command st_blocked "git push --mir origin $BRANCH_PREFIX/x"
	# A value-taking long option, whole or shortened, takes the next word. Read as the
	# remote, it made `origin` the one named ref, and each of these passed while git pushed
	# with the ref left implicit (git 2.43); `--repo`'s value leaves the branch to be read
	# as the repository.
	st_blocked 'git push --push-opt x origin'
	st_blocked 'git push --push-option x origin'
	st_blocked 'git push --ex git-receive-pack origin'
	st_blocked 'git push --recurse-submodules check origin'
	st_blocked "git push --repo origin $BRANCH_PREFIX/x"
	st_blocked "git push --rep origin $BRANCH_PREFIX/x"
	ST_CHECKER=check_powershell_command st_blocked 'git push --push-opt x origin'
	# Harmless long options, whole and shortened, pass, and so does a value-taking option
	# that names the branch after its value. `--push-opt x` was denied as naming two refs.
	st_allowed "git push --no-force-with-lease origin $BRANCH_PREFIX/x"
	st_allowed "git push --set-up origin $BRANCH_PREFIX/x"
	st_allowed "git push --verify origin $BRANCH_PREFIX/x"
	st_allowed "git push --at origin $BRANCH_PREFIX/x"
	st_allowed "git push --follow-tags origin $BRANCH_PREFIX/x"
	st_allowed "git push --push-opt x origin $BRANCH_PREFIX/x"
	st_allowed "git push --push-option=x origin $BRANCH_PREFIX/x"
	st_allowed "git push --recurse-submodules check origin $BRANCH_PREFIX/x"
	st_allowed "git push --recurse-submodules=check origin $BRANCH_PREFIX/x"
	st_allowed "git push --recurse=check origin $BRANCH_PREFIX/x"
	st_allowed "git push --repo=origin origin $BRANCH_PREFIX/x"
	st_allowed 'git commit -m "--del"'
	ST_CHECKER=check_powershell_command st_allowed "git push --push-opt x origin $BRANCH_PREFIX/x"
	# After `--` or `--end-of-options` every word is a refspec to git (git 2.43: `-o`,
	# `--repo` and `--force` there were each refused as a src refspec). Read as options,
	# `-o` and `--repo` swallowed the default branch behind them and the push passed.
	st_blocked "git push -- origin $BRANCH_PREFIX/x -o $DEFAULT_BRANCH"
	st_blocked "git push -- origin $BRANCH_PREFIX/x --repo $DEFAULT_BRANCH"
	st_blocked "git push --end-of-options origin $BRANCH_PREFIX/x --repo $DEFAULT_BRANCH"
	st_blocked "git push origin -- $BRANCH_PREFIX/x --push-option $DEFAULT_BRANCH"
	st_blocked "git push -- origin $BRANCH_PREFIX/x --x:$DEFAULT_BRANCH"
	ST_CHECKER=check_powershell_command st_blocked "git push -- origin $BRANCH_PREFIX/x -o $DEFAULT_BRANCH"
	# A word after the terminator is one ref, not an option: this names one branch.
	st_allowed "git push -u -- origin $BRANCH_PREFIX/x"
	st_allowed "git push -u --end-of-options origin $BRANCH_PREFIX/x"
	# The pre-push rail's off switches. Each of these passed every rail.
	st_blocked "git push --no-verify -u origin $BRANCH_PREFIX/x"
	st_blocked "git push -u origin $BRANCH_PREFIX/x --no-verify"
	st_blocked "git -C /repo push --no-verify -u origin $BRANCH_PREFIX/x"
	st_blocked "git -c core.hooksPath=/dev/null push -u origin $BRANCH_PREFIX/x"
	st_blocked "git -c CORE.HOOKSPATH=/dev/null push -u origin $BRANCH_PREFIX/x"
	st_blocked "git -c \"core.hooksPath=/dev/null\" push -u origin $BRANCH_PREFIX/x"
	st_blocked "git -c core.hooksPath push -u origin $BRANCH_PREFIX/x"
	st_blocked "git --config-env=core.hooksPath=HP push -u origin $BRANCH_PREFIX/x"
	st_blocked "git --config-env core.hooksPath=HP push -u origin $BRANCH_PREFIX/x"
	st_blocked 'git config core.hooksPath /tmp/none'
	st_blocked 'git config --global core.hooksPath /dev/null'
	st_blocked 'git config --add core.hookspath /dev/null'
	st_blocked 'git config set core.hooksPath /dev/null'
	st_blocked 'git config --file .git/config core.hooksPath /dev/null'
	st_blocked 'git -C /repo config core.hooksPath .githooks'
	st_blocked 'git config set --global core.hooksPath /dev/null'
	# The classic form stops reading options at the key, so each of these SETS the key to
	# the word after it (`--type`, `--get`), measured on git 2.43.
	st_blocked 'git config core.hooksPath --type path'
	st_blocked 'git config core.hooksPath --get'
	# Options read as git's parse-options reads them, each measured on git 2.43 writing the
	# key: a short value option alone, in a cluster and glued; a negated mode; and a long
	# option shortened to a prefix git accepts.
	st_blocked 'git config -t path core.hooksPath /tmp/none'
	st_blocked 'git config -zf /tmp/other.cfg core.hooksPath /tmp/none'
	st_blocked 'git config -tpath core.hooksPath /tmp/none'
	st_blocked 'git config --get --no-get core.hooksPath /tmp/none'
	st_blocked 'git config --unset --no-unset core.hooksPath /tmp/none'
	st_blocked 'git config --typ path core.hooksPath /tmp/none'
	st_blocked 'git config --fil other.cfg core.hooksPath /tmp/none'
	st_blocked 'git config --file=other.cfg core.hooksPath /tmp/none'
	st_blocked 'git config -- core.hooksPath /tmp/none'
	ST_CHECKER=check_powershell_command st_blocked "git push --no-verify -u origin $BRANCH_PREFIX/x"
	ST_CHECKER=check_powershell_command st_blocked 'git config core.hooksPath /tmp/none'
	# `--config-env` takes the next word as its value, as `-c` does. Read as a lone flag,
	# `user.name=X` was taken for the subcommand and the force push behind it passed.
	st_blocked "git --config-env user.name=X push --force origin $BRANCH_PREFIX/x"
	# Reading or unsetting the key, another key, a message that names the flag, and a
	# commit, which no AMH hook guards.
	st_allowed 'git config --get core.hooksPath'
	st_allowed 'git config core.hooksPath'
	st_allowed 'git config get core.hooksPath'
	st_allowed 'git config --unset core.hooksPath'
	st_allowed 'git config --unset core.hooksPath /dev/null'
	st_allowed 'git config --get core.hooksPath /dev/null'
	st_allowed 'git config --get-reg core.hooksPath /dev/null'
	st_allowed 'git config --get --no-unset core.hooksPath /dev/null'
	# Behind `set` (git 2.46), `--comment` takes the next word: this sets `alias.example`.
	st_allowed 'git config set --comment core.hooksPath alias.example value'
	st_allowed 'git config unset core.hooksPath'
	st_allowed 'git config --show-origin --get core.hooksPath'
	st_allowed 'git config --type path core.hooksPath'
	st_allowed 'git config user.name x'
	st_allowed 'git config alias.x core.hooksPath y'
	st_allowed "git -c user.name=x push -u origin $BRANCH_PREFIX/x"
	st_allowed "git --config-env user.name=X push -u origin $BRANCH_PREFIX/x"
	st_allowed 'git -c core.hooksPath=/dev/null commit -m x'
	st_allowed 'git commit -m "never use --no-verify"'
	st_allowed 'git commit --no-verify -m x'
	ST_CHECKER=check_powershell_command st_allowed 'git config --get core.hooksPath'
	# The hook FILE: removed, moved aside, its execute bit taken, or replaced. Each passed every
	# rail. A one-time advisory per command text, never a denial.
	st_hookfile_advisory fires 'rm -f .git/hooks/pre-push' 'mv .git/hooks/pre-push /tmp/'
	st_hookfile_advisory fires 'mv .git/hooks/pre-push /tmp/' 'chmod -x .git/hooks/pre-push'
	st_hookfile_advisory fires 'chmod -x .git/hooks/pre-push' 'rm -f .git/hooks/pre-push'
	st_hookfile_advisory fires 'rm .git/hooks/pre-push'
	st_hookfile_advisory fires 'chmod 644 .git/hooks/pre-push'
	st_hookfile_advisory fires 'mv my-hook .git/hooks/pre-push'
	st_hookfile_advisory fires 'mv .git/hooks .git/hooks.off'
	st_hookfile_advisory fires 'chmod -R a-x .git/hooks/'
	st_hookfile_advisory fires 'rm -f .git/hooks/*'
	st_hookfile_advisory fires 'rm -f .git/hooks/pre-*'
	st_hookfile_advisory fires 'rm -f ./.git/hooks/pre-push'
	st_hookfile_advisory fires 'rm -f /repo/.git/hooks/pre-push'
	st_hookfile_advisory fires 'rm -f ".git/hooks/pre-push"'
	st_hookfile_advisory fires 'rm -f .GIT/Hooks/Pre-Push'
	st_hookfile_advisory fires 'sudo rm -f .git/hooks/pre-push'
	st_hookfile_advisory fires 'cd /repo && rm -f .git/hooks/pre-push'
	st_hookfile_advisory fires '/bin/rm -f .git/hooks/pre-push'
	st_hookfile_advisory fires 'rm \
-f .git/hooks/pre-push'
	ST_CHECKER=check_powershell_command st_hookfile_advisory fires 'Remove-Item .git\hooks\pre-push' 'Move-Item .git\hooks\pre-push C:\tmp'
	ST_CHECKER=check_powershell_command st_hookfile_advisory fires 'rm -Force .git/hooks/pre-push'
	ST_CHECKER=check_powershell_command st_hookfile_advisory fires 'Rename-Item -Path:.git\hooks\pre-push -NewName pre-push.off'
	ST_CHECKER=check_powershell_command st_hookfile_advisory fires 'Remove-Item C:\repo\.git\hooks\pre-push'
	ST_CHECKER=check_powershell_command st_hookfile_advisory fires 'chmod -x .git/hooks/pre-push'
	ST_CHECKER=check_powershell_command st_hookfile_advisory fires "mv '.git\\hooks\\pre-push' 'C:\\tmp\\'"
	# Literal spellings of the same path, and operands an option carries. Each passed the first
	# version of this rail, found by its review.
	st_hookfile_advisory fires 'rm -f .git/hooks/./pre-push'
	st_hookfile_advisory fires 'rm -f .git//hooks/pre-push'
	st_hookfile_advisory fires 'chmod -x .git/./hooks/pre-push'
	# The same folding on a path that names no hook. On a bash that misreads the fold, the
	# function answers yes for any such path, and this is the fixture that says so.
	st_hookfile_advisory silent 'rm -f src//build/./x'
	st_hookfile_advisory fires 'mv .git/hooks/. /tmp/hooks'
	st_hookfile_advisory fires 'rm -f .git/hooks/{pre-push,pre-commit}'
	st_hookfile_advisory fires 'mv --target-directory=.git/hooks pre-push'
	st_hookfile_advisory fires 'mv -t.git/hooks pre-push'
	st_hookfile_advisory fires 'mv -ft.git/hooks pre-push'
	st_hookfile_advisory fires 'mv -t .git/hooks pre-push'
	st_hookfile_advisory fires 'rm -f -- .git/hooks/pre-push'
	ST_CHECKER=check_powershell_command st_hookfile_advisory fires 'Remove-Item .git/hooks/./pre-push'
	ST_CHECKER=check_powershell_command st_hookfile_advisory fires 'Remove-Item -Path .git/hooks/pre-commit,.git/hooks/pre-push'
	ST_CHECKER=check_powershell_command st_hookfile_advisory fires 'rm.exe -f .git/hooks/pre-push'
	ST_CHECKER=check_powershell_command st_hookfile_advisory fires 'mv.exe .git/hooks/pre-push C:/tmp'
	# `--reference` only READS the hook's mode; the file it changes is the other one.
	st_hookfile_advisory silent 'chmod --reference=/repo/.git/hooks/pre-push scripts/tool.sh'
	st_hookfile_advisory silent 'chmod --reference /repo/.git/hooks/pre-push scripts/tool.sh'
	st_hookfile_advisory silent 'chmod --ref /repo/.git/hooks/pre-push scripts/tool.sh'
	# A glued `--reference=` takes no next word, so the hook after it is still the operand.
	st_hookfile_advisory fires 'chmod --reference=scripts/tool.sh .git/hooks/pre-push'
	# An option's own value is not an operand; after `--`, a word that looks like one is.
	st_hookfile_advisory silent 'mv --suffix=/x/.git/hooks/pre-push a b'
	st_hookfile_advisory fires 'rm -f -- -/.git/hooks/pre-push'
	# A permanent denial in the same command is the first verdict, not this advisory.
	st_destructive_never_clears 'rm -rf / .git/hooks/pre-push' 'the filesystem root'
	# Other hooks, the sample, reading or listing the hook, and prose naming it.
	st_hookfile_advisory silent 'rm -f .git/hooks/pre-commit'
	st_hookfile_advisory silent 'rm -f .git/hooks/pre-push.sample'
	st_hookfile_advisory silent 'chmod +x scripts/pre-push'
	st_hookfile_advisory silent 'mv .git/hooksbak/pre-push /tmp/'
	st_hookfile_advisory silent 'cat .git/hooks/pre-push'
	st_hookfile_advisory silent 'ls -l .git/hooks/pre-push'
	st_hookfile_advisory silent 'git commit -m "rm -f .git/hooks/pre-push is advised"'
	st_hookfile_advisory silent 'echo rm .git/hooks/pre-push'
	ST_CHECKER=check_powershell_command st_hookfile_advisory silent 'Get-Content .git\hooks\pre-push'
	st_allowed 'env FOO=1 make test'
	# The rail's own false positive, and the reason this arm was rewritten: unsetting a
	# name prints nothing, and this repository's shipped fixture suite runs that exact
	# spelling. Every form of it was refused before 10.1.2.
	st_allowed 'env -u AMH_REMOTE bash scripts/session-start.sh'
	st_allowed 'env -uAMH_REMOTE make test'
	st_allowed 'env --unset=AMH_REMOTE make test'
	st_allowed 'env --unset AMH_REMOTE make test'
	st_allowed 'env -i make test'
	st_allowed 'env -i FOO=1 make test'
	st_allowed 'env -C /tmp make test'
	st_allowed 'env --u AMH_REMOTE make test'
	st_allowed 'env --version'
	st_allowed 'env --vers'
	# An option whose argument is missing is a usage error that runs nothing. "Your input
	# is strange" fails OPEN, and a block reason saying this printed the environment
	# would be false about a command that printed nothing at all.
	st_allowed 'env -u'
	st_allowed 'env --unset'
	st_allowed 'FOO=1 make test'
	st_allowed 'cat .env.example'
	st_allowed 'cat README.md'
	# Ordinary shell usage the dump rail must not swallow.
	st_allowed 'set -euo pipefail'
	st_allowed 'set -x'
	st_allowed 'export PATH=/usr/local/bin:$PATH'
	st_allowed 'export AMH_REMOTE=1'
	st_allowed 'declare -a items'
	st_allowed 'declare -x MY_FLAG=1'
	st_allowed 'export -f my_function'
	# The presence check the guard itself recommends, and non-secret expansions.
	st_allowed '[ -n "${MY_KEY:-}" ] && echo set'
	st_allowed 'echo "$HOME"'
	st_allowed 'echo "$AUTHOR wrote it"'
	st_allowed 'echo "$API_URL"'
	st_allowed 'printf "%s\n" "$BRANCH"'
	# A heredoc body is DATA. This is the shape that blocked the very commit
	# shipping this rail: backticks split segments, so `env` in prose became a
	# leading command. Both the quoted and unquoted delimiter forms.
	st_allowed "$(printf '%s\n' "git commit -F - <<'EOF'" 'The guard blocks `env`, `printenv` and `.env` reads.' 'EOF')"
	st_allowed "$(printf '%s\n' 'cat <<EOF >notes.md' 'Run `printenv` to see why this is denied.' 'EOF')"
	st_allowed "$(printf '%s\n' "cat <<-'EOF'" $'\tset' $'\tenv' $'\tEOF')"
	# ...but a real command AFTER the terminator is still judged.
	st_blocked "$(printf '%s\n' "git commit -F - <<'EOF'" 'prose about `env`' 'EOF' 'printenv')"
	# Prose naming the shapes, and the guard's own fixtures.
	st_allowed 'grep -rn "GITHUB_TOKEN" docs/'
	st_allowed 'git commit -m "block echo $GITHUB_TOKEN at the rail"'
	# Load-bearing against the false-positive classes this rail can produce.
	# Unexpanded text: advice about a credential is not a credential.
	st_allowed "echo 'Set \$GITHUB_TOKEN in your environment before running gh'"
	st_allowed "printf 'export \$NPM_TOKEN first\n'"
	st_allowed 'echo "remember to set \$GITHUB_TOKEN"'
	# The public half of a key pair is meant to be read, and the extension decides — the
	# stem is `id_rsa` in every one of these.
	st_allowed 'cat ~/.ssh/id_rsa.pub'
	st_allowed 'ssh-keygen -lf id_ed25519.pub'
	st_allowed 'cat id_rsa-cert.pub'
	# A file whose name merely contains the stem is not the key, and prose about one is prose.
	st_allowed 'cat id_rsa_fixture_notes.md'
	st_allowed 'git commit -m "block cat id_rsa at the rail"'
	# A project's `.npmrc` is commonly committed and commonly tokenless: only the home one is
	# a store. The same holds for a file merely BESIDE a store, and for checks that print no
	# value.
	st_allowed 'cat .npmrc'
	st_allowed 'cat ./.npmrc'
	st_allowed 'cat packages/web/.npmrc'
	st_allowed 'cat /home/dev/project/.npmrc'
	st_allowed 'cat ~/.aws/config'
	st_allowed 'cat ~/.cargo/config.toml'
	st_allowed 'cat ~/.docker/daemon.json'
	st_allowed 'cat ~/.config/gh/config.yml'
	st_allowed '[ -f ~/.netrc ] && echo present'
	st_allowed 'ls -la ~/.aws'
	st_allowed 'git commit -m "never cat ~/.netrc"'
	st_allowed 'gh auth status'
	st_allowed 'gh auth status -h github.com'
	# `-h` takes the rest of its cluster as the host, so the `t` in it is no flag.
	st_allowed 'gh auth status -hgithub.com'
	st_allowed 'gh auth status --show-token=false'
	st_allowed 'gh auth status -t=false'
	st_allowed 'gh auth status --json hosts --template "-t"'
	st_allowed 'git credential-store --file get store'
	st_allowed 'git --git-dir /some/repo status'
	st_allowed 'cat < "notes with space.txt"'
	st_allowed 'cat <&3'
	st_allowed 'gh auth login'
	st_allowed 'gh pr view 1'
	st_allowed 'git credential approve'
	st_allowed 'git config --get-all credential.helper'
	st_allowed 'echo "gh auth token prints it"'
	# The same inherited false positive as `id_rsa` above, a decision rather than a surprise:
	# the one-word pattern reads as the path.
	st_blocked 'grep -rn ".netrc" docs/'
	# Inherited false positive, fixtured so it is a decision rather than a surprise: a
	# one-word search PATTERN is indistinguishable from a path after quote stripping, so
	# grepping the tree for the literal stem is blocked — exactly as `grep -rn ".env" docs/`
	# has always been.
	st_blocked 'grep -rn "id_rsa" docs/'
	# `.pem`/`.key` after the one-time advisory is spent: the container extension alone is
	# not evidence, and the commonest file bearing it is a public certificate.
	st_allowed 'cat fullchain.pem'
	st_allowed 'openssl x509 -in cert.pem -noout -subject'
	# Names that merely CONTAIN a secret word: a path, an identifier, a monkey.
	st_allowed 'echo "$SSH_KEY_PATH"'
	st_allowed 'echo "$AWS_ACCESS_KEY_ID"'
	st_allowed 'echo "$GPG_KEY_ID"'
	st_allowed 'echo "$KEYCLOAK_URL"'
	st_allowed 'echo "$PRIVATE_REPO_URL"'
	st_allowed 'printf "using keyring %s\n" "$KEYRING_BACKEND"'
	st_allowed 'echo "$MONKEY"'
	# Builtins that set an attribute and print nothing.
	st_allowed 'export GITHUB_TOKEN'
	st_allowed 'export NPM_TOKEN OPENAI_API_KEY'
	st_allowed 'declare -p my_array'
	# Names that END in a secret word but are ordinary program variables. Every
	# fixture above puts the benign word LAST, so they passed by construction and
	# hid the overshoot that shipped: `$key` and `$page_token` were both blocked.
	st_allowed 'echo "$key"'
	st_allowed 'echo "$token"'
	st_allowed 'echo "$sort_key"'
	st_allowed 'echo "$page_token"'
	st_allowed 'echo "$csrf_token"'
	st_allowed 'echo "$public_key"'
	st_allowed 'echo "$LICENSE_KEY"'
	st_allowed 'printf "%s\n" "${cursor_token}"'
	# ...but the exemption is for the lowercase program variable, not for the shell's
	# uppercase convention, where a bare `$TOKEN` is as credential-shaped as it gets.
	st_blocked 'echo "$TOKEN"'
	st_blocked 'echo "$KEY"'
	st_blocked 'declare -p TOKEN'
	# ...and the qualifier list is a list, not a wildcard.
	st_blocked 'echo "$api_key"'
	st_blocked 'echo "$access_token"'
	st_blocked 'echo "$refresh_token"'
	# `${VAR:+…}` and `${VAR+…}` expand to the literal — this IS the presence check
	# the block reason recommends, and blocking it contradicted the remedy.
	st_allowed 'echo "${GITHUB_TOKEN:+set}"'
	st_allowed 'echo "${GITHUB_TOKEN+present}"'
	st_allowed '[ -n "${AWS_SECRET_ACCESS_KEY:+x}" ] && echo set'
	# A here-string is data, and an arithmetic shift is arithmetic.
	st_allowed 'grep -q "cat .env" <<< "$line"'
	st_allowed 'echo $((1 << 8))'
	# A commit BODY is one quoted argument. Splitting the guard's own segment stream on
	# newlines re-split it and made the body's second line a leading command — that is
	# the AMH ledger row D007 class, arriving through the transport rather than the scan.
	st_allowed 'git commit -m "Fix the guard.

cat .env was blocked by its own message.
"'
	st_allowed 'git commit -m "line one
git push --force origin main
"'
	# `<` inside quoted text is prose, not a redirection (AMH ledger row D007).
	st_allowed 'git commit -m "never read < .env directly"'
	st_allowed "git commit -m 'use < .env nowhere'"
	st_allowed 'echo "a < b"'
	# Write destinations expose nothing; the in-place edit prints nothing.
	st_allowed 'cp .env.example .env'
	st_allowed 'sed -i "s/x/y/" .env'
	st_allowed 'tee .env'
	st_allowed 'sort -o .env /tmp/pairs'
	# Ordinary pushes that merely LOOK like the new rails.
	st_allowed "git push -u origin $BRANCH_PREFIX/mirror-work"
	st_allowed "git push -u origin $BRANCH_PREFIX/x:$BRANCH_PREFIX/x"
	# Readers pointed at ordinary files, and a redirection from one.
	st_allowed 'awk 1 README.md'
	st_allowed 'wc -l README.md'
	st_allowed 'md5sum harness/dist/AMH.md'
	st_allowed 'tr "a" "b" < README.md'
	st_allowed 'sort docs/LEDGER.md'
	# A branch whose name merely CONTAINS the default branch name. The first of these was
	# `st_blocked` while the namespace test stood, and passed for the wrong reason — the
	# namespace denied it before the default-branch patterns were ever asked about the
	# substring. Now it tests what its comment always claimed.
	st_allowed "git push -u origin ${DEFAULT_BRANCH}tenance"
	st_allowed "git push -u origin $BRANCH_PREFIX/$DEFAULT_BRANCH-cleanup"
	st_blocked "git push -u origin refs/heads/$DEFAULT_BRANCH"
	# Fail-open on an empty or odd command.
	st_allowed ''
	st_allowed '   '

	# --- the pre-push rail (git-native, P13). prepush_verdict is pure over four fields.
	local pp_zero=0000000000000000000000000000000000000000
	local pp_a=1111111111111111111111111111111111111111
	local pp_b=2222222222222222222222222222222222222222
	# Push to the default branch is denied whatever the shas.
	st_prepush_blocked "refs/heads/$DEFAULT_BRANCH" "$pp_a" "refs/heads/$DEFAULT_BRANCH" "$pp_b"
	st_prepush_blocked "refs/heads/x" "$pp_a" "refs/heads/$DEFAULT_BRANCH" "$pp_zero"
	# Deleting a remote branch (local sha all-zero) is denied.
	st_prepush_blocked '(delete)' "$pp_zero" "refs/heads/$BRANCH_PREFIX/x" "$pp_a"
	# Creating a branch (remote sha all-zero) runs no ancestry test and is allowed.
	st_prepush_allowed "refs/heads/$BRANCH_PREFIX/x" "$pp_a" "refs/heads/$BRANCH_PREFIX/x" "$pp_zero"
	st_prepush_allowed 'refs/heads/feature' "$pp_a" 'refs/heads/feature' "$pp_zero"
	# Fast-forward passes; non-fast-forward (force by effect) is denied; undetermined (missing
	# objects / shallow clone) fails OPEN. The ancestry seam is stubbed; real glue is in
	# test-ladder-guards.sh.
	st_prepush_ff ff allow "refs/heads/$BRANCH_PREFIX/x" "$pp_b" "refs/heads/$BRANCH_PREFIX/x" "$pp_a"
	st_prepush_ff nonff block "refs/heads/$BRANCH_PREFIX/x" "$pp_a" "refs/heads/$BRANCH_PREFIX/x" "$pp_b"
	st_prepush_ff undetermined allow "refs/heads/$BRANCH_PREFIX/x" "$pp_a" "refs/heads/$BRANCH_PREFIX/x" "$pp_b"
	# No branch-prefix check (AMH ledger row DA022): an assigned name the repo does not prefix
	# passes a fast-forward and a create exactly like a session ref.
	st_prepush_ff ff allow 'refs/heads/claude/assigned-name' "$pp_b" 'refs/heads/claude/assigned-name' "$pp_a"
	st_prepush_allowed 'refs/heads/claude/assigned-name' "$pp_a" 'refs/heads/claude/assigned-name' "$pp_zero"
	# Tagging is an owner step, and this rail sees the RESOLVED ref — so unlike the flag rail
	# it also catches `git push origin v1`, which arrives here as `refs/tags/v1`. Creating,
	# moving and deleting are all denied; the delete case is checked by the tag arm, which
	# sits above the delete arm, so its reason has to fit a deletion too.
	st_prepush_blocked 'refs/tags/amh-v1.2.3' "$pp_a" 'refs/tags/amh-v1.2.3' "$pp_zero"
	st_prepush_blocked 'refs/tags/amh-v1.2.3' "$pp_a" 'refs/tags/amh-v1.2.3' "$pp_b"
	st_prepush_blocked '(delete)' "$pp_zero" 'refs/tags/amh-v1.2.3' "$pp_a"
	# A BRANCH whose name merely contains `tags` is not a tag.
	st_prepush_allowed "refs/heads/$BRANCH_PREFIX/tags-cleanup" "$pp_a" "refs/heads/$BRANCH_PREFIX/tags-cleanup" "$pp_zero"

	# --- machine mode (`--machine`; see MACHINE MODE in the header) ---
	# Every ALLOWED case below is a command the project guard refuses, permanently or once, so each
	# fails against a script whose machine mode changes nothing. Every BLOCKED case must keep its
	# own reason, so a machine mode that skipped too much fails them. The one-time tiers get FRESH,
	# unspent state files here, so a machine mode that still fired an advisory would refuse the
	# `.env`, `.pem`, deletion, interpreter and hook-file cases — and the check after them fails
	# if machine mode wrote any state file at all (AMH ledger row DD063).
	local mm_dir mm_f
	local mm_old_dotenv_set=${DOTENV_ADVISORY_STATE+x} mm_old_dotenv=${DOTENV_ADVISORY_STATE:-}
	local mm_old_keymaterial_set=${KEYMATERIAL_ADVISORY_STATE+x} mm_old_keymaterial=${KEYMATERIAL_ADVISORY_STATE:-}
	local mm_old_destructive_set=${DESTRUCTIVE_ADVISORY_STATE+x} mm_old_destructive=${DESTRUCTIVE_ADVISORY_STATE:-}
	local mm_old_interpreter_set=${INTERPRETER_ADVISORY_STATE+x} mm_old_interpreter=${INTERPRETER_ADVISORY_STATE:-}
	local mm_old_hookfile_set=${HOOKFILE_ADVISORY_STATE+x} mm_old_hookfile=${HOOKFILE_ADVISORY_STATE:-}
	mm_dir=$(mktemp -d "${TMPDIR:-/tmp}/amh-machine-self-test.XXXXXX") || exit 1
	DOTENV_ADVISORY_STATE=$mm_dir/dotenv
	KEYMATERIAL_ADVISORY_STATE=$mm_dir/keymaterial
	DESTRUCTIVE_ADVISORY_STATE=$mm_dir/destructive
	INTERPRETER_ADVISORY_STATE=$mm_dir/interpreter
	HOOKFILE_ADVISORY_STATE=$mm_dir/hookfile
	# The permanent deletion verdicts, the reported incident's own command first.
	st_machine blocked bash 'cmd /c "rmdir /s /q \"D:\My Documents\Projects\_scratch_sitevideo\profile\""' 'nested quotes'
	st_machine blocked bash "cmd /c rmdir /s /q \\" 'the filesystem root'
	st_machine blocked bash 'rm -rf /' 'the filesystem root'
	st_machine blocked bash 'rm -rf ~' 'your home directory'
	st_machine blocked bash 'xargs rm -rf ~' 'your home directory'
	st_machine blocked bash '< list.txt rm -rf ~' 'your home directory'
	st_machine blocked bash 'git --git-dir="$HOME/.cfg" --work-tree="$HOME" clean -fd' 'your home directory'
	st_machine blocked powershell 'cmd /c "rmdir /s /q \"D:\My Documents\Projects\_scratch_sitevideo\profile\""' 'nested quotes'
	st_machine blocked powershell "Remove-Item -Recurse -Force C:\\" 'the root of a Windows drive'
	st_machine blocked powershell "rm -r -fo D:\\" 'the root of a Windows drive'
	# The credential tier, whole.
	st_machine blocked bash 'cat .env' 'credential values'
	st_machine blocked bash 'cat id_ed25519' 'private key material'
	st_machine blocked bash 'cat ~/.aws/credentials' 'login tokens'
	st_machine blocked bash "tr '\\0' '\\n' < /proc/self/environ" 'Redirecting from'
	st_machine blocked bash 'printenv' 'prints credential values'
	st_machine blocked bash 'env' 'prints the environment'
	st_machine blocked bash 'echo "$GITHUB_TOKEN"' 'credential-shaped variable'
	st_machine blocked bash 'source .env' 'loads every credential'
	st_machine blocked bash 'gh auth token' 'GitHub token'
	st_machine blocked bash 'git credential fill' 'credential helper'
	st_machine blocked powershell 'gh auth token' 'GitHub token'
	st_machine blocked powershell 'cat C:\Users\dev\.netrc' 'login tokens'
	# The refusal to pass what the guard could not read.
	st_machine blocked bash $'cat <<EOF\nrm -rf /' 'could not find the end of a heredoc'
	# AMH's own process: the push rails, the pre-push rail's off switches, the forge/API rail.
	st_machine allowed bash 'git push --force origin main'
	st_machine allowed bash 'git push origin main'
	st_machine allowed bash 'git push'
	st_machine allowed bash 'git push origin refs/tags/v1.0.0'
	st_machine allowed bash 'git push --no-verify origin feature'
	st_machine allowed bash 'git -c core.hooksPath=/dev/null push origin feature'
	st_machine allowed bash 'git config core.hooksPath .githooks'
	st_machine allowed bash 'gh api -X DELETE repos/o/r/git/refs/heads/x'
	st_machine allowed powershell 'git push --force origin main'
	# Every one-time tier, and the ladder warning (`st_machine allowed` refuses a warning too).
	st_machine allowed bash 'rm -rf build'
	st_machine allowed bash 'git reset --hard "$BASE"'
	st_machine allowed bash 'ls | xargs rm -rf'
	st_machine allowed bash 'supabase db reset'
	st_machine allowed bash 'ls -la .env'
	st_machine allowed bash 'openssl x509 -in cert.pem -noout -text'
	st_machine allowed bash "python3 -c \"import shutil; shutil.rmtree('build')\""
	st_machine allowed bash 'rm .git/hooks/pre-push'
	st_machine allowed bash 'scripts/ladder.sh 2>&1 | tail -n 20'
	st_machine allowed powershell 'Remove-Item -Recurse -Force .\build'
	st_machine allowed powershell 'cmd /c "rd /s /q build"'
	for mm_f in "$mm_dir"/*; do
		[ -e "$mm_f" ] || continue
		# A worker saw only its own machine cases; the parent counts each name once.
		if [ "$ST_JOBS" -gt 1 ]; then
			printf '%s\n' "${mm_f##*/}" >>"$ST_SPLIT_DIR/machine.$ST_WORKER"
			continue
		fi
		printf 'SELF-TEST FAIL: machine mode wrote advisory state: %s\n' "${mm_f##*/}" >&2
		ST_FAILS=$((ST_FAILS + 1))
	done
	rm -f -- "${mm_dir:?}"/*
	rmdir -- "$mm_dir" 2>/dev/null || :
	if [ -n "$mm_old_dotenv_set" ]; then DOTENV_ADVISORY_STATE=$mm_old_dotenv; else unset DOTENV_ADVISORY_STATE; fi
	if [ -n "$mm_old_keymaterial_set" ]; then KEYMATERIAL_ADVISORY_STATE=$mm_old_keymaterial; else unset KEYMATERIAL_ADVISORY_STATE; fi
	if [ -n "$mm_old_destructive_set" ]; then DESTRUCTIVE_ADVISORY_STATE=$mm_old_destructive; else unset DESTRUCTIVE_ADVISORY_STATE; fi
	if [ -n "$mm_old_interpreter_set" ]; then INTERPRETER_ADVISORY_STATE=$mm_old_interpreter; else unset INTERPRETER_ADVISORY_STATE; fi
	if [ -n "$mm_old_hookfile_set" ]; then HOOKFILE_ADVISORY_STATE=$mm_old_hookfile; else unset HOOKFILE_ADVISORY_STATE; fi

	rm -f -- "$self_keymaterial_advisory_state"
	if [ -n "$old_keymaterial_advisory_state_set" ]; then
		KEYMATERIAL_ADVISORY_STATE=$old_keymaterial_advisory_state
	else
		unset KEYMATERIAL_ADVISORY_STATE
	fi
	rm -f -- "$self_dotenv_advisory_state"
	if [ -n "$old_dotenv_advisory_state_set" ]; then
		DOTENV_ADVISORY_STATE=$old_dotenv_advisory_state
	else
		unset DOTENV_ADVISORY_STATE
	fi
	rm -f -- "$self_destructive_advisory_state"
	if [ -n "$old_destructive_advisory_state_set" ]; then
		DESTRUCTIVE_ADVISORY_STATE=$old_destructive_advisory_state
	else
		unset DESTRUCTIVE_ADVISORY_STATE
	fi
	rm -f -- "$self_hookfile_advisory_state"
	if [ -n "$old_hookfile_advisory_state_set" ]; then
		HOOKFILE_ADVISORY_STATE=$old_hookfile_advisory_state
	else
		unset HOOKFILE_ADVISORY_STATE
	fi

	# Antigravity's denial carries the reason as a JSON string, so the escaping is checked byte
	# for byte, without a JSON reader: a quote, a backslash, the three named controls, two others
	# and DEL escaped, and UTF-8 and the shell's own metacharacters passed through untouched.
	st_json_quote $'q"b\\n\nt\tr\rx\001y\037z\177 — ü `$(x)` & \\u0041' \
		'"q\"b\\n\nt\tr\rx\u0001y\u001fz\u007f — ü `$(x)` & \\u0041"'
	st_verdict
}

# Print the destructive advisories this session fired and never saw re-attempted, one per
# line. It reports an OBSERVED artifact — the rail's own state files — and it is the whole
# of what this rail can honestly say about compliance: it knows a prompt fired and it knows
# whether the command came back. It does NOT know whether anyone looked, and no guard, gate,
# CI step or decision procedure may read this output as evidence that a check happened or
# did not (P3, AMH ledger row D014). It is a sentence for whoever reads the transcript.
#
# Exit is always 0, including when the state files are absent, which is the ordinary case in
# a session that deleted nothing.
#
# The two state directories are one record split in two (see advisory_state_dir), so the report
# is the union of advised signatures minus the union of resumed ones: a deletion advised where
# both were written and resumed where only one was is not abandoned. Each line is tagged with
# the file it came from, `A` advised or `R` resumed, and the set difference is awk's.
advisory_report() {
	local state line
	local -a ADVISORY_STATES=()
	advisory_state_files destructive 2>/dev/null || return 0
	for state in "${ADVISORY_STATES[@]}"; do
		# Opened silently: a failed open would print the state file's path, which carries this
		# repository's location (AMH ledger row DD097).
		if [ -f "$state" ] && [ -r "$state" ]; then
			while IFS= read -r line || [ -n "$line" ]; do printf 'A %s\n' "$line"; done 2>/dev/null <"$state"
		fi
		if [ -f "$state.resumed" ] && [ -r "$state.resumed" ]; then
			while IFS= read -r line || [ -n "$line" ]; do printf 'R %s\n' "$line"; done 2>/dev/null <"$state.resumed"
		fi
	done |
		LC_ALL=C awk '
			{ sig = substr($0, 3) }
			sig == "" { next }
			/^R / { resumed[sig] = 1; next }
			!(sig in seen) { seen[sig] = 1; order[++n] = sig }
			END { for (i = 1; i <= n; i++) if (!(order[i] in resumed)) print order[i] }'
	return 0
}

# The subagent-spawn speed bump. A THIRD entry point, and the one with the least vendor
# coupling of the three: it reads no field of the payload and makes no claim about which tool
# fired it, because the only fact it needs is that a spawn is about to happen — the adapter
# that wires it has already established that by matching. Parsing a spawn payload would tie
# this rail to one vendor's JSON for nothing, and an adapter for a host that spells the spawn
# differently can point at the same entry point unchanged.
#
# The payload is drained rather than ignored so a host writing to this process does not take
# EPIPE, and the drain is skipped on a terminal so an interactive invocation does not hang.
run_pretask() {
	HOOK_INVOCATION=1
	[ -t 0 ] || cat >/dev/null 2>&1 || :
	if needs_one_time_advisory subagent ''; then
		printf 'BLOCKED by the AMH command guard.\n\n%s\n' "$ADVISORY_REASON" >&2
		exit 2
	fi
	exit 0
}

# The subagent rail's trace, kept separate from advisory_report on purpose: that function's
# output is printed under a heading naming DESTRUCTIVE advisories, and folding a spawn count
# into it would put a true line under a false label. Prints nothing when no spawn proceeded,
# which is the ordinary case in a session that spawned nothing.
#
# Same bounded claim as its sibling, and it matters more here because a count LOOKS like a
# measurement: this says a spawn was advised and went ahead. It does not say the spawns
# overlapped, that any of them was unnecessary, or that anyone weighed the rule. No guard,
# gate, CI step or decision procedure may read it as evidence of a check (P3, AMH ledger row
# D014).
spawn_report() {
	local state count=0 n
	local -a ADVISORY_STATES=()
	advisory_state_files subagent 2>/dev/null || return 0
	for state in "${ADVISORY_STATES[@]}"; do
		[ -e "$state.resumed" ] || continue
		n=$(LC_ALL=C grep -c '' "$state.resumed" 2>/dev/null) || continue
		count=$((count + n))
	done
	[ "$count" -gt 0 ] || return 0
	printf '%s\n' "$count"
	return 0
}

# Machine mode has three entry points: the hook and the two inspections. The others belong to
# a repository — git's pre-push stdin, the spawn speed bump, this file's fixture matrix and the
# advisory reports — so with `--machine` they are a usage error, and a usage error exits 2, which
# a host reads as a refusal: a misspelled user-level hook refuses every call rather than letting
# every call through unjudged.
if [ "$MACHINE_MODE" -eq 1 ]; then
	case "${1:-}" in
	"" | --command | --powershell) ;;
	*)
		printf 'usage: %s --machine [--command CMD|--powershell CMD]\n' "$0" >&2
		exit 2
		;;
	esac
fi

case "${1:-}" in
"") run_hook ;;
--command)
	if check_command "${2:-}"; then
		[ -n "$WARN_REASON" ] && printf 'WARNING from the AMH command guard.\n\n%s\n' "$WARN_REASON" >&2
		exit 0
	fi
	printf '%s\n\n%s\n' "$BLOCK_HEADING" "$BLOCK_REASON" >&2
	exit 2
	;;
--powershell)
	if check_powershell_command "${2:-}"; then
		[ -n "$WARN_REASON" ] && printf 'WARNING from the AMH command guard.\n\n%s\n' "$WARN_REASON" >&2
		exit 0
	fi
	printf '%s\n\n%s\n' "$BLOCK_HEADING" "$BLOCK_REASON" >&2
	exit 2
	;;
--pre-push) run_prepush ;;
--pre-task) run_pretask ;;
--self-test) run_self_test ;;
--advisory-report) advisory_report ;;
--spawn-report) spawn_report ;;
*)
	printf 'usage: %s [--command CMD|--powershell CMD|--pre-push|--pre-task|--self-test|--advisory-report|--spawn-report]\n       %s --machine [--command CMD|--powershell CMD]\n' "$0" "$0" >&2
	exit 2
	;;
esac
