
USE PJICO_DWH;
GO

-- =============================================
-- 0. CHECK ETL SCHEMA
-- =============================================

IF NOT EXISTS (
    SELECT 1
    FROM sys.schemas
    WHERE name = 'etl'
)
BEGIN
    EXEC('CREATE SCHEMA etl');
END;
GO


-- =============================================
-- 1. CREATE etl.BatchLog
-- =============================================

IF OBJECT_ID(N'etl.BatchLog', N'U') IS NULL
BEGIN
    CREATE TABLE etl.BatchLog
    (
        BatchId INT IDENTITY(1,1) NOT NULL,

        JobName NVARCHAR(100) NOT NULL,

        StartedAt DATETIME2(0) NOT NULL
            CONSTRAINT DF_BatchLog_StartedAt
            DEFAULT SYSUTCDATETIME(),

        EndedAt DATETIME2(0) NULL,

        Status VARCHAR(10) NOT NULL
            CONSTRAINT DF_BatchLog_Status
            DEFAULT ('RUNNING'),

        RowsRead INT NOT NULL
            CONSTRAINT DF_BatchLog_RowsRead
            DEFAULT (0),

        RowsInserted INT NOT NULL
            CONSTRAINT DF_BatchLog_RowsInserted
            DEFAULT (0),

        RowsUpdated INT NOT NULL
            CONSTRAINT DF_BatchLog_RowsUpdated
            DEFAULT (0),

        RowsSkipped INT NOT NULL
            CONSTRAINT DF_BatchLog_RowsSkipped
            DEFAULT (0),

        RowsRejected INT NOT NULL
            CONSTRAINT DF_BatchLog_RowsRejected
            DEFAULT (0),

        ErrorMessage NVARCHAR(MAX) NULL,

        CONSTRAINT PK_BatchLog
            PRIMARY KEY (BatchId),

        CONSTRAINT CK_BatchLog_Status
            CHECK (
                Status IN (
                    'RUNNING',
                    'SUCCESS',
                    'FAILED'
                )
            ),

        CONSTRAINT CK_BatchLog_RowCounts
            CHECK (
                RowsRead >= 0
                AND RowsInserted >= 0
                AND RowsUpdated >= 0
                AND RowsSkipped >= 0
                AND RowsRejected >= 0
            ),

        CONSTRAINT CK_BatchLog_EndTime
            CHECK (
                EndedAt IS NULL
                OR EndedAt >= StartedAt
            )
    );
END;
GO


-- =============================================
-- 2. CREATE etl.FileLog
-- =============================================

IF OBJECT_ID(N'etl.FileLog', N'U') IS NULL
BEGIN
    CREATE TABLE etl.FileLog
    (
        FileId BIGINT IDENTITY(1,1) NOT NULL,

        SourceCode VARCHAR(10) NOT NULL,

        FileName NVARCHAR(260) NOT NULL,

        -- SHA-1 hexadecimal string: 40 characters
        FileHash CHAR(40) NOT NULL,

        FileSize BIGINT NOT NULL,

        WindowFromUtc DATETIME2(0) NULL,

        WindowToUtc DATETIME2(0) NULL,

        DownloadedAt DATETIME2(0) NOT NULL
            CONSTRAINT DF_FileLog_DownloadedAt
            DEFAULT SYSUTCDATETIME(),

        Status VARCHAR(10) NOT NULL
            CONSTRAINT DF_FileLog_Status
            DEFAULT ('NEW'),

        BatchId INT NULL,

        RowsRead INT NOT NULL
            CONSTRAINT DF_FileLog_RowsRead
            DEFAULT (0),

        CONSTRAINT PK_FileLog
            PRIMARY KEY (FileId),

        -- Detect identical files from one source
        CONSTRAINT UQ_FileLog_Source_Hash
            UNIQUE (SourceCode, FileHash),

        CONSTRAINT FK_FileLog_BatchLog
            FOREIGN KEY (BatchId)
            REFERENCES etl.BatchLog(BatchId),

        CONSTRAINT CK_FileLog_Status
            CHECK (
                Status IN (
                    'NEW',
                    'LOADED',
                    'DUPLICATE',
                    'ERROR'
                )
            ),

        CONSTRAINT CK_FileLog_FileSize
            CHECK (FileSize >= 0),

        CONSTRAINT CK_FileLog_RowsRead
            CHECK (RowsRead >= 0),

        CONSTRAINT CK_FileLog_Window
            CHECK (
                WindowFromUtc IS NULL
                OR WindowToUtc IS NULL
                OR WindowFromUtc <= WindowToUtc
            )
    );
END;
GO


-- =============================================
-- 3. CREATE etl.Watermark
-- =============================================

IF OBJECT_ID(N'etl.Watermark', N'U') IS NULL
BEGIN
    CREATE TABLE etl.Watermark
    (
        SourceCode VARCHAR(10) NOT NULL,

        LocationCode VARCHAR(20) NOT NULL,

        -- Latest timestamp with non-NULL data
        LastDataUtc DATETIME2(0) NULL,

        LastSuccessBatchId INT NULL,

        UpdatedAt DATETIME2(0) NOT NULL
            CONSTRAINT DF_Watermark_UpdatedAt
            DEFAULT SYSUTCDATETIME(),

        CONSTRAINT PK_Watermark
            PRIMARY KEY (
                SourceCode,
                LocationCode
            ),

        CONSTRAINT FK_Watermark_BatchLog
            FOREIGN KEY (LastSuccessBatchId)
            REFERENCES etl.BatchLog(BatchId)
    );
