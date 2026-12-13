USE PJICO_DWH;
GO
SET QUOTED_IDENTIFIER ON;
GO
IF OBJECT_ID(N'etl.FileDuplicateLog',N'U') IS NULL
BEGIN
    CREATE TABLE etl.FileDuplicateLog (
        DuplicateId bigint IDENTITY PRIMARY KEY,
        OriginalFileId bigint NOT NULL REFERENCES etl.FileLog(FileId),
        FileName nvarchar(260) NOT NULL,
        Status varchar(10) NOT NULL CONSTRAINT DF_FileDuplicateLog_Status DEFAULT ('DUPLICATE'),
        DetectedAt datetime2(0) NOT NULL CONSTRAINT DF_FileDuplicateLog_Time DEFAULT SYSUTCDATETIME(),
        CONSTRAINT CK_FileDuplicateLog_Status CHECK (Status='DUPLICATE'),
        CONSTRAINT UQ_FileDuplicateLog_File UNIQUE (OriginalFileId,FileName)
    );
END;
GO
CREATE OR ALTER PROCEDURE etl.RegisterStagedFile
    @SourceCode varchar(10),
    @FileName nvarchar(260),
    @FileHash char(40),
    @FileSize bigint,
    @WindowFromUtc datetime2(0) = NULL,
    @WindowToUtc datetime2(0) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @FileId bigint, @Status varchar(10), @OriginalName nvarchar(260);
    BEGIN TRANSACTION;
    SELECT @FileId=FileId, @Status=Status, @OriginalName=FileName FROM etl.FileLog WITH (UPDLOCK,HOLDLOCK)
    WHERE SourceCode=@SourceCode AND FileHash=@FileHash;
    IF @FileId IS NULL
        INSERT etl.FileLog(SourceCode,FileName,FileHash,FileSize,WindowFromUtc,WindowToUtc,DownloadedAt,Status,RowsRead)
        VALUES(@SourceCode,@FileName,@FileHash,@FileSize,@WindowFromUtc,@WindowToUtc,SYSUTCDATETIME(),'NEW',0);
    ELSE IF @Status='LOADED' AND @OriginalName<>@FileName
        AND NOT EXISTS (SELECT 1 FROM etl.FileDuplicateLog WITH (UPDLOCK,HOLDLOCK)
                        WHERE OriginalFileId=@FileId AND FileName=@FileName)
        INSERT etl.FileDuplicateLog(OriginalFileId,FileName) VALUES(@FileId,@FileName);
    COMMIT;
END;
GO
CREATE OR ALTER VIEW etl.v_FileLogWithDuplicates
AS
SELECT f.FileId AS OriginalFileId, CAST(NULL AS bigint) AS DuplicateId,
       f.SourceCode,f.FileName,f.FileHash,f.Status,f.DownloadedAt AS RecordedAt,f.BatchId,f.RowsRead
FROM etl.FileLog AS f
UNION ALL
SELECT f.FileId,d.DuplicateId,f.SourceCode,d.FileName,f.FileHash,d.Status,d.DetectedAt,NULL,0
FROM etl.FileDuplicateLog AS d
JOIN etl.FileLog AS f ON f.FileId=d.OriginalFileId;
GO
IF COL_LENGTH(N'core.DimLocation',N'ProvinceRegion') IS NULL
    ALTER TABLE core.DimLocation ADD ProvinceRegion AS (CONCAT(ProvinceName,N' – ',Region)) PERSISTED;
GO
