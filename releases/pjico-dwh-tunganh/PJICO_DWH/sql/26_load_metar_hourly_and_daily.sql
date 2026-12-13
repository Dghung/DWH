-- Invoked on the same connection as #MetarInput by Load-Metar.ps1.
SET NOCOUNT ON;
SET XACT_ABORT ON;
INSERT etl.BatchLog(JobName,StartedAt,Status,RowsRead,RowsInserted,RowsUpdated,RowsSkipped,RowsRejected)
VALUES(N'J_LOAD_METAR',SYSUTCDATETIME(),'RUNNING',0,0,0,0,0);
DECLARE @Batch int=CONVERT(int,SCOPE_IDENTITY()),@Lock int,@Source int;
DECLARE @Read int=0,@Inserted int=0,@Updated int=0,@Daily int=0,@Existing bigint,
        @ExistingName nvarchar(260),@ExistingStatus varchar(10),@ArchiveDay char(8),@Ended datetime2(0);
DECLARE @From datetime2(0)=(SELECT MIN(Observed) FROM #MetarInput),
        @To datetime2(0)=(SELECT MAX(Observed) FROM #MetarInput);

BEGIN TRY
    BEGIN TRANSACTION;
    EXEC @Lock=sys.sp_getapplock @Resource=N'PJICO:METAR:load',@LockMode='Exclusive',
        @LockOwner='Transaction',@LockTimeout=30000;
    IF @Lock<0 THROW 51226,'Could not acquire METAR load lock.',1;
    SELECT @Existing=f.FileId,@ExistingName=f.FileName,@ExistingStatus=f.Status,
           @ArchiveDay=CONVERT(char(8),b.EndedAt,112)
    FROM etl.FileLog f WITH (UPDLOCK,HOLDLOCK) LEFT JOIN etl.BatchLog b ON b.BatchId=f.BatchId
    WHERE f.SourceCode=@Feed AND f.FileHash=@Hash;
    IF @ExistingStatus IN ('LOADED','DUPLICATE')
    BEGIN
        IF OBJECT_ID(N'etl.RegisterStagedFile',N'P') IS NOT NULL
            EXEC etl.RegisterStagedFile @Feed,@FileName,@Hash,@Size;
        UPDATE etl.BatchLog SET Status='SUCCESS',EndedAt=SYSUTCDATETIME() WHERE BatchId=@Batch;
        COMMIT TRANSACTION;
        SELECT @Batch AS BatchId,0 AS RowsRead,0 AS RowsInserted,0 AS RowsUpdated,0 AS RowsSkipped,
            0 AS DailyRows,CASE WHEN @ExistingName=@FileName AND @ArchiveDay IS NOT NULL
            THEN 'RECOVER_ARCHIVE' ELSE 'DUPLICATE' END AS Disposition,@ArchiveDay AS ArchiveDay;
        RETURN;
    END;

    IF @Existing IS NULL
        INSERT etl.FileLog(SourceCode,FileName,FileHash,FileSize,WindowFromUtc,WindowToUtc,DownloadedAt,Status,BatchId,RowsRead)
        VALUES(@Feed,@FileName,@Hash,@Size,@From,@To,SYSUTCDATETIME(),'NEW',@Batch,0);
    ELSE
        UPDATE etl.FileLog SET FileName=@FileName,Status='NEW',BatchId=@Batch,RowsRead=0 WHERE FileId=@Existing;

    IF OBJECT_ID('etl.MetarSelection','U') IS NULL
        CREATE TABLE etl.MetarSelection (
            StationIcao varchar(4) NOT NULL, ObservationUtc datetime2(0) NOT NULL,
            ReportMinute tinyint NOT NULL, IsCorrection bit NOT NULL, IsPeriodic bit NOT NULL,
            RetrievedUtc datetime2(0) NOT NULL, BatchId int NOT NULL,
            CONSTRAINT PK_MetarSelection PRIMARY KEY(StationIcao,ObservationUtc)
        );
    SELECT @Source=SourceKey FROM core.DimSource WHERE SourceCode='METAR';
    IF @Source IS NULL THROW 51226,'Missing source METAR in DimSource.',1;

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

    SELECT @Read=COUNT(*) FROM #Reports r JOIN core.DimLocation l ON l.StationIcao=r.StationIcao
        AND CONVERT(date,DATEADD(hour,7,r.ObservationUtc))>=l.EffectiveDate
        AND CONVERT(date,DATEADD(hour,7,r.ObservationUtc))<l.ExpiryDate;

    WITH Ranked AS (
        SELECT r.*,ROW_NUMBER() OVER (PARTITION BY StationIcao,ObservationUtc ORDER BY Priority DESC,Ordinal DESC) AS rn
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

    DECLARE @Channel nvarchar(20)=CASE WHEN @Feed='AWC' THEN N'Định kỳ' ELSE N'Lịch sử' END,
            @LoadDate int=CONVERT(int,CONVERT(char(8),DATEADD(hour,7,SYSUTCDATETIME()),112));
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

    ALTER TABLE #Effective ADD Completeness nvarchar(30) NULL,FlagKey int NULL;
    UPDATE #Effective SET Completeness=CASE WHEN Temp IS NOT NULL AND Dew IS NOT NULL
        AND Rh IS NOT NULL AND Rain IS NOT NULL AND Wind IS NOT NULL THEN N'Đủ' ELSE N'Thiếu một phần' END;
    INSERT core.DimDataFlag(ChannelName,MessageType,CompletenessLevel)
    SELECT DISTINCT @Channel,e.MessageType,e.Completeness FROM #Effective e
    WHERE NOT EXISTS (SELECT 1 FROM core.DimDataFlag d WITH (UPDLOCK,HOLDLOCK)
                      WHERE d.ChannelName=@Channel AND d.MessageType=e.MessageType AND d.CompletenessLevel=e.Completeness);
    UPDATE e SET FlagKey=d.DataFlagKey FROM #Effective e
    JOIN core.DimDataFlag d ON d.ChannelName=@Channel AND d.MessageType=e.MessageType AND d.CompletenessLevel=e.Completeness;

    CREATE TABLE #Changed(DateKey int NOT NULL,LocationKey int NOT NULL);
    UPDATE h SET Temperature_C=e.Temp,Dewpoint_C=e.Dew,Humidity_Pct=e.Rh,Precip_mm=e.Rain,WindSpeed_ms=e.Wind,
        DataFlagKey=e.FlagKey,ObservationUtc=e.ObservationUtc,LoadDateKey=@LoadDate,BatchId_DD=@Batch,UpdatedAt=SYSUTCDATETIME()
    OUTPUT inserted.DateKey,inserted.LocationKey INTO #Changed
    FROM core.FactWeatherHourly h JOIN #Effective e ON e.FactWeatherHourlyKey=h.FactWeatherHourlyKey
    WHERE EXISTS (SELECT e.Temp,e.Dew,e.Rh,e.Rain,e.Wind,e.FlagKey,e.ObservationUtc
                  EXCEPT SELECT h.Temperature_C,h.Dewpoint_C,h.Humidity_Pct,h.Precip_mm,h.WindSpeed_ms,h.DataFlagKey,h.ObservationUtc);
    SET @Updated=@@ROWCOUNT;
    INSERT core.FactWeatherHourly(DateKey,HourKey,LocationKey,SourceKey,DataFlagKey,LoadDateKey,
        Temperature_C,Dewpoint_C,Humidity_Pct,Precip_mm,WindSpeed_ms,BatchId_DD,ObservationUtc,UpdatedAt)
    OUTPUT inserted.DateKey,inserted.LocationKey INTO #Changed
    SELECT DateKey,HourKey,LocationKey,@Source,FlagKey,@LoadDate,Temp,Dew,Rh,Rain,Wind,@Batch,ObservationUtc,SYSUTCDATETIME()
    FROM #Effective WHERE FactWeatherHourlyKey IS NULL;
    SET @Inserted=@@ROWCOUNT;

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

    SET @Ended=SYSUTCDATETIME();
    UPDATE etl.FileLog SET Status='LOADED',RowsRead=@Read WHERE SourceCode=@Feed AND FileHash=@Hash;
    UPDATE etl.BatchLog SET Status='SUCCESS',EndedAt=@Ended,RowsRead=@Read,RowsInserted=@Inserted,
        RowsUpdated=@Updated,RowsSkipped=@Read-@Inserted-@Updated WHERE BatchId=@Batch;
    COMMIT TRANSACTION;
    SELECT @Batch AS BatchId,@Read AS RowsRead,@Inserted AS RowsInserted,@Updated AS RowsUpdated,
        @Read-@Inserted-@Updated AS RowsSkipped,@Daily AS DailyRows,'LOADED' AS Disposition,
        CONVERT(char(8),@Ended,112) AS ArchiveDay;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
    DECLARE @Reason nvarchar(2048)=ERROR_MESSAGE();
    UPDATE etl.BatchLog SET Status='FAILED',EndedAt=SYSUTCDATETIME(),ErrorMessage=@Reason WHERE BatchId=@Batch;
    IF @Lock>=0
    BEGIN
        BEGIN TRANSACTION;
        EXEC @Lock=sys.sp_getapplock @Resource=N'PJICO:METAR:load',@LockMode='Exclusive',
            @LockOwner='Transaction',@LockTimeout=30000;
        IF @Lock>=0
        BEGIN
            IF NOT EXISTS (SELECT 1 FROM etl.FileLog WHERE SourceCode=@Feed AND FileHash=@Hash)
                INSERT etl.FileLog(SourceCode,FileName,FileHash,FileSize,WindowFromUtc,WindowToUtc,DownloadedAt,Status,BatchId,RowsRead)
                VALUES(@Feed,@FileName,@Hash,@Size,@From,@To,SYSUTCDATETIME(),'ERROR',@Batch,0);
            ELSE
                UPDATE etl.FileLog SET Status='ERROR',BatchId=@Batch
                WHERE SourceCode=@Feed AND FileHash=@Hash AND Status IN ('NEW','ERROR') AND (BatchId IS NULL OR BatchId<=@Batch);
        END;
        COMMIT TRANSACTION;
    END;
    THROW;
END CATCH;
