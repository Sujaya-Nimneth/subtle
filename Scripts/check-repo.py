#!/usr/bin/env python3
"""Check the Swift package, Xcode project, runner parity and signed bundle."""
import json
import os
import plistlib
import re
import subprocess
import sys
from collections import Counter
from pathlib import Path

os.chdir(Path(__file__).resolve().parents[1])


def require(ok, message):
    if not ok:
        sys.exit("error: " + message)


def run(*args):
    return subprocess.check_output(args)


def entitlements(values):
    for key in ("app-sandbox", "device.audio-input", "files.user-selected.read-only"):
        require(values.get("com.apple.security." + key) is True, "missing " + key)
    require(values.get("com.apple.security.network.client") is False, "network client must be false")
    require(not values.get("com.apple.security.network.server"), "network server enabled")


info = plistlib.loads(Path("Resources/Info.plist").read_bytes())
if len(sys.argv) == 2:
    app = Path(sys.argv[1])
    run("codesign", "--verify", "--deep", "--strict", app)
    entitlements(plistlib.loads(run("codesign", "-d", "--entitlements", "-", "--xml", app)))
    require(info == plistlib.loads((app / "Contents/Info.plist").read_bytes()), "unexpected bundle metadata")
    require((app / "Contents/Resources/AppIcon.icns").is_file(), "missing icon")
    archs = run("lipo", "-archs", app / "Contents/MacOS/Subtle").decode().split()
    require(set(archs) == {"arm64", "x86_64"}, "incomplete universal binary")
    print("PASS signed universal bundle")
    sys.exit(0)

for name in run("git", "ls-files", "-z").decode().split("\0"):
    require(not re.search(r"(^|/)(\.DS_Store|\.build|\.swiftpm|build|DerivedData|xcuserdata|"
                          r".*\.xcuserstate|.*\.xcodeproj/project\.xcworkspace)(/|$)", name),
            "tracked generated file: " + name)

package = json.loads(run("swift", "package", "dump-package"))
require(not package["dependencies"], "review new package dependencies for offline use")
require(package["swiftLanguageVersions"] == ["5"], "Swift language mode drift")
require(any(p["platformName"] == "macos" and p["version"] == "14.0"
            for p in package["platforms"]), "macOS deployment target drift")
require(info["LSMinimumSystemVersion"] == "14.0" and info["LSUIElement"] is True, "invalid app configuration")
for key in ("NSMicrophoneUsageDescription", "NSSpeechRecognitionUsageDescription"):
    require(info.get(key, "").strip(), "missing " + key)
entitlements(plistlib.loads(Path("Resources/Subtle.entitlements").read_bytes()))
metadata = Path("Sources/SubtleCore/SubtleCore.swift").read_text()
for name, key in (("version", "CFBundleShortVersionString"), ("bundleIdentifier", "CFBundleIdentifier"),
                  ("displayName", "CFBundleDisplayName")):
    require(re.search(rf'\blet\s+{name}\s*=\s*"{re.escape(info[key])}"', metadata), "metadata drift: " + key)

project = plistlib.loads(run("plutil", "-convert", "xml1", "-o", "-", "Subtle.xcodeproj/project.pbxproj"))
objects = project["objects"]
paths = {}


def visit(ref, base):
    entry = objects[ref]
    path = base / entry.get("path", "")
    paths[ref] = path
    for child in entry.get("children", []):
        visit(child, path)


visit(objects[project["rootObject"]]["mainGroup"], Path("."))
for target, folder in (("Subtle", "Sources/Subtle"), ("SubtleCoreTests", "Tests/SubtleCoreTests")):
    obj = next(o for o in objects.values() if o["isa"] == "PBXNativeTarget" and o["name"] == target)
    actual = Counter(paths[objects[f]["fileRef"]] for phase in obj["buildPhases"]
                     if objects[phase]["isa"] == "PBXSourcesBuildPhase" for f in objects[phase]["files"])
    expected = Counter(Path(folder).rglob("*.swift"))
    require(expected and actual == expected,
            f"{target}: run xcodegen generate. Missing {expected - actual}, extra {actual - expected}")
    for config in objects[obj["buildConfigurationList"]]["buildConfigurations"]:
        settings = objects[config]["buildSettings"]
        if target == "Subtle":
            require(settings["PRODUCT_BUNDLE_IDENTIFIER"] == info["CFBundleIdentifier"]
                    and settings["CODE_SIGN_ENTITLEMENTS"] == "Resources/Subtle.entitlements"
                    and settings["INFOPLIST_FILE"] == "Resources/Info.plist", "Xcode signing or bundle drift")
for obj in objects.values():
    settings = obj.get("buildSettings", {})
    require(settings.get("SWIFT_VERSION", "5.0") == "5.0"
            and settings.get("MACOSX_DEPLOYMENT_TARGET", "14.0") == "14.0", "Xcode target drift")

for path in Path("Sources").rglob("*.swift"):
    source = path.read_text()
    code = re.sub(r"//[^\n]*|/\*.*?\*/", "", source, flags=re.S)
    modules = set(re.findall(r"(?m)^\s*(?:@\w+\s+)*import\s+(?:(?:class|struct|func|enum|var|let|protocol|typealias)\s+)?(\w+)", code))
    target = path.parts[1]
    if target == "SubtleCore":
        require(modules <= {"Foundation", "Combine", "CoreGraphics"}, f"{path}: core import {modules}")
    if target == "SubtleCoreTestSupport":
        require(not modules & {"Subtle", "XCTest", "Testing"}, f"{path}: test runner dependency")
    require(not modules & {"Network", "FoundationNetworking", "WebKit", "CFNetwork"}
            and not re.search(r"\b(URLSession|NSURLConnection|NWConnection|NWListener|URLRequest|socket)\b", code),
            f"{path}: network API")
    require(not re.search(r"\b(TODO|FIXME)\b", source)
            and not re.search(r"\b(fatalError|preconditionFailure)\s*\(", code), f"{path}: incomplete implementation")

library = Path("Sources/SubtleCore/Models/ScriptLibrary.swift").read_text()
require(re.search(r"data\.write\(to:\s*url,\s*options:\s*\.atomic\)", library), "script writes must be atomic")

support = Path("Sources/SubtleCoreTestSupport")
registry = (support / "ScenarioRegistry.swift").read_text()
bridges = "\n".join(p.read_text() for p in Path("Tests/SubtleCoreTests").glob("*.swift"))
names = re.findall(r'VerificationScenario\(\s*name:\s*"([^"]+)"', registry)
runs = re.findall(r"run:\s*(\w+Scenarios\.\w+)", registry)
tests = re.findall(r"try\s+(\w+Scenarios\.\w+)\(\)", bridges)
declared = [p.stem + "." + name for p in support.glob("*Scenarios.swift")
            for name in re.findall(r"public static func (\w+)\(\) throws", p.read_text())]
require(names and len(names) == len(set(names)) == len(runs) == len(set(runs))
        and Counter(runs) == Counter(tests) == Counter(declared)
        and len(re.findall(r"\bfunc test\w+\(", bridges)) == len(runs), "scenario or XCTest bridge drift")
print(f"PASS repository checks and {len(runs)} unique shared scenarios")
