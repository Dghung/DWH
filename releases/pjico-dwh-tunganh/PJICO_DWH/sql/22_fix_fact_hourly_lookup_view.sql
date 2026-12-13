
USE PJICO_DWH;
GO

CREATE OR ALTER VIEW core.v_FactWeatherHourly_UpsertLookup
AS
SELECT
    -- Primary key
    FactWeatherHourlyKey,

    -- Grain keys
    DateKey,
    HourKey,
    LocationKey,
    SourceKey,

    -- Measures
    Temperature_C,
    Dewpoint_C,
    Humidity_Pct,
    Precip_mm,
    WindSpeed_ms,

    -- Data flag
    DataFlagKey,

    -- UTC timestamp dạng String ISO
    CONVERT(
        VARCHAR(19),
        ObservationUtc,
        126
    ) AS ExistingObservationUtcText

FROM core.FactWeatherHourly;
GO
