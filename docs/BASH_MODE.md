# Experimental bash mode

Status: experimental. Bash mode is a per-conversation escape hatch, not a
loosening of Work's WebAssembly sandbox. It lets a Work conversation run
shell commands on the computer it works on: the computer its Work folder
is on, through that computer's `harmony-tunnel` agent (DATA.md, Tunnel).
Commands never run on the server: `harmonyd` has no code that starts a
shell or a process for the `bash` tool. Nothing here makes shell execution
available inside a Work script.

## Data and access

`conversations` gains optional `bashMode`. True means the conversation has
bash mode on; missing means off. A row never needs to store false.

`ConversationSave` gains optional `bashMode`: nil leaves the conversation as
it is, true turns bash mode on, and false turns it off (the row's field is
cleared). `NewConversation` gains the same optional field, applied when the
first message creates the conversation. The setting is durable conversation
state and syncs with it. Changing it while a reply runs affects the next
reply, never the one already running.

Bash mode is gated by the existing `host_machine` entitlement. The apps hide
its control without that entitlement. `harmony-conversation-save` and
`harmony-send` refuse creating or turning on a bash-mode conversation without
it with "Your plan doesn't include bash mode." If the entitlement is
later removed, the worker does not offer the tool even when an old row still
has `bashMode` set.

A conversation's **computer** is the device of the Work folder Work's tunnel
tools use (DATA.md, Tunnel): the conversation's `kind` is `work` and a
`work_folders` row of the owner with a `device` has the conversation's
`folder` as its `path` (the first such row). Commands run only there. A
conversation with bash mode on and no computer still gets the tool, which
answers "Bash mode runs commands on this Work conversation's computer, and it
has none: choose a Work folder on one of your computers." and runs nothing.

## Session UI

Every **Work** session whose account is entitled to `host_machine` has a
terminal control in the trailing end of its top toolbar, before the
session's other controls. It is a direct toggle: secondary when off,
primary when on. Its accessibility label says whether it turns
experimental bash mode on or off, and its help text says commands run on
the session's chosen computer. Chat conversations never show it: it is a
Work control, and on the new-chat screen it appears once the pending kind is
Work.

On a conversation that exists, toggling saves the conversation at once. On
the new-chat screen the choice is pending local state and is written when
the first message creates the conversation. The control is independent of
temporary-chat state.

## Prompt and prompt cache

A reply whose conversation has bash mode on, and whose owner is entitled to
it, gets the `agent.bash` prompt section after the shared agent instructions
and before the conversation section. That section tells the model that it may
use the `bash` tool on the conversation's chosen computer, as the person's own
user there, that each command is independent (shell state does not persist)
and starts in the Work folder, and that destructive or irreversible commands
need the person's explicit request.

Bash mode is part of the prompt-cache scope. Ordinary, Work, bash-mode and
Work+bash-mode replies use separate prompt-cache pins and provider cache keys,
so a pin made without `bash` never hides the tool and a pin made with it never
offers it to a conversation where it is off.

## The `bash` tool

The tool's name is `bash`. Its input is:

- `command` (string, required): the shell command to run;
- `timeout` (integer seconds, optional): 600 by default, clamped to 1…1800.

Each use is a tunnel call (DATA.md, Tunnel) with tool `bash`, `input.command`
and `input.timeout`, in the conversation's Work folder. The worker checks the
computer is online (else it answers the tunnel's offline text), adds the
`queued` call with `harmony-tunnel-call-start` and follows it until it is
`done`; a bash call never becomes a background job. When the call has not
ended within its timeout plus 60 seconds, the worker cancels it and answers
"The computer did not answer in time.".

The computer's agent claims the call and runs the command as the user the
agent runs as, with `/bin/bash -c`. Its initial working directory is the
call's Work folder; a folder that is missing answers "Failed: The selected
Work folder is unavailable: <path>.". Commands start with the agent's
environment, standard input closed, and no shell state shared with any other
call. A command that needs another directory must `cd` inside its own
command text.

Standard output and standard error are one combined stream in the order the
command writes them. The agent reads that stream incrementally while the
process runs, so output cannot fill a pipe and deadlock the command, and
streams it as the call's live output with `harmony-tunnel-call-progress`, as
it does a script's (DATA.md, Background jobs). The worker turns what each
update adds to the live output into tool progress events; the reply writer
batches them at the reply's normal flush interval into the running tool
call's `output`, so opening the call shows its output so far. When more
output arrived between two updates than the live output keeps, the progress
shows a line `[… output not shown …]` in its place. These progress
chunks are display state only: the model receives only the final result.

When the command ends, the agent finishes the call with text whose first line
is `exit <code>` followed by the combined output, and the tool answers that
text. Text longer than 4,000 characters is cut exactly as tunnel call output
is: the first and last 2,000 characters with a line saying how many
characters were cut. At most 256 KiB of output is captured; past that the
command is terminated and the first line is `output limit reached (262144
bytes); command stopped`. At the timeout the command is terminated and the
first line is `timed out after <seconds> seconds`. If bash cannot start, the
first line is `could not start bash: <error>`. A non-zero exit code is a
result, not a tool failure. A bash call's output is never read for
`HSR.loadTools` marker lines. Stopping the reply cancels the call
(`harmony-tunnel-call-cancel`), the agent terminates the command, and the
cancellation propagates like any other tool.

On a computer without `/bin/bash`, the agent answers `bash is not available
on this computer.` rather than failing the reply. An agent that does not know
the `bash` tool answers its usual "Unsupported tunnel tool: bash.".
