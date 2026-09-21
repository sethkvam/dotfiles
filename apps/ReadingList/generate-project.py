#!/usr/bin/env python3
"""Deterministic native project generation; prototype is never a build input."""
import hashlib
import json
from pathlib import Path
import plistlib

ROOT = Path(__file__).resolve().parent
objects = {}
def ident(key): return hashlib.sha256(key.encode()).hexdigest()[:24].upper()
def add(key, isa, **values):
    result = ident(key); objects[result] = dict(isa=isa, **values); return result
def quote(value):
    if isinstance(value, dict): return '{ ' + ' '.join(quote(str(k))+' = '+quote(v)+';' for k,v in value.items())+' }'
    if isinstance(value, list): return '( '+', '.join(quote(v) for v in value)+' )'
    return json.dumps(str(value))
refs = {}
for directory in ['Core','Content','Ingestion','Sync','Runtime','UI','Mac','Phone','Collector','UITests']:
    for file in sorted((ROOT/directory).rglob('*')):
        if file.suffix not in ['.swift','.m']: continue
        relative=file.relative_to(ROOT).as_posix()
        refs[relative]=add('file:'+relative,'PBXFileReference',lastKnownFileType='sourcecode.c.objc' if file.suffix=='.m' else 'sourcecode.swift',path=relative,sourceTree='<group>')
products=[]
def configs(name, settings):
    values=[]
    for config in ['Debug','Release','Cloud']:
        cloud=config=='Cloud'
        merged=dict(SWIFT_VERSION='5.0',CLANG_ENABLE_MODULES='YES',SWIFT_OPTIMIZATION_LEVEL='-Onone' if config=='Debug' else '-O',
            DEBUG_INFORMATION_FORMAT='dwarf',ENABLE_TESTABILITY='YES',SWIFT_ACTIVE_COMPILATION_CONDITIONS='DEBUG' if config=='Debug' else '',
            SWIFT_INCLUDE_PATHS=['$(SRCROOT)/CSQLite','$(SRCROOT)/Ingestion/ArchiveDecoder/include'],
            HEADER_SEARCH_PATHS='$(SRCROOT)/Ingestion/ArchiveDecoder/include',CLANG_ENABLE_OBJC_ARC='YES',
            OTHER_LDFLAGS=['-lsqlite3','-framework','LinkPresentation'],READING_CLOUD_CONTAINER='',**settings)
        if cloud:
            merged['READING_CLOUD_CONTAINER']='iCloud.com.sethkvam.Later'
            if name not in ['project','LaterPhoneUITests','LaterMacUITests']:
                merged['CODE_SIGN_ENTITLEMENTS']='Config/Cloud.entitlements'
        values.append(add(name+config,'XCBuildConfiguration',buildSettings=merged,name=config))
    return add(name+'configs','XCConfigurationList',buildConfigurations=values,defaultConfigurationIsVisible=0,defaultConfigurationName='Debug')
def target(name, folders, settings, kind='app', dependencies=None, extra=None):
    suffix={'app':'.app','tool':'','test':'.xctest'}[kind]
    product=add(name+'product','PBXFileReference',explicitFileType={'app':'wrapper.application','tool':'compiled.mach-o.executable','test':'wrapper.cfbundle'}[kind],path=name+suffix,sourceTree='BUILT_PRODUCTS_DIR')
    products.append(product)
    files=[add(name+':'+path,'PBXBuildFile',fileRef=ref) for path,ref in refs.items() if path.split('/')[0] in folders]
    phases=[add(name+'sources','PBXSourcesBuildPhase',buildActionMask=2147483647,files=files,runOnlyForDeploymentPostprocessing=0),
        add(name+'frameworks','PBXFrameworksBuildPhase',buildActionMask=2147483647,files=[],runOnlyForDeploymentPostprocessing=0),
        add(name+'resources','PBXResourcesBuildPhase',buildActionMask=2147483647,files=[],runOnlyForDeploymentPostprocessing=0)]
    return add(name,'PBXNativeTarget',buildConfigurationList=configs(name,settings),buildPhases=phases+(extra or []),buildRules=[],dependencies=dependencies or [],name=name,productName=name,productReference=product,productType={'app':'com.apple.product-type.application','tool':'com.apple.product-type.tool','test':'com.apple.product-type.bundle.ui-testing'}[kind])
