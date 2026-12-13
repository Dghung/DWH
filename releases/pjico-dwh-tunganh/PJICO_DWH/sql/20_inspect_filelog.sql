
USE PJICO_DWH;
GO

-- 1. Kiem tra cac cot cua FileLog
SELECT
    c.column_id,
    c.name AS ColumnName,
    TYPE_NAME(c.user_type_id) AS DataType,
    c.max_length AS MaxLength,
    c.is_nullable AS IsNullable,
    c.is_identity AS IsIdentity,
    dc.definition AS DefaultValue
FROM sys.columns c
LEFT JOIN sys.default_constraints dc
    ON dc.object_id = c.default_object_id
WHERE c.object_id = OBJECT_ID('etl.FileLog')
ORDER BY c.column_id;


-- 2. Kiem tra Primary Key va Unique Index
SELECT
    i.name AS IndexName,
    i.is_primary_key AS IsPrimaryKey,
    i.is_unique AS IsUnique,
    c.name AS ColumnName,
    ic.key_ordinal AS KeyOrder
FROM sys.indexes i
JOIN sys.index_columns ic
    ON i.object_id = ic.object_id
    AND i.index_id = ic.index_id
JOIN sys.columns c
    ON c.object_id = ic.object_id
    AND c.column_id = ic.column_id
WHERE i.object_id = OBJECT_ID('etl.FileLog')
    AND i.is_unique = 1
ORDER BY i.name, ic.key_ordinal;


-- 3. Kiem tra cac FK cua FileLog
SELECT
    fk.name AS ForeignKeyName,
    OBJECT_NAME(fk.referenced_object_id) AS ReferencedTable
FROM sys.foreign_keys fk
WHERE fk.parent_object_id = OBJECT_ID('etl.FileLog');


-- 4. Kiem tra cac ban ghi hien co
SELECT TOP 20 *
FROM etl.FileLog
ORDER BY FileId DESC;
GO


USE PJICO_DWH;
GO

SELECT
    i.name AS IndexName,
    i.is_unique AS IsUnique,
    c.name AS ColumnName,
    ic.key_ordinal AS KeyOrder
FROM sys.indexes i
JOIN sys.index_columns ic
    ON i.object_id = ic.object_id
    AND i.index_id = ic.index_id
JOIN sys.columns c
    ON c.object_id = ic.object_id
    AND c.column_id = ic.column_id
WHERE i.object_id = OBJECT_ID('etl.FileLog')
  AND i.is_unique = 1
ORDER BY i.name, ic.key_ordinal;

SELECT
    COUNT(*) AS TotalRows,
    COUNT(DISTINCT SourceCode) AS SourceCount,
    COUNT(DISTINCT FileHash) AS HashCount
FROM etl.FileLog;

SELECT
    SourceCode,
    FileHash,
    COUNT(*) AS DuplicateCount
FROM etl.FileLog
GROUP BY SourceCode, FileHash
HAVING COUNT(*) > 1;



USE PJICO_DWH;
GO

SET XACT_ABORT ON;
GO

BEGIN TRANSACTION;

-- 1. BatchId: cho phep NULL khi file chua duoc xu ly
IF COL_LENGTH('etl.FileLog', 'BatchId') IS NULL
BEGIN
    ALTER TABLE etl.FileLog
    ADD BatchId INT NULL;
END;


-- 2. RowsRead: mac dinh 0
IF COL_LENGTH('etl.FileLog', 'RowsRead') IS NULL
BEGIN
    ALTER TABLE etl.FileLog
    ADD RowsRead INT NOT NULL
        CONSTRAINT DF_FileLog_RowsRead DEFAULT (0);
END;

COMMIT TRANSACTION;
GO


-- 3. Kiem tra lai metadata
SELECT
    c.column_id,
    c.name AS ColumnName,
    TYPE_NAME(c.user_type_id) AS DataType,
    c.is_nullable AS IsNullable,
    c.is_identity AS IsIdentity,
    dc.definition AS DefaultValue
FROM sys.columns c
LEFT JOIN sys.default_constraints dc
    ON dc.object_id = c.default_object_id
WHERE c.object_id = OBJECT_ID('etl.FileLog')
ORDER BY c.column_id;
GO



USE PJICO_DWH;
GO

SELECT
    i.name AS IndexName,
    i.is_primary_key AS IsPrimaryKey,
    i.is_unique AS IsUnique,
    c.name AS ColumnName,
    ic.key_ordinal AS KeyOrder
FROM sys.indexes i
JOIN sys.index_columns ic
    ON i.object_id = ic.object_id
    AND i.index_id = ic.index_id
JOIN sys.columns c
    ON c.object_id = ic.object_id
    AND c.column_id = ic.column_id
WHERE i.object_id = OBJECT_ID('etl.BatchLog')
  AND i.is_unique = 1
ORDER BY i.name, ic.key_ordinal;
GO
