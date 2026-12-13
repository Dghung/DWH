/* =====================================================================
   05_mart_views.sql
   - Role-playing view của DimDate (schema core)
   - 8 View Data Mart (schema mart) cho 4 nhóm người dùng
   Yêu cầu chạy trước: 33_payout_event.sql (core.vRainDailyConfirmed,
   core.vHeatDailyTmax, core.vHeatWave).
   Quy ước: không dùng SELECT *; mỗi View ghi câu hỏi nghiệp vụ và grain;
   tên cột tiếng Việt; dashboard chỉ đọc từ schema mart.
   ===================================================================== */
USE PJICO_DWH;
GO
SET QUOTED_IDENTIFIER ON;
GO
IF SCHEMA_ID(N'mart') IS NULL EXEC (N'CREATE SCHEMA mart');
GO

/* =====================================================================
   PHẦN A. ROLE-PLAYING DIMENSION: mỗi vai trò của DimDate một View
   FactWeatherHourly: ngày quan trắc (DateKey), ngày nạp (LoadDateKey)
   FactPayoutEvent  : ngày bắt đầu, kết thúc, phát hiện, đóng sự kiện
   ===================================================================== */
CREATE OR ALTER VIEW core.vDimDate_Observation AS
SELECT DateKey AS ObservationDateKey, CalendarDate AS NgayQuanTrac, YearNumber AS NamQuanTrac,
       QuarterNumber AS QuyQuanTrac, MonthNumber AS ThangQuanTrac, YearMonth AS NamThangQuanTrac,
       IsWeekend AS LaCuoiTuan, IsHoliday AS LaNgayLe
FROM core.DimDate;
GO
CREATE OR ALTER VIEW core.vDimDate_Load AS
SELECT DateKey AS LoadDateKey, CalendarDate AS NgayNap, YearNumber AS NamNap,
       MonthNumber AS ThangNap, YearMonth AS NamThangNap
FROM core.DimDate;
GO
CREATE OR ALTER VIEW core.vDimDate_EventStart AS
SELECT DateKey AS EventStartDateKey, CalendarDate AS NgayBatDau, YearNumber AS NamBatDau,
       QuarterNumber AS QuyBatDau, MonthNumber AS ThangBatDau, YearMonth AS NamThangBatDau
FROM core.DimDate;
GO
CREATE OR ALTER VIEW core.vDimDate_EventEnd AS
SELECT DateKey AS EventEndDateKey, CalendarDate AS NgayKetThuc, YearNumber AS NamKetThuc
FROM core.DimDate;
GO
CREATE OR ALTER VIEW core.vDimDate_Detected AS
SELECT DateKey AS DetectedDateKey, CalendarDate AS NgayPhatHien, YearNumber AS NamPhatHien
FROM core.DimDate;
GO
CREATE OR ALTER VIEW core.vDimDate_Closed AS
SELECT DateKey AS ClosedDateKey,
       CASE WHEN DateKey = 19000101 THEN NULL ELSE CalendarDate END AS NgayDong,
       CASE WHEN DateKey = 19000101 THEN NULL ELSE YearNumber END AS NamDong
FROM core.DimDate;
GO

/* =====================================================================
   PHẦN B. DATA MART
   ===================================================================== */

