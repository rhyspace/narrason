import assert from 'node:assert/strict';
import { readFileSync, existsSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { join } from 'node:path';
import test from 'node:test';

// Run against the actual distributable, not just the Swift source. A host-only
// SwiftPM binary used to pass compile checks while shipping no Mac control.
for (const [platform, variable, actions] of [
  ['macOS', 'NARRASON_MAC_CONTROLS_APP', { SaveClipboardForLaterControlIntent: true, NarrateClipboardControlIntent: false }],
  ['iOS', 'NARRASON_IOS_CONTROLS_APP', { SaveClipboardForLaterIntent: false, NarrateClipboardIntent: false }],
]) {
  const app = process.env[variable];
  test(`${platform} embeds both controls, matching host actions and brand symbols`, { skip: !app }, () => {
    const host = platform === 'macOS' ? join(app, 'Contents') : app;
    const extension = join(host, 'PlugIns', 'NarrasonLocalControls.appex');
    const content = platform === 'macOS' ? join(extension, 'Contents') : extension;
    const plist = path => JSON.parse(execFileSync('plutil', ['-convert', 'json', '-o', '-', join(path, 'Info.plist')], { encoding: 'utf8' }));
    const hostInfo = plist(host), extensionInfo = plist(content);
    assert.equal(extensionInfo.NSExtension.NSExtensionPointIdentifier, 'com.apple.widgetkit-extension');
    assert.equal(extensionInfo.CFBundleVersion, hostInfo.CFBundleVersion);
    assert.ok(extensionInfo.CFBundleIdentifier.startsWith(hostInfo.CFBundleIdentifier + '.'));
    for (const path of [host, content]) {
      const resources = platform === 'macOS' ? join(path, 'Resources') : path;
      const metadata = JSON.parse(readFileSync(join(resources, 'Metadata.appintents', 'extract.actionsdata'), 'utf8'));
      for (const [name, opensApp] of Object.entries(actions)) {
        assert.ok(metadata.actions[name], `${path} must declare ${name}`);
        assert.equal(metadata.actions[name].openAppWhenRun, opensApp, `${name} foreground setting`);
        if (platform === 'iOS') {
          assert.equal(metadata.actions[name].supportedModes, 1, `${name} must support background execution only`);
          assert.equal(metadata.actions[name].outputFlags & 6, 6, `${name} must declare a dialog and snippet result`);
        }
      }
    }
    const resources = platform === 'macOS' ? join(content, 'Resources') : content;
    const assets = JSON.parse(execFileSync('xcrun', ['assetutil', '--info', join(resources, 'Assets.car')], { encoding: 'utf8' }));
    for (const name of ['NarrasonNarrate', 'NarrasonListenLater']) {
      assert.ok(assets.some(asset => asset.Name === name && asset.AssetType === 'Vector Glyph'), `${name} must be a bundled vector symbol`);
    }
    const executable = join(content, platform === 'macOS' ? 'MacOS' : '', extensionInfo.CFBundleExecutable);
    assert.ok(existsSync(executable));
    // Debug iOS builds put compiled Swift definitions in a companion dylib.
    const binary = existsSync(executable + '.debug.dylib') ? executable + '.debug.dylib' : executable;
    const strings = execFileSync('strings', [binary], { encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 });
    assert.ok(strings.includes('saveClipboardForLater'), 'the extension must actually include the new control kind');
    assert.ok(strings.includes('narrateClipboard'), 'the extension must include the immediate narration control');
    execFileSync('codesign', ['--verify', '--deep', '--strict', app]);
  });
}
