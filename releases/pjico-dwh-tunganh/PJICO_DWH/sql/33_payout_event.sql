/* =====================================================================
   33_payout_event.sql
   Tính core.FactPayoutEvent (accumulating snapshot) từ FactWeatherDaily
   và DimContract.

   Gồm:
   - core.vRainDailyConfirmed : lượng mưa ngày OM/NP xoay thành cột, mưa xác nhận, trạng thái
   - core.vHeatDailyTmax      : Tmax ngày dùng cho sản phẩm NANG (METAR, thiếu hoặc > 50 km thì OM)
   - core.vHeatWave           : các đợt nắng nóng (gaps and islands), từ 3 ngày liên tiếp Tmax >= 37 °C
   - etl.usp_RefreshPayoutEvent : upsert FactPayoutEvent theo grain
                                  (ContractKey, EventType, EventStartDateKey)

   Quy tắc chi trả (mục 1 của đề):
   - MUA: mưa xác nhận = MIN(OM, NP); cả hai > 100 mm mới chi; chỉ một nguồn > 100 mm -> Cần thẩm định.
   - NANG: đợt >= 3 ngày Tmax >= 37 °C; đang diễn ra -> "Đang theo dõi", tỷ lệ cập nhật mỗi ngày;
           mỗi đợt chỉ 1 dòng, chi theo độ dài cuối cùng.
   - Sự kiện phải bắt đầu trong thời hạn hợp đồng; số tiền bảo hiểm lấy theo phiên bản
     có hiệu lực tại ngày bắt đầu sự kiện.
   - Tổng chi của một hợp đồng trong một năm không vượt 100% số tiền bảo hiểm.
   - Không xóa vật lý: sự kiện không còn thỏa điều kiện (dữ liệu sửa, hợp đồng có phiên bản mới)
     được đánh dấu "Đã hủy" và số tiền về 0.

   Chạy file này trước 05_mart_views.sql (View mart dùng 3 View hỗ trợ ở trên).
   ===================================================================== */
USE PJICO_DWH;
GO
SET QUOTED_IDENTIFIER ON;
GO

