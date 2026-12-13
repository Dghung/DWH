
USE PJICO_DWH;
GO
SET QUOTED_IDENTIFIER ON;
GO

-- =============================================
-- 1. CREATE TABLE core.DimLocation
-- =============================================

IF OBJECT_ID(N'core.DimLocation', N'U') IS NULL
BEGIN
    CREATE TABLE core.DimLocation
    (
        -- Surrogate Key
        LocationKey INT IDENTITY(1,1) NOT NULL,

        -- Natural Key
        LocationCode VARCHAR(10) NOT NULL,

        -- Location information
        LocationName NVARCHAR(100) NOT NULL,

        Latitude DECIMAL(9,6) NOT NULL,

        Longitude DECIMAL(9,6) NOT NULL,

        -- Airport information
        StationIcao VARCHAR(4) NOT NULL,

        DistanceToStationKm DECIMAL(8,2) NOT NULL,

        IsStationRepresentative BIT NOT NULL,

        -- Original province from locations.csv
        ProvinceNameRaw NVARCHAR(100) NOT NULL,

        -- Current province information
        ProvinceCode INT NOT NULL
            CONSTRAINT DF_DimLocation_ProvinceCode
            DEFAULT (-1),

        ProvinceName NVARCHAR(100) NOT NULL
            CONSTRAINT DF_DimLocation_ProvinceName
            DEFAULT (N'Chưa xác định'),

        ProvinceDivisionType NVARCHAR(50) NOT NULL
            CONSTRAINT DF_DimLocation_DivisionType
            DEFAULT (N'Chưa xác định'),

        Region NVARCHAR(20) NOT NULL
            CONSTRAINT DF_DimLocation_Region
            DEFAULT (N'Chưa xác định'),

        ProvinceRegion AS (CONCAT(ProvinceName,N' – ',Region)) PERSISTED,

        -- Province catalog version
        ProvinceCatalogVersion VARCHAR(10) NOT NULL
            CONSTRAINT DF_DimLocation_CatalogVersion
            DEFAULT ('UNKNOWN'),

        -- SCD Type 3: previous province
        ProvinceCodePrev INT NOT NULL
            CONSTRAINT DF_DimLocation_ProvinceCodePrev
            DEFAULT (-1),

        ProvinceNamePrev NVARCHAR(100) NOT NULL
            CONSTRAINT DF_DimLocation_ProvinceNamePrev
            DEFAULT (N'Chưa xác định'),

        -- SCD Type 2
        EffectiveDate DATE NOT NULL,

        ExpiryDate DATE NOT NULL,

        IsCurrent BIT NOT NULL,

        -- Primary key
        CONSTRAINT PK_DimLocation
            PRIMARY KEY (LocationKey),

        -- Data validation
        CONSTRAINT CK_DimLocation_Latitude
            CHECK (Latitude BETWEEN -90 AND 90),

        CONSTRAINT CK_DimLocation_Longitude
            CHECK (Longitude BETWEEN -180 AND 180),

        CONSTRAINT CK_DimLocation_Distance
            CHECK (DistanceToStationKm >= 0),

        CONSTRAINT CK_DimLocation_EffectiveDate
            CHECK (EffectiveDate < ExpiryDate),

        CONSTRAINT CK_DimLocation_CatalogVersion
            CHECK (
                ProvinceCatalogVersion
                IN ('V1', 'V2', 'UNKNOWN')
            ),

        CONSTRAINT CK_DimLocation_Region
            CHECK (
                Region IN (
                    N'Bắc',
                    N'Trung',
                    N'Nam',
                    N'Chưa xác định'
                )
            )
    );
END;
GO


-- =============================================
-- 2. UNIQUE INDEX
-- Each location can have one version
-- starting at a particular effective date.
-- =============================================

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE name = 'UX_DimLocation_Code_EffectiveDate'
      AND object_id = OBJECT_ID('core.DimLocation')
)
BEGIN
    CREATE UNIQUE INDEX UX_DimLocation_Code_EffectiveDate
    ON core.DimLocation
    (
        LocationCode,
        EffectiveDate
    );
END;
GO


-- =============================================
-- 3. UNIQUE FILTERED INDEX
-- Each location can have only one current row.
-- =============================================

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE name = 'UX_DimLocation_Current'
      AND object_id = OBJECT_ID('core.DimLocation')
)
BEGIN
    CREATE UNIQUE INDEX UX_DimLocation_Current
    ON core.DimLocation(LocationCode)
    WHERE IsCurrent = 1;
END;
GO


-- =============================================
-- 4. INDEX FOR PROVINCE LOOKUP
-- =============================================

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE name = 'IX_DimLocation_Province'
      AND object_id = OBJECT_ID('core.DimLocation')
)
BEGIN
    CREATE INDEX IX_DimLocation_Province
    ON core.DimLocation
    (
        ProvinceCatalogVersion,
        ProvinceCode
    );
END;
GO



SELECT
    TABLE_SCHEMA,
    TABLE_NAME
FROM INFORMATION_SCHEMA.TABLES
WHERE TABLE_SCHEMA = 'core'
  AND TABLE_NAME = 'DimLocation';

SELECT
    COLUMN_NAME,
    DATA_TYPE,
    IS_NULLABLE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = 'core'
  AND TABLE_NAME = 'DimLocation'
ORDER BY ORDINAL_POSITION;

SELECT
    name,
    type_desc,
    is_unique,
    has_filter
FROM sys.indexes
WHERE object_id = OBJECT_ID('core.DimLocation')
ORDER BY name;
