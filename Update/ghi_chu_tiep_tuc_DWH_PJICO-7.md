# Ghi chú tiếp tục dự án DWH thời tiết PJICO

> Tài liệu bàn giao trạng thái làm việc từ cuộc trò chuyện.  
> Chỉ ghi lại cấu hình, thao tác, kết quả, lỗi đã gặp và việc còn dang dở trong môi trường của người dùng. Không chép lại nội dung lý thuyết/yêu cầu đã có trong PDF đề bài.

## 1. Môi trường đang sử dụng

- Hệ điều hành: macOS trên MacBook Pro.
- Pentaho Data Integration / Spoon: log hiển thị phiên bản `9.4.0.0-343`.
- Thư mục Staging đang dùng:
  ```text
  /Users/dgvihng/Downloads/staging
  ```
- Đường dẫn file cấu hình địa điểm:
  ```text
  /Users/dgvihng/Downloads/staging/_config/locations.csv
  ```
- Thư mục dự án Pentaho được tổ chức theo hướng:
  ```text
  03_pentaho/
  ├── Jobs/
  └── Transformations/
  ```
- Các đường dẫn đầu ra trong một số JavaScript hiện đang ghi cứng `/Users/dgvihng/Downloads/staging/...`. Khi hoàn thiện nên chuyển các đường dẫn thành biến/parameter dùng chung để dễ đổi máy hoặc thư mục.

## 2. Cấu hình nhóm đã xác nhận

File `locations.csv` đã được đọc trong Spoon. Nội dung có 4 điểm thuộc nhóm N01:

| LocationCode | LocationName | Lat | Long | StationIcao | ProvinceNameRaw |
|---|---|---:|---:|---|---|
| N01-01 | Bắc Ninh | 21.186 | 106.076 | VVNB | Bắc Ninh |
| N01-02 | Vĩnh Yên | 21.310 | 105.597 | VVNB | Vĩnh Phúc |
| N01-03 | Thái Nguyên | 21.594 | 105.848 | VVNB | T. Thái Nguyên |
| N01-04 | Sơn Tây | 21.138 | 105.505 | VVNB | HN |

Điểm quan trọng:
- OM và NP dùng tọa độ của từng dòng, tức 4 địa điểm.
- AWC/IEM dùng `StationIcao`; cả 4 dòng đều là `VVNB`, vì vậy phải khử trùng còn một sân bay trước khi gọi API.
- Không nhập tay bốn tọa độ vào các Job. Đọc từ `locations.csv`.

## 3. Cấu trúc Staging đã tạo/sử dụng

```text
staging/
├── _config/
│   └── locations.csv
├── tmp/
├── om/
│   ├── inbox/
│   ├── processed/
│   ├── duplicate/
│   └── error/
├── np/
│   ├── inbox/
│   ├── processed/
│   ├── duplicate/
│   └── error/
├── awc/
│   ├── inbox/
│   ├── processed/
│   ├── duplicate/
│   └── error/
├── iem/
│   ├── inbox/
│   ├── processed/
│   ├── duplicate/
│   └── error/
├── danhmuc/
│   ├── inbox/
│   ├── processed/
│   ├── duplicate/
│   └── error/
└── hopdong/
    ├── inbox/
    ├── processed/
    ├── duplicate/
    └── error/
```

Lệnh tạo thư mục (có thể chạy lại an toàn):

```bash
BASE="$HOME/Downloads/staging"
for source in om np awc iem danhmuc hopdong; do
  mkdir -p "$BASE/$source/inbox" \
           "$BASE/$source/processed" \
           "$BASE/$source/duplicate" \
           "$BASE/$source/error"
done
mkdir -p "$BASE/_config" "$BASE/tmp"
```

Thư mục tạm `staging/tmp` đã được tạo để dùng với `Join Rows (cartesian product)`:

```text
/Users/dgvihng/Downloads/staging/tmp
```

## 4. Những Transformation/Job đã làm

### 4.1. `T_READ_LOCATIONS.ktr` / `T_EXTRACT_DAILY.ktr`

Đã xây dựng Transformation đọc CSV và tải dữ liệu định kỳ OM + NP.

Luồng:

```text
Text File Input
  → Modified JavaScript Value
      ├─ Delay_OM → HTTP_OM → Save_OM_JSON
      └─ Delay_NP → HTTP_NP → Save_NP_CSV
```

Các điểm cấu hình quan trọng:
- `Text File Input` đọc đủ 6 cột CSV theo đúng thứ tự; Preview có 4 dòng.
- JavaScript tạo các trường URL/tên file theo từng dòng:
  - `UrlOM`
  - `UrlNP`
  - `FileNameOM`
  - `FileNameNP`
- OM dùng cửa sổ tải gần đây và ghi JSON vào `om/inbox`.
- NP dùng ngày `start`/`end` động, định dạng `YYYYMMDD`, ghi CSV vào `np/inbox`.
- Phải tính các biến ngày (`npFrom`, `endDate`) trước khi tạo chuỗi `UrlNP`; trước đây `start=undefined` gây HTTP 422.
- Tại `Modified JavaScript Value`, đầu ra phải được **Copy data to next steps**, không dùng Distribute, để cả hai nhánh đều nhận đủ 4 địa điểm.
- Mỗi nhánh có `Delay Row` 1 giây.
- Trong HTTP Client phải bật `Accept URL from field?` và khai báo chính xác:
  - HTTP OM: URL field `UrlOM`, result `ResponseOM`, status `HttpStatusOM`.
  - HTTP NP: URL field `UrlNP`, result `ResponseNP`, status `HttpStatusNP`.
- Trong Text File Output, dùng `Accept file name from field`; tên file lấy từ `FileNameOM` hoặc `FileNameNP`; extension để trống nếu tên trường đã có `.json`/`.csv`; chỉ ghi trường response thô.

Kết quả đã thấy:
- Transformation chạy thành công; Step Metrics có 4 dòng qua mỗi nhánh OM/NP, không có lỗi ở lần chạy thành công.
- Đã thấy file OM khoảng 3 KB và CSV NP trong các thư mục inbox.
- `J_EXTRACT_DAILY.kjb` đã được tạo, gọi Transformation và log có `Job has ended`.
- Người dùng đã chạy nhiều lần, nên trong inbox có nhiều bản file khác timestamp (ví dụ `T1329`, `T1339`). Chưa triển khai xử lý trùng file SHA-1 hoặc di chuyển processed; không xóa các file này lúc chưa có ETL②.

### 4.2. `T_EXTRACT_AWC.ktr` / `J_EXTRACT_AWC.kjb`

Đã xây dựng luồng AWC và Job bọc Transformation.

Các lỗi cấu hình đã sửa:
1. `Text File Input` ban đầu chỉ khai báo một trường tên `StationIcao`, khiến giá trị đọc ra lại là `N01-01`, `N01-02`... Đã sửa để khai báo đủ 6 trường CSV theo đúng thứ tự; Preview hiện đúng `StationIcao = VVNB` ở cả 4 dòng.
2. `Sort Rows`: trường sắp xếp phải khai báo trong bảng `Fields` phía dưới, không phải ô `Sort directory`. Sort theo `StationIcao`, ascending.
3. `Unique Rows`: chỉ so sánh `StationIcao`, `Ignore case = N`. Kết quả đúng cần còn một dòng `VVNB`.

Luồng dự kiến/đã cấu hình:

```text
Text File Input
  → Sort Rows (StationIcao)
  → Unique Rows (StationIcao)
  → Create_AWC_URL
  → Delay_AWC
  → HTTP_AWC
  → Filter Rows (HttpStatusAWC = 200)
       ├─ TRUE  → Save_AWC_XML (awc/inbox)
       └─ FALSE → Save_AWC_ERROR (awc/error)
```

Tên trường JavaScript/HTTP đã dùng:
- `UrlAWC`
- `FileNameAWC`
- `ErrorNameAWC` (nếu giữ nhánh lỗi)
- HTTP result: `ResponseAWC`
- HTTP status: `HttpStatusAWC`
- HTTP response time: `ResponseTimeAWC`

URL AWC dùng mã sân bay duy nhất `VVNB`. File XML cần có tên động theo khoảng thời gian và thời điểm chạy UTC.

`J_EXTRACT_AWC.kjb` đã được tạo theo cấu trúc `Start → Transformation` và trong ảnh Job Metrics, Job Entry Transformation và Job đều báo `Success`.

**Chưa có bằng chứng cuối cùng trong cuộc trò chuyện xác nhận file XML hợp lệ đã xuất hiện ở `awc/inbox`. Cần kiểm tra lại trước khi đánh dấu AWC hoàn tất hoàn toàn.**

### 4.3. `T_HISTORY_OM.ktr`

Đã tạo luồng lịch sử OM theo năm:

```text
Text File Input (4 locations) ───────────┐
                                         ├─ Join_Location_Year
Generate Rows (Limit 6) → Add Sequence ──┘
  → Create_OM_History_URL
  → Delay_OM
  → HTTP_OM_HISTORY
  → Filter Rows
       ├─ TRUE  → Save_OM_HISTORY (om/inbox)
       └─ FALSE → Save_OM_HISTORY_ERROR (om/error)
```

Cấu hình quan trọng:
- `Generate Rows`: Limit = 6.
- `Add Sequence`: trường `YearNum`, bắt đầu 2021, tăng 1, đến 2026.
- `Join Rows (cartesian product)`: kết hợp 4 điểm với 6 năm, kết quả 24 dòng; để trống Conditions.
- Join Rows từng lỗi `java.io.IOException: No such file or directory` khi tạo file tạm. Đã khắc phục bằng cách tạo thư mục và cấu hình:
  - Temp directory: `/Users/dgvihng/Downloads/staging/tmp`
  - TMP-file prefix: `history_om`
- Các năm đã qua dùng 01/01–31/12; năm 2026 kết thúc hôm qua theo UTC.
- HTTP Client nhận URL từ `UrlOMHistory`; kết quả `ResponseOMHistory`; status `HttpStatusOMHistory`.

Đã có ảnh Finder hiển thị **24 file JSON lịch sử OM**, gồm 4 điểm × 6 năm 2021–2026; file năm 2026 kết thúc ngày `20261128` ở lần chạy 2026-11-29. Dung lượng quan sát khoảng 290–320 KB/file. Đây là phần đã được xác nhận bằng ảnh.

### 4.4. `T_HISTORY_NP.ktr`

Được tạo bằng cách sao chép luồng lịch sử OM rồi đổi JavaScript, HTTP Client và Text File Output cho NASA POWER.

Tên trường dự kiến:
- URL: `UrlNPHistory`
- File name: `FileNameNPHistory`
- Error file: `ErrorFileNameNPHistory`
- HTTP result: `ResponseNPHistory`
- HTTP status: `HttpStatusNPHistory`
- Response time: `ResponseTimeNPHistory`

Các lỗi đã gặp và cách hiểu:
1. `UniqueTag...NOT_FOUND`, `Illegal character in scheme name`: HTTP Client vẫn trỏ đến trường URL cũ/không tồn tại. Cần đảm bảo URL field name là chính xác `UrlNPHistory`, trường này được khai báo trong tab Fields và Preview có URL thật.
2. `Read timed out`: URL đã hợp lệ nhưng NASA POWER không phản hồi trong thời hạn Socket timeout. Đã đề xuất tăng Connection timeout lên 30000 ms, Socket timeout lên 300000 ms (có thể thử 600000 ms), giữ HTTP Client 1 copy và Delay 1 giây.
3. Lệnh kiểm tra một request độc lập từng được đề xuất:
   ```bash
   URL='https://power.larc.nasa.gov/api/temporal/hourly/point?parameters=T2M,RH2M,PRECTOTCORR,WS10M&community=RE&latitude=21.186&longitude=106.076&start=20210101&end=20211231&format=CSV&time-standard=UTC'
   time curl -L --connect-timeout 30 --max-time 300 \
     -o /tmp/test_np_2021.csv \
     -w '\nHTTP Status: %{http_code}\nTime: %{time_total}s\nDownloaded: %{size_download} bytes\n' \
     "$URL"
   head -n 20 /tmp/test_np_2021.csv
   ```
   Chưa có kết quả curl được người dùng gửi lại trong cuộc trò chuyện.

**Trạng thái NP theo danh sách `find` cuối cùng người dùng đã dán:** có 19 đường dẫn CSV tất cả, gồm 8 file định kỳ (hai lần tải cho 4 điểm) và 11 file lịch sử. Các file lịch sử được liệt kê:
- 2021: đủ 4 điểm.
- 2023: có N01-01, N01-02, N01-03; thiếu N01-04.
- 2025: đủ 4 điểm.
- Chưa thấy file lịch sử cho năm 2022, 2024, 2026.

Do đó bộ NP lịch sử trong lần liệt kê đó **chưa đủ 24 file**; còn thiếu 13 file. Cần kiểm tra lại tình trạng mới nhất và tải bù các tổ hợp còn thiếu, không chạy lại các năm đã có nếu không cần thiết.

### 4.5. `T_HISTORY_IEM.ktr` và `J_EXTRACT_HISTORY.kjb`

Trong cuộc trò chuyện đã hướng dẫn tạo IEM lịch sử theo:
- Đọc `locations.csv`.
- Sort/Unique theo `StationIcao` để còn `VVNB`.
- Tạo 6 năm 2021–2026 bằng `Generate Rows` + `Add Sequence`.
- Join một sân bay với sáu năm, kết quả 6 dòng.
- Tạo URL động theo từng năm, HTTP Client nhận URL từ trường `UrlIEMHistory`.
- Lưu kết quả CSV vào `iem/inbox`, lỗi vào `iem/error`.
- Tên trường response/status: `ResponseIEMHistory`, `HttpStatusIEMHistory`, `ResponseTimeIEMHistory`.

Người dùng sau đó cho biết đã “đóng gói xong”. Vì vậy ghi nhận người dùng báo đã đóng gói `J_EXTRACT_HISTORY.kjb`, nhưng trong phần trao đổi hiện có chưa có ảnh/log xác nhận Job chạy thành công và chưa có danh sách 6 file IEM. Cần kiểm tra:
- Có đủ 6 CSV IEM theo các năm không.
- HTTP status từng request có 200 không.
- CSV có header và dữ liệu thật không.

## 5. `J_EXTRACT_REF.kjb` – phần đang chờ làm/xác nhận

Đây là phần tiếp theo được hướng dẫn nhưng người dùng chưa gửi kết quả hoàn thành trong cuộc trò chuyện.

Job gồm hai HTTP Job Entry:

| Job Entry | URL | File đích |
|---|---|---|
| `Download_Province_V1` | `https://provinces.open-api.vn/api/v1/p/` | `/Users/dgvihng/Downloads/staging/danhmuc/inbox/dm_v1.json` |
| `Download_Province_V2` | `https://provinces.open-api.vn/api/v2/p/` | `/Users/dgvihng/Downloads/staging/danhmuc/inbox/dm_v2.json` |

Luồng Job đã được đề xuất:

```text
Start → Download_Province_V1 → Download_Province_V2 → Success
```

File Excel hợp đồng không tải từ API. Khi giảng viên phát file, chép nguyên bản vào:

```text
/Users/dgvihng/Downloads/staging/hopdong/inbox/
```

Không sửa Excel gốc. Việc đọc và xử lý nội dung hợp đồng thuộc ETL②.

Sau khi tải danh mục, kiểm tra bằng Python:

```python
import json
from pathlib import Path

folder = Path.home() / "Downloads/staging/danhmuc/inbox"
for version in ["v1", "v2"]:
    file = folder / f"dm_{version}.json"
    with open(file, encoding="utf-8") as f:
        data = json.load(f)
    codes = [x["code"] for x in data]
    names = [x["name"] for x in data]
    print(version, len(data), len(codes) == len(set(codes)), all(names))
```

## 6. Các lỗi đã gặp và bài học cấu hình

