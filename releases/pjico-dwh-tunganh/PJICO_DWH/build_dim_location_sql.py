
import csv
import json
from pathlib import Path
import os


# =============================================
# 1. PATH CONFIGURATION
# =============================================

ROOT = Path(__file__).resolve().parent

PROJECT_ROOT = Path(__file__).resolve().parent.parent
STAGING = Path(os.environ.get("STAGING_DIR", PROJECT_ROOT / "staging"))
DM_FOLDER = STAGING / "danhmuc/inbox"

LOCATION_FILE = STAGING / "_config/locations.csv"

LEGACY_FILE = Path(os.environ.get("DIMLOCATION_WORK", ROOT)) / "legacy_province_mapping.csv"
TRANSITION_FILE = Path(os.environ.get("DIMLOCATION_WORK", ROOT)) / "province_transition_mapping.csv"
AUDIT_FILE = Path(os.environ.get("DIMLOCATION_WORK", ROOT)) / "ward_mapping_audit.csv"
DISTANCE_FILE = Path(os.environ.get("DIMLOCATION_WORK", ROOT)) / "location_distance.csv"

V1_FILE = Path(os.environ.get("DM_V1_FILE", DM_FOLDER / "dm_v1.json"))
V2_FILE = Path(os.environ.get("DM_V2_FILE", DM_FOLDER / "dm_v2.json"))

OUTPUT_FILE = Path(os.environ.get("DIMLOCATION_SQL", ROOT / "sql/06_load_dim_location.sql"))


# =============================================
# 2. HELPER FUNCTIONS
# =============================================

def read_csv(path):

    if not path.exists():
        raise FileNotFoundError(f"Missing file: {path}")

    with open(
        path,
        encoding="utf-8-sig",
        newline=""
    ) as f:
        return list(csv.DictReader(f))


def read_json(path):

    if not path.exists():
        raise FileNotFoundError(f"Missing file: {path}")

    with open(path, encoding="utf-8") as f:
        return json.load(f)


def sql_nvarchar(value):

    value = str(value).replace("'", "''")
    return "N'" + value + "'"


def sql_varchar(value):

    value = str(value).replace("'", "''")
    return "'" + value + "'"


def sql_decimal(value):

    return f"{float(value):.6f}"


def to_bool(value):

    return str(value).strip().lower() in (
        "true", "1", "yes"
    )


# =============================================
# 3. LOAD ALL INPUT DATA
# =============================================

locations = read_csv(LOCATION_FILE)

legacy_rows = read_csv(LEGACY_FILE)

transition_rows = read_csv(TRANSITION_FILE)

audit_rows = read_csv(AUDIT_FILE)

distance_rows = read_csv(DISTANCE_FILE)

v1_data = read_json(V1_FILE)
v2_data = read_json(V2_FILE)


print("===== INPUT VALIDATION =====")


# =============================================
# 4. VALIDATE CATALOGS
# =============================================

assert len(v1_data) == 63, "V1 must contain 63 provinces"
assert len(v2_data) == 34, "V2 must contain 34 provinces"

assert len({
    int(x["code"]) for x in v1_data
}) == 63, "V1 duplicate codes"

assert len({
    int(x["code"]) for x in v2_data
}) == 34, "V2 duplicate codes"

v1_lookup = {
    int(x["code"]): x
    for x in v1_data
}

v2_lookup = {
    int(x["code"]): x
    for x in v2_data
}

print("V1: PASS")
print("V2: PASS")


# =============================================
# 5. VALIDATE LOCATION MAPPING
# =============================================

assert len(locations) == 4, (
    "Expected exactly 4 N01 locations"
)

assert len(legacy_rows) == 4, (
    "Expected 4 legacy province mappings"
)

assert len(transition_rows) == 4, (
    "Expected 4 province transitions"
)

location_codes = {
    x["LocationCode"] for x in locations
}

assert len(location_codes) == 4, (
    "Duplicate LocationCode"
)

legacy_by_code = {
    int(x["LegacyProvinceCode"]): x
    for x in legacy_rows
}

transition_by_code = {
    int(x["LegacyProvinceCode"]): x
    for x in transition_rows
}

assert len(legacy_by_code) == 4
assert len(transition_by_code) == 4

assert all(
    x["Status"] == "PASS"
    for x in transition_rows
), "Some province transitions have failed"


# =============================================
# 6. VALIDATE WARD AUDIT
# =============================================

for legacy_code in legacy_by_code:

    samples = [
        x for x in audit_rows
        if int(x["LegacyProvinceCode"]) == legacy_code
    ]

    assert len(samples) >= 5, (
        f"Not enough sampled wards: {legacy_code}"
    )

    assert all(
        x["Status"] == "PASS"
        for x in samples
    ), f"Ward audit failed: {legacy_code}"

    assert all(
        len(x["NewProvinceCodes"].split("|")) == 1
        for x in samples
    ), f"Inconsistent province codes: {legacy_code}"

print("Ward audit: PASS")


