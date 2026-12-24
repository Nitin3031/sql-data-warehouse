-- Requires SQL Server 2019 or newer. Run in SSMS with an account allowed to create a database.
USE master;
GO
IF DB_ID(N'RoastlineWarehouse') IS NULL
    EXEC(N'CREATE DATABASE [RoastlineWarehouse]');
GO
USE [RoastlineWarehouse];
GO
-- New database only. Installation never drops or truncates a database.
IF EXISTS (SELECT 1 FROM sys.tables WHERE is_ms_shipped=0)
    THROW 52000, 'Use an empty project database. For a repeat delivery, use the load procedures.', 1;
IF SCHEMA_ID('audit') IS NULL EXEC(N'CREATE SCHEMA audit');
IF SCHEMA_ID('bronze') IS NULL EXEC(N'CREATE SCHEMA bronze');
IF SCHEMA_ID('silver') IS NULL EXEC(N'CREATE SCHEMA silver');
IF SCHEMA_ID('gold') IS NULL EXEC(N'CREATE SCHEMA gold');
GO
