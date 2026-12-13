
USE PJICO_DWH;
GO

-- 1. DimHour
SELECT
    HourKey,
    HourLabel,
    DayPeriod
FROM core.DimHour
ORDER BY HourKey;


-- 2. DimSource
SELECT
    SourceKey,
    SourceCode,
    SourceName
FROM core.DimSource
ORDER BY SourceKey;


-- 3. Kiem tra metadata DimDataFlag
SELECT
    c.column_id,
    c.name AS ColumnName,
    TYPE_NAME(c.user_type_id) AS DataType,
    c.is_nullable AS IsNullable,
    c.is_identity AS IsIdentity,
    dc.definition AS DefaultValue
FROM sys.columns c
LEFT JOIN sys.default_constraints dc
    ON dc.object_id = c.default_object_id
WHERE c.object_id = OBJECT_ID('core.DimDataFlag')
ORDER BY c.column_id;


-- 4. Cac dong hien co trong DimDataFlag
SELECT
    DataFlagKey,
    ChannelName,
    MessageType,
    CompletenessLevel,
    FlagDescription
FROM core.DimDataFlag
ORDER BY DataFlagKey;


-- 5. DimLocation: kiem tra hai phien ban SCD
SELECT
    LocationKey,
    LocationCode,
    EffectiveDate,
    ExpiryDate,
    IsCurrent
FROM core.DimLocation
WHERE LocationCode IN (
    'N01-01',
    'N01-02',
    'N01-03',
    'N01-04'
)
ORDER BY LocationCode, EffectiveDate;


-- 6. Kiem tra DateKey va HourKey
SELECT
    DateKey,
    CalendarDate
FROM core.DimDate
WHERE DateKey BETWEEN 20210101 AND 20210102
ORDER BY DateKey;
GO


USE PJICO_DWH;
GO

SELECT
    DataFlagKey,
    ChannelName,
    MessageType,
    CompletenessLevel,
    FlagDescription
FROM core.DimDataFlag
ORDER BY DataFlagKey;