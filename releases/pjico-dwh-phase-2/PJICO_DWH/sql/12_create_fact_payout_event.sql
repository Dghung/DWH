
USE PJICO_DWH;
GO

-- =============================================
-- 1. CHECK REQUIRED DIMENSIONS
-- =============================================

IF OBJECT_ID(N'core.DimDate', N'U') IS NULL
    THROW 51201, 'Missing core.DimDate', 1;

IF OBJECT_ID(N'core.DimContract', N'U') IS NULL
    THROW 51202, 'Missing core.DimContract', 1;

IF OBJECT_ID(N'core.DimLocation', N'U') IS NULL
    THROW 51203, 'Missing core.DimLocation', 1;

IF OBJECT_ID(N'core.DimPayoutTier', N'U') IS NULL
    THROW 51204, 'Missing core.DimPayoutTier', 1;
GO


-- =============================================
-- 2. CREATE FACT TABLE
-- ACCUMULATING SNAPSHOT
-- =============================================

IF OBJECT_ID(
    N'core.FactPayoutEvent',
    N'U'
) IS NULL
BEGIN

    CREATE TABLE core.FactPayoutEvent
    (
        -- Primary Key
        FactPayoutEventKey INT IDENTITY(1,1)
            NOT NULL,

        -- Degenerate Dimension
        ContractNo_DD VARCHAR(30) NOT NULL,

        -- Event business key
        EventType VARCHAR(10) NOT NULL,

        -- Role-playing Date Dimensions
        EventStartDateKey INT NOT NULL,

        EventEndDateKey INT NOT NULL,

        DetectedDateKey INT NOT NULL,

        ClosedDateKey INT NOT NULL,

        -- Other Dimension Foreign Keys
        ContractKey INT NOT NULL,

        LocationKey INT NOT NULL,

        PayoutTierKey INT NOT NULL,

        -- Event measures
        EventDays INT NOT NULL,

        ConfirmedRain_mm DECIMAL(10,3) NULL,

        MaxTemp_C DECIMAL(6,2) NULL,

        PayoutRate DECIMAL(5,4) NULL,

        PayoutAmount_VND DECIMAL(18,2) NULL,

        -- Event status
        Status NVARCHAR(30) NOT NULL,

        -- Primary Key
        CONSTRAINT PK_FactPayoutEvent
            PRIMARY KEY (FactPayoutEventKey),

        -- Event type validation
        CONSTRAINT CK_FactPayoutEvent_EventType
            CHECK (
                EventType IN ('MUA', 'NANG')
            ),

        -- Event days validation
        CONSTRAINT CK_FactPayoutEvent_EventDays
            CHECK (
                EventDays >= 1
            ),

        -- Rain validation
        CONSTRAINT CK_FactPayoutEvent_Rain
            CHECK (
                ConfirmedRain_mm IS NULL
                OR ConfirmedRain_mm >= 0
            ),

        -- Payout rate validation
        CONSTRAINT CK_FactPayoutEvent_Rate
            CHECK (
                PayoutRate IS NULL
                OR PayoutRate BETWEEN 0 AND 1
            ),

        -- Payout amount validation
        CONSTRAINT CK_FactPayoutEvent_Amount
            CHECK (
                PayoutAmount_VND IS NULL
                OR PayoutAmount_VND >= 0
            ),

        -- Status validation
        CONSTRAINT CK_FactPayoutEvent_Status
            CHECK (
                LEN(LTRIM(RTRIM(Status))) > 0
            ),

        -- =====================================
        -- FOREIGN KEYS: 4 DATE ROLES
        -- =====================================

        CONSTRAINT FK_FactPayoutEvent_StartDate
            FOREIGN KEY (EventStartDateKey)
            REFERENCES core.DimDate(DateKey),

        CONSTRAINT FK_FactPayoutEvent_EndDate
            FOREIGN KEY (EventEndDateKey)
            REFERENCES core.DimDate(DateKey),

        CONSTRAINT FK_FactPayoutEvent_DetectedDate
            FOREIGN KEY (DetectedDateKey)
            REFERENCES core.DimDate(DateKey),

        CONSTRAINT FK_FactPayoutEvent_ClosedDate
            FOREIGN KEY (ClosedDateKey)
            REFERENCES core.DimDate(DateKey),

        -- =====================================
        -- FOREIGN KEYS: OTHER DIMENSIONS
        -- =====================================

        CONSTRAINT FK_FactPayoutEvent_Contract
            FOREIGN KEY (ContractKey)
            REFERENCES core.DimContract(ContractKey),

        CONSTRAINT FK_FactPayoutEvent_Location
            FOREIGN KEY (LocationKey)
            REFERENCES core.DimLocation(LocationKey),

        CONSTRAINT FK_FactPayoutEvent_PayoutTier
            FOREIGN KEY (PayoutTierKey)
            REFERENCES core.DimPayoutTier(PayoutTierKey)
    );

