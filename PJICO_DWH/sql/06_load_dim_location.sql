-- =============================================
-- PJICO_DWH - LOAD core.DimLocation
-- Generated from validated CSV/JSON files
-- =============================================

USE PJICO_DWH;
GO

SET XACT_ABORT ON;

BEGIN TRY
    BEGIN TRANSACTION;

    -- Unknown location
    SET IDENTITY_INSERT core.DimLocation ON;

    IF NOT EXISTS (
        SELECT 1 FROM core.DimLocation
        WHERE LocationKey = -1
    )
    BEGIN
INSERT INTO core.DimLocation
        (
            LocationKey,
            LocationCode,
            LocationName,
            Latitude,
            Longitude,
            StationIcao,
            DistanceToStationKm,
            IsStationRepresentative,
            ProvinceNameRaw,
            ProvinceCode,
            ProvinceName,
            ProvinceDivisionType,
            Region,
            ProvinceCatalogVersion,
            ProvinceCodePrev,
            ProvinceNamePrev,
            EffectiveDate,
            ExpiryDate,
            IsCurrent
        )
        VALUES
        (
            -1,
            'UNKNOWN',
            N'Không xác định',
            0,
            0,
            'UNKN',
            0,
            0,
            N'Không xác định',
            -1,
            N'Chưa xác định',
            N'Chưa xác định',
            N'Chưa xác định',
            'UNKNOWN',
            -1,
            N'Chưa xác định',
            '1900-01-01',
            '2100-01-01',
            1
        );
    END;

    SET IDENTITY_INSERT core.DimLocation OFF;

    -- N01-01 - V1
    IF NOT EXISTS (SELECT 1 FROM core.DimLocation WHERE LocationCode = 'N01-01' AND EffectiveDate = '2020-01-01')
    BEGIN
        INSERT INTO core.DimLocation
        (
            LocationCode,
            LocationName,
            Latitude,
            Longitude,
            StationIcao,
            DistanceToStationKm,
            IsStationRepresentative,
            ProvinceNameRaw,
            ProvinceCode,
            ProvinceName,
            ProvinceDivisionType,
            Region,
            ProvinceCatalogVersion,
            ProvinceCodePrev,
            ProvinceNamePrev,
            EffectiveDate,
            ExpiryDate,
            IsCurrent
        )
        VALUES
        (
            'N01-01',
            N'Bắc Ninh',
            21.186000,
            106.076000,
            'VVNB',
            28.320000,
            1,
            N'Bắc Ninh',
            27,
            N'Tỉnh Bắc Ninh',
            N'tỉnh',
            N'Bắc',
            'V1',
            -1,
            N'Chưa xác định',
            '2020-01-01',
            '2025-07-01',
            0
        );
    END;

    -- N01-01 - V2
    IF NOT EXISTS (SELECT 1 FROM core.DimLocation WHERE LocationCode = 'N01-01' AND EffectiveDate = '2025-07-01')
    BEGIN
        INSERT INTO core.DimLocation
        (
            LocationCode,
            LocationName,
            Latitude,
            Longitude,
            StationIcao,
            DistanceToStationKm,
            IsStationRepresentative,
            ProvinceNameRaw,
            ProvinceCode,
            ProvinceName,
            ProvinceDivisionType,
            Region,
            ProvinceCatalogVersion,
            ProvinceCodePrev,
            ProvinceNamePrev,
            EffectiveDate,
            ExpiryDate,
            IsCurrent
        )
        VALUES
        (
            'N01-01',
            N'Bắc Ninh',
            21.186000,
            106.076000,
            'VVNB',
            28.320000,
            1,
            N'Bắc Ninh',
            24,
            N'Thành phố Bắc Ninh',
            N'thành phố trung ương',
            N'Bắc',
            'V2',
            27,
            N'Tỉnh Bắc Ninh',
            '2025-07-01',
            '2100-01-01',
            1
        );
    END;

    -- N01-02 - V1
    IF NOT EXISTS (SELECT 1 FROM core.DimLocation WHERE LocationCode = 'N01-02' AND EffectiveDate = '2020-01-01')
    BEGIN
        INSERT INTO core.DimLocation
        (
            LocationCode,
            LocationName,
            Latitude,
            Longitude,
            StationIcao,
            DistanceToStationKm,
            IsStationRepresentative,
            ProvinceNameRaw,
            ProvinceCode,
            ProvinceName,
            ProvinceDivisionType,
            Region,
            ProvinceCatalogVersion,
            ProvinceCodePrev,
            ProvinceNamePrev,
            EffectiveDate,
            ExpiryDate,
            IsCurrent
        )
        VALUES
        (
            'N01-02',
            N'Vĩnh Yên',
            21.310000,
            105.597000,
            'VVNB',
            23.860000,
            1,
            N'Vĩnh Phúc',
            26,
            N'Tỉnh Vĩnh Phúc',
            N'tỉnh',
            N'Bắc',
            'V1',
            -1,
            N'Chưa xác định',
            '2020-01-01',
            '2025-07-01',
            0
        );
    END;

    -- N01-02 - V2
    IF NOT EXISTS (SELECT 1 FROM core.DimLocation WHERE LocationCode = 'N01-02' AND EffectiveDate = '2025-07-01')
    BEGIN
        INSERT INTO core.DimLocation
        (
            LocationCode,
            LocationName,
            Latitude,
            Longitude,
            StationIcao,
            DistanceToStationKm,
            IsStationRepresentative,
            ProvinceNameRaw,
            ProvinceCode,
            ProvinceName,
            ProvinceDivisionType,
            Region,
            ProvinceCatalogVersion,
            ProvinceCodePrev,
            ProvinceNamePrev,
            EffectiveDate,
            ExpiryDate,
            IsCurrent
        )
        VALUES
        (
            'N01-02',
            N'Vĩnh Yên',
            21.310000,
            105.597000,
            'VVNB',
            23.860000,
            1,
            N'Vĩnh Phúc',
            25,
            N'Tỉnh Phú Thọ',
            N'tỉnh',
            N'Bắc',
            'V2',
            26,
            N'Tỉnh Vĩnh Phúc',
            '2025-07-01',
            '2100-01-01',
            1
        );
    END;

    -- N01-03 - V1
    IF NOT EXISTS (SELECT 1 FROM core.DimLocation WHERE LocationCode = 'N01-03' AND EffectiveDate = '2020-01-01')
    BEGIN
        INSERT INTO core.DimLocation
        (
            LocationCode,
            LocationName,
            Latitude,
            Longitude,
            StationIcao,
            DistanceToStationKm,
            IsStationRepresentative,
            ProvinceNameRaw,
            ProvinceCode,
            ProvinceName,
            ProvinceDivisionType,
            Region,
            ProvinceCatalogVersion,
            ProvinceCodePrev,
            ProvinceNamePrev,
            EffectiveDate,
            ExpiryDate,
            IsCurrent
        )
        VALUES
        (
            'N01-03',
            N'Thái Nguyên',
            21.594000,
            105.848000,
            'VVNB',
            42.050000,
            1,
            N'T. Thái Nguyên',
            19,
            N'Tỉnh Thái Nguyên',
            N'tỉnh',
            N'Bắc',
            'V1',
            -1,
            N'Chưa xác định',
            '2020-01-01',
            '2025-07-01',
            0
        );
    END;

    -- N01-03 - V2
    IF NOT EXISTS (SELECT 1 FROM core.DimLocation WHERE LocationCode = 'N01-03' AND EffectiveDate = '2025-07-01')
    BEGIN
        INSERT INTO core.DimLocation
        (
            LocationCode,
            LocationName,
            Latitude,
            Longitude,
            StationIcao,
            DistanceToStationKm,
            IsStationRepresentative,
            ProvinceNameRaw,
            ProvinceCode,
            ProvinceName,
            ProvinceDivisionType,
            Region,
            ProvinceCatalogVersion,
            ProvinceCodePrev,
            ProvinceNamePrev,
            EffectiveDate,
            ExpiryDate,
            IsCurrent
        )
        VALUES
        (
            'N01-03',
            N'Thái Nguyên',
            21.594000,
            105.848000,
            'VVNB',
            42.050000,
            1,
            N'T. Thái Nguyên',
            19,
            N'Tỉnh Thái Nguyên',
            N'tỉnh',
            N'Bắc',
            'V2',
            19,
            N'Tỉnh Thái Nguyên',
            '2025-07-01',
            '2100-01-01',
            1
        );
    END;

    -- N01-04 - V1
    IF NOT EXISTS (SELECT 1 FROM core.DimLocation WHERE LocationCode = 'N01-04' AND EffectiveDate = '2020-01-01')
    BEGIN
        INSERT INTO core.DimLocation
        (
            LocationCode,
            LocationName,
            Latitude,
            Longitude,
            StationIcao,
            DistanceToStationKm,
            IsStationRepresentative,
            ProvinceNameRaw,
            ProvinceCode,
            ProvinceName,
            ProvinceDivisionType,
            Region,
            ProvinceCatalogVersion,
            ProvinceCodePrev,
            ProvinceNamePrev,
            EffectiveDate,
            ExpiryDate,
            IsCurrent
        )
        VALUES
        (
            'N01-04',
            N'Sơn Tây',
            21.138000,
            105.505000,
            'VVNB',
            32.350000,
            1,
            N'HN',
            1,
            N'Thành phố Hà Nội',
            N'thành phố trung ương',
            N'Bắc',
            'V1',
            -1,
            N'Chưa xác định',
            '2020-01-01',
            '2025-07-01',
            0
        );
    END;

    -- N01-04 - V2
    IF NOT EXISTS (SELECT 1 FROM core.DimLocation WHERE LocationCode = 'N01-04' AND EffectiveDate = '2025-07-01')
    BEGIN
        INSERT INTO core.DimLocation
        (
            LocationCode,
            LocationName,
            Latitude,
            Longitude,
            StationIcao,
            DistanceToStationKm,
            IsStationRepresentative,
            ProvinceNameRaw,
            ProvinceCode,
            ProvinceName,
            ProvinceDivisionType,
            Region,
            ProvinceCatalogVersion,
            ProvinceCodePrev,
            ProvinceNamePrev,
            EffectiveDate,
            ExpiryDate,
            IsCurrent
        )
        VALUES
        (
            'N01-04',
            N'Sơn Tây',
            21.138000,
            105.505000,
            'VVNB',
            32.350000,
            1,
            N'HN',
            1,
            N'Thành phố Hà Nội',
            N'thành phố trung ương',
            N'Bắc',
            'V2',
            1,
            N'Thành phố Hà Nội',
            '2025-07-01',
            '2100-01-01',
            1
        );
    END;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH

    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    BEGIN TRY
        SET IDENTITY_INSERT core.DimLocation OFF;
    END TRY
    BEGIN CATCH
    END CATCH;

    THROW;
