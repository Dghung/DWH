-- Recalculate all daily facts from the hourly grain after applying the 20-hour rule.
SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRANSACTION;

WITH Daily AS (
    SELECT DateKey,LocationKey,SourceKey,
           MAX(Temperature_C) AS Tmax_C, MIN(Temperature_C) AS Tmin_C,
           CAST(AVG(Temperature_C) AS decimal(6,2)) AS Tavg_C,
           SUM(Precip_mm) AS Precip_mm,
           SUM(CASE WHEN Temperature_C IS NOT NULL OR Dewpoint_C IS NOT NULL
                    OR Humidity_Pct IS NOT NULL OR Precip_mm IS NOT NULL
                    OR WindSpeed_ms IS NOT NULL THEN 1 ELSE 0 END) AS HoursObserved
    FROM core.FactWeatherHourly WITH (HOLDLOCK)
    GROUP BY DateKey,LocationKey,SourceKey
)
SELECT DateKey,LocationKey,SourceKey,
       CASE WHEN HoursObserved>=20 THEN Tmax_C END AS Tmax_C,
       CASE WHEN HoursObserved>=20 THEN Tmin_C END AS Tmin_C,
       CASE WHEN HoursObserved>=20 THEN Tavg_C END AS Tavg_C,
       CASE WHEN HoursObserved>=20 THEN Precip_mm END AS Precip_mm,
       HoursObserved
INTO #RebuiltDaily
FROM Daily;

CREATE UNIQUE CLUSTERED INDEX IX_RebuiltDaily_Grain ON #RebuiltDaily(DateKey,LocationKey,SourceKey);

DECLARE @Updated int, @Inserted int;
UPDATE target
SET Tmax_C=source.Tmax_C,Tmin_C=source.Tmin_C,Tavg_C=source.Tavg_C,
    Precip_mm=source.Precip_mm,HoursObserved=source.HoursObserved
FROM core.FactWeatherDaily AS target
JOIN #RebuiltDaily AS source
  ON source.DateKey=target.DateKey AND source.LocationKey=target.LocationKey AND source.SourceKey=target.SourceKey
WHERE EXISTS (
    SELECT source.Tmax_C,source.Tmin_C,source.Tavg_C,source.Precip_mm,source.HoursObserved
    EXCEPT
    SELECT target.Tmax_C,target.Tmin_C,target.Tavg_C,target.Precip_mm,target.HoursObserved
);
SET @Updated=@@ROWCOUNT;

INSERT core.FactWeatherDaily(DateKey,LocationKey,SourceKey,Tmax_C,Tmin_C,Tavg_C,Precip_mm,HoursObserved)
SELECT DateKey,LocationKey,SourceKey,Tmax_C,Tmin_C,Tavg_C,Precip_mm,HoursObserved
FROM #RebuiltDaily AS source
WHERE NOT EXISTS (
    SELECT 1 FROM core.FactWeatherDaily AS target WITH (UPDLOCK,HOLDLOCK)
    WHERE source.DateKey=target.DateKey AND source.LocationKey=target.LocationKey AND source.SourceKey=target.SourceKey
);
SET @Inserted=@@ROWCOUNT;

IF EXISTS (
    SELECT 1 FROM core.FactWeatherDaily
    WHERE HoursObserved<20
      AND (Tmax_C IS NOT NULL OR Tmin_C IS NOT NULL OR Tavg_C IS NOT NULL OR Precip_mm IS NOT NULL)
) THROW 51228,'Daily facts below 20 observed hours still have published measures.',1;

COMMIT TRANSACTION;

SELECT @Updated AS DailyRowsUpdated,@Inserted AS DailyRowsInserted;
SELECT s.SourceCode,COUNT_BIG(*) AS DailyRows,
       SUM(CASE WHEN d.HoursObserved<20 THEN 1 ELSE 0 END) AS Below20,
       SUM(CASE WHEN d.HoursObserved=19 THEN 1 ELSE 0 END) AS Exactly19,
       SUM(CASE WHEN d.HoursObserved=20 THEN 1 ELSE 0 END) AS Exactly20
FROM core.FactWeatherDaily AS d
JOIN core.DimSource AS s ON s.SourceKey=d.SourceKey
GROUP BY s.SourceCode ORDER BY s.SourceCode;
