
USE PJICO_DWH;
GO

-- 1. Kiem tra cau truc FactWeatherHourly va BatchLog
SELECT
    s.name AS SchemaName,
    t.name AS TableName,
    c.column_id AS ColumnOrder,
    c.name AS ColumnName,
    ty.name AS DataType,
    c.max_length AS MaxLength,
    c.precision AS NumericPrecision,
    c.scale AS NumericScale,
    c.is_nullable AS IsNullable,
    c.is_identity AS IsIdentity,
    dc.definition AS DefaultValue
FROM sys.tables t
JOIN sys.schemas s
    ON t.schema_id = s.schema_id
JOIN sys.columns c
    ON t.object_id = c.object_id
JOIN sys.types ty
    ON c.user_type_id = ty.user_type_id
LEFT JOIN sys.default_constraints dc
    ON dc.object_id = c.default_object_id
WHERE
    (s.name = 'core'
     AND t.name = 'FactWeatherHourly')
    OR
    (s.name = 'etl'
     AND t.name = 'BatchLog')
ORDER BY
    s.name,
    t.name,
    c.column_id;


-- 2. Kiem tra unique grain index
SELECT
    i.name AS IndexName,
    i.is_unique AS IsUnique,
    i.type_desc AS IndexType,
    c.name AS ColumnName,
    ic.key_ordinal AS KeyOrder
FROM sys.indexes i
JOIN sys.index_columns ic
    ON i.object_id = ic.object_id
    AND i.index_id = ic.index_id
JOIN sys.columns c
    ON c.object_id = ic.object_id
    AND c.column_id = ic.column_id
WHERE
    i.object_id = OBJECT_ID('core.FactWeatherHourly')
    AND i.is_unique = 1
ORDER BY i.name, ic.key_ordinal;
GO


-- 3. Kiem tra BatchId trong BatchLog
SELECT
    c.name AS ColumnName,
    TYPE_NAME(c.user_type_id) AS DataType,
    c.is_identity AS IsIdentity,
    c.is_nullable AS IsNullable,
    dc.definition AS DefaultValue
FROM sys.columns c
LEFT JOIN sys.default_constraints dc
    ON dc.object_id = c.default_object_id
WHERE c.object_id = OBJECT_ID('etl.BatchLog')
  AND c.name = 'BatchId';


-- 4. Kiem tra cac cot va gia tri mac dinh cua BatchLog
SELECT
    c.name AS ColumnName,
    TYPE_NAME(c.user_type_id) AS DataType,
    c.is_nullable AS IsNullable,
    c.is_identity AS IsIdentity,
    dc.definition AS DefaultValue
FROM sys.columns c
LEFT JOIN sys.default_constraints dc
    ON dc.object_id = c.default_object_id
WHERE c.object_id = OBJECT_ID('etl.BatchLog')
ORDER BY c.column_id;
GO
