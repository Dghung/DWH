import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import zipfile

PROJECT = Path(__file__).resolve().parents[1]
SOURCE_DIRS = {"OM": "om", "NP": "np", "IEM": "iem", "AWC": "awc",
               "DM": "danhmuc", "HD": "hopdong"}
EXTENSIONS = {"OM": ".json", "NP": ".csv", "IEM": ".csv", "AWC": ".xml",
              "DM": ".json", "HD": ".xlsx"}
WEATHER_NAME = re.compile(
    r"^(?:om|np|awc|iem)_[A-Za-z0-9-]+_(\d{8}(?:T\d{2})?)_(\d{8}(?:T\d{2})?)_"
    r"\d{8}T\d{4}(?:_(?:periodic|history))?\.(?:json|csv|xml)$", re.I)


def sql(database, query):
    with tempfile.TemporaryDirectory() as directory:
        script = Path(directory) / "query.sql"
        script.write_text(query, encoding="utf-8-sig")
        subprocess.run(
            ["sqlcmd", "-S", "tcp:127.0.0.1,1433", "-E", "-C", "-d", database,
             "-b", "-I", "-f", "65001", "-l", "10", "-i", str(script)],
            check=True,
        )


def sql_string(value):
    return "NULL" if value is None else "N'" + value.replace("'", "''") + "'"


def file_sha1(file):
    with file.open("rb") as stream:
        return hashlib.file_digest(stream, "sha1").hexdigest()


def register(database, source, file):
    match = WEATHER_NAME.fullmatch(file.name)
    if source in {"OM", "NP", "IEM", "AWC"} and not match:
        raise ValueError(f"Invalid weather filename: {file.name}")
    dates = []
    for raw in match.groups() if match else (None, None):
        dates.append(datetime.strptime(raw, "%Y%m%dT%H" if "T" in raw else "%Y%m%d").isoformat() if raw else None)
    sha1 = file_sha1(file)
    sql(database, "EXEC etl.RegisterStagedFile "
        + ",".join([sql_string(source), sql_string(file.name), sql_string(sha1), str(file.stat().st_size),
                    *(sql_string(date) for date in dates)]) + ";\nGO\n")


def register_inbox(staging, database, sources):
    failures = []
    for source in sources:
        inbox = staging / SOURCE_DIRS[source] / "inbox"
        for file in sorted(inbox.glob("*" + EXTENSIONS[source])):
            if file.is_file() and not file.is_symlink():
                try:
                    if source == "HD":
                        with zipfile.ZipFile(file) as workbook:
                            if "xl/workbook.xml" not in workbook.namelist():
                                raise ValueError("Invalid contract workbook")
                    register(database, source, file)
                except Exception as failure:
                    failures.append(f"{source} {file.name}: {failure}")
    if failures:
        raise RuntimeError("; ".join(failures))


def validate_downloaded_catalog(staging, version, expected_count, stamp):
    path = staging / "danhmuc" / "inbox" / f"dm_v{version}_{stamp}.json"
    error = staging / "danhmuc" / "error" / (path.name + ".error.txt")
    try:
        records = json.loads(path.read_bytes())
        if (len(records) != expected_count or len({record["code"] for record in records}) != expected_count
                or any(not record["name"].strip() for record in records)):
            raise ValueError(f"Invalid catalog v{version}")
    except Exception as failure:
        error.write_text(str(failure), encoding="utf-8")
        if path.exists():
            path.rename(error.with_suffix(".body"))
        raise
    return path


def archive_duplicate_catalogs(staging, database):
    catalog = staging / "danhmuc"
    versions = re.compile(r"dm_v([12])(?:_[0-9T]+)?\.json$", re.I)
    processed = sorted((catalog / "processed").rglob("dm_v*.json"))
    confirmed = {(versions.fullmatch(file.name)[1], file_sha1(file))
                 for file in processed if versions.fullmatch(file.name)}
    destination = catalog / "duplicate"
    destination.mkdir(parents=True, exist_ok=True)
    moved = 0
    for file in sorted((catalog / "inbox").glob("dm_v*.json")):
        version = versions.fullmatch(file.name)
        if not version or (version[1], file_sha1(file)) not in confirmed:
            continue
        target = destination / file.name
        if target.exists():
            continue
        register(database, "DM", file)
        file.rename(target)
        moved += 1
    print(f"Catalog files archived as duplicates: {moved}")


def refresh_reference(staging, database, stamp):
    failures = []
    catalogs = []
    for version, count in [(1, 63), (2, 34)]:
        try:
            file = validate_downloaded_catalog(staging, version, count, stamp)
            register(database, "DM", file)
            catalogs.append(file)
        except Exception as failure:
            failures.append(f"DM v{version}: {failure}")
    try:
        register_inbox(staging, database, ["HD"])
    except Exception as failure:
        failures.append(f"HD: {failure}")
    if len(catalogs) == 2:
        with tempfile.TemporaryDirectory() as tmp:
            work = Path(tmp)
            generated = work / "dim.sql"
            env = dict(os.environ, PYTHONUTF8="1", PYTHONIOENCODING="utf-8",
                       STAGING_DIR=str(staging), DM_V1_FILE=str(catalogs[0]),
                       DM_V2_FILE=str(catalogs[1]), DIMLOCATION_WORK=str(work), DIMLOCATION_SQL=str(generated))
            for script in ("check_location_provinces.py", "verify_new_provinces.py",
                           "calculate_distance.py", "build_dim_location_sql.py"):
                subprocess.run([sys.executable, str(PROJECT / "PJICO_DWH" / script)], env=env, check=True)
            sql(database, re.sub(r"(?im)^\s*USE\s+PJICO_DWH\s*;\s*$", "", generated.read_text(encoding="utf-8-sig"), count=1))
            audit = staging / "danhmuc" / "processed" / datetime.now(timezone.utc).strftime("%Y%m%d")
            audit.mkdir(parents=True, exist_ok=True)
            for file in catalogs:
                file_hash = file_sha1(file)
                sql(database, f"UPDATE etl.FileLog SET Status='LOADED', FileName={sql_string(file.name)}, "
                    f"RowsRead={63 if file.name.startswith('dm_v1') else 34} "
                    f"WHERE SourceCode='DM' AND FileHash={sql_string(file_hash)} AND Status='NEW';\nGO\n")
                file.rename(audit / file.name)
            (audit / f"ward_mapping_audit_{stamp}.csv").write_bytes((work / "ward_mapping_audit.csv").read_bytes())
    archive_duplicate_catalogs(staging, database)
    if failures:
        raise RuntimeError("; ".join(failures))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--staging", type=Path, required=True)
    parser.add_argument("--database", default="PJICO_DWH")
    parser.add_argument("--reference-stamp")
    parser.add_argument("operation", choices=("register", "reference", "clean-reference-inbox"))
    parser.add_argument("sources", nargs="*")
    args = parser.parse_args()
    if any(source not in SOURCE_DIRS for source in args.sources):
        parser.error("Unknown source code")
    if args.operation == "register":
        register_inbox(args.staging, args.database, args.sources)
    elif args.operation == "reference":
        if not args.reference_stamp or not re.fullmatch(r"\d{8}T\d{12}", args.reference_stamp):
            parser.error("Reference job must supply the UTC stamp of its downloaded files")
        refresh_reference(args.staging, args.database, args.reference_stamp)
    else:
        archive_duplicate_catalogs(args.staging, args.database)


if __name__ == "__main__":
    main()
