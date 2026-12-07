
USE PJICO_DWH;
GO

SET XACT_ABORT ON;
GO

BEGIN TRANSACTION;

-- 1. Kiem tra cot BatchId da ton tai
IF COL_LENGTH('etl.FileLog', 'BatchId') IS NULL
BEGIN
    ;THROW 51000, 'FileLog chua co cot BatchId. Hay chay 21_alter_filelog.sql truoc.', 1;
END;

-- 2. Khong cho phep tao FK neu co BatchId khong ton tai
IF EXISTS (
    SELECT 1
    FROM etl.FileLog f
    LEFT JOIN etl.BatchLog b
        ON f.BatchId = b.BatchId
    WHERE f.BatchId IS NOT NULL
      AND b.BatchId IS NULL
)
BEGIN
    ;THROW 51001, 'FileLog dang co BatchId khong ton tai trong BatchLog.', 1;
END;

-- 3. Tao Foreign Key neu chua ton tai
IF NOT EXISTS (
    SELECT 1
    FROM sys.foreign_keys
    WHERE name = 'FK_FileLog_BatchLog'
)
BEGIN
    ALTER TABLE etl.FileLog
    WITH CHECK
    ADD CONSTRAINT FK_FileLog_BatchLog
    FOREIGN KEY (BatchId)
    REFERENCES etl.BatchLog(BatchId);
END;

COMMIT TRANSACTION;
GO

-- 4. Kiem tra FK
SELECT
    fk.name AS ForeignKeyName,
    OBJECT_NAME(fk.parent_object_id) AS ChildTable,
    pc.name AS ChildColumn,
    OBJECT_NAME(fk.referenced_object_id) AS ParentTable,
    rc.name AS ParentColumn,
    fk.is_disabled AS IsDisabled,
    fk.is_not_trusted AS IsNotTrusted
FROM sys.foreign_keys fk
JOIN sys.foreign_key_columns fkc
    ON fk.object_id = fkc.constraint_object_id
JOIN sys.columns pc
    ON pc.object_id = fkc.parent_object_id
    AND pc.column_id = fkc.parent_column_id
JOIN sys.columns rc
    ON rc.object_id = fkc.referenced_object_id
    AND rc.column_id = fkc.referenced_column_id
WHERE fk.name = 'FK_FileLog_BatchLog';
GO

SELECT
    FileId,
    SourceCode,
    FileName,
    FileHash,
    FileSize,
    Status,
    BatchId,
    RowsRead
FROM etl.FileLog;


USE PJICO_DWH;
GO

SELECT TOP 5
    BatchId,
    JobName,
    StartedAt,
    EndedAt,
    Status,
    ErrorMessage
FROM etl.BatchLog
ORDER BY BatchId DESC;
GO

USE PJICO_DWH;
GO

SELECT
    FileId,
    SourceCode,
    FileName,
    FileHash,
    Status,
    BatchId,
    RowsRead
FROM etl.FileLog
WHERE FileId = 1;
GO