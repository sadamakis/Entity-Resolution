/*== TERMS OF USE ==================================================================================================
TERMS OF USE - PLACEHOLDER. Replace this block with text approved by the owner's legal counsel before sharing.
Entity resolution v3, release 3.3.0. Copyright (c) 2026 [OWNER]. All rights reserved.
Confidential. Provided to [RECIPIENT] under [AGREEMENT] solely to run entity resolution on the recipient's own data.
Do not redistribute, publish, or disclose this code to third parties without the owner's written permission.
Provided "as is", without warranty of any kind, express or implied. The owner is not liable for any loss or damage
arising from the use of this code or its results. The recipient is responsible for protecting the data it processes.
==================================================================================================================*/
/*
Entity resolution v3 (optional): synthetic volume generator. Fills the five #ER_* input tables with invented people,
in place of the mapping script, so you can measure run time and tempdb use on your server before using real data.
Every value is invented: generated names, SSNs, telephones, streets, and example.org emails.

Size: entity-resolution-v3-run-volume-test.sql sets it (People). Running this file on its own, edit @DefaultPeople.
Records are about 1.2 x People (0.8 SRC_B + 0.4 SRC_A). Plan on about 31 GB of tempdb and 45-50 minutes per 1,000,000
records; the script prints its estimate and what tempdb has now before generating anything.

Design (p = person number):
  Households of two people (p and its partner) share one address.
  SRC_B holds one record per person for 80% of people (p % 10 < 8); a quarter also carry the partner as CO_BORROWER.
  SRC_A holds one record per person for p % 10 IN (0,1,2,8): 30% of people appear in both sources (the true matches),
  8% appear in SRC_A only. SRC_A values carry formatting noise: phone punctuation, upper-case email, SSN dashes,
  spelled-out street suffixes. For p % 10 = 0 SRC_A also references the SRC_B account number (typed SRC_B_ACCOUNT).
Ground truth: SRC_A record 7000000000+p and SRC_B record 8000000000+p describe the same person;
entity-resolution-v3-volume-score.sql measures recall and precision against it after the engine has run.
*/
SET NOCOUNT ON;
DECLARE @DefaultPeople int = 100000;
DECLARE @People int = @DefaultPeople;
IF OBJECT_ID('tempdb..#ER_Volume_Size') IS NOT NULL
    SELECT @People = People FROM #ER_Volume_Size;
IF @People IS NULL OR @People < 1000 OR @People > 50000000
    THROW 51091, 'Volume generator: People must be between 1,000 and 50,000,000.', 1;

