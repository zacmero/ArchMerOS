# Bootloader

> For the active December 2026 workstation boot incident and the exact source-derived six-entry menu, shared ESP migration, backup and kernel contract, see [Workstation boot contract and recovery handoff](workstation-boot-contract.md). The apply scripts below are deployment tools, not a firmware-entry repair procedure. If the EFI executable survives, restore registration first without regenerating configuration.

## Current Default

ArchMerOS currently defaults to the plain GRUB `gfxterm` selector rather than a full GRUB theme.

That means the real boot screen uses:

- custom menu labels from `/etc/grub.d/40_custom`
- a custom mono GRUB font
- custom menu colors
- no active `GRUB_THEME`

This path was chosen because it preserves the classic terminal-style selector reliably.

## Files

- bootloader apply script: `install/system/apply-bootloader-system.sh`
- system apply entrypoint: `install/system/apply-system.sh`
- preview helper: `install/system/grub-preview.sh`
- tracked theme assets: `config/grub/themes/archmeros-80s/theme.txt`

## Apply On A Live System

From the repository root:

```bash
sudo bash install/system/apply-system.sh
```

If you only want the bootloader step:

```bash
sudo bash install/system/apply-bootloader-system.sh
```

If you are migrating an older BIOS/CSM ArchMerOS install onto a shared Windows EFI partition:

```bash
sudo bash install/system/apply-bootloader-shared-esp-system.sh
```

The bootloader script:

- backs up `/etc/default/grub`
- backs up `/etc/grub.d/40_custom`
- backs up `/etc/grub.d/10_linux`
- backs up `/boot/grub/grub.cfg`, `/boot/grub/grubenv`, and `/etc/fstab`
- regenerates GRUB fonts under `/boot/grub/themes/archmeros-80s`
- rewrites the ArchMerOS menu entries (and preserves `resume=UUID=...` and NVIDIA kernel args in `GRUB_CMDLINE_LINUX_DEFAULT`)
- stages `/boot/grub/grub.cfg.staged` and validates it with `grub-script-check` before replacing `/boot/grub/grub.cfg`

`install/system/apply-system.sh` now auto-selects this shared-ESP path when the machine looks like the Windows-owned/shared-ESP layout used on this workstation. The manual script remains available when you want to force the migration yourself.

The tracked menu also includes two direct fallback entries:

- `Arch Plain Recovery` with hotkey `p`
- `Arch LTS Plain Recovery` with hotkey `b`

Those boot to `multi-user.target` with `nomodeset` so they bypass more of the graphical/NVIDIA stack.

The shared-ESP migration script additionally:

- detects or accepts the shared EFI partition safely (checking `ARCHMEROS_SHARED_ESP_DEVICE`, `ARCHMEROS_SHARED_ESP_UUID`, mounted `/boot/efi`, or the GPT ESP on the same parent disk as `/` — never blindly picking an arbitrary FAT partition across disks)
- mounts it at `/boot/efi`
- backs up the current EFI contents and `/etc/fstab`
- adds `/boot/efi` to `/etc/fstab`
- installs `EFI/ArchMerOS/grubx64.efi` without touching `EFI/Microsoft` and verifies the `.efi` file is non-empty
- checks `/sys/firmware/efi/efivars`: uses `--no-nvram` only when `efivars` are unavailable, and otherwise verifies/creates the `ArchMerOS` entry in UEFI NVRAM via `efibootmgr`

On GRUB-based ArchMerOS systems, boot image generation is also pinned away from Boot Loader Specification layout through:

- [install/system/etc/kernel/install.conf](/home/zacmero/projects/ArchMerOS/install/system/etc/kernel/install.conf)

That forces `kernel-install` to `layout=other`, so future kernel or dracut updates keep using the classic `/boot/vmlinuz-*` and `/boot/initramfs-*.img` path instead of trying to write entries under `/boot/efi/<machine-id>/...`.

If a usable swap target exists, the bootloader script also keeps `resume=UUID=...` in the GRUB kernel command line so hibernation stays available after future reruns of the bootloader path.

Hibernate support is handled separately by:

- [install/system/apply-hibernate-system.sh](/home/zacmero/projects/ArchMerOS/install/system/apply-hibernate-system.sh)
- [install/system/etc/dracut.conf.d/archmeros-hibernate.conf](/home/zacmero/projects/ArchMerOS/install/system/etc/dracut.conf.d/archmeros-hibernate.conf)

That path detects the active swap target, appends `resume=UUID=...` to `GRUB_CMDLINE_LINUX_DEFAULT`, and keeps dracut's `resume` module in the initramfs. `install/system/apply-system.sh` now runs that step automatically when a usable swap target exists.

Backups are written to:

```text
/boot/grub/archmeros-backups/YYYYMMDD-HHMMSS
```

## Default Plain Selector Settings

The current GRUB defaults written by the apply script are:

- `GRUB_TIMEOUT_STYLE=menu`
- `GRUB_TERMINAL_OUTPUT=gfxterm`
- `GRUB_FONT=/boot/grub/themes/archmeros-80s/DejaVuSansMono18.pf2`
- `GRUB_COLOR_NORMAL='light-cyan/black'`
- `GRUB_COLOR_HIGHLIGHT='black/light-magenta'`
- `GRUB_THEME` commented out

## Preview

`grub2-theme-preview` is only useful for the old theme path and is not fully trustworthy for the current plain selector mode.

The practical test for the current setup is an actual reboot.

If you still want to inspect the generated bootloader config:

```bash
sudo grep -n 'terminal_output\|loadfont\|menu_color_\|menuentry ' /boot/grub/grub.cfg
```

## Notes

- The plain selector can change font, entry labels, and colors.
- The plain selector cannot cleanly replace the top `GNU GRUB version ...` header with a custom `ARCHMEROS` title.
- If ArchMerOS later moves back to a full GRUB theme, the `GRUB_THEME` path can be re-enabled in the apply script.
- If Linux is currently booted in BIOS/CSM mode, EFI files can still be installed safely, but firmware boot order cannot be rewritten from that session. In that case, rerun the shared-ESP script from a UEFI-booted ArchMerOS session or add `\EFI\ArchMerOS\grubx64.efi` manually in firmware.
- The normal `install/system/apply-system.sh` entrypoint now detects this shared-ESP layout and applies it automatically on matching hardware, so new ArchMerOS installs do not need the extra manual step on this machine class.
