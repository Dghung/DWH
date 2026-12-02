
USE PJICO_DWH;
GO

-- =============================================
-- 1. CREATE TABLE core.DimPayoutTier
-- =============================================

IF OBJECT_ID(N'core.DimPayoutTier', N'U') IS NULL
BEGIN
    CREATE TABLE core.DimPayoutTier
    (
        PayoutTierKey INT NOT NULL,

        ProductCode VARCHAR(10) NOT NULL,

        TierCode VARCHAR(30) NOT NULL,

        TierName NVARCHAR(100) NOT NULL,

        ThresholdMetric VARCHAR(20) NOT NULL,

        ThresholdUnit NVARCHAR(20) NOT NULL,

        MinThreshold DECIMAL(10,2) NULL,

        MaxThreshold DECIMAL(10,2) NULL,

        MinInclusive BIT NOT NULL,

        MaxInclusive BIT NOT NULL,

        PayoutRate DECIMAL(5,4) NOT NULL,

        Description NVARCHAR(250) NULL,

        CONSTRAINT PK_DimPayoutTier
            PRIMARY KEY (PayoutTierKey),

        CONSTRAINT UQ_DimPayoutTier
            UNIQUE (ProductCode, TierCode),

        CONSTRAINT CK_DimPayoutTier_Product
            CHECK (
                ProductCode IN ('MUA', 'NANG', 'UNKNOWN')
            ),

        CONSTRAINT CK_DimPayoutTier_Metric
            CHECK (
                ThresholdMetric IN (
                    'PRECIP_MM',
                    'EVENT_DAYS',
                    'UNKNOWN'
                )
            ),

        CONSTRAINT CK_DimPayoutTier_Rate
            CHECK (
                PayoutRate BETWEEN 0 AND 1
            ),

        CONSTRAINT CK_DimPayoutTier_Threshold
            CHECK (
                MinThreshold IS NULL
                OR MaxThreshold IS NULL
                OR MinThreshold <= MaxThreshold
            )
    );
END;
GO


-- =============================================
-- 2. INSERT UNKNOWN MEMBER
-- =============================================

IF NOT EXISTS (
    SELECT 1
    FROM core.DimPayoutTier
    WHERE PayoutTierKey = -1
)
BEGIN
    INSERT INTO core.DimPayoutTier
    (
        PayoutTierKey,
        ProductCode,
        TierCode,
        TierName,
        ThresholdMetric,
        ThresholdUnit,
        MinThreshold,
        MaxThreshold,
        MinInclusive,
        MaxInclusive,
        PayoutRate,
        Description
    )
    VALUES
    (
        -1,
        'UNKNOWN',
        'UNKNOWN',
        N'Không xác định',
        'UNKNOWN',
        N'Không xác định',
        NULL,
        NULL,
        0,
        0,
        0,
        N'Mức chi trả chưa xác định'
    );
END;
GO


-- =============================================
-- 3. INSERT MUA PAYOUT TIERS
-- =============================================

IF NOT EXISTS (
    SELECT 1
    FROM core.DimPayoutTier
    WHERE PayoutTierKey = 1
)
BEGIN
    INSERT INTO core.DimPayoutTier
    VALUES
    (
        1,
        'MUA',
        'MUA_01',
        N'Mưa rất to: trên 100 đến 150 mm',
        'PRECIP_MM',
        N'mm',
        100,
        150,
        0,
        1,
        0.20,
        N'Lượng mưa xác nhận > 100 và <= 150 mm'
    );
END;
GO

IF NOT EXISTS (
    SELECT 1
    FROM core.DimPayoutTier
    WHERE PayoutTierKey = 2
)
BEGIN
    INSERT INTO core.DimPayoutTier
    VALUES
    (
        2,
        'MUA',
        'MUA_02',
        N'Mưa rất to: trên 150 đến 200 mm',
        'PRECIP_MM',
        N'mm',
        150,
        200,
        0,
        1,
        0.40,
        N'Lượng mưa xác nhận > 150 và <= 200 mm'
    );
END;
GO

IF NOT EXISTS (
    SELECT 1
    FROM core.DimPayoutTier
    WHERE PayoutTierKey = 3
)
BEGIN
    INSERT INTO core.DimPayoutTier
    VALUES
    (
        3,
        'MUA',
        'MUA_03',
        N'Mưa rất to: trên 200 mm',
        'PRECIP_MM',
        N'mm',
        200,
        NULL,
        0,
        0,
        0.70,
        N'Lượng mưa xác nhận > 200 mm'
    );
END;
GO


-- =============================================
-- 4. INSERT NANG PAYOUT TIERS
-- =============================================

IF NOT EXISTS (
    SELECT 1
    FROM core.DimPayoutTier
    WHERE PayoutTierKey = 4
)
BEGIN
    INSERT INTO core.DimPayoutTier
    VALUES
    (
        4,
        'NANG',
        'NANG_01',
        N'Nắng nóng gay gắt: 3-4 ngày',
        'EVENT_DAYS',
        N'ngày',
        3,
        4,
        1,
        1,
        0.10,
        N'Đợt nắng nóng kéo dài từ 3 đến 4 ngày'
    );
END;
GO

IF NOT EXISTS (
    SELECT 1
    FROM core.DimPayoutTier
    WHERE PayoutTierKey = 5
)
BEGIN
    INSERT INTO core.DimPayoutTier
    VALUES
    (
        5,
        'NANG',
        'NANG_02',
        N'Nắng nóng gay gắt: 5-6 ngày',
        'EVENT_DAYS',
        N'ngày',
        5,
        6,
        1,
        1,
        0.25,
        N'Đợt nắng nóng kéo dài từ 5 đến 6 ngày'
    );
END;
GO

IF NOT EXISTS (
    SELECT 1
    FROM core.DimPayoutTier
    WHERE PayoutTierKey = 6
)
BEGIN
    INSERT INTO core.DimPayoutTier
    VALUES
    (
        6,
        'NANG',
        'NANG_03',
        N'Nắng nóng gay gắt: từ 7 ngày',
        'EVENT_DAYS',
        N'ngày',
        7,
        NULL,
        1,
        0,
        0.50,
        N'Đợt nắng nóng kéo dài từ 7 ngày trở lên'
    );
END;
GO


USE PJICO_DWH;
GO

SELECT
    PayoutTierKey,
    ProductCode,
    TierCode,
    TierName,
    ThresholdMetric,
    MinThreshold,
    MaxThreshold,
    MinInclusive,
    MaxInclusive,
    PayoutRate
FROM core.DimPayoutTier
ORDER BY PayoutTierKey;

SELECT
    ProductCode,
    COUNT(*) AS TotalTiers
FROM core.DimPayoutTier
GROUP BY ProductCode
ORDER BY ProductCode;