-- Size estimate and current tempdb space (file space is read in tempdb's context; disk space needs VIEW SERVER STATE).
DECLARE @Records bigint = CONVERT(bigint, @People) * 6 / 5;
DECLARE @EstimatedGB decimal(9,1) = CONVERT(decimal(9,1), @Records * 31.0 / 1000000);
DECLARE @EstimatedMinutes int = CONVERT(int, CEILING(@Records * 50.0 / 1000000));
DECLARE @SpaceSql nvarchar(400) = N'SELECT @a=SUM(CONVERT(bigint,size))*8/1048576.0, @u=SUM(CONVERT(bigint,FILEPROPERTY(name,''SpaceUsed'')))*8/1048576.0
  FROM sys.database_files WHERE type=0;';
DECLARE @AllocatedGB decimal(9,1), @UsedGB decimal(9,1), @DiskFreeGB decimal(9,1) = NULL;
EXEC tempdb.sys.sp_executesql @SpaceSql, N'@a decimal(9,1) OUTPUT, @u decimal(9,1) OUTPUT', @a=@AllocatedGB OUTPUT, @u=@UsedGB OUTPUT;
BEGIN TRY
    SELECT @DiskFreeGB = CONVERT(decimal(9,1), MIN(vs.available_bytes) / 1073741824.0)
    FROM tempdb.sys.database_files f CROSS APPLY sys.dm_os_volume_stats(2, f.file_id) vs WHERE f.type = 0;
END TRY
BEGIN CATCH
    SET @DiskFreeGB = NULL;
END CATCH;
PRINT CONCAT('Volume test: ', @People, ' people, about ', @Records, ' records. Estimated need: about ', @EstimatedGB,
    ' GB of tempdb and up to ', @EstimatedMinutes, CASE WHEN @EstimatedMinutes = 1 THEN ' minute' ELSE ' minutes' END,
    ' for the engine (measured rate; your server may differ).');
PRINT CONCAT('tempdb now: ', @AllocatedGB, ' GB allocated, ', @UsedGB, ' GB used, ', @AllocatedGB - @UsedGB, ' GB free inside its files; ',
    CASE WHEN @DiskFreeGB IS NULL THEN 'free disk space not visible to this login (needs VIEW SERVER STATE)'
         ELSE CONCAT(@DiskFreeGB, ' GB free on the tempdb disk') END,
    '. tempdb grows automatically when its files allow it; a run that runs out of space stops without affecting anything outside tempdb.');
IF @DiskFreeGB IS NOT NULL AND @AllocatedGB - @UsedGB + @DiskFreeGB < @EstimatedGB
    PRINT 'WARNING: tempdb free space plus free disk space is below the estimate; use fewer People or free space first.';

DROP TABLE IF EXISTS #VT_Person;

DROP TABLE IF EXISTS #ER_Source_Record;
DROP TABLE IF EXISTS #ER_Element_Input;
DROP TABLE IF EXISTS #ER_Address_Input;
DROP TABLE IF EXISTS #ER_Person_Input;
DROP TABLE IF EXISTS #ER_Person_DOB_Input;

DECLARE @FirstNames TABLE(i int PRIMARY KEY, n varchar(20));
INSERT @FirstNames SELECT ROW_NUMBER() OVER(ORDER BY v.n)-1, v.n FROM (VALUES
('AARON'),('ABIGAIL'),('ADRIAN'),('ALEXIS'),('ALVIN'),('AMBER'),('ANDRE'),('ANGELA'),('ARTHUR'),('AUDREY'),
('BRANDON'),('BRENDA'),('CALEB'),('CARMEN'),('CEDRIC'),('CELIA'),('COLIN'),('DAISY'),('DARREN'),('DELIA'),
('DEREK'),('DIANA'),('DUSTIN'),('EDITH'),('ELIAS'),('ELENA'),('EMMETT'),('ERIKA'),('FELIX'),('FIONA'),
('GAVIN'),('GLORIA'),('GRANT'),('HAZEL'),('HECTOR'),('HELENA'),('IVAN'),('IRIS'),('JASPER'),('JOANNA'),
('KEITH'),('KELSEY'),('LANCE'),('LYDIA'),('MARCUS'),('MIRIAM'),('NOLAN'),('NORA'),('OSCAR'),('OLIVIA'),
('PERCY'),('PAULA'),('QUINN'),('ROSA'),('RUSSELL'),('SELMA'),('TOBIAS'),('TESSA'),('VINCENT'),('WENDY')) v(n);
DECLARE @LastNames TABLE(i int PRIMARY KEY, n varchar(20));
INSERT @LastNames SELECT ROW_NUMBER() OVER(ORDER BY v.n)-1, v.n FROM (VALUES
('ABBOTT'),('ALDEN'),('ARCHER'),('BARLOW'),('BEASLEY'),('BENSON'),('BIRCH'),('BOWEN'),('BRADY'),('CALLOWAY'),
('CARVER'),('CHANDLER'),('COLBY'),('CONWAY'),('CROSBY'),('DALTON'),('DEVLIN'),('DORSEY'),('DUNCAN'),('EASTON'),
('ELLISON'),('FARLEY'),('FENTON'),('FLETCHER'),('GARLAND'),('GIBBS'),('GODWIN'),('GRAYSON'),('HALSEY'),('HARDIN'),
('HAWLEY'),('HOLLAND'),('HUXLEY'),('IVERSON'),('JARVIS'),('KEATON'),('KENDALL'),('KIRBY'),('LANDRY'),('LAWSON'),
('LINDQUIST'),('LOWELL'),('MADDOX'),('MALONE'),('MERCER'),('MORROW'),('NASH'),('NEWELL'),('OAKLEY'),('ORTEGA'),
('PALMER'),('PEMBERTON'),('PRESCOTT'),('QUINTERO'),('RAMSEY'),('REDDING'),('ROLLINS'),('SALAZAR'),('SAWYER'),('SHELTON'),
('SINCLAIR'),('SOMERS'),('STANTON'),('SUTTON'),('TALBOT'),('THATCHER'),('TOWNSEND'),('UPTON'),('VAUGHN'),('VEGA'),
('WALDEN'),('WARRICK'),('WEBSTER'),('WHITLOCK'),('WINSLOW'),('WOODARD'),('YATES'),('YORK'),('ZAMORA'),('ZIEGLER')) v(n);
DECLARE @Streets TABLE(i int PRIMARY KEY, n varchar(20));
INSERT @Streets SELECT ROW_NUMBER() OVER(ORDER BY v.n)-1, v.n FROM (VALUES
('ALDER'),('ASPEN'),('BAYBERRY'),('BEACON'),('BLUEBELL'),('BRAMBLE'),('BRIARWOOD'),('CANYON'),('CASCADE'),('CEDARCREST'),
('CHESTNUT'),('CLOVER'),('COPPER'),('CORAL'),('COTTONWOOD'),('CRESTVIEW'),('CYPRESS'),('DOGWOOD'),('DOVETAIL'),('DRIFTWOOD'),
('ELDERBERRY'),('EMBER'),('FAIRVIEW'),('FALCON'),('FERNHILL'),('FIRESIDE'),('FOXGLOVE'),('GARNET'),('GLADE'),('GOLDENROD'),
('GRANITE'),('HARBOR'),('HAWTHORN'),('HEATHER'),('HICKORY'),('HIGHLAND'),('HOLLOW'),('IRONWOOD'),('IVY'),('JUNCTION'),
('KESTREL'),('LAKEVIEW'),('LANTERN'),('LARKSPUR'),('LAUREL'),('LIMESTONE'),('LINDEN'),('MAGNOLIA'),('MARBLE'),('MEADOW'),
('MESA'),('MILLSTONE'),('MOONLIGHT'),('MULBERRY'),('NORTHWIND'),('OAKMONT'),('ORCHID'),('PEBBLE'),('PINECONE'),('PRAIRIE'),
('QUAIL'),('QUARRY'),('RAVEN'),('REDWOOD'),('RIDGELINE'),('RIVERBEND'),('ROSEWOOD'),('SADDLE'),('SAGEBRUSH'),('SANDSTONE'),
('SEQUOIA'),('SHADOW'),('SILVERBELL'),('SPARROW'),('SPRUCE'),('STARLING'),('STONEGATE'),('SUMMIT'),('SUNFLOWER'),('SYCAMORE'),
('TAMARACK'),('THISTLE'),('TIMBER'),('TRILLIUM'),('TULIP'),('TWILIGHT'),('VALLEY'),('VERBENA'),('VISTA'),('WALNUT'),
('WATERFORD'),('WHISPERING'),('WILDROSE'),('WILLOW'),('WINDMILL'),('WINTERGREEN'),('WISTERIA'),('WOODLAND'),('YARROW'),('ZEPHYR')) v(n);
DECLARE @Suffixes TABLE(i int PRIMARY KEY, Abbrev varchar(4), Word varchar(10));
INSERT @Suffixes VALUES(0,'ST','STREET'),(1,'AVE','AVENUE'),(2,'RD','ROAD'),(3,'LN','LANE'),(4,'DR','DRIVE');

;WITH n AS (SELECT TOP (@People) CONVERT(int,ROW_NUMBER() OVER(ORDER BY (SELECT NULL))) AS p
            FROM sys.all_columns a CROSS JOIN sys.all_columns b)
SELECT n.p,
       CASE WHEN n.p % 2 = 1 THEN n.p + 1 ELSE n.p - 1 END AS Partner,
       (n.p + 1) / 2 AS Household,
       f.n AS FirstName, l.n AS LastName,
       -- Name pairs repeat every 4,800 people; this DOB formula never repeats for the same name pair below 100M people.
       DATEADD(DAY,((n.p / 4800) * 101 + (n.p % 4800) * 7) % 21900,CONVERT(date,'1940-01-01')) AS DOB,
       CONCAT(RIGHT(CONCAT('00',1 + (n.p / 989901) % 665),3),RIGHT(CONCAT('0',1 + (n.p / 9999) % 99),2),
              RIGHT(CONCAT('000',1 + n.p % 9999),4)) AS SSN,
       CONCAT(200 + (n.p / 7000000) % 700,
              CASE WHEN 200 + (n.p / 10000) % 700 = 555 THEN 556 ELSE 200 + (n.p / 10000) % 700 END,
              RIGHT(CONCAT('000',n.p % 10000),4)) AS Phone,
       LOWER(CONCAT(f.n,'.',l.n,n.p,'@example.org')) AS Email
INTO #VT_Person
FROM n
JOIN @FirstNames f ON f.i = n.p % 60
JOIN @LastNames l ON l.i = (n.p / 60) % 80;
CREATE UNIQUE CLUSTERED INDEX CX_VT_Person ON #VT_Person(p);

-- Household address: number + street + suffix is unique per household; ZIP and city vary with it.
ALTER TABLE #VT_Person ADD StreetNumber varchar(10) NULL, StreetName varchar(30) NULL, SuffixAbbrev varchar(4) NULL,
    SuffixWord varchar(10) NULL, City varchar(30) NULL, ZIP varchar(5) NULL;
UPDATE v SET StreetNumber=CONVERT(varchar(10),1 + v.Household % 9000),
             StreetName=s.n, SuffixAbbrev=x.Abbrev, SuffixWord=x.Word,
             City=CONCAT('TESTVILLE ',v.Household % 50), ZIP=CONVERT(varchar(5),10001 + v.Household % 80000)
FROM #VT_Person v
JOIN @Streets s ON s.i = (v.Household / 9000) % 100
JOIN @Suffixes x ON x.i = (v.Household / 900000) % 5;

CREATE TABLE #ER_Source_Record(SourceSystem varchar(8) NOT NULL,SourceTable varchar(64) NOT NULL,RecordKey varchar(64) NOT NULL);
CREATE TABLE #ER_Element_Input(SourceSystem varchar(8) NOT NULL,RecordKey varchar(64) NOT NULL,EntityType varchar(16) NOT NULL,
    EntityRole varchar(24) NOT NULL,PersonRole varchar(16) NOT NULL,SourceColumn sysname NOT NULL,RawValue varchar(93) NULL,IdentifierType varchar(40) NULL);
