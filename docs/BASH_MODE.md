# Experimental bash mode

Status: experimental. Bash mode is a per-conversation escape hatch, not part
of Work and not a loosening of Work's WebAssembly sandbox. It exists for the
server's owner to inspect and operate the machine `harmonyd` itself runs on.
Nothing here makes shell execution available inside a Work script.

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
it with "Your plan doesn't include server machine." If the entitlement is
later removed, the worker does not offer the tool even when an old row still
has `bashMode` set.

## Session UI

Every **Work** session whose account is entitled to `host_machine` has a
terminal control in the trailing end of its top toolbar, before the
session's other controls. It is a direct toggle: secondary when off,
primary when on. Its accessibility label says whether it turns
experimental bash mode on or off, and its help text says commands run on
the Harmony server. Chat conversations never show it: it is a Work
control, and on the new-chat screen it appears once the pending kind is
Work.

On a conversation that exists, toggling saves the conversation at once. On
the new-chat screen the choice is pending local state and is written when
the first message creates the conversation. The control is independent of
temporary-chat state.

## Prompt and prompt cache

A reply whose conversation has bash mode on, and whose owner is entitled to
it, gets the `agent.bash` prompt section after the shared agent instructions
and before the conversation section. That section tells the model that it may
use the `bash` tool on the Harmony server, that each command is independent
(shell state does not persist), and that destructive or irreversible commands
need the person's explicit request.

Bash mode is part of the prompt-cache scope. Ordinary, Work, bash-mode and
Work+bash-mode replies use separate prompt-cache pins and provider cache keys,
so a pin made without `bash` never hides the tool and a pin made with it never
offers it to a conversation where it is off.

## The `bash` tool

The tool's name is `bash`. Its input is:

- `command` (string, required): the shell command to run;
- `timeout` (integer seconds, optional): 600 by default, clamped to 1…1800.

The worker runs the command on the machine and as the operating-system user
running `harmonyd`, with `/bin/bash -c`. Its initial working directory is the
server process's current directory. Commands start with the server process's
environment, standard input closed, and no shell state shared with any other
call. A command that needs a particular directory must `cd` inside its own
command text.

Standard output and standard error are one combined stream in the order the
command writes them. The runner reads that stream incrementally while the
process runs, so output cannot fill a pipe and deadlock the command. While a
call runs, output chunks are tool progress events; the reply writer batches
them at the reply's normal flush interval into the running tool call's
`output`, so opening the call shows its output so far. These progress chunks
are display state only: the model receives only the final result.

When the command ends, the tool answers text whose first line is `exit <code>`
followed by the combined output. Output longer than 4,000 characters is cut
exactly as tunnel call output is: the first and last 2,000 characters with a
line saying how many characters were cut. At most 256 KiB of output is
captured; past that the command is terminated and the first line is
`output limit reached (262144 bytes); command stopped`. At the timeout the
command is terminated and the first line is `timed out after <seconds>
seconds`. If bash cannot start, the first line is `could not start bash:
<error>`. A non-zero exit code is a result, not a tool failure. Stopping the
reply terminates the command and propagates the cancellation like any other
tool.

On a platform without `/bin/bash`, the tool answers `bash is not available on
this server platform.` rather than failing the reply. The feature is server
software; this fallback only keeps the server target portable.
