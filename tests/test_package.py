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
