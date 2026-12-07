
USE PJICO_DWH;
GO

-- =============================================
-- 1. CHECK REQUIRED DIMENSIONS
-- =============================================

IF OBJECT_ID(N'core.DimDate', N'U') IS NULL
    THROW 51101, 'Missing core.DimDate', 1;

IF OBJECT_ID(N'core.DimLocation', N'U') IS NULL
    THROW 51102, 'Missing core.DimLocation', 1;

IF OBJECT_ID(N'core.DimSource', N'U') IS NULL
    THROW 51103, 'Missing core.DimSource', 1;
GO


-- =============================================
-- 2. CREATE FACT TABLE
-- =============================================

IF OBJECT_ID(
    N'core.FactWeatherDaily',
    N'U'
) IS NULL

BEGIN

    CREATE TABLE core.FactWeatherDaily
    (
        -- Primary key
        FactWeatherDailyKey INT IDENTITY(1,1)
            NOT NULL,

        -- Dimension foreign keys
        DateKey INT NOT NULL,

        LocationKey INT NOT NULL,

        SourceKey INT NOT NULL,

        -- Daily weather measures
        Tmax_C DECIMAL(6,2) NULL,

        Tmin_C DECIMAL(6,2) NULL,

        Tavg_C DECIMAL(6,2) NULL,

        Precip_mm DECIMAL(10,3) NULL,

        HoursObserved TINYINT NOT NULL,

        -- Primary key
        CONSTRAINT PK_FactWeatherDaily
            PRIMARY KEY (FactWeatherDailyKey),

        -- Foreign keys
        CONSTRAINT FK_FactWeatherDaily_DimDate
            FOREIGN KEY (DateKey)
            REFERENCES core.DimDate(DateKey),

        CONSTRAINT FK_FactWeatherDaily_DimLocation
            FOREIGN KEY (LocationKey)
            REFERENCES core.DimLocation(LocationKey),

        CONSTRAINT FK_FactWeatherDaily_DimSource
            FOREIGN KEY (SourceKey)
            REFERENCES core.DimSource(SourceKey),

        -- Data validation
        CONSTRAINT CK_FactWeatherDaily_Temperature
            CHECK
            (
                Tmax_C IS NULL
                OR Tmin_C IS NULL
                OR Tmax_C >= Tmin_C
            ),

        CONSTRAINT CK_FactWeatherDaily_Precipitation
            CHECK
            (
                Precip_mm IS NULL
                OR Precip_mm >= 0
            ),

        CONSTRAINT CK_FactWeatherDaily_HoursObserved
            CHECK
            (
                HoursObserved BETWEEN 0 AND 24
            )
    );

END;
GO


-- =============================================
-- 3. UNIQUE INDEX ON FACT GRAIN
-- 1 day x 1 location x 1 source
-- =============================================

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE name = 'UX_FactWeatherDaily_Grain'
      AND object_id = OBJECT_ID(
          'core.FactWeatherDaily'
      )
)
BEGIN

    CREATE UNIQUE NONCLUSTERED INDEX
        UX_FactWeatherDaily_Grain

    ON core.FactWeatherDaily
    (
        DateKey,
        LocationKey,
        SourceKey
    );

END;
GO


-- =============================================
-- 4. INDEX FOR DATE AND LOCATION LOOKUP
-- =============================================

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE name = 'IX_FactWeatherDaily_Location_Date'
      AND object_id = OBJECT_ID(
          'core.FactWeatherDaily'
      )
)
BEGIN

    CREATE NONCLUSTERED INDEX
        IX_FactWeatherDaily_Location_Date

    ON core.FactWeatherDaily
    (
        LocationKey,
        DateKey
    );

END;
GO


-- =============================================
-- 5. VERIFY TABLE
-- =============================================

-- Check table
SELECT
    TABLE_SCHEMA,
    TABLE_NAME
FROM INFORMATION_SCHEMA.TABLES
WHERE TABLE_SCHEMA = 'core'
  AND TABLE_NAME = 'FactWeatherDaily';
GO


-- Check columns
SELECT
    COLUMN_NAME,
    DATA_TYPE,
    IS_NULLABLE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = 'core'
  AND TABLE_NAME = 'FactWeatherDaily'
ORDER BY ORDINAL_POSITION;
GO


-- Check indexes
SELECT
    name,
    type_desc,
    is_unique
FROM sys.indexes
WHERE object_id = OBJECT_ID(
    'core.FactWeatherDaily'
)
ORDER BY name;
GO


-- Check foreign keys
SELECT
    name AS ForeignKeyName
FROM sys.foreign_keys
WHERE parent_object_id = OBJECT_ID(
    'core.FactWeatherDaily'
)
ORDER BY name;
GO


USE PJICO_DWH;
GO

-- Primary Key
SELECT
    name,
    type_desc
FROM sys.key_constraints
WHERE parent_object_id =
    OBJECT_ID('core.FactWeatherDaily')
  AND type = 'PK';

-- Foreign Keys
SELECT
    name
FROM sys.foreign_keys
WHERE parent_object_id =
    OBJECT_ID('core.FactWeatherDaily');

-- Tổng số Foreign Keys
SELECT COUNT(*) AS TotalForeignKeys
FROM sys.foreign_keys
WHERE parent_object_id =
    OBJECT_ID('core.FactWeatherDaily');

-- Indexes
SELECT
    name,
    type_desc,
    is_unique
FROM sys.indexes
WHERE object_id =
    OBJECT_ID('core.FactWeatherDaily')
ORDER BY name;