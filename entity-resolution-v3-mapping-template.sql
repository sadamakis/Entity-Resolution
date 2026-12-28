/*== TERMS OF USE ==================================================================================================
TERMS OF USE - PLACEHOLDER. Replace this block with text approved by the owner's legal counsel before sharing.
Entity resolution v3, release 3.3.0. Copyright (c) 2026 [OWNER]. All rights reserved.
Confidential. Provided to [RECIPIENT] under [AGREEMENT] solely to run entity resolution on the recipient's own data.
Do not redistribute, publish, or disclose this code to third parties without the owner's written permission.
Provided "as is", without warranty of any kind, express or implied. The owner is not liable for any loss or damage
arising from the use of this code or its results. The recipient is responsible for protecting the data it processes.
==================================================================================================================*/
/*
Entity resolution v3: input mapping template.

Run order, all in one session (temporary tables are session-scoped):
  1. entity-resolution-v3-settings.sql   selects PRODUCTION and holds every tunable setting,
  2. this script                          creates and fills the five #ER_* input tables,
  3. entity-resolution-v3-engine.sql     unchanged.
Launchers run all three in one session (SSMS or Visual Studio SQLCMD Mode, or sqlcmd):
  entity-resolution-v3-run-sample.sql   runs this script as shipped (the built-in sample) and checks the two expected pairs;
  entity-resolution-v3-run-all.sql      runs this script after you replace the sample with your own tables.
Separate query windows are separate sessions and cannot see each other's temporary tables.
This script:
  1. creates the five #ER_* input tables the engine reads (do not change their names, columns, or widths), and
  2. fills them from source tables. The sample below maps two small synthetic tables; replace section 2 with your
     own tables and adjust the SELECTs in section 3. Read your tables with three-part names (Database.Schema.Table),
     because the engine itself runs in tempdb.
For this sample, or any trial extract with fewer than about 100,000 records, set ApplyPopulationPercentageLimits to 0
in the settings file (run-sample does this for the sample): population-share limits assume large inputs and would
otherwise quarantine almost every value.

MAPPING RULES
  SourceSystem   'SRC_A' or 'SRC_B'. Candidate pairs are produced between SRC_A and SRC_B records; entities are
                 resolved across both. Several datasets may feed one SourceSystem; label each with SourceTable.
  RecordKey      unique within its SourceSystem; every other input row references a record by SourceSystem + RecordKey.
  DOCUMENT rows  need an IdentifierType that names the numbering series (letters, digits, underscores). Documents
                 match only within the same IdentifierType. Use the same type for two columns only when both hold
                 numbers from one series (for example, a reference in SRC_A to SRC_B's account number).
  PersonRole     PRIMARY or CO_BORROWER for people. A telephone or email whose owner is unknown uses UNKNOWN; it stays
                 evidence on the record and never joins a Person. Identifiers use NOT_APPLICABLE.
  AddressRole    PROPERTY, MAILING, or BILLING. Supply either a full street line (RawStreetLine) or structured fields
                 (RawStreetNumber + RawStreetText), or both.
  DOB            One row per candidate. Convert source-specific date formats and default dates (for example a
                 0 or 1900-01-01 placeholder) before loading; leave CandidateDOB NULL and keep RawDOBValue when a
                 value cannot be converted. Different valid candidates for one person make the DOB ambiguous.
  Values         Load raw values; the engine trims, normalizes, and rejects placeholders. A value longer than its
                 column width stops the engine (no silent truncation).
*/
SET NOCOUNT ON;

/**********************************************************************
 1. INPUT TABLES (fixed contract; the engine checks columns, widths, and required values)
**********************************************************************/
DROP TABLE IF EXISTS #ER_Source_Record;
DROP TABLE IF EXISTS #ER_Element_Input;
DROP TABLE IF EXISTS #ER_Address_Input;
DROP TABLE IF EXISTS #ER_Person_Input;
DROP TABLE IF EXISTS #ER_Person_DOB_Input;

