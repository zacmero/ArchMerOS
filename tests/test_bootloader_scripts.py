from pathlib import Path
import subprocess
import unittest

SYSTEM_SCRIPTS = Path(__file__).resolve().parents[1] / "install/system"


class BootloaderScriptsTest(unittest.TestCase):
    def test_shell_syntax(self):
        scripts = [
            SYSTEM_SCRIPTS / "apply-system.sh",
            SYSTEM_SCRIPTS / "apply-bootloader-system.sh",
            SYSTEM_SCRIPTS / "apply-bootloader-shared-esp-system.sh",
            SYSTEM_SCRIPTS / "apply-hibernate-system.sh",
            SYSTEM_SCRIPTS / "apply-nvidia-system.sh",
        ]
        subprocess.run(["bash", "-n", *[str(s) for s in scripts]], check=True)

    def test_bootloader_system_preserves_state_and_stages_cfg(self):
        text = (SYSTEM_SCRIPTS / "apply-bootloader-system.sh").read_text()
        self.assertIn('grubenv.bak', text)
        self.assertIn('fstab.bak', text)
        self.assertIn('could not determine UUID for /', text)
        self.assertIn('nvidia_drm.modeset=1', text)
        self.assertIn('staged_cfg="${grub_cfg}.staged"', text)
        self.assertIn('grub-script-check "${staged_cfg}"', text)

    def test_shared_esp_avoids_blind_vfat_and_verifies_nvram(self):
        text = (SYSTEM_SCRIPTS / "apply-bootloader-shared-esp-system.sh").read_text()
        self.assertNotIn('awk \'$2 == "vfat" { print $1; exit }\'', text)
        self.assertIn('c12a7328-f81f-11d2-ba4b-00a0c93bc93b', text)
        self.assertIn('/sys/firmware/efi/efivars', text)
        self.assertIn('fstab.bak', text)
        self.assertIn('expected EFI loader missing or empty', text)
        self.assertIn('efibootmgr --create', text)

    def test_hibernate_syncs_40_custom_and_stages_cfg(self):
        text = (SYSTEM_SCRIPTS / "apply-hibernate-system.sh").read_text()
        self.assertIn('apply-bootloader-system.sh', text)
        self.assertIn('staged_cfg="${grub_cfg}.staged"', text)
        self.assertIn('grub-script-check "${staged_cfg}"', text)
