"""Check the device bundle and executable directly, including ARM64 simulator builds."""
import plistlib
import hashlib
import stat
import struct
import sys
import zipfile
from pathlib import Path, PurePosixPath

APP = "KinahLiveTranslate"
ROOT = f"Payload/{APP}.app/"


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def verify_macho(binary):
    require(len(binary) >= 32, "Missing Mach-O header")
    magic, cpu, _, kind, count, size, _, _ = struct.unpack_from("<8I", binary)
    require((magic, cpu, kind) == (0xFEEDFACF, 0x0100000C, 2), "Expected thin arm64 MH_EXECUTE")
    require(32 + size <= len(binary), "Truncated load commands")
    cursor = 32
    platforms = []
    for _ in range(count):
        require(cursor + 8 <= 32 + size, "Load command out of bounds")
        cmd, length = struct.unpack_from("<II", binary, cursor)
        require(length >= 8 and cursor + length <= 32 + size, "Invalid load command")
        if cmd == 0x32:  # LC_BUILD_VERSION
            require(length >= 24, "Missing platform")
            platforms.append(struct.unpack_from("<I", binary, cursor + 8)[0])
        cursor += length
    require(cursor == 32 + size and platforms == [2], "Expected platform iOS device, not Simulator")


def verify(path):
    with zipfile.ZipFile(path) as ipa:
        names = ipa.namelist()
        require(len(names) == len(set(names)), "Duplicate ZIP entry")
        for item in ipa.infolist():
            filename = item.filename
            parts = PurePosixPath(filename).parts
            require(filename == "Payload/" or filename.startswith(ROOT), "Unexpected bundle path")
            # A top-level Resources directory switches CFBundle to a different
            # layout. Reading the root plist directly would miss this failure.
            if len(parts) > 2:
                require(parts[2].casefold() != "resources", "Reserved Resources directory at iOS app root")
            require(".." not in parts and not stat.S_ISLNK(item.external_attr >> 16), "Unsafe path")
            require("_CodeSignature" not in parts and not filename.endswith(".mobileprovision"), "Signed bundle")
            if filename == ROOT + "KinahData/silero.onnx":
                require(hashlib.sha256(ipa.read(filename)).hexdigest() ==
                        "2623a2953f6ff3d2c1e61740c6cdb7168133479b267dfef114a4a3cc5bdd788f", "VAD checksum")
            else:
                require(not filename.lower().endswith((".gguf", ".onnx", ".p12", ".key", ".pem")), "Unexpected resource")
        require(ipa.testzip() is None, "CRC failure")
        info = plistlib.loads(ipa.read(ROOT + "Info.plist"))
        expected = {
            "CFBundleIdentifier": "com.kinah.livetranslate",
            "CFBundleShortVersionString": "1.0.0",
            "CFBundlePackageType": "APPL",
            "CFBundleExecutable": APP,
            "CFBundleSupportedPlatforms": ["iPhoneOS"],
            "DTPlatformName": "iphoneos",
            "MinimumOSVersion": "18.0",
            "UIDeviceFamily": [1],
        }
        for key, value in expected.items():
            require(info.get(key) == value, f"Unexpected {key} = {info.get(key)}")
        require(ipa.getinfo(ROOT + APP).external_attr >> 16 & 0o111, "Missing execute permission")
        require(ROOT + "Assets.car" in names, "Missing asset catalog")
        require(info.get("UIBackgroundModes") == ["audio"] and info.get("NSMicrophoneUsageDescription"), "Missing audio configuration")
        require(info.get("UIFileSharingEnabled") and info.get("LSSupportsOpeningDocumentsInPlace"), "Missing Files support")
        for resource in ("silero.onnx", "marian.bin", "models.tsv", "zhong.tsv", "sense.tsv", "hy.tsv", "opencc/STCharacters.txt"):
            require(ROOT + "KinahData/" + resource in names, "Missing " + resource)
        verify_macho(ipa.read(ROOT + APP))
        print(f"{path.name} OK · arm64 iPhoneOS · {len(names)} entries · CRC OK")


if __name__ == "__main__":
    verify(Path(sys.argv[1]))
