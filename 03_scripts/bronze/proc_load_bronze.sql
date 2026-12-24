USE [RoastlineWarehouse];
GO
-- The bundled UTF-8 files use LF endings and no embedded commas or newlines.
-- Only the five named destinations are accepted. Quote file names before executing.
CREATE OR ALTER PROCEDURE bronze.read_csv
    @target nvarchar(80), @path nvarchar(2048)
AS
BEGIN
    SET NOCOUNT ON;
    IF @target NOT IN (N'bronze.crm_cust_info',N'bronze.crm_prd_info',
                       N'bronze.erp_customer_location',N'bronze.erp_product_category',N'#delivery')
        THROW 52001, 'Unrecognized destination.', 1;
    DECLARE @sql nvarchar(max)=N'BULK INSERT '+@target+N' FROM '''
        +REPLACE(@path,'''','''''')+N''' WITH (FIRSTROW=2, FIELDTERMINATOR='','', ROWTERMINATOR=''0x0a'', MAXERRORS=0, TABLOCK);';
    EXEC sys.sp_executesql @sql;
END;
GO
-- Pass the folder ending in 01_datasets. Load history first, then changes.
CREATE OR ALTER PROCEDURE bronze.load_bronze
    @root nvarchar(1600), @feed varchar(12)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    IF @@TRANCOUNT<>0 THROW 52003, 'Call the loader outside a transaction.', 1;
    IF @feed IS NULL OR @feed NOT IN ('history','changes') THROW 52004, 'Specify history or changes.', 1;
    DECLARE @sep nchar(1)=CASE WHEN LEFT(@root,1)='/' THEN '/' ELSE '\' END;
    IF RIGHT(@root,1)<>@sep SET @root+=@sep;
    DECLARE @crm nvarchar(1800)=@root+'source_crm'+@sep,
            @erp nvarchar(1800)=@root+'source_erp'+@sep;
    DECLARE @path nvarchar(2048), @query nvarchar(max), @hash varbinary(32);
    INSERT audit.loads(feed_name,outcome) VALUES(@feed,'loading');
    DECLARE @id int=SCOPE_IDENTITY();
    BEGIN TRY
        BEGIN TRANSACTION;
        DECLARE @lock int;
        EXEC @lock=sys.sp_getapplock @Resource='RoastlineSales', @LockMode='Exclusive',
             @LockOwner='Transaction', @LockTimeout=30000;
        IF @lock<0 THROW 52002, 'A load is still active.', 1;
        SET @path=CASE @feed WHEN 'history' THEN @crm+'sales_details.csv'
                            ELSE @erp+'sales_changes.csv' END;
        SET @query=N'SELECT @digest=HASHBYTES(''SHA2_256'',BulkColumn) FROM OPENROWSET(BULK '''
                 +REPLACE(@path,'''','''''')+N''', SINGLE_BLOB) AS f;';
        EXEC sys.sp_executesql @query,N'@digest varbinary(32) OUTPUT',@digest=@hash OUTPUT;
        IF EXISTS (SELECT 1 FROM audit.loads WHERE fingerprint=@hash AND outcome IN ('staged','ok'))
        BEGIN
            UPDATE audit.loads SET outcome='skipped',fingerprint=@hash,ended_at=SYSUTCDATETIME()
            WHERE run_id=@id;
            COMMIT;
            PRINT 'Delivery already staged or applied. No rows added.';
            RETURN;
        END;
        -- The four reference files are static for this snapshot.
        IF NOT EXISTS (SELECT 1 FROM bronze.crm_cust_info)
        BEGIN
            DECLARE @file nvarchar(2048)=@crm+'cust_info.csv';
            EXEC bronze.read_csv N'bronze.crm_cust_info',@file;
            SET @file=@crm+'prd_info.csv';
            EXEC bronze.read_csv N'bronze.crm_prd_info',@file;
            SET @file=@erp+'customer_location.csv';
            EXEC bronze.read_csv N'bronze.erp_customer_location',@file;
            SET @file=@erp+'product_category.csv';
            EXEC bronze.read_csv N'bronze.erp_product_category',@file;
            IF NOT EXISTS(SELECT 1 FROM bronze.crm_cust_info) OR NOT EXISTS(SELECT 1 FROM bronze.crm_prd_info)
                THROW 52005, 'Empty reference data.', 1;
        END;
        CREATE TABLE #delivery (
            src_row int NOT NULL, line_id int NOT NULL, revision int NOT NULL,
            order_id int NOT NULL, sold_on date NOT NULL, buyer_id int NOT NULL,
            sku int NOT NULL, channel varchar(20) NOT NULL, units int NOT NULL,
            returned int NOT NULL, price int NOT NULL, cost int NOT NULL,
            discount int NOT NULL, fee int NOT NULL
        );
        EXEC bronze.read_csv N'#delivery',@path;
        IF NOT EXISTS(SELECT 1 FROM #delivery) THROW 52006, 'Empty delivery.', 1;
        IF @feed='history'
            INSERT bronze.crm_sales_details SELECT @id,* FROM #delivery;
        ELSE
            INSERT bronze.erp_sales_changes SELECT @id,* FROM #delivery;
        UPDATE audit.loads SET outcome='staged',fingerprint=@hash,
               received=(SELECT COUNT(*) FROM #delivery) WHERE run_id=@id;
        COMMIT;
        SELECT run_id,feed_name,received,outcome FROM audit.loads WHERE run_id=@id;
    END TRY
    BEGIN CATCH
        IF XACT_STATE()<>0 ROLLBACK;
        UPDATE audit.loads SET outcome='import failed',error_detail=LEFT(ERROR_MESSAGE(),2048),
               ended_at=SYSUTCDATETIME() WHERE run_id=@id;
        THROW;
    END CATCH
END;
GO