END CATCH;
GO

-- =============================================
-- 10. VERIFY DIMLOCATION
-- =============================================

SELECT
    LocationCode,
    LocationName,
    ProvinceName,
    ProvinceCode,
    ProvinceCatalogVersion,
    ProvinceNamePrev,
    DistanceToStationKm,
    IsStationRepresentative,
    EffectiveDate,
    ExpiryDate,
    IsCurrent
FROM core.DimLocation
ORDER BY LocationCode, EffectiveDate;

SELECT
    COUNT(*) AS TotalRows,
    COUNT(DISTINCT LocationCode) - 1 AS RealLocations
FROM core.DimLocation;

SELECT
    LocationCode,
    COUNT(*) AS CurrentVersions
FROM core.DimLocation
WHERE IsCurrent = 1
GROUP BY LocationCode
HAVING COUNT(*) > 1;

USE PJICO_DWH;
GO

-- 1. Tổng số bản ghi
SELECT
    COUNT(*) AS TotalRows,
    COUNT(DISTINCT LocationCode) AS TotalLocations
FROM core.DimLocation;

-- 2. Xem toàn bộ phiên bản địa điểm
SELECT
    LocationKey,
    LocationCode,
    LocationName,
    ProvinceName,
    ProvinceCatalogVersion,
    ProvinceNamePrev,
    DistanceToStationKm,
    EffectiveDate,
    ExpiryDate,
    IsCurrent
FROM core.DimLocation
ORDER BY LocationCode, EffectiveDate;

-- 3. Kiểm tra mỗi điểm chỉ có 1 phiên bản hiện hành
SELECT
    LocationCode,
    COUNT(*) AS CurrentVersions
FROM core.DimLocation
WHERE IsCurrent = 1
GROUP BY LocationCode;

-- 4. Kiểm tra số phiên bản theo danh mục
SELECT
    ProvinceCatalogVersion,
    COUNT(*) AS TotalRows
FROM core.DimLocation
WHERE LocationKey <> -1
GROUP BY ProvinceCatalogVersion;

SELECT
    LocationCode,
    ProvinceName AS CurrentProvince,
    ProvinceNamePrev AS PreviousProvince,
    ProvinceCode AS CurrentProvinceCode,
    ProvinceCodePrev AS PreviousProvinceCode
FROM core.DimLocation
WHERE IsCurrent = 1
ORDER BY LocationCode;