| Lỗi | Nguyên nhân | Cách sửa/điều cần nhớ |
|---|---|---|
| HTTP Client không gọi được URL | Bật Accept URL from field nhưng để trống URL field name | Nhập đúng `UrlOM`, `UrlNP` hoặc tên field hiện tại |
| NASA trả HTTP 422 `int_parsing` | `start` là `undefined` hoặc ngày không đúng dạng | Tính `npFrom`/`endDate` trước khi tạo URL; gửi ngày `YYYYMMDD` |
| `UniqueTag...NOT_FOUND` ở URL | HTTP Client tham chiếu field URL không tồn tại hoặc tên cũ | Đồng bộ tên field trong JavaScript, tab Fields và HTTP Client |
| `Read timed out` | API chậm hoặc phản hồi năm dữ liệu lớn vượt Socket timeout | Tăng timeout, thử curl một request; cân nhắc chia nhỏ khoảng tải nếu vẫn timeout |
| Join Rows `No such file or directory` | Thư mục tạm không tồn tại/không ghi được | Tạo `staging/tmp`, cấu hình Temp directory đúng đường dẫn tuyệt đối |
| Unique Rows vẫn ra 4 dòng | Text File Input khai báo sai cột, `StationIcao` thực tế nhận `LocationCode` | Text File Input phải khai báo đủ 6 cột đúng thứ tự; Preview xác nhận cột StationIcao là VVNB |
| Nhập `StationIcao` vào Sort directory | Nhầm vị trí cấu hình | Sort directory là thư mục tạm; trường sort được khai báo trong lưới Fields bên dưới |

## 7. Các lệnh kiểm tra Staging thường dùng

Đếm/hiển thị file OM lịch sử:

```bash
find ~/Downloads/staging/om/inbox -type f -name 'om_N01-*_202*_202*_*.json' | sort
```

Hiển thị file NP:

```bash
find ~/Downloads/staging/np/inbox -type f -name 'np_N01-*_202*_202*_*.csv' | sort
```

Hiển thị file IEM:

```bash
find ~/Downloads/staging/iem/inbox -type f -name '*.csv' | sort
```

Hiển thị file AWC:

```bash
find ~/Downloads/staging/awc/inbox -type f -name '*.xml' | sort
```

Hiển thị danh mục và hợp đồng:

```bash
find ~/Downloads/staging/danhmuc/inbox -maxdepth 1 -type f -print
find ~/Downloads/staging/hopdong/inbox -maxdepth 1 -type f -print
```

## 8. Trạng thái tổng hợp và việc tiếp tục

| Hạng mục | Trạng thái theo bằng chứng trong chat |
|---|---|
| CSV địa điểm N01 | Đã đọc đúng 4 dòng, 6 cột |
| `T_READ_LOCATIONS` / daily extraction | Đã chạy thành công |
| `J_EXTRACT_DAILY.kjb` | Đã tạo và log Job kết thúc thành công |
| `T_EXTRACT_AWC` | Đã xây dựng, cần xác nhận XML đầu ra |
| `J_EXTRACT_AWC.kjb` | Người dùng đã tạo; ảnh Job Metrics báo Success |
| `T_HISTORY_OM` | Đã chạy, ảnh Finder cho thấy 24 JSON lịch sử |
| `T_HISTORY_NP` | Đã xây dựng; danh sách file cuối đã gửi còn thiếu 13/24 file lịch sử |
| `T_HISTORY_IEM` | Đã hướng dẫn; người dùng báo đã đóng gói, cần kiểm tra file/log |
| `J_EXTRACT_HISTORY.kjb` | Người dùng báo đã đóng gói; cần kiểm tra Job chạy thành công và dữ liệu 3 nguồn |
| `J_EXTRACT_REF.kjb` | Chưa có xác nhận hoàn thành |
| `J_MAIN.kjb` | Chưa tạo/hoàn thiện |
| SQL Server `PJICO_DWH` | Chưa bắt đầu trong chuỗi hướng dẫn này |
| ETL②, Core, mart, Dashboard | Chưa bắt đầu |

### Thứ tự tiếp tục khuyến nghị

1. **Hoàn thiện/xác nhận `J_EXTRACT_REF.kjb`** và tải `dm_v1.json`, `dm_v2.json`; tiếp nhận file hợp đồng nếu giảng viên đã phát.
2. **Rà soát dữ liệu đầu ra ETL①**:
   - AWC: xác nhận XML trong `awc/inbox` hợp lệ.
   - OM History: xác nhận đủ 24 JSON (đã có bằng chứng Finder).
   - NP History: rà soát và tải bù 13 tổ hợp còn thiếu theo danh sách gần nhất.
   - IEM History: xác nhận đủ 6 CSV và dữ liệu bên trong.
3. Sau khi Staging đủ dữ liệu, bắt đầu SQL Server: tạo database `PJICO_DWH`, schema `core`, `etl`, `mart`.
4. Tạo 7 Dimension, 3 Fact và các bảng điều khiển ETL; sau đó mới xây ETL②.
5. Chỉ hoàn thiện `J_MAIN.kjb` khi đã có luồng ETL② để Job điều phối ETL① rồi ETL②.
6. Tiếp tục các View mart, Dashboard và kiểm thử idempotent theo đề bài.

## 9. Lưu ý khi tiếp tục cuộc trò chuyện

- Luôn hướng dẫn từng bước theo giao diện Pentaho Spoon trên macOS; người dùng thường gửi ảnh cấu hình/Execution Results để kiểm tra trước khi chuyển bước.
- Không giả định một Job hoàn tất chỉ vì Job wrapper báo Success: phải xác minh file đầu ra, HTTP status, nội dung JSON/XML/CSV và số lượng file.
- Không chạy lại toàn bộ lịch sử NP khi chưa kiểm tra các file đã có; cần tải bù đúng các tổ hợp còn thiếu để tránh tạo file trùng.
- Không đưa file Staging sang `processed` trước khi ETL② nạp thành công. Không xóa file cũ trong inbox khi chưa có cơ chế FileLog/SHA-1 và quy trình xử lý trùng.
- Khi sửa JavaScript, kiểm tra tên biến và tên output field trùng chính xác với URL field trong HTTP Client.

---

# 10. Cập nhật tiến độ mới nhất – 01/12/2026

> Phần này bổ sung và cập nhật các trạng thái phát sinh sau mục 9. Khi thông tin ở mục 8 khác với mục 10, ưu tiên mục 10 vì mục 8 là ảnh chụp tiến độ cũ tại thời điểm 30/11/2026.

## 10.1. Hoàn tất kiểm tra danh mục tỉnh và mapping địa giới

Người dùng đã chạy kiểm tra hai file danh mục tỉnh:

| File | Tổng bản ghi | Số mã duy nhất | Tên tỉnh có đủ | Kết quả |
|---|---:|---|---|---|
| `dm_v1.json` | 63 | True | True | PASS |
| `dm_v2.json` | 34 | True | True | PASS |

Đã kiểm tra mapping tỉnh cũ sang danh mục mới. Trường hợp `N01-04` có raw value `HN` không khớp trực tiếp với `codename` của danh mục v1 (`thanh_pho_ha_noi` thay vì `ha_noi`), nên cần dùng mapping/alias chuẩn hóa thay vì so sánh chuỗi thô. Kết quả kiểm tra cuối cùng người dùng gửi:

```text
FINAL VALIDATION
Legacy provinces: 4
Passed: 4
Failed: 0

Audit file: .../PJICO_DWH/ward_mapping_audit.csv
Province mapping: .../PJICO_DWH/province_transition_mapping.csv

OVERALL STATUS: PASS
Ready for manual review before SQL loading.
```

Kết luận: kiểm tra tự động hiện đạt `PASS`; vẫn giữ bước rà soát thủ công các file audit/mapping trước khi nạp mapping vào SQL Server. Không tự ý bỏ qua các dòng audit chỉ vì tổng trạng thái PASS.

## 10.2. Môi trường SQL Server đã chuyển sang Docker + VS Code

Người dùng quyết định sử dụng SQL Server chạy trong Docker và thao tác bằng VS Code trên macOS.

Các trạng thái đã quan sát trong trao đổi:

- Database đích: `PJICO_DWH`.
- SQL Server được kết nối từ VS Code qua `localhost`.
- Extension SQL Server/MSSQL đã được sử dụng để chạy T-SQL; trước đó VS Code từng nhận nhầm file theo Oracle SQL Developer extension. Sau khi chuyển đúng ngôn ngữ/extension MSSQL, truy vấn SQL Server chạy được.
- Connection Explorer hiển thị kết nối `DWH`, database `PJICO_DWH`.
- `01_create_schemas.sql` đã chạy thành công; truy vấn `sys.schemas` trả về đủ `core`, `etl`, `mart`.
- Khi khởi tạo container đã từng gặp lỗi password `sa` quá ngắn (SQL Server yêu cầu ít nhất 8 ký tự). Container chỉ được coi là khởi động thành công sau khi đặt mật khẩu đáp ứng policy và log xác nhận SQL Server sẵn sàng nhận kết nối.

Lưu ý vận hành:
- Khi mở VS Code, kiểm tra connection đang gắn với đúng SQL Server `localhost` và database `PJICO_DWH`.
- Kiểm tra góc dưới phải có kết nối MSSQL đang hoạt động, không phải Oracle SQL Developer.
- Nếu container bị dừng, khởi động lại container trước khi kết nối từ VS Code.
- Không ghi mật khẩu `sa` thật vào tài liệu hoặc commit file `.env` lên Git.

## 10.3. Các Dimension SQL đã triển khai

Người dùng đã lần lượt tạo và chạy các file SQL trong thư mục `sql`:

```text
01_create_schemas.sql
02_create_dim_date.sql
03_create_dim_hour.sql
04_create_dim_source.sql
05_create_dim_location.sql
06_load_dim_location.sql
07_create_dim_data_flag.sql
08_create_dim_payout_tier.sql
09_create_dim_contract.sql
```

Các kết quả đã được người dùng gửi trong ảnh/trao đổi:

- `DimDate`: truy vấn tổng hợp trả về `TotalRows = 4019`, ngày nhỏ nhất `2020-01-01`, ngày lớn nhất `2030-12-31`. Dòng UNKNOWN có `DateKey = 19000101`; các thuộc tính ngày của dòng UNKNOWN được để NULL theo kết quả hiển thị.
- `DimLocation`: đã tạo bảng và kiểm tra metadata cột qua `INFORMATION_SCHEMA.COLUMNS`; ảnh kết quả hiển thị các thuộc tính địa điểm, tọa độ, sân bay neo, khoảng cách, tỉnh hiện tại/trước sáp nhập và thời hạn hiệu lực.
- Các Dimension `DimHour`, `DimSource`, `DimDataFlag`, `DimPayoutTier` đã có file tạo tương ứng và người dùng đã tiếp tục sang bước tiếp theo.
- Người dùng xác nhận `09_create_dim_contract.sql` đã hoạt động đúng.
- Chưa có workbook hợp đồng Excel trong Staging tại thời điểm hỏi. Có thể tiếp tục xây dựng các phần DWH không phụ thuộc dữ liệu hợp đồng; giữ dòng UNKNOWN trong `DimContract`. Việc nạp dữ liệu hợp đồng và kiểm thử nghiệp vụ chi trả thực tế phải chờ file Excel được cung cấp.

Không coi việc script chạy thành công là bằng chứng mọi Dimension đã có đủ dữ liệu nghiệp vụ. Trước khi tạo Fact, cần chạy truy vấn kiểm tra bảng, số dòng, khóa chính, unique key và dòng UNKNOWN theo đúng tên cột/giá trị sentinel thực tế trong từng script.

## 10.4. Giải thích lỗi gạch đỏ `invalid` nhưng SQL vẫn chạy

Người dùng báo một số biến/cột bị gạch đỏ `invalid` trong VS Code nhưng truy vấn vẫn chạy thành công.

Giải thích: gạch đỏ có thể đến từ IntelliSense/language service chưa cập nhật metadata, chưa nhận đúng database/schema, chưa phân tích được biến tạm hoặc object vừa tạo trong batch. Nếu SQL Server thực thi và trả kết quả đúng thì cảnh báo editor không nhất thiết là lỗi thực thi.

Cách xử lý khi gặp lại:
1. Xác nhận file đang dùng ngôn ngữ SQL Server/MSSQL, không phải PL/SQL/Oracle.
2. Kiểm tra connection và database hiện hành (`PJICO_DWH`).
3. Refresh/reconnect connection hoặc refresh IntelliSense metadata nếu extension hỗ trợ.
4. Chạy riêng câu lệnh kiểm tra object/cột trong `sys.tables`, `sys.columns` hoặc `INFORMATION_SCHEMA.COLUMNS`.
5. Phân biệt cảnh báo IntelliSense với lỗi thật trong tab Messages/Results.

Không bỏ qua lỗi nếu SQL Server trả lỗi thực thi, constraint violation hoặc kết quả dữ liệu sai chỉ vì một số câu lệnh khác vẫn chạy.

## 10.5. Hợp đồng Excel chưa có – phạm vi có thể tiếp tục

Người dùng xác nhận hiện chưa có file hợp đồng (`hopdong`). Có thể tiếp tục các phần không cần dữ liệu hợp đồng, không cần dừng toàn bộ dự án.

Có thể làm tiếp:
- Hoàn thiện các Dimension dùng cho dữ liệu thời tiết.
- Tạo `FactWeatherHourly` và `FactWeatherDaily`.
- Tạo các bảng điều khiển ETL và phát triển ETL thời tiết.
- Xây các View/dashboard thời tiết không phụ thuộc hợp đồng.

Tạm hoãn hoặc chỉ tạo cấu trúc chờ dữ liệu:
- Nạp dữ liệu thật vào `DimContract`.
- ETL hợp đồng.
- Nạp/đối soát `FactPayoutEvent` nếu các trường bắt buộc phụ thuộc hợp đồng.
- Kiểm thử đầy đủ nghiệp vụ tính chi trả bảo hiểm.

Khi giảng viên cung cấp workbook, giữ nguyên file gốc và đặt vào `staging/hopdong/inbox/`; không tự tạo dữ liệu hợp đồng giả để thay thế file nguồn.

## 10.6. Bước tiếp theo đang thực hiện – nhóm Fact

Ảnh chụp tiến độ mới nhất cho thấy người dùng đã hoàn thành đến `09_create_dim_contract.sql`. Hướng dẫn tiếp theo đã chuyển sang tạo Fact.

Thứ tự dự kiến:

1. `core.FactWeatherHourly` – periodic snapshot theo giờ, Grain: 1 giờ × 1 địa điểm × 1 nguồn.
2. `core.FactWeatherDaily` – periodic snapshot theo ngày, tổng hợp từ dữ liệu giờ theo Grain: 1 ngày × 1 địa điểm × 1 nguồn.
3. `core.FactPayoutEvent` – accumulating snapshot, phụ thuộc dữ liệu nghiệp vụ hợp đồng/chi trả.

File SQL đã được đề xuất trong hướng dẫn:

```text
10_create_fact_weather_hourly.sql
```

Thiết kế sơ bộ đã trao đổi cho `FactWeatherHourly` gồm:
- Khóa thay thế `FactWeatherHourlyKey`.
- Dimension keys: `DateKey`, `HourKey`, `LocationKey`, `SourceKey`, `DataFlagKey`.
- `LoadDateKey` liên kết `DimDate` để lưu ngày nạp.
- Measures: `Temperature_C`, `Dewpoint_C`, `Humidity_Pct`, `Precip_mm`, `WindSpeed_ms`.
- Truy vết lô: `BatchId_DD`.
- Thời gian: `ObservationUtc`, `UpdatedAt`.
- Unique Grain index dự kiến theo `(DateKey, HourKey, LocationKey, SourceKey)`.

**Trạng thái quan trọng:** người dùng chưa gửi kết quả chạy/xác nhận thành công `10_create_fact_weather_hourly.sql`. Vì vậy chưa đánh dấu Fact đã được tạo. Trước khi chạy script cần đối chiếu tên cột, kiểu dữ liệu, khóa và giá trị UNKNOWN thực tế của các Dimension hiện có. `BatchId_DD` chưa thể được kiểm tra FK đến `etl.BatchLog` nếu bảng điều khiển ETL chưa được tạo; cần thống nhất thiết kế truy vết trước khi nạp Fact.

Sau khi tạo Fact, kiểm tra tối thiểu:
- Bảng tồn tại trong schema `core`.
- Primary Key tồn tại.
- Các Foreign Key trỏ đúng Dimension và đúng kiểu dữ liệu.
- Unique Index đúng Grain.
- Columnstore Index chỉ tạo khi phiên bản/edition SQL Server đang dùng hỗ trợ và khi phù hợp với yêu cầu bài.
- Bảng mới tạo chưa có dữ liệu thì `COUNT(*) = 0` là bình thường.

Tiếp tục với `FactWeatherDaily` sau khi `FactWeatherHourly` được xác minh. Chỉ xây dựng `FactPayoutEvent` và kiểm thử chi trả khi đã rõ cấu trúc dữ liệu hợp đồng và các quy tắc chi trả.

## 10.7. Trạng thái tổng hợp mới nhất

