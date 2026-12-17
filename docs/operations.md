# Running dotnix

## First boot and new machines

Boot the full ISO in UEFI mode. Identify the intended disk by model and
size with `lsblk -dpno NAME,SIZE,MODEL,TRAN`. Run
`dotnix-install --check /dev/nvme0n1` with its actual path. This reads the
disk type, mount points, swap and read-only flag. It makes no changes and
does not test whether the selected layout fits. Verify backups before
running the interactive installer. The default layout erases the disk.

Use the [install sequence](../README.md#install) for adoption. Check
`journalctl -u dotnix-firstboot` if the new machine never asks to reboot.
After the reboot, confirm the expected system with `dotnix doctor`. Set up
the backup account and verify a restore before retiring the old machine.

The ISO gets a Home Manager configuration from `iso/reference.nix`.
Each host uses its own configuration at first login. Keep machine-specific
hardware in `hosts/<name>/`. Import `profiles/family.nix` only on laptops
that should share the second account, keyboard policy, storage and backup
settings. The installer creates a standalone host by default.

## Health

Open **Super+D → S → D** or search for **Dotnix doctor** in the launcher.
Use `dotnix doctor --json` for scripts. Exit code 0 means all checks passed,
1 means a warning or missing evidence. Review unknown results before relying
on the machine. The command runs as the logged-in user.

| Signal | What to do |
| --- | --- |
| System or user units | Inspect `systemctl --failed` or `systemctl --user --failed`, then the journal for each unit. |
| Disk | Check `journalctl -u disk-health` and `/var/lib/disk-health/status.json`. Verify a backup before repairs. |
| Backup older than 48 hours | Run `backup status`, `backup log`, then `backup now` when online. A timer can skip a run while offline or logged out. |
| Restore older than 32 days | Run `backup verify`, then check `backup status` for the completed result. |
| Install VM older than 72 hours | Inspect `journalctl -u install-test`. On te it runs at 03:30 plus up to 15 minutes, with at least 16 GiB available. It tests committed HEAD. |
| Kernel incidents | Run `dotnix doctor --verbose`. It shows up to 20 matching events across boots in the last seven days. |

On te, after a reboot, `dotnix-incident` records faults from the previous
boot under `/var/lib/crash-dumps/incident-*.json`. Compare kernel, init path
and AMDGPU parameters before changing a workaround. The latest 20 incident
reports are retained separately from device dumps. Keep these files local.
A hard freeze can leave no final journal entry.

The passwordless login keyring is opt-in on te for biometric login and
autologin. It creates an unencrypted keyring only when missing. LUKS protects
the locked disk. Disabling the option does not encrypt an existing keyring.

## Updates and recovery

1. Run `flake-updates check` in ready mode. Inspect `flake-updates status`
   and `flake-updates diff` for the inputs and the last built system changes.
2. Use `flake-updates apply` for the regular rebuild. In automatic mode,
   Home Manager activates first and the system is prepared for the next boot.
3. If automatic activation fails, check `flake-updates log` and
   `journalctl -u dotnix-update-boot`. Recovery tries the previous home and
   restores unchanged staged input files. A failed bootloader activation
   also attempts to restore the previous system profile and boot entry.
4. If the new generation boots badly, select the previous working generation
   in the boot menu. Verify it with `dotnix doctor`. Automatic recovery
   covers activation errors only. It cannot undo application data changes.
5. If no generation boots, start the recovery ISO, use `dotnix-mount` and
   inspect `/mnt` before entering with `nixos-enter --root /mnt`. For file
   recovery, restore to a separate directory and compare before replacing data.

## Mermaid in the terminal

The dotnix build of Codex draws supported Mermaid fences inline. For
flowcharts rejected by the native parser it retries with plain nodes and
edges, omitting group boxes, style declarations and emoji presentation
selectors. Copying the message still gives the original Markdown. The
renderer keeps its width and size limits.

For the original colors, groups and zoom, in tmux press **Ctrl+Q**, then **Shift+G**. The latest diagram in the pane
opens in a temporary window. Use **+** and **-** to zoom, **h j k l** to pan,
**0** to fit and **q** to return. Foot displays the image via Sixel.

If a tool such as Codex prints the source instead of a diagram, leave the
source in the pane and use the shortcut. For a clipped source, copy the
full block and run `mermaid --clipboard --view`. Files and stdin work too.

```sh
mermaid graph.mmd
mermaid --view notes.md
printf 'graph TD\n A --> B\n' | mermaid
```

Markdown files use the last fenced Mermaid block. The viewer runs the local
Mermaid CLI and removes temporary files when it exits.
