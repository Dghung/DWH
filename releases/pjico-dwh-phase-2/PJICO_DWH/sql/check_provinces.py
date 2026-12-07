
import json
from pathlib import Path

# Thư mục chứa danh mục tỉnh
PROJECT_ROOT = Path(__file__).resolve().parents[2]
folder = PROJECT_ROOT / "staging" / "danhmuc" / "inbox"

# Số lượng tỉnh/thành theo yêu cầu đề bài
expected_counts = {
    "v1": 63,
    "v2": 34
}

for version, expected in expected_counts.items():

    file_path = folder / f"dm_{version}.json"

    print(f"\n========== {version.upper()} ==========")

    # Kiểm tra file tồn tại
    if not file_path.exists():
        print("ERROR: Khong tim thay file:", file_path)
        continue

    # Đọc JSON
    try:
        with open(file_path, "r", encoding="utf-8") as f:
            data = json.load(f)
    except (json.JSONDecodeError, OSError) as error:
        print("ERROR:", error)
        continue

    # Kiểm tra dữ liệu
    codes = [item["code"] for item in data]
    names = [item["name"] for item in data]

    count = len(data)
    unique_codes = len(set(codes)) == count
    names_valid = all(name.strip() for name in names)
    count_valid = count == expected

    print("File:", file_path.name)
    print("Total provinces:", count)
    print("Expected provinces:", expected)
    print("Unique codes:", unique_codes)
    print("All names available:", names_valid)
    print("Correct province count:", count_valid)

    # Kết luận
    if unique_codes and names_valid and count_valid:
        print("STATUS: PASS")
    else:
        print("STATUS: CHECK REQUIRED")

    # In danh sách tỉnh
    print("\nProvince list:")

    for item in data:
        print(
            item["code"],
            item["name"],
            item["codename"]
        )
