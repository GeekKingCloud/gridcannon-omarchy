# Security

Grid Cannon is a local Omarchy shell plugin. Its QML widget runs unsandboxed
inside the Omarchy shell process, and its launcher scripts call `omarchy`,
`omarchy-shell` and `hyprctl` to enable, open, close and disable the plugin.
It has no network access, saved-game file, service or runtime dependency.

If you find a bug that could cause unsafe command execution, writes outside the
plugin's install paths, changes to other plugins or shell configuration, unsafe
IPC handling, or a shell crash or hang triggered by the plugin, please use
GitHub's private vulnerability reporting for this repository if it is
available.

If private reporting is not available, open a regular issue with only a short
summary and ask for a private contact before sharing exploit details, local
paths, logs or proof-of-concept commands.

For ordinary crashes, rule errors, layout problems or theme issues, open a
regular issue.
