#!/usr/bin/env python3
"""Regenerates OfflineMusic.xcodeproj/project.pbxproj from the files under OfflineMusic/.
Run from the project root:  python3 tools/gen_pbxproj.py
"""
import hashlib, os, re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = "OfflineMusic"
BUNDLE_ID = "com.example.OfflineMusic"   # change in Xcode > Signing & Capabilities
DEPLOY = "17.0"

def uid(name):
    return hashlib.md5(name.encode()).hexdigest()[:24].upper()

def q(s):
    return s if re.fullmatch(r"[A-Za-z0-9_./]+", s) else '"%s"' % s.replace('"', '\\"')

swift = sorted(
    os.path.relpath(os.path.join(d, f), os.path.join(ROOT, SRC))
    for d, _, fs in os.walk(os.path.join(ROOT, SRC)) for f in fs if f.endswith(".swift")
)
folders = ["App", "Models", "Services", "Views"]

objs = []
def add(id_, body): objs.append((id_, body))

# IDs
PROJECT, MAIN, SRC_G, PROD_G = uid("project"), uid("maingroup"), uid("srcgroup"), uid("prodgroup")
TARGET, APP_REF = uid("target"), uid("appref")
SRC_PH, FW_PH, RES_PH = uid("sources"), uid("frameworks"), uid("resources")
PCL, TCL = uid("projcfglist"), uid("targcfglist")
PDBG, PREL, TDBG, TREL = uid("pdbg"), uid("prel"), uid("tdbg"), uid("trel")
ASSETS_REF, ASSETS_BF = uid("assets-ref"), uid("assets-bf")
PLIST_REF, ENT_REF = uid("plist-ref"), uid("ent-ref")

file_ref = {f: uid("ref:" + f) for f in swift}
build_file = {f: uid("bf:" + f) for f in swift}
group_id = {g: uid("grp:" + g) for g in folders + ["Resources"]}

# Build files & file refs
for f in swift:
    add(build_file[f], '{isa = PBXBuildFile; fileRef = %s; }' % file_ref[f])
add(ASSETS_BF, '{isa = PBXBuildFile; fileRef = %s; }' % ASSETS_REF)
for f in swift:
    add(file_ref[f], '{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = %s; sourceTree = "<group>"; }' % q(os.path.basename(f)))
add(ASSETS_REF, '{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = "<group>"; }')
add(PLIST_REF, '{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; }')
add(ENT_REF, '{isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = OfflineMusic.entitlements; sourceTree = "<group>"; }')
add(APP_REF, '{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = OfflineMusic.app; sourceTree = BUILT_PRODUCTS_DIR; }')

# Groups
def group(id_, children, path=None, name=None):
    kids = ",\n".join("\t\t\t\t%s," % c for c in children)
    body = "{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n%s\n\t\t\t);\n" % kids
    if path: body += "\t\t\tpath = %s;\n" % q(path)
    if name: body += "\t\t\tname = %s;\n" % q(name)
    body += '\t\t\tsourceTree = "<group>";\n\t\t}'
    return body

for g in folders:
    kids = [file_ref[f] for f in swift if f.startswith(g + "/")]
    # file paths inside group are basenames
    add(group_id[g], group(group_id[g], kids, path=g))
add(group_id["Resources"], group(group_id["Resources"], [ASSETS_REF], path="Resources"))
add(SRC_G, group(SRC_G, [group_id[g] for g in folders] + [group_id["Resources"], PLIST_REF, ENT_REF], path=SRC))
add(PROD_G, group(PROD_G, [APP_REF], name="Products"))
add(MAIN, group(MAIN, [SRC_G, PROD_G]))

# Phases
def phase(id_, isa, files):
    kids = ",\n".join("\t\t\t\t%s," % f for f in files)
    return "{\n\t\t\tisa = %s;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n%s\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}" % (isa, kids)
add(SRC_PH, phase(SRC_PH, "PBXSourcesBuildPhase", [build_file[f] for f in swift]))
add(FW_PH, phase(FW_PH, "PBXFrameworksBuildPhase", []))
add(RES_PH, phase(RES_PH, "PBXResourcesBuildPhase", [ASSETS_BF]))

# Target
add(TARGET, """{
			isa = PBXNativeTarget;
			buildConfigurationList = %s;
			buildPhases = (
				%s,
				%s,
				%s,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = OfflineMusic;
			productName = OfflineMusic;
			productReference = %s;
			productType = "com.apple.product-type.application";
		}""" % (TCL, SRC_PH, FW_PH, RES_PH, APP_REF))

