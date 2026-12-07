
USE PJICO_DWH;
GO

IF OBJECT_ID(N'etl.UtcRoundTripTest', N'U') IS NOT NULL
    DROP TABLE etl.UtcRoundTripTest;
GO

CREATE TABLE etl.UtcRoundTripTest
(
    TestId INT IDENTITY(1,1) PRIMARY KEY,
    ObservationUtc DATETIME2(6) NOT NULL
);
GO

SELECT
    COUNT(*) AS TotalRows,
    MIN(ObservationUtc) AS FirstObservationUtc,
    MAX(ObservationUtc) AS LastObservationUtc
FROM etl.UtcRoundTripTest;

TRUNCATE TABLE etl.UtcRoundTripTest;