END;
GO


-- =============================================
-- 4. CREATE etl.RejectLog
-- =============================================

IF OBJECT_ID(N'etl.RejectLog', N'U') IS NULL
BEGIN
    CREATE TABLE etl.RejectLog
    (
        RejectId BIGINT IDENTITY(1,1) NOT NULL,

        BatchId INT NOT NULL,

        SourceCode VARCHAR(10) NOT NULL,

        FileName NVARCHAR(260) NOT NULL,

        RowContent NVARCHAR(MAX) NULL,

        Reason NVARCHAR(1000) NOT NULL,

        LoggedAt DATETIME2(0) NOT NULL
            CONSTRAINT DF_RejectLog_LoggedAt
            DEFAULT SYSUTCDATETIME(),

        CONSTRAINT PK_RejectLog
            PRIMARY KEY (RejectId),

        CONSTRAINT FK_RejectLog_BatchLog
            FOREIGN KEY (BatchId)
            REFERENCES etl.BatchLog(BatchId)
    );
END;
GO


-- =============================================
-- 5. INDEXES
-- =============================================

-- File lookup by source and status
IF NOT EXISTS (
    SELECT 1
    FROM sys.indexes
    WHERE name = 'IX_FileLog_Source_Status'
      AND object_id = OBJECT_ID('etl.FileLog')
)
BEGIN
    CREATE NONCLUSTERED INDEX IX_FileLog_Source_Status
    ON etl.FileLog(SourceCode, Status);
END;
GO


-- Batch history lookup
IF NOT EXISTS (
    SELECT 1
    FROM sys.indexes
    WHERE name = 'IX_BatchLog_Job_StartedAt'
      AND object_id = OBJECT_ID('etl.BatchLog')
)
BEGIN
    CREATE NONCLUSTERED INDEX IX_BatchLog_Job_StartedAt
    ON etl.BatchLog(JobName, StartedAt DESC);
END;
GO


-- Reject lookup by batch
IF NOT EXISTS (
    SELECT 1
    FROM sys.indexes
    WHERE name = 'IX_RejectLog_BatchId'
      AND object_id = OBJECT_ID('etl.RejectLog')
)
BEGIN
    CREATE NONCLUSTERED INDEX IX_RejectLog_BatchId
    ON etl.RejectLog(BatchId);
END;
GO


-- =============================================
-- 6. VERIFY FOUR CONTROL TABLES
-- =============================================

SELECT
    TABLE_SCHEMA,
    TABLE_NAME
FROM INFORMATION_SCHEMA.TABLES
WHERE TABLE_SCHEMA = 'etl'
  AND TABLE_NAME IN (
      'FileLog',
      'BatchLog',
      'Watermark',
      'RejectLog'
  )
ORDER BY TABLE_NAME;
GO


-- Check columns
SELECT
    TABLE_NAME,
    COLUMN_NAME,
    DATA_TYPE,
    IS_NULLABLE
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = 'etl'
  AND TABLE_NAME IN (
      'FileLog',
      'BatchLog',
      'Watermark',
      'RejectLog'
  )
ORDER BY TABLE_NAME, ORDINAL_POSITION;
GO


-- Check primary keys
SELECT
    OBJECT_NAME(parent_object_id) AS TableName,
    name AS PrimaryKeyName
FROM sys.key_constraints
WHERE type = 'PK'
  AND parent_object_id IN (
      OBJECT_ID('etl.FileLog'),
      OBJECT_ID('etl.BatchLog'),
      OBJECT_ID('etl.Watermark'),
      OBJECT_ID('etl.RejectLog')
  );
GO


-- Check foreign keys
SELECT
    OBJECT_NAME(parent_object_id) AS TableName,
    name AS ForeignKeyName
FROM sys.foreign_keys
WHERE parent_object_id IN (
    OBJECT_ID('etl.FileLog'),
    OBJECT_ID('etl.BatchLog'),
    OBJECT_ID('etl.Watermark'),
    OBJECT_ID('etl.RejectLog')
)
ORDER BY TableName;
GO


-- Check indexes
SELECT
    OBJECT_NAME(object_id) AS TableName,
    name AS IndexName,
    type_desc,
    is_unique
FROM sys.indexes
WHERE object_id IN (
    OBJECT_ID('etl.FileLog'),
    OBJECT_ID('etl.BatchLog'),
    OBJECT_ID('etl.Watermark'),
    OBJECT_ID('etl.RejectLog')
)
ORDER BY TableName, IndexName;
GO



-- Primary Keys
SELECT
    OBJECT_NAME(parent_object_id) AS TableName,
    name AS ConstraintName
FROM sys.key_constraints
WHERE type = 'PK'
AND SCHEMA_NAME(
    OBJECTPROPERTY(parent_object_id, 'SchemaId')
) = 'etl';

-- Foreign Keys
SELECT
    OBJECT_NAME(parent_object_id) AS TableName,
    name AS ForeignKeyName
FROM sys.foreign_keys
WHERE parent_object_id IN (
    OBJECT_ID('etl.FileLog'),
    OBJECT_ID('etl.BatchLog'),
    OBJECT_ID('etl.Watermark'),
    OBJECT_ID('etl.RejectLog')
)
ORDER BY TableName;


SELECT
    name,
    type_desc,
    is_unique
FROM sys.indexes
WHERE object_id = OBJECT_ID('etl.FileLog');