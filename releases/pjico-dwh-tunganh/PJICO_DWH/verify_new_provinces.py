
import csv
import json
import random
import time

from pathlib import Path
import os
from urllib.request import Request, urlopen
from urllib.parse import urlencode
from urllib.error import HTTPError, URLError


# =============================================
# 1. CONFIGURATION
# =============================================

ROOT = Path(__file__).resolve().parent

PROJECT_ROOT = Path(__file__).resolve().parent.parent
STAGING = Path(os.environ.get("STAGING_DIR", PROJECT_ROOT / "staging"))
DM_FOLDER = STAGING / "danhmuc/inbox"

MAPPING_FILE = Path(os.environ.get("DIMLOCATION_WORK", ROOT)) / "legacy_province_mapping.csv"
V2_FILE = Path(os.environ.get("DM_V2_FILE", DM_FOLDER / "dm_v2.json"))

AUDIT_FILE = Path(os.environ.get("DIMLOCATION_WORK", ROOT)) / "ward_mapping_audit.csv"
RESULT_FILE = Path(os.environ.get("DIMLOCATION_WORK", ROOT)) / "province_transition_mapping.csv"

BASE_URL = "https://provinces.open-api.vn"

RANDOM_SEED = 2026
SAMPLE_SIZE = 5


# =============================================
# 2. API REQUEST
# =============================================

def get_json(url):

    for attempt in range(3):

        try:
            request = Request(
                url,
                headers={
                    "User-Agent": "PJICO-DWH-Student-Project",
                    "Accept": "application/json"
                }
            )

            with urlopen(request, timeout=30) as response:
                return json.loads(response.read().decode("utf-8"))

        except (HTTPError, URLError, TimeoutError, ValueError) as error:

            print("API ERROR:", error)

            if attempt == 2:
                raise

            time.sleep(2 * (attempt + 1))


# =============================================
# 3. LOAD PREVIOUS RESULTS
# =============================================

if not MAPPING_FILE.exists():
    raise FileNotFoundError(
        "Run check_location_provinces.py first."
    )

if not V2_FILE.exists():
    raise FileNotFoundError(
        "Cannot find dm_v2.json"
    )


with open(MAPPING_FILE, encoding="utf-8-sig", newline="") as f:
    locations = list(csv.DictReader(f))


with open(V2_FILE, encoding="utf-8") as f:
    v2_data = json.load(f)


# Lookup current provinces by code
v2_lookup = {
    int(item["code"]): item
    for item in v2_data
}


# Group locations by old province
legacy_provinces = {}

for location in locations:

    code = int(location["LegacyProvinceCode"])

    if code not in legacy_provinces:
        legacy_provinces[code] = {
            "name": location["LegacyProvinceName"],
            "locations": []
        }

    legacy_provinces[code]["locations"].append(
        location["LocationCode"]
    )


# =============================================
# 4. GET OLD WARDS AND VERIFY NEW PROVINCE
# =============================================

audit_rows = []
province_rows = []

rng = random.Random(RANDOM_SEED)

