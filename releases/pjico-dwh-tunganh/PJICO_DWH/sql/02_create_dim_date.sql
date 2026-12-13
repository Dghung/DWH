
USE PJICO_DWH;
GO

-- =============================================
-- 1. CREATE TABLE core.DimDate
-- =============================================

IF OBJECT_ID(N'core.DimDate', N'U') IS NULL
BEGIN
    CREATE TABLE core.DimDate
    (
        DateKey INT NOT NULL,

        CalendarDate DATE NULL,

        DayOfMonth TINYINT NULL,
        DayOfWeekNumber TINYINT NULL,
        DayName NVARCHAR(20) NOT NULL,

        WeekOfYear TINYINT NULL,

        MonthNumber TINYINT NULL,
        MonthName NVARCHAR(20) NOT NULL,

        QuarterNumber TINYINT NULL,

        YearNumber SMALLINT NULL,

        YearQuarter CHAR(7) NULL,
        YearMonth CHAR(7) NULL,

        IsWeekend BIT NOT NULL,
        IsHoliday BIT NOT NULL,

        HolidayName NVARCHAR(50) NULL,

        CONSTRAINT PK_DimDate
            PRIMARY KEY (DateKey)
    );
END;
GO


-- =============================================
-- 2. INSERT UNKNOWN DATE
-- DateKey = 19000101
-- =============================================

IF NOT EXISTS (
    SELECT 1
    FROM core.DimDate
    WHERE DateKey = 19000101
)
BEGIN
    INSERT INTO core.DimDate
    (
        DateKey,
        CalendarDate,
        DayName,
        MonthName,
        IsWeekend,
        IsHoliday
    )
    VALUES
    (
        19000101,
        NULL,
        N'Không xác định',
        N'Không xác định',
        0,
        0
    );
END;
GO


-- =============================================
-- 3. GENERATE CALENDAR 2020 - 2030
-- =============================================

;WITH DateSeries AS
(
    SELECT CAST('20200101' AS DATE) AS CalendarDate

    UNION ALL

    SELECT DATEADD(DAY, 1, CalendarDate)
    FROM DateSeries
    WHERE CalendarDate < CAST('20301231' AS DATE)
),

-- Tết Nguyên Đán: ngày mùng 1
TetDates AS
(
    SELECT CAST(HolidayDate AS DATE) AS HolidayDate
    FROM
    (
        VALUES
        ('20200125'),
        ('20210212'),
        ('20220201'),
        ('20230122'),
        ('20240210'),
        ('20250129'),
        ('20260217'),
        ('20270206'),
        ('20280126'),
        ('20290213'),
        ('20300202')
    ) AS T(HolidayDate)
)

INSERT INTO core.DimDate
(
    DateKey,
    CalendarDate,
    DayOfMonth,
    DayOfWeekNumber,
    DayName,
    WeekOfYear,
    MonthNumber,
    MonthName,
    QuarterNumber,
    YearNumber,
    YearQuarter,
    YearMonth,
    IsWeekend,
    IsHoliday,
    HolidayName
)