CREATE TABLE #ER_Address_Input(SourceSystem varchar(8) NOT NULL,RecordKey varchar(64) NOT NULL,AddressRole varchar(16) NOT NULL,
    SourceColumn sysname NOT NULL,RawStreetLine varchar(512) NULL,RawStreetNumber varchar(128) NULL,RawStreetText varchar(512) NULL,
    RawUnit varchar(256) NULL,RawCity varchar(256) NULL,RawCounty varchar(256) NULL,RawCountyCode varchar(64) NULL,RawState varchar(64) NULL,RawZIP varchar(32) NULL);
CREATE TABLE #ER_Person_Input(SourceSystem varchar(8) NOT NULL,RecordKey varchar(64) NOT NULL,PersonRole varchar(16) NOT NULL,
    SSNRaw varchar(16) NULL,SSNSourceColumn sysname NULL,FirstNameRaw varchar(48) NULL,FirstNameSourceColumn sysname NULL,
    LastNameRaw varchar(63) NULL,LastNameSourceColumn sysname NULL,PropertyZIPRaw varchar(14) NULL,PropertyZIPSourceColumn sysname NULL);
CREATE TABLE #ER_Person_DOB_Input(SourceSystem varchar(8) NOT NULL,RecordKey varchar(64) NOT NULL,PersonRole varchar(16) NOT NULL,
    SourceColumn sysname NOT NULL,RawDOBValue varchar(64) NULL,CandidateDOB date NULL);

