import pathlib, plistlib, subprocess, tempfile, unittest, zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
ICON = 'Sparkle.bundle/reels-options-icon.png'
APP = 'Payload/Instagram.app/'


class Ursta(unittest.TestCase):
    def test_stage(self):
        with tempfile.TemporaryDirectory() as tmp:
            bundle = pathlib.Path(tmp)/'Sparkle.bundle'
            subprocess.run(['bash', ROOT/'tools/stage-sparkle-bundle.sh', bundle, '--localizations-only'], check=True)
            self.assertTrue((pathlib.Path(tmp)/ICON).is_file())
            self.assertEqual((pathlib.Path(tmp)/ICON).read_bytes(), (ROOT/'resources'/ICON).read_bytes())
    def test_preview_requires_apply(self):
        text = (ROOT/'src/Features/Interface/UrstaTheme.m').read_text()
        apply = text.split('- (void)applyTapped {')[-1].split('- (void)cancelTapped')[0]
        self.assertEqual(apply.count('UrstaThemeApplyPickedWallpaper('), 1)
        self.assertEqual(text.count('UrstaThemeApplyPickedWallpaper('), 2, 'Only definition + explicit Apply allowed')
        self.assertIn('_dimSlider.maximumValue = 0.9;', text)
    def test_packaging(self):
        tool = ROOT/'tools/ursta_package.py'
        self.assertTrue(tool.exists(), 'missing Ursta packaging step')
        with tempfile.TemporaryDirectory() as tmp:
            src, out = (pathlib.Path(tmp)/x for x in ('base.ipa', 'final.ipa'))
            primary = {'CFBundlePrimaryIcon': {'CFBundleIconName': 'AppIcon'}}
            info = dict(CFBundleIcons=primary, CFBundleShortVersionString='458.0.0', CFBundleIdentifier='com.abddev.ursta')
            def package(missing=''):
                with zipfile.ZipFile(src,'w') as z:
                    z.writestr(APP+'Info.plist', plistlib.dumps(info))
                    if missing != 'dylib':
                        z.writestr(APP+'Frameworks/Sparkle.dylib', b'fixture')
                    if missing != 'icon':
                        z.write(ROOT/'resources'/ICON, APP+ICON)
                    for n in range(8 if missing == 'extension' else 9):
                        z.writestr(APP+f'PlugIns/{n}.appex/Info.plist', plistlib.dumps({}))
                subprocess.run(['python3',tool,'prepare',src,out],check=True)
                return subprocess.run(['python3',tool,'verify',out],capture_output=True,text=True)
            result = package()
            self.assertEqual(result.returncode,0,result.stderr)
            with zipfile.ZipFile(out) as z:
                p = plistlib.loads(z.read(APP+'Info.plist'))
                self.assertEqual(p['CFBundleIcons~original'],primary)
                self.assertEqual(p['UrstaBaseVersion'],'458.0.0')
                for key in ['CFBundleIcons','CFBundleIcons~ipad']:
                    self.assertEqual(len(p[key]['CFBundleAlternateIcons']),9)
                    self.assertIn('UrstaCuneiform',p[key]['CFBundleAlternateIcons'])
            for missing in ['dylib','icon','extension']:
                result = package(missing)
                self.assertNotEqual(result.returncode,0)
                self.assertIn(missing,result.stderr.lower())
    def test_uploaded_file_is_verified(self):
        workflow = (ROOT/'.github/workflows/buildapp.yml').read_text()
        self.assertTrue('ursta_package.py verify' in workflow)
        self.assertLess(workflow.index('ursta_package.py verify'),workflow.index('uses: actions/upload-artifact'))
        self.assertIn('ursta_package.py" prepare', (ROOT/'build.sh').read_text())
        self.assertIn('UrstaBaseVersion',(ROOT/'src/Settings/Topics/SPKAboutSettingsProvider.m').read_text())
        self.assertIn('UrstaExpectedIcons',(ROOT/'src/Settings/SPKAppIconPickerViewController.m').read_text())
    def test_theme_search_uses_visible_rows(self):
        page = (ROOT/'src/Settings/Topics/SPKUrstaThemeSettingsProvider.m').read_text()
        self.assertTrue('root.searchSectionsProvider =' in page)
        for group in ('DayNight','PerScreen','TabBar','Keyboard','Wallpaper'):
            self.assertEqual(page.count('[self sectionsFor'+group+']'), 2, group)
        for surface in ('activity','comments'):
            key = 'ursta_theme_surface_'+surface
            self.assertTrue(key in page)
            self.assertTrue(key in (ROOT/'src/Features/Interface/UrstaTheme.m').read_text())
            for locale in ('ar','en'):
                catalog = ROOT/f'resources/Sparkle.bundle/{locale}.lproj/Localizable.strings'
                self.assertEqual(catalog.read_text().count(key.upper()+'"'),1)
    def test_rail_uses_bound_media(self):
        source = (ROOT/'src/Features/Reels/ReelsActionButton.xm').read_text()
        provider = source.split('static id SPKReelsMediaProvider(')[1].split('// MARK: - Current index')[0]
        self.assertFalse('sourceView.window' in provider, 'Do not pick another visible reel at tap time')
        self.assertFalse('SPKReelsMediaFromCell(' in provider)
        self.assertTrue('SPKReelsClearCapturedMedia(ufi);' in source)
        self.assertTrue('SPKReelsMediaProvider(sourceView)' in source.split('static NSInteger SPKReelsCurrentIndexForContext')[1].split('// MARK:')[0])
