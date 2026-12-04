#!/usr/bin/env bash

set -euo pipefail

if [[ "${EUID:-$(id -u)}" -ne 0 ]]; then
  printf 'apply-bootloader-shared-esp-system: run as root\n' >&2
  exit 1
fi

repo_root="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
efi_mount="/boot/efi"
timestamp="$(date +%Y%m%d-%H%M%S)"
backup_root="/boot/grub/archmeros-backups/${timestamp}/shared-esp"

detect_esp_device() {
  local root_source root_disk esp_candidates

  if [[ -n "${ARCHMEROS_SHARED_ESP_DEVICE:-}" ]]; then
    printf '%s\n' "${ARCHMEROS_SHARED_ESP_DEVICE}"
    return 0
  fi

  if [[ -n "${ARCHMEROS_SHARED_ESP_UUID:-}" ]]; then
    blkid -U "${ARCHMEROS_SHARED_ESP_UUID}"
    return 0
  fi

  if mountpoint -q "${efi_mount}"; then
    root_source="$(findmnt -no SOURCE "${efi_mount}" || true)"
    if [[ -n "${root_source:-}" && -b "${root_source}" ]]; then
      printf '%s\n' "${root_source}"
      return 0
    fi
  fi

  # Prefer the GPT ESP on the same physical disk as /, avoiding unrelated drives.
  root_source="$(findmnt -no SOURCE / 2>/dev/null || true)"
  if [[ -n "${root_source:-}" && -b "${root_source}" ]]; then
    root_disk="$(lsblk -no PKNAME "${root_source}" 2>/dev/null | head -n 1 || true)"
    if [[ -n "${root_disk:-}" && -b "/dev/${root_disk}" ]]; then
      esp_candidates="$(lsblk -nrpo NAME,PARTTYPE,FSTYPE "/dev/${root_disk}" 2>/dev/null | awk 'tolower($2) == "c12a7328-f81f-11d2-ba4b-00a0c93bc93b" && $3 == "vfat" { print $1 }')"
      if [[ -n "${esp_candidates:-}" && "$(printf '%s\n' "${esp_candidates}" | wc -l)" -eq 1 ]]; then
        printf '%s\n' "${esp_candidates}"
        return 0
      fi
    fi
  fi

  esp_candidates="$(blkid -t PARTLABEL='EFI system partition' -o device 2>/dev/null || true)"
  if [[ -n "${esp_candidates:-}" && "$(printf '%s\n' "${esp_candidates}" | wc -l)" -eq 1 ]]; then
    printf '%s\n' "${esp_candidates}"
    return 0
  fi

  printf 'apply-bootloader-shared-esp-system: ambiguous or missing ESP; set ARCHMEROS_SHARED_ESP_DEVICE or ARCHMEROS_SHARED_ESP_UUID\n' >&2
  return 1
}

esp_device="$(detect_esp_device)"
if [[ -z "${esp_device:-}" || ! -b "${esp_device}" ]]; then
  printf 'apply-bootloader-shared-esp-system: could not determine EFI partition\n' >&2
  exit 1
fi

esp_uuid="$(blkid -s UUID -o value "${esp_device}")"
if [[ -z "${esp_uuid:-}" ]]; then
  printf 'apply-bootloader-shared-esp-system: could not read EFI UUID from %s\n' "${esp_device}" >&2
  exit 1
fi

mkdir -p "${backup_root}"
mkdir -p "${efi_mount}"

if mountpoint -q "${efi_mount}"; then
  mounted_here="$(findmnt -no SOURCE "${efi_mount}")"
  if [[ "${mounted_here}" != "${esp_device}" ]]; then
    printf 'apply-bootloader-shared-esp-system: %s already mounted from %s, expected %s\n' "${efi_mount}" "${mounted_here}" "${esp_device}" >&2
    exit 1
  fi
else
  mount "${esp_device}" "${efi_mount}"
fi

cp -a "${efi_mount}/." "${backup_root}/esp-backup"
cp -a /etc/fstab "${backup_root}/fstab.bak" 2>/dev/null || true

