
import csv
import math
from pathlib import Path
import os

PROJECT_ROOT = Path(__file__).resolve().parent.parent
BASE = Path(os.environ.get("STAGING_DIR", PROJECT_ROOT / "staging"))

INPUT_FILE = BASE / "_config/locations.csv"

OUTPUT_FILE = (
    Path(os.environ.get("DIMLOCATION_WORK", Path(__file__).parent)) / "location_distance.csv"
)

# Airport coordinates: VVNB - Noi Bai
STATION_COORDINATES = {
    "VVNB": (21.2180, 105.8050)
}

EARTH_RADIUS_KM = 6371.0


def haversine(lat1, lon1, lat2, lon2):

    lat1 = math.radians(float(lat1))
    lon1 = math.radians(float(lon1))

    lat2 = math.radians(float(lat2))
    lon2 = math.radians(float(lon2))

    delta_lat = lat2 - lat1
    delta_lon = lon2 - lon1

    a = (
        math.sin(delta_lat / 2) ** 2
        + math.cos(lat1)
        * math.cos(lat2)
        * math.sin(delta_lon / 2) ** 2
    )

    distance = (
        2 * EARTH_RADIUS_KM
        * math.asin(math.sqrt(a))
    )

    return round(distance, 2)


with open(
    INPUT_FILE,
    encoding="utf-8-sig",
    newline=""
) as f:

    locations = list(csv.DictReader(f))


results = []

print("\n===== HAVERSINE DISTANCE =====")

for location in locations:

    station = location["StationIcao"]

    if station not in STATION_COORDINATES:
        raise ValueError(
            f"Missing airport coordinates: {station}"
        )

    station_lat, station_lon = (
        STATION_COORDINATES[station]
    )

    distance = haversine(
        location["Lat"],
        location["Long"],
        station_lat,
        station_lon
    )

    metar_eligible = distance <= 50

    results.append({
        "LocationCode": location["LocationCode"],
        "LocationName": location["LocationName"],
        "StationIcao": station,
        "DistanceToStationKm": distance,
        "METAR_Eligible": metar_eligible
    })

    print(
        location["LocationCode"],
        "|",
        location["LocationName"],
        "|",
        distance,
        "km",
        "| METAR:",
        metar_eligible
    )


# Save results
with open(
    OUTPUT_FILE,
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


print("\nSaved:", OUTPUT_FILE)
