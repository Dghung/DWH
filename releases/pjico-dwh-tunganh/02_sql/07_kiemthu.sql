:ON ERROR EXIT
USE PJICO_DWH;
GO
SELECT DateKey,HourKey,LocationKey,SourceKey,COUNT_BIG(*) AS SoDong
FROM core.FactWeatherHourly GROUP BY DateKey,HourKey,LocationKey,SourceKey HAVING COUNT_BIG(*)>1;

SELECT COUNT_BIG(*) AS SoDong,SUM(Precip_mm) AS TongLuongMua,
       CHECKSUM_AGG(CHECKSUM(DateKey,HourKey,LocationKey,SourceKey,
           Temperature_C,Humidity_Pct,Precip_mm,WindSpeed_ms)) AS VanTay
FROM core.FactWeatherHourly;

SELECT LocationCode FROM core.DimLocation WHERE IsCurrent=1
GROUP BY LocationCode HAVING COUNT_BIG(*)>1;

SELECT ContractKey,EventType,EventStartDateKey,COUNT_BIG(*) AS SoDong
FROM core.FactPayoutEvent GROUP BY ContractKey,EventType,EventStartDateKey HAVING COUNT_BIG(*)>1;
