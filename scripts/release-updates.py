#!/usr/bin/env python3
"""Build, stage, and publish a signed Sparkle update for Menu Bar Tidy."""

import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile
import time
from urllib.parse import quote
import xml.etree.ElementTree as ET
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
BUNDLE_ID = "com.stone.menubartidy"
SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", SPARKLE)


def run(*args, **kwargs):
    return subprocess.run([str(arg) for arg in args], check=True, **kwargs)


def output(*args, **kwargs):
    return run(*args, stdout=subprocess.PIPE, **kwargs).stdout


def digest(path):
    sha = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            sha.update(chunk)
    return sha.digest()


def dmg_name(version):
    return f"menubar-tidy-{version}-universal.dmg"


def archive_info(archive):
    if archive.suffix == ".dmg":
        with tempfile.TemporaryDirectory() as mount:
            run("hdiutil", "attach", "-readonly", "-nobrowse", "-mountpoint", mount,
                archive, stdout=subprocess.DEVNULL)
            try:
                apps = list(Path(mount).glob("*.app"))
                if len(apps) != 1:
                    raise ValueError("Expected one top-level application in the DMG.")
                return plistlib.loads((apps[0] / "Contents/Info.plist").read_bytes())
            finally:
                run("hdiutil", "detach", mount, stdout=subprocess.DEVNULL)
    with ZipFile(archive) as zipped:
        plists = [name for name in zipped.namelist() if name.count("/") == 2
                  and name.endswith(".app/Contents/Info.plist")]
        if len(plists) != 1:
            raise ValueError("Expected one top-level application in the ZIP.")
        return plistlib.loads(zipped.read(plists[0]))


def sign(tools, account, *arguments, capture=False):
    secret = os.environ.get("SPARKLE_ED_PRIVATE_KEY")
    command = [tools / "sign_update", "--account", account]
    options = {}
    if secret:
        command.extend(("--ed-key-file", "-"))
        options["input"] = (secret + "\n").encode()
    return (output if capture else run)(*command, *arguments, **options)


def make_appcast(archive, notes, download_url, target, tools, account, fallback=None):
    info = archive_info(archive)
    signature = sign(tools, account, "-p", archive, capture=True).decode().strip()
    if len(base64.b64decode(signature, validate=True)) != 64:
        raise ValueError("Sparkle did not return an Ed25519 signature.")
    rss = ET.Element("rss", version="2.0")
    channel = ET.SubElement(rss, "channel")
    ET.SubElement(channel, "title").text = "Menu Bar Tidy"
    item = ET.SubElement(channel, "item")
    ET.SubElement(item, "title").text = info["CFBundleShortVersionString"]
    for name, key in (("version", "CFBundleVersion"),
                      ("shortVersionString", "CFBundleShortVersionString"),
                      ("minimumSystemVersion", "LSMinimumSystemVersion")):
        ET.SubElement(item, f"{{{SPARKLE}}}{name}").text = info[key]
    description = ET.SubElement(item, "description", {f"{{{SPARKLE}}}descriptionFormat": "plain-text"})
    description.text = notes
    if fallback:
        ET.SubElement(item, "link").text = fallback
    ET.SubElement(item, "enclosure", {
        "url": download_url, "length": str(archive.stat().st_size),
        "type": "application/octet-stream", f"{{{SPARKLE}}}edSignature": signature,
    })
    ET.indent(rss)
    ET.ElementTree(rss).write(target, encoding="utf-8", xml_declaration=True)
    sign(tools, account, "--disable-signing-warning", target)
    sign(tools, account, "--verify", target)


def gh_json(*args):
    return json.loads(output("gh", *args))


def repo_settings(args):
    if not re.fullmatch(r"[\w.-]+/[\w.-]+", args.repo):
        raise ValueError("Provide an owner/repository name.")
    repo = gh_json("api", f"repos/{args.repo}")
    if repo["private"] or repo["visibility"] != "public":
        raise ValueError("The GitHub release repository must be public.")
    branch = repo["default_branch"]
    feed = f"https://raw.githubusercontent.com/{repo['full_name']}/{quote(branch, safe='')}/appcast.xml"
    return branch, feed