| Hạng mục | Trạng thái mới nhất |
|---|---|
| `dm_v1.json` | Đã kiểm tra 63 tỉnh, mã duy nhất, tên đầy đủ – PASS |
| `dm_v2.json` | Đã kiểm tra 34 tỉnh, mã duy nhất, tên đầy đủ – PASS |
| Province/ward mapping audit | Final validation 4/4 PASS; còn bước manual review trước SQL loading |
| Docker SQL Server + VS Code MSSQL | Đã kết nối được tới `localhost` / `PJICO_DWH` |
| Database `PJICO_DWH` | Đã tạo và truy vấn được |
| Schema `core`, `etl`, `mart` | Đã tạo, truy vấn xác nhận thành công |
| `DimDate` | Đã tạo; 4019 dòng từ 2020-01-01 đến 2030-12-31 |
| `DimHour`, `DimSource`, `DimLocation`, `DimDataFlag`, `DimPayoutTier` | Đã có các script tạo và đã tiếp tục triển khai; cần đối soát metadata/UNKNOWN trước Fact |
| `DimContract` | File `09_create_dim_contract.sql` chạy đúng; chưa có file Excel hợp đồng để nạp dữ liệu thật |
| `FactWeatherHourly` | Đã được hướng dẫn thiết kế/script; chưa có xác nhận chạy thành công |
| `FactWeatherDaily` | Chưa tạo/xác nhận |
| `FactPayoutEvent` | Chưa tạo; chờ làm rõ dữ liệu hợp đồng/chi trả |
| `FileLog`, `BatchLog`, `Watermark`, `RejectLog` | Chưa xác nhận đã tạo |
| ETL② Pentaho | Chưa triển khai hoàn chỉnh |
| `J_MAIN.kjb` | Chưa hoàn thiện điều phối ETL① + ETL② |
| 8 View mart và Dashboard | Chưa triển khai |

### Việc cần làm ngay trong cuộc trò chuyện tiếp theo

1. Chạy truy vấn kiểm tra metadata và dòng UNKNOWN của các Dimension đã tạo; không giả định tên cột sentinel nếu chưa xem script thực tế.
2. Đối chiếu thiết kế `FactWeatherHourly` với metadata thực tế, sau đó chạy file `10_create_fact_weather_hourly.sql`.
3. Gửi kết quả Messages/Results hoặc ảnh VS Code để xác nhận PK, FK, unique index và các index phân tích.
4. Sau khi xác nhận Fact giờ, xây `FactWeatherDaily`.
5. Tiếp tục nhóm bảng điều khiển ETL (`FileLog`, `BatchLog`, `Watermark`, `RejectLog`) và ETL②; cần bảo đảm quy trình idempotent, truy vết Batch và xử lý dữ liệu trùng/sửa đổi.

---

# 11. SQL Server / Core – những gì đã tạo, cách tạo và quan hệ giữa các bảng

> Mục này là bản ghi kỹ thuật về phần SQL Server được triển khai sau mục 10. Ưu tiên trạng thái trong mục này khi tiếp tục. Phân biệt rõ **đã xác nhận chạy** với **đã được hướng dẫn/có script nhưng chưa có xác nhận chạy**.

## 11.1. Môi trường SQL Server trên Mac

### Cấu hình đã dùng

- Công cụ thao tác SQL: Visual Studio Code + extension **SQL Server (mssql)** của Microsoft.
- SQL Server chạy trong Docker Desktop.
- Database: `PJICO_DWH`.
- Server kết nối từ VS Code: `localhost,1433`.
- Tài khoản đăng nhập: `sa` (mật khẩu đặt trong `docker/.env`; **không ghi mật khẩu vào Markdown hoặc Git**).
- File cấu hình Docker: `~/Projects/PJICO_DWH/docker/docker-compose.yml`.
- File biến môi trường: `~/Projects/PJICO_DWH/docker/.env`.
- Docker volume trong compose: `pjico_sql_data`, mount vào `/var/opt/mssql` để giữ dữ liệu khi container bị dừng/xóa rồi tạo lại mà không xóa volume.
- Image được hướng dẫn: `mcr.microsoft.com/mssql/server:2022-latest`, `MSSQL_PID=Express`, cổng `1433:1433`.
- Máy Mac đã được nhận diện là Apple Silicon (`arm64`). Compose đã được hướng dẫn thử `platform: linux/amd64`; đây là cách chạy giả lập để thử nghiệm, không nên ghi nhận là nền tảng được Microsoft hỗ trợ chính thức cho SQL Server Linux container. Nếu gặp lỗi kiến trúc hoặc độ ổn định, cần chuyển sang host x86-64/VM tương thích.

### Lệnh quản lý thường dùng

Chạy trong thư mục compose:

```bash
cd ~/Projects/PJICO_DWH/docker

docker compose ps
docker compose start
docker compose stop
docker compose restart
docker logs -f pjico_sqlserver
```

Không chạy `docker compose down -v` nếu chưa chủ động muốn xóa volume/database. `docker compose down` không có `-v` sẽ xóa container/network nhưng giữ named volume.

### Kết nối VS Code

1. Cài/bật extension `SQL Server (mssql)` của Microsoft.
2. Trong dự án PJICO_DWH, tắt Oracle SQL Developer extension ở mức Workspace nếu nó chiếm xử lý file `.sql`; không cần gỡ Oracle Database 19c hay xóa cấu hình Oracle dùng ở dự án khác.
3. Chuyển Language Mode của file sang `SQL`, không phải `PL/SQL`.
4. `MS SQL: Connect` → chọn connection `DWH` → database `PJICO_DWH`.
5. Thanh trạng thái cần thể hiện kết nối `localhost` và database `PJICO_DWH`; worksheet phải được gắn connection trước khi Execute.

### Lỗi đã gặp

- SQL Server không khởi động vì mật khẩu `sa` ngắn hơn 8 ký tự. Đã xử lý bằng cách đổi mật khẩu trong `.env`, sau đó `docker compose down` và `docker compose up -d`; không dùng `-v`.
- VS Code báo `No session associated with the current worksheet`: worksheet chưa gắn SQL Server session. Khắc phục bằng cách chọn `No connection attached` → `DWH`, hoặc `MS SQL: Connect`.
- VS Code nhận file là PL/SQL/Oracle: disable Oracle SQL Developer trong Workspace, enable `SQL Server (mssql)`, Reload Window và đổi Language Mode sang SQL.
- Một số tên cột/biến bị gạch đỏ `invalid` nhưng SQL chạy: có thể là IntelliSense cache/metadata chưa refresh. Dùng `MS SQL: Refresh IntelliSense Cache`, reconnect và kiểm tra database/schema. Nếu SQL Server trả lỗi trong Messages thì đó là lỗi thực thi thật, không được bỏ qua.

## 11.2. Database và schema đã tạo

Database `PJICO_DWH` đã được tạo và xuất hiện trong SQL Server Object Explorer. Lệnh tạo database đã dùng theo kiểu chạy an toàn khi chạy lại:

```sql
IF DB_ID(N'PJICO_DWH') IS NULL
BEGIN
    CREATE DATABASE PJICO_DWH;
END;
```

Trong database `PJICO_DWH`, file `sql/01_create_schemas.sql` tạo ba schema bằng cách kiểm tra `sys.schemas` trước khi `CREATE SCHEMA`:

| Schema | Chức năng | Đối tượng dự kiến |
|---|---|---|
| `core` | Mô hình dữ liệu lõi/star schema | 7 Dimension, 3 Fact |
| `etl` | Điều khiển và truy vết ETL | `FileLog`, `BatchLog`, `Watermark`, `RejectLog` |
| `mart` | Lớp truy cập báo cáo | 8 View nghiệp vụ |

**Đã xác nhận:** ảnh VS Code cho thấy truy vấn `sys.schemas` trả đúng 3 dòng `core`, `etl`, `mart`.

## 11.3. Danh sách file SQL đã tạo hoặc đã được hướng dẫn

Các file dưới đây nằm trong thư mục `~/Projects/PJICO_DWH/sql/`. Số thứ tự là tên file đã dùng trong hướng dẫn; không phải thứ tự chạy mọi file trong một batch duy nhất.

| File | Đối tượng | Cách tạo / nội dung chính | Trạng thái có bằng chứng |
|---|---|---|---|
| `01_create_schemas.sql` | `core`, `etl`, `mart` | Kiểm tra `sys.schemas`; chưa có thì `EXEC('CREATE SCHEMA ...')` | **Đã chạy và xác nhận đủ 3 schema** |
| `02_create_dim_date.sql` | `core.DimDate` | Tạo PK `DateKey`; thêm unknown `19000101`; sinh lịch 2020–2030 và thuộc tính ngày | **Đã chạy và xác nhận 4.019 dòng** |
| `03_create_dim_hour.sql` | `core.DimHour` | Tạo `HourKey`, `HourLabel`, `DayPeriod`; thêm `-1` và các giờ 0–23 | Đã cung cấp script; chưa có ảnh/kết quả xác nhận riêng trong trao đổi |
| `04_create_dim_source.sql` | `core.DimSource` | Tạo mã nguồn OM, METAR, NP; AWC/IEM cùng một `SourceKey` METAR | Đã cung cấp script; chưa có ảnh/kết quả xác nhận riêng |
| `05_create_dim_location.sql` | `core.DimLocation` | Tạo 19 cột, PK identity, các unique/index phục vụ SCD | **Đã chạy; ảnh xác nhận metadata 19 cột** |
| `06_load_dim_location.sql` | Dữ liệu `core.DimLocation` | Sinh tự động bằng `build_dim_location_sql.py` từ CSV/JSON/audit/khoảng cách; insert unknown + 8 phiên bản | **Người dùng xác nhận đã có đủ 9 bản ghi** |
| `07_create_dim_data_flag.sql` | `core.DimDataFlag` | Junk Dimension 3 thuộc tính; unique combination; dòng unknown `-1` | Đã cung cấp script; chưa có xác nhận thực thi riêng |
| `08_create_dim_payout_tier.sql` | `core.DimPayoutTier` | Lưu 3 mức MUA, 3 mức NANG và unknown `-1` | Đã cung cấp script; chưa có xác nhận thực thi riêng |
| `09_create_dim_contract.sql` | `core.DimContract` | Tạo bảng hợp đồng, SCD Type 1/2, PK/unique/filter index và unknown | **Người dùng xác nhận file 09 chạy đúng**; workbook hợp đồng chưa có |
| `10_create_fact_weather_hourly.sql` | `core.FactWeatherHourly` | Đã soạn hướng dẫn DDL, FK, unique grain index và columnstore index | **Mới được hướng dẫn; chưa có xác nhận đã chạy** |

> Lưu ý về trạng thái: `DimHour`, `DimSource`, `DimDataFlag`, `DimPayoutTier` có script trong tiến trình hướng dẫn nhưng chưa có bằng chứng xác nhận riêng từ người dùng trong các tin nhắn hiện tại. Khi tiếp tục nên kiểm tra bằng `sys.tables`, `sys.columns`, `sys.indexes` và số dòng thay vì mặc định chúng đã hoàn tất.

## 11.4. Chi tiết các Dimension: cột chính và cách tạo

### A. `core.DimDate`

**File:** `02_create_dim_date.sql`  
**PK:** `DateKey INT` theo dạng `YYYYMMDD`.

Các cột đã thiết kế:

- `DateKey`, `CalendarDate`.
- `DayOfMonth`, `DayOfWeekNumber`, `DayName`, `WeekOfYear`.
- `MonthNumber`, `MonthName`, `QuarterNumber`, `YearNumber`.
- `YearQuarter`, `YearMonth`.
- `IsWeekend`, `IsHoliday`, `HolidayName`.

Cách tạo: tạo bảng nếu chưa tồn tại; chèn dòng không xác định `DateKey = 19000101`; dùng recursive CTE tạo từng ngày từ `2020-01-01` đến `2030-12-31`; đánh dấu ngày lễ theo logic script hiện tại.

**Đã xác nhận bằng ảnh:** `TotalRows = 4019`, `FirstDate = 2020-01-01`, `LastDate = 2030-12-31`; dòng `19000101` có `CalendarDate = NULL`.

**Quan hệ:** không phụ thuộc Dimension khác. Các Fact tham chiếu `DimDate` bằng các khóa vai trò ngày khác nhau:
- `FactWeatherHourly.DateKey` = ngày quan trắc.
- `FactWeatherHourly.LoadDateKey` = ngày nạp.
- `FactWeatherDaily.DateKey` = ngày tổng hợp.
- `FactPayoutEvent` dùng bốn vai ngày: bắt đầu sự kiện, kết thúc, phát hiện, đóng sự kiện.

### B. `core.DimHour`

**File:** `03_create_dim_hour.sql`  
**PK:** `HourKey INT`.

Các cột: `HourKey`, `HourLabel`, `DayPeriod`.

Cách tạo: dòng `HourKey = -1` là unknown; tạo 24 giờ từ 0 đến 23. Quy ước buổi trong script đã hướng dẫn: 00–05 Đêm, 06–11 Sáng, 12–17 Chiều, 18–23 Tối.

**Quan hệ:** một `DimHour` có thể được nhiều dòng `FactWeatherHourly` tham chiếu qua `HourKey`. `FactWeatherDaily` không cần `DimHour`.

### C. `core.DimSource`

**File:** `04_create_dim_source.sql`  
**PK:** `SourceKey INT`; `SourceCode` có unique constraint.

Các cột: `SourceKey`, `SourceCode`, `SourceName`, `DataNature`, `DataFormat`, `TemporalResolution`, `SpatialResolution`, `HasPrecipitationData`, `UsedForRainConfirmation`.

Cách tạo theo script đã hướng dẫn:
- `-1 / UNKNOWN`: dòng chưa xác định.
- `1 / OM`: Open-Meteo.
- `2 / METAR`: dùng chung cho AWC và IEM vì đây là hai kênh của cùng nguồn METAR.
- `3 / NP`: NASA POWER.

**Quan hệ:** `FactWeatherHourly.SourceKey` và `FactWeatherDaily.SourceKey` tham chiếu `DimSource.SourceKey`. Không nối trực tiếp AWC và IEM thành hai SourceKey riêng.

### D. `core.DimLocation`

**File cấu trúc:** `05_create_dim_location.sql`  
**File nạp dữ liệu:** `06_load_dim_location.sql`  
**Cách sinh file nạp:** `build_dim_location_sql.py`.

Bảng có 19 cột theo cấu trúc đã tạo:

- Khóa/natural key: `LocationKey` (IDENTITY, PK), `LocationCode`.
- Địa điểm: `LocationName`, `Latitude`, `Longitude`.
- Sân bay: `StationIcao`, `DistanceToStationKm`, `IsStationRepresentative`.
- Dữ liệu gốc: `ProvinceNameRaw`.
- Tỉnh hiện tại: `ProvinceCode`, `ProvinceName`, `ProvinceDivisionType`, `Region`.
- Phiên bản danh mục: `ProvinceCatalogVersion`.
- SCD Type 3: `ProvinceCodePrev`, `ProvinceNamePrev`.
- SCD Type 2: `EffectiveDate`, `ExpiryDate`, `IsCurrent`.

Các index được tạo trong script cấu trúc:
- PK trên `LocationKey`.
- Unique index `(LocationCode, EffectiveDate)`.
- Unique filtered index trên `LocationCode` với `IsCurrent = 1` để mỗi địa điểm chỉ có một phiên bản hiện hành.
- Index tra cứu `(ProvinceCatalogVersion, ProvinceCode)`.

Cách tạo dữ liệu:
1. Đọc `locations.csv` (4 điểm N01).
2. Dùng `province_aliases.json` và `check_location_provinces.py` để đối chiếu tên tỉnh gốc với V1.
3. Kiểm tra danh mục V1 có 63 dòng, V2 có 34 dòng; mã không trùng, tên không rỗng.
4. `verify_new_provinces.py` gọi API lấy cây phường/xã cũ `depth=3`, lấy ít nhất 5 mẫu/tỉnh và tra API `from-legacy`; kết quả cuối được báo `Legacy provinces: 4, Passed: 4, Failed: 0`.
5. `calculate_distance.py` tính khoảng cách Haversine đến sân bay neo VVNB và ghi `location_distance.csv`; người dùng báo các điểm đều đạt điều kiện `METAR_Eligible = True`.
6. `build_dim_location_sql.py` xác thực file đầu vào và sinh `06_load_dim_location.sql`.
7. SQL nạp một dòng unknown `LocationKey = -1` và 8 phiên bản địa điểm (4 điểm × V1/V2).

