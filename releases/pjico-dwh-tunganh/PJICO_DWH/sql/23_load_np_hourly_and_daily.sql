-- Executed by Load-NpHourly.ps1 on the same connection as #NpInput.
SET NOCOUNT ON;
SET XACT_ABORT ON;

INSERT etl.BatchLog (JobName,StartedAt,Status,RowsRead,RowsInserted,RowsUpdated,RowsSkipped,RowsRejected)
VALUES (N'J_LOAD_NP_HOURLY',SYSUTCDATETIME(),'RUNNING',0,0,0,0,0);
DECLARE @BatchId int = CONVERT(int,SCOPE_IDENTITY()), @Lock int, @FileId bigint;
DECLARE @Channel nvarchar(20)=CASE WHEN @IsHistory=1 THEN N'Lịch sử' ELSE N'Định kỳ' END;
DECLARE @OldName nvarchar(260), @OldStatus varchar(10), @OldDay char(8);
DECLARE @EndTime datetime2(0), @Read int, @Inserted int, @Updated int;
DECLARE @Daily int, @SourceKey int, @LastDataUtc datetime2(0);
SELECT @Read=COUNT(*) FROM #NpInput;
DECLARE @Rejected int=(SELECT COUNT(*) FROM #NpReject);
DECLARE @FromUtc datetime2(0) = (SELECT MIN(ObservationUtc) FROM #NpInput);
DECLARE @ToUtc datetime2(0) = (SELECT MAX(ObservationUtc) FROM #NpInput);

BEGIN TRY
    BEGIN TRANSACTION;
    EXEC @Lock = sys.sp_getapplock @Resource=N'PJICO:NP:load',
        @LockMode='Exclusive', @LockOwner='Transaction', @LockTimeout=30000;
    IF @Lock < 0 THROW 51123, 'Could not acquire NP load lock.', 1;

    SELECT @FileId=f.FileId, @OldName=f.FileName, @OldStatus=f.Status,
           @OldDay=CONVERT(char(8),b.EndedAt,112)
    FROM etl.FileLog f WITH (UPDLOCK,HOLDLOCK)
    LEFT JOIN etl.BatchLog b ON b.BatchId=f.BatchId
    WHERE f.SourceCode='NP' AND f.FileHash=@FileHash;

    IF @OldStatus IN ('LOADED','DUPLICATE')
    BEGIN
        IF OBJECT_ID(N'etl.RegisterStagedFile',N'P') IS NOT NULL
            EXEC etl.RegisterStagedFile 'NP',@FileName,@FileHash,@FileSize;
        UPDATE etl.BatchLog SET Status='SUCCESS', EndedAt=SYSUTCDATETIME()
        WHERE BatchId=@BatchId;
        COMMIT TRANSACTION;
        SELECT @BatchId AS BatchId, 0 AS RowsRead, 0 AS RowsInserted,
           0 AS RowsUpdated, 0 AS RowsSkipped, 0 AS DailyRows,
           CASE WHEN @OldStatus='LOADED' AND @OldName=@FileName AND @OldDay IS NOT NULL
                THEN 'RECOVER_ARCHIVE' ELSE 'DUPLICATE' END AS Disposition,
           @OldDay AS ArchiveDay;
        RETURN;
    END;

    IF @FileId IS NULL
        INSERT etl.FileLog (SourceCode,FileName,FileHash,FileSize,WindowFromUtc,WindowToUtc,DownloadedAt,Status,BatchId,RowsRead)
        VALUES ('NP',@FileName,@FileHash,@FileSize,@FromUtc,@ToUtc,SYSUTCDATETIME(),'NEW',@BatchId,0);
    ELSE
        UPDATE etl.FileLog SET FileName=@FileName, WindowFromUtc=@FromUtc, WindowToUtc=@ToUtc,
               Status='NEW', BatchId=@BatchId, RowsRead=0 WHERE FileId=@FileId;

    SELECT @SourceKey=SourceKey FROM core.DimSource WHERE SourceCode='NP';
    IF @SourceKey IS NULL THROW 51123, 'Missing source NP in core.DimSource.', 1;
    IF @Read=0 THROW 51123, 'NP file contains no observation rows.', 1;

    IF @Rejected>0
        INSERT etl.RejectLog(BatchId,SourceCode,FileName,RowContent,Reason)
        SELECT @BatchId,'NP',@FileName,RowContent,Reason FROM #NpReject;

    DECLARE @LoadDateKey int=CONVERT(int,CONVERT(char(8),DATEADD(hour,7,SYSUTCDATETIME()),112));
    WITH Ranked AS (
        SELECT i.*, DATEADD(hour,7,i.ObservationUtc) AS VietnamHour,
            ROW_NUMBER() OVER (PARTITION BY i.ObservationUtc ORDER BY
                (CASE WHEN Temperature_C IS NULL THEN 0 ELSE 1 END +
                 CASE WHEN Humidity_Pct IS NULL THEN 0 ELSE 1 END +
                 CASE WHEN Precip_mm IS NULL THEN 0 ELSE 1 END +
                 CASE WHEN WindSpeed_ms IS NULL THEN 0 ELSE 1 END) DESC, RowNumber DESC) AS rn
        FROM #NpInput i
    )
    SELECT r.ObservationUtc, CONVERT(int,CONVERT(char(8),r.VietnamHour,112)) AS DateKey,
           DATEPART(hour,r.VietnamHour) AS HourKey, l.LocationKey,
           r.Temperature_C,r.Humidity_Pct,r.Precip_mm,r.WindSpeed_ms
    INTO #Incoming
    FROM Ranked r
    OUTER APPLY (
        SELECT TOP (1) d.LocationKey FROM core.DimLocation d
        WHERE d.LocationCode=@LocationCode
          AND CONVERT(date,r.VietnamHour)>=d.EffectiveDate
          AND CONVERT(date,r.VietnamHour)<d.ExpiryDate
        ORDER BY d.EffectiveDate DESC,d.LocationKey DESC
    ) l
    WHERE r.rn=1;

    IF EXISTS (SELECT 1 FROM #Incoming WHERE LocationKey IS NULL)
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

    ALTER TABLE #Effective ADD CompletenessLevel nvarchar(30) NULL, DataFlagKey int NULL;
    UPDATE #Effective SET CompletenessLevel=CASE WHEN Temperature_C IS NOT NULL AND Humidity_Pct IS NOT NULL
        AND Precip_mm IS NOT NULL AND WindSpeed_ms IS NOT NULL THEN N'Đủ' ELSE N'Thiếu một phần' END;

    INSERT core.DimDataFlag (ChannelName,MessageType,CompletenessLevel)
    SELECT DISTINCT e.ChannelName,N'Gốc',e.CompletenessLevel FROM #Effective e
    WHERE NOT EXISTS (
        SELECT 1 FROM core.DimDataFlag d WITH (UPDLOCK,HOLDLOCK)
        WHERE d.ChannelName=e.ChannelName AND d.MessageType=N'Gốc' AND d.CompletenessLevel=e.CompletenessLevel
    );
    UPDATE e SET DataFlagKey=d.DataFlagKey FROM #Effective e
    JOIN core.DimDataFlag d ON d.ChannelName=e.ChannelName AND d.MessageType=N'Gốc'
      AND d.CompletenessLevel=e.CompletenessLevel;

    CREATE TABLE #Changed (DateKey int NOT NULL, LocationKey int NOT NULL);
    UPDATE f SET Temperature_C=e.Temperature_C, Humidity_Pct=e.Humidity_Pct, Precip_mm=e.Precip_mm,
        WindSpeed_ms=e.WindSpeed_ms, ObservationUtc=e.ObservationUtc, DataFlagKey=e.DataFlagKey,
        LoadDateKey=@LoadDateKey, BatchId_DD=@BatchId, UpdatedAt=SYSUTCDATETIME()
    OUTPUT inserted.DateKey,inserted.LocationKey INTO #Changed
    FROM core.FactWeatherHourly f JOIN #Effective e ON e.FactWeatherHourlyKey=f.FactWeatherHourlyKey
    WHERE EXISTS (
        SELECT e.Temperature_C,e.Humidity_Pct,e.Precip_mm,e.WindSpeed_ms,e.ObservationUtc,e.DataFlagKey
        EXCEPT
        SELECT f.Temperature_C,f.Humidity_Pct,f.Precip_mm,f.WindSpeed_ms,f.ObservationUtc,f.DataFlagKey
    );
    SET @Updated=@@ROWCOUNT;

    INSERT core.FactWeatherHourly (DateKey,HourKey,LocationKey,SourceKey,DataFlagKey,LoadDateKey,
        Temperature_C,Dewpoint_C,Humidity_Pct,Precip_mm,WindSpeed_ms,BatchId_DD,ObservationUtc,UpdatedAt)
    OUTPUT inserted.DateKey,inserted.LocationKey INTO #Changed
    SELECT DateKey,HourKey,LocationKey,@SourceKey,DataFlagKey,@LoadDateKey,
        Temperature_C,NULL,Humidity_Pct,Precip_mm,WindSpeed_ms,@BatchId,ObservationUtc,SYSUTCDATETIME()
    FROM #Effective WHERE FactWeatherHourlyKey IS NULL;
    SET @Inserted=@@ROWCOUNT;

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

    SET @EndTime=SYSUTCDATETIME();
    UPDATE etl.FileLog SET Status='LOADED',RowsRead=@Read+@Rejected WHERE SourceCode='NP' AND FileHash=@FileHash;
    UPDATE etl.BatchLog SET Status='SUCCESS',EndedAt=@EndTime,RowsRead=@Read+@Rejected,RowsInserted=@Inserted,
        RowsUpdated=@Updated,RowsSkipped=@Read-@Inserted-@Updated,RowsRejected=@Rejected
    WHERE BatchId=@BatchId;
    COMMIT TRANSACTION;
    SELECT @BatchId AS BatchId,@Read+@Rejected AS RowsRead,@Inserted AS RowsInserted,@Updated AS RowsUpdated,
        @Read-@Inserted-@Updated AS RowsSkipped,@Rejected AS RowsRejected,@Daily AS DailyRows,
        'LOADED' AS Disposition,CONVERT(char(8),@EndTime,112) AS ArchiveDay;
END TRY
BEGIN CATCH
    IF XACT_STATE()<>0 ROLLBACK TRANSACTION;
    DECLARE @Reason nvarchar(2048)=ERROR_MESSAGE();
    UPDATE etl.BatchLog SET Status='FAILED',EndedAt=SYSUTCDATETIME(),ErrorMessage=@Reason,
           RowsRead=@Read+@Rejected,RowsRejected=@Rejected
    WHERE BatchId=@BatchId AND Status='RUNNING';
    IF @Lock >= 0
    BEGIN
        BEGIN TRANSACTION;
        EXEC @Lock = sys.sp_getapplock @Resource=N'PJICO:NP:load',
            @LockMode='Exclusive', @LockOwner='Transaction', @LockTimeout=30000;
        IF @Lock >= 0
        BEGIN
            IF @Rejected>0
                INSERT etl.RejectLog(BatchId,SourceCode,FileName,RowContent,Reason)
                SELECT @BatchId,'NP',@FileName,RowContent,Reason FROM #NpReject;
            IF NOT EXISTS (SELECT 1 FROM etl.FileLog WHERE SourceCode='NP' AND FileHash=@FileHash)
                INSERT etl.FileLog (SourceCode,FileName,FileHash,FileSize,WindowFromUtc,WindowToUtc,DownloadedAt,Status,BatchId,RowsRead)
                VALUES ('NP',@FileName,@FileHash,@FileSize,@FromUtc,@ToUtc,SYSUTCDATETIME(),'ERROR',@BatchId,0);
            ELSE
                UPDATE etl.FileLog SET FileName=@FileName,Status='ERROR',BatchId=@BatchId,RowsRead=0
                WHERE SourceCode='NP' AND FileHash=@FileHash AND Status IN ('NEW','ERROR')
                  AND (BatchId IS NULL OR BatchId<=@BatchId);
        END;
        COMMIT TRANSACTION;
    END;
    THROW;
END CATCH;
