import importlib.util
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
import time
import unittest


ROOT = Path(__file__).resolve().parents[1]
EXT = ROOT / "config/archmeros/extensions/chatgpt-links"
HOST = EXT / "open-link.py"
NAME = "org.archmeros.open_link.json"


class BrowserLinksTest(unittest.TestCase):
    def test_native_host_rejects_non_web_targets(self):
        with tempfile.TemporaryDirectory() as tmp:
            subprocess.run([HOST, "--register", tmp], check=True)
            manifest = json.loads((Path(tmp) / "NativeMessagingHosts" / NAME).read_text())
            origin, = manifest["allowed_origins"]
            # A delegated URL would succeed, so rejection must happen in the host.
            (Path(tmp) / "gio").symlink_to(shutil.which("true"))
            for url in ["file:///etc/os-release", "javascript:alert(1)", "--help", "https://", 1]:
                message = json.dumps({"url": url}).encode()
                frame = struct.pack("=I", len(message)) + message
                result = subprocess.run(
                    [shutil.which("python3"), manifest["path"], origin], check=True,
                    input=frame, capture_output=True, env={**os.environ, "PATH": tmp},
                )
                self.assertEqual(json.loads(result.stdout[4:]), {"ok": False})

    @unittest.skipUnless(shutil.which("chromium") and shutil.which("gio") and
                         importlib.util.find_spec("playwright"), "requires Chromium, GIO and Playwright")
    def test_headless_chatgpt_click_uses_desktop_handler(self):
        from playwright.sync_api import sync_playwright

        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            config, data, profile = home / "config", home / "data", home / "chatgpt"
            apps = data / "applications"
            config.mkdir()
            apps.mkdir(parents=True)
            (config / "mimeapps.list").symlink_to(ROOT / "config/mimeapps.list")
            log = home / "received"
            log.touch()
            recorder = home / "record-url"
            recorder.write_text('#!/bin/sh\nprintf "%s\\n" "$1" >> "$TEST_LINK_LOG"\n')
            recorder.chmod(0o700)
            (apps / "firefox.desktop").write_text(
                "[Desktop Entry]\nType=Application\nName=Firefox test recorder\n"
                f'Exec="{recorder}" %u\nMimeType=x-scheme-handler/http;x-scheme-handler/https;\n'
            )
            subprocess.run([HOST, "--register", profile], check=True)
            env = {**os.environ, "HOME": tmp, "XDG_CONFIG_HOME": str(config),
                   "XDG_DATA_HOME": str(data), "XDG_DATA_DIRS": str(data),
                   "XDG_CONFIG_DIRS": str(config), "TEST_LINK_LOG": str(log)}
            for key in ("DISPLAY", "WAYLAND_DISPLAY", "DBUS_SESSION_BUS_ADDRESS", "BROWSER"):
                env.pop(key, None)
            with sync_playwright() as pw:
                ctx = pw.chromium.launch_persistent_context(
                    profile, executable_path=shutil.which("chromium"), headless=True,
                    chromium_sandbox=True, env=env, ignore_default_args=["--disable-extensions"],
                    args=[f"--load-extension={EXT}", "--disable-background-networking"],
                )
                url = "https://example.org/source?q=one%20two&lang=en#note"
                page = ctx.pages[0]
                ctx.route("**/*", lambda r: r.fulfill(content_type="text/html", body=(
                    f'<a id="out" href="{url}">source</a> '
                    f'<button id="popup" onclick="window.open(\'{url}\', \'_blank\', '
                    '\'noopener,noreferrer\')">source popup</button> '
                    '<a id="in" href="/c/test">conversation</a> '
                    '<a id="login" href="https://auth.openai.com/login">sign in</a>'
                )))
                page.goto("https://chatgpt.com/")
                for n, (trigger, click) in enumerate((
                    ("#out", {}), ("#out", {"modifiers": ["Control"]}),
                    ("#out", {"button": "middle"}), ("#popup", {}),
                ), 1):
                    page.locator(trigger).click(**click)
                    deadline = time.monotonic() + 5
                    while len(log.read_text().splitlines()) < n and time.monotonic() < deadline:
                        page.wait_for_timeout(50)
                    self.assertEqual(log.read_text().splitlines(), [url] * n)
                self.assertEqual(page.url, "https://chatgpt.com/")
                for other in ctx.pages:
                    if other != page:
                        other.wait_for_event("close", timeout=5000)
                self.assertEqual(len(ctx.pages), 1)
                page.locator("#in").click()
                self.assertEqual(page.url, "https://chatgpt.com/c/test")
                page.locator("#login").click()
                self.assertEqual(page.url, "https://auth.openai.com/login")
                self.assertEqual(log.read_text().splitlines(), [url] * 4)
                ctx.close()