CREATE TABLE #ER_Source_Record
(
    SourceSystem varchar(8) NOT NULL,      -- SRC_A or SRC_B
    SourceTable varchar(64) NOT NULL,      -- label of the dataset the record came from
    RecordKey varchar(64) NOT NULL         -- unique within SourceSystem
);
CREATE TABLE #ER_Element_Input
(
    SourceSystem varchar(8) NOT NULL,
    RecordKey varchar(64) NOT NULL,
    EntityType varchar(16) NOT NULL,       -- DOCUMENT, TELEPHONE, or EMAIL
    EntityRole varchar(24) NOT NULL,       -- free label, for example CURRENT, PRIOR, PRIMARY_HOME
    PersonRole varchar(16) NOT NULL,       -- PRIMARY, CO_BORROWER, UNKNOWN, or NOT_APPLICABLE
    SourceColumn sysname NOT NULL,         -- source column name, kept for lineage
    RawValue varchar(93) NULL,             -- DOCUMENT values: at most 52 characters
    IdentifierType varchar(40) NULL        -- required for DOCUMENT rows
);
CREATE TABLE #ER_Address_Input
(
    SourceSystem varchar(8) NOT NULL,
    RecordKey varchar(64) NOT NULL,
    AddressRole varchar(16) NOT NULL,      -- PROPERTY, MAILING, or BILLING; one row per record and role
    SourceColumn sysname NOT NULL,
    RawStreetLine varchar(512) NULL,
    RawStreetNumber varchar(128) NULL,
    RawStreetText varchar(512) NULL,
    RawUnit varchar(256) NULL,
    RawCity varchar(256) NULL,
    RawCounty varchar(256) NULL,
    RawCountyCode varchar(64) NULL,
    RawState varchar(64) NULL,
    RawZIP varchar(32) NULL
);
CREATE TABLE #ER_Person_Input
(
    SourceSystem varchar(8) NOT NULL,
    RecordKey varchar(64) NOT NULL,
    PersonRole varchar(16) NOT NULL,       -- PRIMARY or CO_BORROWER; one row per record and role
    SSNRaw varchar(16) NULL,
    SSNSourceColumn sysname NULL,
    FirstNameRaw varchar(48) NULL,
    FirstNameSourceColumn sysname NULL,
    LastNameRaw varchar(63) NULL,
    LastNameSourceColumn sysname NULL,
    PropertyZIPRaw varchar(14) NULL,       -- ZIP of the record's property; used by the Email/Telephone + ZIP evidence
    PropertyZIPSourceColumn sysname NULL
);
CREATE TABLE #ER_Person_DOB_Input
(
    SourceSystem varchar(8) NOT NULL,
    RecordKey varchar(64) NOT NULL,
    PersonRole varchar(16) NOT NULL,       -- PRIMARY or CO_BORROWER
    SourceColumn sysname NOT NULL,
    RawDOBValue varchar(64) NULL,          -- value as received
    CandidateDOB date NULL                 -- converted date; NULL when the value could not be converted
);

/**********************************************************************
 2. SAMPLE SOURCE TABLES (synthetic; delete this section and point section 3 at your own tables)
    Designed outcomes:
      7100000001 / 8200000001  prior-account reference, SSN, telephone, email, and address all link.
      7100000002 / 8200000002  the SRC_A co-applicant is the SRC_B owner (cross-role Person match); units APT/UNIT 4B.
      8200000003 / 8200000003  same digits in different numbering series: no Document match and no pair.
**********************************************************************/
DROP TABLE IF EXISTS #Sample_Source_A;
DROP TABLE IF EXISTS #Sample_Source_B;
CREATE TABLE #Sample_Source_A
(
    application_id varchar(20) NOT NULL PRIMARY KEY,
    prior_account_number varchar(20) NULL,
    applicant_first_name varchar(40) NULL, applicant_last_name varchar(40) NULL,
    applicant_ssn varchar(11) NULL, applicant_birth_date date NULL,
    applicant_phone varchar(20) NULL, applicant_email varchar(80) NULL,
    coapplicant_first_name varchar(40) NULL, coapplicant_last_name varchar(40) NULL,
    coapplicant_ssn varchar(11) NULL, coapplicant_birth_date date NULL,
    property_street varchar(100) NULL, property_unit varchar(20) NULL, property_city varchar(60) NULL,
    property_state varchar(2) NULL, property_zip varchar(10) NULL
);
INSERT #Sample_Source_A VALUES
('7100000001','8200000001','JORDAN','RIVERA','512-34-5671','1984-04-12','(202) 737-4101','jordan.rivera@example.org',
 NULL,NULL,NULL,NULL,'12 ORCHARD LN',NULL,'SPRINGVALE','OH','45001'),
('7100000002',NULL,'CASEY','MORGAN','513-45-6782','1979-09-30',NULL,'casey.morgan@example.org',
 'TAYLOR','MORGAN','513-45-6783','1981-02-14','88 HARBOR VIEW DR','APT 4B','LAKESIDE','MI','49001'),
('8200000003',NULL,'RILEY','CHEN','514-56-7893','1990-07-21',NULL,NULL,
 NULL,NULL,NULL,NULL,'5 BIRCHWOOD CT',NULL,'HILLTOWN','PA','17001');