base=dict(CODE_SIGN_STYLE='Automatic',CURRENT_PROJECT_VERSION='1',MARKETING_VERSION='0.1.0',GENERATE_INFOPLIST_FILE='YES',INFOPLIST_KEY_CFBundleDisplayName='Later',PRODUCT_NAME='$(TARGET_NAME)',INFOPLIST_KEY_ReadingCloudContainer='$(READING_CLOUD_CONTAINER)')
macsettings=dict(SDKROOT='macosx',MACOSX_DEPLOYMENT_TARGET='14.0',ENABLE_HARDENED_RUNTIME='YES',ENABLE_APP_SANDBOX='NO')
collector=target('ReadingCollector',['Core','Content','Ingestion','Sync','Collector'],base|macsettings|dict(PRODUCT_BUNDLE_IDENTIFIER='com.sethkvam.Later.collector',CREATE_INFOPLIST_SECTION_IN_BINARY='YES',INFOPLIST_FILE='Config/Collector-Info.plist'),kind='tool')
# Runtime shared files except the UI model belong to collector.
collectorphase=objects[ident('ReadingCollectorsources')]
for path in ['Runtime/ServiceProtocol.swift','Runtime/ReadingService.swift','Runtime/LocalSocket.swift']:
    collectorphase['files'].append(add('ReadingCollector:'+path,'PBXBuildFile',fileRef=refs[path]))
proxy=add('collectorproxy','PBXContainerItemProxy',containerPortal=ident('project'),proxyType=1,remoteGlobalIDString=collector,remoteInfo='ReadingCollector')
dep=add('collectordep','PBXTargetDependency',target=collector,targetProxy=proxy)
embedfile=add('collectorembedfile','PBXBuildFile',fileRef=ident('ReadingCollectorproduct'),settings=dict(ATTRIBUTES=['CodeSignOnCopy']))
embed=add('collectorembed','PBXCopyFilesBuildPhase',buildActionMask=2147483647,dstPath='$(CONTENTS_FOLDER_PATH)/MacOS',dstSubfolderSpec=16,files=[embedfile],name='Embed collector',runOnlyForDeploymentPostprocessing=0)
agentref=add('agentplist','PBXFileReference',lastKnownFileType='text.plist.xml',path='Config/com.sethkvam.Later.collector.plist',sourceTree='<group>')
agentfile=add('agentembedfile','PBXBuildFile',fileRef=agentref)
agentembed=add('agentembed','PBXCopyFilesBuildPhase',buildActionMask=2147483647,dstPath='$(CONTENTS_FOLDER_PATH)/Library/LaunchAgents',dstSubfolderSpec=16,files=[agentfile],name='Embed launch agent',runOnlyForDeploymentPostprocessing=0)
mac=target('LaterMac',['Core','UI','Mac'],base|macsettings|dict(PRODUCT_BUNDLE_IDENTIFIER='com.sethkvam.Later',INFOPLIST_FILE='Config/Mac-Info.plist'),dependencies=[dep],extra=[embed,agentembed])
for path in ['Runtime/ServiceProtocol.swift','Runtime/LibraryModel.swift','Runtime/LocalSocket.swift']:
    objects[ident('LaterMacsources')]['files'].append(add('LaterMac:'+path,'PBXBuildFile',fileRef=refs[path]))
