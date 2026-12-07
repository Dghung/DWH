# PJICO DWH – Giai đoạn 2

Thư mục này chứa bản Windows của các job và transformation Pentaho, các trình nạp NP và METAR, cùng script SQL Server. Có thể chạy trực tiếp từ thư mục bản phát hành bằng cách cấu hình Pentaho trỏ tới thư mục này.

## Chạy ETL OM Hourly

1. Dùng Pentaho Data Integration 10.2 và Java 17. Cấu hình kết nối SQL Server trong Spoon nếu máy không dùng cấu hình mặc định PJICO_DWH tại 127.0.0.1:1433 với Windows Integrated Security.
2. Trong kettle.properties, đặt DWH_PROJECT_ROOT thành đường dẫn tuyệt đối của thư mục releases/pjico-dwh-phase-2, dùng dấu gạch chéo xuôi. Khởi động lại Pentaho sau khi sửa. Spoon và Kitchen cần đọc cùng cấu hình này.
3. Tạo staging/om/inbox trong thư mục bản phát hành và đặt file JSON OM cần nạp vào đó. Khi chạy job trích xuất, lấy staging/_config/locations.csv từ thư mục gốc của repo và chuẩn bị các thư mục staging cho nguồn cần chạy.
4. Mở 03_pentaho/Jobs/J_LOAD_OM_HOURLY.kjb trong Spoon. Transformation nạp sẽ dùng script PJICO_DWH/sql/25_refresh_om_daily.sql cùng bản phát hành để tính FactWeatherDaily. Chọn database đích trước khi chạy.

## TC08

Trên database kiểm thử, gây lỗi giữa chừng sau 2.154 lần ghi Hourly và gây lỗi trước commit khi đã ghi 8.760 Hourly và tính 366 Daily. Cả hai lần đều rollback Hourly, Daily và Watermark. BatchLog ghi FAILED, FileLog ghi ERROR và file ở lại inbox. Khi chạy lại thành công, job ghi đủ 8.760 Hourly và 366 Daily rồi chuyển file sang processed. Một lần thử khác xác nhận INSERT và UPDATE trong cùng batch đều được rollback trên dữ liệu đã có.