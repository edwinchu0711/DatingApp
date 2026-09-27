"""Exercise the real Gradle guard in isolated synthetic projects, offline.

No Android plugin, APK, keystore generation, actual key/password, production
config or dependency download. The placeholder file is NOT a signing key.
"""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
GUARD = ROOT / 'android/release-signing.gradle'
FIELDS = ('storeFile', 'storePassword', 'keyAlias', 'keyPassword')
VALUES = {'storeFile': 'placeholder.bin', 'storePassword': 'synthetic-store-only',
          'keyAlias': 'synthetic-alias-only', 'keyPassword': 'synthetic-key-only'}


def fixture():
    # Executes the SAME guard used by app/build.gradle.kts. Minimal stand-ins
    # expose the Android DSL properties; no Android artifacts can be built.
    path = str(GUARD).replace('\\', '\\\\').replace("'", "\\'")
    return '''
class NamedSet {
    Map entries
    def findByName(String name) { entries[name] }
}
apply from: '__GUARD__'
def values = project.ext.releaseSigningProperties.call()
def releaseConfig = new Expando(
    storeFile: values.getProperty('storeFile')?.trim() ? file(values.getProperty('storeFile')) : null,
    storePassword: values.getProperty('storePassword'),
    keyAlias: values.getProperty('keyAlias'),
    keyPassword: values.getProperty('keyPassword'))
def debugConfig = new Expando()
if (providers.gradleProperty('badFieldBinding').isPresent()) releaseConfig.keyPassword = null
def binding = providers.gradleProperty('debugFallback').isPresent() ? debugConfig : releaseConfig
extensions.add('android', new Expando(
    signingConfigs: new NamedSet(entries: [release: releaseConfig, debug: debugConfig]),
    buildTypes: new NamedSet(entries: [release: new Expando(signingConfig: binding)])))
tasks.register('assembleDebug') { doLast { println('SYNTHETIC_DEBUG_OK') } }
tasks.register('compileFlutterBuildRelease') { doLast { println('SYNTHETIC_RELEASE_COMPILE') } }
tasks.register('assembleRelease') {
    dependsOn('compileFlutterBuildRelease')
    doLast { println('SYNTHETIC_RELEASE_OK') }
}
tasks.register('bundleRelease') { dependsOn('assembleRelease') }
tasks.register('assemble') { dependsOn('assembleDebug', 'assembleRelease') }
tasks.register('packageMobile') { dependsOn('assembleRelease') }
'''.replace('__GUARD__', path)


