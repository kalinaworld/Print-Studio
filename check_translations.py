#!/usr/bin/env python3
"""Lists text in the app that a translation is missing.

Run it after adding or changing text in the app:  python3 check_translations.py
It compiles the app once with the Swift compiler's own list of translatable text switched on,
adds the texts named in Localization/extra-keys.txt (formats, ink names and other text only known
when the app runs), and compares that with every Localization/<language>.lproj/Localizable.strings.
"""
import glob, json, os, re, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.abspath(__file__))
LOC = os.path.join(ROOT, "Localization")
# Text that reads the same in every language (numbers, symbols, product names).
SAME = {"cm", "%@, %@, %@", "0", "100", "%", "W", "H", "·", "+%lld", "%lld", "%lld%%", "LED", "Videodrome", "Print Studio Kalina (v.RG)"}


def app_keys():
    out = tempfile.mkdtemp(prefix="p900-strings-")
    build = os.path.expanduser("~/Library/Caches/PrintStudioKalinaRG-strings-build")
    cmd = ["swift", "build", "-c", "release", "--build-system", "native", "--scratch-path", build,
           "-Xswiftc", "-emit-localized-strings", "-Xswiftc", "-emit-localized-strings-path", "-Xswiftc", out]
    res = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
    if res.returncode != 0:
        sys.exit("Build failed:\n" + res.stdout[-2000:] + res.stderr[-2000:])
    keys = []
    for path in sorted(glob.glob(os.path.join(out, "*.stringsdata"))):
        with open(path) as fh:
            for items in json.load(fh)["tables"].values():
                keys += [i["key"] for i in items if i["key"]]
    with open(os.path.join(LOC, "extra-keys.txt"), encoding="utf-8") as fh:
        keys += [line.rstrip("\n") for line in fh if line.strip()]
    return list(dict.fromkeys(keys))


def translated(path):
    text = open(path, encoding="utf-8").read()
    pairs = re.findall(r'^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)";', text, re.M)
    unescape = lambda s: s.replace('\\n', '\n').replace('\\"', '"').replace('\\\\', '\\')
    return {unescape(k): unescape(v) for k, v in pairs}


def placeholders(s):
    found = [m for m in re.findall(r'%(?:\d+\$)?[-+ 0#]*\d*(?:\.\d+)?(?:lld|lf|ld|[@dfs%])', s) if m != "%%"]
    if any("$" in m for m in found):
        order = {int(re.match(r"%(\d+)\$", m).group(1)): re.sub(r"\d+\$", "", m) for m in found}
        return [order[i] for i in sorted(order)]
    return found


def main():
    keys = app_keys()
    problems = 0
    for folder in sorted(glob.glob(os.path.join(LOC, "*.lproj"))):
        lang = os.path.basename(folder)[:-6]
        if lang == "en":
            continue
        have = translated(os.path.join(folder, "Localizable.strings"))
        missing = [k for k in keys if k not in have and k not in SAME]
        stale = [k for k in have if k not in keys]
        wrong = [k for k in have if k in keys and placeholders(k) != placeholders(have[k])]
        print(f"{lang}: {len(have)} translated, {len(missing)} missing, {len(stale)} no longer used, "
              f"{len(wrong)} with different placeholders")
        for title, items in (("missing", missing), ("no longer used", stale), ("placeholders differ", wrong)):
            for k in items:
                print(f"  {title}: {k!r}")
        problems += len(missing) + len(wrong)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