CREATE TABLE #Sample_Source_B
(
    account_number varchar(20) NOT NULL PRIMARY KEY,
    owner_first_name varchar(40) NULL, owner_last_name varchar(40) NULL, owner_ssn varchar(9) NULL, owner_birth_date date NULL,
    joint_owner_first_name varchar(40) NULL, joint_owner_last_name varchar(40) NULL, joint_owner_ssn varchar(9) NULL,
    contact_phone varchar(20) NULL, owner_email varchar(80) NULL,
    street_number varchar(10) NULL, street_name varchar(80) NULL, unit varchar(20) NULL, city varchar(60) NULL,
    state varchar(2) NULL, zip varchar(10) NULL,
    billing_line varchar(100) NULL, billing_city varchar(60) NULL, billing_state varchar(2) NULL, billing_zip varchar(10) NULL
);
INSERT #Sample_Source_B VALUES
('8200000001','JORDAN','RIVERA','512345671','1984-04-12',NULL,NULL,NULL,'202-737-4101','Jordan.Rivera@example.org',
 '12','ORCHARD LANE',NULL,'SPRINGVALE','OH','45001-1234','12 ORCHARD LANE','SPRINGVALE','OH','45001'),
('8200000002','TAYLOR','MORGAN','513456783','1981-02-14',NULL,NULL,NULL,NULL,NULL,
 '88','HARBOR VIEW DRIVE','UNIT 4B','LAKESIDE','MI','49001',NULL,NULL,NULL,NULL),
('8200000003','SAM','PATEL','515678904','1972-11-03',NULL,NULL,NULL,NULL,NULL,
 '900','ELM ST',NULL,'RIVERTON','WY','82001',NULL,NULL,NULL,NULL);

/**********************************************************************
 3. MAPPING (edit table and column names; keep the output columns)
**********************************************************************/
INSERT #ER_Source_Record(SourceSystem,SourceTable,RecordKey)
SELECT 'SRC_A','SAMPLE_APPLICATIONS',a.application_id FROM #Sample_Source_A a
UNION ALL
SELECT 'SRC_B','SAMPLE_ACCOUNTS',b.account_number FROM #Sample_Source_B b;
-- More datasets for one side: UNION ALL another SELECT with its own SourceTable label and RecordKeys that stay unique.

INSERT #ER_Element_Input(SourceSystem,RecordKey,EntityType,EntityRole,PersonRole,SourceColumn,RawValue,IdentifierType)
SELECT 'SRC_A',a.application_id,v.EntityType,v.EntityRole,v.PersonRole,v.SourceColumn,v.RawValue,v.IdentifierType
FROM #Sample_Source_A a
CROSS APPLY (VALUES
    ('DOCUMENT','CURRENT','NOT_APPLICABLE','application_id',CONVERT(varchar(93),a.application_id),'SAMPLE_A_APPLICATION'),
    -- The prior account number is drawn from SRC_B's account series, so it shares SRC_B's IdentifierType.
    ('DOCUMENT','PRIOR','NOT_APPLICABLE','prior_account_number',CONVERT(varchar(93),a.prior_account_number),'SAMPLE_B_ACCOUNT'),
    ('TELEPHONE','PRIMARY_PHONE','PRIMARY','applicant_phone',CONVERT(varchar(93),a.applicant_phone),NULL),
    ('EMAIL','PRIMARY','PRIMARY','applicant_email',CONVERT(varchar(93),a.applicant_email),NULL)
) v(EntityType,EntityRole,PersonRole,SourceColumn,RawValue,IdentifierType)
WHERE v.RawValue IS NOT NULL
UNION ALL
SELECT 'SRC_B',b.account_number,v.EntityType,v.EntityRole,v.PersonRole,v.SourceColumn,v.RawValue,v.IdentifierType
FROM #Sample_Source_B b
CROSS APPLY (VALUES
    ('DOCUMENT','CURRENT','NOT_APPLICABLE','account_number',CONVERT(varchar(93),b.account_number),'SAMPLE_B_ACCOUNT'),
    -- The contact phone is not tied to a specific owner, so it is record evidence only.
    ('TELEPHONE','CONTACT','UNKNOWN','contact_phone',CONVERT(varchar(93),b.contact_phone),NULL),
    ('EMAIL','PRIMARY','PRIMARY','owner_email',CONVERT(varchar(93),b.owner_email),NULL)
) v(EntityType,EntityRole,PersonRole,SourceColumn,RawValue,IdentifierType)
WHERE v.RawValue IS NOT NULL;

INSERT #ER_Address_Input(SourceSystem,RecordKey,AddressRole,SourceColumn,RawStreetLine,RawStreetNumber,RawStreetText,
                         RawUnit,RawCity,RawCounty,RawCountyCode,RawState,RawZIP)
SELECT 'SRC_A',a.application_id,'PROPERTY','property_street',a.property_street,NULL,NULL,a.property_unit,
       a.property_city,NULL,NULL,a.property_state,a.property_zip
