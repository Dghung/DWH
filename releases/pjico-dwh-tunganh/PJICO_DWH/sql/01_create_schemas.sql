
USE PJICO_DWH;
GO

-- 1. Schema Core
IF NOT EXISTS (
    SELECT 1 FROM sys.schemas
    WHERE name = 'core'
)
BEGIN
    EXEC('CREATE SCHEMA core');
END;
GO

-- 2. Schema ETL
IF NOT EXISTS (
    SELECT 1 FROM sys.schemas
    WHERE name = 'etl'
)
BEGIN
    EXEC('CREATE SCHEMA etl');
END;
GO

-- 3. Schema Mart
IF NOT EXISTS (
    SELECT 1 FROM sys.schemas
    WHERE name = 'mart'
)
BEGIN
    EXEC('CREATE SCHEMA mart');
END;
GO


SELECT name AS SchemaName
FROM sys.schemas
WHERE name IN ('core', 'etl', 'mart')
ORDER BY name;