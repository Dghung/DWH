-- Prepare candidates and finalize the batch on Pentaho's shared transaction.
SET NOCOUNT ON;
DECLARE @BatchId int,@FileName nvarchar(260),@FileHash char(40),@FileSize bigint,@LocationCode varchar(10),@IsHistory bit;
SELECT @BatchId=BatchId,@FileName=FileName,@FileHash=FileHash,@FileSize=FileSize,
       @LocationCode=LocationCode,@IsHistory=IsHistory FROM #NativeRun;
DECLARE @Channel nvarchar(20)=CASE WHEN @IsHistory=1 THEN N'Lịch sử' ELSE N'Định kỳ' END;
DECLARE @SourceKey int=(SELECT SourceKey FROM #NativeRun);
DECLARE @LoadDateKey int=CONVERT(int,CONVERT(char(8),DATEADD(hour,7,SYSUTCDATETIME()),112));
DECLARE @Previous bigint=(SELECT FileId FROM etl.FileLog WHERE SourceCode='NP' AND FileHash=@FileHash);
DECLARE @FirstUtc datetime2(0)=(SELECT MIN(ObservationUtc) FROM #NpInput);
DECLARE @LastUtc datetime2(0)=(SELECT MAX(ObservationUtc) FROM #NpInput);
IF @Previous IS NULL
    INSERT etl.FileLog(SourceCode,FileName,FileHash,FileSize,WindowFromUtc,WindowToUtc,DownloadedAt,Status,BatchId,RowsRead)
    VALUES('NP',@FileName,@FileHash,@FileSize,@FirstUtc,@LastUtc,SYSUTCDATETIME(),'NEW',@BatchId,0);
ELSE
    UPDATE etl.FileLog SET FileName=@FileName,Status='NEW',BatchId=@BatchId,RowsRead=0,
           WindowFromUtc=@FirstUtc,WindowToUtc=@LastUtc WHERE FileId=@Previous;
INSERT etl.RejectLog(BatchId,SourceCode,FileName,RowContent,Reason)
SELECT @BatchId,'NP',@FileName,RowContent,Reason FROM #NativeReject;
IF ISNULL(@SourceKey,0)<=0 OR NOT EXISTS(SELECT 1 FROM #NpInput)
    THROW 51123,'NP source or accepted hourly data is missing.',1;
WITH Ranked AS (
    SELECT i.*,DATEADD(hour,7,i.ObservationUtc) AS VietnamHour,1 AS rn FROM #NpInput i
)
    SELECT r.ObservationUtc, CONVERT(int,CONVERT(char(8),r.VietnamHour,112)) AS DateKey,
           DATEPART(hour,r.VietnamHour) AS HourKey, r.LocationKey,
           r.Temperature_C,r.Humidity_Pct,r.Precip_mm,r.WindSpeed_ms
    INTO #Incoming
    FROM Ranked r
    WHERE r.rn=1;

    IF EXISTS (SELECT 1 FROM #Incoming WHERE ISNULL(LocationKey,0)<=0)
        THROW 51123, 'NP location has no effective dimension row for an observation.', 1;

    SELECT i.ObservationUtc,i.DateKey,i.HourKey,i.LocationKey,f.FactWeatherHourlyKey,
           COALESCE(i.Temperature_C,f.Temperature_C) AS Temperature_C,
           COALESCE(i.Humidity_Pct,f.Humidity_Pct) AS Humidity_Pct,
           COALESCE(i.Precip_mm,f.Precip_mm) AS Precip_mm,
           COALESCE(i.WindSpeed_ms,f.WindSpeed_ms) AS WindSpeed_ms,
           CASE WHEN f.FactWeatherHourlyKey IS NOT NULL AND i.Temperature_C IS NULL
                     AND i.Humidity_Pct IS NULL AND i.Precip_mm IS NULL AND i.WindSpeed_ms IS NULL
                THEN oldFlag.ChannelName ELSE @Channel END AS ChannelName
    INTO #Effective
    FROM #Incoming i
    LEFT JOIN core.FactWeatherHourly f
      ON f.DateKey=i.DateKey AND f.HourKey=i.HourKey AND f.LocationKey=i.LocationKey AND f.SourceKey=@SourceKey
    LEFT JOIN core.DimDataFlag oldFlag ON oldFlag.DataFlagKey=f.DataFlagKey
    WHERE f.FactWeatherHourlyKey IS NULL OR @Channel<>N'Lịch sử' OR oldFlag.ChannelName<>N'Định kỳ';

    ALTER TABLE #Effective ADD CompletenessLevel nvarchar(30) NULL;
    UPDATE #Effective SET CompletenessLevel=CASE WHEN Temperature_C IS NOT NULL AND Humidity_Pct IS NOT NULL
        AND Precip_mm IS NOT NULL AND WindSpeed_ms IS NOT NULL THEN N'Đủ' ELSE N'Thiếu một phần' END;

SELECT e.DateKey,e.HourKey,e.LocationKey,@SourceKey AS SourceKey,@LoadDateKey AS LoadDateKey,
       e.Temperature_C,CAST(NULL AS decimal(6,2)) AS Dewpoint_C,e.Humidity_Pct,e.Precip_mm,e.WindSpeed_ms,
       @BatchId AS BatchId_DD,e.ObservationUtc,SYSUTCDATETIME() AS UpdatedAt,
       e.ChannelName,N'Gốc' AS MessageType,e.CompletenessLevel,
       CASE WHEN e.FactWeatherHourlyKey IS NULL THEN 'I' ELSE 'U' END AS Action
INTO #NativeChanges
FROM #Effective e LEFT JOIN core.FactWeatherHourly f ON f.FactWeatherHourlyKey=e.FactWeatherHourlyKey
LEFT JOIN core.DimDataFlag oldFlag ON oldFlag.DataFlagKey=f.DataFlagKey
WHERE f.FactWeatherHourlyKey IS NULL OR EXISTS (
    SELECT e.Temperature_C,e.Humidity_Pct,e.Precip_mm,e.WindSpeed_ms,e.ObservationUtc,
           e.ChannelName,N'Gốc',e.CompletenessLevel
    EXCEPT SELECT f.Temperature_C,f.Humidity_Pct,f.Precip_mm,f.WindSpeed_ms,f.ObservationUtc,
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
DECLARE @BatchId int,@FileName nvarchar(260),@FileHash char(40),@FileSize bigint,@LocationCode varchar(10),@IsHistory bit;
SELECT @BatchId=BatchId,@FileName=FileName,@FileHash=FileHash,@FileSize=FileSize,
       @LocationCode=LocationCode,@IsHistory=IsHistory FROM #NativeRun;
DECLARE @Channel nvarchar(20)=CASE WHEN @IsHistory=1 THEN N'Lịch sử' ELSE N'Định kỳ' END;
DECLARE @SourceKey int=(SELECT SourceKey FROM #NativeRun);
DECLARE @LoadDateKey int=CONVERT(int,CONVERT(char(8),DATEADD(hour,7,SYSUTCDATETIME()),112));
DECLARE @Read int=(SELECT COALESCE(SUM(InputCount),0) FROM #NpInput);
DECLARE @Daily int, @LastDataUtc datetime2(0);
IF EXISTS (
    SELECT 1 FROM #NativeChanges c
    WHERE NOT EXISTS (SELECT 1 FROM core.FactWeatherHourly h
                      WHERE h.DateKey=c.DateKey AND h.HourKey=c.HourKey AND h.LocationKey=c.LocationKey
                        AND h.SourceKey=c.SourceKey AND h.BatchId_DD=@BatchId)
) THROW 51230,'Insert/Update did not write all prepared weather rows.',1;
SELECT DateKey,LocationKey INTO #Changed FROM #NativeChanges;
    WITH ChangedDays AS (SELECT DISTINCT DateKey,LocationKey FROM #Changed)
    SELECT h.DateKey,h.LocationKey,MAX(h.Temperature_C) AS Tmax_C,MIN(h.Temperature_C) AS Tmin_C,
        CAST(AVG(h.Temperature_C) AS decimal(6,2)) AS Tavg_C,SUM(h.Precip_mm) AS Precip_mm,
        SUM(CASE WHEN h.Temperature_C IS NOT NULL OR h.Humidity_Pct IS NOT NULL
            OR h.Precip_mm IS NOT NULL OR h.WindSpeed_ms IS NOT NULL THEN 1 ELSE 0 END) AS HoursObserved
    INTO #Daily
    FROM core.FactWeatherHourly h JOIN ChangedDays c ON c.DateKey=h.DateKey AND c.LocationKey=h.LocationKey
    WHERE h.SourceKey=@SourceKey GROUP BY h.DateKey,h.LocationKey;
    UPDATE #Daily
    SET Tmax_C=NULL,Tmin_C=NULL,Tavg_C=NULL,Precip_mm=NULL
    WHERE HoursObserved<20;
    SELECT @Daily=COUNT(*) FROM #Daily;

    UPDATE d SET Tmax_C=a.Tmax_C,Tmin_C=a.Tmin_C,Tavg_C=a.Tavg_C,
        Precip_mm=a.Precip_mm,HoursObserved=a.HoursObserved
    FROM core.FactWeatherDaily d JOIN #Daily a ON a.DateKey=d.DateKey AND a.LocationKey=d.LocationKey
    WHERE d.SourceKey=@SourceKey;
    INSERT core.FactWeatherDaily (DateKey,LocationKey,SourceKey,Tmax_C,Tmin_C,Tavg_C,Precip_mm,HoursObserved)
    SELECT a.DateKey,a.LocationKey,@SourceKey,a.Tmax_C,a.Tmin_C,a.Tavg_C,a.Precip_mm,a.HoursObserved
    FROM #Daily a WHERE NOT EXISTS (SELECT 1 FROM core.FactWeatherDaily d
        WHERE d.DateKey=a.DateKey AND d.LocationKey=a.LocationKey AND d.SourceKey=@SourceKey);

    SELECT @LastDataUtc=MAX(h.ObservationUtc)
    FROM core.FactWeatherHourly h JOIN core.DimLocation d ON d.LocationKey=h.LocationKey
    WHERE h.SourceKey=@SourceKey AND d.LocationCode=@LocationCode
      AND (h.Temperature_C IS NOT NULL OR h.Humidity_Pct IS NOT NULL
           OR h.Precip_mm IS NOT NULL OR h.WindSpeed_ms IS NOT NULL);

    IF @LastDataUtc IS NOT NULL
    BEGIN
        UPDATE etl.Watermark SET LastDataUtc=@LastDataUtc, LastSuccessBatchId=@BatchId, UpdatedAt=SYSUTCDATETIME()
        WHERE SourceCode='NP' AND LocationCode=@LocationCode AND (LastDataUtc IS NULL OR LastDataUtc<@LastDataUtc);
        IF NOT EXISTS (SELECT 1 FROM etl.Watermark WHERE SourceCode='NP' AND LocationCode=@LocationCode)
            INSERT etl.Watermark (SourceCode,LocationCode,LastDataUtc,LastSuccessBatchId)
            VALUES ('NP',@LocationCode,@LastDataUtc,@BatchId);
    END;

DECLARE @Rejected int=(SELECT COUNT(*) FROM #NativeReject);
DECLARE @Inserted int=(SELECT COUNT(*) FROM #NativeChanges WHERE Action='I');
DECLARE @Updated int=(SELECT COUNT(*) FROM #NativeChanges WHERE Action='U');
UPDATE etl.FileLog SET Status='LOADED',RowsRead=@Read+@Rejected WHERE SourceCode='NP' AND FileHash=@FileHash AND BatchId=@BatchId;
IF @@ROWCOUNT<>1 THROW 51230,'Could not finish the weather FileLog.',1;
UPDATE etl.BatchLog SET Status='SUCCESS',EndedAt=SYSUTCDATETIME(),ErrorMessage=NULL,
    RowsRead=@Read+@Rejected,RowsInserted=@Inserted,RowsUpdated=@Updated,
    RowsSkipped=@Read-@Inserted-@Updated,RowsRejected=@Rejected WHERE BatchId=@BatchId AND Status='RUNNING';
IF @@ROWCOUNT<>1 THROW 51230,'Could not finish the weather BatchLog.',1;
