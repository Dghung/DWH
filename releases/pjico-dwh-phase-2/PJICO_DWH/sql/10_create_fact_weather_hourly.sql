
USE PJICO_DWH;
GO

-- =============================================
-- 1. CHECK REQUIRED DIMENSIONS
-- =============================================

IF OBJECT_ID(N'core.DimDate', N'U') IS NULL
    THROW 51001, 'Missing core.DimDate', 1;

IF OBJECT_ID(N'core.DimHour', N'U') IS NULL
    THROW 51002, 'Missing core.DimHour', 1;

IF OBJECT_ID(N'core.DimLocation', N'U') IS NULL
    THROW 51003, 'Missing core.DimLocation', 1;

IF OBJECT_ID(N'core.DimSource', N'U') IS NULL
    THROW 51004, 'Missing core.DimSource', 1;

IF OBJECT_ID(N'core.DimDataFlag', N'U') IS NULL
    THROW 51005, 'Missing core.DimDataFlag', 1;
GO


-- =============================================
-- 2. CREATE FACT TABLE
-- =============================================

IF OBJECT_ID(
    N'core.FactWeatherHourly',
    N'U'
) IS NULL

BEGIN

    CREATE TABLE core.FactWeatherHourly
    (
        -- Primary key
        FactWeatherHourlyKey INT IDENTITY(1,1)
            NOT NULL,

        -- Dimension foreign keys
        DateKey INT NOT NULL,

        HourKey INT NOT NULL,

        LocationKey INT NOT NULL,

        SourceKey INT NOT NULL,

        DataFlagKey INT NOT NULL,

        LoadDateKey INT NOT NULL,

        -- Weather measures
        Temperature_C DECIMAL(6,2) NULL,

        Dewpoint_C DECIMAL(6,2) NULL,

        Humidity_Pct DECIMAL(5,2) NULL,

        Precip_mm DECIMAL(10,3) NULL,

        WindSpeed_ms DECIMAL(8,3) NULL,

        -- Degenerate dimension
        BatchId_DD INT NOT NULL,

        -- UTC observation timestamp
        ObservationUtc DATETIME2(0) NOT NULL,

        -- Latest update timestamp
        UpdatedAt DATETIME2(0) NOT NULL
            CONSTRAINT DF_FactWeatherHourly_UpdatedAt
            DEFAULT SYSUTCDATETIME(),

        -- Primary key constraint
        CONSTRAINT PK_FactWeatherHourly
            PRIMARY KEY (FactWeatherHourlyKey),

        -- Foreign keys
        CONSTRAINT FK_FactWeatherHourly_DimDate
            FOREIGN KEY (DateKey)
            REFERENCES core.DimDate(DateKey),

        CONSTRAINT FK_FactWeatherHourly_DimHour
            FOREIGN KEY (HourKey)
            REFERENCES core.DimHour(HourKey),

        CONSTRAINT FK_FactWeatherHourly_DimLocation
            FOREIGN KEY (LocationKey)
            REFERENCES core.DimLocation(LocationKey),

        CONSTRAINT FK_FactWeatherHourly_DimSource
            FOREIGN KEY (SourceKey)
            REFERENCES core.DimSource(SourceKey),

        CONSTRAINT FK_FactWeatherHourly_DimDataFlag
            FOREIGN KEY (DataFlagKey)
            REFERENCES core.DimDataFlag(DataFlagKey),

        CONSTRAINT FK_FactWeatherHourly_LoadDate
            FOREIGN KEY (LoadDateKey)
            REFERENCES core.DimDate(DateKey),

        -- Data validation
        CONSTRAINT CK_FactWeatherHourly_Humidity
            CHECK (
                Humidity_Pct IS NULL
                OR Humidity_Pct BETWEEN 0 AND 100
            ),

        CONSTRAINT CK_FactWeatherHourly_Precipitation
            CHECK (
                Precip_mm IS NULL
                OR Precip_mm >= 0
            ),

        CONSTRAINT CK_FactWeatherHourly_WindSpeed
            CHECK (
                WindSpeed_ms IS NULL
                OR WindSpeed_ms >= 0
            )
    );

END;
GO


-- =============================================
-- 3. UNIQUE INDEX ON FACT GRAIN
-- 1 hour x 1 location x 1 source
-- =============================================

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE name = 'UX_FactWeatherHourly_Grain'
      AND object_id = OBJECT_ID(
          'core.FactWeatherHourly'
      )
)
BEGIN

    CREATE UNIQUE NONCLUSTERED INDEX
        UX_FactWeatherHourly_Grain

    ON core.FactWeatherHourly
    (
        DateKey,
        HourKey,
        LocationKey,
        SourceKey
    );

END;
GO


-- =============================================
-- 4. COLUMNSTORE INDEX
-- For analytical queries
-- =============================================

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE name = 'NCCI_FactWeatherHourly'
      AND object_id = OBJECT_ID(
          'core.FactWeatherHourly'
      )
)
BEGIN

    CREATE NONCLUSTERED COLUMNSTORE INDEX
        NCCI_FactWeatherHourly

    ON core.FactWeatherHourly
    (
        DateKey,
        HourKey,
        LocationKey,
        SourceKey,
        DataFlagKey,
        LoadDateKey,
        Temperature_C,
        Dewpoint_C,
        Humidity_Pct,
        Precip_mm,
        WindSpeed_ms
    );

END;
GO


-- =============================================
-- 5. VERIFY TABLE
-- =============================================

SELECT
    TABLE_SCHEMA,
    TABLE_NAME
FROM INFORMATION_SCHEMA.TABLES
WHERE TABLE_SCHEMA = 'core'
  AND TABLE_NAME = 'FactWeatherHourly';
GO


-- Check columns
SELECT
    COLUMN_NAME,
    DATA_TYPE,
    IS_NULLABLE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = 'core'
  AND TABLE_NAME = 'FactWeatherHourly'
ORDER BY ORDINAL_POSITION;
GO


-- Check indexes
SELECT
    name,
    type_desc,
    is_unique
FROM sys.indexes
WHERE object_id = OBJECT_ID(
    'core.FactWeatherHourly'
)
ORDER BY name;
GO


-- Check foreign keys
SELECT
    name AS ForeignKeyName
FROM sys.foreign_keys
WHERE parent_object_id = OBJECT_ID(
    'core.FactWeatherHourly'
)
ORDER BY name;
GO


-- Primary Key
SELECT name
FROM sys.key_constraints
WHERE parent_object_id =
    OBJECT_ID('core.FactWeatherHourly')
  AND type = 'PK';

-- Foreign Keys
SELECT name
FROM sys.foreign_keys
WHERE parent_object_id =
    OBJECT_ID('core.FactWeatherHourly');

-- Indexes
SELECT
    name,
    type_desc,
    is_unique
FROM sys.indexes
WHERE object_id =
    OBJECT_ID('core.FactWeatherHourly')
ORDER BY name;