END;
GO


-- =============================================
-- 3. UNIQUE INDEX ON EVENT GRAIN
-- Contract + Event Type + Start Date
-- =============================================

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE name = 'UX_FactPayoutEvent_Grain'
      AND object_id = OBJECT_ID(
          'core.FactPayoutEvent'
      )
)
BEGIN

    CREATE UNIQUE NONCLUSTERED INDEX
        UX_FactPayoutEvent_Grain

    ON core.FactPayoutEvent
    (
        ContractKey,
        EventType,
        EventStartDateKey
    );

END;
GO


-- =============================================
-- 4. INDEX FOR LOCATION AND EVENT DATE
-- =============================================

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE name = 'IX_FactPayoutEvent_Location_Date'
      AND object_id = OBJECT_ID(
          'core.FactPayoutEvent'
      )
)
BEGIN

    CREATE NONCLUSTERED INDEX
        IX_FactPayoutEvent_Location_Date

    ON core.FactPayoutEvent
    (
        LocationKey,
        EventStartDateKey
    );

END;
GO


-- =============================================
-- 5. INDEX FOR STATUS
-- =============================================

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE name = 'IX_FactPayoutEvent_Status'
      AND object_id = OBJECT_ID(
          'core.FactPayoutEvent'
      )
)
BEGIN

    CREATE NONCLUSTERED INDEX
        IX_FactPayoutEvent_Status

    ON core.FactPayoutEvent(Status);

END;
GO


-- =============================================
-- 6. VERIFY TABLE
-- =============================================

-- Check table
SELECT
    TABLE_SCHEMA,
    TABLE_NAME
FROM INFORMATION_SCHEMA.TABLES
WHERE TABLE_SCHEMA = 'core'
  AND TABLE_NAME = 'FactPayoutEvent';
GO


-- Check columns
SELECT
    COLUMN_NAME,
    DATA_TYPE,
    IS_NULLABLE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = 'core'
  AND TABLE_NAME = 'FactPayoutEvent'
ORDER BY ORDINAL_POSITION;
GO


-- Check primary key
SELECT
    name,
    type_desc
FROM sys.key_constraints
WHERE parent_object_id =
    OBJECT_ID('core.FactPayoutEvent')
  AND type = 'PK';
GO


-- Check foreign keys
SELECT
    name AS ForeignKeyName
FROM sys.foreign_keys
WHERE parent_object_id =
    OBJECT_ID('core.FactPayoutEvent')
ORDER BY name;
GO


-- Check indexes
SELECT
    name,
    type_desc,
    is_unique
FROM sys.indexes
WHERE object_id =
    OBJECT_ID('core.FactPayoutEvent')
ORDER BY name;
GO



USE PJICO_DWH;
GO

-- 1. Kiểm tra tổng số dòng
SELECT COUNT(*) AS TotalRows
FROM core.FactPayoutEvent;


-- 2. Kiểm tra Primary Key
SELECT name
FROM sys.key_constraints
WHERE parent_object_id =
    OBJECT_ID('core.FactPayoutEvent')
  AND type = 'PK';


-- 3. Kiểm tra Foreign Keys
SELECT
    name AS ForeignKeyName
FROM sys.foreign_keys
WHERE parent_object_id =
    OBJECT_ID('core.FactPayoutEvent')
ORDER BY name;


-- 4. Đếm Foreign Keys
SELECT COUNT(*) AS TotalForeignKeys
FROM sys.foreign_keys
WHERE parent_object_id =
    OBJECT_ID('core.FactPayoutEvent');


-- 5. Kiểm tra Index
SELECT
    name,
    type_desc,
    is_unique
FROM sys.indexes
WHERE object_id =
    OBJECT_ID('core.FactPayoutEvent')
ORDER BY name;