def kotlin_fixture():
    path = str(GUARD).replace('\\', '\\\\').replace('"', '\\"')
    return '''
import groovy.lang.Closure
import java.util.Properties
import java.io.File
class Signing(val storeFile: File?, val storePassword: String?, val keyAlias: String?, val keyPassword: String?)
class BuildType(val signingConfig: Signing)
class NamedSet(val entries: Map<String, Any>) { fun findByName(name: String): Any? = entries[name] }
class AndroidModel(val signingConfigs: NamedSet, val buildTypes: NamedSet)
apply(from = "__GUARD__")
val keystoreProperties = (extra["releaseSigningProperties"] as Closure<*>).call() as Properties
val signing = Signing(
    keystoreProperties.getProperty("storeFile")?.takeIf { it.isNotBlank() }?.let { file(it) },
    keystoreProperties.getProperty("storePassword"), keystoreProperties.getProperty("keyAlias"),
    keystoreProperties.getProperty("keyPassword"))
extensions.add("android", AndroidModel(NamedSet(mapOf("release" to signing)),
    NamedSet(mapOf("release" to BuildType(signing)))))
tasks.register("assembleDebug") { doLast { println("SYNTHETIC_DEBUG_OK") } }
tasks.register("assembleRelease") { doLast { println("SYNTHETIC_RELEASE_OK") } }
'''.replace('__GUARD__', path)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--gradle', required=True, help='Existing Gradle 8.14 executable (not a wrapper download)')
    args = parser.parse_args()
    cases = [
        ('debug_without_release_config', None, 'assembleDebug', True, '', []),
        ('release_missing_config', None, 'assembleRelease', False, 'readable key.properties', []),
        ('bundle_missing_config', None, 'bundleRelease', False, 'readable key.properties', []),
        ('aggregate_missing_config', None, 'assemble', False, 'readable key.properties', []),
        ('transitive_alias_missing_config', None, 'packageMobile', False, 'readable key.properties', []),
        ('excluding_guard_cannot_bypass', None, 'assembleRelease', False, 'readable key.properties', ['-x','validateReleaseSigningContract']),
    ]
    for key in FIELDS:
        cases.append(('missing_' + key, {k:v for k,v in VALUES.items() if k != key}, 'assembleRelease', False, key, []))
        cases.append(('blank_' + key, {**VALUES, key:'   '}, 'assembleRelease', False, key, []))
    cases += [
        ('unreadable_config_debug_ok', 'storePassword=\\uXXXX', 'assembleDebug', True, '', []),
        ('unreadable_config_release_fails', 'storePassword=\\uXXXX', 'assembleRelease', False, 'readable key.properties', []),
        ('missing_store_file', {**VALUES,'storeFile':'absent.bin'}, 'assembleRelease', False, 'existing readable file', []),
        ('store_file_is_directory', {**VALUES,'storeFile':'folder'}, 'assembleRelease', False, 'existing readable file', []),
        ('debug_signing_binding_rejected', VALUES, 'assembleRelease', False, 'dedicated release', ['-PdebugFallback=1']),
        ('incomplete_dsl_binding_rejected', VALUES, 'assembleRelease', False, 'incomplete or inconsistent', ['-PbadFieldBinding=1']),
        ('complete_config_contract_only', VALUES, 'assembleRelease', True, '', []),
        ('properties_diagnostic_redacted', VALUES, 'properties', True, '', []),
        ('kotlin_debug_without_config', None, 'assembleDebug', True, '', []),
        ('kotlin_release_missing_config', None, 'assembleRelease', False, 'readable key.properties', []),
        ('kotlin_complete_config_contract_only', VALUES, 'assembleRelease', True, '', []),
    ]
    with tempfile.TemporaryDirectory(prefix='release-signing-contract-') as parent:
        for name, values, task, success, message, extra in cases:
            root = Path(parent) / name; root.mkdir()
            (root / 'settings.gradle').write_text("rootProject.name='synthetic-signing-contract'\n")
            use_kotlin = name.startswith('kotlin_')
            (root / ('build.gradle.kts' if use_kotlin else 'build.gradle')).write_text(kotlin_fixture() if use_kotlin else fixture())
            (root / 'placeholder.bin').write_text('Not a keystore. Synthetic metadata-only contract fixture.\n')
            (root / 'folder').mkdir()
            if values is not None:
                (root / 'key.properties').write_text(values if isinstance(values,str) else
                    '\n'.join(k+'='+v for k,v in values.items())+'\n')
            result = subprocess.run([args.gradle, '--offline', '--no-daemon', '--console=plain',
                '--gradle-user-home', str(Path(parent) / 'isolated-gradle-home'),
                '-p', str(root), task, *extra], capture_output=True, text=True, timeout=90)
            output = result.stdout + result.stderr
            assert (result.returncode == 0) == success, (name, 'unexpected_gradle_result')
            assert all(value not in output for key,value in VALUES.items() if key!='storeFile'), (name,'fixture_value_leaked')
            if message: assert message in output, (name,'missing_safe_error_code')
            if not success: assert 'SYNTHETIC_RELEASE_COMPILE' not in output, (name,'release_task_ran_before_guard')
            if task == 'assembleDebug': assert 'SYNTHETIC_DEBUG_OK' in output
            if success and task == 'assembleRelease': assert 'SYNTHETIC_RELEASE_OK' in output
            print(json.dumps({'case':name,'gate':'PASS','actual_signing':False}),flush=True)
    print(json.dumps({'result':'PASS','cases':len(cases),'real_keys_read':False,'apk_built':False}))


if __name__ == '__main__':main()
