# Workstation boot contract and recovery handoff — 2026-12-03

Status: **RESOLVED (2026-12-03)** — native UEFI ArchMerOS boot is restored on Patriot partition 5 (`Boot0001* ArchMerOS` first in `BootOrder: 0001,0000`, `Boot0000* Windows Boot Manager` retained second), and the shared-ESP/bootloader/hibernate scripts have been hardened for future installs. For the machine-specific incident timeline and verification, see the [mero-maintenance recovery runbook](https://github.com/zacmero/mero-maintenance/blob/main/guides/archmeros-uefi-boot-recovery-2026-12-03.md). This document records the ArchMerOS boot contract and must not be overwritten. It is not an installer.

## Source authority and provenance

Implementation inspected on master, reported head 040d0a2ca0dc154ef66b884ffc6e8eab7dd7fad4, on 2026-12-03. The installed disk's live files and UUIDs are authoritative for this particular installation; source scripts describe the intended contract, not proof that their latest output is deployed.

| Source | Role |
|---|---|
| [docs/bootloader.md](bootloader.md) | Current selector and shared ESP design |
| [apply-bootloader-system.sh](../install/system/apply-bootloader-system.sh) | Machine-specific custom menu renderer and defaults |
| [apply-bootloader-shared-esp-system.sh](../install/system/apply-bootloader-shared-esp-system.sh) | Explicit Windows-owned/shared ESP migration |
| [config/grub/40_custom](../config/grub/40_custom) | **Comment-only scaffold**, not the installed menu |
| [apply-system.sh](../install/system/apply-system.sh) | Automatic profile selection; broad system deployment |
| [kernel/install.conf](../install/system/etc/kernel/install.conf) | GRUB-safe kernel image layout |
| [apply-nvidia-system.sh](../install/system/apply-nvidia-system.sh), [NVIDIA profile](nvidia-pascal.md) | Driver, kernel command line and dracut behavior |
| [apply-hibernate-system.sh](../install/system/apply-hibernate-system.sh), [dracut resume profile](../install/system/etc/dracut.conf.d/archmeros-hibernate.conf) | Swap resume handling |
| [RECOVERY.md](../RECOVERY.md) | Historical rescue instructions; old disk paths and backup filenames must be checked against current code |
| [UPDATE_WORKFLOW.md](../UPDATE_WORKFLOW.md) | Update and system snapshot policy |
| [SSD migration guide](https://github.com/zacmero/mero-maintenance/blob/main/guides/ssd-migration-windows-wsl-arch-grub.md) | Later machine-specific migration; supersedes March disk layout |

Relevant history:
- [2026-03-23 aedcd8e](https://github.com/zacmero/ArchMerOS/commit/aedcd8ef90c04d0f4408a96d85fa668842277300): original themed GRUB, a/l/s/v hotkeys, saved-default one-time tests; explicitly not initially deployed and stock entries originally retained. Current implementation differs.
- [2026-03-25 5c0b633](https://github.com/zacmero/ArchMerOS/commit/5c0b633265f7c752a34d56feaeebf1f19e58ab55): custom GRUB incorporated into root system apply.
- [2026-03-30 b45a47b](https://github.com/zacmero/ArchMerOS/commit/b45a47b56cb1733cfc7d3508e056d4235b89f0a1): dedicated migration from BIOS/CSM to a Windows-owned ESP; no requirement to replace Microsoft loader.
- [2026-04-04 9256247](https://github.com/zacmero/ArchMerOS/commit/925624712b235c665c6716fe6556c06ecfd46e87): earlier wrong boot-artifact layout repaired; classic kernel images, NVIDIA DKMS and plain recovery entries verified at that time. No raw dracut --regenerate-all.
- [2026-04-09 b36102f](https://github.com/zacmero/ArchMerOS/commit/b36102f61dbbaf769e7e8bae75d6958805c30e62): shared-ESP and NVIDIA profile auto-detection added to apply-system.
- [2026-04-11 d5f17ec](https://github.com/zacmero/ArchMerOS/commit/d5f17ec794026499223569f6bec96eb2a23d813d): resume UUID and dracut resume module verified in then-current installed system. The April UUID is historical and MUST NOT be reused after SSD migration.
- Later SSD migration documented in mero-maintenance cloned the old Arch root onto the Patriot SSD, updated root and swap UUIDs, installed EFI GRUB from the new root with --no-nvram, and wiped the old SSD after independent boot testing.

## 1. Actual boot layers and current failure

Expected native UEFI route:

    Gigabyte/AMI firmware (NVRAM entry ArchMerOS, if registered)
      -> Patriot P210 shared FAT32 ESP, partition 1 (100 MB)
      -> \EFI\ArchMerOS\grubx64.efi
      -> GRUB modules/prefix and /boot/grub/grub.cfg on native Arch ext4
      -> custom GRUB menu selects kernel + initramfs on native Arch ext4
      -> root=UUID=<current Arch root UUID>
      -> native OS / greeter

Independent Windows route:

    UEFI Windows Boot Manager -> \EFI\Microsoft\Boot\bootmgfw.efi -> Windows

The later SSD migration places native Arch root on Patriot partition 5 (645 GB ext4, label ArchMerOS), swap on partition 6 (8 GB), Windows on partition 3 (300 GB), and mounts the shared ESP at /boot/efi. Historical names /dev/sda1, /dev/sda5, /dev/sda6 are not stable. The TEAM 240 GB SSD formerly held root/swap, but is now reformatted for MaltOS. Do not use old /dev/sdc1 as root or restore old UUIDs.

The 2026-12-03 failure occurs before any Arch GRUB menu is observed: Legacy WinRE initially booted, changing firmware settings to UEFI restored Windows, and only the Windows UEFI entry is now visible. A missing/hidden/stale Arch entry or invalid EFI file is a strong hypothesis, not proven. The previously working boot may also have used a Legacy route; its exact path is unknown. The bare Patriot BBS item disappearing in UEFI-only mode is consistent with filtering Legacy options. Do not interpret it as lost Linux partitions or evidence that Windows erased GRUB. Do not conflate absence of a UEFI entry with a kernel/initramfs failure.

## 2. Exact custom selector contract

The renderer uses findmnt -no UUID / to discover the native root UUID, detects /boot/intel-ucode.img, and detects the swap UUID from active non-zram device swap or installed fstab. It writes /etc/grub.d/40_custom mode 0755 with shell header and literal menuentry blocks. It makes /etc/grub.d/10_linux mode 0644 (not executable) to prevent duplicate generated Linux entries. **The tracked config/grub/40_custom is not a usable replacement.** Never copy that scaffold over the live file.

Every entry starts with:

~~~text
search --no-floppy --fs-uuid --set=root <CURRENT_ROOT_UUID>
linux /boot/vmlinuz-<KERNEL> root=UUID=<CURRENT_ROOT_UUID> rw <ENTRY_ARGS>
initrd [ /boot/intel-ucode.img if present ] /boot/initramfs-<KERNEL>.img
~~~

| Hotkey | Exact entry | Kernel | Args profile |
|---|---|---|---|
| a | ArchMerOS | linux | quiet |
| l | ArchMerOS LTS | linux-lts | quiet |
| s | ArchMerOS Safe Verbose | linux | safe |
| v | ArchMerOS LTS Safe Verbose | linux-lts | safe |
| p | Arch Plain Recovery | linux | plain recovery |
| b | Arch LTS Plain Recovery | linux-lts | plain recovery |

Literal profiles emitted by the script (not a command to execute):

~~~text
quiet: usbcore.autosuspend=-1 quiet loglevel=3 systemd.show_status=false vt.global_cursor_default=0 [resume=UUID=<CURRENT_SWAP_UUID> when discovered]
safe: usbcore.autosuspend=-1 systemd.show_status=true loglevel=4
plain recovery: usbcore.autosuspend=-1 systemd.unit=multi-user.target nomodeset systemd.show_status=true loglevel=4
~~~

The two plain entries bypass the graphical stack; they still require a working GRUB and kernel/initramfs. If menu appears but graphical boot fails, use p or b (prefer b if suspect mainline kernel). Do not repair graphics until that failure is observed. The source does not generate a Windows menuentry in 40_custom: Windows chainloading, if present on the actual machine, is provided elsewhere and should be preserved; do not invent a seventh tracked entry or require a Windows item to prove the six-entry selector works.

Current /etc/default/grub values written by renderer:

~~~text
GRUB_DEFAULT=saved
GRUB_DISTRIBUTOR='ArchMerOS'
GRUB_TIMEOUT='4'
GRUB_TIMEOUT_STYLE=menu
GRUB_TERMINAL_OUTPUT=gfxterm
GRUB_FONT='/boot/grub/themes/archmeros-80s/DejaVuSansMono18.pf2'
GRUB_COLOR_NORMAL='light-cyan/black'
GRUB_COLOR_HIGHLIGHT='black/light-magenta'
~~~

GRUB_THEME is commented out, not a full graphical theme. The theme assets and generated PF2 fonts remain under /boot/grub/themes/archmeros-80s. Preserve grubenv (saved_entry and any one-time test state); grub-reboot "ArchMerOS" changes the GRUB menu choice, **not** UEFI BootNext and cannot recover a missing firmware entry.

## 3. Shared ESP implementation and its limitations

The script apply-bootloader-shared-esp-system.sh:
- requires root; accepts ARCHMEROS_SHARED_ESP_DEVICE or ARCHMEROS_SHARED_ESP_UUID; otherwise selects the first matching PARTLABEL 'EFI system partition' or first vfat device. This autodetection is not safe enough for an emergency on a multi-disk system; always verify and explicitly identify the Patriot ESP.
- checks /boot/efi is mounted from the expected device or mounts it.
- copies ESP contents to /boot/grub/archmeros-backups/<timestamp>/shared-esp/esp-backup.
- rewrites or appends the vfat UUID entry for /boot/efi in fstab with umask=0077,shortname=winnt 0 2.
- invokes the full custom renderer (rewrites 40_custom, defaults, fonts and grub.cfg).
- executes grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=ArchMerOS --recheck; adds --no-nvram if /sys/firmware/efi is absent.

The migration guide's later grub-install explicitly used --no-nvram after moving the root. This flag neither deletes nor creates a firmware entry; it leaves registration unchanged. Thus a perfectly intact EFI loader can be inaccessible after firmware entry loss. The script does not install a generic fallback via --removable, and does not set the Windows Boot Manager path to GRUB. The present contents of EFI/BOOT are unknown.

apply-system auto-runs shared ESP when BIOS/CSM, Microsoft directory or a Windows firmware entry is detected; skip/force env flags exist. It also changes audio, Bluetooth, build, keyboard, kernel, monitor, sleep, update safety, NVIDIA, hibernation and greeter settings. **Do not run apply-system, apply-bootloader-shared-esp-system, or apply-bootloader-system to recover a missing firmware entry.** They do far more than required and the renderer may derive a wrong root/swap from an unsuitable rescue environment. If intentionally rebuilding custom config later, use the installed native root with verified UUIDs and compare against backups first.

## 4. Existing backups: inspect before regenerating

Current code (not the older example filenames in RECOVERY.md) creates:
- /boot/grub/archmeros-backups/YYYYMMDD-HHMMSS/grub.default.bak
- /boot/grub/archmeros-backups/YYYYMMDD-HHMMSS/40_custom.bak
- /boot/grub/archmeros-backups/YYYYMMDD-HHMMSS/10_linux.bak
- /boot/grub/archmeros-backups/YYYYMMDD-HHMMSS/grub.cfg.bak
- /boot/grub/archmeros-backups/YYYYMMDD-HHMMSS/shared-esp/esp-backup/ (when shared ESP script was run)

The renderer also removes old PF2 font files before regenerating them. Inspect available backup dates and actual contents; migration-era backups may refer to the old root. Do not blindly copy an old grub.cfg or restore an entire ESP (would overwrite current Windows files). Prefer preserving the working installed configuration over rebuilding.

UPDATE_WORKFLOW.md and the snapshot helper also describe an external restic system backup under WONDERBOX/backup HD/ArchMerOS-restic. It may contain /boot, /etc, /opt, /root, /usr, /var; home, /mnt and user data are excluded by design. Actual existence, date, password availability and coverage are unverified; current helper defaults to keep_last=1 while the prose says 2. Inspect snapshots without running create/prune or restoring over the live root. Never print or commit snapshot credentials. Restore any needed individual boot files to a separate staging directory for comparison first.

## 5. Kernel, dracut, NVIDIA and hibernation: preserve the working architecture

Tracked /etc/kernel/install.conf:
~~~ini
layout=other
initrd_generator=dracut
~~~

Kernel and initramfs are ordinary files on root ext4 /boot, not UKIs/BLS under the 100 MB ESP. Expected standard/LTS paths are /boot/vmlinuz-linux, /boot/initramfs-linux.img, /boot/vmlinuz-linux-lts, /boot/initramfs-linux-lts.img. Profile scripts also generate initramfs-<pkgbase>-fallback.img (not directly used by the six tracked entries). Do not switch to systemd-boot, BLS, UKI, mkinitcpio or generic dracut --regenerate-all.

NVIDIA profile (GTX 1060 Pascal, legacy nvidia-580xx-dkms): add_drivers rather than force_drivers for nvidia/nvidia_modeset/nvidia_uvm/nvidia_drm; uefi="no"; omit nouveau. Profile adds rd.driver.blacklist=nouveau modprobe.blacklist=nouveau nvidia_drm.modeset=1 nvidia_drm.fbdev=1 to GRUB_CMDLINE_LINUX_DEFAULT. **Nuance:** the custom renderer writes literal menu-entry command lines and does not incorporate GRUB_CMDLINE_LINUX_DEFAULT into those entries. Do not assume NVIDIA args are in the actual custom entries, or alter them now; inspect installed grub.cfg and preserve the previously working values. The bootloader renderer also resets that default variable; the later NVIDIA and hibernate profiles amend it. These ordering/consistency details are potential future hardening work, not today's diagnosis.

Hibernate profile installs dracut resume module and adds current resume=UUID to GRUB defaults; renderer separately includes it in quiet entries. Never reuse April's swap UUID. If Arch may have been hibernated, assess that before writable mounting or booting with altered resume behavior; do not clear swap/reinitialize it. Native read-only ext4 inspection should use ro,noload. The profile scripts regenerate kernels/initramfs explicitly per /usr/lib/modules/<version>/pkgbase:

~~~text
dracut --force --hostonly --no-hostonly-cmdline /boot/initramfs-<pkgbase>.img <version>
dracut --force --no-hostonly /boot/initramfs-<pkgbase>-fallback.img <version>
~~~

These are implementation details, not immediate recovery commands. Only consider rebuilding if actual evidence points to missing/mismatched images. Use installed package versions, inspect module availability with modinfo -k, and review the update history. The post-update check is NOT read-only: it can add greeter to seat group. Do not run it during diagnosis. No upgrades or broad profile apply during this boot-entry incident.

## 6. Agent's shortest safe route

Start in elevated native Windows, not in WSL virtual EFI. Read-only bcdedit /enum firmware /v, disk identity and shared ESP file listing from the maintenance runbook. If Windows has no Arch entry and the original EFI executable exists, the next operation is restoration of the firmware registration, NOT rebuilding the six entries or kernels. An EFI file hash alone does not prove its prefix is correct. A direct one-time boot from file, if firmware provides it, can validate that.

If required use a UEFI live USB, identify actual Patriot by model/capacity/partition identities, preserve BootOrder and ESP backup, inspect the installed root read-only if available, and use efibootmgr --create-only followed by --bootnext with actual entry ID. The NVRAM-only operation does not touch root or EFI file contents. Do not demand a full root disk clone before this bounded firmware-only test if no disk errors are present, but preserve the backup gate for filesystem/EFI writes. Maintain Windows as fallback. Do not use WSL --mount on the active Windows disk or pass it to a VM.

If EFI loads but GRUB reports missing prefix, inspect live boot/grub and historical backup configs; distinguish old-root reference from missing EFI file. If menu appears, the firmware entry problem is resolved and the six entries are the next checkpoint. If no native boot medium, no accessible firmware file picker or insufficient permissions, report only the minimal unavoidable intervention. Never overwrite Microsoft bootmgfw.efi, the fallback executable, or Windows BCD as a shortcut. Do not run broad deployment scripts during recovery.

Only if necessary after verified backups, restore/reinstall just the Arch EFI loader from the verified installed root using the maintenance runbook; keep existing grub.cfg if correct. A generic grub-mkconfig or copying the tracked 40_custom scaffold could remove the intended menu. Before replacing a config, stage/compare/check it, verify root/swap UUIDs, all six entries, font, grubenv, kernel/initramfs and any existing Windows chainloader. Reboot only with a way to resume the agent or a planned recovery path.

**Acceptance:** native Arch root = current Patriot ext4 partition 5 (not WSL), verified swap and workspace mounts, six custom entries preserved, both kernel paths intact, Windows still boots independently, repeat cold boot succeeds. Record the actual cause only once evidence proves it.

## 7. Post-recovery follow-up (not emergency scope)

- **Hardening implemented:** `apply-bootloader-shared-esp-system.sh` now resolves the ESP safely on the same parent disk as `/` (removing the multi-disk `vfat` fallback), checks `/sys/firmware/efi/efivars`, verifies `grubx64.efi` and `efibootmgr` NVRAM registration, and backs up `fstab`. `apply-bootloader-system.sh` and `apply-hibernate-system.sh` back up `grubenv`/`fstab`, preserve `resume=UUID=` and NVIDIA args in `GRUB_CMDLINE_LINUX_DEFAULT`, keep `40_custom` aligned on standalone hibernate runs, and validate `grub.cfg.staged` with `grub-script-check` before replacing `grub.cfg`.
