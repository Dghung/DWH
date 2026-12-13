# Chạy ETL thời tiết trên Windows

## Cấu hình

Đặt `STAGING_DIR=C:/staging` trong `%USERPROFILE%\.kettle\kettle.properties`, rồi mở lại Spoon. Có thể dùng `03_pentaho/kettle.properties.example` làm mẫu. Sao chép `staging/_config/locations.csv` vào thư mục `_config` của `STAGING_DIR` trước khi chạy. Dùng SQL Server Express, Windows Authentication, `127.0.0.1,1433` và database `PJICO_DWH`. Chạy migration `PJICO_DWH/sql/27_register_staging.sql` nếu database đã tồn tại. Job đăng ký staging và làm giàu danh mục cần Python 3.12 cùng `sqlcmd` trên PATH.

## Job và staging

- `J_EXTRACT_DAILY` tải OM và NP bằng hai transformation riêng, kiểm tra nội dung và ghi file hợp lệ vào `inbox`. Phản hồi lỗi, file rỗng và lỗi vận chuyển đi vào `error`. NP lấy 8 ngày lịch UTC khi chưa có mốc, tính cả hai đầu. Khi có mốc, ngày bắt đầu lùi 7 ngày từ `LastDataUtc`.
- `J_EXTRACT_AWC` tải METAR định kỳ. `J_EXTRACT_HISTORY` tải OM, NP và IEM lịch sử. Bước đăng ký sau khi trích xuất ghi file hợp lệ vào `etl.FileLog` với trạng thái `NEW`.
- `J_LOAD_WEATHER_INBOX` quét các inbox OM, NP, AWC và IEM. Mỗi tệp chạy trong một batch riêng. Có thể chạy `J_LOAD_OM_HOURLY` và truyền `OM_FILE` để xử lý một tệp cụ thể.
- `J_EXTRACT_REF` tải danh mục v1/v2 với tên riêng theo lần chạy, kiểm tra mã tỉnh và đối chiếu mẫu phường/xã qua API. Các tệp đã xử lý cùng chứng cứ ánh xạ nằm dưới `danhmuc/processed`. Đặt bảng tính hợp đồng vào `hopdong/inbox`; job xác minh tệp và đăng ký `HD` với trạng thái `NEW` để luồng hợp đồng xử lý tiếp.
- `etl.FileLog` giữ một bản ghi gốc cho mỗi nguồn và SHA-1. `etl.FileDuplicateLog` ghi tên lần đến trùng và liên kết với bản gốc. Tệp tải trùng đã xử lý được chuyển sang `duplicate`.

## Quy tắc tổng hợp và tên tệp

Một giờ được tính vào `HoursObserved` nếu có ít nhất một số đo khác `NULL`. Khi tổng số giờ dưới 20, `Tmax_C`, `Tmin_C`, `Tavg_C` và `Precip_mm` của ngày đều là `NULL`. Script `PJICO_DWH/sql/28_rebuild_weather_daily_minimum_hours.sql` áp dụng cùng quy tắc khi tính lại dữ liệu lịch sử.

Các hậu tố `_periodic` và `_history` là phần mở rộng của quy tắc tên tệp để bảo toàn kênh dữ liệu khi khoảng tải chồng lấn. Các tệp cũ theo mẫu đề vẫn được đọc bằng quy tắc dự phòng. Luồng OM định kỳ dùng `start_hour` và `end_hour` để tải đúng cửa sổ từ Watermark trừ 72 giờ đến giờ hoàn chỉnh gần nhất. Cách này cho phép nạp lại các giờ vừa cập nhật và tránh đưa giờ tương lai vào Fact.

`J_EXTRACT_REF` tải v1/v2 bằng bước HTTP của Pentaho. Phần đối chiếu phường/xã và sinh phép cập nhật `DimLocation` chạy trong bước gọi Python sau khi tải.

`T_LOAD_NP_HOURLY` và `T_LOAD_METAR` xử lý trong Pentaho. Calculator tính SHA-1 dùng làm khóa tệp; Text File Input đọc NP/IEM và Get Data from XML đọc AWC. Bước Java nội bộ Pentaho chuẩn hóa số đo và đánh dấu dòng lỗi. Sort Rows và Unique Rows giữ một bản ghi cho mỗi giờ, hoặc mỗi trạm và giờ với METAR.

