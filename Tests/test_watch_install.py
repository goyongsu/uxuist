"""Offline tests; no Apple account or real device required."""
import hashlib
import importlib.util
import os
from pathlib import Path
import plistlib
import stat
import tempfile
import unittest
from unittest.mock import patch
import zipfile

spec = importlib.util.spec_from_file_location("watch_install", Path(__file__).resolve().parents[1] / "Helpers/watch-install.py")
watch = importlib.util.module_from_spec(spec)
spec.loader.exec_module(watch)
ROOT = "Payload/Phone.app/Watch/Test Watch.app"
BUNDLE = "test.watch"
TARGET = "12345678-ABCD-1234-ABCD-123456789012"
PHONE = "22345678-ABCD-1234-ABCD-123456789012"
INFO = {"CFBundleIdentifier": BUNDLE, "CFBundleExecutable": "TestWatch", "CFBundleSupportedPlatforms": ["WatchOS"]}


class Tests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.base = Path(self.tmp.name)
        self.ipa = self.base / "test.ipa"
        self.dest = self.base / "out"
        self.dest.mkdir()

    def tearDown(self):
        self.tmp.cleanup()

    def fixture(self, root=ROOT, info=INFO, extras=(), executable=True):
        with zipfile.ZipFile(self.ipa, "w") as z:
            z.writestr(root + "/Info.plist", plistlib.dumps(info))
            if executable:
                entry = zipfile.ZipInfo(root + "/TestWatch")
                entry.external_attr = (stat.S_IFREG | 0o755) << 16
                z.writestr(entry, b"binary")
            z.writestr(root + "/PlugIns/Widget.appex/_CodeSignature/CodeResources", b"widget signature")
            z.writestr(root + "/Frameworks/Example.framework/SC_Info/license", b"license")
            for name, value in extras:
                z.writestr(name, value)
            z.writestr("Payload/Phone.app/Phone", b"iPhone binary")

    def extract(self, root=ROOT, bundle=BUNDLE):
        return watch.extract_watch(self.ipa, root, bundle, self.dest)

    def test_companion_only_and_preserved_bytes(self):
        self.fixture()
        before = hashlib.sha256(self.ipa.read_bytes()).digest()
        app = self.extract()
        self.assertEqual(app.name, "Test Watch.app")
        self.assertEqual((app / "TestWatch").read_bytes(), b"binary")
        self.assertTrue(os.stat(app / "TestWatch").st_mode & 0o111)
        self.assertEqual((app / "PlugIns/Widget.appex/_CodeSignature/CodeResources").read_bytes(), b"widget signature")
        self.assertEqual((app / "Frameworks/Example.framework/SC_Info/license").read_bytes(), b"license")
        self.assertFalse((app / "Phone").exists())
        self.assertEqual(hashlib.sha256(self.ipa.read_bytes()).digest(), before)

    def test_standalone(self):
        root = "Payload/Test.app"
        self.fixture(root=root)
        self.assertTrue(self.extract(root).exists())

    def test_wrong_platform(self):
        self.fixture(info=dict(INFO, CFBundleSupportedPlatforms=["iPhoneOS"]))
        with self.assertRaises(ValueError):
            self.extract()

    def test_wrong_bundle(self):
        self.fixture()
        with self.assertRaises(ValueError):
            self.extract(bundle="test.other")

    def test_missing_executable(self):
        self.fixture(executable=False)
        with self.assertRaises(ValueError):
            self.extract()

    def test_unsafe_path(self):
        self.fixture(extras=[(ROOT + "/../escape", b"bad")])
        with self.assertRaises(ValueError):
            self.extract()
        self.assertEqual(list(self.dest.iterdir()), [])

    def test_case_collision(self):
        self.fixture(extras=[(ROOT + "/testwatch", b"bad")])
        with self.assertRaises(ValueError):
            self.extract()

    def test_symlink(self):
        entry = zipfile.ZipInfo(ROOT + "/link")
        entry.external_attr = (stat.S_IFLNK | 0o777) << 16
        self.fixture(extras=[(entry, b"../../outside")])
        with self.assertRaises(ValueError):
            self.extract()

    def test_file_parent_conflict(self):
        self.fixture(extras=[(ROOT + "/TestWatch/child", b"bad")])
        with self.assertRaises(ValueError):
            self.extract()

    def test_filter_devices(self):
        data = {"devices": [
            {"identifier": PHONE, "hardwareProperties": {"platform": "iOS"}, "deviceProperties": {"name": "Phone"}},
            {"identifier": TARGET, "hardwareProperties": {"platform": "watchOS"}, "deviceProperties": {"name": "Watch"}, "connectionProperties": {"pairingState": "paired"}},
            {"identifier": "32345678-ABCD-1234-ABCD-123456789012", "hardwareProperties": {"platform": "watchOS"}, "connectionProperties": {"pairingState": "unpaired"}},
        ]}
        self.assertEqual([d["id"] for d in watch.parse_devices(data)], [TARGET])
        self.assertEqual(watch.parse_devices({"devices": [{"identifier": TARGET, "properties": {"platform": "watchOS", "name": "Watch", "pairingState": "paired"}}]})[0]["id"], TARGET)

    def test_direct_install_routes_correctly_and_cleans_up(self):
        self.fixture()
        seen = []
        def fake(args, timeout):
            if args[:2] == ["list", "devices"]:
                return {"devices": [{"identifier": TARGET, "hardwareProperties": {"platform": "watchOS"}}]}
            self.assertEqual(args[:5], ["device", "install", "app", "--device", TARGET])
            app = Path(args[5])
            self.assertTrue((app / "TestWatch").exists())
            seen.append(app)
            return {"deviceIdentifier": TARGET, "installedApplications": [{"bundleID": BUNDLE}]}
        with patch.object(watch, "coredevice", side_effect=fake):
            self.assertEqual(watch.install(self.ipa, ROOT, BUNDLE, TARGET)["bundle"], BUNDLE)
        self.assertFalse(seen[0].exists())

    def test_reject_wrong_target(self):
        self.fixture()
        with patch.object(watch, "devices", return_value=[{"id": TARGET}]), patch.object(watch, "coredevice") as command:
            with self.assertRaises(RuntimeError):
                watch.install(self.ipa, ROOT, BUNDLE, PHONE)
            command.assert_not_called()

    def test_no_false_success(self):
        self.fixture()
        with patch.object(watch, "devices", return_value=[{"id": TARGET}]), patch.object(watch, "coredevice", return_value={"deviceIdentifier": TARGET, "installedApplications": [{"bundleID": "other"}]}):
            with self.assertRaises(RuntimeError):
                watch.install(self.ipa, ROOT, BUNDLE, TARGET)

    def test_launch_request(self):
        with patch.object(watch, "devices", return_value=[{"id": TARGET}]), patch.object(watch, "coredevice", return_value={}) as command:
            self.assertEqual(watch.launch(BUNDLE, TARGET), {"bundle": BUNDLE, "device": TARGET})
            command.assert_called_once_with(["device", "process", "launch", "--device", TARGET, BUNDLE], 60)

    def test_launch_refuses_wrong_target(self):
        with patch.object(watch, "devices", return_value=[{"id": TARGET}]), patch.object(watch, "coredevice") as command:
            with self.assertRaises(RuntimeError):
                watch.launch(BUNDLE, PHONE)
            command.assert_not_called()

    def test_launch_rejects_invalid_bundle(self):
        with patch.object(watch, "coredevice") as command:
            with self.assertRaises(ValueError):
                watch.launch("--help", TARGET)
            command.assert_not_called()

    def test_fairplay_diagnostic(self):
        class Failure:
            returncode = 1
            stdout = "The process was unable to launch due to a FairPlay failure."
        with patch.object(watch.subprocess, "run", return_value=Failure()):
            with self.assertRaisesRegex(RuntimeError, "FairPlay.*iPhone"):
                watch.coredevice(["device", "process", "launch"], 60)


if __name__ == "__main__":
    unittest.main()