Phiên bản được thiết kế:
- V1: `EffectiveDate = 2020-01-01`, `ExpiryDate = 2025-07-01`, `IsCurrent = 0`.
- V2: `EffectiveDate = 2025-07-01`, `ExpiryDate = 2100-01-01`, `IsCurrent = 1`.
- V2 giữ tỉnh trước sáp nhập trong `ProvinceCodePrev`, `ProvinceNamePrev`.

`2020-01-01` là mốc bắt đầu phiên bản lịch sử do nhóm chọn để bao phủ giai đoạn dữ liệu kho; cần ghi rõ đây là quyết định triển khai, không phải ngày bắt đầu bắt buộc được nêu riêng trong yêu cầu SCD.

**Đã xác nhận:** người dùng báo `DimLocation` có đủ 9 bản ghi: 1 unknown + 8 phiên bản. 4 điểm N01 đều gắn sân bay VVNB.

**Quan hệ:** các Fact thời tiết và Fact chi trả tham chiếu `DimLocation.LocationKey`. Vì `DimLocation` là SCD Type 2, ETL phải lookup `LocationKey` theo `LocationCode` và ngày nghiệp vụ thỏa `EffectiveDate <= ngày < ExpiryDate`; không chỉ lấy dòng `IsCurrent = 1` cho toàn bộ lịch sử.

### E. `core.DimDataFlag`

**File:** `07_create_dim_data_flag.sql`  
**PK:** `DataFlagKey INT IDENTITY`.

Các cột: `DataFlagKey`, `ChannelName`, `MessageType`, `CompletenessLevel`, `FlagDescription`.

Ba thuộc tính kết hợp:
- Kênh: `Định kỳ` / `Lịch sử`.
- Bản tin: `Gốc` / `Sửa - COR`.
- Mức đầy đủ: `Đủ` / `Thiếu một phần`.

Script thêm unique constraint theo ba trường trạng thái và dòng unknown `DataFlagKey = -1`. Không chèn sẵn mọi tổ hợp Cartesian; ETL chỉ thêm các tổ hợp thực sự xuất hiện trong dữ liệu (Junk Dimension).

**Quan hệ:** `FactWeatherHourly.DataFlagKey` tham chiếu `DimDataFlag.DataFlagKey`. Theo grain/thiết kế đã nêu, `FactWeatherDaily` không có `DataFlagKey`.

### F. `core.DimPayoutTier`

**File:** `08_create_dim_payout_tier.sql`  
**PK:** `PayoutTierKey INT` (các key được chỉ định cố định trong script).

Các cột đã thiết kế: `PayoutTierKey`, `ProductCode`, `TierCode`, `TierName`, `ThresholdMetric`, `ThresholdUnit`, `MinThreshold`, `MaxThreshold`, `MinInclusive`, `MaxInclusive`, `PayoutRate`, `Description`.

Các mức trong script bám quy tắc chi trả ở phần nghiệp vụ của đề bài:

| Key | Sản phẩm | Điều kiện | Tỷ lệ |
|---:|---|---|---:|
| -1 | UNKNOWN | Chưa xác định | 0% |
| 1 | MUA | 100 < R <= 150 mm | 20% |
| 2 | MUA | 150 < R <= 200 mm | 40% |
| 3 | MUA | R > 200 mm | 70% |
| 4 | NANG | 3–4 ngày nắng nóng gay gắt liên tiếp | 10% |
| 5 | NANG | 5–6 ngày nắng nóng gay gắt liên tiếp | 25% |
| 6 | NANG | Từ 7 ngày | 50% |

Sự kiện NANG yêu cầu chuỗi ngày liên tiếp có `Tmax >= 37°C`; MUA dùng lượng mưa xác nhận. Quy tắc xác nhận mưa là lấy giá trị nhỏ hơn giữa OM và NP; nếu chỉ một nguồn vượt 100 mm thì đưa vào trạng thái cần thẩm định, không tự động chi trả.

**Quan hệ:** `FactPayoutEvent.PayoutTierKey` tham chiếu `DimPayoutTier.PayoutTierKey`.

**Trạng thái:** đã được cung cấp script; cần truy vấn xác nhận bảng và 7 dòng trước khi dùng trong Fact.

### G. `core.DimContract`

**File:** `09_create_dim_contract.sql`  
**PK:** `ContractKey INT IDENTITY`; natural key `ContractNo`.

Các cột đã thiết kế: `ContractKey`, `ContractNo`, `CustomerName`, `LocationCode`, `ProductCode`, `InsuredAmountVND`, `ContractStartDate`, `ContractEndDate`, `EffectiveDate`, `ExpiryDate`, `IsCurrent`.

Index:
- Unique `(ContractNo, EffectiveDate)` để không có hai phiên bản cùng ngày hiệu lực.
- Unique filtered trên `ContractNo` với `IsCurrent = 1` để một hợp đồng chỉ có một phiên bản hiện hành.
- Index `LocationCode` phục vụ tra cứu địa điểm.

Cách quản lý:
- SCD Type 1: sửa `CustomerName` trên các phiên bản khi chỉ sửa tên/chính tả.
- SCD Type 2: khi thay đổi `InsuredAmountVND` do sửa đổi bổ sung, đóng phiên bản cũ và tạo phiên bản mới theo `NgayCapNhat`.
- Khi nạp Fact chi trả, chọn phiên bản hợp đồng có hiệu lực tại ngày bắt đầu sự kiện: `EffectiveDate <= ngày_sự_kiện < ExpiryDate`.

**Đã xác nhận:** người dùng báo file `09_create_dim_contract.sql` hoạt động đúng. Chưa có workbook hợp đồng trong `staging/hopdong/inbox`; hiện chỉ có thể dùng dòng unknown, chưa có dữ liệu hợp đồng thật để test SCD.

**Quan hệ:** `FactPayoutEvent.ContractKey` sẽ tham chiếu `DimContract.ContractKey`. `DimContract.LocationCode` là natural key địa điểm trong dữ liệu hợp đồng; cần ETL kiểm tra mã này có trong danh mục `DimLocation`. Không tự coi `LocationCode` là FK vật lý nếu chưa tạo constraint tương ứng.

## 11.5. Quan hệ giữa Dimension, Fact và ETL

### Quan hệ vật lý đã có bằng chứng

- Các PK/unique index trong từng Dimension được tạo theo file DDL tương ứng, nhưng chưa có ảnh xác nhận riêng của mọi Dimension.
- `DimLocation` dùng `LocationKey` identity và các index SCD như mô tả ở trên.
- `DimContract` đã chạy script tạo cấu trúc và index theo xác nhận của người dùng.
- Sau các bước kiểm tra tiếp theo, người dùng đã xác nhận các Index của cả ba Fact; `FactWeatherDaily` có đủ 3 FK và `FactPayoutEvent` có đủ 7 FK. Chi tiết bằng chứng và giới hạn xác nhận được cập nhật tại mục 12.

### Quan hệ Star Schema dự kiến theo đề bài

```mermaid
erDiagram
    DimDate ||--o{ FactWeatherHourly : "DateKey - observation date"
    DimDate ||--o{ FactWeatherHourly : "LoadDateKey - load date"
    DimHour ||--o{ FactWeatherHourly : HourKey
    DimLocation ||--o{ FactWeatherHourly : LocationKey
    DimSource ||--o{ FactWeatherHourly : SourceKey
    DimDataFlag ||--o{ FactWeatherHourly : DataFlagKey

    DimDate ||--o{ FactWeatherDaily : DateKey
    DimLocation ||--o{ FactWeatherDaily : LocationKey
    DimSource ||--o{ FactWeatherDaily : SourceKey

    DimDate ||--o{ FactPayoutEvent : EventStartDateKey
    DimDate ||--o{ FactPayoutEvent : EventEndDateKey
    DimDate ||--o{ FactPayoutEvent : DetectedDateKey
    DimDate ||--o{ FactPayoutEvent : ClosedDateKey
    DimContract ||--o{ FactPayoutEvent : ContractKey
    DimLocation ||--o{ FactPayoutEvent : LocationKey
    DimPayoutTier ||--o{ FactPayoutEvent : PayoutTierKey
```

Sơ đồ trên là quan hệ thiết kế cần tạo trong DDL Fact; không có nghĩa toàn bộ FK đã được tạo trong database ở thời điểm ghi tài liệu này.

### Grain và khóa chống trùng của từng Fact

| Fact | Grain | Unique index/khóa grain cần có |
|---|---|---|
| `FactWeatherHourly` | 1 giờ × 1 điểm × 1 nguồn | `(DateKey, HourKey, LocationKey, SourceKey)` |
| `FactWeatherDaily` | 1 ngày × 1 điểm × 1 nguồn | `(DateKey, LocationKey, SourceKey)` |
| `FactPayoutEvent` | 1 sự kiện × 1 hợp đồng; theo bảng grain kiểm thử: `ContractKey + loại sự kiện + EventStartDateKey` | `(ContractKey, EventType, EventStartDateKey)` hoặc cấu trúc tương đương được thống nhất trong DDL |

Các Fact là bảng ở trung tâm star schema. Dimension không nối trực tiếp với nhau để tạo snowflake; các báo cáo drill-across sử dụng `DimDate` và `DimLocation` dùng chung.

### Quan hệ với các bảng điều khiển ETL sẽ tạo trong schema `etl`

| Bảng | Khóa/cột chính theo đề bài | Quan hệ logic dự kiến |
|---|---|---|
| `etl.BatchLog` | `BatchId` (PK), JobName, StartedAt, EndedAt, Status, RowsRead/Inserted/Updated/Skipped/Rejected, ErrorMessage | Một Batch có nhiều file log, dòng Fact và dòng RejectLog |
| `etl.FileLog` | `FileId` (PK), SourceCode, FileName, FileHash, FileSize, WindowFromUtc, WindowToUtc, DownloadedAt, Status, BatchId, RowsRead | `BatchId` liên kết với batch đã xử lý; dùng `FileHash` kiểm tra file trùng |
| `etl.Watermark` | SourceCode, LocationCode, LastDataUtc, LastSuccessBatchId, UpdatedAt | Mốc nạp theo nguồn/địa điểm; `LastSuccessBatchId` liên hệ BatchLog |
| `etl.RejectLog` | BatchId, SourceCode, FileName, RowContent, Reason, LoggedAt | Nhiều dòng lỗi thuộc một Batch |

`BatchId_DD` trong Fact là degenerate dimension (mã lô nằm trực tiếp trên Fact), không cần bảng DimBatch. Sau khi có `etl.BatchLog`, nên tạo FK từ `FactWeatherHourly.BatchId_DD` đến `etl.BatchLog.BatchId` nếu kiểu dữ liệu và quy trình nạp đã thống nhất. Trong script Fact đã được hướng dẫn trước đó, FK BatchLog chưa được thêm vì bảng điều khiển ETL chưa tồn tại.

## 11.6. FactWeatherHourly – script đã được soạn, chưa xác nhận thực thi

**File đã được hướng dẫn:** `10_create_fact_weather_hourly.sql`.

Các cột đã đề xuất:

- PK: `FactWeatherHourlyKey INT IDENTITY`.
- FK dự kiến: `DateKey`, `HourKey`, `LocationKey`, `SourceKey`, `DataFlagKey`, `LoadDateKey`.
- Measures: `Temperature_C`, `Dewpoint_C`, `Humidity_Pct`, `Precip_mm`, `WindSpeed_ms` (nullable để bảo toàn missing values).
- Truy vết: `BatchId_DD`.
- Thời gian: `ObservationUtc`, `UpdatedAt`.

Index đã đưa vào script:
- Unique nonclustered index trên `(DateKey, HourKey, LocationKey, SourceKey)` chống trùng Grain.
- Nonclustered columnstore index trên các cột Dimension key/measure để phục vụ truy vấn phân tích; cần xác nhận edition/khả năng hỗ trợ ở container thực tế và chỉ đánh dấu hoàn tất sau khi lệnh tạo index thành công.

**Trạng thái cập nhật tại mục 12:** người dùng đã gửi kết quả xác nhận `PK_FactWeatherHourly`, `UX_FactWeatherHourly_Grain` và `NCCI_FactWeatherHourly`. Số lượng 6 FK trong script cần được đối chiếu bằng truy vấn `sys.foreign_keys` nếu chưa lưu kết quả riêng. Chưa có xác nhận dữ liệu thời tiết đã được nạp; `COUNT(*) = 0` vẫn bình thường trước ETL②.

## 11.7. Những việc tiếp theo theo đúng dependency

1. **Đối soát tất cả Dimension:** truy vấn `sys.tables`, `sys.columns`, `sys.indexes`; kiểm tra PK, unique constraint/index và dòng unknown (`DateKey=19000101`; các Dim còn lại dùng key `-1`). Đặc biệt xác nhận `DimHour`, `DimSource`, `DimDataFlag`, `DimPayoutTier` đã thực thi và có dòng unknown.
2. **Hoàn thành `FactWeatherHourly`:** rà soát FK target tồn tại, tạo `10_create_fact_weather_hourly.sql`, kiểm tra unique grain index và columnstore index. Chưa nạp dữ liệu thời tiết trước khi ETL② có thể tra dimension keys.
3. **Tạo `FactWeatherDaily`:** tổng hợp từ FactHourly theo `(DateKey, LocationKey, SourceKey)`, có unique grain index; tính `Tmax_C`, `Tmin_C`, `Tavg_C`, `Precip_mm`, `HoursObserved` đúng cách.
4. **Đối chiếu bốn bảng điều khiển ETL** trong schema `etl`: `FileLog`, `BatchLog`, `Watermark`, `RejectLog` đã được hướng dẫn tạo; người dùng báo đã đủ bốn bảng. Cần lưu truy vấn kiểm tra PK/FK/index trước khi dùng trong ETL. Sau khi có `BatchLog`, hoàn thiện quan hệ batch với `FileLog`, `RejectLog`, Watermark và `BatchId_DD` trong Fact.
5. **ETL②:** đọc file inbox, validate/parse JSON/XML/CSV, chuẩn hóa đơn vị và UTC+7, deduplicate/upsert theo grain, tra Dimension keys, ghi Batch/File/Reject log, chỉ di chuyển file sang processed sau khi nạp thành công.
6. **Nhận file hợp đồng khi giảng viên phát:** chép file gốc vào `staging/hopdong/inbox`; nạp DimContract với SCD Type 1/2. Sau đó mới triển khai đầy đủ `FactPayoutEvent`.
7. **Tạo `FactPayoutEvent`:** dùng bốn role-playing DateKey, ContractKey, LocationKey, PayoutTierKey; grain phải ngăn chi trả hai lần cho một sự kiện/hợp đồng.
8. **Tạo 8 View `mart` và Dashboard**; View chỉ đọc từ Core, không tạo bảng vật lý mart mới.
9. **Kiểm thử idempotency và 11 tình huống nghiệm thu** theo đề bài; lưu ảnh trước/sau và kết quả các truy vấn kiểm tra.

## 11.8. Truy vấn kiểm tra trạng thái Core nhanh

Dùng trong VS Code sau khi chọn connection `DWH` và database `PJICO_DWH`:

```sql
USE PJICO_DWH;
GO

-- Tables currently present in core
SELECT
    s.name AS SchemaName,
    t.name AS TableName
FROM sys.tables AS t
JOIN sys.schemas AS s
    ON s.schema_id = t.schema_id
WHERE s.name = 'core'
ORDER BY t.name;

-- Column count for each core table
SELECT
    s.name AS SchemaName,
    t.name AS TableName,
    COUNT(c.column_id) AS ColumnCount
FROM sys.tables AS t
JOIN sys.schemas AS s
    ON s.schema_id = t.schema_id
JOIN sys.columns AS c
    ON c.object_id = t.object_id
WHERE s.name = 'core'
GROUP BY s.name, t.name
ORDER BY t.name;

-- Primary keys and foreign keys currently created
SELECT
    OBJECT_SCHEMA_NAME(k.parent_object_id) AS SchemaName,
    OBJECT_NAME(k.parent_object_id) AS TableName,
    k.name AS ConstraintName,
    k.type_desc AS ConstraintType
FROM sys.key_constraints AS k
WHERE OBJECT_SCHEMA_NAME(k.parent_object_id) = 'core'
ORDER BY TableName, ConstraintType;

SELECT
    OBJECT_SCHEMA_NAME(fk.parent_object_id) AS SchemaName,
    OBJECT_NAME(fk.parent_object_id) AS TableName,
    fk.name AS ForeignKeyName,
    OBJECT_NAME(fk.referenced_object_id) AS ReferencedTable
FROM sys.foreign_keys AS fk
WHERE OBJECT_SCHEMA_NAME(fk.parent_object_id) = 'core'
ORDER BY TableName, ForeignKeyName;
```