# =============================================
# 7. VALIDATE DISTANCES
# =============================================

distance_lookup = {
    x["LocationCode"]: x
    for x in distance_rows
}

assert len(distance_lookup) == 4

for location in locations:

    code = location["LocationCode"]

    assert code in distance_lookup, (
        f"Missing distance: {code}"
    )

    distance = distance_lookup[code]

    assert to_bool(distance["METAR_Eligible"]), (
        f"METAR not eligible: {code}"
    )

    assert float(distance["DistanceToStationKm"]) <= 50, (
        f"Distance exceeds 50 km: {code}"
    )

print("Distance validation: PASS")


# =============================================
# 8. BUILD LOCATION VERSIONS
# =============================================

records = []

for location in locations:

    location_code = location["LocationCode"]

    old_code = int(
        next(
            x["LegacyProvinceCode"]
            for x in legacy_rows
            if x["LocationCode"] == location_code
        )
    )

    transition = transition_by_code[old_code]

    new_code = int(transition["NewProvinceCode"])

    old_province = v1_lookup[old_code]
    new_province = v2_lookup[new_code]

    # Validate API names against saved transition
    assert (
        new_province["name"]
        == transition["NewProvinceName"]
    ), f"V2 name mismatch: {location_code}"

    distance = distance_lookup[location_code]

    distance_km = float(
        distance["DistanceToStationKm"]
    )

    station = location["StationIcao"]

    # N01 locations belong to Northern Vietnam
    region = "Bắc"

    # The airport is representative when distance <= 50 km
    station_representative = distance_km <= 50

    common = {
        "LocationCode": location_code,
        "LocationName": location["LocationName"],
        "Latitude": float(location["Lat"]),
        "Longitude": float(location["Long"]),
        "StationIcao": station,
        "DistanceToStationKm": distance_km,
        "IsStationRepresentative": station_representative,
        "ProvinceNameRaw": location["ProvinceNameRaw"],
        "Region": region
    }

    # -----------------------------------------
    # VERSION V1: BEFORE 01/07/2025
    # -----------------------------------------

    records.append({
        **common,

        "ProvinceCode": old_code,
        "ProvinceName": old_province["name"],
        "ProvinceDivisionType": old_province.get(
            "division_type", "Chưa xác định"
        ),

        "ProvinceCatalogVersion": "V1",

        "ProvinceCodePrev": -1,
        "ProvinceNamePrev": "Chưa xác định",

        "EffectiveDate": "2020-01-01",
        "ExpiryDate": "2025-07-01",
        "IsCurrent": 0
    })

    # -----------------------------------------
    # VERSION V2: FROM 01/07/2025
    # -----------------------------------------

    records.append({
        **common,

        "ProvinceCode": new_code,
        "ProvinceName": new_province["name"],
        "ProvinceDivisionType": new_province.get(
            "division_type", "Chưa xác định"
        ),

        "ProvinceCatalogVersion": "V2",

        # SCD Type 3
        "ProvinceCodePrev": old_code,
        "ProvinceNamePrev": old_province["name"],

        "EffectiveDate": "2025-07-01",
        "ExpiryDate": "2100-01-01",
        "IsCurrent": 1
    })


assert len(records) == 8

print("Location versions:", len(records))
print("SCD Type 2: PASS")
print("SCD Type 3: PASS")


# =============================================
# 9. GENERATE SQL SCRIPT
# =============================================

columns = [
    "LocationCode",
    "LocationName",
    "Latitude",
    "Longitude",
    "StationIcao",
    "DistanceToStationKm",
    "IsStationRepresentative",
    "ProvinceNameRaw",
    "ProvinceCode",
    "ProvinceName",
    "ProvinceDivisionType",
    "Region",
    "ProvinceCatalogVersion",
    "ProvinceCodePrev",
    "ProvinceNamePrev",
    "EffectiveDate",
    "ExpiryDate",
    "IsCurrent"
]

lines = []

lines.append("-- =============================================")
lines.append("-- PJICO_DWH - LOAD core.DimLocation")
lines.append("-- Generated from validated CSV/JSON files")
lines.append("-- =============================================")
lines.append("")
lines.append("USE PJICO_DWH;")
lines.append("GO")
lines.append("")
lines.append("SET XACT_ABORT ON;")
lines.append("")
lines.append("BEGIN TRY")
lines.append("    BEGIN TRANSACTION;")
lines.append("")

# ---------------------------------------------
# UNKNOWN MEMBER
# ---------------------------------------------

lines.append("    -- Unknown location")
lines.append("    SET IDENTITY_INSERT core.DimLocation ON;")
lines.append("")
lines.append("    IF NOT EXISTS (")
lines.append("        SELECT 1 FROM core.DimLocation")
lines.append("        WHERE LocationKey = -1")
lines.append("    )")
lines.append("    BEGIN")

