#!/usr/bin/env bash
# يضبط هوية النسخة المبنية: customer (عالم الشماغ) أو admin (إدارة عالم الشماغ)
# الاسم ومعرّف الحزمة والأيقونة، حتى يثبّت التطبيقان معاً على نفس الجوال.
set -euo pipefail
VARIANT="${1:?usage: set_variant.sh customer|admin}"
cd "$(dirname "$0")/.."   # app/

case "$VARIANT" in
  customer) NAME="عالم الشماغ";        ID="com.alamalshmagh.customer" ;;
  admin)    NAME="إدارة عالم الشماغ";  ID="com.alamalshmagh.admin" ;;
  *) echo "unknown variant: $VARIANT" >&2; exit 1 ;;
esac

python3 - "$NAME" "$ID" <<'PY'
import pathlib, plistlib, re, sys
name, bundle_id = sys.argv[1], sys.argv[2]

plist_path = pathlib.Path("ios/Runner/Info.plist")
if plist_path.exists():
    with plist_path.open("rb") as f:
        plist = plistlib.load(f)
    plist["CFBundleDisplayName"] = name
    plist["CFBundleName"] = name
    plist["NSPhotoLibraryUsageDescription"] = (
        "لاختيار صورة منتج من صورك وإضافتها إلى متجر عالم الشماغ.")
    with plist_path.open("wb") as f:
        plistlib.dump(plist, f)

pbx = pathlib.Path("ios/Runner.xcodeproj/project.pbxproj")
if pbx.exists():
    text = pbx.read_text(encoding="utf-8")
    text = re.sub(r"PRODUCT_BUNDLE_IDENTIFIER = ([^;]+);",
                  lambda m: "PRODUCT_BUNDLE_IDENTIFIER = " + bundle_id
                  + (".RunnerTests;" if "RunnerTests" in m.group(1) else ";"),
                  text)
    pbx.write_text(text, encoding="utf-8")

manifest = pathlib.Path("android/app/src/main/AndroidManifest.xml")
if manifest.exists():
    text = manifest.read_text(encoding="utf-8")
    text = re.sub(r'android:label="[^"]*"', f'android:label="{name}"', text, count=1)
    manifest.write_text(text, encoding="utf-8")

for gradle in ("android/app/build.gradle.kts", "android/app/build.gradle"):
    g = pathlib.Path(gradle)
    if g.exists():
        text = g.read_text(encoding="utf-8")
        text = re.sub(r'applicationId\s*=?\s*"[^"]*"',
                      f'applicationId = "{bundle_id}"' if gradle.endswith(".kts")
                      else f'applicationId "{bundle_id}"', text, count=1)
        g.write_text(text, encoding="utf-8")
        break
print(f"Variant set: {name} ({bundle_id})")
PY

python3 scripts/generate_icon.py . "$VARIANT"