> Khi đọc kết quả, chỉ kết luận một bảng đã tạo nếu tên bảng xuất hiện trong `sys.tables`; chỉ kết luận quan hệ FK đã tồn tại nếu xuất hiện trong `sys.foreign_keys`. Một sơ đồ quan hệ dự kiến không thay thế bằng chứng FK thực tế.


---

# 12. Cập nhật tiến độ sau khi tạo Fact và bảng điều khiển ETL – 01/12/2026

> Mục này cập nhật các xác nhận mới nhất từ người dùng. Nếu các dòng ở mục 10–11 còn ghi trạng thái cũ, ưu tiên mục 12. Không suy diễn rằng Pentaho đã kết nối thành công; bước đó mới được hướng dẫn, chưa có ảnh Test Connection hoặc Preview.

## 12.1. `core.FactWeatherHourly` – Index đã xác nhận

Người dùng gửi kết quả kiểm tra:

```text
NCCI_FactWeatherHourly       NONCLUSTERED COLUMNSTORE  0
PK_FactWeatherHourly         CLUSTERED                 1
UX_FactWeatherHourly_Grain   NONCLUSTERED              1
```

Kết luận:
- `PK_FactWeatherHourly`: Primary Key dạng clustered, unique.
- `UX_FactWeatherHourly_Grain`: unique nonclustered index, bảo vệ Grain `(DateKey, HourKey, LocationKey, SourceKey)`.
- `NCCI_FactWeatherHourly`: nonclustered columnstore index, không unique.

**Chưa ghi nhận xác nhận riêng số lượng 6 Foreign Key của FactHourly.** Script `10_create_fact_weather_hourly.sql` được hướng dẫn khai báo FK cho `DateKey`, `HourKey`, `LocationKey`, `SourceKey`, `DataFlagKey`, `LoadDateKey`; cần chạy truy vấn kiểm tra để xác nhận FK thực tế trong database. Chưa có xác nhận dữ liệu weather đã được nạp vào Fact.

## 12.2. `core.FactWeatherDaily` – Index và FK đã xác nhận

Người dùng gửi kết quả:

```text
IX_FactWeatherDaily_Location_Date  NONCLUSTERED  0
PK_FactWeatherDaily                CLUSTERED     1
UX_FactWeatherDaily_Grain          NONCLUSTERED  1
```

Người dùng xác nhận đã đủ **3 Foreign Key**.

Ý nghĩa:
- PK: `FactWeatherDailyKey`.
- FK: `DateKey` → `core.DimDate(DateKey)`.
- FK: `LocationKey` → `core.DimLocation(LocationKey)`.
- FK: `SourceKey` → `core.DimSource(SourceKey)`.
- Unique Grain Index: `(DateKey, LocationKey, SourceKey)`.
- Index tra cứu: `(LocationKey, DateKey)`.

Bảng được tạo theo file `11_create_fact_weather_daily.sql`. Chưa có xác nhận dữ liệu daily được nạp; trước ETL tổng hợp, số dòng 0 là bình thường.

## 12.3. `core.FactPayoutEvent` – Index và FK đã xác nhận

Người dùng gửi kết quả:

```text
IX_FactPayoutEvent_Location_Date  NONCLUSTERED  0
IX_FactPayoutEvent_Status         NONCLUSTERED  0
PK_FactPayoutEvent                CLUSTERED     1
UX_FactPayoutEvent_Grain          NONCLUSTERED  1
```

Người dùng xác nhận đã đủ **7 Foreign Key**.

Quan hệ FK theo script `12_create_fact_payout_event.sql`:
- `EventStartDateKey` → `core.DimDate(DateKey)`.
- `EventEndDateKey` → `core.DimDate(DateKey)`.
- `DetectedDateKey` → `core.DimDate(DateKey)`.
- `ClosedDateKey` → `core.DimDate(DateKey)`.
- `ContractKey` → `core.DimContract(ContractKey)`.
- `LocationKey` → `core.DimLocation(LocationKey)`.
- `PayoutTierKey` → `core.DimPayoutTier(PayoutTierKey)`.

Unique Grain Index theo script: `(ContractKey, EventType, EventStartDateKey)`. Hai index truy vấn: `(LocationKey, EventStartDateKey)` và `(Status)`.

Chưa có dữ liệu sự kiện chi trả thật vì file Excel hợp đồng chưa có; `FactPayoutEvent` mới là cấu trúc, chưa kiểm thử được nghiệp vụ chi trả end-to-end.

## 12.4. Bốn bảng điều khiển ETL trong schema `etl`

Sau khi được hướng dẫn tạo bằng file `13_create_etl_control_tables.sql`, người dùng báo đã đủ bốn bảng và yêu cầu tiếp tục. Ghi nhận trạng thái là **người dùng báo đã tạo đủ 4 bảng**; cần đối chiếu metadata một lần nữa nếu chưa lưu ảnh kết quả kiểm tra.

| Bảng | PK | Quan hệ FK được định nghĩa trong script | Vai trò |
|---|---|---|---|
| `etl.BatchLog` | `BatchId` | Không có FK | Ghi nhận từng lần chạy ETL |
| `etl.FileLog` | `FileId` | `BatchId` → `etl.BatchLog(BatchId)` | Theo dõi tệp và SHA-1 theo nguồn |
| `etl.Watermark` | `(SourceCode, LocationCode)` | `LastSuccessBatchId` → `etl.BatchLog(BatchId)` | Lưu mốc dữ liệu mới nhất đã nạp thành công |
| `etl.RejectLog` | `RejectId` | `BatchId` → `etl.BatchLog(BatchId)` | Lưu dòng lỗi và lý do reject |

Các index được định nghĩa trong script:
- `etl.FileLog`: unique constraint `(SourceCode, FileHash)` và index `(SourceCode, Status)`.
- `etl.BatchLog`: index `(JobName, StartedAt DESC)`.
- `etl.RejectLog`: index `(BatchId)`.

Trạng thái dòng dữ liệu ban đầu dự kiến 0 ở cả bốn bảng vì chưa bắt đầu chạy ETL②; đây là trạng thái bình thường của schema mới. Chưa ghi nhận các Batch/File/Reject/Watermark thực tế được tạo bởi Pentaho.

## 12.5. Các file SQL đã triển khai theo thứ tự hiện tại

```text
sql/
├── 01_create_schemas.sql
├── 02_create_dim_date.sql
├── 03_create_dim_hour.sql
├── 04_create_dim_source.sql
├── 05_create_dim_location.sql
├── 06_load_dim_location.sql
├── 07_create_dim_data_flag.sql
├── 08_create_dim_payout_tier.sql
├── 09_create_dim_contract.sql
├── 10_create_fact_weather_hourly.sql
├── 11_create_fact_weather_daily.sql
├── 12_create_fact_payout_event.sql
└── 13_create_etl_control_tables.sql
```

Đây là thứ tự tên file đã dùng trong hướng dẫn; khi thực thi lại toàn bộ database cần chú ý dependency và script có kiểm tra `IF OBJECT_ID`/`IF NOT EXISTS`. Không chạy file nạp `06_load_dim_location.sql` nếu chưa xác nhận cấu trúc/đầu vào mapping hiện hành.

## 12.6. Trạng thái Pentaho ↔ SQL Server

Các thông tin kết nối đã được hướng dẫn nhưng **chưa có bằng chứng người dùng đã Test thành công**:
- Spoon/Pentaho PDI 9.4 trên macOS.
- Database Connection Name dự kiến: `PJICO_DWH`.
- Database type: MS SQL Server, access Native (JDBC).
- Host `localhost`, port `1433`, database `PJICO_DWH`.
- User `sa`, password lấy từ `.env` (không ghi mật khẩu vào tài liệu).
- JDBC properties đã hướng dẫn: `encrypt=true`, `trustServerCertificate=true`.
- JDBC driver phải có trong thư mục `data-integration/lib`; sau khi thêm driver cần đóng/mở lại Spoon.
- Nếu Spoon chạy trực tiếp trên Mac host, dùng `localhost:1433` do Docker publish port. Không dùng tên container làm host từ ứng dụng chạy trên host.

Transformation kiểm tra kết nối đã được hướng dẫn:
- `03_pentaho/Transformations/T_TEST_PJICO_DWH.ktr`.
- Step `Table Input`, connection `PJICO_DWH`.
- Query đọc `DB_NAME()`, `@@SERVERNAME`, số dòng `DimDate`, các Fact và `etl.BatchLog`.

**Trạng thái hiện tại:** chưa có ảnh hoặc thông báo kết quả Test Connection/Preview. Không đánh dấu Pentaho đã kết nối thành công cho đến khi người dùng cung cấp kết quả.

## 12.7. Cập nhật bảng trạng thái thực tế

| Hạng mục | Trạng thái theo xác nhận mới nhất |
|---|---|
| Database `PJICO_DWH`, schema `core`/`etl`/`mart` | Đã tạo và kết nối từ VS Code MSSQL |
| `DimDate` | Đã xác nhận 4.019 dòng |
| `DimLocation` | Đã xác nhận 9 dòng (1 unknown + 8 SCD versions) |
| `DimContract` | File 09 chạy đúng; chưa có Excel hợp đồng |
| `DimHour`, `DimSource`, `DimDataFlag`, `DimPayoutTier` | Có script tạo; cần kiểm tra trực tiếp số dòng/unknown nếu chưa lưu kết quả riêng |
| `FactWeatherHourly` | Index PK/unique grain/columnstore đã xác nhận; 6 FK cần đối chiếu riêng |
| `FactWeatherDaily` | Đã xác nhận 3 FK và các Index |
| `FactPayoutEvent` | Đã xác nhận 7 FK và các Index |
| `FileLog`, `BatchLog`, `Watermark`, `RejectLog` | Người dùng báo đã tạo đủ; cần lưu/đối chiếu kết quả metadata nếu chưa làm |
| Pentaho Database Connection đến SQL Server | Đã hướng dẫn, chưa có kết quả Test |
| `T_TEST_PJICO_DWH.ktr` Preview | Đã hướng dẫn, chưa có kết quả Preview |
| ETL② nạp dữ liệu thời tiết vào Fact | Chưa triển khai/kiểm thử thành công |
| `J_MAIN.kjb`, 8 View mart và Dashboard | Chưa hoàn thành |

## 12.8. Việc tiếp theo ngay sau khi mở lại dự án

1. Chạy truy vấn xác nhận 6 FK của `FactWeatherHourly`.
2. Chạy truy vấn xác nhận 4 bảng `etl`, PK/FK/index thực tế và số dòng.
3. Cấu hình Pentaho Database Connection `PJICO_DWH` tới `localhost:1433`; test connection.
4. Tạo `T_TEST_PJICO_DWH.ktr`, dùng `Table Input` đọc từ Core và `etl`; chạy Preview, xác nhận `DimDateRows = 4019`.
5. Nếu kết nối thành công, kiểm tra/bổ sung Dimension thực tế (đặc biệt `DimHour`, `DimSource`, `DimDataFlag`, `DimPayoutTier`) và xác nhận đủ unknown member trước khi nạp Fact.
6. Bắt đầu ETL② cho thời tiết theo nguồn; thực hiện idempotency, FileLog/SHA-1, BatchLog, Watermark, RejectLog, upsert Fact và chỉ chuyển file sang `processed` khi nạp thành công.
7. Nhận Excel hợp đồng khi giảng viên phát, sau đó nạp dữ liệu thật vào `DimContract` và kiểm thử `FactPayoutEvent`.
8. Cuối cùng tạo 8 View `mart`, dashboard và kiểm thử các tình huống nghiệm thu.

---

# 13. Cập nhật tiến độ ETL② Open-Meteo, BatchLog và SHA-1 – 02/12/2026

> Mục này bổ sung trạng thái mới nhất do người dùng trực tiếp xác nhận trong phiên làm việc ngày 01–02/12/2026. Khi nội dung cũ trong mục 12 khác với mục 13, ưu tiên mục 13. Phần ETL OM hiện vẫn đang ở giai đoạn chuẩn bị/kiểm tra; **chưa có bằng chứng người dùng đã nạp dữ liệu thời tiết thành công vào `core.FactWeatherHourly`**.

## 13.1. Pentaho kết nối SQL Server và BatchLog đã được kiểm thử thực tế

Pentaho Data Integration/Spoon đang dùng:

- Phiên bản log: `9.4.0.0-343`.
- Database connection: `PJICO_DWH`.
- Database đích: `PJICO_DWH`.
- Hệ điều hành: macOS.

### `etl.BatchLog`

Người dùng xác nhận `BatchId` là `INT IDENTITY` (`is_identity = 1`) và là Primary Key:

```text
PK_BatchLog | IsPrimaryKey=1 | IsUnique=1 | BatchId | KeyOrder=1
```

Metadata cột đã được gửi:

| Column | Type | Nullable | Identity |
|---|---|---:|---:|
| `BatchId` | int | 0 | 1 |
| `JobName` | nvarchar | 0 | 0 |
| `StartedAt` | datetime2 | 0 | 0 |
| `EndedAt` | datetime2 | 1 | 0 |
| `Status` | varchar | 0 | 0 |
| `RowsRead` | int | 0 | 0 |
| `RowsInserted` | int | 0 | 0 |
| `RowsUpdated` | int | 0 | 0 |
| `RowsSkipped` | int | 0 | 0 |
| `RowsRejected` | int | 0 | 0 |
| `ErrorMessage` | nvarchar | 1 | 0 |

Đã tạo và sử dụng các thành phần:
- `T_START_BATCH.ktr`: lấy thời gian bắt đầu, chuẩn bị `JobName`, `Status=RUNNING`, các bộ đếm ban đầu bằng 0, INSERT vào `etl.BatchLog` và nhận khóa IDENTITY.
- `SET_BATCH_ID`: lấy trường `BatchId` đầu ra và đặt biến `BATCH_ID` ở scope hợp lệ trong Parent Job.
- `T_END_BATCH_SUCCESS.ktr`: cập nhật batch sang `SUCCESS`.
- `T_END_BATCH_FAILED.ktr`: nhánh cập nhật `FAILED` đã được hướng dẫn cấu hình; cần kiểm thử riêng nếu chưa có log xác nhận.
- `J_TEST_BATCH.kjb`: Job kiểm thử riêng cho vòng đời batch.
- `J_LOAD_OM_HOURLY.kjb`: Job điều phối chính đã được tạo, có các nhánh từ `T_LOAD_OM_HOURLY` đến SUCCESS/FAILED; nhánh FAILED đi tiếp tới `Abort Job` bằng hop `Unconditional`.

Lỗi ánh xạ đã gặp và cách sửa:
- `INSERT_BATCH_LOG` từng báo `Invalid column name 'BatchStatus'`.
- Nguyên nhân: trường stream `BatchStatus` bị dùng nhầm làm tên cột SQL đích.
- Mapping đúng là `Table field = Status`, `Stream field = BatchStatus`; không Insert `BatchId` vì SQL Server tự sinh IDENTITY.

Lỗi thời gian đã gặp và cách sửa:
- `CK_BatchLog_EndTime` yêu cầu `EndedAt IS NULL OR EndedAt >= StartedAt`.
- `StartedAt` ban đầu lấy system time từ Mac (UTC+7), còn `EndedAt` dùng `SYSUTCDATETIME()` (UTC), gây `EndedAt < StartedAt`.
- Đã chuyển `GET_BATCH_TIME` sang Table Input đọc từ SQL Server:
  ```sql
  SELECT CAST(SYSUTCDATETIME() AS DATETIME2(6)) AS StartedAt;
  ```
- Các câu UPDATE kết thúc batch tiếp tục dùng `SYSUTCDATETIME()` để hai mốc đều UTC.
- Bản ghi test BatchId 1 đã được xử lý FAILED do test thời gian không đồng nhất; không xóa vật lý lịch sử batch.

Kết quả kiểm thử người dùng gửi:

```text
3  T_LOAD_OM_HOURLY  2026-12-01 17:13:26  2026-12-01 17:13:26  SUCCESS  0
4  T_LOAD_OM_HOURLY  SUCCESS  2026-12-01 17:30:54  2026-12-01 17:31:01
```

Ngoài ra, người dùng xác nhận log `DEBUG_BATCH_FINAL` đã hiển thị số `BatchId_DD` đúng. Do đó việc truyền `${BATCH_ID}` từ Job cha vào `T_LOAD_OM_HOURLY.ktr` và bổ sung `BatchId_DD` vào luồng đã được kiểm chứng trong ngữ cảnh chạy Job. Preview riêng Transformation có thể không nhận biến Parent Job; nên kiểm tra biến qua Job cha.