/* ---------------------------------------------------------------------
   B1. mart.vw_ChiTra  (Data Mart Bồi thường)
   Câu hỏi: Hôm nay phải chi bao nhiêu, cho hợp đồng nào, vì sự kiện gì?
            Đã chi lũy kế bao nhiêu trong năm?
   Grain  : 1 sự kiện × 1 phiên bản hợp đồng (1 dòng FactPayoutEvent)
   Lũy kế năm (YTD) tính bằng SUM() OVER trong View, không lưu trong Fact.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW mart.vw_ChiTra AS
SELECT f.FactPayoutEventKey                   AS MaSuKien,
       f.ContractNo_DD                        AS SoHopDong,
       c.CustomerName                         AS KhachHang,
       c.ProductCode                          AS SanPham,
       c.InsuredAmountVND                     AS SoTienBaoHiem,
       c.EffectiveDate                        AS PhienBanHieuLucTu,
       c.ExpiryDate                           AS PhienBanHieuLucDen,
       l.LocationCode                         AS MaDiem,
       l.LocationName                         AS TenDiem,
       l.ProvinceName                         AS Tinh,
       l.Region                               AS Vung,
       f.EventType                            AS LoaiSuKien,
       s.NgayBatDau, s.NamBatDau AS Nam, s.ThangBatDau AS Thang,
       e.NgayKetThuc,
       dt.NgayPhatHien,
       cl.NgayDong,
       f.EventDays                            AS SoNgay,
       rain.Rain_OM                           AS LuongMuaOM_mm,
       rain.Rain_NP                           AS LuongMuaNP_mm,
       f.ConfirmedRain_mm                     AS LuongMuaXacNhan_mm,
       f.MaxTemp_C                            AS TmaxCaoNhat_C,
       t.TierName                             AS MucChiTra,
       f.PayoutRate                           AS TyLeChiTra,
       f.PayoutAmount_VND                     AS SoTienChi,
       f.Status                               AS TrangThai,
       SUM(f.PayoutAmount_VND) OVER (PARTITION BY f.ContractNo_DD, s.NamBatDau
                                     ORDER BY f.EventStartDateKey, f.FactPayoutEventKey
                                     ROWS UNBOUNDED PRECEDING) AS LuyKeNamHopDong,
       SUM(f.PayoutAmount_VND) OVER (PARTITION BY s.NamBatDau
                                     ORDER BY f.EventStartDateKey, f.FactPayoutEventKey
                                     ROWS UNBOUNDED PRECEDING) AS LuyKeNamToanCongTy
FROM core.FactPayoutEvent        AS f
JOIN core.DimContract            AS c  ON c.ContractKey = f.ContractKey
JOIN core.DimLocation            AS l  ON l.LocationKey = f.LocationKey
JOIN core.DimPayoutTier          AS t  ON t.PayoutTierKey = f.PayoutTierKey
JOIN core.vDimDate_EventStart    AS s  ON s.EventStartDateKey = f.EventStartDateKey
JOIN core.vDimDate_EventEnd      AS e  ON e.EventEndDateKey = f.EventEndDateKey
JOIN core.vDimDate_Detected      AS dt ON dt.DetectedDateKey = f.DetectedDateKey
JOIN core.vDimDate_Closed        AS cl ON cl.ClosedDateKey = f.ClosedDateKey
LEFT JOIN core.vRainDailyConfirmed AS rain
  ON f.EventType='MUA' AND rain.DateKey=f.EventStartDateKey AND rain.LocationCode=l.LocationCode;
GO

/* ---------------------------------------------------------------------
   B2. mart.vw_MuaLon  (Data Mart Bồi thường / Pháp chế)
   Câu hỏi: Ngày nào mưa rất to? Hai nguồn có thống nhất không
            (Kích hoạt, Cần thẩm định, Không)?
   Grain  : 1 ngày × 1 điểm, chỉ các ngày có ít nhất một nguồn mưa >= 16 mm
            (mưa vừa trở lên) để vẽ biểu đồ phân tán OM - NP.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW mart.vw_MuaLon AS
SELECT d.CalendarDate                         AS Ngay,
       d.YearNumber                           AS Nam,
       d.MonthNumber                          AS Thang,
       r.LocationCode                         AS MaDiem,
       lc.LocationName                        AS TenDiem,
       r.Rain_OM                              AS LuongMua_OM_mm,
       r.Rain_NP                              AS LuongMua_NP_mm,
       r.Rain_Confirmed                       AS LuongMuaXacNhan_mm,
       CASE WHEN r.Rain_Confirmed > 100 THEN N'Mưa rất to'
            WHEN r.Rain_Confirmed > 50  THEN N'Mưa to'
            WHEN r.Rain_Confirmed >= 16 THEN N'Mưa vừa'
            WHEN r.Rain_Confirmed IS NULL THEN N'Thiếu nguồn'
            ELSE N'Nhỏ' END                   AS PhanCapMua,
       r.RainStatus                           AS TrangThai,
       ABS(r.Rain_OM - r.Rain_NP)             AS ChenhLechHaiNguon_mm
FROM core.vRainDailyConfirmed AS r
JOIN core.DimDate     AS d  ON d.DateKey = r.DateKey
JOIN core.DimLocation AS lc ON lc.LocationCode = r.LocationCode AND lc.IsCurrent = 1
WHERE r.Rain_OM >= 16 OR r.Rain_NP >= 16;
GO

/* ---------------------------------------------------------------------
   B3. mart.vw_DotNangNong  (Data Mart Bồi thường / Định phí)
   Câu hỏi: Các đợt nắng nóng gay gắt kéo dài bao lâu, Tmax cao nhất bao nhiêu?
   Grain  : 1 ngày × 1 điểm (để vẽ lịch Tmax); các cột "Đợt" cho biết ngày
            đó thuộc đợt nào. Danh sách đợt = lọc LaNgayDauDot = 1.
   Đợt được tìm bằng gaps and islands trong core.vHeatWave.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW mart.vw_DotNangNong AS
SELECT h.CalendarDate                         AS Ngay,
       d.YearNumber                           AS Nam,
       d.MonthNumber                          AS Thang,
       d.DayOfMonth                           AS NgayTrongThang,
       h.LocationCode                         AS MaDiem,
       lc.LocationName                        AS TenDiem,
       h.Tmax_Used                            AS Tmax_C,
       h.Tmax_Source                          AS NguonTmax,
       h.Tmax_METAR                           AS Tmax_METAR_C,
       h.Tmax_OM                              AS Tmax_OM_C,
       CASE WHEN h.Tmax_Used >= 37 THEN 1 ELSE 0 END AS LaNgayTren37,
       w.StartDate                            AS DotBatDau,
       w.EndDate                              AS DotKetThuc,
       w.EventDays                            AS SoNgayCuaDot,
       w.MaxTmax                              AS TmaxCaoNhatCuaDot,
       pt.PayoutRate                          AS TyLeChiTraDot,
       CASE WHEN w.StartDate IS NULL THEN NULL
            WHEN w.IsOngoing = 1 THEN N'Đang theo dõi' ELSE N'Đã chốt' END AS TrangThaiDot,
       CASE WHEN w.StartDate = h.CalendarDate THEN 1 ELSE 0 END AS LaNgayDauDot
FROM core.vHeatDailyTmax AS h
JOIN core.DimDate        AS d  ON d.DateKey = h.DateKey
JOIN core.DimLocation    AS lc ON lc.LocationCode = h.LocationCode AND lc.IsCurrent = 1
LEFT JOIN core.vHeatWave AS w  ON w.LocationCode = h.LocationCode
                              AND h.CalendarDate BETWEEN w.StartDate AND w.EndDate
OUTER APPLY (                -- tỷ lệ lấy từ DimPayoutTier, không viết cứng
    SELECT TOP (1) t.PayoutRate
    FROM core.DimPayoutTier AS t
    WHERE w.StartDate IS NOT NULL AND t.ProductCode = 'NANG'
      AND w.EventDays >= t.MinThreshold
      AND (t.MaxThreshold IS NULL OR w.EventDays <= t.MaxThreshold)
    ORDER BY t.PayoutTierKey
) AS pt;
GO

/* ---------------------------------------------------------------------
   B4. mart.vw_SoSanhNguon  (Data Mart Pháp chế)
   Câu hỏi: Ba nguồn lệch nhau bao nhiêu theo từng giờ? Giờ nào lệch quá 3 °C?
            Số liệu lấy từ tệp nào, lô nào?
   Grain  : 1 giờ × 1 điểm (3 nguồn xoay thành cột)
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW mart.vw_SoSanhNguon AS
WITH H AS (
    SELECT f.DateKey, f.HourKey, l.LocationCode,
           MAX(CASE WHEN s.SourceCode = 'OM'    THEN f.Temperature_C END) AS T_OM,
           MAX(CASE WHEN s.SourceCode = 'METAR' THEN f.Temperature_C END) AS T_METAR,
           MAX(CASE WHEN s.SourceCode = 'NP'    THEN f.Temperature_C END) AS T_NP,
           MAX(CASE WHEN s.SourceCode = 'OM'    THEN f.BatchId_DD END)    AS Lo_OM,
           MAX(CASE WHEN s.SourceCode = 'METAR' THEN f.BatchId_DD END)    AS Lo_METAR,
           MAX(CASE WHEN s.SourceCode = 'NP'    THEN f.BatchId_DD END)    AS Lo_NP
    FROM core.FactWeatherHourly AS f
    JOIN core.DimSource   AS s ON s.SourceKey = f.SourceKey
    JOIN core.DimLocation AS l ON l.LocationKey = f.LocationKey
    GROUP BY f.DateKey, f.HourKey, l.LocationCode
)
SELECT o.NgayQuanTrac                         AS Ngay,
       o.NamQuanTrac                          AS Nam,
       o.ThangQuanTrac                        AS Thang,
       h.HourKey                              AS Gio,
       h.LocationCode                         AS MaDiem,
       lc.LocationName                        AS TenDiem,
       h.T_OM                                 AS NhietDo_OM_C,
       h.T_METAR                              AS NhietDo_METAR_C,
       h.T_NP                                 AS NhietDo_NP_C,
       h.T_NP - h.T_METAR                     AS Lech_NP_METAR_C,
       h.T_OM - h.T_METAR                     AS Lech_OM_METAR_C,
       x.LechLonNhat                          AS LechLonNhat_C,
       CASE WHEN x.LechLonNhat > 3 THEN 1 ELSE 0 END AS LechQua3Do,
       h.Lo_OM AS LoNap_OM, fo.FileName AS Tep_OM,
       h.Lo_METAR AS LoNap_METAR, fm.FileName AS Tep_METAR,
       h.Lo_NP AS LoNap_NP, fn.FileName AS Tep_NP
FROM H AS h
JOIN core.vDimDate_Observation AS o  ON o.ObservationDateKey = h.DateKey
JOIN core.DimLocation          AS lc ON lc.LocationCode = h.LocationCode AND lc.IsCurrent = 1
CROSS APPLY (SELECT MAX(v) - MIN(v) AS LechLonNhat
             FROM (VALUES (h.T_OM), (h.T_METAR), (h.T_NP)) AS t(v)) AS x
OUTER APPLY (SELECT TOP (1) FileName FROM etl.FileLog WHERE BatchId = h.Lo_OM    ORDER BY FileId DESC) AS fo
OUTER APPLY (SELECT TOP (1) FileName FROM etl.FileLog WHERE BatchId = h.Lo_METAR ORDER BY FileId DESC) AS fm
OUTER APPLY (SELECT TOP (1) FileName FROM etl.FileLog WHERE BatchId = h.Lo_NP    ORDER BY FileId DESC) AS fn;
GO

/* ---------------------------------------------------------------------
   B5. mart.vw_ThongKeNam  (Data Mart Định phí) - DRILL-ACROSS
   Câu hỏi: Mỗi năm, mỗi điểm có bao nhiêu ngày mưa to, ngày nắng nóng,
            số tiền đã chi?
   Grain  : 1 năm × 1 điểm
   Cách làm: tổng hợp RIÊNG từng Fact theo cùng (Năm, Điểm) qua conformed
   dimension DimDate, DimLocation, rồi mới nối kết quả. Không nối hai Fact.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW mart.vw_ThongKeNam AS
WITH ThoiTiet AS (            -- từ FactWeatherDaily
    SELECT d.YearNumber AS Nam, r.LocationCode,
           SUM(CASE WHEN r.Rain_Confirmed > 50  THEN 1 ELSE 0 END) AS SoNgayMuaTo,
           SUM(CASE WHEN r.Rain_Confirmed > 100 THEN 1 ELSE 0 END) AS SoNgayMuaRatTo,
           SUM(CASE WHEN r.RainStatus = N'Cần thẩm định' THEN 1 ELSE 0 END) AS SoNgayCanThamDinh,
           SUM(r.Rain_OM) AS TongLuongMua_OM_mm
    FROM core.vRainDailyConfirmed AS r
    JOIN core.DimDate AS d ON d.DateKey = r.DateKey
    GROUP BY d.YearNumber, r.LocationCode
),
NangNong AS (                 -- từ FactWeatherDaily
    SELECT d.YearNumber AS Nam, h.LocationCode,
           SUM(CASE WHEN h.Tmax_Used >= 37 THEN 1 ELSE 0 END) AS SoNgayNangNong,
           MAX(h.Tmax_Used) AS TmaxCaoNhatNam
    FROM core.vHeatDailyTmax AS h
    JOIN core.DimDate AS d ON d.DateKey = h.DateKey
    GROUP BY d.YearNumber, h.LocationCode
),
ChiTra AS (                   -- từ FactPayoutEvent
    SELECT s.NamBatDau AS Nam, l.LocationCode,
           SUM(CASE WHEN f.Status <> N'Đã hủy' THEN 1 ELSE 0 END) AS SoSuKienChiTra,
           SUM(CASE WHEN f.EventType = 'NANG' AND f.Status <> N'Đã hủy' THEN 1 ELSE 0 END) AS SoDotNangDuocChi,
           SUM(f.PayoutAmount_VND) AS TongTienChi,
           SUM(CASE WHEN f.EventType = 'MUA'  THEN f.PayoutAmount_VND ELSE 0 END) AS TienChiMua,
           SUM(CASE WHEN f.EventType = 'NANG' THEN f.PayoutAmount_VND ELSE 0 END) AS TienChiNang
    FROM core.FactPayoutEvent AS f
    JOIN core.vDimDate_EventStart AS s ON s.EventStartDateKey = f.EventStartDateKey
    JOIN core.DimLocation AS l ON l.LocationKey = f.LocationKey
    GROUP BY s.NamBatDau, l.LocationCode
),
Khung AS (
    SELECT Nam, LocationCode FROM ThoiTiet
    UNION SELECT Nam, LocationCode FROM NangNong
    UNION SELECT Nam, LocationCode FROM ChiTra
)
SELECT k.Nam,
       k.LocationCode                         AS MaDiem,
       lc.LocationName                        AS TenDiem,
       lc.ProvinceRegion                      AS TinhVung,
       ISNULL(tt.SoNgayMuaTo, 0)              AS SoNgayMuaTo,
       ISNULL(tt.SoNgayMuaRatTo, 0)           AS SoNgayMuaRatTo,
       ISNULL(tt.SoNgayCanThamDinh, 0)        AS SoNgayCanThamDinh,
       tt.TongLuongMua_OM_mm                  AS TongLuongMuaNam_OM_mm,
       ISNULL(nn.SoNgayNangNong, 0)           AS SoNgayNangNong,
       nn.TmaxCaoNhatNam                      AS TmaxCaoNhatNam_C,
       ISNULL(ct.SoSuKienChiTra, 0)           AS SoSuKienChiTra,
       ISNULL(ct.SoDotNangDuocChi, 0)         AS SoDotNangDuocChi,
       ISNULL(ct.TongTienChi, 0)              AS TongTienChi,
       ISNULL(ct.TienChiMua, 0)               AS TienChiMua,
       ISNULL(ct.TienChiNang, 0)              AS TienChiNang
FROM Khung AS k
JOIN core.DimLocation AS lc ON lc.LocationCode = k.LocationCode AND lc.IsCurrent = 1
LEFT JOIN ThoiTiet AS tt ON tt.Nam = k.Nam AND tt.LocationCode = k.LocationCode
LEFT JOIN NangNong AS nn ON nn.Nam = k.Nam AND nn.LocationCode = k.LocationCode
LEFT JOIN ChiTra   AS ct ON ct.Nam = k.Nam AND ct.LocationCode = k.LocationCode;
GO

/* ---------------------------------------------------------------------
   B6. mart.vw_BatThuongThang  (Data Mart Định phí)
   Câu hỏi: Tháng này nóng hơn, mưa nhiều hơn trung bình cùng tháng của
            5 năm trước bao nhiêu?
   Grain  : 1 tháng × 1 điểm × 1 nguồn
   Chỉ tính ngày có đủ >= 20 giờ (Tmax/Precip khác NULL).
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW mart.vw_BatThuongThang AS
WITH M AS (
    SELECT d.YearNumber AS Nam, d.MonthNumber AS Thang, l.LocationCode, s.SourceCode,
           SUM(f.Precip_mm)            AS TongMua_mm,
           AVG(f.Tavg_C)               AS NhietTB_C,
           AVG(f.Tmax_C)               AS TmaxTB_C,
           COUNT(f.Tmax_C)             AS SoNgayDuSoLieu
    FROM core.FactWeatherDaily AS f
    JOIN core.DimDate     AS d ON d.DateKey = f.DateKey
    JOIN core.DimLocation AS l ON l.LocationKey = f.LocationKey
    JOIN core.DimSource   AS s ON s.SourceKey = f.SourceKey
    GROUP BY d.YearNumber, d.MonthNumber, l.LocationCode, s.SourceCode
)
SELECT m.Nam, m.Thang,
       DATEFROMPARTS(m.Nam, m.Thang, 1)       AS ThangDauTien,
       m.LocationCode                         AS MaDiem,
       lc.LocationName                        AS TenDiem,
       m.SourceCode                           AS Nguon,
       m.TongMua_mm, m.NhietTB_C, m.TmaxTB_C, m.SoNgayDuSoLieu,
       b.TongMuaTB5Nam_mm, b.NhietTB5Nam_C, b.SoNamSoSanh,
       m.TongMua_mm - b.TongMuaTB5Nam_mm      AS ChenhLechMua_mm,
       m.NhietTB_C  - b.NhietTB5Nam_C         AS ChenhLechNhiet_C
FROM M AS m
JOIN core.DimLocation AS lc ON lc.LocationCode = m.LocationCode AND lc.IsCurrent = 1
OUTER APPLY (
    SELECT AVG(p.TongMua_mm) AS TongMuaTB5Nam_mm,
           AVG(p.NhietTB_C)  AS NhietTB5Nam_C,
           COUNT(*)          AS SoNamSoSanh
    FROM M AS p
    WHERE p.LocationCode = m.LocationCode AND p.SourceCode = m.SourceCode
      AND p.Thang = m.Thang AND p.Nam BETWEEN m.Nam - 5 AND m.Nam - 1
) AS b;
GO

/* ---------------------------------------------------------------------
   B7. mart.vw_ChatLuongDuLieu  (Data Mart Giám sát dữ liệu)
   Câu hỏi: Hôm qua mỗi nguồn về đủ 24 giờ chưa? Dữ liệu trễ bao nhiêu giờ?
            Mỗi lô chèn, cập nhật, bỏ qua bao nhiêu dòng?
   Grain  : 1 ngày quan trắc × 1 điểm × 1 nguồn (kèm lô nạp gần nhất)
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW mart.vw_ChatLuongDuLieu AS
WITH G AS (
    SELECT f.DateKey, l.LocationCode, s.SourceCode,
           SUM(CASE WHEN f.Temperature_C IS NOT NULL OR f.Humidity_Pct IS NOT NULL
                      OR f.Precip_mm IS NOT NULL OR f.WindSpeed_ms IS NOT NULL THEN 1 ELSE 0 END) AS SoGioCoSoLieu,
           MAX(CASE WHEN f.Temperature_C IS NOT NULL OR f.Humidity_Pct IS NOT NULL
                      OR f.Precip_mm IS NOT NULL OR f.WindSpeed_ms IS NOT NULL THEN f.ObservationUtc END) AS GioCuoiCoSoLieuUtc,
           MAX(f.BatchId_DD)  AS LoNapCuoi,
           MAX(f.LoadDateKey) AS LoadDateKey
    FROM core.FactWeatherHourly AS f
    JOIN core.DimSource   AS s ON s.SourceKey = f.SourceKey
    JOIN core.DimLocation AS l ON l.LocationKey = f.LocationKey
    GROUP BY f.DateKey, l.LocationCode, s.SourceCode
)
SELECT o.NgayQuanTrac                         AS Ngay,
       o.NamQuanTrac                          AS Nam,
       o.ThangQuanTrac                        AS Thang,
       g.LocationCode                         AS MaDiem,
       g.SourceCode                           AS Nguon,
       g.SoGioCoSoLieu,
       24                                     AS SoGioKyVong,
       CAST(g.SoGioCoSoLieu * 100.0 / 24 AS DECIMAL(5,1)) AS TyLeDayDu_Pct,
       CASE WHEN g.SoGioCoSoLieu >= 24 THEN N'Đủ'
            WHEN g.SoGioCoSoLieu >= 20 THEN N'Thiếu ít'
            ELSE N'Thiếu nhiều' END           AS DanhGia,
       DATEADD(HOUR, 7, MAX(g.GioCuoiCoSoLieuUtc) OVER (PARTITION BY g.LocationCode, g.SourceCode))
                                              AS GioMoiNhatCoSoLieu_VN,
       DATEDIFF(HOUR, MAX(g.GioCuoiCoSoLieuUtc) OVER (PARTITION BY g.LocationCode, g.SourceCode),
                SYSUTCDATETIME())             AS DoTreHienTai_Gio,
       ld.NgayNap                             AS NgayNapCuoi,
       g.LoNapCuoi,
       b.JobName                              AS TenLo,
       b.Status                               AS TrangThaiLo,
       b.RowsRead                             AS LoSoDongDoc,
       b.RowsInserted                         AS LoSoDongChen,
       b.RowsUpdated                          AS LoSoDongCapNhat,
       b.RowsSkipped                          AS LoSoDongBoQua,
       b.RowsRejected                         AS LoSoDongLoai
FROM G AS g
JOIN core.vDimDate_Observation AS o  ON o.ObservationDateKey = g.DateKey
LEFT JOIN core.vDimDate_Load   AS ld ON ld.LoadDateKey = g.LoadDateKey
LEFT JOIN etl.BatchLog         AS b  ON b.BatchId = g.LoNapCuoi;
GO

/* ---------------------------------------------------------------------
   B8. mart.vw_ThoiTietHienTai  (Data Mart Giám sát dữ liệu, vai trò ODS)
   Câu hỏi: Thời tiết mới nhất của từng điểm là gì?
   Grain  : 1 điểm × 1 nguồn (giờ mới nhất có số liệu)
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW mart.vw_ThoiTietHienTai AS
WITH R AS (
    SELECT l.LocationCode, s.SourceCode, f.ObservationUtc,
           f.Temperature_C, f.Humidity_Pct, f.Precip_mm, f.WindSpeed_ms, f.Dewpoint_C,
           ROW_NUMBER() OVER (PARTITION BY l.LocationCode, s.SourceCode
                              ORDER BY f.ObservationUtc DESC) AS rn
    FROM core.FactWeatherHourly AS f
    JOIN core.DimSource   AS s ON s.SourceKey = f.SourceKey
    JOIN core.DimLocation AS l ON l.LocationKey = f.LocationKey
    WHERE f.Temperature_C IS NOT NULL OR f.Humidity_Pct IS NOT NULL
       OR f.Precip_mm IS NOT NULL OR f.WindSpeed_ms IS NOT NULL
)
SELECT r.LocationCode                         AS MaDiem,
       lc.LocationName                        AS TenDiem,
       lc.ProvinceName                        AS Tinh,
       r.SourceCode                           AS Nguon,
       DATEADD(HOUR, 7, r.ObservationUtc)     AS GioQuanTrac_VN,
       DATEDIFF(HOUR, r.ObservationUtc, SYSUTCDATETIME()) AS CachDay_Gio,
       r.Temperature_C                        AS NhietDo_C,
       r.Humidity_Pct                         AS DoAm_Pct,
       r.Precip_mm                            AS LuongMua_mm,
       r.WindSpeed_ms                         AS TocDoGio_ms,
       r.Dewpoint_C                           AS DiemSuong_C
FROM R AS r
JOIN core.DimLocation AS lc ON lc.LocationCode = r.LocationCode AND lc.IsCurrent = 1
WHERE r.rn = 1;
GO

/* Kiểm tra nhanh: mỗi View trả về dữ liệu */
-- SELECT TOP (20) SoHopDong, NgayBatDau, SoTienChi, LuyKeNamHopDong, TrangThai FROM mart.vw_ChiTra ORDER BY NgayBatDau;
-- SELECT TrangThai, COUNT(*) FROM mart.vw_MuaLon GROUP BY TrangThai;
-- SELECT MaDiem, DotBatDau, DotKetThuc, SoNgayCuaDot, TmaxCaoNhatCuaDot, TrangThaiDot FROM mart.vw_DotNangNong WHERE LaNgayDauDot = 1;
-- SELECT TOP (20) Ngay, Gio, MaDiem, LechLonNhat_C, Tep_NP FROM mart.vw_SoSanhNguon WHERE LechQua3Do = 1;
-- SELECT Nam, MaDiem, SoNgayMuaTo, SoNgayNangNong, TongTienChi FROM mart.vw_ThongKeNam ORDER BY Nam, MaDiem;
-- SELECT Nam, Thang, MaDiem, Nguon, ChenhLechMua_mm FROM mart.vw_BatThuongThang WHERE Nam = 2026;
-- SELECT TOP (20) Ngay, MaDiem, Nguon, SoGioCoSoLieu, DoTreHienTai_Gio FROM mart.vw_ChatLuongDuLieu ORDER BY Ngay DESC;
-- SELECT MaDiem, Nguon, GioQuanTrac_VN, NhietDo_C FROM mart.vw_ThoiTietHienTai;

GO
CREATE OR ALTER VIEW mart.vw_PhienBanHopDong
AS
SELECT ContractKey,ContractNo AS SoHopDong,CustomerName AS KhachHang,LocationCode AS MaDiem,
       ProductCode AS SanPham,InsuredAmountVND AS SoTienBaoHiem,
       ContractStartDate AS NgayBatDauBaoHiem, ContractEndDate AS NgayKetThucBaoHiem,
       EffectiveDate AS HieuLucTu,ExpiryDate AS HieuLucDen,IsCurrent AS HienHanh
FROM core.DimContract WHERE ContractKey>0;
GO