FROM #Sample_Source_A a
UNION ALL
-- Structured street fields: the line is assembled for lineage, and the number and name are also passed separately.
SELECT 'SRC_B',b.account_number,'PROPERTY','street_number+street_name',
       CONVERT(varchar(512),CONCAT(NULLIF(LTRIM(RTRIM(b.street_number)),''),' ',NULLIF(LTRIM(RTRIM(b.street_name)),''))),
       b.street_number,b.street_name,b.unit,b.city,NULL,NULL,b.state,b.zip
FROM #Sample_Source_B b
UNION ALL
SELECT 'SRC_B',b.account_number,'BILLING','billing_line',b.billing_line,NULL,NULL,NULL,
       b.billing_city,NULL,NULL,b.billing_state,b.billing_zip
FROM #Sample_Source_B b
WHERE b.billing_line IS NOT NULL;

INSERT #ER_Person_Input(SourceSystem,RecordKey,PersonRole,SSNRaw,SSNSourceColumn,FirstNameRaw,FirstNameSourceColumn,
                        LastNameRaw,LastNameSourceColumn,PropertyZIPRaw,PropertyZIPSourceColumn)
SELECT 'SRC_A',a.application_id,p.PersonRole,p.SSNRaw,p.SSNColumn,p.FirstName,p.FirstNameColumn,p.LastName,p.LastNameColumn,
       a.property_zip,'property_zip'
FROM #Sample_Source_A a
CROSS APPLY (VALUES
    ('PRIMARY',a.applicant_ssn,'applicant_ssn',a.applicant_first_name,'applicant_first_name',a.applicant_last_name,'applicant_last_name'),
    ('CO_BORROWER',a.coapplicant_ssn,'coapplicant_ssn',a.coapplicant_first_name,'coapplicant_first_name',a.coapplicant_last_name,'coapplicant_last_name')
) p(PersonRole,SSNRaw,SSNColumn,FirstName,FirstNameColumn,LastName,LastNameColumn)
WHERE COALESCE(p.SSNRaw,p.FirstName,p.LastName) IS NOT NULL
UNION ALL
SELECT 'SRC_B',b.account_number,p.PersonRole,p.SSNRaw,p.SSNColumn,p.FirstName,p.FirstNameColumn,p.LastName,p.LastNameColumn,
       b.zip,'zip'
FROM #Sample_Source_B b
CROSS APPLY (VALUES
    ('PRIMARY',b.owner_ssn,'owner_ssn',b.owner_first_name,'owner_first_name',b.owner_last_name,'owner_last_name'),
    ('CO_BORROWER',b.joint_owner_ssn,'joint_owner_ssn',b.joint_owner_first_name,'joint_owner_first_name',b.joint_owner_last_name,'joint_owner_last_name')
) p(PersonRole,SSNRaw,SSNColumn,FirstName,FirstNameColumn,LastName,LastNameColumn)
WHERE COALESCE(p.SSNRaw,p.FirstName,p.LastName) IS NOT NULL;

INSERT #ER_Person_DOB_Input(SourceSystem,RecordKey,PersonRole,SourceColumn,RawDOBValue,CandidateDOB)
SELECT 'SRC_A',a.application_id,d.PersonRole,d.SourceColumn,CONVERT(char(10),d.BirthDate,23),d.BirthDate
FROM #Sample_Source_A a
CROSS APPLY (VALUES('PRIMARY','applicant_birth_date',a.applicant_birth_date),
                   ('CO_BORROWER','coapplicant_birth_date',a.coapplicant_birth_date)) d(PersonRole,SourceColumn,BirthDate)
WHERE d.BirthDate IS NOT NULL
UNION ALL
SELECT 'SRC_B',b.account_number,'PRIMARY','owner_birth_date',CONVERT(char(10),b.owner_birth_date,23),b.owner_birth_date
FROM #Sample_Source_B b
WHERE b.owner_birth_date IS NOT NULL;

/**********************************************************************
 4. QUICK CHECK (row counts per input table and source)
**********************************************************************/
SELECT 'Source_Record' AS InputTable,SourceSystem,COUNT_BIG(*) AS InputRows FROM #ER_Source_Record GROUP BY SourceSystem
UNION ALL SELECT 'Element_Input',SourceSystem,COUNT_BIG(*) FROM #ER_Element_Input GROUP BY SourceSystem
UNION ALL SELECT 'Address_Input',SourceSystem,COUNT_BIG(*) FROM #ER_Address_Input GROUP BY SourceSystem
UNION ALL SELECT 'Person_Input',SourceSystem,COUNT_BIG(*) FROM #ER_Person_Input GROUP BY SourceSystem
UNION ALL SELECT 'Person_DOB_Input',SourceSystem,COUNT_BIG(*) FROM #ER_Person_DOB_Input GROUP BY SourceSystem
ORDER BY InputTable,SourceSystem;
PRINT 'Inputs ready. Next: run entity-resolution-v3-engine.sql in this session (after entity-resolution-v3-settings.sql).';