**Giới hạn:** BatchLog lifecycle được kiểm thử thành công, nhưng số dòng thời tiết chưa được nạp; `RowsRead/RowsInserted/RowsUpdated/RowsSkipped/RowsRejected` của bài test vẫn bằng 0. Không coi Batch SUCCESS của bài test rỗng là bằng chứng Fact đã nạp thành công.

## 13.2. Transformation `T_LOAD_OM_HOURLY.ktr` – các bước đã hoàn thành

Luồng hiện tại được phát triển theo thứ tự:

```text
JSON_INPUT_OM
  → NORMALIZE_OM
  → DIMFLAG_LOOKUP_UPDATE
  → DB_LOOKUP_SOURCE
  → DB_LOOKUP_LOCATION
  → GET_BATCH_ID
  → PREPARE_FACT_DEFAULTS / bổ sung metadata nạp
  → STREAM_LOOKUP_LOAD_META
  → PREPARE_FACT_OM
  → FILTER_VALID_OM
  → SORT_OM_GRAIN
  → UNIQUE_OM_GRAIN
  → DB_LOOKUP_EXISTING_FACT
  → DB_LOOKUP_EXISTING_FLAG
  → PREPARE_UPSERT_OM
```

Các trạng thái đã được người dùng xác nhận qua Preview/Logging:

### `JSON_INPUT_OM`

- Đã xử lý lỗi chuyển đổi `Humidity_Pct` từ chuỗi `[...]` sang Number.
- Các trường JSON giờ được Preview đúng kiểu: `ObservationTimeText` là String; nhiệt độ, độ ẩm, lượng mưa và tốc độ gió là Number.
- File OM lịch sử mẫu đã được dùng để kiểm tra:
  ```text
  om_N01-01_20210101_20211231_...
  ```
- Không đánh dấu mọi file OM trong inbox đã được kiểm tra; mới có file mẫu xác nhận.

### `NORMALIZE_OM`

Đã Preview và người dùng xác nhận các điều kiện normalize đạt:
- Phân tích thời gian nguồn ISO.
- `DateKey` và `HourKey` tính theo giờ Việt Nam UTC+7.
- `WindSpeed_kmh` đổi sang `WindSpeed_ms` bằng cách chia 3.6.
- Trích `LocationCode` từ tên file.
- Gán `SourceCode=OM`, `ChannelName=Lịch sử`, `MessageType=Gốc`, `CompletenessLevel=Đủ` cho mẫu hiện tại.
- Bổ sung `ObservationDateVN` phục vụ lookup SCD Type 2.

**Vấn đề UTC còn mở:** Preview của Pentaho hiển thị `ObservationUtc` là `2021/01/01 07:00` trong khi JSON gốc là `2021-01-01T00:00`. Đây có thể là cách Java Date/Spoon hiển thị theo timezone máy, nhưng chưa có phép thử ghi xuống SQL Server `DATETIME2` và đọc ngược để xác minh. Không tự ý cộng/trừ thêm 7 giờ cho `ObservationUtc` trước khi kiểm tra persistence.

### Lookup Dimension

- `DIMFLAG_LOOKUP_UPDATE`: đã thêm tổ hợp `ChannelName=Lịch sử`, `MessageType=Gốc`, `CompletenessLevel=Đủ`; nhận `DataFlagKey=1`.
- `DB_LOOKUP_SOURCE`: lookup `SourceCode=OM` trả `SourceKey=1`.
- `DB_LOOKUP_LOCATION`: lookup theo `LocationCode`, `EffectiveDate <= ObservationDateVN`, `ExpiryDate > ObservationDateVN`; mẫu N01-01 năm 2021 trả `LocationKey=1` (phiên bản V1).
- `GET_BATCH_ID`: đã xác nhận log chạy từ Job cha hiển thị số BatchId đúng.

### `PREPARE_FACT_OM`

- Đã sửa lỗi `Field 'Integer' is specified twice`: nguyên nhân là nhập kiểu dữ liệu vào nhầm tab `Select & Alter` như tên trường. Cách sửa: `Select & Alter` chỉ chọn field name; kiểu dữ liệu khai báo ở tab `Meta-data`.
- Preview sau sửa đạt 14 cột Fact và bổ sung `ChannelName` làm trường phụ cho logic nguồn.
- Trường Measures đầu vào đã có ví dụ: nhiệt độ 7.6, độ ẩm 51, mưa 0, gió 3.1667 m/s; `Dewpoint_C` đang NULL vì JSON Input mẫu không có trường dewpoint được đưa vào luồng.
- `LoadDateKey` mẫu là `20261202`.
- `BatchId_DD` từng hiển thị NULL trong Preview độc lập, nhưng người dùng sau đó xác nhận Logging khi chạy trong Job cha đã trả số đúng. Trạng thái truyền BatchId là PASS trong runtime Job.

### Validate và deduplicate trong batch

- `FILTER_VALID_OM`: đã được tạo theo điều kiện khóa bắt buộc/timestamp; các Measure được phép NULL.
- `SORT_OM_GRAIN`: đã được tạo, sort theo `DateKey`, `HourKey`, `LocationKey`, `SourceKey`.
- `UNIQUE_OM_GRAIN`: người dùng xác nhận Preview đúng mong đợi.
- Câu truy vấn kiểm tra Fact trước đó trả về Fact chưa nạp và không có grain trùng.

### Lookup Fact hiện tại và phân loại hành động

- `DB_LOOKUP_EXISTING_FACT`: ban đầu cấu hình sai kiểu `ExistingFactKey` và `ExistingDataFlagKey` là Date; đã sửa thành Integer. Default chữ `NULL` ở Measure đã được bỏ để trả NULL thật khi lookup không tìm thấy.
- `ChannelName` đã được giữ trong `PREPARE_FACT_OM`.
- `DB_LOOKUP_EXISTING_FLAG` và `PREPARE_UPSERT_OM` đã được hướng dẫn cấu hình.
- Preview người dùng gửi cho một dòng có:
  ```text
  DateKey=20210101
  HourKey=7
  LocationKey=1
  SourceKey=1
  DataFlagKey=1
  LoadDateKey=20261202
  Temperature_C=7.60
  Dewpoint_C=NULL
  Humidity_Pct=51.00
  Precip_mm=0.000
  WindSpeed_ms=3.1666666667
  ExistingFactKey=-1
  ExistingDataFlagKey=-1
  ExistingChannelName=Không xác định
  Action=INSERT
  Final_Temperature_C=7.6
  Final_Dewpoint_C=NULL
  Final_Humidity_Pct=51
  Final_Precip_mm=0
  Final_WindSpeed_ms=3.1666666667
  ```
- `DEBUG_BATCH_FINAL` Logging đã xác nhận `BatchId_DD` có số đúng trong runtime Job.
- Người dùng báo đã tạo xong `SKIP_OM`.
- Các bước/ánh xạ `FILTER_ACTION_INSERT`, `INSERT_NEW_FACT`, `FILTER_ACTION_UPDATE`, `UPDATE_EXISTING_FACT` đã được hướng dẫn; chưa có ảnh/log chứng minh Insert/Update thật đã chạy thành công. Không đánh dấu Fact load hoàn thành.

## 13.3. `etl.FileLog` – metadata, unique và FK

Metadata ban đầu người dùng gửi cho FileLog:

| Column | SQL type | Ghi chú |
|---|---|---|
| `FileId` | bigint | `IDENTITY`, NOT NULL |
| `SourceCode` | varchar(10) | NOT NULL |
| `FileName` | nvarchar(260) | NOT NULL (`max_length=520` bytes) |
| `FileHash` | char(40) | NOT NULL, SHA-1 hex |
| `FileSize` | bigint | NOT NULL |
| `WindowFromUtc` | datetime2(6) | NULL |
| `WindowToUtc` | datetime2(6) | NULL |
| `DownloadedAt` | datetime2(6) | NOT NULL, default `SYSUTCDATETIME()` |
| `Status` | varchar(10) | NOT NULL, default `NEW` |

Index người dùng xác nhận:

```text
PK_FileLog                 PRIMARY KEY UNIQUE (FileId)
UQ_FileLog_Source_Hash     UNIQUE (SourceCode, FileHash)
```

Cột `BatchId` đã được bổ sung đủ để tạo FK. Người dùng chạy truy vấn và xác nhận:

```text
FK_FileLog_BatchLog  FileLog  BatchId  BatchLog  BatchId  is_disabled=0  is_not_trusted=0
```

Kết luận: `FK_FileLog_BatchLog` đang bật và trusted.

`RowsRead INT NOT NULL DEFAULT 0` cũng đã được đề xuất bổ sung cùng `BatchId`; cần kiểm tra metadata lần cuối để xác nhận cột RowsRead đã có trong database thực tế. Không tự suy luận chỉ từ việc FK được tạo.

## 13.4. Kiểm thử SHA-1 trên file OM thực tế

Người dùng đã Preview được `GET_OM_FILES` và `CALCULATE_FILE_SHA1` với một file thực tế:

```text
/Users/dgvihng/Downloads/staging/om/inbox/om_N01-01_20210101_20211231_20261129T1524.json
```

Kết quả:

```text
short_filename:
om_N01-01_20210101_20211231_20261129T1524.json

size: 319582 bytes
extension: json
exists: Y
isreadable: Y
iswriteable: Y
FileHash: 8196d908668b31e11dcaba5877f01432a8c961be
```

Hash có 40 ký tự hexadecimal, đúng định dạng SHA-1. Đây là bằng chứng phép tính SHA-1 của file mẫu thành công.

Transformation chống trùng file đang được xây dựng theo tên được hướng dẫn:

```text
T_CHECK_FILE_DUPLICATE.ktr
```

Các bước đã có kết quả Preview:
- `GET_OM_FILES`: liệt kê file trong `om/inbox`.
- `CALCULATE_FILE_SHA1`: trả FileHash thực tế ở trên.

Các bước được hướng dẫn tiếp theo nhưng chưa có kết quả người dùng xác nhận hoàn thành:
- `ADD_FILE_METADATA`: tạo SourceCode, FileName, FileSize, WindowFromUtc, WindowToUtc.
- `LOOKUP_FILELOG`: lookup theo `SourceCode + FileHash`, trả `ExistingFileId`, `ExistingFileStatus`.
- Phân nhánh NEW/DUPLICATE.
- Insert FileLog cho file NEW, ghi nhận duplicate và di chuyển file.
- Tích hợp kiểm tra file vào Job `J_LOAD_OM_HOURLY.kjb`.

Lưu ý quan trọng: `UQ_FileLog_Source_Hash` ngăn tạo thêm FileLog row cùng SourceCode + FileHash. Khi file trùng, không được INSERT duplicate row có cùng hash vào FileLog; phải cập nhật trạng thái/metadata theo thiết kế hợp lệ hoặc ghi nhận duplicate riêng mà vẫn tôn trọng unique constraint, sau đó chuyển file vật lý sang `om/duplicate`.

## 13.5. Trạng thái tổng hợp cập nhật đến 02/12/2026

| Hạng mục | Trạng thái mới nhất |
|---|---|
| SQL Server `PJICO_DWH` và Pentaho connection | Đã hoạt động, có Preview/Job chạy thực tế |
| Dimensions và Fact schema | Đã tạo; FactWeatherHourly vẫn chưa nạp dữ liệu |
| `etl.BatchLog` IDENTITY + PK | Đã xác nhận |
| `T_START_BATCH` | Đã Insert BatchLog và trả BatchId trong test |
| `T_END_BATCH_SUCCESS` | Đã cập nhật SUCCESS thành công trong test |
| `T_END_BATCH_FAILED` / Abort branch | Đã cấu hình theo hướng dẫn; cần test nhánh lỗi thực tế |
| `J_LOAD_OM_HOURLY.kjb` | Đã tạo và có luồng điều phối/nhánh success/failure |
| `GET_BATCH_ID` | Runtime Logging trả BatchId đúng |
| `PREPARE_FACT_OM` | Preview đúng các cột, có ChannelName |
| `FILTER_VALID_OM`, `SORT_OM_GRAIN`, `UNIQUE_OM_GRAIN` | Đã tạo; Preview Unique Rows đúng mong đợi |
| `DB_LOOKUP_EXISTING_FACT` | Đã sửa kiểu Integer và default NULL; người dùng xác nhận Lookup thành công |
| `PREPARE_UPSERT_OM` | Preview mẫu `Action=INSERT` đúng khi Fact chưa có grain |
| `SKIP_OM` | Người dùng báo đã tạo xong |
| INSERT/UPDATE vào Fact | Chưa có bằng chứng chạy thành công |
| `FileLog` PK + UQ | Đã xác nhận |
| `FileLog.BatchId` → `BatchLog.BatchId` FK | Đã tạo, enabled và trusted |
| `FileLog.RowsRead` | Cần xác minh metadata cuối cùng |
| `GET_OM_FILES` + SHA-1 | Đã Preview thành công với một file OM lịch sử |
| `ADD_FILE_METADATA`, `LOOKUP_FILELOG`, nhánh NEW/DUPLICATE | Đang triển khai, chưa xác nhận hoàn tất |
| File SHA-1 → FileLog → duplicate/processed | Chưa tích hợp end-to-end |
| Watermark, transaction/recovery, FileLog/RejectLog stats | Chưa hoàn thiện end-to-end |
| FactWeatherDaily, 8 mart Views, Dashboard | Chưa hoàn thành |

## 13.6. Bước tiếp theo khi tiếp tục

1. Hoàn thiện và Preview `ADD_FILE_METADATA`:
   - `SourceCode = OM`.
   - `FileName = short_filename`.
   - `FileSize = size`.
   - Parse `WindowFromUtc`, `WindowToUtc` từ hai mốc ngày trong tên file; giữ thời gian UTC.
   - Giữ nguyên `FileHash` SHA-1.
2. Tạo `LOOKUP_FILELOG` tra theo hai khóa `SourceCode` và `FileHash`, trả `ExistingFileId` (Integer, default -1) và `ExistingFileStatus` (String, default `NOT_FOUND`). Kiểm tra cả trường hợp row đã tồn tại nhưng Status là NEW/ERROR; không chỉ kiểm tra riêng `LOADED`.
3. Thiết kế đường NEW và DUPLICATE nhưng bảo đảm `UQ_FileLog_Source_Hash` không bị vi phạm. File NEW được ghi FileLog với BatchId hiện tại, Status NEW; sau khi ETL Fact hoàn tất mới đổi LOADED. File duplicate không nạp lại và phải được chuyển vào `om/duplicate`.
4. Xác minh `RowsRead` trong `etl.FileLog`; nếu chưa tồn tại thì bổ sung đúng kiểu và default 0. Xác nhận metadata 11 cột của FileLog.
5. Kiểm tra `ObservationUtc` bằng phép thử ghi một timestamp mẫu vào bảng thử `DATETIME2(6)`, đọc ngược bằng SQL Server để xác minh không bị cộng lệch 7 giờ.
6. Hoàn thiện mapping INSERT/UPDATE/SKIP. Với grain `(DateKey, HourKey, LocationKey, SourceKey)`, thực hiện INSERT khi chưa có; UPDATE khi có khác biệt; SKIP khi không thay đổi. Không ghi đè giá trị có số bằng NULL. Dòng lịch sử gặp dòng định kỳ phải SKIP; chỉ COR được ưu tiên ghi đè bản tin gốc theo rule của đề.
7. Chạy thử một tập file nhỏ hoặc số dòng giới hạn. Xác minh số dòng insert/update/skip, BatchLog counters, FileLog Status, FK và Unique Grain. Chưa chạy toàn bộ năm lịch sử khi SHA-1 và UTC chưa được xác nhận end-to-end.
8. Sau khi batch thành công mới di chuyển file sang `processed` và cập nhật Watermark. Nếu lỗi giữa chừng, BatchLog FAILED, file vẫn ở inbox, Watermark không đổi.
9. Kiểm thử TC01 chạy lại không đổi fingerprint; TC02 file trùng hash phải vào duplicate và Core không đổi; tiếp tục TC04/TC05/TC07/TC08 theo đề.

# 14. Cập nhật tiến độ FileLog, SHA-1 và đọc JSON bằng đường dẫn động – 02/12/2026

> Phần này nối tiếp mục 13. Chỉ đánh dấu PASS khi có kết quả SQL, Step Metrics, Preview hoặc log do người dùng gửi. Việc đọc được JSON bằng đường dẫn động chưa đồng nghĩa đã ghi Fact thành công.

## 14.1. FileLog – khóa và quan hệ đã xác nhận

Người dùng đã xác nhận các index của `etl.FileLog`:

