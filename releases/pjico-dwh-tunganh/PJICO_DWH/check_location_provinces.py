
import json
import csv
import re
import unicodedata
from pathlib import Path
import os

PROJECT_ROOT = Path(__file__).resolve().parent.parent
BASE = Path(os.environ.get("STAGING_DIR", PROJECT_ROOT / "staging"))
FOLDER = BASE / "danhmuc/inbox"

V1_FILE = Path(os.environ.get("DM_V1_FILE", FOLDER / "dm_v1.json"))
V2_FILE = Path(os.environ.get("DM_V2_FILE", FOLDER / "dm_v2.json"))
LOCATION_FILE = BASE / "_config/locations.csv"
ALIAS_FILE = Path(__file__).parent / "province_aliases.json"


def normalize_name(value):
    """Chuẩn hóa tên tỉnh để so sánh với codename."""

    value = str(value).strip().lower()
    value = value.replace("đ", "d")

    value = unicodedata.normalize("NFD", value)
    value = "".join(
        c for c in value
        if unicodedata.category(c) != "Mn"
    )

    value = re.sub(
        r"^(?:(?:thanh pho|tinh|tp)(?:\.\s*|\s+)|t\.\s*)",
        "",
        value
    )

    value = re.sub(r"[^a-z0-9]+", "_", value)
    return value.strip("_")


def check_catalog(file_path, expected_count):
    with open(file_path, encoding="utf-8") as f:
        data = json.load(f)

    codes = [item["code"] for item in data]
    names = [item["name"] for item in data]

    passed = (
        len(data) == expected_count
        and len(codes) == len(set(codes))
        and all(str(name).strip() for name in names)
    )

    print(f"\n===== {file_path.name} =====")
    print("Total:", len(data))
    print("Expected:", expected_count)
    print("Unique codes:", len(codes) == len(set(codes)))
    print("Names available:", all(names))
    print("STATUS:", "PASS" if passed else "CHECK REQUIRED")

    return data, passed


# 1. Check V1 and V2

v1, pass_v1 = check_catalog(V1_FILE, 63)
v2, pass_v2 = check_catalog(V2_FILE, 34)
if not (pass_v1 and pass_v2):
    raise ValueError("Invalid province catalog")

# 2. Load abbreviation configuration

with open(ALIAS_FILE, encoding="utf-8") as f:
    aliases = json.load(f)

aliases = {
    key.upper(): value
    for key, value in aliases.items()
}


# 3. Build V1 lookup
# Remove administrative prefixes from API codename

v1_lookup = {}

for province in v1:

    codename = province["codename"].strip().lower()

    # Remove prefixes from API codename
    prefixes = [
        "thanh_pho_",
        "tinh_"
    ]

    for prefix in prefixes:
        if codename.startswith(prefix):
            codename = codename[len(prefix):]
            break

    v1_lookup[codename] = province

# 4. Read locations.csv

with open(LOCATION_FILE, encoding="utf-8-sig", newline="") as f:
    locations = list(csv.DictReader(f))

results = []

print("\n========== LEGACY PROVINCE MAPPING ==========")

for location in locations:

    raw_name = location["ProvinceNameRaw"].strip()

    # Check abbreviation first
    if raw_name.upper() in aliases:
        normalized = aliases[raw_name.upper()]
    else:
        normalized = normalize_name(raw_name)

    province = v1_lookup.get(normalized)

    if province is None:
        print(
            "NOT FOUND:",
            location["LocationCode"],
            raw_name,
            normalized
        )
        continue

    print(
        location["LocationCode"],
        "|",
        raw_name,
        "| LegacyCode:",
        province["code"],
        "| Province:",
        province["name"]
    )

    results.append({
        "LocationCode": location["LocationCode"],
        "LocationName": location["LocationName"],
        "ProvinceNameRaw": raw_name,
        "LegacyProvinceCode": province["code"],
        "LegacyProvinceName": province["name"],
        "LegacyCodename": province["codename"]
    })


# 5. Save mapping result

if len(results) == len(locations):
    output_file = Path(os.environ.get("DIMLOCATION_WORK", Path(__file__).parent)) / "legacy_province_mapping.csv"

    with open(
        output_file,
        "w",
        encoding="utf-8-sig",
        newline=""
    ) as f:
        writer = csv.DictWriter(
            f,
            fieldnames=results[0].keys()
        )

        writer.writeheader()
        writer.writerows(results)

    print("\nSaved:", output_file)
else:
    print("\nWARNING: Some locations were not matched.")

if not pass_v1 or not pass_v2:
    print("\nWARNING: Catalog validation is incomplete.")