if grep -Eq '^[[:space:]]*UUID=.*[[:space:]]+/boot/efi[[:space:]]+vfat' /etc/fstab; then
  python3 - <<'PY' "/etc/fstab" "${esp_uuid}"
import re
import sys

path, uuid = sys.argv[1], sys.argv[2]
with open(path, "r", encoding="utf-8") as f:
    text = f.read()

text = re.sub(
    r'^[ \t]*UUID=[^\s]+[ \t]+/boot/efi[ \t]+vfat[ \t]+.*$',
    f'UUID={uuid} /boot/efi vfat umask=0077,shortname=winnt 0 2',
    text,
    flags=re.MULTILINE,
)

with open(path, "w", encoding="utf-8") as f:
    f.write(text)
PY
else
  printf '\nUUID=%s /boot/efi vfat umask=0077,shortname=winnt 0 2\n' "${esp_uuid}" >> /etc/fstab
fi

bash "${repo_root}/install/system/apply-bootloader-system.sh"

grub_install_args=(
  --target=x86_64-efi
  --efi-directory="${efi_mount}"
  --bootloader-id=ArchMerOS
  --recheck
)

efi_vars_available=0
if [[ -d /sys/firmware/efi/efivars ]]; then
  efi_vars_available=1
else
  grub_install_args+=(--no-nvram)
fi

grub-install "${grub_install_args[@]}"

loader_path="${efi_mount}/EFI/ArchMerOS/grubx64.efi"
if [[ ! -s "${loader_path}" ]]; then
  printf 'apply-bootloader-shared-esp-system: expected EFI loader missing or empty: %s\n' "${loader_path}" >&2
  exit 1
fi

esp_partuuid="$(blkid -s PARTUUID -o value "${esp_device}" 2>/dev/null || true)"
esp_parent_disk="$(lsblk -no PKNAME "${esp_device}" 2>/dev/null | head -n 1 || true)"
esp_part_num="$(cat "/sys/class/block/${esp_device##*/}/partition" 2>/dev/null || true)"

if [[ "${efi_vars_available}" -eq 1 ]] && command -v efibootmgr >/dev/null 2>&1; then
  if ! efibootmgr -v 2>/dev/null | grep -qiE 'ArchMerOS.*\\EFI\\ArchMerOS\\grubx64\.efi'; then
    if [[ -n "${esp_parent_disk:-}" && -n "${esp_part_num:-}" ]]; then
      efibootmgr --create --disk "/dev/${esp_parent_disk}" --part "${esp_part_num}" \
        --label ArchMerOS --loader '\EFI\ArchMerOS\grubx64.efi'
    fi
  fi
  if [[ -n "${esp_partuuid:-}" ]] && ! efibootmgr -v 2>/dev/null | grep -qiE "ArchMerOS.*${esp_partuuid}.*grubx64\\.efi"; then
    printf 'apply-bootloader-shared-esp-system: WARNING: ArchMerOS NVRAM entry could not be matched to ESP PARTUUID %s\n' "${esp_partuuid}" >&2
  fi
fi

printf 'archmeros shared ESP bootloader applied\n'
printf 'efi-device: %s\n' "${esp_device}"
printf 'efi-uuid:   %s\n' "${esp_uuid}"
printf 'efi-mount:  %s\n' "${efi_mount}"
printf 'backup:     %s\n' "${backup_root}"
printf 'loader:     %s\n' "${loader_path}"

if [[ "${efi_vars_available}" -eq 0 ]]; then
  printf 'note: UEFI efivars are unavailable in this session (BIOS/CSM or chroot without efivarfs), so no NVRAM boot entry was created\n'
  if [[ -n "${esp_parent_disk:-}" && -n "${esp_part_num:-}" ]]; then
    printf 'next: boot in UEFI mode and run: efibootmgr --create --disk /dev/%s --part %s --label ArchMerOS --loader '\''\\EFI\\ArchMerOS\\grubx64.efi'\''\n' "${esp_parent_disk}" "${esp_part_num}"
  else
    printf 'next: boot ArchMerOS once in UEFI mode and rerun this script so NVRAM registration is written\n'
  fi
fi
