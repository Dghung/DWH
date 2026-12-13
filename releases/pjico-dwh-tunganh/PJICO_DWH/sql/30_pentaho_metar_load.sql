-- Prepare candidates and finalize the batch on Pentaho's shared transaction.
SET NOCOUNT ON;
DECLARE @Batch int,@FileName nvarchar(260),@Hash char(40),@Size bigint,@Feed varchar(10),@Retrieved datetime2(0);
SELECT @Batch=BatchId,@FileName=FileName,@Hash=FileHash,@Size=FileSize,@Feed=Feed,@Retrieved=Retrieved FROM #NativeRun;
DECLARE @Source int=(SELECT SourceKey FROM #NativeRun);
DECLARE @Channel nvarchar(20)=CASE WHEN @Feed='AWC' THEN N'Định kỳ' ELSE N'Lịch sử' END;
DECLARE @LoadDate int=CONVERT(int,CONVERT(char(8),DATEADD(hour,7,SYSUTCDATETIME()),112));
DECLARE @Previous bigint=(SELECT FileId FROM etl.FileLog WHERE SourceCode=@Feed AND FileHash=@Hash);
DECLARE @FirstUtc datetime2(0)=(SELECT MIN(Observed) FROM #MetarInput);
DECLARE @LastUtc datetime2(0)=(SELECT MAX(Observed) FROM #MetarInput);
IF @Previous IS NULL
    INSERT etl.FileLog(SourceCode,FileName,FileHash,FileSize,WindowFromUtc,WindowToUtc,DownloadedAt,Status,BatchId,RowsRead)
    VALUES(@Feed,@FileName,@Hash,@Size,@FirstUtc,@LastUtc,SYSUTCDATETIME(),'NEW',@Batch,0);
ELSE
    UPDATE etl.FileLog SET FileName=@FileName,Status='NEW',BatchId=@Batch,RowsRead=0,
           WindowFromUtc=@FirstUtc,WindowToUtc=@LastUtc WHERE FileId=@Previous;
INSERT etl.RejectLog(BatchId,SourceCode,FileName,RowContent,Reason)
SELECT @Batch,@Feed,@FileName,RowContent,Reason FROM #NativeReject;
DECLARE @Read int;
    IF OBJECT_ID('etl.MetarSelection','U') IS NULL
        CREATE TABLE etl.MetarSelection (
            StationIcao varchar(4) NOT NULL, ObservationUtc datetime2(0) NOT NULL,
            ReportMinute tinyint NOT NULL, IsCorrection bit NOT NULL, IsPeriodic bit NOT NULL,
            RetrievedUtc datetime2(0) NOT NULL, BatchId int NOT NULL,
            CONSTRAINT PK_MetarSelection PRIMARY KEY(StationIcao,ObservationUtc)
        );
    IF ISNULL(@Source,0)<=0 THROW 51226,'Missing source METAR in DimSource.',1;

    SELECT r.*,DATETRUNC(hour,r.Observed) AS ObservationUtc,
        CASE WHEN DATEPART(minute,r.Observed)=0 THEN 4 ELSE 0 END
            +CASE WHEN r.IsCorrection=1 THEN 2 ELSE 0 END
            +CASE WHEN @Feed='AWC' THEN 1 ELSE 0 END AS Priority
    INTO #Reports FROM #MetarInput r
    WHERE DATEPART(minute,r.Observed) IN (0,30);
    IF NOT EXISTS (SELECT 1 FROM #Reports) THROW 51226,'No METAR reports at minute 00 or 30.',1;

    IF EXISTS (SELECT 1 FROM #Reports r WHERE NOT EXISTS (
        SELECT 1 FROM core.DimLocation l WHERE l.StationIcao=r.StationIcao
         AND CONVERT(date,DATEADD(hour,7,r.ObservationUtc))>=l.EffectiveDate
         AND CONVERT(date,DATEADD(hour,7,r.ObservationUtc))<l.ExpiryDate
    )) THROW 51226,'A METAR station/date has no effective DimLocation mapping.',1;

    SELECT @Read=COALESCE(SUM(r.InputCount),0) FROM #Reports r JOIN core.DimLocation l ON l.StationIcao=r.StationIcao
        AND CONVERT(date,DATEADD(hour,7,r.ObservationUtc))>=l.EffectiveDate
        AND CONVERT(date,DATEADD(hour,7,r.ObservationUtc))<l.ExpiryDate;

    WITH Ranked AS (
        SELECT r.*,1 AS rn
        FROM #Reports r
    )
    SELECT r.*,CONVERT(tinyint,DATEPART(minute,r.Observed)) AS ReportMinute
    INTO #Winner
    FROM Ranked r LEFT JOIN etl.MetarSelection old ON old.StationIcao=r.StationIcao AND old.ObservationUtc=r.ObservationUtc
    CROSS APPLY (SELECT CASE WHEN old.ReportMinute=0 THEN 4 ELSE 0 END
                    +CASE WHEN old.IsCorrection=1 THEN 2 ELSE 0 END
                    +CASE WHEN old.IsPeriodic=1 THEN 1 ELSE 0 END AS PreviousPriority) p
    WHERE r.rn=1 AND (old.StationIcao IS NULL OR
        ((@Feed='AWC' OR old.IsPeriodic=0) AND
            (r.Priority>p.PreviousPriority OR
             (r.Priority=p.PreviousPriority AND @Retrieved>=old.RetrievedUtc))));

    SELECT w.ObservationUtc,l.LocationKey,k.DateKey,k.HourKey,f.FactWeatherHourlyKey,
        COALESCE(w.Temp,f.Temperature_C) AS Temp,COALESCE(w.Dew,f.Dewpoint_C) AS Dew,
        COALESCE(w.Rh,f.Humidity_Pct) AS Rh,COALESCE(w.Rain,f.Precip_mm) AS Rain,
        COALESCE(w.Wind,f.WindSpeed_ms) AS Wind,
        CASE WHEN w.IsCorrection=1 THEN N'Sửa - COR' ELSE N'Gốc' END AS MessageType
    INTO #Effective
    FROM #Winner w
    CROSS APPLY (SELECT DATEADD(hour,7,w.ObservationUtc) AS LocalTime) v
    CROSS APPLY (SELECT CONVERT(int,CONVERT(char(8),v.LocalTime,112)) AS DateKey,DATEPART(hour,v.LocalTime) AS HourKey) k
    JOIN core.DimLocation l ON l.StationIcao=w.StationIcao AND CONVERT(date,v.LocalTime)>=l.EffectiveDate
                           AND CONVERT(date,v.LocalTime)<l.ExpiryDate
    LEFT JOIN core.FactWeatherHourly f ON f.SourceKey=@Source AND f.LocationKey=l.LocationKey
                                      AND f.DateKey=k.DateKey AND f.HourKey=k.HourKey;

    ALTER TABLE #Effective ADD Completeness nvarchar(30) NULL;
    UPDATE #Effective SET Completeness=CASE WHEN Temp IS NOT NULL AND Dew IS NOT NULL
        AND Rh IS NOT NULL AND Rain IS NOT NULL AND Wind IS NOT NULL THEN N'Đủ' ELSE N'Thiếu một phần' END;
SELECT e.DateKey,e.HourKey,e.LocationKey,@Source AS SourceKey,@LoadDate AS LoadDateKey,
       e.Temp AS Temperature_C,e.Dew AS Dewpoint_C,e.Rh AS Humidity_Pct,e.Rain AS Precip_mm,e.Wind AS WindSpeed_ms,
       @Batch AS BatchId_DD,e.ObservationUtc,SYSUTCDATETIME() AS UpdatedAt,
       @Channel AS ChannelName,e.MessageType,e.Completeness AS CompletenessLevel,
       CASE WHEN e.FactWeatherHourlyKey IS NULL THEN 'I' ELSE 'U' END AS Action
INTO #NativeChanges
FROM #Effective e LEFT JOIN core.FactWeatherHourly f ON f.FactWeatherHourlyKey=e.FactWeatherHourlyKey
LEFT JOIN core.DimDataFlag oldFlag ON oldFlag.DataFlagKey=f.DataFlagKey
WHERE f.FactWeatherHourlyKey IS NULL OR EXISTS (
    SELECT e.Temp,e.Dew,e.Rh,e.Rain,e.Wind,e.ObservationUtc,@Channel,e.MessageType,e.Completeness
    EXCEPT SELECT f.Temperature_C,f.Dewpoint_C,f.Humidity_Pct,f.Precip_mm,f.WindSpeed_ms,f.ObservationUtc,
                  oldFlag.ChannelName,oldFlag.MessageType,oldFlag.CompletenessLevel
);
-- Seed new flag combinations on the shared transaction. SQL Server returns an
-- identity result set for inserts, which Pentaho's Combination lookup expects
-- to read through its lookup path. The transformation resolves the surrogate key.
INSERT core.DimDataFlag(ChannelName,MessageType,CompletenessLevel)
SELECT DISTINCT c.ChannelName,c.MessageType,c.CompletenessLevel
FROM #NativeChanges c
WHERE NOT EXISTS (
    SELECT 1 FROM core.DimDataFlag d WITH (UPDLOCK,HOLDLOCK)
    WHERE d.ChannelName=c.ChannelName AND d.MessageType=c.MessageType AND d.CompletenessLevel=c.CompletenessLevel
);
SELECT * FROM #NativeChanges;

-- PENTAHO_FINALIZE
SET NOCOUNT ON;
DECLARE @Batch int,@FileName nvarchar(260),@Hash char(40),@Size bigint,@Feed varchar(10),@Retrieved datetime2(0);
SELECT @Batch=BatchId,@FileName=FileName,@Hash=FileHash,@Size=FileSize,@Feed=Feed,@Retrieved=Retrieved FROM #NativeRun;
DECLARE @Source int=(SELECT SourceKey FROM #NativeRun);
DECLARE @Channel nvarchar(20)=CASE WHEN @Feed='AWC' THEN N'Định kỳ' ELSE N'Lịch sử' END;
DECLARE @LoadDate int=CONVERT(int,CONVERT(char(8),DATEADD(hour,7,SYSUTCDATETIME()),112));
DECLARE @Read int=(
    SELECT COALESCE(SUM(r.InputCount),0) FROM #Reports r JOIN core.DimLocation l ON l.StationIcao=r.StationIcao
        AND CONVERT(date,DATEADD(hour,7,r.ObservationUtc))>=l.EffectiveDate
        AND CONVERT(date,DATEADD(hour,7,r.ObservationUtc))<l.ExpiryDate
);
DECLARE @Daily int, @LastDataUtc datetime2(0);
IF EXISTS (
    SELECT 1 FROM #NativeChanges c
    WHERE NOT EXISTS (SELECT 1 FROM core.FactWeatherHourly h
                      WHERE h.DateKey=c.DateKey AND h.HourKey=c.HourKey AND h.LocationKey=c.LocationKey
                        AND h.SourceKey=c.SourceKey AND h.BatchId_DD=@Batch)
) THROW 51230,'Insert/Update did not write all prepared weather rows.',1;
SELECT DateKey,LocationKey INTO #Changed FROM #NativeChanges;
    UPDATE st SET ReportMinute=w.ReportMinute,IsCorrection=w.IsCorrection,
        IsPeriodic=CASE WHEN @Feed='AWC' THEN 1 ELSE 0 END,RetrievedUtc=@Retrieved,BatchId=@Batch
    FROM etl.MetarSelection st JOIN #Winner w ON w.StationIcao=st.StationIcao AND w.ObservationUtc=st.ObservationUtc;
    INSERT etl.MetarSelection(StationIcao,ObservationUtc,ReportMinute,IsCorrection,IsPeriodic,RetrievedUtc,BatchId)
    SELECT w.StationIcao,w.ObservationUtc,w.ReportMinute,w.IsCorrection,
        CASE WHEN @Feed='AWC' THEN 1 ELSE 0 END,@Retrieved,@Batch
    FROM #Winner w WHERE NOT EXISTS (SELECT 1 FROM etl.MetarSelection st
        WHERE st.StationIcao=w.StationIcao AND st.ObservationUtc=w.ObservationUtc);

    SELECT h.DateKey,h.LocationKey,MAX(h.Temperature_C) AS Tmax,MIN(h.Temperature_C) AS Tmin,
        CAST(AVG(h.Temperature_C) AS decimal(6,2)) AS Tavg,SUM(h.Precip_mm) AS Rain,
        SUM(CASE WHEN h.Temperature_C IS NOT NULL OR h.Dewpoint_C IS NOT NULL OR h.Humidity_Pct IS NOT NULL
                  OR h.Precip_mm IS NOT NULL OR h.WindSpeed_ms IS NOT NULL THEN 1 ELSE 0 END) AS Hours
    INTO #Daily
    FROM core.FactWeatherHourly h JOIN (SELECT DISTINCT DateKey,LocationKey FROM #Changed) c
        ON c.DateKey=h.DateKey AND c.LocationKey=h.LocationKey
    WHERE h.SourceKey=@Source GROUP BY h.DateKey,h.LocationKey;
    UPDATE #Daily
    SET Tmax=NULL,Tmin=NULL,Tavg=NULL,Rain=NULL
    WHERE Hours<20;
    SELECT @Daily=COUNT(*) FROM #Daily;
    UPDATE d SET Tmax_C=a.Tmax,Tmin_C=a.Tmin,Tavg_C=a.Tavg,Precip_mm=a.Rain,HoursObserved=a.Hours
    FROM core.FactWeatherDaily d JOIN #Daily a ON a.DateKey=d.DateKey AND a.LocationKey=d.LocationKey
    WHERE d.SourceKey=@Source;
    INSERT core.FactWeatherDaily(DateKey,LocationKey,SourceKey,Tmax_C,Tmin_C,Tavg_C,Precip_mm,HoursObserved)
    SELECT DateKey,LocationKey,@Source,Tmax,Tmin,Tavg,Rain,Hours FROM #Daily a
    WHERE NOT EXISTS (SELECT 1 FROM core.FactWeatherDaily d
        WHERE d.DateKey=a.DateKey AND d.LocationKey=a.LocationKey AND d.SourceKey=@Source);

    SELECT l.LocationCode,MAX(e.ObservationUtc) AS LastDataUtc INTO #Watermark
    FROM #Effective e JOIN core.DimLocation l ON l.LocationKey=e.LocationKey
    WHERE e.Temp IS NOT NULL OR e.Dew IS NOT NULL OR e.Rh IS NOT NULL OR e.Rain IS NOT NULL OR e.Wind IS NOT NULL
    GROUP BY l.LocationCode;
    UPDATE w SET LastDataUtc=a.LastDataUtc,LastSuccessBatchId=@Batch,UpdatedAt=SYSUTCDATETIME()
    FROM etl.Watermark w JOIN #Watermark a ON a.LocationCode=w.LocationCode
    WHERE w.SourceCode=@Feed AND (w.LastDataUtc IS NULL OR w.LastDataUtc<a.LastDataUtc);
    INSERT etl.Watermark(SourceCode,LocationCode,LastDataUtc,LastSuccessBatchId)
    SELECT @Feed,a.LocationCode,a.LastDataUtc,@Batch FROM #Watermark a
    WHERE NOT EXISTS (SELECT 1 FROM etl.Watermark w WHERE w.SourceCode=@Feed AND w.LocationCode=a.LocationCode);

DECLARE @Rejected int=(SELECT COUNT(*) FROM #NativeReject);
DECLARE @Inserted int=(SELECT COUNT(*) FROM #NativeChanges WHERE Action='I');
DECLARE @Updated int=(SELECT COUNT(*) FROM #NativeChanges WHERE Action='U');
UPDATE etl.FileLog SET Status='LOADED',RowsRead=@Read+@Rejected WHERE SourceCode=@Feed AND FileHash=@Hash AND BatchId=@Batch;
IF @@ROWCOUNT<>1 THROW 51230,'Could not finish the weather FileLog.',1;
UPDATE etl.BatchLog SET Status='SUCCESS',EndedAt=SYSUTCDATETIME(),ErrorMessage=NULL,
    RowsRead=@Read+@Rejected,RowsInserted=@Inserted,RowsUpdated=@Updated,
    RowsSkipped=@Read-@Inserted-@Updated,RowsRejected=@Rejected WHERE BatchId=@Batch AND Status='RUNNING';
IF @@ROWCOUNT<>1 THROW 51230,'Could not finish the weather BatchLog.',1;
