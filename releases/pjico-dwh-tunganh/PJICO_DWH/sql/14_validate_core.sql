
USE PJICO_DWH;
GO

-- =========================================
-- 1. KIEM TRA SO LUONG BAN GHI CAC BANG
-- =========================================
SELECT
    s.name AS SchemaName,
    t.name AS TableName,
    COALESCE(SUM(p.rows), 0) AS TotalRows
FROM sys.tables t
JOIN sys.schemas s
    ON t.schema_id = s.schema_id
LEFT JOIN sys.partitions p
    ON t.object_id = p.object_id
    AND p.index_id IN (0, 1)
WHERE s.name IN ('core', 'etl')
GROUP BY s.name, t.name
ORDER BY s.name, t.name;


-- =========================================
-- 2. KIEM TRA SO LUONG FOREIGN KEY
-- =========================================
WITH Expected AS (
    SELECT 'FactWeatherHourly' AS TableName, 6 AS ExpectedFK
    UNION ALL
    SELECT 'FactWeatherDaily', 3
    UNION ALL
    SELECT 'FactPayoutEvent', 7
)
SELECT
    e.TableName,
    e.ExpectedFK,
    COUNT(fk.object_id) AS ActualFK,
    CASE
        WHEN COUNT(fk.object_id) = e.ExpectedFK
        THEN 'PASS'
        ELSE 'CHECK'
    END AS Result
FROM Expected e
LEFT JOIN sys.tables t
    ON t.name = e.TableName
LEFT JOIN sys.schemas s
    ON s.schema_id = t.schema_id
    AND s.name = 'core'
LEFT JOIN sys.foreign_keys fk
    ON fk.parent_object_id = t.object_id
GROUP BY e.TableName, e.ExpectedFK
ORDER BY e.TableName;


-- =========================================
-- 3. CHI TIET CAC FOREIGN KEY
-- =========================================
SELECT
    OBJECT_NAME(fk.parent_object_id) AS FactTable,
    fk.name AS ForeignKeyName,
    pc.name AS FactColumn,
    OBJECT_SCHEMA_NAME(fk.referenced_object_id)
        AS ReferencedSchema,
    OBJECT_NAME(fk.referenced_object_id)
        AS ReferencedTable,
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
WHERE fk.parent_object_id IN (
    OBJECT_ID('core.FactWeatherHourly'),
    OBJECT_ID('core.FactWeatherDaily'),
    OBJECT_ID('core.FactPayoutEvent')
)
ORDER BY FactTable, ForeignKeyName;


-- =========================================
-- 4. KIEM TRA CAC DONG UNKNOWN
-- =========================================
SELECT
    'DimDate' AS DimensionName,
    COUNT_BIG(*) AS TotalRows,
    SUM(CASE WHEN DateKey = 19000101
        THEN 1 ELSE 0 END) AS UnknownRows
FROM core.DimDate

UNION ALL

SELECT
    'DimHour',
    COUNT_BIG(*),
    SUM(CASE WHEN HourKey = -1
        THEN 1 ELSE 0 END)
FROM core.DimHour

UNION ALL

SELECT
    'DimSource',
    COUNT_BIG(*),
    SUM(CASE WHEN SourceKey = -1
        THEN 1 ELSE 0 END)
FROM core.DimSource

UNION ALL

SELECT
    'DimLocation',
    COUNT_BIG(*),
    SUM(CASE WHEN LocationKey = -1
        THEN 1 ELSE 0 END)
FROM core.DimLocation

UNION ALL

SELECT
    'DimDataFlag',
    COUNT_BIG(*),
    SUM(CASE WHEN DataFlagKey = -1
        THEN 1 ELSE 0 END)
FROM core.DimDataFlag

UNION ALL

SELECT
    'DimPayoutTier',
    COUNT_BIG(*),
    SUM(CASE WHEN PayoutTierKey = -1
        THEN 1 ELSE 0 END)
FROM core.DimPayoutTier

UNION ALL

SELECT
    'DimContract',
    COUNT_BIG(*),
    SUM(CASE WHEN ContractKey = -1
        THEN 1 ELSE 0 END)
FROM core.DimContract;



USE PJICO_DWH;
GO

-- 1. Kiem tra schema ETL
SELECT
    name AS SchemaName
FROM sys.schemas
WHERE name = 'etl';

-- 2. Kiem tra 4 bang dieu khien ETL
WITH ExpectedTables AS (
    SELECT TableName
    FROM (VALUES
        ('BatchLog'),
        ('FileLog'),
        ('Watermark'),
        ('RejectLog')
    ) AS T(TableName)
)
SELECT
    e.TableName,
    CASE
        WHEN t.object_id IS NOT NULL THEN 'EXISTS'
        ELSE 'MISSING'
    END AS TableStatus
FROM ExpectedTables e
LEFT JOIN sys.schemas s
    ON s.name = 'etl'
LEFT JOIN sys.tables t
    ON t.schema_id = s.schema_id
    AND t.name = e.TableName
ORDER BY e.TableName;

-- 3. Kiem tra cac FK trong schema ETL
SELECT
    OBJECT_NAME(fk.parent_object_id) AS TableName,
    fk.name AS ForeignKeyName,
    OBJECT_NAME(fk.referenced_object_id) AS ReferencedTable
FROM sys.foreign_keys fk
WHERE OBJECT_SCHEMA_NAME(fk.parent_object_id) = 'etl'
ORDER BY TableName;