def package(args, feed):
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", args.version):
        raise ValueError("Use a three-part version such as 0.2.1.")
    if not re.fullmatch(r"[1-9][0-9]*", args.build):
        raise ValueError("The build number must be a positive integer.")
    if args.archive.name != dmg_name(args.version):
        raise ValueError(f"Name the output DMG {dmg_name(args.version)}.")
    if args.archive.exists():
        raise ValueError("The output DMG already exists. Use a new path.")
    key = output(args.tools / "generate_keys", "--account", args.account, "-p").decode().strip()
    with tempfile.TemporaryDirectory() as temporary:
        build = Path(temporary)
        run("xcodebuild", "-project", ROOT / "MenuBarTidy.xcodeproj", "-scheme", "MenuBarTidy",
            "-configuration", "Release", "-destination", "generic/platform=macOS",
            "-derivedDataPath", build, "ARCHS=arm64 x86_64", "ONLY_ACTIVE_ARCH=NO",
            f"MARKETING_VERSION={args.version}", f"CURRENT_PROJECT_VERSION={args.build}",
            f"TIDY_UPDATE_FEED_URL={feed}", f"TIDY_UPDATE_PUBLIC_KEY={key}", "build")
        app = build / "Build/Products/Release/Menu Bar Tidy.app"
        run("codesign", "--verify", "--deep", "--strict", app)
        args.archive.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=args.archive.parent) as staging:
            staging = Path(staging)
            contents = staging / "contents"
            contents.mkdir()
            run("ditto", app, contents / app.name)
            (contents / "Applications").symlink_to("/Applications")
            image = staging / args.archive.name
            run("hdiutil", "create", "-quiet", "-format", "UDZO", "-fs", "HFS+",
                "-volname", "Menu Bar Tidy", "-srcfolder", contents, image)
            run("hdiutil", "verify", image)
            validate_release_archive(image, args, feed)
            os.link(image, args.archive)
    print(f"Packaged {args.archive}")


def validate_release_archive(archive, args, feed):
    expected_key = output(args.tools / "generate_keys", "--account", args.account, "-p").decode().strip()
    info = archive_info(archive)
    if (info["CFBundleIdentifier"] != BUNDLE_ID or info["SUFeedURL"] != feed
            or info["SUPublicEDKey"] != expected_key or not info.get("SURequireSignedFeed")
            or not info.get("SUVerifyUpdateBeforeExtraction")):
        raise ValueError("Archive identity, feed, or signing configuration does not match this release.")
    if not re.fullmatch(r"[1-9][0-9]*", info["CFBundleVersion"]):
        raise ValueError("Release build number must be a positive integer.")
    return info


def get_release(args):
    response = subprocess.run(
        ["gh", "api", "--include", f"repos/{args.repo}/releases/tags/{args.tag}"],
        capture_output=True,
    )
    status, body = split_response(response.stdout)
    if status == 404:
        return None
    response.check_returncode()
    return json.loads(body)


def split_response(response):
    headers, _, body = response.replace(b"\r\n", b"\n").partition(b"\n\n")
    return int(headers.split()[1]), body


def download(url, target):
    run("curl", "--fail", "--silent", "--show-error", "--location",
        "--proto", "=https", "--proto-redir", "=https", "--max-time", "90",
        "--output", target, url)


def verify_asset(args, temporary):
    release = get_release(args)
    if not release or release["draft"] or release["prerelease"]:
        raise ValueError("Expected a public, stable release for this tag.")
    asset = next((asset for asset in release["assets"] if asset["name"] == args.archive.name), None)
    if asset is None:
        raise ValueError("Upload the DMG before publishing the appcast.")
    url = asset["browser_download_url"]
    downloaded = temporary / "download.dmg"
    download(url, downloaded)
    if digest(downloaded) != digest(args.archive):
        raise ValueError("The public GitHub DMG has a different SHA-256.")
    print(f"Verified GitHub DMG SHA-256 {digest(downloaded).hex()}", flush=True)
    return url, release["html_url"]


