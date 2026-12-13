DECLARE @Feed varchar(10),@FileName nvarchar(260),@Hash char(40),@Size bigint;
SELECT @Feed=Feed,@FileName=FileName,@Hash=FileHash,@Size=FileSize FROM #NativeRun;
SET NOCOUNT ON;
DECLARE @Lock int;
DECLARE @Resource nvarchar(255)=N'PJICO:'+CASE WHEN @Feed='NP' THEN N'NP' ELSE N'METAR' END+N':load';
EXEC @Lock=sys.sp_getapplock @Resource=@Resource,@LockMode='Exclusive',@LockOwner='Transaction',@LockTimeout=30000;
IF @Lock<0 THROW 51230,'Could not acquire weather load lock.',1;
DECLARE @Existing bigint,@ExistingName nvarchar(260),@ExistingStatus varchar(10),@ArchiveDay char(8);
SELECT @Existing=f.FileId,@ExistingName=f.FileName,@ExistingStatus=f.Status,
       @ArchiveDay=CONVERT(char(8),b.EndedAt,112)
FROM etl.FileLog f WITH (UPDLOCK,HOLDLOCK) LEFT JOIN etl.BatchLog b ON b.BatchId=f.BatchId
WHERE f.SourceCode=@Feed AND f.FileHash=@Hash;
IF @ExistingStatus IN ('LOADED','DUPLICATE')
BEGIN
    IF OBJECT_ID(N'etl.RegisterStagedFile',N'P') IS NOT NULL
        EXEC etl.RegisterStagedFile @Feed,@FileName,@Hash,@Size;
    SELECT CASE WHEN @ExistingStatus='LOADED' AND @ExistingName=@FileName AND @ArchiveDay IS NOT NULL
                THEN 'RECOVER_ARCHIVE' ELSE 'DUPLICATE' END AS Outcome,@ArchiveDay AS ArchiveDay;
    RETURN;
END;
SELECT 'LOAD' AS Outcome,CAST(NULL AS char(8)) AS ArchiveDay;
