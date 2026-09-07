#!/usr/bin/env python3
"""Generate the checked-in project without third-party tools. Run after adding Swift files."""
import hashlib
import json
from pathlib import Path
import plistlib

ROOT = Path(__file__).resolve().parent
objects = {}
def ident(key):
    return hashlib.sha256(key.encode()).hexdigest()[:24].upper()
def add(key, isa, **values):
    result = ident(key)
    objects[result] = dict(isa=isa, **values)
    return result
def quote(value):
    if isinstance(value, dict):
        return '{ ' + ' '.join(quote(str(k)) + ' = ' + quote(v) + ';' for k, v in value.items()) + ' }'
    if isinstance(value, list):
        return '( ' + ', '.join(quote(v) for v in value) + ' )'
    return json.dumps(str(value))

products = []
refs = {}
for file in sorted(ROOT.glob('**/*.swift')):
    relative = file.relative_to(ROOT).as_posix()
    if relative.startswith(('.build/', 'DerivedData/')) or relative == 'Package.swift':
        continue
    refs[relative] = add('file:' + relative, 'PBXFileReference', lastKnownFileType='sourcecode.swift', path=relative, sourceTree='<group>')

def configs(name, settings):
    values = []
    for config in ['Debug', 'Release']:
        merged = dict(SWIFT_VERSION='6.0', SWIFT_STRICT_CONCURRENCY='complete',
                      SWIFT_EMIT_LOC_STRINGS='YES', CLANG_ENABLE_MODULES='YES',
                      SWIFT_OPTIMIZATION_LEVEL='-Onone' if config == 'Debug' else '-O',
                      DEBUG_INFORMATION_FORMAT='dwarf' if config == 'Debug' else 'dwarf-with-dsym',
                      ENABLE_TESTABILITY='YES' if config == 'Debug' else 'NO',
                      SWIFT_ACTIVE_COMPILATION_CONDITIONS='DEBUG' if config == 'Debug' else '',
                      **settings)
        values.append(add(name + config, 'XCBuildConfiguration', buildSettings=merged, name=config))
    return add(name + 'configs', 'XCConfigurationList', buildConfigurations=values,
               defaultConfigurationIsVisible=0, defaultConfigurationName='Release')

def target(name, folders, settings, product_type='com.apple.product-type.application', dependencies=None, extra_phases=None):
    suffix = '.xctest' if 'testing' in product_type else '.app'
    product = add(name + 'product', 'PBXFileReference', explicitFileType='wrapper.cfbundle' if suffix == '.xctest' else 'wrapper.application',
                  path=name + suffix, sourceTree='BUILT_PRODUCTS_DIR')
    products.append(product)
    files = [add(name + ':' + path, 'PBXBuildFile', fileRef=ref) for path, ref in refs.items() if path.split('/')[0] in folders]
    phases = [add(name + 'sources', 'PBXSourcesBuildPhase', buildActionMask=2147483647, files=files, runOnlyForDeploymentPostprocessing=0),
              add(name + 'frameworks', 'PBXFrameworksBuildPhase', buildActionMask=2147483647, files=[], runOnlyForDeploymentPostprocessing=0),
              add(name + 'resources', 'PBXResourcesBuildPhase', buildActionMask=2147483647, files=[], runOnlyForDeploymentPostprocessing=0)]
    return add(name, 'PBXNativeTarget', buildConfigurationList=configs(name, settings), buildPhases=phases + (extra_phases or []),
               buildRules=[], dependencies=dependencies or [], name=name, productName=name, productReference=product, productType=product_type)

base = dict(CODE_SIGN_STYLE='Automatic', CURRENT_PROJECT_VERSION='1', MARKETING_VERSION='0.1.0', GENERATE_INFOPLIST_FILE='YES',
            INFOPLIST_KEY_CFBundleDisplayName='Inbox', PRODUCT_NAME='$(TARGET_NAME)')
watch = target('InboxWatch', ['Core','Shared','Watch'], base | dict(SDKROOT='watchos', WATCHOS_DEPLOYMENT_TARGET='10.0',
    TARGETED_DEVICE_FAMILY='4', PRODUCT_BUNDLE_IDENTIFIER='com.sethkvam.inbox.watchkitapp',
    INFOPLIST_KEY_WKApplication='YES', INFOPLIST_KEY_WKCompanionAppBundleIdentifier='com.sethkvam.inbox',
    INFOPLIST_KEY_WKRunsIndependentlyOfCompanionApp='NO', SKIP_INSTALL='YES'))
