-- Dữ liệu mô phỏng để trình diễn dashboard Chi trả.
-- Chỉ chạy sau khi phục hồi bản sao vào PJICO_DWH_CHITRA_DEMO.
SET NOCOUNT ON;
SET XACT_ABORT ON;
IF DB_NAME() <> N'PJICO_DWH_CHITRA_DEMO'
    THROW 51270, N'Script này chỉ chạy trên PJICO_DWH_CHITRA_DEMO.', 1;

BEGIN TRANSACTION;

UPDATE d SET Precip_mm = sample.Rain_mm, HoursObserved = 24
FROM core.FactWeatherDaily AS d
JOIN core.DimLocation AS l ON l.LocationKey = d.LocationKey
JOIN core.DimSource AS s ON s.SourceKey = d.SourceKey
JOIN (VALUES
    (20250614, 'OM', 130), (20250614, 'NP', 120),
    (20250615, 'OM', 135), (20250615, 'NP', 125)
) AS sample(DateKey, SourceCode, Rain_mm)
    ON sample.DateKey = d.DateKey AND sample.SourceCode = s.SourceCode
WHERE l.LocationCode = 'N01-01';
IF @@ROWCOUNT <> 4
    THROW 51271, N'Bản sao thiếu các dòng tổng hợp ngày cho mẫu mưa.', 1;

-- Hai ngày mát ở hai đầu giúp tạo đúng một đợt dài năm ngày.
UPDATE d SET Tmax_C = CASE WHEN d.DateKey IN (20250609, 20250615) THEN 34 ELSE 38 END,
             Tmin_C = 26, Tavg_C = 31, HoursObserved = 24
FROM core.FactWeatherDaily AS d
JOIN core.DimLocation AS l ON l.LocationKey = d.LocationKey
JOIN core.DimSource AS s ON s.SourceKey = d.SourceKey
WHERE l.LocationCode = 'N01-02' AND s.SourceCode IN ('OM', 'METAR')
  AND d.DateKey BETWEEN 20250609 AND 20250615;
IF @@ROWCOUNT <> 14
    THROW 51272, N'Bản sao thiếu các dòng tổng hợp ngày cho mẫu nắng.', 1;

EXEC etl.usp_RefreshPayoutEvent;

IF (SELECT COUNT(*) FROM mart.vw_ChiTra
    WHERE (SoHopDong = 'PJ-N01-0001' AND NgayBatDau = '20250614' AND SoTienChi = 40000000)
       OR (SoHopDong = 'PJ-N01-0001' AND NgayBatDau = '20250615' AND SoTienChi = 60000000)
       OR (SoHopDong = 'PJ-N01-0002' AND NgayBatDau = '20250610' AND SoNgay = 5 AND SoTienChi = 37500000)
   ) <> 3
    THROW 51273, N'Kết quả demo không khớp ba sự kiện dự kiến.', 1;

COMMIT TRANSACTION;

SELECT SoHopDong, LoaiSuKien, NgayBatDau, NgayKetThuc, SoNgay, SoTienChi
FROM mart.vw_ChiTra ORDER BY NgayBatDau, SoHopDong;
