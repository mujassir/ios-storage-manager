#!/usr/bin/env python3
"""Rewrite the String Catalogs from the keys a build extracted.

Usage:
    xcodebuild build -scheme StorageManager -destination 'generic/platform=iOS Simulator' \
        -derivedDataPath /tmp/offload-dd
    python3 scripts/localization/build_catalogs.py /tmp/offload-dd

The build writes one .stringsdata file per Swift file (SWIFT_EMIT_LOC_STRINGS).
This script collects the keys for the app and each extension, adds the
translations from the language modules here (ar.py, …) and writes each
target's Localizable.xcstrings. It exits non-zero and lists any key a language
has no translation for.

Plurals: a key in a module's PLURALS gets plural variants in English and in
that language. Each side is (format, {name: (argument number, forms)}): the
format holds "%#@name@" where the counted phrase goes and positional
specifiers ("%2$@") for the other arguments; each form uses "%arg" for the
count. Arabic needs zero, one, two, few, many and other.

iPad: text that names the iPhone gets a device variation that says "iPad" on
iPad (plurals too: see device_plural). Wording that doesn't follow that rule
goes in IPAD (English, below) or the language module's IPAD; text that should
say "iPhone" on iPad as well goes in SAME_ON_IPAD.

Check after running: `git diff --stat` should only show the keys you added or
changed. Entries made by hand in Xcode are rewritten from these files.
"""

import glob
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)

import ar  # noqa: E402

LANGUAGES = {"ar": ar}
CATALOGS = {
    "StorageManager.build": os.path.join(ROOT, "StorageManager/Resources/Localizable.xcstrings"),
    "StorageManagerWidgets.build": os.path.join(ROOT, "Widgets/Localizable.xcstrings"),
    "StorageManagerFiles.build": os.path.join(ROOT, "FileProvider/Localizable.xcstrings"),
}
# Keys that are the same in every language and need no translation.
SKIP = {"", "%lld", "%@ · %@", "%lld · %@", "%@ (%lld)", "·", "Offload", "Google Drive", "OneDrive",
        "Dropbox", "pCloud", "iCloud", "Apple Intelligence", "Face ID", "Touch ID", "Optic ID"}


def extracted_keys(derived_data):
    keys = {target: {} for target in CATALOGS}
    pattern = os.path.join(derived_data, "Build/Intermediates.noindex/**/*.stringsdata")
    for path in glob.glob(pattern, recursive=True):
        # The innermost "<Target>.build" folder names the target.
        builds = [part for part in path.split(os.sep) if part.endswith(".build")]
        target = builds[-1] if builds else None
        if target not in CATALOGS:
            continue
        with open(path) as handle:
            data = json.load(handle)
        for entries in data.get("tables", {}).values():
            for entry in entries:
                keys[target].setdefault(entry["key"], entry.get("comment"))
    return keys


def unit(value):
    return {"stringUnit": {"state": "translated", "value": value}}


def substitution(arg, forms):
    return {
        "argNum": arg,
        "formatSpecifier": "lld",
        "variations": {"plural": {form: unit(value) for form, value in forms.items()}},
    }


def plural(side):
    text, subs = side
    return {
        "stringUnit": {"state": "translated", "value": text},
        "substitutions": {name: substitution(arg, forms) for name, (arg, forms) in subs.items()},
    }


# Device variations: text that names the iPhone reads "iPad" on iPad.
PHONE, PAD = "iPhone", "iPad"
# Text that names the iPhone on purpose and reads the same on iPad (it's only shown there).
SAME_ON_IPAD = {
    "Lists and cards now sit at a comfortable width on iPad instead of stretching edge to edge, and Offload talks about your iPad, not an iPhone.",
}
# English iPad wording that isn't the key with "iPad" swapped in. Other languages keep theirs in their module's IPAD.
IPAD = {"Phone Videos": "iPad Videos"}


def on_ipad(text):
    return text.replace(PHONE, PAD)


def device_unit(value, ipad=None):
    """A plain string that names the iPhone (or has `ipad` wording), with its iPad variation.
    "other" (Mac, Vision Pro) keeps the iPhone wording."""
    if ipad is None:
        if PHONE not in value:
            return unit(value)
        ipad = on_ipad(value)
    return {"variations": {"device": {"ipad": unit(ipad), "iphone": unit(value), "other": unit(value)}}}


def device_plural(side):
    """A plural that names the iPhone, with its iPad wording.

    When only the sentence names it, the counted phrase is shared and the device variation picks the sentence.
    When a counted phrase names it, that phrase gets an iPad copy ("n_ipad") that the iPad sentence uses.
    Varied plurals can't have a generic "other" device, so there is none.
    """
    text, subs = side
    item = plural(side)
    varied = [name for name, (_, forms) in subs.items() if any(PHONE in value for value in forms.values())]
    if PHONE not in text and not varied:
        return item
    del item["stringUnit"]
    ipad_text = on_ipad(text)
    for name in varied:
        arg, forms = subs[name]
        item["substitutions"][f"{name}_ipad"] = substitution(arg, {form: on_ipad(value) for form, value in forms.items()})
        ipad_text = ipad_text.replace(f"%#@{name}@", f"%#@{name}_ipad@")
    item["variations"] = {"device": {"ipad": unit(ipad_text), "iphone": unit(text)}}
    return item


def entry(key, comment):
    item = {}
    if comment:
        item["comment"] = comment
    localizations = {}
    for code, module in LANGUAGES.items():
        same = key in SAME_ON_IPAD
        if key in module.PLURALS:
            sides = module.PLURALS[key]
            localizations["en"] = plural(sides["en"]) if same else device_plural(sides["en"])
            localizations[code] = plural(sides[code]) if same else device_plural(sides[code])
        else:
            if not same and (PHONE in key or key in IPAD):
                localizations["en"] = device_unit(key, IPAD.get(key))
            if key in module.STRINGS:
                value = module.STRINGS[key]
                localizations[code] = unit(value) if same else device_unit(value, getattr(module, "IPAD", {}).get(key))
    if localizations:
        item["localizations"] = localizations
    return item


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    keys = extracted_keys(sys.argv[1])
    missing = set()
    for target, path in CATALOGS.items():
        strings = {}
        for key in sorted(keys[target]):
            if key in SKIP:
                strings[key] = {"shouldTranslate": False}
                continue
            for code, module in LANGUAGES.items():
                if key not in module.STRINGS and key not in module.PLURALS:
                    missing.add(f"{code}: {key!r}")
            strings[key] = entry(key, keys[target][key])
        catalog = {"sourceLanguage": "en", "strings": strings, "version": "1.0"}
        with open(path, "w") as handle:
            json.dump(catalog, handle, ensure_ascii=False, indent=2, sort_keys=True)
            handle.write("\n")
        print(f"{os.path.relpath(path, ROOT)}: {len(strings)} strings")
    unused = [f"{code}: {key!r}" for code, module in LANGUAGES.items()
              for key in list(module.STRINGS) + list(module.PLURALS)
              if not any(key in target_keys for target_keys in keys.values())]
    if unused:
        print("Translations no longer used (remove them):\n  " + "\n  ".join(sorted(unused)))
    if missing:
        print("Missing translations:\n  " + "\n  ".join(sorted(missing)))
        sys.exit(1)


if __name__ == "__main__":
    main()
