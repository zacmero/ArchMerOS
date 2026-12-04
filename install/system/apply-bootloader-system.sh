#!/usr/bin/env bash

set -euo pipefail

if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
  printf 'apply-bootloader-system: run as root\n' >&2
  exit 1
fi

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
theme_source_dir="${repo_root}/config/grub/themes/archmeros-80s"
theme_target_dir="/boot/grub/themes/archmeros-80s"
grub_default="/etc/default/grub"
grub_custom="/etc/grub.d/40_custom"
grub_linux="/etc/grub.d/10_linux"
grub_cfg="/boot/grub/grub.cfg"
backup_root="/boot/grub/archmeros-backups/$(date +%Y%m%d-%H%M%S)"

mkdir -p "${backup_root}"
mkdir -p "${theme_target_dir}"
rm -f "${theme_target_dir}"/*.pf2

cp -a "${grub_default}" "${backup_root}/grub.default.bak"
cp -a "${grub_custom}" "${backup_root}/40_custom.bak" 2>/dev/null || true
cp -a "${grub_linux}" "${backup_root}/10_linux.bak" 2>/dev/null || true
cp -a "${grub_cfg}" "${backup_root}/grub.cfg.bak" 2>/dev/null || true
cp -a /boot/grub/grubenv "${backup_root}/grubenv.bak" 2>/dev/null || true
cp -a /etc/fstab "${backup_root}/fstab.bak" 2>/dev/null || true

install -m 0644 "${theme_source_dir}/theme.txt" "${theme_target_dir}/theme.txt"
if compgen -G "/usr/share/grub/themes/starfield/terminal_box_*.png" > /dev/null; then
  install -m 0644 /usr/share/grub/themes/starfield/terminal_box_*.png "${theme_target_dir}/"
fi

mono_font="$(fc-match -f '%{file}\n' 'Bitstream Vera Sans Mono' | head -n 1)"
mono_font_bold="$(fc-match -f '%{file}\n' 'Bitstream Vera Sans Mono:style=Bold' | head -n 1)"
menu_font="$(fc-match -f '%{file}\n' 'DejaVu Sans Mono' | head -n 1)"
if [[ -z "${mono_font:-}" || ! -f "${mono_font}" ]]; then
  printf 'apply-bootloader-system: could not find Bitstream Vera Sans Mono via fontconfig\n' >&2
  exit 1
fi
if [[ -z "${mono_font_bold:-}" || ! -f "${mono_font_bold}" ]]; then
  mono_font_bold="${mono_font}"
fi
if [[ -z "${menu_font:-}" || ! -f "${menu_font}" ]]; then
  printf 'apply-bootloader-system: could not find DejaVu Sans Mono via fontconfig\n' >&2
  exit 1
fi

grub-mkfont -s 14 -o "${theme_target_dir}/BitstreamVeraSansMono14.pf2" "${mono_font}"
grub-mkfont -s 16 -o "${theme_target_dir}/BitstreamVeraSansMono16.pf2" "${mono_font}"
grub-mkfont -s 18 -o "${theme_target_dir}/BitstreamVeraSansMono18.pf2" "${mono_font}"
grub-mkfont -s 12 -o "${theme_target_dir}/BitstreamVeraSansMono12.pf2" "${mono_font}"
grub-mkfont -s 18 -o "${theme_target_dir}/DejaVuSansMono18.pf2" "${menu_font}"
grub-mkfont -s 24 -o "${theme_target_dir}/BitstreamVeraSansMonoBold24.pf2" "${mono_font_bold}"
grub-mkfont -s 30 -o "${theme_target_dir}/BitstreamVeraSansMonoBold30.pf2" "${mono_font_bold}"
grub-mkfont -s 40 -o "${theme_target_dir}/BitstreamVeraSansMonoBold40.pf2" "${mono_font_bold}"

root_uuid="$(findmnt -no UUID /)"
if [[ -z "${root_uuid:-}" ]]; then
  printf 'apply-bootloader-system: could not determine UUID for /\n' >&2
  exit 1
fi
boot_has_intel_ucode=0
[[ -f /boot/intel-ucode.img ]] && boot_has_intel_ucode=1

detect_resume_uuid() {
  local swap_source swap_uuid

  if [[ -r /proc/swaps ]]; then
    swap_source="$(
      awk 'NR > 1 && $1 ~ "^/dev/" && $1 !~ /^\/dev\/zram/ { print $1; exit }' /proc/swaps
    )"
    if [[ -n "${swap_source:-}" ]]; then
      swap_uuid="$(blkid -s UUID -o value "${swap_source}" 2>/dev/null || true)"
      if [[ -n "${swap_uuid:-}" ]]; then
        printf '%s\n' "${swap_uuid}"
        return 0
      fi
    fi
  fi

  if [[ -r /etc/fstab ]]; then
    swap_source="$(
      awk '$3 == "swap" && $1 ~ /^UUID=/ { sub(/^UUID=/, "", $1); print $1; exit }' /etc/fstab
    )"
    if [[ -n "${swap_source:-}" ]]; then
      printf '%s\n' "${swap_source}"
      return 0
    fi

    swap_source="$(
      awk '$3 == "swap" && $1 ~ "^/dev/" { print $1; exit }' /etc/fstab
    )"
    if [[ -n "${swap_source:-}" ]]; then
      swap_uuid="$(blkid -s UUID -o value "${swap_source}" 2>/dev/null || true)"
      if [[ -n "${swap_uuid:-}" ]]; then
        printf '%s\n' "${swap_uuid}"
        return 0
      fi
    fi
  fi

  return 1
}

resume_uuid="$(detect_resume_uuid || true)"

quiet_args="usbcore.autosuspend=-1 quiet loglevel=3 systemd.show_status=false vt.global_cursor_default=0"
if [[ -n "${resume_uuid:-}" ]]; then
  quiet_args="${quiet_args} resume=UUID=${resume_uuid}"
fi
safe_args="usbcore.autosuspend=-1 systemd.show_status=true loglevel=4"
recovery_args="usbcore.autosuspend=-1 systemd.unit=multi-user.target nomodeset systemd.show_status=true loglevel=4"

{
  printf '#!/bin/sh\n'
  printf 'exec tail -n +3 $0\n'
  printf '\n'
  printf "menuentry 'ArchMerOS' --hotkey=a {\n"
  printf "  search --no-floppy --fs-uuid --set=root %s\n" "${root_uuid}"
  printf "  linux /boot/vmlinuz-linux root=UUID=%s rw %s\n" "${root_uuid}" "${quiet_args}"
  if [[ "${boot_has_intel_ucode}" -eq 1 ]]; then
    printf "  initrd /boot/intel-ucode.img /boot/initramfs-linux.img\n"
  else
    printf "  initrd /boot/initramfs-linux.img\n"
  fi
  printf "}\n\n"
  printf "menuentry 'ArchMerOS LTS' --hotkey=l {\n"
  printf "  search --no-floppy --fs-uuid --set=root %s\n" "${root_uuid}"
  printf "  linux /boot/vmlinuz-linux-lts root=UUID=%s rw %s\n" "${root_uuid}" "${quiet_args}"
  if [[ "${boot_has_intel_ucode}" -eq 1 ]]; then
    printf "  initrd /boot/intel-ucode.img /boot/initramfs-linux-lts.img\n"
  else
    printf "  initrd /boot/initramfs-linux-lts.img\n"
  fi
  printf "}\n\n"
  printf "menuentry 'ArchMerOS Safe Verbose' --hotkey=s {\n"
  printf "  search --no-floppy --fs-uuid --set=root %s\n" "${root_uuid}"
  printf "  linux /boot/vmlinuz-linux root=UUID=%s rw %s\n" "${root_uuid}" "${safe_args}"
  if [[ "${boot_has_intel_ucode}" -eq 1 ]]; then
    printf "  initrd /boot/intel-ucode.img /boot/initramfs-linux.img\n"
  else
    printf "  initrd /boot/initramfs-linux.img\n"
  fi
  printf "}\n\n"
  printf "menuentry 'ArchMerOS LTS Safe Verbose' --hotkey=v {\n"
  printf "  search --no-floppy --fs-uuid --set=root %s\n" "${root_uuid}"
  printf "  linux /boot/vmlinuz-linux-lts root=UUID=%s rw %s\n" "${root_uuid}" "${safe_args}"
  if [[ "${boot_has_intel_ucode}" -eq 1 ]]; then
    printf "  initrd /boot/intel-ucode.img /boot/initramfs-linux-lts.img\n"
  else
    printf "  initrd /boot/initramfs-linux-lts.img\n"
  fi
  printf "}\n\n"
  printf "menuentry 'Arch Plain Recovery' --hotkey=p {\n"
  printf "  search --no-floppy --fs-uuid --set=root %s\n" "${root_uuid}"
  printf "  linux /boot/vmlinuz-linux root=UUID=%s rw %s\n" "${root_uuid}" "${recovery_args}"
  if [[ "${boot_has_intel_ucode}" -eq 1 ]]; then
    printf "  initrd /boot/intel-ucode.img /boot/initramfs-linux.img\n"
  else
    printf "  initrd /boot/initramfs-linux.img\n"
  fi
  printf "}\n\n"
  printf "menuentry 'Arch LTS Plain Recovery' --hotkey=b {\n"
  printf "  search --no-floppy --fs-uuid --set=root %s\n" "${root_uuid}"
  printf "  linux /boot/vmlinuz-linux-lts root=UUID=%s rw %s\n" "${root_uuid}" "${recovery_args}"
  if [[ "${boot_has_intel_ucode}" -eq 1 ]]; then
    printf "  initrd /boot/intel-ucode.img /boot/initramfs-linux-lts.img\n"
  else
    printf "  initrd /boot/initramfs-linux-lts.img\n"
  fi
  printf "}\n"
} > "${grub_custom}"

chmod 0755 "${grub_custom}"

# Keep the curated ArchMerOS entries as the visible Linux menu and avoid duplicates.
if [[ -f "${grub_linux}" ]]; then
  chmod 0644 "${grub_linux}"
fi

default_cmdline="${quiet_args}"
if [[ -f /etc/modprobe.d/archmeros-nvidia.conf ]] || grep -qE 'nvidia_drm\.modeset=1' "${grub_default}" 2>/dev/null; then
  for nv_arg in rd.driver.blacklist=nouveau modprobe.blacklist=nouveau nvidia_drm.modeset=1 nvidia_drm.fbdev=1; do
    if [[ " ${default_cmdline} " != *" ${nv_arg} "* ]]; then
      default_cmdline="${default_cmdline} ${nv_arg}"
    fi
  done
fi

python3 - <<'PY' "${grub_default}" "${theme_target_dir}/theme.txt" "${default_cmdline}"
import re
import sys

path, theme, default_cmdline = sys.argv[1], sys.argv[2], sys.argv[3]
with open(path, "r", encoding="utf-8") as f:
    text = f.read()

replacements = {
    r"^GRUB_DEFAULT=.*$": "GRUB_DEFAULT=saved",
    r"^GRUB_DISTRIBUTOR=.*$": "GRUB_DISTRIBUTOR='ArchMerOS'",
    r"^GRUB_TIMEOUT=.*$": "GRUB_TIMEOUT='4'",
    r"^GRUB_TIMEOUT_STYLE=.*$": "GRUB_TIMEOUT_STYLE=menu",
    r"^GRUB_CMDLINE_LINUX_DEFAULT=.*$": f"GRUB_CMDLINE_LINUX_DEFAULT='{default_cmdline}'",
    r"^#?GRUB_FONT=.*$": "GRUB_FONT='/boot/grub/themes/archmeros-80s/DejaVuSansMono18.pf2'",
    r"^#?GRUB_TERMINAL_OUTPUT=.*$": "GRUB_TERMINAL_OUTPUT=gfxterm",
    r"^#?GRUB_COLOR_NORMAL=.*$": "GRUB_COLOR_NORMAL='light-cyan/black'",
    r"^#?GRUB_COLOR_HIGHLIGHT=.*$": "GRUB_COLOR_HIGHLIGHT='black/light-magenta'",
    r"^GRUB_BACKGROUND=.*$": "#GRUB_BACKGROUND='/usr/share/endeavouros/splash.png'",
    r"^#?GRUB_THEME=.*$": f"#GRUB_THEME='{theme}'",
}

for pattern, repl in replacements.items():
    text, count = re.subn(pattern, repl, text, flags=re.MULTILINE)
    if count == 0 and not pattern.startswith("^#?GRUB_THEME"):
        text += "\n" + repl + "\n"

if "GRUB_FONT=" not in text:
    text += "\nGRUB_FONT='/boot/grub/themes/archmeros-80s/DejaVuSansMono18.pf2'\n"

with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PY

staged_cfg="${grub_cfg}.staged"
rm -f "${staged_cfg}"
grub-mkconfig -o "${staged_cfg}"
if command -v grub-script-check >/dev/null 2>&1; then
  grub-script-check "${staged_cfg}"
fi
mv -f "${staged_cfg}" "${grub_cfg}"

printf 'archmeros bootloader applied\n'
printf 'backup: %s\n' "${backup_root}"
printf 'theme: %s\n' "${theme_target_dir}/theme.txt"
printf 'entries: %s\n' "${grub_custom}"
printf 'one-time test: grub-reboot "ArchMerOS" && reboot\n'