```text
PK_FileLog                 UNIQUE PRIMARY KEY (FileId)
UQ_FileLog_Source_Hash     UNIQUE (SourceCode, FileHash)
```

Thứ tự khóa của `UQ_FileLog_Source_Hash`:

```text
1. SourceCode
2. FileHash
```

Đã bổ sung `BatchId` và `RowsRead` vào `etl.FileLog`. Foreign Key được tạo và kết quả kiểm tra người dùng gửi:

```text
FK_FileLog_BatchLog
Child:      etl.FileLog.BatchId
Parent:     etl.BatchLog.BatchId
is_disabled = 0
is_not_trusted = 0
```

Kết luận: FK đang bật và được SQL Server tin cậy (trusted). Không tạo lại PK, Unique Index hoặc FK này.

## 14.2. Kiểm thử Job cha J_TEST_FILELOG

Đã tạo và chạy Job kiểm thử riêng `J_TEST_FILELOG.kjb`, có mục đích:

1. Chạy `T_START_BATCH.ktr` để tạo BatchLog và sinh `BATCH_ID`.
2. Gọi `T_CHECK_FILE_DUPLICATE.ktr` và truyền `${BATCH_ID}` qua tab Parameters của Transformation Job Entry.
3. Đối với FileLog row đã tồn tại ở trạng thái `NEW`, đi theo nhánh retry và cập nhật BatchId; không INSERT FileLog row thứ hai.
4. Gọi `T_END_BATCH_SUCCESS.ktr` nếu Transformation kiểm tra file thành công.

Kết quả SQL người dùng gửi:

```text
BatchId  JobName          Status   StartedAt              EndedAt
7        J_TEST_FILELOG   SUCCESS  2026-12-02 09:26:15    2026-12-02 09:26:15
```

FileLog sau kiểm thử:

```text
FileId  SourceCode  FileName                                               FileHash                                  Status  BatchId  RowsRead
1       OM          om_N01-01_20210101_20211231_20261129T1524.json          8196d908668b31e11dcaba5877f01432a8c961be NEW     7        0
```

Kết luận:
- Job cha đã chạy SUCCESS.
- FileLog row `FileId=1` vẫn giữ `Status=NEW`, đã được gắn `BatchId=7`.
- `RowsRead=0` là hợp lý ở bước đăng ký/kiểm tra file; chưa có bằng chứng file đã nạp vào Fact.
- Việc truyền `BATCH_ID` đã được xác nhận bằng Logging runtime của `DEBUG_BATCH_FINAL`. Preview độc lập của Transformation có thể không có biến từ Job cha; dùng Job cha để kiểm thử biến.

## 14.3. File mẫu OM đã được SHA-1

File được kiểm tra:

```text
/Users/dgvihng/Downloads/staging/om/inbox/om_N01-01_20210101_20211231_20261129T1524.json
```

Kết quả `GET_OM_FILES` và `CALCULATE_FILE_SHA1`:

```text
short_filename = om_N01-01_20210101_20211231_20261129T1524.json
size           = 319582 bytes
exists          = Y
isreadable      = Y
iswriteable     = Y
extension       = json
FileHash        = 8196d908668b31e11dcaba5877f01432a8c961be
```

SHA-1 có 40 ký tự hexadecimal. Đây là bằng chứng tính hash thành công cho file mẫu.

## 14.4. LOOKUP_FILELOG và nhánh retry

Preview `LOOKUP_FILELOG` trước khi đăng ký file trả về:

```text
SourceCode         = OM
FileSize           = 319582
WindowFromUtc      = ngày 2021-01-01
WindowToUtc        = ngày 2021-12-31
ExistingFileId     = -1
ExistingFileStatus = NOT_FOUND
```

Đây là kết quả NEW tại thời điểm lookup đầu tiên.

Sau khi FileLog row được tạo/đã tồn tại, lookup những lần tiếp theo sẽ tìm thấy `FileId=1`. Có thời điểm Step Metrics cho thấy row `Status=NEW` bị đi nhầm vào `LOG_DUPLICATE_FILE`. Đã chỉnh hướng dẫn phân nhánh theo status để không xem mọi file có `ExistingFileId != -1` là duplicate:

- `LOADED` hoặc `DUPLICATE`: nhánh xử lý file trùng.
- `NEW` hoặc `ERROR`: nhánh retry/tiếp tục xử lý; không INSERT FileLog row lần nữa.

Kiểm thử `J_TEST_FILELOG` sau đó cho thấy `FileId=1` được cập nhật `BatchId=7` và giữ `Status=NEW`, xác nhận nhánh retry cho bản ghi NEW đã hoạt động trong lần test này.

## 14.5. Lỗi chuyển đổi CAST_FILELOG_FIELDS

Đã gặp lỗi:

```text
WindowFromUtc String : couldn't convert string
[Fri Jan 01 2021 07:00:00 GMT+0700 (ICT)]
to a date using format [yyyy/MM/dd HH:mm:ss.SSS]
```

Nguyên nhân: `WindowFromUtc`/`WindowToUtc` ở đầu vào bị PDI nhận diện là String nhưng `Select Values → Meta-data` cố đổi sang Date bằng format không tương ứng.

Hướng sửa đã được hướng dẫn:
- Khai báo `WindowFromUtc` và `WindowToUtc` là `Date` ngay tại tab Fields của `ADD_FILE_METADATA` (giá trị JavaScript phải là đối tượng `Date`).
- Trong `CAST_FILELOG_FIELDS`, không chuyển đổi hai trường Window này lần nữa; chỉ chuyển `FileSize`, `BatchId`, `RowsRead` về Integer nếu cần.

Sau sửa, người dùng Preview `CAST_FILELOG_FIELDS` thấy không có dòng và cũng không có lỗi. Step Metrics sau đó cho thấy dòng đang được định tuyến sang nhánh retry do file đã tồn tại trong FileLog. Chưa có bằng chứng Preview một dòng thành công ở nhánh NEW đi xuyên qua `CAST_FILELOG_FIELDS` và `INSERT_FILELOG_NEW`; cần kiểm thử riêng khi có file mới với hash chưa có.

## 14.6. GET_NEW_OM_FILES – truy vấn file NEW theo BatchId

Trong `T_LOAD_OM_HOURLY.ktr`, đã thêm Table Input `GET_NEW_OM_FILES`. Truy vấn lọc file OM thuộc Batch hiện tại và tạo đường dẫn tuyệt đối `FilePath`:

```sql
SELECT
    FileId,
    SourceCode,
    FileName,
    CAST(CONCAT(
        N'/Users/dgvihng/Downloads/staging/om/inbox/',
        FileName
    ) AS NVARCHAR(1000)) AS FilePath,
    FileHash,
    FileSize,
    WindowFromUtc,
    WindowToUtc,
    BatchId
FROM etl.FileLog
WHERE SourceCode = 'OM'
  AND Status = 'NEW'
  AND BatchId = ${BATCH_ID}
ORDER BY FileId;
```

Lý do tạo `FilePath`: ban đầu `JSON_INPUT_OM` nhận `FileName` chỉ có tên file nên Spoon ghép tương đối vào thư mục cài Pentaho:

```text
/Users/dgvihng/Applications/Pentaho/data-integration/<filename>
```

và báo `is not a file`. Đã sửa bằng cách tạo `FilePath` tuyệt đối trong SQL và dùng `FilePath` làm trường đầu vào cho JSON Input.

## 14.7. JSON_INPUT_OM – đọc file JSON động đã thành công

Đã cấu hình JSON Input đọc tên/đường dẫn file từ step trước:
- `Source is from a previous step`: bật.
- Trường chứa đường dẫn file: `FilePath`.
- `Use field as file names`: bật.
- Giữ `FilePath` và metadata ở luồng đầu ra nếu các step sau cần truy vết.
- Không cần cố bật `Include filename in output` ở tab Content để giải quyết vấn đề này; trường đường dẫn đã được truyền từ `GET_NEW_OM_FILES`.
- Giữ nguyên JSONPath đã hoạt động:
  - `$.hourly.time[*]`
  - `$.hourly.temperature_2m[*]`
  - `$.hourly.relative_humidity_2m[*]`
  - `$.hourly.precipitation[*]`
  - `$.hourly.wind_speed_10m[*]`

Preview cuối cùng người dùng gửi đã trả về một dòng dữ liệu đúng:

```text
FileId              = 1
SourceCode          = OM
FileName            = om_N01-01_20210101_20211231_20261129T1524.json
FilePath            = /Users/dgvihng/Downloads/staging/om/inbox/om_N01-01_20210101_20211231_20261129T1524.json
FileHash            = 8196d908668b31e11dcaba5877f01432a8c961be
FileSize            = 319582
BatchId             = 7
ObservationTimeText = 2021-01-01T00:00
Temperature_C       = 7.6
Humidity_Pct        = 51.0
Precip_mm           = 0.0
WindSpeed_kmh       = 11.4
```

Kết luận: **đọc JSON bằng đường dẫn động từ FileLog đã thành công với một file OM mẫu**. Chưa suy rộng thành công cho nhiều file trong cùng một batch cho đến khi kiểm thử nhiều dòng FileLog/file path.

## 14.8. Trạng thái mới nhất đến 02/12/2026

| Hạng mục | Trạng thái theo bằng chứng mới nhất |
|---|---|
| `J_TEST_FILELOG.kjb` | Chạy SUCCESS, BatchId=7 |
| `FileLog` PK và Unique `(SourceCode, FileHash)` | Đã xác nhận |
| `FK_FileLog_BatchLog` | Đã tạo, enabled và trusted |
| FileId=1, BatchId=7, Status=NEW, RowsRead=0 | Đã xác nhận bằng SQL |
| SHA-1 file OM mẫu | Đã tính thành công |
| `LOOKUP_FILELOG` | Preview nhận diện file NEW/NOT_FOUND thành công ở lần lookup đầu |
| Retry FileLog row có Status NEW | Đã gắn BatchId hiện tại thành công trong Job test |
| `GET_NEW_OM_FILES` | Đã trả FilePath tuyệt đối cho file NEW theo BatchId |
| `JSON_INPUT_OM` đọc JSON qua FilePath | Đã Preview thành công với file OM mẫu |
| `CAST_FILELOG_FIELDS` nhánh NEW | Cần kiểm thử lại một file hash chưa tồn tại; trước đó có lỗi String → Date |
| `INSERT_FILELOG_NEW` | Chưa có bằng chứng Table Output ghi thành công một FileLog row hoàn toàn mới bằng nhánh NEW |
| `FILTER_EXISTING_STATUS` / duplicate audit / move duplicate | Chưa xác nhận hoàn tất và kiểm thử end-to-end |
| Đọc nhiều file JSON trong một lần chạy | Chưa xác nhận; mới có một file mẫu |
| `INSERT_NEW_FACT` / `UPDATE_EXISTING_FACT` | Chưa có bằng chứng ghi Fact thành công |
| FileLog `LOADED`, `RowsRead` theo file | Chưa hoàn thiện |
| `BatchLog` counters, transaction/recovery | Chưa hoàn thiện end-to-end |
| Watermark và di chuyển `processed/yyyyMMdd` | Chưa hoàn thiện |

## 14.9. Thứ tự công việc tiếp theo

1. Hoàn tất nhánh NEW của `T_CHECK_FILE_DUPLICATE.ktr`: sửa/kiểm thử `ADD_FILE_METADATA` → `GET_FILE_BATCH_ID` → `ADD_FILELOG_DEFAULTS` → `CAST_FILELOG_FIELDS` → `INSERT_FILELOG_NEW`. Cần dùng một file test có SHA-1 chưa tồn tại để xác nhận Table Output insert đúng một row; tránh tái sử dụng hash đã có vì Unique Index sẽ chặn.
2. Hoàn thiện nhánh FALSE: phân biệt `LOADED`/`DUPLICATE` với `NEW`/`ERROR`; không coi mọi `ExistingFileId != -1` là duplicate. File trùng phải không đi vào JSON Input và được chuyển sang `om/duplicate`; không INSERT lặp `(SourceCode, FileHash)`.
3. Tích hợp `T_CHECK_FILE_DUPLICATE.ktr` trước `T_LOAD_OM_HOURLY.ktr` trong `J_LOAD_OM_HOURLY.kjb`; truyền `BATCH_ID` vào cả hai Transformation con.
4. Kiểm thử `GET_NEW_OM_FILES` trả nhiều FileId/FilePath trong cùng Batch; `JSON_INPUT_OM` phải đọc được từng file và giữ `FileId`, `FileHash`, `FileName`, `BatchId` để truy vết các dòng sau JSON parsing.
5. Hoàn thiện `INSERT_NEW_FACT`, `UPDATE_EXISTING_FACT`, `SKIP_OM`; kiểm tra lại ChannelName và ưu tiên nguồn (Lịch sử không ghi đè Định kỳ; bản tin COR ưu tiên bản tin gốc theo rule đề bài), giữ giá trị Measure cũ khi đầu vào NULL.
6. Thực hiện test UTC round-trip cho `ObservationUtc` vào cột `DATETIME2(6)` trước khi nạp nhiều dữ liệu; tránh lệch 7 giờ do cách Java Date hiển thị theo timezone máy.
7. Chỉ sau khi Fact insert/update thành công mới cập nhật FileLog `Status='LOADED'`, `RowsRead`; cập nhật BatchLog RowsRead/Inserted/Updated/Skipped/Rejected; chuyển file sang `processed/yyyyMMdd/`.
8. Hoàn thiện Watermark theo `LastDataUtc` có giá trị khác NULL và cửa sổ lùi OM 72 giờ; chỉ cập nhật Watermark sau batch thành công. Nếu lỗi, BatchLog FAILED, file vẫn ở inbox và Watermark không đổi.
9. Kiểm thử TC01 (chạy lại không đổi fingerprint), TC02 (file cùng nội dung đổi tên vào duplicate, Core không đổi), TC03 (file cửa sổ chồng lấn), TC04/TC05 (dữ liệu về muộn và NULL không ghi đè), TC07 (Lịch sử không ghi đè Định kỳ), TC08 (lỗi giữa chừng và chạy phục hồi).


# 15. Cập nhật tiến độ ETL OM Hourly và sửa lệch UTC – 04/12/2026

> Mục này là trạng thái mới nhất, được xác nhận bằng SQL result, Step Metrics và ảnh Job Spoon người dùng gửi ngày 04/12/2026. Mục 15 cập nhật và thay thế các nhận định trước đó trong mục 13–14 về việc `FactWeatherHourly` chưa nạp được hoặc chưa sửa UTC. Chỉ đánh dấu hoàn tất các hạng mục có kết quả trực tiếp.

## 15.1. Chuẩn hóa `ObservationUtc` và kiểm thử round-trip

Đã phát hiện `ObservationUtc` trước đây bị lệch +7 giờ khi ghi xuống SQL Server: dữ liệu nguồn `2021-01-01T00:00` được lưu thành `2021-01-01 07:00:00`.

Đã tạo bảng thử `etl.UtcRoundTripTest` và kiểm tra giải pháp truyền timestamp ISO dưới dạng String để SQL Server chuyển vào `DATETIME2(6)`:

- `ObservationUtc` trong `NORMALIZE_OM` được tạo từ `ObservationTimeText` dưới dạng String:
  ```javascript
  var ObservationUtc = rawTime.substring(0, 16) + ":00";
  ```
- `DateKey` và `HourKey` tiếp tục tính theo giờ Việt Nam UTC+7; không cộng 7 giờ vào `ObservationUtc`.
- `WindSpeed_ms = WindSpeed_kmh / 3.6`.
- `ObservationUtc` trong Output fields của `NORMALIZE_OM` là String, length 19.
- Kết quả kiểm thử SQL trên `etl.UtcRoundTripTest`:
  ```text
  TotalRows             = 8760
  FirstObservationUtc  = 2021-01-01 00:00:00.000000
  LastObservationUtc   = 2021-12-31 23:00:00.000000
  ```
  Điều này xác nhận round-trip chuỗi UTC vào `DATETIME2(6)` không còn lệch 7 giờ.

## 15.2. `NORMALIZE_OM` – cấu hình đã kiểm chứng

Người dùng đã Preview/Test dữ liệu mẫu với các trường đầu vào `ObservationTimeText`, `FileName`, `FilePath`, `WindSpeed_kmh`, `Temperature_C`, `Humidity_Pct`, `Precip_mm`.

Kết quả mẫu:

```text
ObservationTimeText = 2021-01-01T00:00
FileName            = om_N01-01_20210101_20211231_20261129T1524.json
ObservationUtc      = 2021-01-01T00:00:00
DateKey             = 20210101
HourKey             = 7
WindSpeed_ms        = 3.1666666667
LocationCode        = N01-01
SourceCode          = OM
ChannelName         = Lịch sử
MessageType         = Gốc
CompletenessLevel   = Đủ
ObservationDateVN   = 2021/01/01 07:00:00
```

Các lỗi biến chưa khai báo đã được xử lý:
- `SourceFile` không tồn tại; logic lấy địa điểm dùng `FileName`.
- `sourcePath` được lấy từ `FilePath` khi cần.
- Test script cần có dữ liệu đầu vào trong `## TEST DATA ##`; đây chỉ là dữ liệu thử Preview, không đưa step test vào luồng chính.

Trong luồng thực tế, Step Metrics cho thấy `JSON_INPUT_OM` đọc 8.760 dòng và `NORMALIZE_OM` ghi 8.760 dòng, không có lỗi.

## 15.3. Batch và FileLog được gắn đúng

Đã xử lý tình trạng `FileLog.BatchId` NULL. `GET_NEW_OM_FILES` lọc theo:

```sql
WHERE SourceCode = 'OM'
  AND Status = 'NEW'
  AND BatchId = ${BATCH_ID}
```

Một file OM mẫu được tìm thấy và đọc bằng `FilePath` tuyệt đối. Các Batch liên quan đến quá trình kiểm thử/sửa UTC:
- BatchId 9: cập nhật thử thành công hai dòng đầu tiên.
- BatchId 10: Job nạp chính cập nhật 8.758 dòng còn lại.

Không hard-code BatchId 9 hoặc 10 trong Job/Transformation chính; tiếp tục truyền `${BATCH_ID}` từ Parent Job.

## 15.4. Lookup Fact và View so sánh timestamp cũ

Đã tạo View:

```text
core.v_FactWeatherHourly_UpsertLookup
```

View cần có `FactWeatherHourlyKey` (khóa chính), các khóa Grain, Measures, `DataFlagKey`, và chuỗi timestamp cũ:

```sql
CONVERT(VARCHAR(19), ObservationUtc, 126)
    AS ExistingObservationUtcText
```

Lưu ý đã gặp và xử lý các lỗi cấu hình:
- `ChannelName` không tồn tại trong `core.FactWeatherHourly`, không được SELECT cột này từ Fact/View.
- View ban đầu thiếu `FactWeatherHourlyKey`; đã bổ sung để Database Lookup trả khóa Fact.
- Khi kiểm tra View, chỉ SELECT các cột thực sự được View xuất ra.

`DB_LOOKUP_EXISTING_FACT` hiện lookup theo bốn khóa:

```text
DateKey, HourKey, LocationKey, SourceKey
```

Các trường trả về cần có:

```text
FactWeatherHourlyKey         → ExistingFactKey (Integer)
ExistingObservationUtcText   → LookupObservationUtcText (String)
```

Preview người dùng gửi xác nhận:

```text
ExistingFactKey          = 1
ObservationUtc mới       = 2021-01-01T00:00:00
LookupObservationUtcText = 2021-01-01T07:00:00
```

## 15.5. `PREPARE_UPSERT_OM` – so sánh ObservationUtc

Đã bổ sung so sánh `ObservationUtc` mới với `LookupObservationUtcText` cũ. Nếu bản ghi Fact đã tồn tại và hai timestamp khác nhau, `utcChanged = true` và được tính vào điều kiện `changed`, từ đó phân loại `Action = UPDATE`.

Đầu ra phục vụ step Update được tạo riêng:

```javascript
var ObservationUtc_Update = "";

if (ObservationUtc != null) {
    ObservationUtc_Update =
        String(ObservationUtc).substring(0, 19)
        .replace("T", " ") + ".000000";
}
```

Ví dụ:

```text
ObservationUtc        = 2021-01-01T00:00:00
ObservationUtc_Update = 2021-01-01 00:00:00.000000
```

Giữ `ObservationUtc` dạng ISO String để so sánh/lookup; `UPDATE_EXISTING_FACT` nhận `ObservationUtc_Update` để phù hợp định dạng Timestamp mà PDI Update step yêu cầu.

Logic cũ vẫn phải được giữ:
- Bản ghi chưa có Fact: INSERT.
- Lịch sử không ghi đè bản ghi định kỳ theo quy tắc đã xây dựng.
- Measure đầu vào NULL không ghi đè giá trị cũ.
- Các Measure/DataFlagKey khác biệt vẫn có thể làm phát sinh UPDATE.
- Timestamp khác nhau cũng làm phát sinh UPDATE.

Preview `PREPARE_UPSERT_OM` xác nhận ví dụ dòng đầu:

```text
ExistingFactKey          = 1
ObservationUtc           = 2021-01-01T00:00:00
LookupObservationUtcText = 2021-01-01T07:00:00
Action                   = UPDATE
Final_Temperature_C      = 7.6
Final_Humidity_Pct       = 51
Final_Precip_mm          = 0
Final_WindSpeed_ms       = 3.1666666667
ObservationUtc_Update    = 2021-01-01 00:00:00.000000
```

## 15.6. `UPDATE_EXISTING_FACT` – khóa và mapping đã kiểm chứng

Cấu hình hiện tại:

- Connection: `PJICO_DWH`.
- Target schema/table: `core.FactWeatherHourly`.
- Commit size: 1000.
- Keys: chỉ dùng khóa chính `FactWeatherHourlyKey = ExistingFactKey`.
- Không dùng lại DateKey/HourKey/LocationKey/SourceKey làm thêm khóa trong Update step vì `ExistingFactKey` đã chỉ rõ bản ghi cần cập nhật.

Các Update fields đã cấu hình:

| Table field | Stream field |
|---|---|
| LoadDateKey | LoadDateKey |
| Temperature_C | Final_Temperature_C |
| Dewpoint_C | Final_Dewpoint_C |
| Humidity_Pct | Final_Humidity_Pct |
| Precip_mm | Final_Precip_mm |
| WindSpeed_ms | Final_WindSpeed_ms |
| DataFlagKey | DataFlagKey |
| BatchId_DD | BatchId_DD |
| ObservationUtc | ObservationUtc_Update |
| UpdatedAt | UpdatedAt |

Không cập nhật bốn khóa Grain: `DateKey`, `HourKey`, `LocationKey`, `SourceKey`.

Đã kiểm thử từng dòng thành công:

```text
FactWeatherHourlyKey = 1
ObservationUtc       = 2021-01-01 00:00:00
BatchId_DD           = 9
```

Và:

```text
FactWeatherHourlyKey = 2
ObservationUtc       = 2021-01-01 01:00:00
BatchId_DD           = 9
```

Step Metrics ở lần test dòng thứ hai xác nhận:

```text
UPDATE_EXISTING_FACT: Written=1, Updated=1, Errors=0
SKIP_OM:              Written=8759
INSERT_NEW_FACT:      Written=0
```

Đây là bản test có giới hạn một Grain, không phải số dòng của lần nạp chính thức.

## 15.7. Chạy Job chính và xác nhận sửa UTC toàn bộ FactWeatherHourly

Người dùng đã chạy `J_LOAD_OM_HOURLY.kjb`. Ảnh Job Spoon cho thấy các Entry sau đều SUCCESS:

```text
T_START_BATCH
T_CHECK_FILE_DUPLICATE
T_LOAD_OM_HOURLY
T_END_BATCH_SUCCESS
J_LOAD_OM_HOURLY
```

Ảnh SQL result cuối cùng xác nhận:

```text
TotalRows       = 8760
UtcMismatchRows = 0
```

Kết quả phân bố `BatchId_DD` trong Fact:

```text
BatchId_DD  TotalRows  FirstUpdatedAt        LastUpdatedAt
10          8758       2026-12-04 16:26:50   2026-12-04 16:26:50
9           2          2026-12-04 15:14:26   2026-12-04 16:22:36
```

Kết luận có bằng chứng:
- `core.FactWeatherHourly` có tổng cộng 8.760 dòng trong phạm vi dữ liệu kiểm tra.
- Tất cả 8.760 dòng đã khớp với UTC tính từ `DateKey` và `HourKey`: `UtcMismatchRows=0`.
- Hai dòng test đầu tiên được cập nhật ở Batch 9; 8.758 dòng còn lại được cập nhật ở Batch 10.
- Job cha lần chạy cuối hoàn tất SUCCESS.
- Không có dấu hiệu tăng tổng số Fact từ 8.760 trong kết quả xác minh cuối.

**Đây là mốc hoàn thành quan trọng: sửa lệch UTC cho `core.FactWeatherHourly` đã được xác nhận bằng SQL, không chỉ bằng Preview.**

## 15.8. Các điểm chưa được xác minh sau Batch 10

Không suy luận Job SUCCESS đồng nghĩa toàn bộ hậu xử lý FileLog/BatchLog đã hoàn tất. Cần truy vấn trạng thái hiện tại sau Batch 10:

1. `etl.FileLog`:
   - `FileId=1` hiện có `Status` gì?
   - `BatchId` có được cập nhật sang Batch 10 không?
   - `RowsRead` có ghi 8.760 không?
   - File vật lý đã được di chuyển khỏi `om/inbox` sang `om/processed/yyyyMMdd` chưa?
2. `etl.BatchLog`:
   - Batch 10 có `RowsRead`, `RowsInserted`, `RowsUpdated`, `RowsSkipped`, `RowsRejected` phản ánh số liệu thực tế không?
   - Trước đó một số batch Job SUCCESS vẫn có counters bằng 0; cần xác minh riêng Batch 10, không lấy BatchId_DD trong Fact thay cho ETL counters.
3. `Watermark`:
   - Đã có bản ghi watermark OM chưa?
   - Watermark chỉ được cập nhật sau batch thành công; cần kiểm tra giá trị và source scope.
4. Đếm grain trùng trong Fact bằng SQL sau:
   ```sql
   SELECT DateKey, HourKey, LocationKey, SourceKey, COUNT(*) AS GrainCount
   FROM core.FactWeatherHourly
   GROUP BY DateKey, HourKey, LocationKey, SourceKey
   HAVING COUNT(*) > 1;
   ```
   Kết quả cần 0 dòng.

## 15.9. Thứ tự công việc còn lại

### A. Hoàn thiện hậu xử lý và logging của ETL OM Hourly

1. Truy vấn trạng thái hiện tại của `etl.FileLog` cho FileId 1 và Batch 10. Nếu ETL Fact thành công nhưng FileLog chưa chuyển trạng thái, hoàn thiện nhánh success để cập nhật `Status='LOADED'`, `BatchId`, `RowsRead` phù hợp; không đổi trạng thái thủ công trước khi xác minh giao dịch.
2. Cập nhật các bộ đếm `etl.BatchLog` từ số liệu thực tế của các nhánh/step: RowsRead, RowsInserted, RowsUpdated, RowsSkipped, RowsRejected. Batch 10 dự kiến có 8.758 dòng được UPDATE trong lần chạy chính; cần kiểm tra thực tế Step Metrics và không tự điền bộ đếm theo suy luận.
3. Sau khi database commit và FileLog được xác nhận LOADED, chuyển file từ `om/inbox` sang `om/processed/yyyyMMdd/`. Chỉ di chuyển sau khi Fact và logging đã thành công.
4. Hoàn thiện nhánh lỗi: BatchLog FAILED, lưu ErrorMessage, file vẫn ở inbox hoặc chuyển `error` theo chính sách đã chọn; không cập nhật Watermark.
5. Hoàn thiện Watermark OM: giữ quy tắc cửa sổ lùi 72 giờ; chỉ cập nhật sau batch SUCCESS và dùng mốc dữ liệu UTC hợp lệ.

### B. Kiểm thử idempotency và quy tắc dữ liệu

1. TC01 – chạy lại cùng dữ liệu/fingerprint: Core không tăng số dòng, không cập nhật lại bản ghi không đổi; kiểm tra Fact count và grain.
2. TC02 – cùng nội dung nhưng đổi tên file: SHA-1 nhận diện trùng, file không nạp lại, được ghi nhận/di chuyển duplicate mà không vi phạm `UQ_FileLog_Source_Hash`.
3. TC03 – cửa sổ dữ liệu chồng lấn: giờ đã có không bị INSERT trùng; giờ mới được INSERT; giờ thay đổi được UPDATE.
4. TC04/TC05 – dữ liệu về muộn và giá trị NULL: NULL không ghi đè dữ liệu tốt; late-arriving data được xử lý theo chính sách.
5. TC07 – Lịch sử không ghi đè Định kỳ; kiểm tra ưu tiên COR nếu có dữ liệu nguồn đó.
6. TC08 – cố tình gây lỗi giữa chừng, xác nhận Batch FAILED, không đánh dấu FileLog LOADED, không di chuyển file processed, Watermark không tiến; sau đó chạy phục hồi.

### C. Hoàn thành các nguồn và Fact còn lại

1. Hoàn thiện/kiểm thử end-to-end các luồng NP (CSV) và AWC/IEM (XML/METAR) theo trạng thái trong các mục 4.2–4.5; hiện chưa có bằng chứng tất cả các nguồn đã nạp vào Fact.
2. Xây dựng ETL cho `core.FactWeatherDaily` từ dữ liệu giờ; đảm bảo grain, xử lý ngày theo UTC+7 và chạy lại idempotent.
3. Xây dựng ETL cho `core.FactPayoutEvent`, bao gồm điều kiện sự kiện, tier, hiệu lực hợp đồng, tính tiền chi trả và kiểm thử tính tay.

### D. Data Mart và Dashboard

1. Tạo/kiểm thử các View trong schema `mart` theo đề bài: `vw_ChiTra`, `vw_DotNangNong`, `vw_MuaLon`, `vw_ThongKeNam`, `vw_BatThuongThang`, `vw_ChatLuongDuLieu`, `vw_SoSanhNguon`, `vw_ThoiTietHienTai`.
2. Đối chiếu số liệu mart với SQL tính tay và dữ liệu mẫu trong PDF đề bài.
3. Xây dashboard Power BI hoặc Excel chỉ đọc từ schema `mart`, có bộ lọc theo địa điểm và năm; không truy cập trực tiếp Core hoặc file staging.
4. Chuẩn bị kiểm thử cuối kỳ và tài liệu trình bày: nguồn dữ liệu, lineage FileLog/BatchLog, idempotency, các ca lỗi/phục hồi, đối chiếu số tiền chi trả.

## 15.10. SQL kiểm tra nhanh sau lần chạy Batch 10

```sql
USE PJICO_DWH;
GO

-- FileLog: kiểm tra trạng thái file sau Batch 10
SELECT
    FileId, SourceCode, FileName, Status, BatchId, RowsRead
FROM etl.FileLog
WHERE FileId = 1;
GO

-- BatchLog: xác minh các bộ đếm thực tế
SELECT
    BatchId, JobName, Status,
    RowsRead, RowsInserted, RowsUpdated,
    RowsSkipped, RowsRejected, ErrorMessage
FROM etl.BatchLog
WHERE BatchId IN (9, 10)
ORDER BY BatchId DESC;
GO

-- Fact: tổng số dòng và lỗi UTC
SELECT
    COUNT(*) AS TotalRows,
    SUM(CASE WHEN ObservationUtc <>
        DATEADD(
            HOUR,
            HourKey - 7,
            CAST(CONVERT(date, CONVERT(char(8), DateKey), 112) AS datetime2(6))
        ) THEN 1 ELSE 0 END) AS UtcMismatchRows
FROM core.FactWeatherHourly
WHERE DateKey BETWEEN 20210101 AND 20220101;
GO

-- Fact: kiểm tra duplicate grain (phải trả về 0 dòng)
SELECT DateKey, HourKey, LocationKey, SourceKey, COUNT(*) AS GrainCount
FROM core.FactWeatherHourly
GROUP BY DateKey, HourKey, LocationKey, SourceKey
HAVING COUNT(*) > 1;
GO
```

### Trạng thái bàn giao mới nhất

- **Đã hoàn thành có bằng chứng:** đọc OM JSON, normalize, lookup Dimensions, chuẩn bị Fact, lookup Fact, so sánh timestamp, UPDATE timestamp đúng, chạy Job cha SUCCESS, `FactWeatherHourly` có 8.760 dòng và `UtcMismatchRows=0`.
- **Cần xác minh/hoàn thiện kế tiếp:** FileLog LOADED/RowsRead và di chuyển processed; BatchLog counters; Watermark; duplicate-grain SQL; idempotency/recovery.
- **Còn trong phạm vi dự án:** NP/AWC/IEM, FactWeatherDaily, FactPayoutEvent, 8 mart Views và Dashboard.