def current_feed(args, branch):
    endpoint = f"repos/{args.repo}/contents/appcast.xml"
    response = subprocess.run(
        ["gh", "api", "--include", "--method", "GET", endpoint, "-f", f"ref={branch}"],
        capture_output=True,
    )
    status, body = split_response(response.stdout)
    if status == 404:
        return endpoint, None, None
    response.check_returncode()
    entry = json.loads(body)
    return endpoint, entry["sha"], base64.b64decode(entry["content"])


def publish_feed(args, info, branch, feed):
    notes = args.notes.read_text().strip()
    if not notes:
        raise ValueError("Provide release notes before publishing the appcast.")
    with tempfile.TemporaryDirectory() as temporary:
        temporary = Path(temporary)
        url, fallback = verify_asset(args, temporary)
        candidate = temporary / "appcast.xml"
        make_appcast(args.archive, notes, url, candidate, args.tools, args.account, fallback)
        expected = candidate.read_bytes()
        endpoint, sha, previous = current_feed(args, branch)
        if previous != expected:
            if previous:
                versions = ET.fromstring(previous).findall(f"./channel/item/{{{SPARKLE}}}version")
                if not versions or max(int(version.text) for version in versions) >= int(info["CFBundleVersion"]):
                    raise ValueError("Refusing to overwrite an appcast with the same or newer build.")
            payload = {"message": f"Publish appcast for {args.tag}", "branch": branch,
                       "content": base64.b64encode(expected).decode()}
            if sha:
                payload["sha"] = sha
            run("gh", "api", "--method", "PUT", endpoint, "--input", "-",
                input=json.dumps(payload).encode(), stdout=subprocess.DEVNULL)
        public = temporary / "public-appcast.xml"
        for attempt in range(36):
            try:
                download(feed, public)
                if public.read_bytes() == expected:
                    print(f"Verified public appcast SHA-256 {digest(public).hex()}")
                    return
            except subprocess.CalledProcessError:
                pass
            if attempt < 35:
                time.sleep(10)
        raise ValueError("The public URL has not caught up. Retry the feed command to verify it again.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tools", type=Path, required=True, help="Sparkle 2.10.1 bin directory")
    parser.add_argument("--account", required=True, help="Sparkle keychain account")
    commands = parser.add_subparsers(dest="command", required=True)
    for command in ("package", "upload", "feed", "appcast"):
        sub = commands.add_parser(command)
        sub.add_argument("--archive", type=Path, required=True)
        if command != "appcast":
            sub.add_argument("--repo", required=True)
        if command == "package":
            sub.add_argument("--version", required=True)
            sub.add_argument("--build", required=True)
        if command in ("upload", "feed"):
            sub.add_argument("--tag", required=True)
        if command in ("feed", "appcast"):
            sub.add_argument("--notes", type=Path, required=True)
        if command == "appcast":
            sub.add_argument("--download-url", required=True)
            sub.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    args.archive = args.archive.resolve()
    if args.command == "appcast":
        make_appcast(args.archive, args.notes.read_text().strip(), args.download_url,
                     args.output, args.tools, args.account)
        return
    if os.environ.get("SPARKLE_ED_PRIVATE_KEY"):
        raise ValueError("Use the named Keychain account for production release commands.")
    branch, feed = repo_settings(args)
    if args.command == "package":
        package(args, feed)
        return
    info = validate_release_archive(args.archive, args, feed)
    if args.tag != "v" + info["CFBundleShortVersionString"]:
        raise ValueError("The release tag must match the archive version, prefixed with v.")
    if args.archive.name != dmg_name(info["CFBundleShortVersionString"]):
        raise ValueError("Use the versioned universal DMG filename for a release.")
    if args.command == "upload":
        release = get_release(args)
        if not release:
            run("gh", "release", "create", args.tag, args.archive, "--repo", args.repo,
                "--title", f"Menu Bar Tidy {info['CFBundleShortVersionString']}",
                "--notes", "This build is ad hoc signed and is not notarized by Apple.")
        elif release["draft"] or release["prerelease"]:
            raise ValueError("Expected a public, stable release for this tag.")
        elif not any(asset["name"] == args.archive.name for asset in release["assets"]):
            run("gh", "release", "upload", args.tag, args.archive, "--repo", args.repo)
        with tempfile.TemporaryDirectory() as temporary:
            verify_asset(args, Path(temporary))
    else:
        publish_feed(args, info, branch, feed)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
