
USE PJICO_DWH;
GO

-- 1. Kiem tra Primary Key va Unique Index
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


-- 2. Kiem tra Foreign Key tham chieu BatchLog
SELECT
    OBJECT_SCHEMA_NAME(fk.parent_object_id) AS ChildSchema,
    OBJECT_NAME(fk.parent_object_id) AS ChildTable,
    pc.name AS ChildColumn,
    fk.name AS ForeignKeyName,
    rc.name AS ReferencedColumn
FROM sys.foreign_keys fk
JOIN sys.foreign_key_columns fkc
    ON fk.object_id = fkc.constraint_object_id
JOIN sys.columns pc
    ON pc.object_id = fkc.parent_object_id
    AND pc.column_id = fkc.parent_column_id
JOIN sys.columns rc
    ON rc.object_id = fkc.referenced_object_id
    AND rc.column_id = fkc.referenced_column_id
WHERE fk.referenced_object_id = OBJECT_ID('etl.BatchLog');


-- 3. Kiem tra du lieu BatchLog hien tai
SELECT
    COUNT(*) AS TotalRows,
    COUNT(BatchId) AS NonNullBatchIds,
    MAX(BatchId) AS MaxBatchId
FROM etl.BatchLog;


-- 4. Kiem tra BatchId bi NULL hoac trung
SELECT
    BatchId,
    COUNT(*) AS DuplicateCount
FROM etl.BatchLog
GROUP BY BatchId
HAVING BatchId IS NULL OR COUNT(*) > 1;


-- 5. Kiem tra Sequence trong database
SELECT
    SCHEMA_NAME(schema_id) AS SchemaName,
    name AS SequenceName,
    start_value,
    increment
FROM sys.sequences
ORDER BY SchemaName, SequenceName;
GO