for legacy_code, info in sorted(legacy_provinces.items()):

    legacy_name = info["name"]

    print("\n======================================")
    print("LEGACY PROVINCE:", legacy_name)
    print("LEGACY CODE:", legacy_code)
    print("LOCATIONS:", ", ".join(info["locations"]))

    # Get old province with districts and wards
    url = (
        f"{BASE_URL}/api/v1/p/{legacy_code}"
        "?depth=3"
    )

    province_data = get_json(url)
    time.sleep(1)

    wards = []

    for district in province_data.get("districts", []):

        for ward in district.get("wards") or []:

            wards.append({
                "code": int(ward["code"]),
                "name": ward["name"]
            })

    print("Total old wards:", len(wards))

    if len(wards) < SAMPLE_SIZE:

        print("ERROR: Not enough wards to sample.")

        province_rows.append({
            "LegacyProvinceCode": legacy_code,
            "LegacyProvinceName": legacy_name,
            "LocationCodes": ", ".join(info["locations"]),
            "SampledWardCount": 0,
            "SuccessfulWardCount": 0,
            "NewProvinceCode": "",
            "NewProvinceName": "",
            "Status": "FAIL_INSUFFICIENT_WARDS"
        })

        continue

    # Select 5 reproducible random wards
    samples = rng.sample(wards, SAMPLE_SIZE)

    province_target_codes = set()
    successful_count = 0

    # -----------------------------------------
    # Query each old ward
    # -----------------------------------------

    for ward in samples:

        query = urlencode({
            "legacy_code": ward["code"]
        })

        lookup_url = (
            f"{BASE_URL}/api/v2/w/from-legacy/"
            f"?{query}"
        )

        try:
            response = get_json(lookup_url)
            time.sleep(1)

        except Exception:

            audit_rows.append({
                "LegacyProvinceCode": legacy_code,
                "LegacyProvinceName": legacy_name,
                "SampleWardCode": ward["code"],
                "SampleWardName": ward["name"],
                "MappedNewWardCodes": "",
                "MappedNewWardNames": "",
                "NewProvinceCodes": "",
                "NewProvinceNames": "",
                "Status": "API_ERROR"
            })

            continue

        if not isinstance(response, list) or not response:

            audit_rows.append({
                "LegacyProvinceCode": legacy_code,
                "LegacyProvinceName": legacy_name,
                "SampleWardCode": ward["code"],
                "SampleWardName": ward["name"],
                "MappedNewWardCodes": "",
                "MappedNewWardNames": "",
                "NewProvinceCodes": "",
                "NewProvinceNames": "",
                "Status": "NOT_FOUND"
            })

            continue

        mapped_wards = []

        for item in response:

            new_ward = item.get("ward", {})

            if new_ward.get("province_code") is not None:
                mapped_wards.append(new_ward)

        target_codes = {
            int(item["province_code"])
            for item in mapped_wards
        }

        target_names = [
            v2_lookup[code]["name"]
            if code in v2_lookup
            else "UNKNOWN"
            for code in sorted(target_codes)
        ]

        valid = (
            len(mapped_wards) > 0
            and len(target_codes) == 1
            and all(code in v2_lookup for code in target_codes)
        )

        if valid:

            successful_count += 1
            province_target_codes.update(target_codes)

        else:

            print(
                "WARNING: Inconsistent mapping:",
                ward["name"],
                target_codes
            )

        audit_rows.append({
            "LegacyProvinceCode": legacy_code,
            "LegacyProvinceName": legacy_name,
            "SampleWardCode": ward["code"],
            "SampleWardName": ward["name"],
            "MappedNewWardCodes": "|".join(
                str(x["code"]) for x in mapped_wards
            ),
            "MappedNewWardNames": "|".join(
                x["name"] for x in mapped_wards
            ),
            "NewProvinceCodes": "|".join(
                str(x) for x in sorted(target_codes)
            ),
            "NewProvinceNames": "|".join(target_names),
            "Status": "PASS" if valid else "FAIL_MAPPING"
        })

    # -----------------------------------------
    # Province-level validation
    # -----------------------------------------

    if len(province_target_codes) == 1 and successful_count == SAMPLE_SIZE:

        new_code = next(iter(province_target_codes))
        new_name = v2_lookup[new_code]["name"]

        status = "PASS"

    else:

        new_code = ""
        new_name = ""

        status = "FAIL_CHECK_REQUIRED"

    province_rows.append({
        "LegacyProvinceCode": legacy_code,
        "LegacyProvinceName": legacy_name,
        "LocationCodes": ", ".join(info["locations"]),
        "SampledWardCount": SAMPLE_SIZE,
        "SuccessfulWardCount": successful_count,
        "NewProvinceCode": new_code,
        "NewProvinceName": new_name,
        "Status": status
    })

    print("Successful samples:", successful_count, "/", SAMPLE_SIZE)
    print("New province code:", new_code)
    print("New province name:", new_name)
    print("STATUS:", status)


# =============================================
# 5. SAVE AUDIT FILES
# =============================================

def save_csv(file_path, rows):

    if not rows:
        return

    with open(
        file_path,
        "w",
        encoding="utf-8-sig",
        newline=""
    ) as f:

        writer = csv.DictWriter(
            f,
            fieldnames=rows[0].keys()
        )

        writer.writeheader()
        writer.writerows(rows)


save_csv(AUDIT_FILE, audit_rows)
save_csv(RESULT_FILE, province_rows)


# =============================================
# 6. FINAL SUMMARY
# =============================================

print("\n======================================")
print("FINAL VALIDATION")

passed = sum(
    row["Status"] == "PASS"
    for row in province_rows
)

print("Legacy provinces:", len(province_rows))
print("Passed:", passed)
print("Failed:", len(province_rows) - passed)

print("\nAudit file:", AUDIT_FILE)
print("Province mapping:", RESULT_FILE)

if passed == len(province_rows) and province_rows:
    print("\nOVERALL STATUS: PASS")
    print("Ready for manual review before SQL loading.")
else:
    raise ValueError("Ward samples do not agree on the new province")
    print("Do not load DimLocation yet.")