proxy = add('watchproxy', 'PBXContainerItemProxy', containerPortal=ident('project'), proxyType=1, remoteGlobalIDString=watch, remoteInfo='InboxWatch')
dep = add('watchdep', 'PBXTargetDependency', target=watch, targetProxy=proxy)
embedfile = add('watchembedfile', 'PBXBuildFile', fileRef=ident('InboxWatchproduct'), settings=dict(ATTRIBUTES=['RemoveHeadersOnCopy']))
embed = add('watchembed', 'PBXCopyFilesBuildPhase', buildActionMask=2147483647, dstPath='$(CONTENTS_FOLDER_PATH)/Watch', dstSubfolderSpec=16,
            files=[embedfile], name='Embed Watch Content', runOnlyForDeploymentPostprocessing=0)
phone = target('Inbox', ['Core','Shared','UI','iPhone'], base | dict(SDKROOT='iphoneos', IPHONEOS_DEPLOYMENT_TARGET='17.0',
    TARGETED_DEVICE_FAMILY='1', PRODUCT_BUNDLE_IDENTIFIER='com.sethkvam.inbox', INFOPLIST_KEY_UILaunchScreen_Generation='YES',
    INFOPLIST_KEY_UISupportedInterfaceOrientations='UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight'),
    dependencies=[dep], extra_phases=[embed])
mac = target('InboxMac', ['Core','Shared','UI','macOS'], base | dict(SDKROOT='macosx', MACOSX_DEPLOYMENT_TARGET='14.0',
    PRODUCT_BUNDLE_IDENTIFIER='com.sethkvam.inbox.mac', ENABLE_HARDENED_RUNTIME='YES',
    CODE_SIGN_ENTITLEMENTS='macOS/InboxMac.entitlements', ENABLE_APP_SANDBOX='YES'))
uitests = target('InboxUITests', ['UITests'], base | dict(SDKROOT='iphoneos', IPHONEOS_DEPLOYMENT_TARGET='17.0', TARGETED_DEVICE_FAMILY='1',
    PRODUCT_BUNDLE_IDENTIFIER='com.sethkvam.inbox.uitests', TEST_TARGET_NAME='Inbox'), product_type='com.apple.product-type.bundle.ui-testing')
watchtests = target('InboxWatchUITests', ['WatchUITests'], base | dict(SDKROOT='watchos', WATCHOS_DEPLOYMENT_TARGET='10.0', TARGETED_DEVICE_FAMILY='4',
    PRODUCT_BUNDLE_IDENTIFIER='com.sethkvam.inbox.watchuitests', TEST_TARGET_NAME='InboxWatch'), product_type='com.apple.product-type.bundle.ui-testing')
productgroup = add('products', 'PBXGroup', children=products, name='Products', sourceTree='<group>')
main = add('main', 'PBXGroup', children=list(refs.values()) + [productgroup], sourceTree='<group>')
project = add('project','PBXProject', attributes=dict(BuildIndependentTargetsInParallel='YES', LastUpgradeCheck='2660'),
    buildConfigurationList=configs('project', {}), compatibilityVersion='Xcode 14.0', developmentRegion='en', hasScannedForEncodings=0,
    knownRegions=['en','Base'], mainGroup=main, productRefGroup=productgroup, projectDirPath='', projectRoot='', targets=[phone,watch,mac,uitests,watchtests])
output = '// !$*UTF8*$!\n' + quote(dict(archiveVersion=1, classes={}, objectVersion=56, objects=objects, rootObject=project)) + '\n'
(ROOT/'Inbox.xcodeproj/project.pbxproj').write_text(output)
for name, target_id in [('Inbox',phone),('InboxWatch',watch),('InboxMac',mac)]:
    testname, testid = ('InboxUITests', uitests) if name == 'Inbox' else ('InboxWatchUITests', watchtests)
    test = f'<TestableReference skipped="NO"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{testid}" BuildableName="{testname}.xctest" BlueprintName="{testname}" ReferencedContainer="container:Inbox.xcodeproj"/></TestableReference>'
    if name == 'InboxMac':
        test = ''
    ref = f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{target_id}" BuildableName="{name}.app" BlueprintName="{name}" ReferencedContainer="container:Inbox.xcodeproj"/>'
    xml = f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2660" version="1.3">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{ref}</BuildActionEntry></BuildActionEntries></BuildAction>
<TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB"><Testables>{test}</Testables></TestAction>
<LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref}</BuildableProductRunnable></LaunchAction>
<ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref}</BuildableProductRunnable></ProfileAction>
<AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>'''
    (ROOT/f'Inbox.xcodeproj/xcshareddata/xcschemes/{name}.xcscheme').write_text(xml)
print('Generated Inbox.xcodeproj')