/* ---------------------------------------------------------------------
   1. Mưa ngày: OM và NP xoay thành cột
   Grain: 1 ngày × 1 điểm (LocationCode)
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW core.vRainDailyConfirmed
AS
WITH Pivoted AS (
    SELECT d.DateKey,
           l.LocationCode,
           MAX(CASE WHEN s.SourceCode = 'OM' THEN d.Precip_mm END) AS Rain_OM,
           MAX(CASE WHEN s.SourceCode = 'NP' THEN d.Precip_mm END) AS Rain_NP
    FROM core.FactWeatherDaily AS d
    JOIN core.DimSource   AS s ON s.SourceKey   = d.SourceKey
    JOIN core.DimLocation AS l ON l.LocationKey = d.LocationKey
    WHERE s.SourceCode IN ('OM', 'NP')
    GROUP BY d.DateKey, l.LocationCode
)
SELECT p.DateKey,
       p.LocationCode,
       p.Rain_OM,
       p.Rain_NP,
       CASE WHEN p.Rain_OM IS NOT NULL AND p.Rain_NP IS NOT NULL
            THEN CASE WHEN p.Rain_OM < p.Rain_NP THEN p.Rain_OM ELSE p.Rain_NP END
       END AS Rain_Confirmed,
       CASE
           WHEN p.Rain_OM > 100 AND p.Rain_NP > 100 THEN N'Kích hoạt'
           WHEN (p.Rain_OM > 100 AND p.Rain_NP IS NULL)
             OR (p.Rain_NP > 100 AND p.Rain_OM IS NULL) THEN N'Cần thẩm định'
           WHEN p.Rain_OM > 100 OR p.Rain_NP > 100 THEN N'Cần thẩm định'
           ELSE N'Không'
       END AS RainStatus
FROM Pivoted AS p;
GO

/* ---------------------------------------------------------------------
   2. Tmax ngày cho sản phẩm NANG
   Grain: 1 ngày × 1 điểm. Dùng METAR; ngày METAR thiếu (NULL vì < 20 giờ)
   hoặc điểm cách sân bay > 50 km thì dùng OM.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW core.vHeatDailyTmax
AS
WITH Pivoted AS (
    SELECT d.DateKey,
           l.LocationCode,
           MAX(l.DistanceToStationKm)                                 AS DistanceKm,
           MAX(CASE WHEN s.SourceCode = 'METAR' THEN d.Tmax_C END)     AS Tmax_METAR,
           MAX(CASE WHEN s.SourceCode = 'OM'    THEN d.Tmax_C END)     AS Tmax_OM
    FROM core.FactWeatherDaily AS d
    JOIN core.DimSource   AS s ON s.SourceKey   = d.SourceKey
    JOIN core.DimLocation AS l ON l.LocationKey = d.LocationKey
    WHERE s.SourceCode IN ('METAR', 'OM')
    GROUP BY d.DateKey, l.LocationCode
)
SELECT p.DateKey,
       dd.CalendarDate,
       p.LocationCode,
       p.Tmax_METAR,
       p.Tmax_OM,
       CASE WHEN p.DistanceKm <= 50 AND p.Tmax_METAR IS NOT NULL THEN p.Tmax_METAR ELSE p.Tmax_OM END AS Tmax_Used,
       CASE WHEN p.DistanceKm <= 50 AND p.Tmax_METAR IS NOT NULL THEN 'METAR'
            WHEN p.Tmax_OM IS NOT NULL THEN 'OM' END                                                AS Tmax_Source
FROM Pivoted AS p
JOIN core.DimDate AS dd ON dd.DateKey = p.DateKey;
GO

/* ---------------------------------------------------------------------
   3. Đợt nắng nóng (gaps and islands)
   Grain: 1 đợt × 1 điểm
   Ngày liên tiếp có cùng giá trị (CalendarDate - ROW_NUMBER) nên cùng nhóm.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW core.vHeatWave
AS
WITH Hot AS (
    SELECT h.LocationCode, h.CalendarDate, h.Tmax_Used,
           DATEADD(DAY,
                   -CAST(ROW_NUMBER() OVER (PARTITION BY h.LocationCode ORDER BY h.CalendarDate) AS INT),
                   h.CalendarDate) AS IslandId
    FROM core.vHeatDailyTmax AS h
    WHERE h.Tmax_Used >= 37
),
Islands AS (
    SELECT LocationCode,
           MIN(CalendarDate) AS StartDate,
           MAX(CalendarDate) AS EndDate,
           COUNT(*)          AS EventDays,
           MAX(Tmax_Used)    AS MaxTmax
    FROM Hot
    GROUP BY LocationCode, IslandId
    HAVING COUNT(*) >= 3
),
LastData AS (
    SELECT LocationCode, MAX(CalendarDate) AS LastDataDate
    FROM core.vHeatDailyTmax
    WHERE Tmax_Used IS NOT NULL
    GROUP BY LocationCode
)
SELECT i.LocationCode, i.StartDate, i.EndDate, i.EventDays, i.MaxTmax,
       CASE WHEN i.EndDate >= ld.LastDataDate THEN 1 ELSE 0 END AS IsOngoing
FROM Islands AS i
JOIN LastData AS ld ON ld.LocationCode = i.LocationCode;
GO

/* ---------------------------------------------------------------------
   4. Thủ tục upsert FactPayoutEvent
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE etl.usp_RefreshPayoutEvent
    @EmitResult bit=1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @BatchId INT;

    INSERT etl.BatchLog (JobName, StartedAt, Status, RowsRead, RowsInserted, RowsUpdated, RowsSkipped, RowsRejected)
    VALUES (N'usp_RefreshPayoutEvent', SYSUTCDATETIME(), 'RUNNING', 0, 0, 0, 0, 0);
    SET @BatchId = CONVERT(INT, SCOPE_IDENTITY());

    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @Lock int;
        EXEC @Lock=sys.sp_getapplock @Resource = N'PJICO:PAYOUT', @LockMode = 'Exclusive',
                               @LockOwner = 'Transaction', @LockTimeout = 30000;
        IF @Lock < 0 THROW 51232,'Could not lock payout refresh.',1;

        /* 4.1 Sự kiện thời tiết (chưa gắn hợp đồng) */
        CREATE TABLE #Events (
            EventType     VARCHAR(10)   NOT NULL,
            LocationCode  VARCHAR(10)   NOT NULL,
            StartDate     DATE          NOT NULL,
            EndDate       DATE          NOT NULL,
            EventDays     INT           NOT NULL,
            ConfirmedRain DECIMAL(10,3) NULL,
            MaxTemp       DECIMAL(6,2)  NULL,
            IsOngoing     BIT           NOT NULL,
            DetectedDate  DATE          NOT NULL,
            ClosedDate    DATE          NULL
        );

        INSERT #Events
        SELECT 'MUA', r.LocationCode, dd.CalendarDate, dd.CalendarDate, 1,
               r.Rain_Confirmed, NULL, 0, dd.CalendarDate, dd.CalendarDate
        FROM core.vRainDailyConfirmed AS r
        JOIN core.DimDate AS dd ON dd.DateKey = r.DateKey
        WHERE r.RainStatus = N'Kích hoạt';

        INSERT #Events
        SELECT 'NANG', w.LocationCode, w.StartDate, w.EndDate, w.EventDays,
               NULL, w.MaxTmax, w.IsOngoing,
               DATEADD(DAY, 2, w.StartDate),                              -- ngày thứ 3 thì phát hiện đợt
               CASE WHEN w.IsOngoing = 1 THEN NULL ELSE DATEADD(DAY, 1, w.EndDate) END
        FROM core.vHeatWave AS w;

        /* 4.2 Gắn hợp đồng (phiên bản có hiệu lực tại ngày bắt đầu), điểm, mức chi */
        SELECT e.*,
               c.ContractKey, c.ContractNo, c.InsuredAmountVND,
               loc.LocationKey,
               ISNULL(t.PayoutTierKey, -1) AS PayoutTierKey,
               t.PayoutRate,
               CAST(ISNULL(t.PayoutRate, 0) * c.InsuredAmountVND AS DECIMAL(18,2)) AS RawAmount
        INTO #Matched
        FROM #Events AS e
        JOIN core.DimContract AS c
          ON c.ContractKey > 0
         AND c.ProductCode  = e.EventType
         AND c.LocationCode = e.LocationCode
         AND e.StartDate BETWEEN c.ContractStartDate AND c.ContractEndDate
         AND e.StartDate >= c.EffectiveDate AND e.StartDate < c.ExpiryDate
        CROSS APPLY (
            SELECT TOP (1) l.LocationKey
            FROM core.DimLocation AS l
            WHERE l.LocationCode = e.LocationCode
              AND e.StartDate >= l.EffectiveDate AND e.StartDate < l.ExpiryDate
            ORDER BY l.EffectiveDate DESC
        ) AS loc
        OUTER APPLY (
            SELECT TOP (1) pt.PayoutTierKey, pt.PayoutRate
            FROM core.DimPayoutTier AS pt
            CROSS APPLY (SELECT CASE WHEN e.EventType = 'MUA' THEN e.ConfirmedRain
                                     ELSE CAST(e.EventDays AS DECIMAL(10,3)) END AS V) AS x
            WHERE pt.ProductCode = e.EventType
              AND (pt.MinThreshold IS NULL OR x.V > pt.MinThreshold OR (pt.MinInclusive = 1 AND x.V = pt.MinThreshold))
              AND (pt.MaxThreshold IS NULL OR x.V < pt.MaxThreshold OR (pt.MaxInclusive = 1 AND x.V = pt.MaxThreshold))
            ORDER BY pt.PayoutTierKey
        ) AS t;

        /* 4.3 Trần 100% số tiền bảo hiểm mỗi năm cho mỗi hợp đồng */
        WITH Ordered AS (
            SELECT m.*, YEAR(StartDate) AS EventYear,
                   ROW_NUMBER() OVER (PARTITION BY ContractNo,YEAR(StartDate)
                                      ORDER BY StartDate,EventType) AS EventSequence
            FROM #Matched m
        ), Paid AS (
            SELECT o.*,CONVERT(decimal(38,2),o.RawAmount) AS PaidToDate,
                   CONVERT(decimal(18,2),o.RawAmount) AS AmountPaid
            FROM Ordered o WHERE o.EventSequence=1
            UNION ALL
            SELECT o.*,CONVERT(decimal(38,2),p.PaidToDate+x.AmountPaid),
                   CONVERT(decimal(18,2),x.AmountPaid)
            FROM Ordered o JOIN Paid p ON p.ContractNo=o.ContractNo AND p.EventYear=o.EventYear
                                      AND o.EventSequence=p.EventSequence+1
            CROSS APPLY (VALUES (CASE WHEN p.PaidToDate>=o.InsuredAmountVND THEN 0
                                      WHEN p.PaidToDate+o.RawAmount>o.InsuredAmountVND
                                          THEN o.InsuredAmountVND-p.PaidToDate
                                      ELSE o.RawAmount END)) x(AmountPaid)
        )
        SELECT p.ContractNo                                              AS ContractNo_DD,
               p.EventType,
               CONVERT(INT, CONVERT(CHAR(8), p.StartDate, 112))          AS EventStartDateKey,
               CONVERT(INT, CONVERT(CHAR(8), p.EndDate, 112))            AS EventEndDateKey,
               CONVERT(INT, CONVERT(CHAR(8), p.DetectedDate, 112))       AS DetectedDateKey,
               ISNULL(CONVERT(INT, CONVERT(CHAR(8), p.ClosedDate, 112)), 19000101) AS ClosedDateKey,
               p.ContractKey, p.LocationKey, p.PayoutTierKey,
               p.EventDays,
               CAST(p.ConfirmedRain AS DECIMAL(10,3))                    AS ConfirmedRain_mm,
               CAST(p.MaxTemp AS DECIMAL(6,2))                           AS MaxTemp_C,
               CAST(p.PayoutRate AS DECIMAL(5,4))                        AS PayoutRate,
               CAST(p.AmountPaid AS DECIMAL(18,2)) AS PayoutAmount_VND,
               CAST(CASE WHEN p.IsOngoing = 1 THEN N'Đang theo dõi'
                         WHEN p.AmountPaid < p.RawAmount THEN N'Đã chốt - chạm trần năm'
                         ELSE N'Đã chốt' END AS NVARCHAR(30))            AS Status
        INTO #Source
        FROM Paid AS p OPTION (MAXRECURSION 0);

        /* 4.4 Upsert theo grain, không xóa vật lý */
        DECLARE @Read INT = (SELECT COUNT(*) FROM #Source), @Ins INT, @Upd INT, @Cancel INT;

        -- Cập nhật dòng đã có nhưng thay đổi (ví dụ đợt nắng dài thêm, trạng thái đổi)
        UPDATE tgt
        SET tgt.EventEndDateKey  = src.EventEndDateKey,
            tgt.DetectedDateKey  = src.DetectedDateKey,
            tgt.ClosedDateKey    = src.ClosedDateKey,
            tgt.LocationKey      = src.LocationKey,
            tgt.PayoutTierKey    = src.PayoutTierKey,
            tgt.EventDays        = src.EventDays,
            tgt.ConfirmedRain_mm = src.ConfirmedRain_mm,
            tgt.MaxTemp_C        = src.MaxTemp_C,
            tgt.PayoutRate       = src.PayoutRate,
            tgt.PayoutAmount_VND = src.PayoutAmount_VND,
            tgt.Status           = src.Status
        FROM core.FactPayoutEvent AS tgt WITH (UPDLOCK, HOLDLOCK)
        JOIN #Source AS src
          ON src.ContractKey = tgt.ContractKey
         AND src.EventType = tgt.EventType
         AND src.EventStartDateKey = tgt.EventStartDateKey
        WHERE EXISTS (
            SELECT src.EventEndDateKey, src.DetectedDateKey, src.ClosedDateKey, src.LocationKey,
                   src.PayoutTierKey, src.EventDays, src.ConfirmedRain_mm, src.MaxTemp_C,
                   src.PayoutRate, src.PayoutAmount_VND, src.Status
            EXCEPT
            SELECT tgt.EventEndDateKey, tgt.DetectedDateKey, tgt.ClosedDateKey, tgt.LocationKey,
                   tgt.PayoutTierKey, tgt.EventDays, tgt.ConfirmedRain_mm, tgt.MaxTemp_C,
                   tgt.PayoutRate, tgt.PayoutAmount_VND, tgt.Status);
        SET @Upd = @@ROWCOUNT;

        -- Chèn sự kiện mới
        INSERT core.FactPayoutEvent (ContractNo_DD, EventType, EventStartDateKey, EventEndDateKey,
                                     DetectedDateKey, ClosedDateKey, ContractKey, LocationKey, PayoutTierKey,
                                     EventDays, ConfirmedRain_mm, MaxTemp_C, PayoutRate, PayoutAmount_VND, Status)
        SELECT src.ContractNo_DD, src.EventType, src.EventStartDateKey, src.EventEndDateKey,
               src.DetectedDateKey, src.ClosedDateKey, src.ContractKey, src.LocationKey, src.PayoutTierKey,
               src.EventDays, src.ConfirmedRain_mm, src.MaxTemp_C, src.PayoutRate, src.PayoutAmount_VND, src.Status
        FROM #Source AS src
        WHERE NOT EXISTS (SELECT 1 FROM core.FactPayoutEvent AS tgt
                          WHERE tgt.ContractKey = src.ContractKey
                            AND tgt.EventType = src.EventType
                            AND tgt.EventStartDateKey = src.EventStartDateKey);
        SET @Ins = @@ROWCOUNT;

        -- Sự kiện không còn thỏa điều kiện: đánh dấu hủy, không xóa
        UPDATE tgt
        SET tgt.Status = N'Đã hủy', tgt.PayoutAmount_VND = 0
        FROM core.FactPayoutEvent AS tgt
        WHERE tgt.Status <> N'Đã hủy'
          AND NOT EXISTS (SELECT 1 FROM #Source AS src
                          WHERE src.ContractKey = tgt.ContractKey
                            AND src.EventType = tgt.EventType
                            AND src.EventStartDateKey = tgt.EventStartDateKey);
        SET @Cancel = @@ROWCOUNT;
        SET @Upd += @Cancel;

        UPDATE etl.BatchLog
        SET Status = 'SUCCESS', EndedAt = SYSUTCDATETIME(),
            RowsRead = @Read, RowsInserted = @Ins, RowsUpdated = @Upd,
            RowsSkipped = CASE WHEN @Read - @Ins - @Upd < 0 THEN 0 ELSE @Read - @Ins - @Upd END
        WHERE BatchId = @BatchId;

        COMMIT TRANSACTION;

        IF @EmitResult=1 SELECT @BatchId AS BatchId, @Read AS SuKien, @Ins AS ChenMoi, @Upd AS CapNhat;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        UPDATE etl.BatchLog SET Status = 'FAILED', EndedAt = SYSUTCDATETIME(), ErrorMessage = ERROR_MESSAGE()
        WHERE BatchId = @BatchId;
        THROW;
    END CATCH;
END;
GO

/* Chạy thử:
EXEC etl.usp_RefreshPayoutEvent;
SELECT * FROM core.FactPayoutEvent ORDER BY EventStartDateKey;
*/
