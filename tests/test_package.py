from pathlib import Path
import unittest, plistlib, subprocess, re
class Package(unittest.TestCase):
    def test_identity(self):
        info = plistlib.loads(Path('Info.plist').read_bytes())
        self.assertTrue(info['LSUIElement'])
        self.assertEqual(info['CFBundleLocalizations'],['en'])
        self.assertIn('version = "'+info['CFBundleShortVersionString']+'"',Path('Cargo.toml').read_text())
    def test_build(self):
        subprocess.run(['bash','-n','build.sh'],check=True)
    def test_actions(self):
        for file in Path('.github/workflows').glob('*.yml'):
            for ref in re.findall(r'uses: (\S+)',file.read_text()):
                self.assertRegex(ref,r'@[a-f0-9]{40}$')
    def test_no_force_quit(self):
        engine = ''.join(p.read_text() for p in Path('src').rglob('*.rs'))
        self.assertIn('watcher.app.terminate()',engine)
        self.assertNotRegex(engine,r'forceTerminate|SIGKILL|libc::kill')
    def test_update_package(self):
        subprocess.run(["bash","-n","scripts/test-package.sh"],check=True)
        info = plistlib.loads(Path('Info.plist').read_bytes())
        self.assertIn(info['CFBundleIconFile'],Path('build.sh').read_text())
        self.assertIn(info['CFBundleIdentifier'],Path('Updates.swift').read_text())
        self.assertIn('direhawks/quitpulse/releases/latest/download/overview.png',Path('README.md').read_text())
        self.assertNotIn('Sparkle',Path('build.sh').read_text())