lines.append("""
        INSERT INTO core.DimLocation
        (
            LocationKey,
            LocationCode,
            LocationName,
            Latitude,
            Longitude,
            StationIcao,
            DistanceToStationKm,
            IsStationRepresentative,
            ProvinceNameRaw,
            ProvinceCode,
            ProvinceName,
            ProvinceDivisionType,
            Region,
            ProvinceCatalogVersion,
            ProvinceCodePrev,
            ProvinceNamePrev,
            EffectiveDate,
            ExpiryDate,
            IsCurrent
        )
        VALUES
        (
            -1,
            'UNKNOWN',
            N'Không xác định',
            0,
            0,
            'UNKN',
            0,
            0,
            N'Không xác định',
            -1,
            N'Chưa xác định',
            N'Chưa xác định',
            N'Chưa xác định',
            'UNKNOWN',
            -1,
            N'Chưa xác định',
            '1900-01-01',
            '2100-01-01',
            1
        );
""".strip())

lines.append("    END;")
lines.append("")
lines.append("    SET IDENTITY_INSERT core.DimLocation OFF;")
lines.append("")

# ---------------------------------------------
# INSERT 8 SCD RECORDS
# ---------------------------------------------

for record in records:

    values = []

    for column in columns:

        value = record[column]

        if column in (
            "LocationName",
            "ProvinceNameRaw",
            "ProvinceName",
            "ProvinceDivisionType",
            "Region",
            "ProvinceNamePrev"
        ):
            values.append(sql_nvarchar(value))

        elif column in (
            "LocationCode",
            "StationIcao",
            "ProvinceCatalogVersion",
            "EffectiveDate",
            "ExpiryDate"
        ):
            values.append(sql_varchar(value))

        elif column in (
            "Latitude",
            "Longitude",
            "DistanceToStationKm"
        ):
            values.append(sql_decimal(value))

        elif column == "IsStationRepresentative":
            values.append("1" if value else "0")

        else:
            values.append(str(value))

    condition = (
        f"LocationCode = "
        f"{sql_varchar(record['LocationCode'])} "
        f"AND EffectiveDate = "
        f"{sql_varchar(record['EffectiveDate'])}"
    )

    lines.append(
        f"    -- {record['LocationCode']} - "
        f"{record['ProvinceCatalogVersion']}"
    )

    lines.append(
        f"    IF NOT EXISTS (SELECT 1 FROM core.DimLocation "
        f"WHERE {condition})"
    )

    lines.append("    BEGIN")

    lines.append(
        "        INSERT INTO core.DimLocation"
    )

    lines.append("        (")
    lines.append(
        "            " + ",\n            ".join(columns)
    )
    lines.append("        )")

    lines.append("        VALUES")
    lines.append("        (")
    lines.append(
        "            " + ",\n            ".join(values)
    )
    lines.append("        );")

    lines.append("    END;")
    lines.append("")


# ---------------------------------------------
# COMMIT / ERROR HANDLING
# ---------------------------------------------

lines.append("    COMMIT TRANSACTION;")
lines.append("END TRY")
lines.append("BEGIN CATCH")
lines.append("")
lines.append("    IF XACT_STATE() <> 0")
lines.append("        ROLLBACK TRANSACTION;")
lines.append("")
lines.append("    BEGIN TRY")
lines.append("        SET IDENTITY_INSERT core.DimLocation OFF;")
lines.append("    END TRY")
lines.append("    BEGIN CATCH")
lines.append("    END CATCH;")
lines.append("")
lines.append("    THROW;")
lines.append("END CATCH;")
lines.append("GO")
lines.append("")

# ---------------------------------------------
# VERIFICATION QUERIES
# ---------------------------------------------

lines.append("""
-- =============================================
-- 10. VERIFY DIMLOCATION
-- =============================================

SELECT
    LocationCode,
    LocationName,
    ProvinceName,
    ProvinceCode,
    ProvinceCatalogVersion,
    ProvinceNamePrev,
    DistanceToStationKm,
    IsStationRepresentative,
    EffectiveDate,
    ExpiryDate,
    IsCurrent
FROM core.DimLocation
ORDER BY LocationCode, EffectiveDate;

SELECT
    COUNT(*) AS TotalRows,
    COUNT(DISTINCT LocationCode) - 1 AS RealLocations
FROM core.DimLocation;

SELECT
    LocationCode,
    COUNT(*) AS CurrentVersions
FROM core.DimLocation
WHERE IsCurrent = 1
GROUP BY LocationCode
HAVING COUNT(*) > 1;
""".strip())


OUTPUT_FILE.parent.mkdir(
    parents=True,
    exist_ok=True
)

OUTPUT_FILE.write_text(
    "\n".join(lines),
    encoding="utf-8"
)


# =============================================
# 11. FINAL SUMMARY
# =============================================

print("\n=================================")
print("SQL GENERATION SUCCESSFUL")
print("=================================")

print("Locations:", len(locations))
print("SCD records:", len(records))
print("Unknown member: 1")
print("Total expected rows: 9")

print("\nOutput file:")
print(OUTPUT_FILE)