# Project
add(PROJECT, """{
			isa = PBXProject;
			attributes = {
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1600;
				LastUpgradeCheck = 1600;
				TargetAttributes = {
					%s = {
						CreatedOnToolsVersion = 16.0;
					};
				};
			};
			buildConfigurationList = %s;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = en;
			hasScannedForEncodings = 0;
			knownRegions = (
				en,
				Base,
			);
			mainGroup = %s;
			productRefGroup = %s;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				%s,
			);
		}""" % (TARGET, PCL, MAIN, PROD_G, TARGET))

def settings(d):
    return "{\n" + "".join("\t\t\t\t%s = %s;\n" % (k, q(v)) for k, v in sorted(d.items())) + "\t\t\t}"

common = {
    "ALWAYS_SEARCH_USER_PATHS": "NO", "CLANG_ENABLE_MODULES": "YES", "CLANG_ENABLE_OBJC_ARC": "YES",
    "ENABLE_STRICT_OBJC_MSGSEND": "YES", "GCC_C_LANGUAGE_STANDARD": "gnu17",
    "IPHONEOS_DEPLOYMENT_TARGET": DEPLOY, "SDKROOT": "iphoneos", "SWIFT_VERSION": "5.0",
}
dbg = dict(common, **{"DEBUG_INFORMATION_FORMAT": "dwarf", "ENABLE_TESTABILITY": "YES", "GCC_OPTIMIZATION_LEVEL": "0",
    "MTL_ENABLE_DEBUG_INFO": "INCLUDE_SOURCE", "ONLY_ACTIVE_ARCH": "YES",
    "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG $(inherited)", "SWIFT_OPTIMIZATION_LEVEL": "-Onone"})
rel = dict(common, **{"DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym", "ENABLE_NS_ASSERTIONS": "NO",
    "MTL_ENABLE_DEBUG_INFO": "NO", "SWIFT_COMPILATION_MODE": "wholemodule", "VALIDATE_PRODUCT": "YES"})
target = {
    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon", "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
    "CODE_SIGN_ENTITLEMENTS": "OfflineMusic/OfflineMusic.entitlements", "CODE_SIGN_STYLE": "Automatic",
    "CURRENT_PROJECT_VERSION": "1", "GENERATE_INFOPLIST_FILE": "NO", "INFOPLIST_FILE": "OfflineMusic/Info.plist",
    "LD_RUNPATH_SEARCH_PATHS": "$(inherited) @executable_path/Frameworks", "MARKETING_VERSION": "1.0",
    "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID, "PRODUCT_NAME": "$(TARGET_NAME)", "SWIFT_EMIT_LOC_STRINGS": "YES",
    "TARGETED_DEVICE_FAMILY": "1,2",
}
for id_, name, s in [(PDBG, "Debug", dbg), (PREL, "Release", rel), (TDBG, "Debug", target), (TREL, "Release", target)]:
    add(id_, "{\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = %s;\n\t\t\tname = %s;\n\t\t}" % (settings(s), name))
add(PCL, "{\n\t\t\tisa = XCConfigurationList;\n\t\t\tbuildConfigurations = (\n\t\t\t\t%s,\n\t\t\t\t%s,\n\t\t\t);\n\t\t\tdefaultConfigurationIsVisible = 0;\n\t\t\tdefaultConfigurationName = Release;\n\t\t}" % (PDBG, PREL))
add(TCL, "{\n\t\t\tisa = XCConfigurationList;\n\t\t\tbuildConfigurations = (\n\t\t\t\t%s,\n\t\t\t\t%s,\n\t\t\t);\n\t\t\tdefaultConfigurationIsVisible = 0;\n\t\t\tdefaultConfigurationName = Release;\n\t\t}" % (TDBG, TREL))

# Emit grouped by isa
order = ["PBXBuildFile", "PBXFileReference", "PBXFrameworksBuildPhase", "PBXGroup", "PBXNativeTarget",
         "PBXProject", "PBXResourcesBuildPhase", "PBXSourcesBuildPhase", "XCBuildConfiguration", "XCConfigurationList"]
def isa_of(body):
    return re.search(r"isa = (\w+);", body).group(1)

out = ["// !$*UTF8*$!", "{", "\tarchiveVersion = 1;", "\tclasses = {", "\t};", "\tobjectVersion = 56;", "\tobjects = {", ""]
for isa in order:
    items = [(i, b) for i, b in objs if isa_of(b) == isa]
    if not items: continue
    out.append("/* Begin %s section */" % isa)
    for i, b in items:
        out.append("\t\t%s = %s;" % (i, b))
    out.append("/* End %s section */\n" % isa)
out += ["\t};", "\trootObject = %s;" % PROJECT, "}", ""]

os.makedirs(os.path.join(ROOT, "OfflineMusic.xcodeproj"), exist_ok=True)
with open(os.path.join(ROOT, "OfflineMusic.xcodeproj", "project.pbxproj"), "w") as fh:
    fh.write("\n".join(out))
print("wrote project.pbxproj with %d swift files" % len(swift))
