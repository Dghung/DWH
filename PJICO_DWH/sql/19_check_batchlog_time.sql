
USE PJICO_DWH;
GO

-- 1. Xem quy tac CHECK constraint
SELECT
    name AS ConstraintName,
    definition AS ConstraintDefinition,
    is_disabled AS IsDisabled
FROM sys.check_constraints
WHERE parent_object_id = OBJECT_ID('etl.BatchLog')
  AND name = 'CK_BatchLog_EndTime';


-- 2. Xem ban ghi BatchId = 1
SELECT
    BatchId,
    StartedAt,
    EndedAt,
    Status,
    SYSUTCDATETIME() AS CurrentUtcTime,
    SYSDATETIME() AS CurrentServerTime
FROM etl.BatchLog
WHERE BatchId = 1;
GO


USE PJICO_DWH;
GO

SELECT TOP 5
    BatchId,
    JobName,
    Status,
    StartedAt,
    EndedAt
FROM etl.BatchLog
ORDER BY BatchId DESC;