Database Lookup tra nguồn và phiên bản địa điểm của NP. METAR đối chiếu `etl.MetarSelection` và ánh xạ mỗi trạm tới tất cả địa điểm phù hợp qua SQL. Combination Lookup lấy khóa chất lượng dữ liệu. Insert/Update ghi Fact Hourly và Execute SQL Script tính Daily, cập nhật Watermark cùng nhật ký. Cả hai transformation dùng kết nối transactional của Pentaho. Sau khi xác nhận commit, tệp mới được chuyển sang `processed` hoặc `duplicate`.

Có thể kiểm tra từng nguồn bằng `J_LOAD_NP_HOURLY` hoặc `J_LOAD_METAR`. Giữ nguyên bố cục thư mục khi sao chép bản Windows vì hai transformation đọc các tệp SQL `29`, `30` và `31` trong `PJICO_DWH/sql` lúc chạy.

Mã Java trong `03_pentaho/native` được nhúng trực tiếp khi tạo tệp KTR. Sau khi chỉnh mã này hoặc phần hoàn tất lô trong SQL `29`/`30`, chạy `python 03_pentaho/native/build_transformations.py` từ gốc bản Windows để cập nhật hai tệp KTR.

## SQL và bằng chứng kiểm thử

Chạy các tệp trong `02_sql` bằng `sqlcmd` từ thư mục gốc dự án. `04_etl.sql` cài thủ tục nạp hợp đồng và tính chi trả. `05_mart_views.sql` tạo sáu view ngày theo vai trò, tám view mart và `mart.vw_PhienBanHopDong`. `07_kiemthu.sql` chứa bốn truy vấn đối chiếu của đề. `06_index.sql` đo cùng truy vấn với rowstore và columnstore. Thư mục `evidence` chứa kết quả, kế hoạch thực thi và cấu hình lịch xuất từ Windows.

## Hợp đồng, chi trả và lịch chạy

- `J_LOAD_DIM_CONTRACT` lấy workbook XLSX từ `hopdong/inbox`. Job ưu tiên trang tính `HopDong`, sau đó dùng trang tính đầu tiên như `Sheet1` trong tệp mẫu. Có thể đặt `CONTRACT_SHEET` trong `kettle.properties` để chọn một trang tính cụ thể. `T_LOAD_DIM_CONTRACT` dùng Microsoft Excel Input, Table Output và thủ tục `etl.usp_LoadDimContract`. Job lưu workbook vào `processed` sau khi giao dịch hoàn tất.
- `J_MAIN` tải OM và NP, nạp hợp đồng và thời tiết rồi cập nhật Fact chi trả. Nếu bước tải gặp lỗi, job vẫn xử lý dữ liệu đã có trong inbox. Các bước nạp tiếp tục theo thứ tự khi bước trước thành công. `J_HOURLY` tải AWC, xử lý riêng inbox AWC và cập nhật Fact chi trả.
- `03_pentaho/Register-EtlTasks.ps1` đăng ký ba lịch Windows. `J_MAIN` chạy 05:00 hằng ngày, `J_HOURLY` chạy phút 10 mỗi giờ và `J_EXTRACT_REF` chạy 05:00 ngày đầu tháng. Task chạy theo người dùng Windows đang đăng nhập và ghi log trong `logs`.
- Trên máy thử, Kitchen chạy từ bản Pentaho riêng nằm trong `work/pdi-contract-runtime`. Bản này giữ Apache POI và XMLBeans của plugin Excel, đồng thời chuyển các JAR trùng khỏi thư mục `lib` chung của bản sao. Truyền đường dẫn Pentaho qua `-PentahoHome` khi chạy hoặc đăng ký lịch trên máy khác.
- `mart.vw_ChiTra` có dữ liệu khi thời tiết khớp với điều kiện của hợp đồng. `evidence/TC09_TC10_fixture.sql` đối chiếu số tiền và tính lặp trên database riêng rồi rollback dữ liệu mô phỏng.

Có thể đối chiếu 12 tệp NP từng nằm nhầm trong `error` qua SHA-1 và bảng `etl.FileDuplicateLog`. Mười lăm phản hồi `Too many requests` của IEM được giữ ở `iem/error` để trình bày nguyên nhân và lần tải lại. Loại `.env` và `.DS_Store` khi đóng gói.
