
USE PJICO_DWH;
GO

-- 1. Tong so dong Fact hien tai
SELECT
    COUNT_BIG(*) AS TotalFactRows
FROM core.FactWeatherHourly;

-- 2. Kiem tra grain trung
SELECT
    DateKey,
    HourKey,
    LocationKey,
    SourceKey,
    COUNT(*) AS DuplicateCount
FROM core.FactWeatherHourly
GROUP BY
    DateKey,
    HourKey,
    LocationKey,
    SourceKey
HAVING COUNT(*) > 1;
GO
