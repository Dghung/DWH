
USE PJICO_DWH;
GO

-- =============================================
-- 1. CREATE TABLE core.DimContract
-- =============================================

IF OBJECT_ID(N'core.DimContract', N'U') IS NULL
BEGIN
    CREATE TABLE core.DimContract
    (
        -- Surrogate Key
        ContractKey INT IDENTITY(1,1) NOT NULL,

        -- Natural Key
        ContractNo VARCHAR(30) NOT NULL,

        CustomerName NVARCHAR(200) NOT NULL,

        LocationCode VARCHAR(10) NOT NULL,

        ProductCode VARCHAR(10) NOT NULL,

        InsuredAmountVND DECIMAL(18,2) NOT NULL,

        -- Contract coverage period
        ContractStartDate DATE NOT NULL,

        ContractEndDate DATE NOT NULL,

        -- SCD Type 2 version period
        EffectiveDate DATE NOT NULL,

        ExpiryDate DATE NOT NULL,

        IsCurrent BIT NOT NULL,

        CONSTRAINT PK_DimContract
            PRIMARY KEY (ContractKey),

        CONSTRAINT CK_DimContract_Product
            CHECK (
                ProductCode IN (
                    'MUA',
                    'NANG',
                    'UNKNOWN'
                )
            ),

        CONSTRAINT CK_DimContract_Amount
            CHECK (InsuredAmountVND >= 0),

        CONSTRAINT CK_DimContract_CoverageDate
            CHECK (
                ContractStartDate <= ContractEndDate
            ),

        CONSTRAINT CK_DimContract_VersionDate
            CHECK (
                EffectiveDate < ExpiryDate
            )
    );
END;
GO


-- =============================================
-- 2. UNIQUE INDEX
-- One contract version per effective date
-- =============================================

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE name = 'UX_DimContract_No_EffectiveDate'
      AND object_id = OBJECT_ID('core.DimContract')
)
BEGIN
    CREATE UNIQUE INDEX UX_DimContract_No_EffectiveDate
    ON core.DimContract
    (
        ContractNo,
        EffectiveDate
    );
END;
GO


-- =============================================
-- 3. UNIQUE FILTERED INDEX
-- Only one current version per contract
-- =============================================

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE name = 'UX_DimContract_Current'
      AND object_id = OBJECT_ID('core.DimContract')
)
BEGIN
    CREATE UNIQUE INDEX UX_DimContract_Current
    ON core.DimContract(ContractNo)
    WHERE IsCurrent = 1;
END;
GO


-- =============================================
-- 4. INDEX FOR CONTRACT LOOKUP
-- =============================================

IF NOT EXISTS
(
    SELECT 1
    FROM sys.indexes
    WHERE name = 'IX_DimContract_Location'
      AND object_id = OBJECT_ID('core.DimContract')
)
BEGIN
    CREATE INDEX IX_DimContract_Location
    ON core.DimContract(LocationCode);
END;
GO


-- =============================================
-- 5. INSERT UNKNOWN MEMBER
-- =============================================

IF NOT EXISTS
(
    SELECT 1
    FROM core.DimContract
    WHERE ContractKey = -1
)
BEGIN

    SET IDENTITY_INSERT core.DimContract ON;

    INSERT INTO core.DimContract
    (
        ContractKey,
        ContractNo,
        CustomerName,
        LocationCode,
        ProductCode,
        InsuredAmountVND,
        ContractStartDate,
        ContractEndDate,
        EffectiveDate,
        ExpiryDate,
        IsCurrent
    )
    VALUES
    (
        -1,
        'UNKNOWN',
        N'Không xác định',
        'UNKNOWN',
        'UNKNOWN',
        0,
        '19000101',
        '19000101',
        '19000101',
        '21000101',
        1
    );

    SET IDENTITY_INSERT core.DimContract OFF;

END;
GO


-- =============================================
-- 6. VERIFY TABLE
-- =============================================

SELECT
    ContractKey,
    ContractNo,
    CustomerName,
    ProductCode,
    InsuredAmountVND,
    EffectiveDate,
    ExpiryDate,
    IsCurrent
FROM core.DimContract
ORDER BY ContractKey;
GO


USE PJICO_DWH;
GO

-- Kiểm tra tổng số dòng
SELECT
    COUNT(*) AS TotalRows
FROM core.DimContract;

-- Kiểm tra dòng không xác định
SELECT *
FROM core.DimContract
WHERE ContractKey = -1;

-- Kiểm tra cấu trúc bảng
SELECT
    COLUMN_NAME,
    DATA_TYPE,
    IS_NULLABLE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = 'core'
  AND TABLE_NAME = 'DimContract'
ORDER BY ORDINAL_POSITION;

-- Kiểm tra Index
SELECT
    name,
    type_desc,
    is_unique,
    has_filter
FROM sys.indexes
WHERE object_id = OBJECT_ID('core.DimContract')
ORDER BY name;