-- Executed by FINALIZE_OM_BATCH within its SQL transaction.
SET NOCOUNT ON;
DECLARE @BatchId int = ?;
DECLARE @SourceKey int = (SELECT SourceKey FROM core.DimSource WHERE SourceCode='OM');
IF @SourceKey IS NULL THROW 51225, 'Missing source OM in core.DimSource.', 1;

WITH BatchLocations AS (
    SELECT DISTINCT l.LocationCode
    FROM etl.FileLog f
    JOIN core.DimLocation l ON CHARINDEX(N'om_' + l.LocationCode + N'_',f.FileName)=1
    WHERE f.SourceCode='OM' AND f.BatchId=@BatchId AND f.Status='LOADED'
),
AffectedDays AS (
    -- Revisit the loaded location so retries also pick up hourly rows committed
    -- by a prior attempt. Backfill any days that predate this daily step.
    SELECT DISTINCT h.DateKey,h.LocationKey
    FROM core.FactWeatherHourly h
    JOIN core.DimLocation l ON l.LocationKey=h.LocationKey
    WHERE h.SourceKey=@SourceKey
      AND (h.BatchId_DD=@BatchId
        OR EXISTS (SELECT 1 FROM BatchLocations b WHERE b.LocationCode=l.LocationCode)
        OR NOT EXISTS (
          SELECT 1 FROM core.FactWeatherDaily d
          WHERE d.DateKey=h.DateKey AND d.LocationKey=h.LocationKey AND d.SourceKey=@SourceKey
        ))
)
SELECT h.DateKey,h.LocationKey,MAX(h.Temperature_C) AS Tmax_C,MIN(h.Temperature_C) AS Tmin_C,
       CAST(AVG(h.Temperature_C) AS decimal(6,2)) AS Tavg_C,SUM(h.Precip_mm) AS Precip_mm,
       SUM(CASE WHEN h.Temperature_C IS NOT NULL OR h.Dewpoint_C IS NOT NULL OR h.Humidity_Pct IS NOT NULL
                  OR h.Precip_mm IS NOT NULL OR h.WindSpeed_ms IS NOT NULL THEN 1 ELSE 0 END) AS HoursObserved
INTO #OmDailyRefresh
FROM core.FactWeatherHourly h
JOIN AffectedDays t ON t.DateKey=h.DateKey AND t.LocationKey=h.LocationKey
WHERE h.SourceKey=@SourceKey
GROUP BY h.DateKey,h.LocationKey;

UPDATE #OmDailyRefresh
SET Tmax_C=NULL,Tmin_C=NULL,Tavg_C=NULL,Precip_mm=NULL
WHERE HoursObserved<20;

UPDATE d SET Tmax_C=a.Tmax_C,Tmin_C=a.Tmin_C,Tavg_C=a.Tavg_C,Precip_mm=a.Precip_mm,HoursObserved=a.HoursObserved
FROM core.FactWeatherDaily d
JOIN #OmDailyRefresh a ON a.DateKey=d.DateKey AND a.LocationKey=d.LocationKey
WHERE d.SourceKey=@SourceKey
  AND EXISTS (SELECT a.Tmax_C,a.Tmin_C,a.Tavg_C,a.Precip_mm,a.HoursObserved
              EXCEPT SELECT d.Tmax_C,d.Tmin_C,d.Tavg_C,d.Precip_mm,d.HoursObserved);

INSERT core.FactWeatherDaily (DateKey,LocationKey,SourceKey,Tmax_C,Tmin_C,Tavg_C,Precip_mm,HoursObserved)
SELECT a.DateKey,a.LocationKey,@SourceKey,a.Tmax_C,a.Tmin_C,a.Tavg_C,a.Precip_mm,a.HoursObserved
FROM #OmDailyRefresh a
WHERE NOT EXISTS (
    SELECT 1 FROM core.FactWeatherDaily d WITH (UPDLOCK,HOLDLOCK)
    WHERE d.DateKey=a.DateKey AND d.LocationKey=a.LocationKey AND d.SourceKey=@SourceKey
);
