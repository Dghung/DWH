
USE PJICO_DWH;
GO

-- =============================================
-- 1. CREATE TABLE core.DimDataFlag
-- =============================================

IF OBJECT_ID(N'core.DimDataFlag', N'U') IS NULL
BEGIN
    CREATE TABLE core.DimDataFlag
    (
        DataFlagKey INT IDENTITY(1,1) NOT NULL,

        ChannelName NVARCHAR(20) NOT NULL,

        MessageType NVARCHAR(20) NOT NULL,

        CompletenessLevel NVARCHAR(30) NOT NULL,

        FlagDescription NVARCHAR(200) NULL,

        CONSTRAINT PK_DimDataFlag
            PRIMARY KEY (DataFlagKey),

        -- Each combination must be unique
        CONSTRAINT UQ_DimDataFlag_Combination
            UNIQUE
            (
                ChannelName,
                MessageType,
                CompletenessLevel
            ),

        -- Valid channel values
        CONSTRAINT CK_DimDataFlag_Channel
            CHECK
            (
                ChannelName IN
                (
                    N'Định kỳ',
                    N'Lịch sử',
                    N'Không xác định'
                )
            ),

        -- Valid message types
        CONSTRAINT CK_DimDataFlag_Message
            CHECK
            (
                MessageType IN
                (
                    N'Gốc',
                    N'Sửa - COR',
                    N'Không xác định'
                )
            ),

        -- Valid completeness levels
        CONSTRAINT CK_DimDataFlag_Completeness
            CHECK
            (
                CompletenessLevel IN
                (
                    N'Đủ',
                    N'Thiếu một phần',
                    N'Không xác định'
                )
            )
    );
END;
GO


-- =============================================
-- 2. INSERT UNKNOWN MEMBER
-- =============================================

IF NOT EXISTS
(
    SELECT 1
    FROM core.DimDataFlag
    WHERE DataFlagKey = -1
)
BEGIN

    SET IDENTITY_INSERT core.DimDataFlag ON;

    INSERT INTO core.DimDataFlag
    (
        DataFlagKey,
        ChannelName,
        MessageType,
        CompletenessLevel,
        FlagDescription
    )
    VALUES
    (
        -1,
        N'Không xác định',
        N'Không xác định',
        N'Không xác định',
        N'Bản ghi dùng khi chưa xác định được trạng thái dữ liệu'
    );

    SET IDENTITY_INSERT core.DimDataFlag OFF;

END;
GO


-- =============================================
-- 3. VERIFY TABLE
-- =============================================

SELECT
    DataFlagKey,
    ChannelName,
    MessageType,
    CompletenessLevel,
    FlagDescription
FROM core.DimDataFlag
ORDER BY DataFlagKey;
GO


USE PJICO_DWH;
GO

SELECT
    TABLE_NAME
FROM INFORMATION_SCHEMA.TABLES
WHERE TABLE_SCHEMA = 'core'
  AND TABLE_NAME IN
  (
      'DimDate',
      'DimHour',
      'DimSource',
      'DimLocation',
      'DimDataFlag'
  )
ORDER BY TABLE_NAME;