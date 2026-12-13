
USE PJICO_DWH;
GO

-- =============================================
-- 1. CREATE TABLE core.DimHour
-- =============================================

IF OBJECT_ID(N'core.DimHour', N'U') IS NULL
BEGIN
    CREATE TABLE core.DimHour
    (
        HourKey INT NOT NULL,

        HourLabel NVARCHAR(20) NOT NULL,

        DayPeriod NVARCHAR(30) NOT NULL,

        CONSTRAINT PK_DimHour
            PRIMARY KEY (HourKey),

        CONSTRAINT CK_DimHour_HourKey
            CHECK (
                HourKey = -1
                OR HourKey BETWEEN 0 AND 23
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
    FROM core.DimHour
    WHERE HourKey = -1
)
BEGIN
    INSERT INTO core.DimHour
    (
        HourKey,
        HourLabel,
        DayPeriod
    )
    VALUES
    (
        -1,
        N'Không xác định',
        N'Không xác định'
    );
END;
GO


-- =============================================
-- 3. INSERT 24 HOURS
-- =============================================

INSERT INTO core.DimHour
(
    HourKey,
    HourLabel,
    DayPeriod
)

SELECT
    H.HourKey,

    RIGHT(
        '0' + CAST(H.HourKey AS VARCHAR(2)),
        2
    ) + ':00',

    CASE
        WHEN H.HourKey BETWEEN 0 AND 5
            THEN N'Đêm'

        WHEN H.HourKey BETWEEN 6 AND 11
            THEN N'Sáng'

        WHEN H.HourKey BETWEEN 12 AND 17
            THEN N'Chiều'

        ELSE N'Tối'
    END

FROM
(
    VALUES
        (0), (1), (2), (3), (4), (5),
        (6), (7), (8), (9), (10), (11),
        (12), (13), (14), (15), (16), (17),
        (18), (19), (20), (21), (22), (23)
) AS H(HourKey)

WHERE NOT EXISTS
(
    SELECT 1
    FROM core.DimHour D
    WHERE D.HourKey = H.HourKey
);
GO


USE PJICO_DWH;
GO

-- 1. Kiểm tra tổng số dòng
SELECT
    COUNT(*) AS TotalRows
FROM core.DimHour;

-- 2. Kiểm tra toàn bộ 24 giờ
SELECT
    HourKey,
    HourLabel,
    DayPeriod
FROM core.DimHour
ORDER BY HourKey;

-- 3. Kiểm tra số lượng giờ theo buổi
SELECT
    DayPeriod,
    COUNT(*) AS TotalHours
FROM core.DimHour
WHERE HourKey >= 0
GROUP BY DayPeriod
ORDER BY MIN(HourKey);

-- 4. Kiểm tra khóa không xác định
SELECT *
FROM core.DimHour
WHERE HourKey = -1;