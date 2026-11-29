# Harmony Server

An internal, maker-only Harmony App for managing the Harmony server through named `harmony` CLI operations. It is not part of Harmony's public Apps release.

The `HSRHarmonyServer` plugin covers `harmony build` and the `harmony server` commands: status, logs, deploy, restart, stop, start, rollback, health, and environment settings. It passes arguments as an array, never through a shell. Environment values go to the CLI over standard input and are not echoed.