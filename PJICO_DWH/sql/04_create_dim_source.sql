
USE PJICO_DWH;
GO

-- =============================================
-- 1. CREATE TABLE core.DimSource
-- =============================================

IF OBJECT_ID(N'core.DimSource', N'U') IS NULL
BEGIN
    CREATE TABLE core.DimSource
    (
        SourceKey INT NOT NULL,

        SourceCode VARCHAR(10) NOT NULL,

        SourceName NVARCHAR(100) NOT NULL,

        DataNature NVARCHAR(250) NOT NULL,

        DataFormat NVARCHAR(30) NOT NULL,

        TemporalResolution NVARCHAR(50) NOT NULL,

        SpatialResolution NVARCHAR(100) NOT NULL,

        HasPrecipitationData BIT NOT NULL,

        UsedForRainConfirmation BIT NOT NULL,

        CONSTRAINT PK_DimSource
            PRIMARY KEY (SourceKey),

        CONSTRAINT UQ_DimSource_SourceCode
            UNIQUE (SourceCode)
    );
END;
GO


-- =============================================
-- 2. INSERT UNKNOWN MEMBER
-- =============================================

IF NOT EXISTS
(
    SELECT 1
    FROM core.DimSource
    WHERE SourceKey = -1
)
BEGIN
    INSERT INTO core.DimSource
    (
        SourceKey,
        SourceCode,
        SourceName,
        DataNature,
        DataFormat,
        TemporalResolution,
        SpatialResolution,
        HasPrecipitationData,
        UsedForRainConfirmation
    )
    VALUES
    (
        -1,
        'UNKNOWN',
        N'Không xác định',
        N'Nguồn dữ liệu chưa xác định',
        N'Không xác định',
        N'Không xác định',
        N'Không xác định',
        0,
        0
    );
END;
GO


-- =============================================
-- 3. INSERT THREE WEATHER SOURCES
-- =============================================

INSERT INTO core.DimSource
(
    SourceKey,
    SourceCode,
    SourceName,
    DataNature,
    DataFormat,
    TemporalResolution,
    SpatialResolution,
    HasPrecipitationData,
    UsedForRainConfirmation
)

SELECT
    S.SourceKey,
    S.SourceCode,
    S.SourceName,
    S.DataNature,
    S.DataFormat,
    S.TemporalResolution,
    S.SpatialResolution,
    S.HasPrecipitationData,
    S.UsedForRainConfirmation

FROM
(
    VALUES

    -- Open-Meteo
    (
        1,
        'OM',
        N'Open-Meteo',
        N'Mô hình dự báo kết hợp tái phân tích ERA5',
        N'JSON',
        N'1 giờ',
        N'Ô lưới theo tọa độ API',
        1,
        1
    ),

    -- METAR (AWC + IEM)
    (
        2,
        'METAR',
        N'METAR',
        N'Quan trắc thực tế tại sân bay',
        N'XML / CSV',
        N'30 phút',
        N'Trạm quan trắc sân bay ICAO',
        1,
        0
    ),

    -- NASA POWER
    (
        3,
        'NP',
        N'NASA POWER',
        N'Tái phân tích MERRA-2',
        N'CSV',
        N'1 giờ',
        N'Ô lưới 0.5 x 0.625 do',
        1,
        1
    )

) AS S
(
    SourceKey,
    SourceCode,
    SourceName,
    DataNature,
    DataFormat,
    TemporalResolution,
    SpatialResolution,
    HasPrecipitationData,
    UsedForRainConfirmation
)

WHERE NOT EXISTS
(
    SELECT 1
    FROM core.DimSource D
    WHERE D.SourceCode = S.SourceCode
);
GO