SELECT
    -- YYYYMMDD
    CONVERT(INT, CONVERT(CHAR(8), D.CalendarDate, 112)),

    D.CalendarDate,

    DAY(D.CalendarDate),

    -- Monday = 1, Sunday = 7
    ((DATEDIFF(
        DAY,
        CAST('19000101' AS DATE),
        D.CalendarDate
    ) % 7) + 1),

    CASE
        WHEN ((DATEDIFF(DAY, '19000101', D.CalendarDate) % 7) + 1) = 1
            THEN N'Thứ hai'
        WHEN ((DATEDIFF(DAY, '19000101', D.CalendarDate) % 7) + 1) = 2
            THEN N'Thứ ba'
        WHEN ((DATEDIFF(DAY, '19000101', D.CalendarDate) % 7) + 1) = 3
            THEN N'Thứ tư'
        WHEN ((DATEDIFF(DAY, '19000101', D.CalendarDate) % 7) + 1) = 4
            THEN N'Thứ năm'
        WHEN ((DATEDIFF(DAY, '19000101', D.CalendarDate) % 7) + 1) = 5
            THEN N'Thứ sáu'
        WHEN ((DATEDIFF(DAY, '19000101', D.CalendarDate) % 7) + 1) = 6
            THEN N'Thứ bảy'
        ELSE N'Chủ nhật'
    END,

    DATEPART(ISO_WEEK, D.CalendarDate),

    MONTH(D.CalendarDate),

    CASE MONTH(D.CalendarDate)
        WHEN 1 THEN N'Tháng 1'
        WHEN 2 THEN N'Tháng 2'
        WHEN 3 THEN N'Tháng 3'
        WHEN 4 THEN N'Tháng 4'
        WHEN 5 THEN N'Tháng 5'
        WHEN 6 THEN N'Tháng 6'
        WHEN 7 THEN N'Tháng 7'
        WHEN 8 THEN N'Tháng 8'
        WHEN 9 THEN N'Tháng 9'
        WHEN 10 THEN N'Tháng 10'
        WHEN 11 THEN N'Tháng 11'
        ELSE N'Tháng 12'
    END,

    DATEPART(QUARTER, D.CalendarDate),

    YEAR(D.CalendarDate),

    CONCAT(
        YEAR(D.CalendarDate),
        '-Q',
        DATEPART(QUARTER, D.CalendarDate)
    ),

    CONVERT(CHAR(7), D.CalendarDate, 126),

    CASE
        WHEN ((DATEDIFF(DAY, '19000101', D.CalendarDate) % 7) + 1)
             IN (6, 7)
        THEN 1
        ELSE 0
    END,

    CASE
        WHEN T.HolidayDate IS NOT NULL THEN 1
        WHEN MONTH(D.CalendarDate) = 4 AND DAY(D.CalendarDate) = 30 THEN 1
        WHEN MONTH(D.CalendarDate) = 5 AND DAY(D.CalendarDate) = 1 THEN 1
        WHEN MONTH(D.CalendarDate) = 9 AND DAY(D.CalendarDate) = 2 THEN 1
        ELSE 0
    END,

    CASE
        WHEN T.HolidayDate IS NOT NULL THEN N'Tết Nguyên Đán'
        WHEN MONTH(D.CalendarDate) = 4 AND DAY(D.CalendarDate) = 30
            THEN N'Ngày Giải phóng miền Nam'
        WHEN MONTH(D.CalendarDate) = 5 AND DAY(D.CalendarDate) = 1
            THEN N'Quốc tế Lao động'
        WHEN MONTH(D.CalendarDate) = 9 AND DAY(D.CalendarDate) = 2
            THEN N'Quốc khánh'
        ELSE NULL
    END

FROM DateSeries D

LEFT JOIN TetDates T
    ON D.CalendarDate = T.HolidayDate

WHERE NOT EXISTS
(
    SELECT 1
    FROM core.DimDate Existing
    WHERE Existing.DateKey =
        CONVERT(INT, CONVERT(CHAR(8), D.CalendarDate, 112))
)

OPTION (MAXRECURSION 0);
GO


USE PJICO_DWH;
GO

-- Kiểm tra tổng số dòng
SELECT
    COUNT(*) AS TotalRows,
    MIN(CalendarDate) AS FirstDate,
    MAX(CalendarDate) AS LastDate
FROM core.DimDate;

-- Kiểm tra dòng không xác định
SELECT *
FROM core.DimDate
WHERE DateKey = 19000101;

-- Xem 10 ngày đầu tiên
SELECT TOP 10 *
FROM core.DimDate
WHERE CalendarDate IS NOT NULL
ORDER BY CalendarDate;

-- Kiểm tra ngày lễ
SELECT
    CalendarDate,
    DayName,
    HolidayName
FROM core.DimDate
WHERE IsHoliday = 1
ORDER BY CalendarDate;