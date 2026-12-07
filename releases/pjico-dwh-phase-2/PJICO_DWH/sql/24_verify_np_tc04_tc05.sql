USE PJICO_DWH_NP_TC04_TC05_20261206;
GO
SET NOCOUNT ON;

DECLARE @LateBatch int, @NullBatch int;
SELECT @LateBatch=BatchId FROM etl.FileLog
WHERE SourceCode='NP' AND FileName=N'np_N01-01_20210101_20210102_20210105T0000.csv' AND Status='LOADED';
SELECT @NullBatch=BatchId FROM etl.FileLog
WHERE SourceCode='NP' AND FileName=N'np_N01-01_20210101_20210101_20210106T0000.csv' AND Status='LOADED';

IF NOT EXISTS (SELECT 1 FROM etl.BatchLog WHERE BatchId=@LateBatch
    AND Status='SUCCESS' AND RowsRead=25 AND RowsUpdated=24 AND RowsInserted=0 AND RowsSkipped=1)
    THROW 51204, 'TC04 did not update the 24 previously missing observations.', 1;
IF NOT EXISTS (SELECT 1 FROM etl.BatchLog WHERE BatchId=@NullBatch
    AND Status='SUCCESS' AND RowsRead=2 AND RowsUpdated=1 AND RowsInserted=0 AND RowsSkipped=1)
    THROW 51205, 'TC05 row counters do not match the expected changes.', 1;

IF (SELECT COUNT(*) FROM core.FactWeatherHourly h
    JOIN core.DimLocation l ON l.LocationKey=h.LocationKey AND l.LocationCode='N01-01'
    JOIN core.DimSource s ON s.SourceKey=h.SourceKey AND s.SourceCode='NP'
    WHERE h.DateKey=20210102 AND h.Temperature_C IS NOT NULL AND h.Humidity_Pct IS NOT NULL
      AND h.Precip_mm IS NOT NULL AND h.WindSpeed_ms IS NOT NULL) <> 24
    THROW 51204, 'TC04 daily grain must contain 24 populated hourly facts.', 1;

IF NOT EXISTS (
    SELECT 1 FROM core.FactWeatherHourly h
    JOIN core.DimLocation l ON l.LocationKey=h.LocationKey AND l.LocationCode='N01-01'
    JOIN core.DimSource s ON s.SourceKey=h.SourceKey AND s.SourceCode='NP'
    WHERE h.ObservationUtc='2021-01-01T17:00:00' AND h.BatchId_DD=@LateBatch
      AND h.Temperature_C=10 AND h.Humidity_Pct=70 AND h.Precip_mm=1.25 AND h.WindSpeed_ms=3.5
)
    THROW 51205, 'TC05 all-missing input changed a stored observation.', 1;
IF NOT EXISTS (
    SELECT 1 FROM core.FactWeatherHourly h
    JOIN core.DimLocation l ON l.LocationKey=h.LocationKey AND l.LocationCode='N01-01'
    JOIN core.DimSource s ON s.SourceKey=h.SourceKey AND s.SourceCode='NP'
    WHERE h.ObservationUtc='2021-01-01T18:00:00' AND h.BatchId_DD=@NullBatch
      AND h.Temperature_C=11 AND h.Humidity_Pct=85 AND h.Precip_mm=1.25 AND h.WindSpeed_ms=3.5
)
    THROW 51205, 'TC05 mixed input did not preserve old values and update only humidity.', 1;
IF NOT EXISTS (
    SELECT 1 FROM core.FactWeatherDaily d
    JOIN core.DimLocation l ON l.LocationKey=d.LocationKey AND l.LocationCode='N01-01'
    JOIN core.DimSource s ON s.SourceKey=d.SourceKey AND s.SourceCode='NP'
    WHERE d.DateKey=20210102 AND d.HoursObserved=24 AND d.Tmax_C=33 AND d.Tmin_C=10
      AND d.Tavg_C=21.50 AND d.Precip_mm=30
)
    THROW 51204, 'Daily aggregates are incorrect after TC04/TC05.', 1;
IF NOT EXISTS (SELECT 1 FROM etl.Watermark WHERE SourceCode='NP' AND LocationCode='N01-01'
    AND LastDataUtc='2021-01-02T16:00:00' AND LastSuccessBatchId=@LateBatch)
    THROW 51204, 'NP watermark is incorrect or advanced after replay.', 1;

SELECT BatchId,Status,RowsRead,RowsInserted,RowsUpdated,RowsSkipped,RowsRejected
FROM etl.BatchLog WHERE BatchId IN (@LateBatch,@NullBatch) ORDER BY BatchId;
SELECT d.DateKey,d.Tmax_C,d.Tmin_C,d.Tavg_C,d.Precip_mm,d.HoursObserved
FROM core.FactWeatherDaily d
JOIN core.DimLocation l ON l.LocationKey=d.LocationKey AND l.LocationCode='N01-01'
JOIN core.DimSource s ON s.SourceKey=d.SourceKey AND s.SourceCode='NP'
WHERE d.DateKey=20210102;