-- SRC_B: one account per person for 80% of people; every fourth account also carries the partner.
INSERT #ER_Source_Record(SourceSystem,SourceTable,RecordKey)
SELECT 'SRC_B','VOLUME_ACCOUNTS',CONVERT(varchar(20),8000000000 + CONVERT(bigint,v.p)) FROM #VT_Person v WHERE v.p % 10 < 8;
INSERT #ER_Element_Input(SourceSystem,RecordKey,EntityType,EntityRole,PersonRole,SourceColumn,RawValue,IdentifierType)
SELECT 'SRC_B',CONVERT(varchar(20),8000000000 + CONVERT(bigint,v.p)),e.EntityType,e.EntityRole,e.PersonRole,e.SourceColumn,e.RawValue,e.IdentifierType
FROM #VT_Person v
LEFT JOIN #VT_Person c ON c.p = v.Partner AND v.p % 4 = 0
CROSS APPLY (VALUES
    ('DOCUMENT','CURRENT','NOT_APPLICABLE','account_number',CONVERT(varchar(93),8000000000 + CONVERT(bigint,v.p)),'SRC_B_ACCOUNT'),
    ('TELEPHONE','CONTACT','UNKNOWN','contact_phone',CONVERT(varchar(93),v.Phone),NULL),
    ('EMAIL','PRIMARY','PRIMARY','owner_email',CONVERT(varchar(93),v.Email),NULL),
    ('EMAIL','CO_BORROWER','CO_BORROWER','joint_owner_email',CONVERT(varchar(93),c.Email),NULL)
) e(EntityType,EntityRole,PersonRole,SourceColumn,RawValue,IdentifierType)
WHERE v.p % 10 < 8 AND e.RawValue IS NOT NULL;
INSERT #ER_Address_Input(SourceSystem,RecordKey,AddressRole,SourceColumn,RawStreetLine,RawStreetNumber,RawStreetText,RawUnit,RawCity,RawState,RawZIP)
SELECT 'SRC_B',CONVERT(varchar(20),8000000000 + CONVERT(bigint,v.p)),a.AddressRole,a.SourceColumn,
       CONCAT(v.StreetNumber,' ',v.StreetName,' ',v.SuffixAbbrev),a.StreetNumber,a.StreetText,NULL,v.City,'TX',a.ZIP
