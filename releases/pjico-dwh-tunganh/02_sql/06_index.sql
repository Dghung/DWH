/* =====================================================================
   06_index.sql
   Minh chứng dòng 47–48 của ma trận: index B-tree trên khóa grain và
   cột hay lọc; columnstore index trên FactWeatherHourly; thời gian truy
   vấn trước và sau.
   Index đã được tạo trong DDL Fact (03_fact). Script này:
     1. Liệt kê index hiện có.
     2. Đo cùng một truy vấn phân tích KHÔNG dùng và CÓ dùng columnstore
        (dùng gợi ý IGNORE_NONCLUSTERED_COLUMNSTORE_INDEX, không cần xóa index).
     3. Đo truy vấn tra cứu theo khóa grain (index seek B-tree).
   Cách chụp minh chứng: trong SSMS bật "Include Actual Execution Plan"
   (Ctrl+M), chạy từng khối, chụp tab Messages (CPU time, elapsed time,
   logical reads) và tab Execution plan.
   ===================================================================== */
USE PJICO_DWH;
GO

/* 1. Danh sách index trên các Fact */
SELECT OBJECT_SCHEMA_NAME(i.object_id) + '.' + OBJECT_NAME(i.object_id) AS BangFact,
       i.name AS TenIndex, i.type_desc AS LoaiIndex, i.is_unique AS DuyNhat,
       i.has_filter AS CoLoc, i.filter_definition AS DieuKienLoc,
       STRING_AGG(c.name, ', ') WITHIN GROUP (ORDER BY ic.key_ordinal, ic.index_column_id) AS CacCot
FROM sys.indexes AS i
JOIN sys.index_columns AS ic ON ic.object_id = i.object_id AND ic.index_id = i.index_id
JOIN sys.columns AS c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
WHERE i.object_id IN (OBJECT_ID('core.FactWeatherHourly'), OBJECT_ID('core.FactWeatherDaily'),
                      OBJECT_ID('core.FactPayoutEvent'), OBJECT_ID('core.DimLocation'),
                      OBJECT_ID('core.DimContract'))
  AND i.type > 0
GROUP BY i.object_id, i.name, i.type_desc, i.is_unique, i.has_filter, i.filter_definition
ORDER BY BangFact, TenIndex;
GO

SET STATISTICS TIME ON;
SET STATISTICS IO ON;
GO

/* 2a. TRƯỚC: truy vấn phân tích, bỏ qua columnstore -> đọc rowstore */
PRINT N'=== 2a. Không dùng columnstore ===';
SELECT d.YearNumber, d.MonthNumber, s.SourceCode,
       COUNT_BIG(*)         AS SoGio,
       SUM(f.Precip_mm)     AS TongMua,
       AVG(f.Temperature_C) AS NhietTB,
       MAX(f.Temperature_C) AS NhietMax
FROM core.FactWeatherHourly AS f
JOIN core.DimDate   AS d ON d.DateKey = f.DateKey
JOIN core.DimSource AS s ON s.SourceKey = f.SourceKey
GROUP BY d.YearNumber, d.MonthNumber, s.SourceCode
OPTION (IGNORE_NONCLUSTERED_COLUMNSTORE_INDEX);
GO

/* 2b. SAU: cùng truy vấn, cho phép dùng columnstore (chế độ batch) */
PRINT N'=== 2b. Có columnstore ===';
SELECT d.YearNumber, d.MonthNumber, s.SourceCode,
       COUNT_BIG(*)         AS SoGio,
       SUM(f.Precip_mm)     AS TongMua,
       AVG(f.Temperature_C) AS NhietTB,
       MAX(f.Temperature_C) AS NhietMax
FROM core.FactWeatherHourly AS f WITH (INDEX(NCCI_FactWeatherHourly))
JOIN core.DimDate   AS d ON d.DateKey = f.DateKey
JOIN core.DimSource AS s ON s.SourceKey = f.SourceKey
GROUP BY d.YearNumber, d.MonthNumber, s.SourceCode;
GO

/* 3. Tra cứu 1 giờ theo khóa grain: phải là Index Seek trên unique index grain */
PRINT N'=== 3. Tra cứu theo khóa grain ===';
DECLARE @k INT = (SELECT TOP (1) LocationKey FROM core.DimLocation WHERE LocationKey > 0 AND IsCurrent = 1);
SELECT f.DateKey, f.HourKey, f.LocationKey, f.SourceKey, f.Temperature_C, f.Precip_mm
FROM core.FactWeatherHourly AS f
WHERE f.DateKey = 20240907 AND f.HourKey = 12 AND f.LocationKey = @k;
GO

SET STATISTICS TIME OFF;
SET STATISTICS IO OFF;
GO
/* Ghi vào báo cáo: bảng so sánh CPU time, elapsed time, logical reads của 2a và 2b,
   kèm ảnh kế hoạch thực thi (2a: Index Scan/Clustered Index Scan, 2b: Columnstore Index Scan, Batch mode). */