# LocalSocket server needs the service only in collector. App compiles a conditional client.
objects[ident('LaterMacDebug')]['buildSettings']['SWIFT_ACTIVE_COMPILATION_CONDITIONS']='DEBUG MAC_CLIENT'
for cfg in ['Release','Cloud']: objects[ident('LaterMac'+cfg)]['buildSettings']['SWIFT_ACTIVE_COMPILATION_CONDITIONS']='MAC_CLIENT'
phonebase=dict(SDKROOT='iphoneos',IPHONEOS_DEPLOYMENT_TARGET='17.0',TARGETED_DEVICE_FAMILY='1',INFOPLIST_KEY_UILaunchScreen_Generation='YES',INFOPLIST_KEY_UISupportedInterfaceOrientations='UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight')
phone=target('LaterPhone',['Core','Content','Sync','Runtime','UI','Phone'],base|phonebase|dict(PRODUCT_BUNDLE_IDENTIFIER='com.sethkvam.Later.phone'))
phoneTest=target('LaterPhoneUITests',['UITests'],base|phonebase|dict(PRODUCT_BUNDLE_IDENTIFIER='com.sethkvam.Later.phone.tests',TEST_TARGET_NAME='LaterPhone'),kind='test')
macTest=target('LaterMacUITests',['UITests'],base|macsettings|dict(PRODUCT_BUNDLE_IDENTIFIER='com.sethkvam.Later.tests',TEST_TARGET_NAME='LaterMac',ENABLE_HARDENED_RUNTIME='NO'),kind='test')
assetref=add('assets','PBXFileReference',lastKnownFileType='folder.assetcatalog',path='Assets.xcassets',sourceTree='<group>')
for name in ['LaterMac','LaterPhone']:
    objects[ident(name+'resources')]['files'].append(add(name+'assets','PBXBuildFile',fileRef=assetref))
    for cfg in ['Debug','Release','Cloud']:
        objects[ident(name+cfg)]['buildSettings']['ASSETCATALOG_COMPILER_APPICON_NAME']='AppIcon'
# Ship notices with each installed app alongside compiled reader libraries.
notices = add('reader-notices','PBXFileReference',lastKnownFileType='text',path='Content/LICENSES.md',sourceTree='<group>')
for name in ['LaterMac','LaterPhone']:
    objects[ident(name+'resources')]['files'].append(add(name+'reader-notices','PBXBuildFile',fileRef=notices))
productgroup=add('products','PBXGroup',children=products,name='Products',sourceTree='<group>')
main=add('main','PBXGroup',children=list(refs.values())+[agentref,assetref,notices,productgroup],sourceTree='<group>')
project=add('project','PBXProject',attributes=dict(BuildIndependentTargetsInParallel='YES',LastUpgradeCheck='2700'),buildConfigurationList=configs('project',{}),compatibilityVersion='Xcode 14.0',developmentRegion='en',hasScannedForEncodings=0,knownRegions=['en','Base'],mainGroup=main,productRefGroup=productgroup,projectDirPath='',projectRoot='',targets=[phone,mac,collector,phoneTest,macTest])
projectdir=ROOT/'ReadingList.xcodeproj'; projectdir.mkdir(exist_ok=True)
(projectdir/'project.pbxproj').write_text('// !$*UTF8*$!\n'+quote(dict(archiveVersion=1,classes={},objectVersion=56,objects=objects,rootObject=project))+'\n')
for name,targetid,testname,testid in [('LaterMac',mac,'LaterMacUITests',macTest),('LaterPhone',phone,'LaterPhoneUITests',phoneTest)]:
    def ref(t,n,suffix): return f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{t}" BuildableName="{n}{suffix}" BlueprintName="{n}" ReferencedContainer="container:ReadingList.xcodeproj"/>'
    xml=f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2700" version="1.7"><BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{ref(targetid,name,'.app')}</BuildActionEntry></BuildActionEntries></BuildAction>
<TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables><TestableReference skipped="NO">{ref(testid,testname,'.xctest')}</TestableReference></Testables></TestAction>
<LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref(targetid,name,'.app')}</BuildableProductRunnable></LaunchAction><ProfileAction buildConfiguration="Release"/><AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/></Scheme>'''
    schemes=projectdir/'xcshareddata/xcschemes'; schemes.mkdir(parents=True,exist_ok=True)
    scheme = schemes/(name+'.xcscheme')
    if not scheme.exists(): scheme.write_text(xml)  # Preserve owner Run arguments and signing configuration.
print('Generated LaterMac, LaterPhone, embedded collector, and native UI test targets')