FROM #VT_Person v
CROSS APPLY (VALUES('PROPERTY','street_number+street_name',v.StreetNumber,CONCAT(v.StreetName,' ',v.SuffixAbbrev),CONCAT(v.ZIP,'-1234')),
                   ('BILLING','billing_line',NULL,NULL,v.ZIP)) a(AddressRole,SourceColumn,StreetNumber,StreetText,ZIP)
WHERE v.p % 10 < 8;
INSERT #ER_Person_Input(SourceSystem,RecordKey,PersonRole,SSNRaw,SSNSourceColumn,FirstNameRaw,FirstNameSourceColumn,
                        LastNameRaw,LastNameSourceColumn,PropertyZIPRaw,PropertyZIPSourceColumn)
SELECT 'SRC_B',CONVERT(varchar(20),8000000000 + CONVERT(bigint,v.p)),r.PersonRole,r.SSN,'ssn',r.FirstName,'first_name',r.LastName,'last_name',v.ZIP,'zip'
FROM #VT_Person v
LEFT JOIN #VT_Person c ON c.p = v.Partner AND v.p % 4 = 0
CROSS APPLY (VALUES('PRIMARY',v.SSN,v.FirstName,v.LastName),('CO_BORROWER',c.SSN,c.FirstName,c.LastName)) r(PersonRole,SSN,FirstName,LastName)
WHERE v.p % 10 < 8 AND r.SSN IS NOT NULL;
INSERT #ER_Person_DOB_Input(SourceSystem,RecordKey,PersonRole,SourceColumn,RawDOBValue,CandidateDOB)
SELECT 'SRC_B',CONVERT(varchar(20),8000000000 + CONVERT(bigint,v.p)),r.PersonRole,'birth_date',CONVERT(char(10),r.DOB,23),r.DOB
FROM #VT_Person v
LEFT JOIN #VT_Person c ON c.p = v.Partner AND v.p % 4 = 0
CROSS APPLY (VALUES('PRIMARY',v.DOB),('CO_BORROWER',c.DOB)) r(PersonRole,DOB)
WHERE v.p % 10 < 8 AND r.DOB IS NOT NULL;

