USE PJICO_DWH;
GO
IF OBJECT_ID(N'etl.StgContract', N'U') IS NULL
    CREATE TABLE etl.StgContract (
        StgId bigint IDENTITY PRIMARY KEY, LoadId varchar(36) NULL,
        SoHopDong varchar(30) NULL, KhachHang nvarchar(200) NULL, MaDiem varchar(10) NULL,
        SanPham varchar(10) NULL, SoTienBaoHiem decimal(18,2) NULL,
        NgayHieuLuc date NULL, NgayHetHan date NULL, NgayCapNhat date NULL
    );
IF COL_LENGTH(N'etl.StgContract',N'LoadId') IS NULL
    ALTER TABLE etl.StgContract ADD LoadId varchar(36) NULL, StgId bigint IDENTITY;
IF COL_LENGTH(N'core.DimContract',N'SourceUpdatedDate') IS NULL
    ALTER TABLE core.DimContract ADD SourceUpdatedDate date NULL, CustomerUpdatedDate date NULL;
GO
CREATE OR ALTER PROCEDURE etl.usp_LoadDimContract
    @FileName nvarchar(260), @LoadId varchar(36)=NULL, @FileHash char(40)=NULL, @FileSize bigint=NULL, @EmitResult bit=1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    DECLARE @BatchId int, @Read int, @Rejected int, @Inserted int=0, @Updated int=0, @Lock int;
    INSERT etl.BatchLog (JobName,StartedAt,Status,RowsRead,RowsInserted,RowsUpdated,RowsSkipped,RowsRejected)
    VALUES ('T_LOAD_DIM_CONTRACT',SYSUTCDATETIME(),'RUNNING',0,0,0,0,0);
    SET @BatchId=CONVERT(int,SCOPE_IDENTITY());
    BEGIN TRY
        BEGIN TRAN;
        EXEC @Lock=sys.sp_getapplock @Resource=N'PJICO:CONTRACT',@LockMode='Exclusive',
                                     @LockOwner='Transaction',@LockTimeout=30000;
        IF @Lock<0 THROW 51231,'Could not lock DimContract.',1;
        IF @FileHash IS NOT NULL
            EXEC etl.RegisterStagedFile 'HD',@FileName,@FileHash,@FileSize;

        SELECT s.*,
            CASE WHEN NULLIF(TRIM(s.SoHopDong),'') IS NULL THEN N'Thiếu số hợp đồng'
                 WHEN NULLIF(TRIM(s.KhachHang),'') IS NULL THEN N'Thiếu tên khách hàng'
                 WHEN s.NgayCapNhat IS NULL OR s.NgayCapNhat>='21000101' THEN N'Ngày cập nhật sai'
                 WHEN s.NgayHieuLuc IS NULL OR s.NgayHetHan IS NULL OR s.NgayHetHan<s.NgayHieuLuc THEN N'Thời hạn hợp đồng sai'
                 WHEN s.SanPham IS NULL OR s.SanPham NOT IN ('MUA','NANG') THEN N'Sản phẩm không hợp lệ'
                 WHEN s.SoTienBaoHiem IS NULL OR s.SoTienBaoHiem<0 THEN N'Số tiền bảo hiểm không hợp lệ'
                 WHEN NOT EXISTS (SELECT 1 FROM core.DimLocation l WHERE l.LocationCode=s.MaDiem AND l.LocationKey>0)
                      THEN N'Mã điểm không có trong DimLocation' END AS RejectReason
        INTO #Checked
        FROM etl.StgContract s WHERE s.LoadId=@LoadId OR (s.LoadId IS NULL AND @LoadId IS NULL);
        SET @Read=@@ROWCOUNT;
        IF @Read=0 THROW 51231,'Contract workbook has no data rows.',1;

        INSERT etl.RejectLog (BatchId,SourceCode,FileName,RowContent,Reason)
        SELECT @BatchId,'HD',@FileName,
               CONCAT(SoHopDong,'|',KhachHang,'|',MaDiem,'|',SanPham,'|',SoTienBaoHiem,
                      '|',NgayHieuLuc,'|',NgayHetHan,'|',NgayCapNhat),RejectReason
        FROM #Checked WHERE RejectReason IS NOT NULL;
        SET @Rejected=@@ROWCOUNT;
        DECLARE @Contract varchar(30), @Name nvarchar(200), @Location varchar(10), @Product varchar(10),
                @Amount decimal(18,2), @Start date, @End date, @Changed date, @Version date,
                @Exact int,@Covered int,@Successor date,@NameChanged date,@ExistingName nvarchar(200);
        DECLARE changes CURSOR LOCAL FAST_FORWARD FOR
            SELECT SoHopDong,KhachHang,MaDiem,SanPham,SoTienBaoHiem,NgayHieuLuc,NgayHetHan,NgayCapNhat
            FROM (SELECT *,ROW_NUMBER() OVER (PARTITION BY SoHopDong,NgayCapNhat ORDER BY StgId DESC) AS DuplicateRank
                  FROM #Checked WHERE RejectReason IS NULL) ranked
            WHERE DuplicateRank=1 ORDER BY SoHopDong,NgayCapNhat;
        OPEN changes;
        FETCH NEXT FROM changes INTO @Contract,@Name,@Location,@Product,@Amount,@Start,@End,@Changed;
        WHILE @@FETCH_STATUS=0
        BEGIN
            SELECT @Exact=NULL,@Covered=NULL,@Successor=NULL,@NameChanged=NULL,@ExistingName=NULL;
            SELECT TOP (1) @NameChanged=CustomerUpdatedDate,@ExistingName=CustomerName
            FROM core.DimContract WHERE ContractNo=@Contract ORDER BY CustomerUpdatedDate DESC,EffectiveDate DESC;
            SELECT @Exact=ContractKey FROM core.DimContract
            WHERE ContractNo=@Contract AND COALESCE(SourceUpdatedDate,EffectiveDate)=@Changed;
            SELECT @Covered=ContractKey FROM core.DimContract
            WHERE ContractNo=@Contract AND EffectiveDate<=@Changed AND ExpiryDate>@Changed;
            IF @Exact IS NOT NULL
            BEGIN
                UPDATE core.DimContract SET LocationCode=@Location,ProductCode=@Product,InsuredAmountVND=@Amount,
                    ContractStartDate=@Start,ContractEndDate=@End
                WHERE ContractKey=@Exact AND EXISTS (
                    SELECT @Location,@Product,@Amount,@Start,@End EXCEPT
                    SELECT LocationCode,ProductCode,InsuredAmountVND,ContractStartDate,ContractEndDate);
                SET @Updated+=@@ROWCOUNT;
            END
            ELSE IF @Covered IS NULL OR NOT EXISTS (
                SELECT 1 FROM core.DimContract WHERE ContractKey=@Covered AND LocationCode=@Location
                AND ProductCode=@Product AND InsuredAmountVND=@Amount
                AND ContractStartDate=@Start AND ContractEndDate=@End
            )
            BEGIN
                SET @Version=@Changed;
                IF @Covered IS NULL AND @Start<@Changed SET @Version=@Start;
                SELECT @Successor=MIN(EffectiveDate) FROM core.DimContract WHERE ContractNo=@Contract AND EffectiveDate>@Version;
                UPDATE core.DimContract SET ExpiryDate=@Version,IsCurrent=0
                WHERE ContractNo=@Contract AND EffectiveDate<@Version AND ExpiryDate>@Version;
                SET @Updated+=@@ROWCOUNT;
                INSERT core.DimContract (ContractNo,CustomerName,LocationCode,ProductCode,InsuredAmountVND,
                    ContractStartDate,ContractEndDate,EffectiveDate,ExpiryDate,IsCurrent,SourceUpdatedDate,CustomerUpdatedDate)
                VALUES (@Contract,CASE WHEN @NameChanged>@Changed THEN @ExistingName ELSE @Name END,
                        @Location,@Product,@Amount,@Start,@End,@Version,COALESCE(@Successor,CONVERT(date,'21000101')),
                        IIF(@Successor IS NULL,1,0),@Changed,IIF(@NameChanged>@Changed,@NameChanged,@Changed));
                SET @Inserted+=1;
            END;
            IF @NameChanged IS NULL OR @NameChanged<=@Changed
            BEGIN
                UPDATE core.DimContract SET CustomerName=@Name,CustomerUpdatedDate=@Changed
                WHERE ContractNo=@Contract AND (CustomerUpdatedDate IS NULL OR CustomerUpdatedDate<@Changed
                                                OR CustomerName COLLATE Latin1_General_100_BIN2<>@Name COLLATE Latin1_General_100_BIN2);
                SET @Updated+=@@ROWCOUNT;
            END;
            FETCH NEXT FROM changes INTO @Contract,@Name,@Location,@Product,@Amount,@Start,@End,@Changed;
        END;
        CLOSE changes;
        DEALLOCATE changes;

        DELETE FROM etl.StgContract WHERE LoadId=@LoadId OR (LoadId IS NULL AND @LoadId IS NULL);
        UPDATE etl.BatchLog SET Status='SUCCESS',EndedAt=SYSUTCDATETIME(),RowsRead=@Read,RowsInserted=@Inserted,
            RowsUpdated=@Updated,RowsSkipped=GREATEST(0,@Read-@Rejected-@Inserted-@Updated),RowsRejected=@Rejected
        WHERE BatchId=@BatchId;
        UPDATE etl.FileLog SET Status='LOADED',BatchId=@BatchId,RowsRead=@Read
        WHERE SourceCode='HD' AND ((@FileHash IS NOT NULL AND FileHash=@FileHash) OR (@FileHash IS NULL AND FileName=@FileName))
          AND Status IN ('NEW','ERROR');
        COMMIT;
        IF @EmitResult=1 SELECT @BatchId AS BatchId,@Read AS RowsRead,@Inserted AS VersionsInserted,@Updated AS RowsUpdated,@Rejected AS RowsRejected;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        UPDATE etl.BatchLog SET Status='FAILED',EndedAt=SYSUTCDATETIME(),ErrorMessage=ERROR_MESSAGE() WHERE BatchId=@BatchId;
        THROW;
    END CATCH;
END;
GO