-- SRC_A: applications for p % 10 IN (0,1,2,8), with formatting noise.
INSERT #ER_Source_Record(SourceSystem,SourceTable,RecordKey)
SELECT 'SRC_A','VOLUME_APPLICATIONS',CONVERT(varchar(20),7000000000 + CONVERT(bigint,v.p)) FROM #VT_Person v WHERE v.p % 10 IN (0,1,2,8);
INSERT #ER_Element_Input(SourceSystem,RecordKey,EntityType,EntityRole,PersonRole,SourceColumn,RawValue,IdentifierType)
SELECT 'SRC_A',CONVERT(varchar(20),7000000000 + CONVERT(bigint,v.p)),e.EntityType,e.EntityRole,e.PersonRole,e.SourceColumn,e.RawValue,e.IdentifierType
FROM #VT_Person v
CROSS APPLY (VALUES
    ('DOCUMENT','CURRENT','NOT_APPLICABLE','application_id',CONVERT(varchar(93),7000000000 + CONVERT(bigint,v.p)),'SRC_A_APPLICATION'),
    ('DOCUMENT','PRIOR','NOT_APPLICABLE','prior_account_number',
        CASE WHEN v.p % 10 = 0 THEN CONVERT(varchar(93),8000000000 + CONVERT(bigint,v.p)) END,'SRC_B_ACCOUNT'),
    ('TELEPHONE','PRIMARY_PHONE','PRIMARY','applicant_phone',
        CONVERT(varchar(93),CASE WHEN v.p % 3 = 0 THEN CONCAT('(',LEFT(v.Phone,3),') ',SUBSTRING(v.Phone,4,3),'-',RIGHT(v.Phone,4)) ELSE v.Phone END),NULL),
    ('EMAIL','PRIMARY','PRIMARY','applicant_email',CONVERT(varchar(93),CASE WHEN v.p % 5 = 0 THEN UPPER(v.Email) ELSE v.Email END),NULL)
) e(EntityType,EntityRole,PersonRole,SourceColumn,RawValue,IdentifierType)
WHERE v.p % 10 IN (0,1,2,8) AND e.RawValue IS NOT NULL;
INSERT #ER_Address_Input(SourceSystem,RecordKey,AddressRole,SourceColumn,RawStreetLine,RawCity,RawState,RawZIP)
SELECT 'SRC_A',CONVERT(varchar(20),7000000000 + CONVERT(bigint,v.p)),a.AddressRole,a.SourceColumn,
       CONCAT(v.StreetNumber,' ',v.StreetName,' ',CASE WHEN v.p % 4 = 0 THEN v.SuffixWord ELSE v.SuffixAbbrev END),v.City,'TX',v.ZIP
FROM #VT_Person v
CROSS APPLY (VALUES('PROPERTY','property_street'),('MAILING','mailing_street')) a(AddressRole,SourceColumn)
WHERE v.p % 10 IN (0,1,2,8) AND (a.AddressRole='PROPERTY' OR v.p % 2 = 0);
INSERT #ER_Person_Input(SourceSystem,RecordKey,PersonRole,SSNRaw,SSNSourceColumn,FirstNameRaw,FirstNameSourceColumn,
                        LastNameRaw,LastNameSourceColumn,PropertyZIPRaw,PropertyZIPSourceColumn)
SELECT 'SRC_A',CONVERT(varchar(20),7000000000 + CONVERT(bigint,v.p)),'PRIMARY',
       CASE WHEN v.p % 2 = 0 THEN CONCAT(LEFT(v.SSN,3),'-',SUBSTRING(v.SSN,4,2),'-',RIGHT(v.SSN,4)) ELSE v.SSN END,'applicant_ssn',
       v.FirstName,'applicant_first_name',v.LastName,'applicant_last_name',v.ZIP,'property_zip'
FROM #VT_Person v WHERE v.p % 10 IN (0,1,2,8);
INSERT #ER_Person_DOB_Input(SourceSystem,RecordKey,PersonRole,SourceColumn,RawDOBValue,CandidateDOB)
SELECT 'SRC_A',CONVERT(varchar(20),7000000000 + CONVERT(bigint,v.p)),'PRIMARY','applicant_birth_date',CONVERT(char(10),v.DOB,23),v.DOB
FROM #VT_Person v WHERE v.p % 10 IN (0,1,2,8);

SELECT 'Source_Record' AS InputTable,COUNT_BIG(*) AS InputRows FROM #ER_Source_Record
UNION ALL SELECT 'Element_Input',COUNT_BIG(*) FROM #ER_Element_Input
UNION ALL SELECT 'Address_Input',COUNT_BIG(*) FROM #ER_Address_Input
UNION ALL SELECT 'Person_Input',COUNT_BIG(*) FROM #ER_Person_Input
UNION ALL SELECT 'Person_DOB_Input',COUNT_BIG(*) FROM #ER_Person_DOB_Input;
DROP TABLE #VT_Person;
PRINT 'Synthetic inputs ready. Next: entity-resolution-v3-engine.sql, then entity-resolution-v3-volume-score.sql, in this session.';
