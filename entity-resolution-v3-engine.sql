/*== TERMS OF USE ==================================================================================================
TERMS OF USE - PLACEHOLDER. Replace this block with text approved by the owner's legal counsel before sharing.
Entity resolution v3, release 3.3.0. Copyright (c) 2026 [OWNER]. All rights reserved.
Confidential. Provided to [RECIPIENT] under [AGREEMENT] solely to run entity resolution on the recipient's own data.
Do not redistribute, publish, or disclose this code to third parties without the owner's written permission.
Provided "as is", without warranty of any kind, express or implied. The owner is not liable for any loss or damage
arising from the use of this code or its results. The recipient is responsible for protecting the data it processes.
==================================================================================================================*/
/*
Entity resolution engine v3: deterministic values (Document, Telephone, Email), Address, and Person.
Platform: SQL Server 2016 or later (compatibility level 130 or higher). Runs in any database; only session
temporary tables are created, and no permanent table is read or written.

HOW TO RUN (full instructions: entity-resolution-v3-guide.md)
  REGRESSION (default): run this file as is. Built-in synthetic fixtures are staged, the full pipeline runs,
    and implementation tests check the expected outcomes. No inputs or permissions beyond tempdb are needed.
  PRODUCTION: in one session (query window) run, in this order,
    1. entity-resolution-v3-settings.sql (RunMode is PRODUCTION there; tune settings in that file only),
    2. entity-resolution-v3-mapping-template.sql adapted to your tables, which fills the #ER_* input tables,
    3. this file, unchanged, connected to tempdb (USE tempdb;) or a database with tempdb's collation.
  Launchers (SSMS SQLCMD Mode or sqlcmd) run these steps in one session: entity-resolution-v3-run-sample.sql runs the
  built-in example and checks its two expected pairs; entity-resolution-v3-run-all.sql runs your own mapping.
  Results stay in session temporary tables (see OUTPUTS); copy them to permanent tables if you need to keep them.
  This file is generated from modular sources; edits belong in the sources, and settings belong in the settings file.

INPUT CONTRACT (#ER_* tables; full definitions in the mapping template)
  #ER_Source_Record     one row per source record: SourceSystem ('SRC_A' or 'SRC_B'), SourceTable label, RecordKey.
  #ER_Element_Input     identifiers (DOCUMENT), telephones, and emails: one row per value observed on a record.
  #ER_Address_Input     one row per record and AddressRole (PROPERTY, MAILING, BILLING).
  #ER_Person_Input      one row per record and PersonRole (PRIMARY, CO_BORROWER): SSN, names, property ZIP.
  #ER_Person_DOB_Input  zero or more date-of-birth candidates per person; different valid candidates make the DOB ambiguous.
  Entities are resolved across all records of both sources; candidate pairs are produced between SRC_A and SRC_B records.
  Several datasets can feed one SourceSystem; SourceTable labels them.

IDENTIFIER TYPES
  Every DOCUMENT row carries an IdentifierType naming the numbering series the value belongs to (for example
  LENDER_A_LOAN or INSURER_B_POLICY). Documents match only when both the IdentifierType and the normalized digits
  are equal, so the same digits in unrelated numbering series never link. Give two columns the same IdentifierType
  only when they draw from the same series, as with one source's reference to another source's record number.

ROLES
  Roles are observation metadata, not identity boundaries. PersonRole (PRIMARY, CO_BORROWER) and AddressRole
  (PROPERTY, MAILING, BILLING) describe how a source row used a value; ID_Person and ID_Address describe the
  underlying entity. One person may be PRIMARY on one record and CO_BORROWER on another, and equivalent Property,
  Mailing, and Billing addresses share one ID_Address. No consolidation is rejected for role: a PRIMARY and
  CO_BORROWER from the same source row that resolve to one ID_Person are preserved and reported as
  SOURCE_ROW_ROLE_COLLISION.

CONTACT EVIDENCE
  Telephone/Email HIGH_FREQUENCY and QUARANTINED candidates remain in candidate/audit tables. Only the universal
  contact decision may authorize contact IDs, bridges, Person membership, or cross-source evidence. Person evidence
  requires both observations and the compound to be eligible. Telephones with PersonRole UNKNOWN are record evidence
  only and never join a Person.

ADDRESS IDENTITY
  Address identity and frequency use street number + normalized street + unit state/unit + ZIP5. Unitless
  observations never bridge units. City/state-only compounds create no matches; missing/invalid ZIP5 or ambiguous
  units retain candidates but cannot create Address IDs. ZIP9 is diagnostic only. Placeholder ZIPs (00000, 99999)
  never populate Address or Person ZIP elements. Exact city corrections and unit rules retain normalization lineage.
  Address frequency is universal across roles; HIGH_FREQUENCY addresses are not match eligible.

ENTITY IDS
  Entity IDs are run-scoped. Address and Person EntityIDs are numbered by each component's lowest NodeID, so any split
  or merge renumbers later IDs; compare groupings, not ID values, across runs.

RUN MODES
  @RunMode='PRODUCTION' validates and stages the #ER_* inputs, then runs the pipeline.
  @RunMode='REGRESSION' builds the same contract from built-in fixtures (#ERFIX_* tables), runs the full pipeline,
    and checks expected outcomes; #ER_* inputs in the session are not read or changed. @RegressionScenario selects
    one of eight scenarios; abort scenarios pass only when the configured error is raised with audit evidence.
  Design-level tests use simplified table-variable models; implementation-level tests check the actual pipeline
  outputs in REGRESSION mode.

OUTPUTS (session temporary tables; dropped when the session ends)
  #ER_Output_Record_Entity      one row per source record, role or column, and resolved entity ID.
  #ER_Output_Candidate_Pairs    one row per SRC_A/SRC_B record pair that shares an entity or eligible Person evidence.
  These two result tables hold record keys, entity IDs, counts, and reasons, not SSNs, names, or dates of birth.
  Audit: #Entities_Value, #Address_Entities, #Person_Entities, #Entity_Component_Audit, #Address_Consolidation_Decisions,
  #Person_Consolidation_Decisions, #Entity_Resolution_Exceptions, #Entity_Resolution_Run_Status, #Schema_Discovery,
  #Entity_Resolution_Test_Results. Audit and working tables hold normalized identifiers, telephones, emails, and
  addresses; protect the session like the input data.

TELEMETRY
  @CollectPerformanceMetrics emits stage messages and keeps stage, phase, and iteration timings in
  #Entity_Resolution_Stage_Performance, #Entity_Resolution_Performance, and #Entity_Resolution_Iteration_Performance.
  Stage timings may sit inside phase timings; report them separately, not as additive phase totals. RowsProcessed is
  the final statement's row count, not a population count.
*/
-- Cleanup runs in its own batch so stale temp schemas from earlier runs cannot bind at compile time.
DECLARE @ScriptTempTables TABLE(TableName sysname NOT NULL PRIMARY KEY);
INSERT @ScriptTempTables(TableName) VALUES
('#Address_City_Normalization'),('#Address_Component_ElementCounts'),('#Address_Components'),('#Address_Compound_Construction_Audit'),('#Address_Compound_Membership'),
('#Address_Compound_Min'),('#Address_Compounds'),('#Address_Compounds_Distinct'),('#Address_Conflict_Summary'),('#Address_Conflict_Values'),
('#Address_Conflicts'),('#Address_Consolidation_Decisions'),('#Address_Decision_Conflicts'),('#Address_Decision_Group_Nodes'),('#Address_Decision_Proposals'),
('#Address_Entities'),('#Address_Frequency'),('#Address_Label_History'),('#Address_Match_Eligible_Compounds'),('#Address_Next'),
('#Address_Nodes'),('#Address_Normalization_Audit'),('#Address_Quarantine_Impact'),('#Address_Raw'),('#Address_Street_Normalization_Rules'),
('#Address_Touched'),('#Address_Unit_Candidates'),('#Address_Unit_Identifiers'),('#Address_Unit_Normalization_Rules'),('#CandidatePairEstimate'),
('#Contact_Element_Frequency_Statistics'),('#ERFIX_Address_Input'),('#ERFIX_Element_Input'),('#ERFIX_Person_DOB_Input'),('#ERFIX_Person_Input'),
('#ERFIX_Source_Record'),('#ER_Output_Candidate_Pairs'),('#ER_Output_Record_Entity'),('#Element_Frequency_Statistics'),('#Element_Quarantine_Impact'),
('#Entities_Value'),('#Entity_Component_Audit'),('#Entity_Resolution_Exceptions'),('#Entity_Resolution_Fingerprints'),('#Entity_Resolution_Iteration_Performance'),
('#Entity_Resolution_Performance'),('#Entity_Resolution_Run_Status'),('#Entity_Resolution_Stage_Performance'),('#Entity_Resolution_Test_Results'),('#Fingerprint_Groups'),
('#Fingerprint_Members'),('#Fixture_SrcA'),('#Fixture_SrcA_DOB'),('#Fixture_SrcB'),('#Keys_Value'),
('#Match_Eligible_Keys_Value'),('#Person_Bridge_Counts'),('#Person_Component_CompoundTypes'),('#Person_Component_FrequencyFlags'),('#Person_Component_Sizes'),
('#Person_Components'),('#Person_Compound_Construction_Audit'),('#Person_Compound_Frequency_Raw'),('#Person_Compound_Frequency_Statistics'),('#Person_Compound_Matching_Policy'),
('#Person_Compound_Membership'),('#Person_Compound_Min'),('#Person_Compounds'),('#Person_Compounds_Distinct'),('#Person_Conflict_Counts'),
('#Person_Conflict_Summary'),('#Person_Conflict_Values'),('#Person_Conflicts'),('#Person_Consolidation_Decisions'),('#Person_Contact_Elements'),
('#Person_DOB_Candidates'),('#Person_DOB_Profile'),('#Person_Decision_Conflicts'),('#Person_Decision_Group_Nodes'),('#Person_Decision_Proposals'),
('#Person_Element_Frequency_Raw'),('#Person_Element_Observations'),('#Person_Entities'),('#Person_Label_History'),('#Person_Next'),
('#Person_Nodes'),('#Person_Raw'),('#Person_SourceRow_Role_Collisions'),('#Person_Touched'),('#Schema_Discovery'),
('#SrcA_Bridge_Counts'),('#SrcA_Entity_Bridge'),('#SrcA_SrcB_Candidate_Pairs'),('#SrcA_SrcB_Entity_Matches'),('#SrcA_SrcB_Pair_Text'),
('#SrcA_SrcB_Pair_Values'),('#SrcB_Bridge_Counts'),('#SrcB_Entity_Bridge'),('#Stage_Address'),('#Stage_Element'),
('#Stage_Person'),('#Stage_Person_DOB'),('#Stage_Source_Record'),('#SyntheticValueEntities'),('#SyntheticValueTest');
DECLARE @DropTempTables nvarchar(max)=N'';
SELECT @DropTempTables+=N'DROP TABLE '+TableName+N';'
FROM @ScriptTempTables WHERE OBJECT_ID(N'tempdb..'+TableName) IS NOT NULL;
IF @DropTempTables<>N'' EXEC sys.sp_executesql @DropTempTables;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

/*
Collation guard: table variables take the current database's collation and temporary tables take tempdb's. When the
two differ, comparisons between them fail mid-run, so stop here with a clear message instead.
*/
IF CONVERT(sysname,DATABASEPROPERTYEX(DB_NAME(),'Collation'))<>CONVERT(sysname,DATABASEPROPERTYEX('tempdb','Collation'))
BEGIN
    DECLARE @CollationMessage nvarchar(2048)=CONCAT(N'Database ',DB_NAME(),N' uses collation ',
        CONVERT(sysname,DATABASEPROPERTYEX(DB_NAME(),'Collation')),N' but tempdb uses ',
        CONVERT(sysname,DATABASEPROPERTYEX('tempdb','Collation')),N'. Run the engine connected to tempdb (USE tempdb;) ',
        N'or to a database with the same collation. The mapping script can still run in your own database first.');
    THROW 51084, @CollationMessage, 1;
END;

/**********************************************************************
 SETTINGS
 Change settings in entity-resolution-v3-settings.sql and run it in the session before this engine;
 do not edit this file. The built-in defaults below are generated from the same source as that file.
 Session settings (#ER_Settings, #ER_Value_Policy, #ER_Element_Frequency, #ER_Compound_Frequency)
 replace the defaults for PRODUCTION runs. A setting left out of #ER_Settings keeps its default; a
 session policy or frequency table replaces the whole list. REGRESSION runs apply only the RUN CONTROL
 settings from the session, so test outcomes never depend on tuning; REGRESSION also raises DiagnosticLevel
 to 3, because its tests check the full audit ledger.
**********************************************************************/
DECLARE @Settings TABLE
(
    SettingName varchar(64) NOT NULL PRIMARY KEY,
    DataType varchar(16) NOT NULL,
    SettingValue varchar(64) NULL,
    Classification varchar(32) NOT NULL,
    Note varchar(400) NULL
);
INSERT @Settings(SettingName,DataType,SettingValue,Classification,Note) VALUES
('DiagnosticLevel','tinyint','3','RUN CONTROL','0 essential, 1 summaries, 2 memberships/decisions, 3 sampled explanations.'),
('CollectPerformanceMetrics','bit','1','RUN CONTROL','captures phase timing and row counts when enabled.'),
('CollectSqlStatistics','bit','0','RUN CONTROL','1 emits SET STATISTICS IO/TIME output for tuning runs.'),
('ApplyElementFrequencyQuarantine','bit','1','TUNABLE ASSUMPTION','quarantines element values exceeding configured value-frequency limits.'),
('ApplyCompoundFrequencyQuarantine','bit','1','TUNABLE ASSUMPTION','quarantines compounds exceeding configured compound-frequency limits.'),
('ApplyPopulationPercentageLimits','bit','1','TUNABLE ASSUMPTION','1 also classifies values by share of the population; set 0 for small trial inputs (PRODUCTION only; REGRESSION always disables them).'),
('AbortOnExcessiveQuarantineRate','bit','1','TUNABLE ASSUMPTION','aborts Person processing if quarantine exceeds the configured percentage; Person processing is in Phase 3.'),
('MaximumAllowedElementQuarantinePct','decimal(9,4)','5.0000','TUNABLE ASSUMPTION','maximum element quarantine as a percent of valid observations.'),
('MaximumAllowedCompoundQuarantinePct','decimal(9,4)','5.0000','TUNABLE ASSUMPTION','maximum compound quarantine as a percent of complete compounds.'),
('MaximumComponentSizeWarning','bigint','1000','TUNABLE ASSUMPTION','warning threshold in observation nodes; applied by component processing in Phase 2.'),
('MaximumComponentSizeAbort','bigint','5000','TUNABLE ASSUMPTION','abort threshold in observation nodes; applied by component processing in Phase 2.'),
('AbortOnMaximumComponentSize','bit','1','TUNABLE ASSUMPTION','whether an oversized component stops component processing.'),
('MaximumIterations','int','100','TUNABLE ASSUMPTION','maximum indexed component-label propagation iterations.'),
('CheckComponentSizeEachIteration','bit','1','TUNABLE ASSUMPTION','checks only components relabeled in each iteration against the abort size.'),
('CaptureConsolidationDecisions','bit','1','TUNABLE ASSUMPTION','records one component-level decision per relabeled component pair per iteration.'),
('MaximumCandidateEvidenceRows','bigint','50000000','TUNABLE ASSUMPTION','maximum bridge-row cross-product estimate before candidate materialization; execution aborts if exceeded.'),
('AbortOnSourceRowRoleCollision','bit','0','BUSINESS POLICY DEFAULT','0 preserves and reports a PRIMARY and CO_BORROWER from one source row sharing an ID_Person (SOURCE_ROW_ROLE_COLLISION); 1 aborts the run instead. Components are never split.'),
('SSN_HighFrequency_DocumentThreshold','bigint','100','TUNABLE ASSUMPTION','anomalous valid SSN threshold in distinct source documents; reports only and never suppresses SSN matching.'),
('Quarantine_FirstName_AtColumnLimit','bit','0','TUNABLE ASSUMPTION','optionally exclude first names that fill the stored width (@FirstName_StoredWidth) of @NameColumnLimitSourceSystem.'),
('Quarantine_LastName_AtColumnLimit','bit','0','TUNABLE ASSUMPTION','optionally exclude last names that fill the stored width (@LastName_StoredWidth) of @NameColumnLimitSourceSystem.'),
('NameColumnLimitSourceSystem','varchar(8)','SRC_B','STRUCTURAL CONSTANT','source whose name columns are stored at a fixed, truncating width; used only by the two switches above.'),
('FirstName_StoredWidth','int','10','STRUCTURAL CONSTANT','stored first-name width of that source; used only by the switch above.'),
('LastName_StoredWidth','int','20','STRUCTURAL CONSTANT','stored last-name width of that source; used only by the switch above.'),
('DOB_EarliestValidDate','date','1900-01-01','BUSINESS POLICY DEFAULT','earliest accepted DOB (inclusive); dates after the run date are invalid. DOB_SENTINEL dates are in @ValuePolicy.'),
('Email_MinimumLength','int','5','STRUCTURAL CONSTANT','shortest accepted normalized email (characters).'),
('Email_MaximumLength','int','254','STRUCTURAL CONSTANT','longest accepted normalized email (RFC 5321 path limit, characters).'),
('DecisionTimeConflictMaxComponentNodes','bigint','200','TUNABLE ASSUMPTION','largest final component (nodes) for which conflicts are attributed to the merging groups at decision time; larger components use witness-edge attribution only.'),
('RunMode','varchar(16)','REGRESSION','RUN CONTROL','REGRESSION runs built-in synthetic fixtures and tests; PRODUCTION reads the #ER_* input tables filled by the mapping script in this session.'),
('RegressionScenario','varchar(40)','CORE','RUN CONTROL','REGRESSION only. CORE | COMPONENT_WARNING | ADDRESS_COMPONENT_ABORT | PERSON_COMPONENT_ABORT | ITERATION_LIMIT | EXCESSIVE_ADDRESS_QUARANTINE | EXCESSIVE_ELEMENT_QUARANTINE | EXCESSIVE_COMPOUND_QUARANTINE.');
DECLARE @SessionSettings TABLE(SettingName varchar(64) NOT NULL PRIMARY KEY,SettingValue varchar(64) NULL);
IF OBJECT_ID('tempdb..#ER_Settings') IS NOT NULL
    INSERT @SessionSettings(SettingName,SettingValue)
    EXEC sys.sp_executesql N'SELECT CONVERT(varchar(64),SettingName),CONVERT(varchar(64),SettingValue) FROM #ER_Settings;';
IF EXISTS(SELECT 1 FROM @SessionSettings x WHERE NOT EXISTS(SELECT 1 FROM @Settings s WHERE s.SettingName=x.SettingName))
    THROW 51081, '#ER_Settings holds a setting name the engine does not recognize; compare it with entity-resolution-v3-settings.sql.', 1;
DECLARE @EffectiveRunMode varchar(64)=UPPER(COALESCE((SELECT SettingValue FROM @SessionSettings WHERE SettingName='RunMode'),
                                                    (SELECT SettingValue FROM @Settings WHERE SettingName='RunMode')));
UPDATE s SET SettingValue=x.SettingValue
FROM @Settings s JOIN @SessionSettings x ON x.SettingName=s.SettingName
WHERE s.Classification='RUN CONTROL' OR @EffectiveRunMode='PRODUCTION';

DECLARE @DiagnosticLevel tinyint = TRY_CONVERT(tinyint,(SELECT SettingValue FROM @Settings WHERE SettingName='DiagnosticLevel'));
DECLARE @CollectPerformanceMetrics bit = TRY_CONVERT(bit,(SELECT SettingValue FROM @Settings WHERE SettingName='CollectPerformanceMetrics'));
DECLARE @CollectSqlStatistics bit = TRY_CONVERT(bit,(SELECT SettingValue FROM @Settings WHERE SettingName='CollectSqlStatistics'));
DECLARE @ApplyElementFrequencyQuarantine bit = TRY_CONVERT(bit,(SELECT SettingValue FROM @Settings WHERE SettingName='ApplyElementFrequencyQuarantine'));
DECLARE @ApplyCompoundFrequencyQuarantine bit = TRY_CONVERT(bit,(SELECT SettingValue FROM @Settings WHERE SettingName='ApplyCompoundFrequencyQuarantine'));
DECLARE @ApplyPopulationPercentageLimits bit = TRY_CONVERT(bit,(SELECT SettingValue FROM @Settings WHERE SettingName='ApplyPopulationPercentageLimits'));
DECLARE @AbortOnExcessiveQuarantineRate bit = TRY_CONVERT(bit,(SELECT SettingValue FROM @Settings WHERE SettingName='AbortOnExcessiveQuarantineRate'));
DECLARE @MaximumAllowedElementQuarantinePct decimal(9,4) = TRY_CONVERT(decimal(9,4),(SELECT SettingValue FROM @Settings WHERE SettingName='MaximumAllowedElementQuarantinePct'));
DECLARE @MaximumAllowedCompoundQuarantinePct decimal(9,4) = TRY_CONVERT(decimal(9,4),(SELECT SettingValue FROM @Settings WHERE SettingName='MaximumAllowedCompoundQuarantinePct'));
DECLARE @MaximumComponentSizeWarning bigint = TRY_CONVERT(bigint,(SELECT SettingValue FROM @Settings WHERE SettingName='MaximumComponentSizeWarning'));
DECLARE @MaximumComponentSizeAbort bigint = TRY_CONVERT(bigint,(SELECT SettingValue FROM @Settings WHERE SettingName='MaximumComponentSizeAbort'));
DECLARE @AbortOnMaximumComponentSize bit = TRY_CONVERT(bit,(SELECT SettingValue FROM @Settings WHERE SettingName='AbortOnMaximumComponentSize'));
DECLARE @MaximumIterations int = TRY_CONVERT(int,(SELECT SettingValue FROM @Settings WHERE SettingName='MaximumIterations'));
DECLARE @CheckComponentSizeEachIteration bit = TRY_CONVERT(bit,(SELECT SettingValue FROM @Settings WHERE SettingName='CheckComponentSizeEachIteration'));
DECLARE @CaptureConsolidationDecisions bit = TRY_CONVERT(bit,(SELECT SettingValue FROM @Settings WHERE SettingName='CaptureConsolidationDecisions'));
DECLARE @MaximumCandidateEvidenceRows bigint = TRY_CONVERT(bigint,(SELECT SettingValue FROM @Settings WHERE SettingName='MaximumCandidateEvidenceRows'));
DECLARE @AbortOnSourceRowRoleCollision bit = TRY_CONVERT(bit,(SELECT SettingValue FROM @Settings WHERE SettingName='AbortOnSourceRowRoleCollision'));
DECLARE @SSN_HighFrequency_DocumentThreshold bigint = TRY_CONVERT(bigint,(SELECT SettingValue FROM @Settings WHERE SettingName='SSN_HighFrequency_DocumentThreshold'));
DECLARE @Quarantine_FirstName_AtColumnLimit bit = TRY_CONVERT(bit,(SELECT SettingValue FROM @Settings WHERE SettingName='Quarantine_FirstName_AtColumnLimit'));
DECLARE @Quarantine_LastName_AtColumnLimit bit = TRY_CONVERT(bit,(SELECT SettingValue FROM @Settings WHERE SettingName='Quarantine_LastName_AtColumnLimit'));
DECLARE @NameColumnLimitSourceSystem varchar(8) = TRY_CONVERT(varchar(8),(SELECT SettingValue FROM @Settings WHERE SettingName='NameColumnLimitSourceSystem'));
DECLARE @FirstName_StoredWidth int = TRY_CONVERT(int,(SELECT SettingValue FROM @Settings WHERE SettingName='FirstName_StoredWidth'));
DECLARE @LastName_StoredWidth int = TRY_CONVERT(int,(SELECT SettingValue FROM @Settings WHERE SettingName='LastName_StoredWidth'));
DECLARE @DOB_EarliestValidDate date = TRY_CONVERT(date,(SELECT SettingValue FROM @Settings WHERE SettingName='DOB_EarliestValidDate'));
DECLARE @Email_MinimumLength int = TRY_CONVERT(int,(SELECT SettingValue FROM @Settings WHERE SettingName='Email_MinimumLength'));
DECLARE @Email_MaximumLength int = TRY_CONVERT(int,(SELECT SettingValue FROM @Settings WHERE SettingName='Email_MaximumLength'));
DECLARE @DecisionTimeConflictMaxComponentNodes bigint = TRY_CONVERT(bigint,(SELECT SettingValue FROM @Settings WHERE SettingName='DecisionTimeConflictMaxComponentNodes'));
DECLARE @RunMode varchar(16) = TRY_CONVERT(varchar(16),(SELECT SettingValue FROM @Settings WHERE SettingName='RunMode'));
DECLARE @RegressionScenario varchar(40) = TRY_CONVERT(varchar(40),(SELECT SettingValue FROM @Settings WHERE SettingName='RegressionScenario'));
IF @DiagnosticLevel IS NULL THROW 51082, 'Setting DiagnosticLevel is missing or is not a valid tinyint value.', 1;
IF @CollectPerformanceMetrics IS NULL THROW 51082, 'Setting CollectPerformanceMetrics is missing or is not a valid bit value.', 1;
IF @CollectSqlStatistics IS NULL THROW 51082, 'Setting CollectSqlStatistics is missing or is not a valid bit value.', 1;
IF @ApplyElementFrequencyQuarantine IS NULL THROW 51082, 'Setting ApplyElementFrequencyQuarantine is missing or is not a valid bit value.', 1;
IF @ApplyCompoundFrequencyQuarantine IS NULL THROW 51082, 'Setting ApplyCompoundFrequencyQuarantine is missing or is not a valid bit value.', 1;
IF @ApplyPopulationPercentageLimits IS NULL THROW 51082, 'Setting ApplyPopulationPercentageLimits is missing or is not a valid bit value.', 1;
IF @AbortOnExcessiveQuarantineRate IS NULL THROW 51082, 'Setting AbortOnExcessiveQuarantineRate is missing or is not a valid bit value.', 1;
IF @MaximumAllowedElementQuarantinePct IS NULL THROW 51082, 'Setting MaximumAllowedElementQuarantinePct is missing or is not a valid decimal(9,4) value.', 1;
IF @MaximumAllowedCompoundQuarantinePct IS NULL THROW 51082, 'Setting MaximumAllowedCompoundQuarantinePct is missing or is not a valid decimal(9,4) value.', 1;
IF @MaximumComponentSizeWarning IS NULL THROW 51082, 'Setting MaximumComponentSizeWarning is missing or is not a valid bigint value.', 1;
IF @MaximumComponentSizeAbort IS NULL THROW 51082, 'Setting MaximumComponentSizeAbort is missing or is not a valid bigint value.', 1;
IF @AbortOnMaximumComponentSize IS NULL THROW 51082, 'Setting AbortOnMaximumComponentSize is missing or is not a valid bit value.', 1;
IF @MaximumIterations IS NULL THROW 51082, 'Setting MaximumIterations is missing or is not a valid int value.', 1;
IF @CheckComponentSizeEachIteration IS NULL THROW 51082, 'Setting CheckComponentSizeEachIteration is missing or is not a valid bit value.', 1;
IF @CaptureConsolidationDecisions IS NULL THROW 51082, 'Setting CaptureConsolidationDecisions is missing or is not a valid bit value.', 1;
IF @MaximumCandidateEvidenceRows IS NULL THROW 51082, 'Setting MaximumCandidateEvidenceRows is missing or is not a valid bigint value.', 1;
IF @AbortOnSourceRowRoleCollision IS NULL THROW 51082, 'Setting AbortOnSourceRowRoleCollision is missing or is not a valid bit value.', 1;
IF @SSN_HighFrequency_DocumentThreshold IS NULL THROW 51082, 'Setting SSN_HighFrequency_DocumentThreshold is missing or is not a valid bigint value.', 1;
IF @Quarantine_FirstName_AtColumnLimit IS NULL THROW 51082, 'Setting Quarantine_FirstName_AtColumnLimit is missing or is not a valid bit value.', 1;
IF @Quarantine_LastName_AtColumnLimit IS NULL THROW 51082, 'Setting Quarantine_LastName_AtColumnLimit is missing or is not a valid bit value.', 1;
IF @NameColumnLimitSourceSystem IS NULL THROW 51082, 'Setting NameColumnLimitSourceSystem is missing or is not a valid varchar(8) value.', 1;
IF @FirstName_StoredWidth IS NULL THROW 51082, 'Setting FirstName_StoredWidth is missing or is not a valid int value.', 1;
IF @LastName_StoredWidth IS NULL THROW 51082, 'Setting LastName_StoredWidth is missing or is not a valid int value.', 1;
IF @DOB_EarliestValidDate IS NULL THROW 51082, 'Setting DOB_EarliestValidDate is missing or is not a valid date value.', 1;
IF @Email_MinimumLength IS NULL THROW 51082, 'Setting Email_MinimumLength is missing or is not a valid int value.', 1;
IF @Email_MaximumLength IS NULL THROW 51082, 'Setting Email_MaximumLength is missing or is not a valid int value.', 1;
IF @DecisionTimeConflictMaxComponentNodes IS NULL THROW 51082, 'Setting DecisionTimeConflictMaxComponentNodes is missing or is not a valid bigint value.', 1;
IF @RunMode IS NULL THROW 51082, 'Setting RunMode is missing or is not a valid varchar(16) value.', 1;
IF @RegressionScenario IS NULL THROW 51082, 'Setting RegressionScenario is missing or is not a valid varchar(40) value.', 1;
-- Text settings compare in upper case, so they behave the same on case-sensitive servers.
SET @RunMode=UPPER(@RunMode);
SET @RegressionScenario=UPPER(@RegressionScenario);
SET @NameColumnLimitSourceSystem=UPPER(@NameColumnLimitSourceSystem);
DECLARE @EntityResolutionVersion varchar(50) = '3.3.0'; -- release version; the settings file carries the same stamp.
DECLARE @GeneratedDate datetime2(3) = SYSDATETIME(); -- execution-start timestamp for run traceability.
DECLARE @RunID uniqueidentifier = NEWID(); -- run key carried by every telemetry row; never reused across executions.
DECLARE @RunDate date = CONVERT(date,@GeneratedDate); -- run-start date; latest valid DOB, fixed for the whole run.
DECLARE @SessionPolicyApplied varchar(200) = NULL;

/*
STRUCTURAL VALIDATION RULES (fixed format standards, documented here and not tunable)
  Document     digits only after removing spaces and hyphens; an all-zero value is a placeholder.
  Telephone    10 digits (11 with leading 1 stripped); area code and exchange start 2-9 (NANP).
  Email        one '@', no spaces, a '.' after the domain start, no trailing '.', length limits above.
  SSN          9 digits; SSA rules reject area 000, 666, 9xx, group 00, serial 0000, and one repeated digit.
  State        2 letters. ZIP 5 or 9 digits; ZIP5 is its first 5 digits.
  Input contract checks (51043, 51070-51080) guard the fixed varchar widths of the input tables.
  Settings checks (51055, 51081-51083) guard the session settings.
*/

/*
VALUE POLICY: every placeholder, sentinel, and exclusion list used by cleansing, diagnostics,
and design tests. MatchType EXACT compares the normalized value; LIKE uses a T-SQL pattern.
Normalized forms: DOCUMENT digits; TELEPHONE 10 digits; EMAIL lower case; SSN digits;
names and street lines upper case without punctuation; ZIP5 5 digits; dates yyyy-mm-dd.
*/
DECLARE @ValuePolicy TABLE
(
    PolicyDomain varchar(32) NOT NULL,
    MatchType varchar(8) NOT NULL CHECK (MatchType IN ('EXACT','LIKE')),
    PolicyValue varchar(128) NOT NULL,
    Classification varchar(32) NOT NULL CHECK (Classification IN ('BUSINESS POLICY DEFAULT','TUNABLE ASSUMPTION')),
    PolicyNote varchar(200) NULL,
    PRIMARY KEY(PolicyDomain,MatchType,PolicyValue)
);
INSERT @ValuePolicy(PolicyDomain,MatchType,PolicyValue,Classification,PolicyNote) VALUES
('DOCUMENT_PLACEHOLDER','EXACT','NA','TUNABLE ASSUMPTION','Text placeholders; the digits-only rule also rejects them.'),
('DOCUMENT_PLACEHOLDER','EXACT','N/A','TUNABLE ASSUMPTION',NULL),
('DOCUMENT_PLACEHOLDER','EXACT','NULL','TUNABLE ASSUMPTION',NULL),
('DOCUMENT_PLACEHOLDER','EXACT','NONE','TUNABLE ASSUMPTION',NULL),
('DOCUMENT_PLACEHOLDER','EXACT','-','TUNABLE ASSUMPTION',NULL),
('DOCUMENT_PLACEHOLDER','EXACT','--','TUNABLE ASSUMPTION',NULL),
('DOCUMENT_PLACEHOLDER','EXACT','/','TUNABLE ASSUMPTION',NULL),
('TELEPHONE_PLACEHOLDER','EXACT','0000000000','TUNABLE ASSUMPTION','Repeated or sequential digits.'),
('TELEPHONE_PLACEHOLDER','EXACT','1111111111','TUNABLE ASSUMPTION','Repeated or sequential digits.'),
('TELEPHONE_PLACEHOLDER','EXACT','2222222222','TUNABLE ASSUMPTION','Repeated or sequential digits.'),
('TELEPHONE_PLACEHOLDER','EXACT','3333333333','TUNABLE ASSUMPTION','Repeated or sequential digits.'),
('TELEPHONE_PLACEHOLDER','EXACT','4444444444','TUNABLE ASSUMPTION','Repeated or sequential digits.'),
('TELEPHONE_PLACEHOLDER','EXACT','5555555555','TUNABLE ASSUMPTION','Repeated or sequential digits.'),
('TELEPHONE_PLACEHOLDER','EXACT','6666666666','TUNABLE ASSUMPTION','Repeated or sequential digits.'),
('TELEPHONE_PLACEHOLDER','EXACT','7777777777','TUNABLE ASSUMPTION','Repeated or sequential digits.'),
('TELEPHONE_PLACEHOLDER','EXACT','8888888888','TUNABLE ASSUMPTION','Repeated or sequential digits.'),
('TELEPHONE_PLACEHOLDER','EXACT','9999999999','TUNABLE ASSUMPTION','Repeated or sequential digits.'),
('TELEPHONE_PLACEHOLDER','EXACT','0123456789','TUNABLE ASSUMPTION','Sequential test value.'),
('TELEPHONE_PLACEHOLDER','EXACT','1234567890','TUNABLE ASSUMPTION','Sequential test value.'),
('TELEPHONE_PLACEHOLDER','EXACT','0987654321','TUNABLE ASSUMPTION','Sequential test value.'),
('TELEPHONE_PLACEHOLDER','EXACT','9876543210','TUNABLE ASSUMPTION','Sequential test value.'),
('TELEPHONE_PLACEHOLDER','LIKE','___555____','TUNABLE ASSUMPTION','Fictional 555 exchange.'),
('TELEPHONE_PLACEHOLDER','LIKE','000000000_','TUNABLE ASSUMPTION','First 9 digits identical.'),
('TELEPHONE_PLACEHOLDER','LIKE','111111111_','TUNABLE ASSUMPTION','First 9 digits identical.'),
('TELEPHONE_PLACEHOLDER','LIKE','222222222_','TUNABLE ASSUMPTION','First 9 digits identical.'),
('TELEPHONE_PLACEHOLDER','LIKE','333333333_','TUNABLE ASSUMPTION','First 9 digits identical.'),
('TELEPHONE_PLACEHOLDER','LIKE','444444444_','TUNABLE ASSUMPTION','First 9 digits identical.'),
('TELEPHONE_PLACEHOLDER','LIKE','555555555_','TUNABLE ASSUMPTION','First 9 digits identical.'),
('TELEPHONE_PLACEHOLDER','LIKE','666666666_','TUNABLE ASSUMPTION','First 9 digits identical.'),
('TELEPHONE_PLACEHOLDER','LIKE','777777777_','TUNABLE ASSUMPTION','First 9 digits identical.'),
('TELEPHONE_PLACEHOLDER','LIKE','888888888_','TUNABLE ASSUMPTION','First 9 digits identical.'),
('TELEPHONE_PLACEHOLDER','LIKE','999999999_','TUNABLE ASSUMPTION','First 9 digits identical.'),
('TELEPHONE_PLACEHOLDER','LIKE','____000000','TUNABLE ASSUMPTION','Last 6 digits identical.'),
('TELEPHONE_PLACEHOLDER','LIKE','____111111','TUNABLE ASSUMPTION','Last 6 digits identical.'),
('TELEPHONE_PLACEHOLDER','LIKE','____222222','TUNABLE ASSUMPTION','Last 6 digits identical.'),
('TELEPHONE_PLACEHOLDER','LIKE','____333333','TUNABLE ASSUMPTION','Last 6 digits identical.'),
('TELEPHONE_PLACEHOLDER','LIKE','____444444','TUNABLE ASSUMPTION','Last 6 digits identical.'),
('TELEPHONE_PLACEHOLDER','LIKE','____555555','TUNABLE ASSUMPTION','Last 6 digits identical.'),
('TELEPHONE_PLACEHOLDER','LIKE','____666666','TUNABLE ASSUMPTION','Last 6 digits identical.'),
('TELEPHONE_PLACEHOLDER','LIKE','____777777','TUNABLE ASSUMPTION','Last 6 digits identical.'),
('TELEPHONE_PLACEHOLDER','LIKE','____888888','TUNABLE ASSUMPTION','Last 6 digits identical.'),
('TELEPHONE_PLACEHOLDER','LIKE','____999999','TUNABLE ASSUMPTION','Last 6 digits identical.'),
('TELEPHONE_PLACEHOLDER','LIKE','800_______','TUNABLE ASSUMPTION','First 3 digits 800.'),
('TELEPHONE_PLACEHOLDER','LIKE','866_______','TUNABLE ASSUMPTION','First 3 digits 866.'),
('EMAIL_PLACEHOLDER','LIKE','%@email.com','TUNABLE ASSUMPTION','Placeholder domains.'),
('EMAIL_PLACEHOLDER','LIKE','%@noemail.com','TUNABLE ASSUMPTION',NULL),
('EMAIL_PLACEHOLDER','LIKE','%@none.com','TUNABLE ASSUMPTION',NULL),
('EMAIL_PLACEHOLDER','LIKE','%emailmissing%','TUNABLE ASSUMPTION','Common placeholder patterns.'),
('EMAIL_PLACEHOLDER','LIKE','%noemail%','TUNABLE ASSUMPTION',NULL),
('EMAIL_PLACEHOLDER','LIKE','%nomail%','TUNABLE ASSUMPTION',NULL),
('EMAIL_PLACEHOLDER','LIKE','%noreply%','TUNABLE ASSUMPTION',NULL),
('EMAIL_PLACEHOLDER','LIKE','%denied%','TUNABLE ASSUMPTION',NULL),
('EMAIL_PLACEHOLDER','LIKE','no@%','TUNABLE ASSUMPTION','Placeholder local parts.'),
('EMAIL_PLACEHOLDER','LIKE','none@%','TUNABLE ASSUMPTION',NULL),
('EMAIL_PLACEHOLDER','LIKE','null@%','TUNABLE ASSUMPTION',NULL),
('EMAIL_PLACEHOLDER','LIKE','na@%','TUNABLE ASSUMPTION',NULL),
('EMAIL_PLACEHOLDER','LIKE','ADMIN@%','TUNABLE ASSUMPTION','Administrative mailbox.'),
('EMAIL_PLACEHOLDER','LIKE','ACCOUNTING@%','TUNABLE ASSUMPTION','Shared accounting mailbox.'),
('EMAIL_PLACEHOLDER','LIKE','BILLING@%','TUNABLE ASSUMPTION','Shared billing mailbox.'),
('EMAIL_PLACEHOLDER','LIKE','SUPPORT@%','TUNABLE ASSUMPTION','Shared support mailbox.'),
('EMAIL_PLACEHOLDER','LIKE','PROCESSING@%','TUNABLE ASSUMPTION','Shared processing mailbox.'),
('EMAIL_PLACEHOLDER','LIKE','MORTGAGE@%','TUNABLE ASSUMPTION','Shared mortgage mailbox.'),
('EMAIL_PLACEHOLDER','EXACT','000@000.COM','TUNABLE ASSUMPTION','Placeholder email.'),
('EMAIL_PLACEHOLDER','EXACT','USER@ISP.COM','TUNABLE ASSUMPTION','Generic placeholder email.'),
('EMAIL_PLACEHOLDER','EXACT','NO.E@MAIL.ADD','TUNABLE ASSUMPTION','Placeholder email.'),
('EMAIL_PLACEHOLDER','EXACT','NOE_MAIL@ADDERSS.COM','TUNABLE ASSUMPTION','Placeholder email.'),
('EMAIL_PLACEHOLDER','EXACT','ERASE@REQ.COM','TUNABLE ASSUMPTION','Placeholder email.'),
('EMAIL_PLACEHOLDER','LIKE','PAPEROUT@%','TUNABLE ASSUMPTION','Shared document-output mailbox.'),
('EMAIL_PLACEHOLDER','LIKE','INFO@%','TUNABLE ASSUMPTION','Generic information mailbox.'),
('EMAIL_PLACEHOLDER','LIKE','ASSISTANT@%','TUNABLE ASSUMPTION','Shared assistant or role mailbox.'),
('EMAIL_PLACEHOLDER','LIKE','DEEDS@%','TUNABLE ASSUMPTION','Shared deed-processing mailbox.'),
('EMAIL_PLACEHOLDER','LIKE','MORTGAGES@%','TUNABLE ASSUMPTION','Shared mortgage-processing mailbox.'),
('EMAIL_PLACEHOLDER','LIKE','OFFICE@%','TUNABLE ASSUMPTION','Shared office mailbox.'),
('EMAIL_PLACEHOLDER','LIKE','SALES@%','TUNABLE ASSUMPTION','Sales mailbox.'),
('EMAIL_PLACEHOLDER','LIKE','CUSTOMERSERVICE@%','TUNABLE ASSUMPTION','Customer service mailbox.'),
('SSN_PLACEHOLDER','EXACT','111111111','TUNABLE ASSUMPTION','Placeholders become NULL before SSA validation.'),
('SSN_PLACEHOLDER','EXACT','222222222','TUNABLE ASSUMPTION',NULL),
('SSN_PLACEHOLDER','EXACT','333333333','TUNABLE ASSUMPTION',NULL),
('SSN_PLACEHOLDER','EXACT','444444444','TUNABLE ASSUMPTION',NULL),
('SSN_PLACEHOLDER','EXACT','555555555','TUNABLE ASSUMPTION',NULL),
('SSN_PLACEHOLDER','EXACT','666666666','TUNABLE ASSUMPTION',NULL),
('SSN_PLACEHOLDER','EXACT','777777777','TUNABLE ASSUMPTION',NULL),
('SSN_PLACEHOLDER','EXACT','888888888','TUNABLE ASSUMPTION',NULL),
('SSN_PLACEHOLDER','EXACT','999999999','TUNABLE ASSUMPTION',NULL),
('SSN_PLACEHOLDER','EXACT','123456789','TUNABLE ASSUMPTION',NULL),
('SSN_PLACEHOLDER','EXACT','987654321','TUNABLE ASSUMPTION',NULL),
('SSN_PLACEHOLDER','EXACT','011111111','TUNABLE ASSUMPTION',NULL),
('SSN_PLACEHOLDER','EXACT','000000001','TUNABLE ASSUMPTION',NULL),
('SSN_PLACEHOLDER','EXACT','22222222','TUNABLE ASSUMPTION',NULL),
('SSN_PLACEHOLDER','EXACT','111111112','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','EXACT','UNKNOWN','TUNABLE ASSUMPTION','Placeholder or non-person first names.'),
('FIRST_NAME_EXCLUSION','EXACT','NONE','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','EXACT','N/A','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','EXACT','NA','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','EXACT','TEST','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','EXACT','TRUST','BUSINESS POLICY DEFAULT','Organizations are not natural persons.'),
('FIRST_NAME_EXCLUSION','EXACT','ESTATE','BUSINESS POLICY DEFAULT',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%LLC%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%L.L.C%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%LLP%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%PLLC%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%INCORPORATED%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%CORPORATION%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%CORP%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%LIMITED%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%REALTY%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%PROPERTY%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%PROPERTIES%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%HOLDINGS%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%INVESTMENT%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%INVESTMENTS%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%ENTERPRISE%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%ENTERPRISES%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%DEVELOPMENT%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%BANK%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%CREDIT UNION%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%FOUNDATION%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%ASSOCIATION%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%CHURCH%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%UNIVERSITY%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%COLLEGE%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%HOSPITAL%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%ESTATE OF%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%TRUSTEE%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%TRUST%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%GUARDIAN%','TUNABLE ASSUMPTION',NULL),
('FIRST_NAME_EXCLUSION','LIKE','%CONSERVATOR%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','EXACT','UNKNOWN','TUNABLE ASSUMPTION','Placeholder or non-person last names.'),
('LAST_NAME_EXCLUSION','EXACT','NONE','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','EXACT','N/A','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','EXACT','NA','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','EXACT','TEST','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','EXACT','INC','BUSINESS POLICY DEFAULT','Organizations are not natural persons.'),
('LAST_NAME_EXCLUSION','EXACT','LLC','BUSINESS POLICY DEFAULT',NULL),
('LAST_NAME_EXCLUSION','EXACT','LTD','BUSINESS POLICY DEFAULT',NULL),
('LAST_NAME_EXCLUSION','EXACT','LP','BUSINESS POLICY DEFAULT',NULL),
('LAST_NAME_EXCLUSION','EXACT','CORP','BUSINESS POLICY DEFAULT',NULL),
('LAST_NAME_EXCLUSION','EXACT','CORPORATION','BUSINESS POLICY DEFAULT',NULL),
('LAST_NAME_EXCLUSION','LIKE','INC.%','BUSINESS POLICY DEFAULT',NULL),
('LAST_NAME_EXCLUSION','LIKE','%INVESTMENT%','BUSINESS POLICY DEFAULT',NULL),
('LAST_NAME_EXCLUSION','LIKE','%INVEST%','BUSINESS POLICY DEFAULT',NULL),
('LAST_NAME_EXCLUSION','LIKE','%INVTS%','BUSINESS POLICY DEFAULT',NULL),
('LAST_NAME_EXCLUSION','LIKE','%PROPERTY%','BUSINESS POLICY DEFAULT',NULL),
('LAST_NAME_EXCLUSION','LIKE','%HOLDINGS%','BUSINESS POLICY DEFAULT',NULL),
('LAST_NAME_EXCLUSION','LIKE','%LLC%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%L.L.C%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%LLP%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%PLLC%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%INCORPORATED%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%CORPORATION%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%CORP%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%LIMITED%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%REALTY%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%PROPERTIES%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%INVESTMENTS%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%ENTERPRISE%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%ENTERPRISES%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%DEVELOPMENT%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%BANK%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%CREDIT UNION%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%FOUNDATION%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%ASSOCIATION%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%CHURCH%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%UNIVERSITY%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%COLLEGE%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%HOSPITAL%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%ESTATE OF%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%TRUSTEE%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%TRUST%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%GUARDIAN%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%CONSERVATOR%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%REPAIRS%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%EQUITIES%','TUNABLE ASSUMPTION',NULL),
('LAST_NAME_EXCLUSION','LIKE','%RESOURCES%','TUNABLE ASSUMPTION',NULL),
-- Add your own office, mailroom, and processing street lines here as EXACT rows in normalized upper case.
('ADDRESS_STREET_EXCLUSION','EXACT','TBD','TUNABLE ASSUMPTION','Placeholder street lines.'),
('ADDRESS_STREET_EXCLUSION','EXACT','UNKNOWN','TUNABLE ASSUMPTION',NULL),
('ADDRESS_STREET_EXCLUSION','EXACT','N/A','TUNABLE ASSUMPTION',NULL),
('ADDRESS_STREET_EXCLUSION','EXACT','NA','TUNABLE ASSUMPTION',NULL),
('ADDRESS_STREET_EXCLUSION','EXACT','NONE','TUNABLE ASSUMPTION',NULL),
('ZIP5_PLACEHOLDER','EXACT','00000','BUSINESS POLICY DEFAULT','Placeholder ZIPs never participate in Address or Person ZIP matching.'),
('ZIP5_PLACEHOLDER','EXACT','99999','BUSINESS POLICY DEFAULT',NULL),
('DOB_SENTINEL','EXACT','1900-01-01','TUNABLE ASSUMPTION','Common default birth date; source-specific defaults belong in the mapping script.');

/* Frequency controls; distinct source records are the primary measurement. */
DECLARE @ElementFrequency TABLE
(
    ElementType varchar(32) NOT NULL PRIMARY KEY,
    HighFrequencyDistinctDocumentThreshold bigint NOT NULL,
    QuarantineDistinctDocumentThreshold bigint NOT NULL,
    HighFrequencyPopulationPercentage decimal(9,4) NOT NULL,
    QuarantinePopulationPercentage decimal(9,4) NOT NULL,
    FrequencyGovernanceEnabled bit NOT NULL,
    FrequencyQuarantineEnabled bit NOT NULL,
    HighFrequencyRemainsMatchEligible bit NOT NULL
);
INSERT @ElementFrequency VALUES
-- Common name frequency alone is report-only; complete Person compounds retain independent frequency governance.
('FIRST_NAME',100,10000,1.0000,5.0000,1,0,1),
('LAST_NAME',100,10000,1.0000,5.0000,1,0,1),
('DOB',250,10000,1.0000,5.0000,1,0,1),
('EMAIL',20,50,0.1000,1.0000,1,1,0),
('TELEPHONE',25,100,0.1000,1.0000,1,1,0),
('PROPERTY_ZIP',1000,10000,5.0000,20.0000,1,0,1),
-- Address identity frequency: HIGH_FREQUENCY addresses are not match eligible.
('PROPERTY_ADDRESS',100,500,0.2500,1.0000,1,1,0),
-- MAILING_ADDRESS governs every non-Property address observation (MAILING and BILLING roles).
('MAILING_ADDRESS',100,500,0.1000,0.5000,1,1,0);

DECLARE @CompoundFrequency TABLE
(
    CompoundType varchar(40) NOT NULL PRIMARY KEY,
    HighFrequencyDistinctDocumentThreshold bigint NOT NULL,
    QuarantineDistinctDocumentThreshold bigint NOT NULL,
    HighFrequencyPopulationPercentage decimal(9,4) NOT NULL,
    QuarantinePopulationPercentage decimal(9,4) NOT NULL,
    FrequencyGovernanceEnabled bit NOT NULL,
    FrequencyQuarantineEnabled bit NOT NULL,
    HighFrequencyRemainsMatchEligible bit NOT NULL,
    AutonomousPersonMatchEnabled bit NOT NULL
);
INSERT @CompoundFrequency VALUES
('Compound_FN_LN_DOB', 100, 1000, 0.1000, 1.0000, 1, 1, 1, 1),
('Compound_FN_LN_Email', 100, 1000, 0.1000, 1.0000, 1, 1, 1, 1),
('Compound_Email_DOB', 100, 1000, 0.1000, 1.0000, 1, 1, 1, 1),
('Compound_Tel_DOB', 100, 1000, 0.1000, 1.0000, 1, 1, 1, 1),
-- BUSINESS POLICY DEFAULT: Email or Telephone + property ZIP stays evidence only (AutonomousPersonMatchEnabled=0); it cannot
-- create or consolidate a Person because spouses, families, and trusts share contact details.
('Compound_Email_PrZIP', 100, 1000, 0.1000, 1.0000, 1, 1, 1, 0),
('Compound_Tel_PrZIP', 100, 1000, 0.1000, 1.0000, 1, 1, 1, 0);

-- PRODUCTION: session copies from the settings file replace whole lists. Column lists are explicit, so a
-- session table with a missing column stops the run here instead of shifting values.
DECLARE @DefaultPolicyKeys TABLE(PolicyDomain varchar(32) NOT NULL,MatchType varchar(8) NOT NULL,PolicyValue varchar(128) NOT NULL);
INSERT @DefaultPolicyKeys(PolicyDomain,MatchType,PolicyValue) SELECT PolicyDomain,MatchType,PolicyValue FROM @ValuePolicy;
IF @RunMode='PRODUCTION' AND OBJECT_ID('tempdb..#ER_Value_Policy') IS NOT NULL
BEGIN
    DELETE @ValuePolicy;
    INSERT @ValuePolicy(PolicyDomain,MatchType,PolicyValue,Classification,PolicyNote)
    EXEC sys.sp_executesql N'SELECT UPPER(PolicyDomain),UPPER(MatchType),PolicyValue,UPPER(Classification),PolicyNote FROM #ER_Value_Policy;';
    SET @SessionPolicyApplied=CONCAT(@SessionPolicyApplied,'#ER_Value_Policy ');
END;
IF @RunMode='PRODUCTION' AND OBJECT_ID('tempdb..#ER_Element_Frequency') IS NOT NULL
BEGIN
    DELETE @ElementFrequency;
    INSERT @ElementFrequency(ElementType,HighFrequencyDistinctDocumentThreshold,QuarantineDistinctDocumentThreshold,
        HighFrequencyPopulationPercentage,QuarantinePopulationPercentage,FrequencyGovernanceEnabled,FrequencyQuarantineEnabled,
        HighFrequencyRemainsMatchEligible)
    EXEC sys.sp_executesql N'SELECT UPPER(ElementType),HighFrequencyDistinctDocumentThreshold,QuarantineDistinctDocumentThreshold,
        HighFrequencyPopulationPercentage,QuarantinePopulationPercentage,FrequencyGovernanceEnabled,FrequencyQuarantineEnabled,
        HighFrequencyRemainsMatchEligible FROM #ER_Element_Frequency;';
    SET @SessionPolicyApplied=CONCAT(@SessionPolicyApplied,'#ER_Element_Frequency ');
END;
IF @RunMode='PRODUCTION' AND OBJECT_ID('tempdb..#ER_Compound_Frequency') IS NOT NULL
BEGIN
    DELETE @CompoundFrequency;
    INSERT @CompoundFrequency(CompoundType,HighFrequencyDistinctDocumentThreshold,QuarantineDistinctDocumentThreshold,
        HighFrequencyPopulationPercentage,QuarantinePopulationPercentage,FrequencyGovernanceEnabled,FrequencyQuarantineEnabled,
        HighFrequencyRemainsMatchEligible,AutonomousPersonMatchEnabled)
    EXEC sys.sp_executesql N'SELECT CompoundType,HighFrequencyDistinctDocumentThreshold,QuarantineDistinctDocumentThreshold,
        HighFrequencyPopulationPercentage,QuarantinePopulationPercentage,FrequencyGovernanceEnabled,FrequencyQuarantineEnabled,
        HighFrequencyRemainsMatchEligible,AutonomousPersonMatchEnabled FROM #ER_Compound_Frequency;';
    SET @SessionPolicyApplied=CONCAT(@SessionPolicyApplied,'#ER_Compound_Frequency ');
END;
-- Every element and compound type needs exactly one row; a missing row would silently drop those values from matching.
IF EXISTS(SELECT 1 FROM @ElementFrequency WHERE ElementType NOT IN ('FIRST_NAME','LAST_NAME','DOB','EMAIL','TELEPHONE','PROPERTY_ZIP','PROPERTY_ADDRESS','MAILING_ADDRESS'))
   OR (SELECT COUNT(*) FROM @ElementFrequency)<>8
   OR EXISTS(SELECT 1 FROM @CompoundFrequency WHERE CompoundType NOT IN ('Compound_FN_LN_DOB','Compound_FN_LN_Email','Compound_Email_DOB','Compound_Tel_DOB','Compound_Email_PrZIP','Compound_Tel_PrZIP'))
   OR (SELECT COUNT(*) FROM @CompoundFrequency)<>6
    THROW 51083, 'Element and compound frequency lists must hold exactly one row per type listed in the settings file.', 1;
IF EXISTS(SELECT 1 FROM @ElementFrequency WHERE HighFrequencyDistinctDocumentThreshold<1
              OR QuarantineDistinctDocumentThreshold<=HighFrequencyDistinctDocumentThreshold)
   OR EXISTS(SELECT 1 FROM @CompoundFrequency WHERE HighFrequencyDistinctDocumentThreshold<1
              OR QuarantineDistinctDocumentThreshold<=HighFrequencyDistinctDocumentThreshold)
    THROW 51055, 'Frequency thresholds must be positive and each quarantine threshold must exceed its high-frequency threshold.', 1;

/*
Case normalization: policy values take the case of the normalized values they are compared with (emails lower case,
everything else upper case), so placeholder and exclusion rules give the same result on case-sensitive servers.
*/
DECLARE @ValuePolicyLoaded TABLE(PolicyDomain varchar(32) NOT NULL,MatchType varchar(8) NOT NULL,PolicyValue varchar(128) NOT NULL,
    Classification varchar(32) NOT NULL,PolicyNote varchar(200) NULL);
INSERT @ValuePolicyLoaded(PolicyDomain,MatchType,PolicyValue,Classification,PolicyNote)
SELECT PolicyDomain,MatchType,PolicyValue,Classification,PolicyNote FROM @ValuePolicy;
DELETE @ValuePolicy;
INSERT @ValuePolicy(PolicyDomain,MatchType,PolicyValue,Classification,PolicyNote)
SELECT l.PolicyDomain,l.MatchType,c.PolicyValue,MIN(l.Classification),MIN(l.PolicyNote)
FROM @ValuePolicyLoaded l
CROSS APPLY (VALUES(CASE WHEN l.PolicyDomain='EMAIL_PLACEHOLDER' THEN LOWER(l.PolicyValue) ELSE UPPER(l.PolicyValue) END)) c(PolicyValue)
GROUP BY l.PolicyDomain,l.MatchType,c.PolicyValue;
UPDATE @DefaultPolicyKeys SET PolicyValue=CASE WHEN PolicyDomain='EMAIL_PLACEHOLDER' THEN LOWER(PolicyValue) ELSE UPPER(PolicyValue) END;

/*
Settings-file checks (PRODUCTION only): an outdated or partial settings file still runs, but every difference from
this release is reported at startup and kept in #Entity_Resolution_Exceptions as a WARNING.
*/
DECLARE @SettingsWarnings TABLE(WarningType varchar(64) NOT NULL,Detail varchar(1000) NOT NULL);
DECLARE @SettingsFileVersion varchar(16) = NULL;
IF @RunMode='PRODUCTION'
BEGIN
    IF OBJECT_ID('tempdb..#ER_Settings_Info') IS NOT NULL
        EXEC sys.sp_executesql N'SELECT @Version=MAX(CONVERT(varchar(16),SettingsFileVersion)) FROM #ER_Settings_Info;',
            N'@Version varchar(16) OUTPUT',@Version=@SettingsFileVersion OUTPUT;
    IF COALESCE(@SettingsFileVersion,'')<>@EntityResolutionVersion
        INSERT @SettingsWarnings(WarningType,Detail)
        VALUES('SETTINGS_VERSION_MISMATCH',CONCAT('Settings file version ',COALESCE(@SettingsFileVersion,'(not stamped)'),
            ' differs from engine version ',@EntityResolutionVersion,
            '. Compare your settings file with this release''s settings file and copy over any new rows.'));
    IF EXISTS(SELECT 1 FROM @Settings s WHERE NOT EXISTS(SELECT 1 FROM @SessionSettings x WHERE x.SettingName=s.SettingName))
        INSERT @SettingsWarnings(WarningType,Detail)
        SELECT 'SETTING_DEFAULT_USED',LEFT(CONCAT('Not in #ER_Settings, so the engine default applies: ',
            STUFF((SELECT ', '+s.SettingName FROM @Settings s
                   WHERE NOT EXISTS(SELECT 1 FROM @SessionSettings x WHERE x.SettingName=s.SettingName)
                   ORDER BY s.SettingName FOR XML PATH(''),TYPE).value('.','varchar(max)'),1,2,''),'.'),1000);
    IF @SessionPolicyApplied LIKE '%#ER[_]Value[_]Policy%'
       AND EXISTS(SELECT 1 FROM @DefaultPolicyKeys d WHERE NOT EXISTS(SELECT 1 FROM @ValuePolicy p
                  WHERE p.PolicyDomain=d.PolicyDomain AND p.MatchType=d.MatchType AND p.PolicyValue=d.PolicyValue))
        INSERT @SettingsWarnings(WarningType,Detail)
        SELECT 'DEFAULT_POLICY_ROWS_MISSING',LEFT(CONCAT(COUNT(*),' default value-policy rows are not in #ER_Value_Policy, for example ',
            STUFF((SELECT TOP (5) ', '+d2.PolicyDomain+' '+d2.PolicyValue FROM @DefaultPolicyKeys d2
                   WHERE NOT EXISTS(SELECT 1 FROM @ValuePolicy p WHERE p.PolicyDomain=d2.PolicyDomain AND p.MatchType=d2.MatchType AND p.PolicyValue=d2.PolicyValue)
                   ORDER BY d2.PolicyDomain,d2.PolicyValue FOR XML PATH(''),TYPE).value('.','varchar(max)'),1,2,''),
            '. Ignore this if the removals are intended; otherwise copy the rows from this release''s settings file.'),1000)
        FROM @DefaultPolicyKeys d
        WHERE NOT EXISTS(SELECT 1 FROM @ValuePolicy p WHERE p.PolicyDomain=d.PolicyDomain AND p.MatchType=d.MatchType AND p.PolicyValue=d.PolicyValue);
END;
/**********************************************************************
 REGRESSION SCENARIO OVERRIDES (test-only; ignored when @RunMode='PRODUCTION')
 Fixture populations are tiny, so population-percentage limits are disabled and a few
 document thresholds are lowered so each scenario can exercise its control.
**********************************************************************/
DECLARE @RegressionExpectedErrors varchar(64) = NULL; -- comma-separated error numbers an abort scenario must raise
DECLARE @RegressionDiagnosticNote varchar(200) = NULL;
IF @RunMode NOT IN ('PRODUCTION','REGRESSION')
    THROW 51052, '@RunMode must be PRODUCTION or REGRESSION.', 1;
IF @RunMode='REGRESSION'
BEGIN
    IF @RegressionScenario NOT IN ('CORE','COMPONENT_WARNING','ADDRESS_COMPONENT_ABORT','PERSON_COMPONENT_ABORT','ITERATION_LIMIT',
                                   'EXCESSIVE_ADDRESS_QUARANTINE','EXCESSIVE_ELEMENT_QUARANTINE','EXCESSIVE_COMPOUND_QUARANTINE')
        THROW 51053, 'Unknown @RegressionScenario.', 1;
    -- The tests check the full audit ledger (rejected and incomplete-compound decisions), which levels below 3 do not record.
    IF @DiagnosticLevel<3
    BEGIN
        SET @RegressionDiagnosticNote=CONCAT('REGRESSION runs at DiagnosticLevel 3 because its tests check the full audit ledger; the session value ',
                                             @DiagnosticLevel,' applies to PRODUCTION runs only.');
        SET @DiagnosticLevel=3;
    END;
    UPDATE @ElementFrequency SET HighFrequencyPopulationPercentage=100,QuarantinePopulationPercentage=100;
    UPDATE @CompoundFrequency SET HighFrequencyPopulationPercentage=100,QuarantinePopulationPercentage=100;
    UPDATE @ElementFrequency SET QuarantineDistinctDocumentThreshold=4 WHERE ElementType IN ('EMAIL','MAILING_ADDRESS');
    UPDATE @ElementFrequency SET HighFrequencyDistinctDocumentThreshold=3,QuarantineDistinctDocumentThreshold=4
        WHERE ElementType IN ('EMAIL','TELEPHONE');
    UPDATE @ElementFrequency SET HighFrequencyDistinctDocumentThreshold=3,QuarantineDistinctDocumentThreshold=4
        WHERE ElementType IN ('PROPERTY_ADDRESS','MAILING_ADDRESS');
    SET @MaximumAllowedElementQuarantinePct=100;
    SET @MaximumAllowedCompoundQuarantinePct=100;
    SET @DecisionTimeConflictMaxComponentNodes=200;
    IF @RegressionScenario='COMPONENT_WARNING'
        SET @MaximumComponentSizeWarning=3;
    ELSE IF @RegressionScenario='ADDRESS_COMPONENT_ABORT'
    BEGIN
        SET @MaximumComponentSizeAbort=3; SET @RegressionExpectedErrors='51039,51018';
    END
    ELSE IF @RegressionScenario='PERSON_COMPONENT_ABORT'
    BEGIN
        SET @MaximumComponentSizeAbort=4; SET @RegressionExpectedErrors='51036,51025';
    END
    ELSE IF @RegressionScenario='ITERATION_LIMIT'
    BEGIN
        SET @MaximumIterations=1; SET @RegressionExpectedErrors='51017';
    END
    ELSE IF @RegressionScenario='EXCESSIVE_ADDRESS_QUARANTINE'
    BEGIN
        SET @MaximumAllowedElementQuarantinePct=0; SET @RegressionExpectedErrors='51051';
    END
    ELSE IF @RegressionScenario='EXCESSIVE_ELEMENT_QUARANTINE'
    BEGIN
        UPDATE @ElementFrequency SET QuarantineDistinctDocumentThreshold=500 WHERE ElementType IN ('PROPERTY_ADDRESS','MAILING_ADDRESS');
        SET @MaximumAllowedElementQuarantinePct=0; SET @RegressionExpectedErrors='51022';
    END
    ELSE IF @RegressionScenario='EXCESSIVE_COMPOUND_QUARANTINE'
    BEGIN
        UPDATE @ElementFrequency SET QuarantineDistinctDocumentThreshold=500 WHERE ElementType IN ('PROPERTY_ADDRESS','MAILING_ADDRESS','EMAIL');
        UPDATE @CompoundFrequency SET QuarantineDistinctDocumentThreshold=2 WHERE CompoundType='Compound_FN_LN_DOB';
        SET @MaximumAllowedCompoundQuarantinePct=0; SET @RegressionExpectedErrors='51023';
    END;
END;
IF @RunMode='PRODUCTION' AND @ApplyPopulationPercentageLimits=0
BEGIN
    -- Count thresholds still apply; only the population-share limits are lifted.
    UPDATE @ElementFrequency SET HighFrequencyPopulationPercentage=100,QuarantinePopulationPercentage=100;
    UPDATE @CompoundFrequency SET HighFrequencyPopulationPercentage=100,QuarantinePopulationPercentage=100;
END;


BEGIN TRY
    IF @@TRANCOUNT<>0
        THROW 51048, 'Entity Resolution startup requires a session without an active transaction.', 1;
    SELECT @RunID AS EntityResolutionRunID;
    IF @CollectSqlStatistics=1
    BEGIN
        SET STATISTICS IO ON;
        SET STATISTICS TIME ON;
    END;
    DECLARE @PhaseStart datetime2(3), @PhaseEnd datetime2(3), @IterationStart datetime2(3), @PhaseName varchar(80), @Rows bigint;
    DECLARE @BridgeFirstStart datetime2(3)=NULL,@BridgeLastEnd datetime2(3)=NULL,@BridgeSegmentStart datetime2(3)=NULL,@BridgeElapsedMilliseconds bigint=0,@BridgeRowsProcessed bigint=0;
    DECLARE @EntityMatchFirstStart datetime2(3)=NULL,@EntityMatchLastEnd datetime2(3)=NULL,@EntityMatchElapsedMilliseconds bigint=0;
    DECLARE @AddressIteration int=0, @AddressRowsUpdated bigint=1, @AddressEvidenceEstimate decimal(38,0)=0;
    DECLARE @PersonIteration int=0, @PersonRowsUpdated bigint=1, @PersonEvidenceEstimate decimal(38,0)=0;
    DECLARE @PersonEvidenceOnlyEstimate decimal(38,0)=0;
    DECLARE @PersonPopulationDocuments bigint=0;
    DECLARE @FailureState varchar(400)=NULL,@FailureComponentID bigint=NULL,@FailureComponentSize bigint=NULL;
    DECLARE @TelemetryStage varchar(80)=NULL,@TelemetryStart datetime2(3),@TelemetryEnd datetime2(3),@TelemetryRows bigint;
    CREATE TABLE #Entity_Resolution_Performance
    (
        PhaseName varchar(80) NOT NULL,
        StartTime datetime2(3) NOT NULL,
        EndTime datetime2(3) NOT NULL,
        ElapsedMinutes decimal(24,9) NOT NULL,
        RowsProcessed bigint NULL,
        ObservationNodeCount bigint NULL,
        CompoundCount bigint NULL,
        MembershipCount bigint NULL,
        ComponentCount bigint NULL,
        LargestComponentSize bigint NULL
    );
    CREATE TABLE #Entity_Resolution_Iteration_Performance
    (
        IterationType varchar(16) NOT NULL,
        AddressIteration int NULL,
        PersonIteration int NULL,
        StartTime datetime2(3) NOT NULL,
        EndTime datetime2(3) NOT NULL,
        ElapsedMilliseconds bigint NOT NULL,
        RowsUpdated bigint NOT NULL
    );
    CREATE TABLE #Entity_Resolution_Stage_Performance
    (
        StageEventID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
        RunID uniqueidentifier NOT NULL,
        StageName varchar(128) NOT NULL,
        StartTime datetime2(3) NOT NULL,
        EndTime datetime2(3) NULL,
        ElapsedMinutes decimal(24,9) NULL,
        RowsProcessed bigint NULL,
        StageStatus varchar(16) NOT NULL
    );
    INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,StageStatus)
    VALUES(@RunID,'RUN_STATUS_START',@GeneratedDate,NULL,NULL,'RUNNING');
    IF @RunMode='REGRESSION'
        INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,StageStatus)
        VALUES(@RunID,'SYNTHETIC_FIXTURE_INPUTS',SYSDATETIME(),SYSDATETIME(),0,'COMPLETED');
    CREATE TABLE #Entity_Resolution_Exceptions
    (
        ExceptionID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
        ExceptionType varchar(80) NOT NULL,
        Severity varchar(16) NOT NULL,
        SourceSystem varchar(16) NULL,
        SourceRowID bigint NULL,
        ProtectedValueHash binary(32) NULL,
        Detail varchar(1000) NOT NULL,
        CreatedAt datetime2(3) NOT NULL DEFAULT SYSUTCDATETIME()
    );
    CREATE TABLE #Entity_Resolution_Run_Status
    (
        RunStatusID int IDENTITY(1,1) NOT NULL PRIMARY KEY,
        EntityTypeOrPhase varchar(80) NOT NULL,
        AffectedComponentID bigint NULL,
        AffectedComponentSize bigint NULL,
        LastConsistentState varchar(400) NULL,
        ExceptionType varchar(80) NULL,
        RunStatus varchar(32) NOT NULL,
        StatusReason nvarchar(2048) NULL,
        RecordedAt datetime2(3) NOT NULL DEFAULT SYSDATETIME()
    );
    CREATE TABLE #Entity_Resolution_Test_Results
    (
        TestID int IDENTITY(1,1) NOT NULL PRIMARY KEY,
        TestLevel varchar(16) NOT NULL CHECK (TestLevel IN ('DESIGN','IMPLEMENTATION')),
        TestName varchar(120) NOT NULL,
        TestStatus varchar(8) NOT NULL CHECK (TestStatus IN ('PASS','FAIL')),
        Detail varchar(400) NULL
    );
    PRINT CONCAT('Run mode ',@RunMode,CASE WHEN @RunMode='REGRESSION' THEN CONCAT(', scenario ',@RegressionScenario,'; built-in synthetic fixtures are used and #ER_* inputs are not read.') ELSE '; inputs are read from the #ER_* tables in this session.' END);
    DECLARE @SessionSettingCount int = (SELECT COUNT(*) FROM @SessionSettings);
    PRINT CONCAT('Session settings: ',@SessionSettingCount,' #ER_Settings rows found',
        CASE WHEN @RunMode='REGRESSION' THEN ' (REGRESSION applies RUN CONTROL settings only)' ELSE '' END,
        '; session lists applied: ',COALESCE(@SessionPolicyApplied,'none (built-in defaults)'),'.');
    INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,Detail)
    SELECT WarningType,'WARNING',Detail FROM @SettingsWarnings;
    DECLARE @SettingsWarningText varchar(max)=STUFF((SELECT CHAR(10)+'WARNING '+WarningType+': '+Detail FROM @SettingsWarnings
        ORDER BY WarningType FOR XML PATH(''),TYPE).value('.','varchar(max)'),1,1,'');
    IF @SettingsWarningText IS NOT NULL PRINT @SettingsWarningText;
    IF @RegressionDiagnosticNote IS NOT NULL PRINT @RegressionDiagnosticNote;
    PRINT 'Note: SQL Server''s "Warning: Null value is eliminated by an aggregate or other SET operation." lines are expected; aggregates skip NULLs by design and results are not affected.';
    DECLARE @QuarantineStopMessage nvarchar(2048)=NULL,@SmallInputHint nvarchar(600)=NULL,@InputRecordCount bigint=NULL;

        PRINT CONCAT('Entity Resolution version ',@EntityResolutionVersion,'; generated ',CONVERT(varchar(23),@GeneratedDate,121),'; server ',CONVERT(varchar(128),SERVERPROPERTY('ServerName')),'; database ',DB_NAME(),'.');
        SELECT @EntityResolutionVersion AS EntityResolutionVersion,@GeneratedDate AS GeneratedDate,
            CONVERT(varchar(128),SERVERPROPERTY('ServerName')) AS ServerName,DB_NAME() AS DatabaseName,
            CONVERT(varchar(128),SERVERPROPERTY('ProductVersion')) AS ProductVersion,
            (SELECT compatibility_level FROM sys.databases WHERE name=DB_NAME()) AS CompatibilityLevel;
        PRINT 'Inputs are read once from session temporary tables; no permanent table is read or written.';
        RAISERROR('Phase 1: verifying SQL Server and the input contract.',0,1) WITH NOWAIT;
    IF CONVERT(int, SERVERPROPERTY('ProductMajorVersion')) < 13
        THROW 51000, 'SQL Server 2016 or later is required.', 1;

    /* Schema Discovery Gate: platform and input-contract metadata checks. Profile real inputs before the first PRODUCTION run. */
    SET @PhaseName='Schema discovery'; SET @PhaseStart=SYSDATETIME();
    CREATE TABLE #Schema_Discovery
    (
        CheckID int IDENTITY(1,1) NOT NULL PRIMARY KEY,
        CheckArea varchar(40) NOT NULL,
        ObjectName nvarchar(256) NOT NULL,
        ColumnName sysname NULL,
        Finding nvarchar(1000) NOT NULL,
        Classification varchar(16) NOT NULL CHECK (Classification IN ('VERIFIED','WARNING','HIGH_RISK','BLOCKING'))
    );
    INSERT #Schema_Discovery(CheckArea,ObjectName,Finding,Classification)
    VALUES('PLATFORM',@@SERVERNAME,CONCAT('SQL Server ',CONVERT(varchar(128),SERVERPROPERTY('ProductVersion')),'; compatibility level ',
        (SELECT compatibility_level FROM sys.databases WHERE name=DB_NAME()),'.'),
        CASE WHEN (SELECT compatibility_level FROM sys.databases WHERE name=DB_NAME())>=130 THEN 'VERIFIED' ELSE 'BLOCKING' END);

    /*
    INPUT CONTRACT: the five tables a mapping script fills before a PRODUCTION run
    (see entity-resolution-v3-mapping-template.sql). MaxBytes is the largest accepted value length;
    IsRequired=1 columns may not be NULL or blank. REGRESSION builds the same five tables from the
    synthetic fixtures below under the #ERFIX_ prefix, so #ER_* inputs in the session are never read or changed.
    */
    DECLARE @InputPrefix nvarchar(16) = CASE WHEN @RunMode='PRODUCTION' THEN N'#ER_' ELSE N'#ERFIX_' END;
    DECLARE @InputContract TABLE
    (
        TableSuffix sysname NOT NULL,
        ColumnName sysname NOT NULL,
        MaxBytes int NULL,
        IsRequired bit NOT NULL,
        PRIMARY KEY(TableSuffix,ColumnName)
    );
    INSERT @InputContract(TableSuffix,ColumnName,MaxBytes,IsRequired) VALUES
    ('Source_Record','SourceSystem',8,1),('Source_Record','SourceTable',64,1),('Source_Record','RecordKey',64,1),
    ('Element_Input','SourceSystem',8,1),('Element_Input','RecordKey',64,1),('Element_Input','EntityType',16,1),
    ('Element_Input','EntityRole',24,1),('Element_Input','PersonRole',16,1),('Element_Input','SourceColumn',128,1),
    ('Element_Input','RawValue',93,0),('Element_Input','IdentifierType',40,0),
    ('Address_Input','SourceSystem',8,1),('Address_Input','RecordKey',64,1),('Address_Input','AddressRole',16,1),
    ('Address_Input','SourceColumn',128,1),('Address_Input','RawStreetLine',512,0),('Address_Input','RawStreetNumber',128,0),
    ('Address_Input','RawStreetText',512,0),('Address_Input','RawUnit',256,0),('Address_Input','RawCity',256,0),
    ('Address_Input','RawCounty',256,0),('Address_Input','RawCountyCode',64,0),('Address_Input','RawState',64,0),
    ('Address_Input','RawZIP',32,0),
    ('Person_Input','SourceSystem',8,1),('Person_Input','RecordKey',64,1),('Person_Input','PersonRole',16,1),
    ('Person_Input','SSNRaw',16,0),('Person_Input','SSNSourceColumn',128,0),
    ('Person_Input','FirstNameRaw',48,0),('Person_Input','FirstNameSourceColumn',128,0),
    ('Person_Input','LastNameRaw',63,0),('Person_Input','LastNameSourceColumn',128,0),
    ('Person_Input','PropertyZIPRaw',14,0),('Person_Input','PropertyZIPSourceColumn',128,0),
    ('Person_DOB_Input','SourceSystem',8,1),('Person_DOB_Input','RecordKey',64,1),('Person_DOB_Input','PersonRole',16,1),
    ('Person_DOB_Input','SourceColumn',128,1),('Person_DOB_Input','RawDOBValue',64,0),('Person_DOB_Input','CandidateDOB',NULL,0);

    IF @RunMode='REGRESSION'
    BEGIN
        /*
        REGRESSION FIXTURES (synthetic values only). Record keys are numeric so Document rules apply.
        SRC_A 9100000001: prior record = SRC_B 9200000001; primary JOHN SMITH shares SSN, email, phone, and address with SRC_B 9200000001;
                          the same phone appears in both primary phone columns (evidence de-duplication);
                          co-borrower MARY SMITH is PRIMARY on SRC_B 9200000009 (cross-role identity).
        SRC_A 9100000002: primary and co-borrower carry the same person (same-row role collision).
        SRC_A 9100000003 / SRC_B 9200000010: different people sharing email + property ZIP (evidence only, no merge).
        SRC_A 9100000004: placeholder email, 555 and 866 telephones, all-zero prior record, placeholder SSN; SRC_B 9200000011 shares the placeholder SSN.
        SRC_A 9100000005: missing prior record; SRC_B also holds a record keyed 9100000005 under a different IdentifierType (must not link).
        SRC_A 9100000006 / SRC_B 9200000012: same street, different city/state, ZIP 00000 (must not link).
        SRC_A 9100000007 / SRC_B 9200000013: same street, different city/state, ZIP 99999 (must not link).
        SRC_A 9100000008 / SRC_B 9200000014: four Address identities separated by unit and ZIP5.
        SRC_A 9100000009: two PRIMARY DOB candidates with different dates (ambiguous DOB).
        SRC_B 9200000002-05, 9200000023: ALICE JONES chain with different SSNs (A-B-C transitivity); 05 and 23 repeat 02.
        SRC_B 9200000006-08: BOB BROWN chain with different DOBs.
        SRC_B 9200000015-18: shared billing address in 4 records (Address quarantine at the regression threshold).
        SRC_B 9200000019-22: shared email in 4 records (element quarantine NULL propagation); 19 and 20 share a name.
        SRC_B 9200000030-36: shared telephone and email at HIGH_FREQUENCY and QUARANTINED levels.
        SRC_A 9100000010-29 / SRC_B 9400000101-140: Address normalization (units, ZIP variants, city aliases, directions, suffixes).
        SRC_A 9300000201-205 / SRC_B 9500000201-205: contact frequency governance across sources.
        Street names, people, telephones, and emails are invented; example.org is a reserved documentation domain.
        */
        CREATE TABLE #Fixture_SrcA
        (
            record_key varchar(64) NOT NULL PRIMARY KEY,
            prior_record_key varchar(64) NULL,
            home_phone varchar(24) NULL,
            mobile_phone varchar(24) NULL,
            co_mobile_phone varchar(24) NULL,
            co_home_phone varchar(24) NULL,
            email varchar(93) NULL,
            property_street varchar(512) NULL,
            property_unit varchar(256) NULL,
            property_city varchar(256) NULL,
            property_county varchar(256) NULL,
            property_state varchar(64) NULL,
            property_zip varchar(14) NULL,
            mailing_street varchar(512) NULL,
            mailing_city varchar(256) NULL,
            mailing_state varchar(64) NULL,
            mailing_zip varchar(32) NULL,
            primary_ssn varchar(16) NULL,
            co_ssn varchar(16) NULL,
            primary_first_name varchar(48) NULL,
            primary_last_name varchar(63) NULL,
            co_first_name varchar(48) NULL,
            co_last_name varchar(63) NULL
        );
        CREATE TABLE #Fixture_SrcA_DOB
        (
            record_key varchar(64) NOT NULL,
            person_role varchar(16) NOT NULL,
            birth_date date NULL
        );
        CREATE TABLE #Fixture_SrcB
        (
            record_key varchar(64) NOT NULL PRIMARY KEY,
            phone_1 varchar(24) NULL,
            phone_2 varchar(24) NULL,
            primary_email varchar(93) NULL,
            co_email varchar(93) NULL,
            property_street_line varchar(512) NULL,
            property_street_number varchar(128) NULL,
            property_street_name varchar(512) NULL,
            property_unit varchar(256) NULL,
            property_city varchar(256) NULL,
            property_county varchar(256) NULL,
            property_county_code varchar(64) NULL,
            property_state varchar(64) NULL,
            property_zip varchar(14) NULL,
            billing_street varchar(512) NULL,
            billing_city varchar(256) NULL,
            billing_state varchar(64) NULL,
            billing_zip varchar(32) NULL,
            primary_ssn varchar(16) NULL,
            co_ssn varchar(16) NULL,
            primary_first_name varchar(48) NULL,
            primary_last_name varchar(63) NULL,
            co_first_name varchar(48) NULL,
            co_last_name varchar(63) NULL,
            primary_birth_date date NULL,
            co_birth_date date NULL
        );
        INSERT #Fixture_SrcA
        (record_key,prior_record_key,home_phone,mobile_phone,co_mobile_phone,co_home_phone,email,property_street,property_unit,
         property_city,property_county,property_state,property_zip,mailing_street,mailing_city,mailing_state,mailing_zip,
         primary_ssn,co_ssn,primary_first_name,primary_last_name,co_first_name,co_last_name)
        SELECT v.record_key,v.prior,v.home,v.mobile,v.co_mobile,v.co_home,v.email,v.street,v.street2,v.city,v.county,v.st,v.zip,
               v.mail,v.mail_city,v.mail_st,v.mail_zip,v.ssn,v.co_ssn,v.fn,v.ln,v.co_fn,v.co_ln
        FROM (VALUES
            ('REGTEST-0001','9100000001','9200000001','2027371001','2027371001','2027371002',NULL,'john.smith@example.org',
             '10 OAK RD',NULL,'SPRINGFIELD','SANGAMON','IL','62701','10 OAK RD','SPRINGFIELD','IL','62701',
             '501234561','501234562','JOHN','SMITH','MARY','SMITH'),
            ('REGTEST-0002','9100000002',NULL,'2027372001',NULL,NULL,NULL,NULL,
             '30 BIRCH LN',NULL,'MADISON','DANE','WI','53703',NULL,NULL,NULL,NULL,
             '504567891','504567891','TOM','LEE','TOM','LEE'),
            ('REGTEST-0003','9100000003',NULL,NULL,NULL,NULL,NULL,'kim.family@example.org',
             '40 CEDAR CT',NULL,'CHICAGO','COOK','IL','60601',NULL,NULL,NULL,NULL,
             '505678901',NULL,'DAVID','KIM',NULL,NULL),
            ('REGTEST-0004','9100000004','0000000000','2125550188','8662220123',NULL,NULL,'nobody@noemail.com',
             NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '123456789',NULL,'PAT','QUINN',NULL,NULL),
            ('REGTEST-0005','9100000005',NULL,NULL,NULL,NULL,NULL,NULL,
             NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '508901231',NULL,'NINA','PATEL',NULL,NULL),
            ('REGTEST-0006','9100000006',NULL,NULL,NULL,NULL,NULL,NULL,
             '5 ELM ST',NULL,'ALPHA','TRAVIS','TX','00000',NULL,NULL,NULL,NULL,
             NULL,NULL,NULL,NULL,NULL,NULL),
            ('REGTEST-0007','9100000007',NULL,NULL,NULL,NULL,NULL,NULL,
             '7 PINE ST',NULL,'GAMMA','TAOS','NM','99999',NULL,NULL,NULL,NULL,
             NULL,NULL,NULL,NULL,NULL,NULL),
            ('REGTEST-0008','9100000008',NULL,NULL,NULL,NULL,NULL,NULL,
             '20 MAPLE AVE','APT 1','CEDAR','LINN','IA','52401','20 MAPLE AVE','CEDAR','IA','52402',
             NULL,NULL,NULL,NULL,NULL,NULL),
            ('REGTEST-0009','9100000009',NULL,NULL,NULL,NULL,NULL,NULL,
             NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '507890121',NULL,'GARY','HALL',NULL,NULL)
        ) v(fixture_id,record_key,prior,home,mobile,co_mobile,co_home,email,street,street2,city,county,st,zip,
            mail,mail_city,mail_st,mail_zip,ssn,co_ssn,fn,ln,co_fn,co_ln);

        INSERT #Fixture_SrcB
        (record_key,phone_1,phone_2,primary_email,co_email,
         property_street_line,property_street_number,property_street_name,property_unit,property_city,property_county,
         property_county_code,property_state,property_zip,billing_street,billing_city,billing_state,
         billing_zip,primary_ssn,co_ssn,primary_first_name,primary_last_name,
         co_first_name,co_last_name,primary_birth_date,co_birth_date)
        SELECT v.rec,v.tel1,v.tel2,v.email,NULL,
               NULL,v.sn,v.sname,v.unit,v.city,v.county,NULL,v.st,v.zip,v.bill,v.bill_city,v.bill_st,v.bill_zip,
               v.ssn,NULL,v.fn,v.ln,NULL,NULL,v.dob,NULL
        FROM (VALUES
            ('9200000001','2027371001','2027371001','john.smith@example.org','10','OAK RD',NULL,'SPRINGFIELD','SANGAMON','IL','62701',
             '10 OAK RD','SPRINGFIELD','IL','62701','501234561','JOHN','SMITH',CONVERT(date,'1980-01-01')),
            ('9200000002',NULL,NULL,'alice.j@example.org',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '502345671','ALICE','JONES',CONVERT(date,'1975-03-03')),
            ('9200000003',NULL,NULL,'alice.other@example.org',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '502345672','ALICE','JONES',CONVERT(date,'1975-03-03')),
            ('9200000004',NULL,NULL,'alice.other@example.org',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '502345673','ALI','JONES',CONVERT(date,'1975-03-03')),
            ('9200000005',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '502345671','ALICE','JONES',CONVERT(date,'1975-03-03')),
            ('9200000006',NULL,NULL,'bob.b@example.org',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '503456781','BOB','BROWN',CONVERT(date,'1970-01-01')),
            ('9200000007',NULL,NULL,'bob.brown2@example.org',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '503456781','BOB','BROWN',CONVERT(date,'1971-01-01')),
            ('9200000008',NULL,NULL,'bob.brown2@example.org',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '503456782','ROBERT','BROWN',CONVERT(date,'1971-01-01')),
            ('9200000009',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '501234562','MARY','SMITH',CONVERT(date,'1982-02-02')),
            ('9200000010',NULL,NULL,'kim.family@example.org','40','CEDAR CT',NULL,'CHICAGO','COOK','IL','60601',NULL,NULL,NULL,NULL,
             '505678902','SUSAN','KIM',CONVERT(date,'1962-06-06')),
            ('9200000011','8005551212',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '123456789','OMAR','REYES',NULL),
            ('9200000012',NULL,NULL,NULL,'5','ELM ST',NULL,'BETA','TULSA','OK','00000',NULL,NULL,NULL,NULL,
             NULL,NULL,NULL,NULL),
            ('9200000013',NULL,NULL,NULL,'7','PINE ST',NULL,'DELTA','PIMA','AZ','99999',NULL,NULL,NULL,NULL,
             NULL,NULL,NULL,NULL),
            ('9200000014',NULL,NULL,NULL,'20','MAPLE AVE','APT 2','CEDAR RAPIDS','BENTON','IA','52401',
             '20 MAPLE AVE','CEDAR RAPIDS','MN','52401',NULL,NULL,NULL,NULL),
            ('9200000015',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'1 SHARED PLAZA','METRO','NY','10001',NULL,NULL,NULL,NULL),
            ('9200000016',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'1 SHARED PLAZA','METRO','NY','10001',NULL,NULL,NULL,NULL),
            ('9200000017',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'1 SHARED PLAZA','METRO','NY','10001',NULL,NULL,NULL,NULL),
            ('9200000018',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,'1 SHARED PLAZA','METRO','NY','10001',NULL,NULL,NULL,NULL),
            ('9200000019',NULL,NULL,'shared.office@example.org',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '506789011','EVE','ADAMS',NULL),
            ('9200000020',NULL,NULL,'shared.office@example.org',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '506789012','EVE','ADAMS',NULL),
            ('9200000021',NULL,NULL,'shared.office@example.org',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '506789013','IAN','FORD',NULL),
            ('9200000022',NULL,NULL,'shared.office@example.org',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '506789014','JON','GRAY',NULL),
            ('9200000023',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '502345671','ALICE','JONES',CONVERT(date,'1975-03-03')),
            ('9200000030','2027379888',NULL,'shared.high@example.org',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '510123456','TESTA','CONTACT',CONVERT(date,'1981-01-01')),
            ('9200000031','2027379888',NULL,'shared.high@example.org',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '510234567','TESTB','CONTACT',CONVERT(date,'1982-01-01')),
            ('9200000032','2027379888',NULL,'shared.high@example.org',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '510345678','TESTC','CONTACT',CONVERT(date,'1983-01-01')),
            ('9200000033','2027379999',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '510456789','TESTD','CONTACT',CONVERT(date,'1984-01-01')),
            ('9200000034','2027379999',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '510567891','TESTE','CONTACT',CONVERT(date,'1985-01-01')),
            ('9200000035','2027379999',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '510678912','TESTF','CONTACT',CONVERT(date,'1986-01-01')),
            ('9200000036','2027379999',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,
             '510789123','TESTG','CONTACT',CONVERT(date,'1987-01-01'))
        ) v(rec,tel1,tel2,email,sn,sname,unit,city,county,st,zip,bill,bill_city,bill_st,bill_zip,ssn,fn,ln,dob);

        UPDATE #Fixture_SrcA SET property_street='475 HARBORVIEW AVENUE UNIT 1001',
            property_city='MIAMI',property_state='FL',property_zip='33131-0000' WHERE record_key='9100000005';
        UPDATE #Fixture_SrcA SET property_zip='62701-0000' WHERE record_key='9100000001';
        INSERT #Fixture_SrcB
            (record_key,property_street_line,property_unit,property_city,property_state,property_zip)
        SELECT CONVERT(varchar(14),9400000000+v.RowID),v.Street,v.UnitValue,v.City,'FL',v.ZIP
        FROM (VALUES
            (101,'475 HARBORVIEW AVE','APT 1001','MIAMI','33131'),
            (102,'475 HARBORVIEW AVE UNIT 5007',NULL,'MIAMI','331310000'),
            (103,'475 HARBORVIEW AVE',NULL,'MIAMI','33131'),
            (104,'100 TEST RD','APT 1506','IRIVNE','33131'),
            (105,'100 TEST RD','APARTMENT 1506','IRVINE','331310000'),
            (106,'100 TEST RD','UNIT 1506','IRVINE','33131-0000'),
            (107,'100 TEST RD','UNT 1506','IRVINE','33131'),
            (108,'100 TEST RD','#1506','IRVINE','33131'),
            (109,'200 TEST RD','UNIT# 417','MISSION VEIJO','33131'),
            (110,'200 TEST RD #417',NULL,'MISSION VIEJO','33131'),
            (111,'300 TEST RD','APT. 2815-16','MEMOHIS','381193021'),
            (112,'300 TEST RD UNIT 2815-16',NULL,'MEMOPHIS','381193774'),
            (113,'400 TEST RD',NULL,'LAKWEOOD','33131'),
            (114,'400 TEST RD',NULL,'LAKEWOOD','331310000'),
            (115,'400 TEST RD',NULL,'LAKEWOOD','33131-0000'),
            (116,'500 TEST RD UNIT 1','UNIT 2','RIDEGLAND','33131'),
            (117,'600 TEST RD UNIT',NULL,'PRINCETON JCT','33131'),
            (118,'700 TEST RD',NULL,'ST PAUL','33131'),
            (119,'800 TEST RD',NULL,'OAKBROOK','33131')
        ) v(RowID,Street,UnitValue,City,ZIP);

        -- Address normalization fixtures cover SRC_B structured fields, all roles, and identity boundaries.
        INSERT #Fixture_SrcB
        (record_key,property_street_line,property_street_number,property_street_name,property_unit,
         property_city,property_state,property_zip,billing_street,billing_city,billing_state,billing_zip)
        SELECT CONVERT(varchar(14),9400000000+v.RowID),v.Street,v.StreetNumber,v.StreetName,v.UnitValue,
               v.City,v.StateValue,v.ZIP,v.BillingStreet,v.City,v.StateValue,v.BillingZIP
        FROM (VALUES
            (121,'526N QUILL AVE','526','QUILL AVE',NULL,'LOS ANGELES','CA','90063','526 N QUILL AVE','90063'),
            (122,'1008 WINSLOW CIR','1008','WINSLOW CIR',NULL,'CORDOVA','TN','37013',NULL,NULL),
            (123,'1725N ST','1725','ST',NULL,'TESTVILLE','TX','12361',NULL,NULL),
            (124,'20154NW36TH COURT','20154','36TH COURT',NULL,'TESTVILLE','TX','12362',NULL,NULL),
            (125,'4932 80TH RD N','4932','80TH RD N',NULL,'TESTVILLE','TX','12345',NULL,NULL),
            (126,'1670 TAMARIND LN','1670','TAMARIND LN',NULL,'TESTVILLE','TX','12346',NULL,NULL),
            (127,'2300 SW 43RD ST','2300','SW 43RD ST',NULL,'TESTVILLE','TX','12347',NULL,NULL),
            (128,'9826 SILVERLEAF RD','9826','SILVERLEAF RD',NULL,'TESTVILLE','TX','12348',NULL,NULL),
            (129,'3108 BLUEJAY LANE','3108','BLUEJAY LANE',NULL,'TESTVILLE','TX','12349',NULL,NULL),
            (130,'338 SAINT ANTHONY DR','338','SAINT ANTHONY DR',NULL,'TESTVILLE','TX','12350',NULL,NULL),
            (131,'11223 CTY HWY K','11223','CTY HWY K',NULL,'TESTVILLE','TX','12351',NULL,NULL),
              (132,'12 TEST RD','12','TEST RD',NULL,'TESTVILLE','TX','12352',NULL,NULL),
              (133,'12516NEFENWICK ST','12516','NE FENWICK ST',NULL,'TESTVILLE','TX','12353',NULL,NULL),
              (134,'1301SEJUNIPER ST','1301','SE JUNIPER ST',NULL,'TESTVILLE','TX','12354',NULL,NULL),
              (135,'2300 SW 43RD ST','2300','SW 43RD ST','H1','TESTVILLE','TX','12355',NULL,NULL),
              (136,'2300 SW 43RD ST','2300','SW 43RD ST','A   68','TEST    VILLE','TX','12356',NULL,NULL),
              (137,'30 HOLLIS AVE','30','HOLLIS AVE','30','TESTVILLE','TX','12357',NULL,NULL),
              (138,'400 OLD SAINT ANTHONY DR','400','OLD SAINT ANTHONY DR',NULL,'TESTVILLE','TX','12358',NULL,NULL),
              (139,CONCAT('109       INTERNATIONAL  COMMERCE',CHAR(9),'CENTER',CHAR(10),'EAST ROAD'),
                  '109',CONCAT('INTERNATIONAL',CHAR(9),' COMMERCE    CENTER EAST ROAD'),NULL,
                  'TEST    VILLE','TX','12359',NULL,NULL),
              (140,'500 N SAINT ANTHONY DR','500','N SAINT ANTHONY DR',NULL,'TESTVILLE','TX','12360',NULL,NULL)
        ) v(RowID,Street,StreetNumber,StreetName,UnitValue,City,StateValue,ZIP,BillingStreet,BillingZIP);

        INSERT #Fixture_SrcA
        (record_key,property_street,property_unit,property_city,property_county,property_state,property_zip,
         mailing_street,mailing_city,mailing_state,mailing_zip)
        SELECT v.RecordKey,v.PropertyStreet,v.UnitValue,v.City,'TEST',v.StateValue,v.PropertyZIP,
               v.MailingStreet,v.City,v.StateValue,v.MailingZIP
        FROM (VALUES
            ('REGADDR-001','9100000010','526 N QUILL AVE',NULL,'LOS ANGELES','CA','90063','526 N QUILL AVE','90063'),
            ('REGADDR-002','9100000011','1008 WINSLOW CIRCLE',NULL,'CORDOVA','TN','37013',NULL,NULL),
            ('REGADDR-003','9100000012','1725 North Street',NULL,'TESTVILLE','TX','12361',NULL,NULL),
            ('REGADDR-004','9100000013','20154 NW 36TH CT',NULL,'TESTVILLE','TX','12362',NULL,NULL),
            ('REGADDR-005','9100000014','4932 80TH ROAD W',NULL,'TESTVILLE','TX','12345',NULL,NULL),
            ('REGADDR-006','9100000015','1660 TAMARIND LN',NULL,'TESTVILLE','TX','12346',NULL,NULL),
            ('REGADDR-007','9100000016','2300 SW 43RD ST','UNIT H-1','TESTVILLE','TX','12347',NULL,NULL),
            ('REGADDR-008','9100000017','9826 SILVER LEAF ROAD',NULL,'TESTVILLE','TX','12348',NULL,NULL),
            ('REGADDR-009','9100000018','3108 BLUE JAY LN',NULL,'TESTVILLE','TX','12349',NULL,NULL),
            ('REGADDR-010','9100000019','338 ST ANTHONY DRIVE',NULL,'TESTVILLE','TX','12350',NULL,NULL),
            ('REGADDR-011','9100000020','11223 COUNTY HIGHWAY K',NULL,'TESTVILLE','TX','12351',NULL,NULL),
              ('REGADDR-012','9100000021','12 TEST RD',NULL,'TESTVILLE','TX','12353',NULL,NULL),
              ('REGADDR-013','9100000022','12516 NE FENWICK STREET',NULL,'TESTVILLE','TX','12353',NULL,NULL),
              ('REGADDR-014','9100000023','1301 SE JUNIPER STREET',NULL,'TESTVILLE','TX','12354',NULL,NULL),
              ('REGADDR-015','9100000024','2300 SW 43RD ST','H-1','TESTVILLE','TX','12355',NULL,NULL),
              ('REGADDR-016','9100000025','2300 SW 43RD ST','A 68','TEST VILLE','TX','12356',NULL,NULL),
              ('REGADDR-017','9100000026','30 HOLLIS AVE','30-34','TESTVILLE','TX','12357',NULL,NULL),
              ('REGADDR-018','9100000027','400 OLD ST ANTHONY DR',NULL,'TESTVILLE','TX','12358',NULL,NULL),
              ('REGADDR-019','9100000028','500 NORTH ST ANTHONY DRIVE',NULL,'TESTVILLE','TX','12360',NULL,NULL),
              ('REGADDR-020','9100000029','109 INTERNATIONAL COMMERCE CENTER EAST ROAD',NULL,
                  'TEST VILLE','TX','12359',NULL,NULL)
        ) v(FixtureId,RecordKey,PropertyStreet,UnitValue,City,StateValue,PropertyZIP,MailingStreet,MailingZIP);

        UPDATE #Fixture_SrcA SET property_county=CONCAT('TEST',CHAR(9),' COUNTY') WHERE record_key='9100000029';
        UPDATE #Fixture_SrcB SET property_county=CONCAT('TEST','     COUNTY') WHERE record_key='9400000139';

        -- Both sources share contacts; SRC_A role-owned phones exercise Telephone Person paths.
        INSERT #Fixture_SrcA
            (record_key,home_phone,email,primary_first_name,primary_last_name,property_zip)
        SELECT CONVERT(varchar(14),9300000000+v.RowID),
            v.Phone,v.Email,CONCAT('A',v.RowID),'TRACE','60601'
        FROM (VALUES
            (201,'2027378801','frequency.high@example.org'),
            (202,'2027378801','frequency.high@example.org'),
            (203,'2027378802','frequency.quarantine@example.org'),
            (204,'2027378802','frequency.quarantine@example.org'),
            (205,'2027378803','frequency.eligible@example.org')
        ) v(RowID,Phone,Email);
        INSERT #Fixture_SrcB
            (record_key,phone_1,primary_email,primary_first_name,primary_last_name,property_zip,primary_birth_date)
        SELECT CONVERT(varchar(14),9500000000+v.RowID),v.Phone,v.Email,
            CONCAT('B',v.RowID),'TRACE','60601',v.DOB
        FROM (VALUES
            (201,'2027378801','frequency.high@example.org',CONVERT(date,'1991-01-01')),
            (203,'2027378802','frequency.quarantine@example.org',CONVERT(date,'1992-01-01')),
            (204,'2027378802','frequency.quarantine@example.org',CONVERT(date,'1992-01-01')),
            (205,'2027378803','frequency.eligible@example.org',CONVERT(date,'1993-01-01'))
        ) v(RowID,Phone,Email,DOB);

        -- SRC_A DOB candidates; 9100000009 has two PRIMARY candidates with different dates (ambiguous DOB).
        INSERT #Fixture_SrcA_DOB(record_key,person_role,birth_date) VALUES
            ('9100000001','PRIMARY','1980-01-01'),('9100000001','CO_BORROWER','1982-02-02'),
            ('9100000002','PRIMARY','1965-01-01'),('9100000002','CO_BORROWER','1965-01-01'),
            ('9100000003','PRIMARY','1960-05-05'),
            ('9100000009','PRIMARY','1950-01-01'),('9100000009','PRIMARY','1951-01-01'),
            ('9300000201','PRIMARY','1991-01-01'),('9300000202','PRIMARY','1991-01-01'),
            ('9300000203','PRIMARY','1992-01-01'),('9300000204','PRIMARY','1992-01-01'),
            ('9300000205','PRIMARY','1993-01-01');

        -- SRC_B record 9100000005 reuses the digits of SRC_A record 9100000005 under a different IdentifierType.
        INSERT #Fixture_SrcB(record_key) VALUES('9100000005');

        /* Fixture mapping: the same contract a partner mapping script fills, under the #ERFIX_ prefix. */
        CREATE TABLE #ERFIX_Source_Record
        (SourceSystem varchar(8) NOT NULL,SourceTable varchar(64) NOT NULL,RecordKey varchar(64) NOT NULL);
        CREATE TABLE #ERFIX_Element_Input
        (SourceSystem varchar(8) NOT NULL,RecordKey varchar(64) NOT NULL,EntityType varchar(16) NOT NULL,EntityRole varchar(24) NOT NULL,
         PersonRole varchar(16) NOT NULL,SourceColumn sysname NOT NULL,RawValue varchar(93) NULL,IdentifierType varchar(40) NULL);
        CREATE TABLE #ERFIX_Address_Input
        (SourceSystem varchar(8) NOT NULL,RecordKey varchar(64) NOT NULL,AddressRole varchar(16) NOT NULL,SourceColumn sysname NOT NULL,
         RawStreetLine varchar(512) NULL,RawStreetNumber varchar(128) NULL,RawStreetText varchar(512) NULL,RawUnit varchar(256) NULL,
         RawCity varchar(256) NULL,RawCounty varchar(256) NULL,RawCountyCode varchar(64) NULL,RawState varchar(64) NULL,RawZIP varchar(32) NULL);
        CREATE TABLE #ERFIX_Person_Input
        (SourceSystem varchar(8) NOT NULL,RecordKey varchar(64) NOT NULL,PersonRole varchar(16) NOT NULL,
         SSNRaw varchar(16) NULL,SSNSourceColumn sysname NULL,FirstNameRaw varchar(48) NULL,FirstNameSourceColumn sysname NULL,
         LastNameRaw varchar(63) NULL,LastNameSourceColumn sysname NULL,PropertyZIPRaw varchar(14) NULL,PropertyZIPSourceColumn sysname NULL);
        CREATE TABLE #ERFIX_Person_DOB_Input
        (SourceSystem varchar(8) NOT NULL,RecordKey varchar(64) NOT NULL,PersonRole varchar(16) NOT NULL,SourceColumn sysname NOT NULL,
         RawDOBValue varchar(64) NULL,CandidateDOB date NULL);

        INSERT #ERFIX_Source_Record(SourceSystem,SourceTable,RecordKey)
        SELECT 'SRC_A','FIXTURE_SRC_A',record_key FROM #Fixture_SrcA
        UNION ALL
        SELECT 'SRC_B','FIXTURE_SRC_B',record_key FROM #Fixture_SrcB;

        INSERT #ERFIX_Element_Input(SourceSystem,RecordKey,EntityType,EntityRole,PersonRole,SourceColumn,RawValue,IdentifierType)
        SELECT 'SRC_A',a.record_key,v.EntityType,v.EntityRole,v.PersonRole,v.SourceColumn,v.RawValue,v.IdentifierType
        FROM #Fixture_SrcA a
        CROSS APPLY (VALUES
            ('DOCUMENT','CURRENT','NOT_APPLICABLE','record_key',CONVERT(varchar(93),a.record_key),'SRC_A_RECORD'),
            ('DOCUMENT','PRIOR','NOT_APPLICABLE','prior_record_key',CONVERT(varchar(93),a.prior_record_key),'SRC_B_RECORD'),
            ('TELEPHONE','PRIMARY_HOME','PRIMARY','home_phone',CONVERT(varchar(93),a.home_phone),NULL),
            ('TELEPHONE','PRIMARY_MOBILE','PRIMARY','mobile_phone',CONVERT(varchar(93),a.mobile_phone),NULL),
            ('TELEPHONE','CO_BORROWER_MOBILE','CO_BORROWER','co_mobile_phone',CONVERT(varchar(93),a.co_mobile_phone),NULL),
            ('TELEPHONE','CO_BORROWER_HOME','CO_BORROWER','co_home_phone',CONVERT(varchar(93),a.co_home_phone),NULL),
            ('EMAIL','PRIMARY','PRIMARY','email',CONVERT(varchar(93),a.email),NULL)
        ) v(EntityType,EntityRole,PersonRole,SourceColumn,RawValue,IdentifierType)
        UNION ALL
        SELECT 'SRC_B',b.record_key,v.EntityType,v.EntityRole,v.PersonRole,v.SourceColumn,v.RawValue,v.IdentifierType
        FROM #Fixture_SrcB b
        CROSS APPLY (VALUES
            ('DOCUMENT','CURRENT','NOT_APPLICABLE','record_key',CONVERT(varchar(93),b.record_key),'SRC_B_RECORD'),
            ('TELEPHONE','UNKNOWN_1','UNKNOWN','phone_1',CONVERT(varchar(93),b.phone_1),NULL),
            ('TELEPHONE','UNKNOWN_2','UNKNOWN','phone_2',CONVERT(varchar(93),b.phone_2),NULL),
            ('EMAIL','PRIMARY','PRIMARY','primary_email',CONVERT(varchar(93),b.primary_email),NULL),
            ('EMAIL','CO_BORROWER','CO_BORROWER','co_email',CONVERT(varchar(93),b.co_email),NULL)
        ) v(EntityType,EntityRole,PersonRole,SourceColumn,RawValue,IdentifierType);

        INSERT #ERFIX_Address_Input(SourceSystem,RecordKey,AddressRole,SourceColumn,RawStreetLine,RawStreetNumber,RawStreetText,
                                    RawUnit,RawCity,RawCounty,RawCountyCode,RawState,RawZIP)
        SELECT 'SRC_A',a.record_key,'PROPERTY','property_street',a.property_street,NULL,NULL,a.property_unit,
               a.property_city,a.property_county,NULL,a.property_state,a.property_zip
        FROM #Fixture_SrcA a
        UNION ALL
        SELECT 'SRC_A',a.record_key,'MAILING','mailing_street',a.mailing_street,NULL,NULL,NULL,
               a.mailing_city,NULL,NULL,a.mailing_state,a.mailing_zip
        FROM #Fixture_SrcA a
        UNION ALL
        -- A structured street (number + name) completes the street line when the line itself is blank.
        SELECT 'SRC_B',b.record_key,'PROPERTY','property_street_line',
               CONVERT(varchar(512),COALESCE(NULLIF(LTRIM(RTRIM(b.property_street_line)),''),
                   CONCAT(NULLIF(LTRIM(RTRIM(b.property_street_number)),''),' ',NULLIF(LTRIM(RTRIM(b.property_street_name)),'')))),
               b.property_street_number,b.property_street_name,b.property_unit,b.property_city,b.property_county,
               b.property_county_code,b.property_state,b.property_zip
        FROM #Fixture_SrcB b
        UNION ALL
        SELECT 'SRC_B',b.record_key,'BILLING','billing_street',b.billing_street,NULL,NULL,NULL,
               b.billing_city,NULL,NULL,b.billing_state,b.billing_zip
        FROM #Fixture_SrcB b;

        INSERT #ERFIX_Person_Input(SourceSystem,RecordKey,PersonRole,SSNRaw,SSNSourceColumn,FirstNameRaw,FirstNameSourceColumn,
                                   LastNameRaw,LastNameSourceColumn,PropertyZIPRaw,PropertyZIPSourceColumn)
        SELECT 'SRC_A',a.record_key,p.PersonRole,p.SSNRaw,p.SSNColumn,p.FirstNameRaw,p.FirstNameColumn,p.LastNameRaw,p.LastNameColumn,
               a.property_zip,'property_zip'
        FROM #Fixture_SrcA a
        CROSS APPLY (VALUES
            ('PRIMARY',a.primary_ssn,'primary_ssn',a.primary_first_name,'primary_first_name',a.primary_last_name,'primary_last_name'),
            ('CO_BORROWER',a.co_ssn,'co_ssn',a.co_first_name,'co_first_name',a.co_last_name,'co_last_name')
        ) p(PersonRole,SSNRaw,SSNColumn,FirstNameRaw,FirstNameColumn,LastNameRaw,LastNameColumn)
        UNION ALL
        SELECT 'SRC_B',b.record_key,p.PersonRole,p.SSNRaw,p.SSNColumn,p.FirstNameRaw,p.FirstNameColumn,p.LastNameRaw,p.LastNameColumn,
               b.property_zip,'property_zip'
        FROM #Fixture_SrcB b
        CROSS APPLY (VALUES
            ('PRIMARY',b.primary_ssn,'primary_ssn',b.primary_first_name,'primary_first_name',b.primary_last_name,'primary_last_name'),
            ('CO_BORROWER',b.co_ssn,'co_ssn',b.co_first_name,'co_first_name',b.co_last_name,'co_last_name')
        ) p(PersonRole,SSNRaw,SSNColumn,FirstNameRaw,FirstNameColumn,LastNameRaw,LastNameColumn);

        INSERT #ERFIX_Person_DOB_Input(SourceSystem,RecordKey,PersonRole,SourceColumn,RawDOBValue,CandidateDOB)
        SELECT 'SRC_A',d.record_key,d.person_role,'birth_date',CONVERT(char(10),d.birth_date,23),d.birth_date
        FROM #Fixture_SrcA_DOB d
        UNION ALL
        SELECT 'SRC_B',b.record_key,p.PersonRole,p.SourceColumn,CONVERT(char(10),p.BirthDate,23),p.BirthDate
        FROM #Fixture_SrcB b
        CROSS APPLY (VALUES('PRIMARY','primary_birth_date',b.primary_birth_date),('CO_BORROWER','co_birth_date',b.co_birth_date)) p(PersonRole,SourceColumn,BirthDate)
        WHERE p.BirthDate IS NOT NULL;
    END;

    INSERT #Schema_Discovery(CheckArea,ObjectName,ColumnName,Finding,Classification)
    SELECT 'INPUT_CONTRACT',@InputPrefix+c.TableSuffix,c.ColumnName,
           CASE WHEN OBJECT_ID(N'tempdb..'+@InputPrefix+c.TableSuffix) IS NULL
                     THEN N'Input table not found in this session; run the mapping script first in the same session.'
                WHEN sc.column_id IS NULL THEN N'Column not found.'
                ELSE CONCAT(N'Type ',TYPE_NAME(sc.user_type_id),N'(',sc.max_length,N'), nullable=',sc.is_nullable) END,
           CASE WHEN sc.column_id IS NULL THEN 'BLOCKING'
                WHEN c.MaxBytes IS NULL AND TYPE_NAME(sc.system_type_id) NOT IN ('date','datetime','datetime2','smalldatetime') THEN 'BLOCKING'
                WHEN c.MaxBytes IS NOT NULL AND TYPE_NAME(sc.system_type_id) NOT IN ('varchar','char','nvarchar','nchar') THEN 'BLOCKING'
                ELSE 'VERIFIED' END
    FROM @InputContract c
    LEFT JOIN tempdb.sys.columns sc ON sc.object_id=OBJECT_ID(N'tempdb..'+@InputPrefix+c.TableSuffix) AND sc.name=c.ColumnName;
    INSERT #Schema_Discovery(CheckArea,ObjectName,Finding,Classification)
    VALUES('PROFILING','All inputs','Null rates, distinct counts, and high-frequency values are not profiled in-run; profile inputs before the first PRODUCTION run. In-run frequency governance still applies.','WARNING');
    SELECT * FROM #Schema_Discovery ORDER BY CASE Classification WHEN 'BLOCKING' THEN 1 WHEN 'HIGH_RISK' THEN 2 WHEN 'WARNING' THEN 3 ELSE 4 END,CheckID;

    IF EXISTS(SELECT 1 FROM #Schema_Discovery WHERE Classification='BLOCKING')
        THROW 51037, 'Schema discovery found a BLOCKING finding; see #Schema_Discovery. No input rows were staged.', 1;

    -- Value checks run as dynamic SQL so the contract is verified before any statement binds to an input column.
    DECLARE @ContractSuffix sysname,@Sql nvarchar(max),@Condition nvarchar(max);
    DECLARE ContractTables CURSOR LOCAL FAST_FORWARD FOR SELECT DISTINCT TableSuffix FROM @InputContract;
    OPEN ContractTables;
    FETCH NEXT FROM ContractTables INTO @ContractSuffix;
    WHILE @@FETCH_STATUS=0
    BEGIN
        SET @Condition=STUFF((SELECT N' OR '+CASE WHEN c.MaxBytes IS NOT NULL THEN N'NULLIF(LTRIM(RTRIM('+QUOTENAME(c.ColumnName)+N')),'''') IS NULL'
                                                  ELSE QUOTENAME(c.ColumnName)+N' IS NULL' END
                              FROM @InputContract c WHERE c.TableSuffix=@ContractSuffix AND c.IsRequired=1
                              FOR XML PATH(''),TYPE).value('.','nvarchar(max)'),1,4,N'');
        IF @Condition IS NOT NULL
        BEGIN
            SET @Sql=CONVERT(nvarchar(max),N'')+N'IF EXISTS(SELECT 1 FROM '+@InputPrefix+@ContractSuffix+N' WHERE '+@Condition+N')
                THROW 51071, ''Input table '+@InputPrefix+@ContractSuffix+N' has a NULL or blank required column.'', 1;';
            EXEC sys.sp_executesql @Sql;
        END;
        SET @Condition=STUFF((SELECT N' OR DATALENGTH(CONVERT(varchar(max),'+QUOTENAME(c.ColumnName)+N'))>'+CONVERT(nvarchar(10),c.MaxBytes)
                              FROM @InputContract c WHERE c.TableSuffix=@ContractSuffix AND c.MaxBytes IS NOT NULL
                              FOR XML PATH(''),TYPE).value('.','nvarchar(max)'),1,4,N'');
        SET @Sql=CONVERT(nvarchar(max),N'')+N'IF EXISTS(SELECT 1 FROM '+@InputPrefix+@ContractSuffix+N' WHERE '+@Condition+N')
            THROW 51072, ''Input table '+@InputPrefix+@ContractSuffix+N' has a value longer than its contract width; no value was truncated.'', 1;';
        EXEC sys.sp_executesql @Sql;
        SET @Condition=STUFF((SELECT N' OR CONVERT(nvarchar(max),'+QUOTENAME(c.ColumnName)+N') COLLATE Latin1_General_100_BIN2'
                                     +N'<>CONVERT(nvarchar(max),CONVERT(varchar(max),'+QUOTENAME(c.ColumnName)+N')) COLLATE Latin1_General_100_BIN2'
                              FROM @InputContract c WHERE c.TableSuffix=@ContractSuffix AND c.MaxBytes IS NOT NULL
                              FOR XML PATH(''),TYPE).value('.','nvarchar(max)'),1,4,N'');
        SET @Sql=CONVERT(nvarchar(max),N'')+N'IF EXISTS(SELECT 1 FROM '+@InputPrefix+@ContractSuffix+N' WHERE '+@Condition+N')
            THROW 51043, ''Input table '+@InputPrefix+@ContractSuffix+N' holds characters that varchar staging cannot store without loss; no value was converted.'', 1;';
        EXEC sys.sp_executesql @Sql;
        FETCH NEXT FROM ContractTables INTO @ContractSuffix;
    END;
    CLOSE ContractTables;
    DEALLOCATE ContractTables;
    SET @PhaseEnd=SYSDATETIME();
    INSERT #Entity_Resolution_Performance(PhaseName,StartTime,EndTime,ElapsedMinutes,RowsProcessed)
    VALUES(@PhaseName,@PhaseStart,@PhaseEnd,(DATEDIFF_BIG(MILLISECOND,@PhaseStart,@PhaseEnd) / 60000.0),(SELECT COUNT_BIG(*) FROM #Schema_Discovery));

    SET @PhaseName = 'Input staging'; SET @PhaseStart = SYSDATETIME();
    RAISERROR('Phase 1: staging the input contract into local working tables.',0,1) WITH NOWAIT;
    -- SourceSystem is upper-cased and keys are trimmed once here; every later join uses the staged values.
    CREATE TABLE #Stage_Source_Record
    (
        SourceSystem varchar(8) NOT NULL,
        SourceTable varchar(64) NOT NULL,
        SourceRowID bigint NOT NULL,
        RecordKey varchar(64) NOT NULL
    );
    SET @Sql=CONVERT(nvarchar(max),N'')+N'INSERT #Stage_Source_Record(SourceSystem,SourceTable,SourceRowID,RecordKey)
        SELECT s.SourceSystem,s.SourceTable,CONVERT(bigint,ROW_NUMBER() OVER(PARTITION BY s.SourceSystem ORDER BY s.RecordKey)),s.RecordKey
        FROM
        (
            SELECT UPPER(LTRIM(RTRIM(CONVERT(varchar(8),x.SourceSystem)))) AS SourceSystem,
                   CONVERT(varchar(64),x.SourceTable) AS SourceTable,
                   LTRIM(RTRIM(CONVERT(varchar(64),x.RecordKey))) AS RecordKey
            FROM '+@InputPrefix+N'Source_Record x
        ) s;';
    EXEC sys.sp_executesql @Sql;
    IF EXISTS(SELECT 1 FROM #Stage_Source_Record WHERE SourceSystem NOT IN ('SRC_A','SRC_B'))
        THROW 51070, 'SourceSystem must be SRC_A or SRC_B in every input table.', 1;
    IF EXISTS(SELECT 1 FROM #Stage_Source_Record GROUP BY SourceSystem,RecordKey HAVING COUNT_BIG(*)>1)
        THROW 51005, 'RecordKey is not unique within its SourceSystem; SourceRowID cannot be deterministically attached.', 1;
    IF NOT EXISTS(SELECT 1 FROM #Stage_Source_Record WHERE SourceSystem='SRC_A') OR NOT EXISTS(SELECT 1 FROM #Stage_Source_Record WHERE SourceSystem='SRC_B')
        THROW 51047, 'SRC_A and SRC_B must each supply at least one source record; no entity IDs were produced.', 1;
    -- Population-share limits classify most values of a small input as frequent; quarantine stops then point to the switch.
    SET @InputRecordCount=(SELECT COUNT_BIG(*) FROM #Stage_Source_Record);
    IF @RunMode='PRODUCTION' AND @ApplyPopulationPercentageLimits=1 AND @InputRecordCount<100000
        SET @SmallInputHint=CONCAT(N'This input has only ',@InputRecordCount,N' records, and population-share limits assume large inputs: ',
            N'set ApplyPopulationPercentageLimits to 0 in the settings file and run again.');
    CREATE UNIQUE CLUSTERED INDEX CX_Stage_Source_Record ON #Stage_Source_Record(SourceSystem,SourceRowID);
    CREATE UNIQUE NONCLUSTERED INDEX UX_Stage_Source_Record_Key ON #Stage_Source_Record(SourceSystem,RecordKey) INCLUDE(SourceTable);

    CREATE TABLE #Stage_Element
    (
        SourceSystem varchar(8) NOT NULL,
        SourceTable varchar(64) NOT NULL,
        SourceRowID bigint NOT NULL,
        RecordKey varchar(64) NOT NULL,
        EntityType varchar(16) NOT NULL,
        EntityRole varchar(24) NOT NULL,
        PersonRole varchar(16) NOT NULL,
        SourceColumn sysname NOT NULL,
        RawValue varchar(93) NULL,
        IdentifierType varchar(40) NULL
    );
    CREATE TABLE #Stage_Address
    (
        SourceSystem varchar(8) NOT NULL,
        SourceRowID bigint NOT NULL,
        RecordKey varchar(64) NOT NULL,
        AddressRole varchar(16) NOT NULL,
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
    CREATE TABLE #Stage_Person
    (
        SourceSystem varchar(8) NOT NULL,
        SourceRowID bigint NOT NULL,
        RecordKey varchar(64) NOT NULL,
        PersonRole varchar(16) NOT NULL,
        SSNRaw varchar(16) NULL,
        SSNSourceColumn sysname NULL,
        FirstNameRaw varchar(48) NULL,
        FirstNameSourceColumn sysname NULL,
        LastNameRaw varchar(63) NULL,
        LastNameSourceColumn sysname NULL,
        PropertyZIPRaw varchar(14) NULL,
        PropertyZIPSourceColumn sysname NULL
    );
    CREATE TABLE #Stage_Person_DOB
    (
        SourceSystem varchar(8) NOT NULL,
        SourceRowID bigint NOT NULL,
        RecordKey varchar(64) NOT NULL,
        PersonRole varchar(16) NOT NULL,
        SourceColumn sysname NOT NULL,
        RawDOBValue varchar(64) NULL,
        CandidateDOB date NULL
    );
    SET @Sql=CONVERT(nvarchar(max),N'')+N'
        IF EXISTS(SELECT 1 FROM '+@InputPrefix+N'Element_Input x WHERE NOT EXISTS(SELECT 1 FROM #Stage_Source_Record r
                  WHERE r.SourceSystem=UPPER(LTRIM(RTRIM(CONVERT(varchar(8),x.SourceSystem)))) AND r.RecordKey=LTRIM(RTRIM(CONVERT(varchar(64),x.RecordKey)))))
           OR EXISTS(SELECT 1 FROM '+@InputPrefix+N'Address_Input x WHERE NOT EXISTS(SELECT 1 FROM #Stage_Source_Record r
                  WHERE r.SourceSystem=UPPER(LTRIM(RTRIM(CONVERT(varchar(8),x.SourceSystem)))) AND r.RecordKey=LTRIM(RTRIM(CONVERT(varchar(64),x.RecordKey)))))
           OR EXISTS(SELECT 1 FROM '+@InputPrefix+N'Person_Input x WHERE NOT EXISTS(SELECT 1 FROM #Stage_Source_Record r
                  WHERE r.SourceSystem=UPPER(LTRIM(RTRIM(CONVERT(varchar(8),x.SourceSystem)))) AND r.RecordKey=LTRIM(RTRIM(CONVERT(varchar(64),x.RecordKey)))))
           OR EXISTS(SELECT 1 FROM '+@InputPrefix+N'Person_DOB_Input x WHERE NOT EXISTS(SELECT 1 FROM #Stage_Source_Record r
                  WHERE r.SourceSystem=UPPER(LTRIM(RTRIM(CONVERT(varchar(8),x.SourceSystem)))) AND r.RecordKey=LTRIM(RTRIM(CONVERT(varchar(64),x.RecordKey)))))
            THROW 51073, ''An input row references a SourceSystem and RecordKey that are not in the Source_Record input.'', 1;
        INSERT #Stage_Element(SourceSystem,SourceTable,SourceRowID,RecordKey,EntityType,EntityRole,PersonRole,SourceColumn,RawValue,IdentifierType)
        SELECT r.SourceSystem,r.SourceTable,r.SourceRowID,r.RecordKey,UPPER(LTRIM(RTRIM(CONVERT(varchar(16),x.EntityType)))),
               CONVERT(varchar(24),x.EntityRole),UPPER(LTRIM(RTRIM(CONVERT(varchar(16),x.PersonRole)))),CONVERT(sysname,x.SourceColumn),
               CONVERT(varchar(93),x.RawValue),NULLIF(UPPER(LTRIM(RTRIM(CONVERT(varchar(40),x.IdentifierType)))),'''')
        FROM '+@InputPrefix+N'Element_Input x
        JOIN #Stage_Source_Record r ON r.SourceSystem=UPPER(LTRIM(RTRIM(CONVERT(varchar(8),x.SourceSystem)))) AND r.RecordKey=LTRIM(RTRIM(CONVERT(varchar(64),x.RecordKey)));
        INSERT #Stage_Address(SourceSystem,SourceRowID,RecordKey,AddressRole,SourceColumn,RawStreetLine,RawStreetNumber,RawStreetText,
                              RawUnit,RawCity,RawCounty,RawCountyCode,RawState,RawZIP)
        SELECT r.SourceSystem,r.SourceRowID,r.RecordKey,UPPER(LTRIM(RTRIM(CONVERT(varchar(16),x.AddressRole)))),CONVERT(sysname,x.SourceColumn),
               CONVERT(varchar(512),x.RawStreetLine),CONVERT(varchar(128),x.RawStreetNumber),CONVERT(varchar(512),x.RawStreetText),
               CONVERT(varchar(256),x.RawUnit),CONVERT(varchar(256),x.RawCity),CONVERT(varchar(256),x.RawCounty),
               CONVERT(varchar(64),x.RawCountyCode),CONVERT(varchar(64),x.RawState),CONVERT(varchar(32),x.RawZIP)
        FROM '+@InputPrefix+N'Address_Input x
        JOIN #Stage_Source_Record r ON r.SourceSystem=UPPER(LTRIM(RTRIM(CONVERT(varchar(8),x.SourceSystem)))) AND r.RecordKey=LTRIM(RTRIM(CONVERT(varchar(64),x.RecordKey)));
        INSERT #Stage_Person(SourceSystem,SourceRowID,RecordKey,PersonRole,SSNRaw,SSNSourceColumn,FirstNameRaw,FirstNameSourceColumn,
                             LastNameRaw,LastNameSourceColumn,PropertyZIPRaw,PropertyZIPSourceColumn)
        SELECT r.SourceSystem,r.SourceRowID,r.RecordKey,UPPER(LTRIM(RTRIM(CONVERT(varchar(16),x.PersonRole)))),
               CONVERT(varchar(16),x.SSNRaw),CONVERT(sysname,x.SSNSourceColumn),CONVERT(varchar(48),x.FirstNameRaw),CONVERT(sysname,x.FirstNameSourceColumn),
               CONVERT(varchar(63),x.LastNameRaw),CONVERT(sysname,x.LastNameSourceColumn),CONVERT(varchar(14),x.PropertyZIPRaw),CONVERT(sysname,x.PropertyZIPSourceColumn)
        FROM '+@InputPrefix+N'Person_Input x
        JOIN #Stage_Source_Record r ON r.SourceSystem=UPPER(LTRIM(RTRIM(CONVERT(varchar(8),x.SourceSystem)))) AND r.RecordKey=LTRIM(RTRIM(CONVERT(varchar(64),x.RecordKey)));
        INSERT #Stage_Person_DOB(SourceSystem,SourceRowID,RecordKey,PersonRole,SourceColumn,RawDOBValue,CandidateDOB)
        SELECT r.SourceSystem,r.SourceRowID,r.RecordKey,UPPER(LTRIM(RTRIM(CONVERT(varchar(16),x.PersonRole)))),CONVERT(sysname,x.SourceColumn),
               CONVERT(varchar(64),x.RawDOBValue),CONVERT(date,x.CandidateDOB)
        FROM '+@InputPrefix+N'Person_DOB_Input x
        JOIN #Stage_Source_Record r ON r.SourceSystem=UPPER(LTRIM(RTRIM(CONVERT(varchar(8),x.SourceSystem)))) AND r.RecordKey=LTRIM(RTRIM(CONVERT(varchar(64),x.RecordKey)));';
    EXEC sys.sp_executesql @Sql;

    IF EXISTS(SELECT 1 FROM #Stage_Element WHERE EntityType NOT IN ('DOCUMENT','TELEPHONE','EMAIL'))
        THROW 51074, 'Element_Input.EntityType must be DOCUMENT, TELEPHONE, or EMAIL.', 1;
    IF EXISTS(SELECT 1 FROM #Stage_Element WHERE EntityType='DOCUMENT' AND (IdentifierType IS NULL OR IdentifierType LIKE '%[^A-Z0-9_]%'))
        THROW 51075, 'Every DOCUMENT row needs an IdentifierType of letters, digits, and underscores that names its numbering series.', 1;
    IF EXISTS(SELECT 1 FROM #Stage_Element WHERE EntityType='DOCUMENT' AND DATALENGTH(RawValue)>52)
        THROW 51076, 'A DOCUMENT value exceeds 52 characters; the IdentifierType-scoped value would not fit the normalized width.', 1;
    IF EXISTS(SELECT 1 FROM #Stage_Element WHERE PersonRole NOT IN ('PRIMARY','CO_BORROWER','UNKNOWN','NOT_APPLICABLE'))
       OR EXISTS(SELECT 1 FROM #Stage_Person WHERE PersonRole NOT IN ('PRIMARY','CO_BORROWER'))
       OR EXISTS(SELECT 1 FROM #Stage_Person_DOB WHERE PersonRole NOT IN ('PRIMARY','CO_BORROWER'))
        THROW 51077, 'PersonRole must be PRIMARY or CO_BORROWER; Element_Input also accepts UNKNOWN and NOT_APPLICABLE.', 1;
    IF EXISTS(SELECT 1 FROM #Stage_Address WHERE AddressRole NOT IN ('PROPERTY','MAILING','BILLING'))
        THROW 51078, 'Address_Input.AddressRole must be PROPERTY, MAILING, or BILLING.', 1;
    IF EXISTS(SELECT 1 FROM #Stage_Person GROUP BY SourceSystem,SourceRowID,PersonRole HAVING COUNT_BIG(*)>1)
        THROW 51079, 'Person_Input has more than one row for a SourceSystem, RecordKey, and PersonRole.', 1;
    IF EXISTS(SELECT 1 FROM #Stage_Address GROUP BY SourceSystem,SourceRowID,AddressRole HAVING COUNT_BIG(*)>1)
        THROW 51080, 'Address_Input has more than one row for a SourceSystem, RecordKey, and AddressRole.', 1;
    CREATE CLUSTERED INDEX CX_Stage_Element ON #Stage_Element(SourceSystem,SourceRowID);
    CREATE UNIQUE CLUSTERED INDEX CX_Stage_Address ON #Stage_Address(SourceSystem,SourceRowID,AddressRole);
    CREATE UNIQUE CLUSTERED INDEX CX_Stage_Person ON #Stage_Person(SourceSystem,SourceRowID,PersonRole);
    CREATE CLUSTERED INDEX CX_Stage_Person_DOB ON #Stage_Person_DOB(SourceSystem,SourceRowID,PersonRole);

    INSERT #Entity_Resolution_Stage_Performance
    (RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
    VALUES(@RunID,'SOURCE_SRC_A_ROWS',SYSDATETIME(),SYSDATETIME(),0,(SELECT COUNT_BIG(*) FROM #Stage_Source_Record WHERE SourceSystem='SRC_A'),'COMPLETED'),
        (@RunID,'SOURCE_SRC_B_ROWS',SYSDATETIME(),SYSDATETIME(),0,(SELECT COUNT_BIG(*) FROM #Stage_Source_Record WHERE SourceSystem='SRC_B'),'COMPLETED'),
        (@RunID,'LAST_STATE_INPUTS_STAGED',SYSDATETIME(),SYSDATETIME(),0,NULL,'COMPLETED');
    SET @Rows = (SELECT COUNT_BIG(*) FROM #Stage_Source_Record);
    INSERT #Entity_Resolution_Performance
    (PhaseName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,ObservationNodeCount)
    VALUES (@PhaseName,@PhaseStart,SYSDATETIME(),(DATEDIFF_BIG(MILLISECOND,@PhaseStart,SYSDATETIME()) / 60000.0),@Rows,@Rows);

    RAISERROR('Phase 1: normalizing document, telephone, and email observations.',0,1) WITH NOWAIT;
    SET @PhaseName = 'Deterministic value normalization (Document, Telephone, Email)'; SET @PhaseStart = SYSDATETIME();
    CREATE TABLE #Keys_Value
    (
        SourceSystem varchar(8) NOT NULL,
        SourceTable varchar(64) NOT NULL,
        SourceRowID bigint NOT NULL,
        RecordKey varchar(64) NULL,
        EntityType varchar(16) NOT NULL,
        EntityRole varchar(24) NOT NULL,
        PersonRole varchar(16) NOT NULL,
        SourceColumn sysname NOT NULL,
        IdentifierType varchar(40) NULL,
        RawValue varchar(93) NULL,
        CandidateNormalizedValue varchar(93) NULL,
        CandidateNormalizedValueHash binary(32) NULL,
        NormalizedValue varchar(93) NULL,
        NormalizedValueHash binary(32) NULL,
        DataQualityStatus varchar(32) NOT NULL,
        MatchEligibility bit NOT NULL,
        MatchReason varchar(64) NOT NULL
    );

    INSERT #Keys_Value
    (
        SourceSystem,SourceTable,SourceRowID,RecordKey,EntityType,EntityRole,PersonRole,
        SourceColumn,IdentifierType,RawValue,CandidateNormalizedValue,CandidateNormalizedValueHash,
        NormalizedValue,NormalizedValueHash,DataQualityStatus,MatchEligibility,MatchReason
    )
    SELECT
        o.SourceSystem,o.SourceTable,o.SourceRowID,o.RecordKey,o.EntityType,o.EntityRole,o.PersonRole,
        o.SourceColumn,o.IdentifierType,o.RawValue,n0.NormalizedValue,
        CASE WHEN n0.NormalizedValue IS NOT NULL THEN HASHBYTES('SHA2_256',CONVERT(varbinary(4000),n0.NormalizedValue)) END,
        n.NormalizedValue,
        CASE WHEN n.NormalizedValue IS NOT NULL THEN HASHBYTES('SHA2_256',CONVERT(varbinary(4000),n.NormalizedValue)) END,
        CASE WHEN n.NormalizedValue IS NULL THEN 'INVALID' ELSE 'VALID' END,
        CONVERT(bit,CASE WHEN n.NormalizedValue IS NULL THEN 0 ELSE 1 END),
        CASE WHEN n.NormalizedValue IS NULL THEN 'INVALID_OR_PLACEHOLDER' ELSE 'NORMALIZED_EXACT_VALUE' END
    FROM
    (
        SELECT e.SourceSystem,e.SourceTable,e.SourceRowID,e.RecordKey AS RecordKey,
               e.EntityType,e.EntityRole,e.PersonRole,e.SourceColumn,e.RawValue,e.IdentifierType
        FROM #Stage_Element e
    ) o
    CROSS APPLY (VALUES (UPPER(LTRIM(RTRIM(o.RawValue)))) ) t(TrimmedValue)

    CROSS APPLY
    (
        VALUES
        (
            REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(
                t.TrimmedValue,
                ' ',''),
                '-',''),
                '(',''),
                ')',''),
                '.',''),
                '+',''),
                '/',''),
                CHAR(9),''),
                CHAR(13),'')
        )
    ) phone(CleanPhone)

    -- Telephone extensions are not stripped or matched; extension-bearing values fail the 10/11-digit canonical length check.
    CROSS APPLY (VALUES
    (
        CASE
            WHEN o.EntityType = 'DOCUMENT' THEN NULLIF(REPLACE(REPLACE(t.TrimmedValue,'-',''),' ',''),'')
            WHEN o.EntityType = 'EMAIL' THEN LOWER(NULLIF(t.TrimmedValue,''))
            WHEN o.EntityType = 'TELEPHONE' THEN
                CASE
                    WHEN LEN(phone.CleanPhone) = 10
                        THEN phone.CleanPhone
                    WHEN LEN(phone.CleanPhone) = 11
                     AND LEFT(phone.CleanPhone,1) = '1'
                        THEN RIGHT(phone.CleanPhone,10)
                END
        END
    )) n0(NormalizedValue)
    CROSS APPLY (VALUES
    (
        CASE
            WHEN n0.NormalizedValue IS NULL THEN NULL
            WHEN o.EntityType = 'DOCUMENT'
             AND n0.NormalizedValue NOT LIKE '%[^0-9]%'
             AND REPLACE(n0.NormalizedValue,'0','') <> ''
             AND NOT EXISTS (SELECT 1 FROM @ValuePolicy p WHERE p.PolicyDomain='DOCUMENT_PLACEHOLDER'
                             AND ((p.MatchType='EXACT' AND n0.NormalizedValue=p.PolicyValue) OR (p.MatchType='LIKE' AND n0.NormalizedValue LIKE p.PolicyValue)))
                -- A Document matches only within its IdentifierType: the type is part of the normalized value.
                THEN CONCAT(o.IdentifierType,'|',n0.NormalizedValue)

            WHEN o.EntityType = 'TELEPHONE'
            AND n0.NormalizedValue NOT LIKE '%[^0-9]%'
            AND LEFT(n0.NormalizedValue,1) BETWEEN '2' AND '9'
            AND SUBSTRING(n0.NormalizedValue,4,1) BETWEEN '2' AND '9'
            AND NOT EXISTS (SELECT 1 FROM @ValuePolicy p WHERE p.PolicyDomain='TELEPHONE_PLACEHOLDER'
                            AND ((p.MatchType='EXACT' AND n0.NormalizedValue=p.PolicyValue) OR (p.MatchType='LIKE' AND n0.NormalizedValue LIKE p.PolicyValue)))
                THEN n0.NormalizedValue

            WHEN o.EntityType = 'EMAIL'
            AND LEN(n0.NormalizedValue) BETWEEN @Email_MinimumLength AND @Email_MaximumLength
            AND n0.NormalizedValue NOT LIKE '% %'
            AND LEN(n0.NormalizedValue) - LEN(REPLACE(n0.NormalizedValue,'@','')) = 1
            AND CHARINDEX('.',n0.NormalizedValue,CHARINDEX('@',n0.NormalizedValue)+2) > 0
            AND RIGHT(n0.NormalizedValue,1) <> '.'
            AND NOT EXISTS (SELECT 1 FROM @ValuePolicy p WHERE p.PolicyDomain='EMAIL_PLACEHOLDER'
                            AND ((p.MatchType='EXACT' AND n0.NormalizedValue=p.PolicyValue) OR (p.MatchType='LIKE' AND n0.NormalizedValue LIKE p.PolicyValue)))
                THEN n0.NormalizedValue

        END
    )) n(NormalizedValue);

    IF EXISTS (SELECT 1 FROM #Keys_Value WHERE EntityType='DOCUMENT' AND NormalizedValue IS NOT NULL AND NormalizedValue NOT LIKE '%[0-9]%')
        THROW 51008, 'Document validation admitted a nonnumeric value.', 1;

    SELECT *
    INTO #Match_Eligible_Keys_Value
    FROM #Keys_Value
    WHERE EntityType='DOCUMENT' AND MatchEligibility=1;

    SELECT
        EntityType,NormalizedValue,
        CONVERT(bigint,DENSE_RANK() OVER (PARTITION BY EntityType ORDER BY NormalizedValue)) AS EntityID,
        -- SHA2_256 is always 32 bytes; the explicit width keeps index keys within SQL Server's key-length limits.
        CONVERT(varbinary(32),HASHBYTES('SHA2_256',CONVERT(varbinary(4000),NormalizedValue))) AS NormalizedValueHash
    INTO #Entities_Value
    FROM
    (
        SELECT EntityType,NormalizedValue
        FROM #Match_Eligible_Keys_Value
        WHERE MatchEligibility=1
        GROUP BY EntityType,NormalizedValue
    ) d;
    CREATE CLUSTERED INDEX CX_Entities_Value_Hash ON #Entities_Value(EntityType,NormalizedValueHash);
    CREATE UNIQUE NONCLUSTERED INDEX UX_Entities_Value_ID ON #Entities_Value(EntityType,EntityID);

    SET @Rows = (SELECT COUNT_BIG(*) FROM #Keys_Value WHERE MatchEligibility=1);
        INSERT #Entity_Resolution_Performance
        (PhaseName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,ObservationNodeCount,CompoundCount)
        VALUES (@PhaseName,@PhaseStart,SYSDATETIME(),(DATEDIFF_BIG(MILLISECOND,@PhaseStart,SYSDATETIME()) / 60000.0),
            (SELECT COUNT_BIG(*) FROM #Keys_Value),@Rows,(SELECT COUNT_BIG(*) FROM #Entities_Value));

    RAISERROR('Phase 1: constructing normalized source-to-entity bridges.',0,1) WITH NOWAIT;
    SET @PhaseName='Entity bridge construction';
    SET @BridgeFirstStart=SYSDATETIME(); SET @BridgeSegmentStart=@BridgeFirstStart;
    CREATE TABLE #SrcA_Entity_Bridge
    (
        SourceSystem varchar(8) NOT NULL,
        SourceTable varchar(64) NOT NULL,
        SourceRowID bigint NOT NULL,
        RecordKey varchar(64) NULL,
        EntityType varchar(16) NOT NULL,
        EntityRole varchar(24) NOT NULL,
        PersonRole varchar(16) NOT NULL,
        EntityID bigint NOT NULL,
        SourceColumn sysname NOT NULL,
        NormalizedValueHash binary(32) NOT NULL,
        DataQualityStatus varchar(64) NOT NULL,
        MatchEligibility bit NOT NULL,
        MatchReason varchar(1000) NOT NULL,
        HasConflict bit NOT NULL DEFAULT(0),
        ConflictType varchar(1000) NULL
    );
    CREATE TABLE #SrcB_Entity_Bridge
    (
        SourceSystem varchar(8) NOT NULL,
        SourceTable varchar(64) NOT NULL,
        SourceRowID bigint NOT NULL,
        RecordKey varchar(64) NULL,
        EntityType varchar(16) NOT NULL,
        EntityRole varchar(24) NOT NULL,
        PersonRole varchar(16) NOT NULL,
        EntityID bigint NOT NULL,
        SourceColumn sysname NOT NULL,
        NormalizedValueHash binary(32) NOT NULL,
        DataQualityStatus varchar(64) NOT NULL,
        MatchEligibility bit NOT NULL,
        MatchReason varchar(1000) NOT NULL,
        HasConflict bit NOT NULL DEFAULT(0),
        ConflictType varchar(1000) NULL
    );

    INSERT #SrcA_Entity_Bridge
    (
        SourceSystem,SourceTable,SourceRowID,RecordKey,EntityType,EntityRole,PersonRole,EntityID,
        SourceColumn,NormalizedValueHash,DataQualityStatus,MatchEligibility,MatchReason
    )
    SELECT k.SourceSystem,k.SourceTable,k.SourceRowID,k.RecordKey,k.EntityType,k.EntityRole,k.PersonRole,
           e.EntityID,k.SourceColumn,k.NormalizedValueHash,k.DataQualityStatus,k.MatchEligibility,k.MatchReason
        FROM #Match_Eligible_Keys_Value k JOIN #Entities_Value e
            ON e.EntityType=k.EntityType
         AND e.NormalizedValueHash=k.NormalizedValueHash
         AND e.NormalizedValue=k.NormalizedValue
    WHERE k.SourceSystem='SRC_A';

    INSERT #SrcB_Entity_Bridge
    (
        SourceSystem,SourceTable,SourceRowID,RecordKey,EntityType,EntityRole,PersonRole,EntityID,
        SourceColumn,NormalizedValueHash,DataQualityStatus,MatchEligibility,MatchReason
    )
    SELECT k.SourceSystem,k.SourceTable,k.SourceRowID,k.RecordKey,k.EntityType,k.EntityRole,k.PersonRole,
           e.EntityID,k.SourceColumn,k.NormalizedValueHash,k.DataQualityStatus,k.MatchEligibility,k.MatchReason
        FROM #Match_Eligible_Keys_Value k JOIN #Entities_Value e
            ON e.EntityType=k.EntityType
         AND e.NormalizedValueHash=k.NormalizedValueHash
         AND e.NormalizedValue=k.NormalizedValue
    WHERE k.SourceSystem='SRC_B';

    /* Bridge indexes serve entity-to-source candidate joins and source-row/role lookups. */
    CREATE CLUSTERED INDEX CX_SrcA_Bridge_Entity ON #SrcA_Entity_Bridge(EntityType,EntityID,SourceRowID);
    CREATE NONCLUSTERED INDEX IX_SrcA_Bridge_Source ON #SrcA_Entity_Bridge(SourceRowID,EntityType,EntityRole,PersonRole,SourceColumn) INCLUDE(EntityID,NormalizedValueHash,HasConflict,ConflictType);
    CREATE CLUSTERED INDEX CX_SrcB_Bridge_Entity ON #SrcB_Entity_Bridge(EntityType,EntityID,SourceRowID);
    CREATE NONCLUSTERED INDEX IX_SrcB_Bridge_Source ON #SrcB_Entity_Bridge(SourceRowID,EntityType,EntityRole,PersonRole,SourceColumn) INCLUDE(EntityID,NormalizedValueHash,HasConflict,ConflictType);
    SET @BridgeLastEnd=SYSDATETIME();
    SET @BridgeElapsedMilliseconds+=DATEDIFF_BIG(MILLISECOND,@BridgeSegmentStart,@BridgeLastEnd);
    SET @BridgeRowsProcessed+=(SELECT COUNT_BIG(*) FROM #SrcA_Entity_Bridge)+(SELECT COUNT_BIG(*) FROM #SrcB_Entity_Bridge);

    SELECT EntityType,EntityID,COUNT_BIG(*) AS BridgeRowCount
    INTO #SrcA_Bridge_Counts
    FROM #SrcA_Entity_Bridge
    GROUP BY EntityType,EntityID;
    CREATE UNIQUE CLUSTERED INDEX CX_SrcA_Bridge_Counts ON #SrcA_Bridge_Counts(EntityType,EntityID);
    SELECT EntityType,EntityID,COUNT_BIG(*) AS BridgeRowCount
    INTO #SrcB_Bridge_Counts
    FROM #SrcB_Entity_Bridge
    GROUP BY EntityType,EntityID;
    CREATE UNIQUE CLUSTERED INDEX CX_SrcB_Bridge_Counts ON #SrcB_Bridge_Counts(EntityType,EntityID);
    SELECT SUM(CONVERT(decimal(38,0),r.BridgeRowCount)*s.BridgeRowCount) AS EstimatedEvidenceRows
    INTO #CandidatePairEstimate
    FROM #SrcA_Bridge_Counts r
    JOIN #SrcB_Bridge_Counts s ON s.EntityType=r.EntityType AND s.EntityID=r.EntityID;
    IF COALESCE((SELECT EstimatedEvidenceRows FROM #CandidatePairEstimate),0) > @MaximumCandidateEvidenceRows
    BEGIN
        INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,Detail)
        VALUES('CANDIDATE_FANOUT_LIMIT','HIGH',CONCAT('Estimated entity-evidence bridge rows exceeded configured maximum: ',CONVERT(varchar(40),(SELECT EstimatedEvidenceRows FROM #CandidatePairEstimate))));
        THROW 51016, 'Candidate evidence fan-out exceeds @MaximumCandidateEvidenceRows; no candidate expansion was attempted.', 1;
    END;

    IF EXISTS
    (
        SELECT SourceRowID,SourceColumn,COUNT_BIG(*) n FROM #SrcA_Entity_Bridge
        GROUP BY SourceRowID,SourceColumn HAVING COUNT_BIG(*)>1
    ) THROW 51009, 'SRC_A source-row/output-column mapping is not unique.', 1;
    IF EXISTS
    (
        SELECT SourceRowID,SourceColumn,COUNT_BIG(*) n FROM #SrcB_Entity_Bridge
        GROUP BY SourceRowID,SourceColumn HAVING COUNT_BIG(*)>1
    ) THROW 51010, 'SRC_B source-row/output-column mapping is not unique.', 1;


    RAISERROR('Phase 1: generating distinct shared-entity evidence and candidate pairs.',0,1) WITH NOWAIT;
    SET @EntityMatchFirstStart=SYSDATETIME(); SET @PhaseStart=@EntityMatchFirstStart;
    SELECT DISTINCT
        r.SourceRowID AS SrcA_SourceRowID,s.SourceRowID AS SrcB_SourceRowID,
        CONVERT(varchar(32),r.EntityType) AS EntityType,r.EntityID,r.EntityRole AS SrcA_EntityRole,s.EntityRole AS SrcB_EntityRole,
        r.PersonRole AS SrcA_PersonRole,s.PersonRole AS SrcB_PersonRole,
        CONVERT(varchar(512),CASE r.EntityType WHEN 'DOCUMENT' THEN 'SHARED_DOCUMENT_VALUE' WHEN 'TELEPHONE' THEN 'SHARED_TELEPHONE_VALUE' ELSE 'SHARED_EMAIL_VALUE' END) AS MatchReason,
        CONVERT(bit,0) AS HasConflict,CONVERT(varchar(1000),NULL) AS ConflictType,
        CONVERT(bit,0) AS HasPersonConflict,CONVERT(varchar(1000),NULL) AS PersonConflictTypes,
        CONVERT(bit,0) AS HasAddressConflict,CONVERT(varchar(1000),NULL) AS AddressConflictTypes,
        CONVERT(bit,0) AS HasHighFrequencyEvidence
    INTO #SrcA_SrcB_Entity_Matches
    FROM #SrcA_Entity_Bridge r
    JOIN #SrcB_Entity_Bridge s ON s.EntityType=r.EntityType AND s.EntityID=r.EntityID;
    CREATE CLUSTERED INDEX CX_SrcA_SrcB_Entity_Matches ON #SrcA_SrcB_Entity_Matches(SrcA_SourceRowID,SrcB_SourceRowID,EntityType,EntityID);
    SET @EntityMatchLastEnd=SYSDATETIME();
    SET @EntityMatchElapsedMilliseconds+=DATEDIFF_BIG(MILLISECOND,@EntityMatchFirstStart,@EntityMatchLastEnd);

    RAISERROR('Phase 2: building unified Property, Mailing, and Billing Address observations.',0,1) WITH NOWAIT;
    SET @PhaseName='Address observation staging'; SET @PhaseStart=SYSDATETIME();
    CREATE TABLE #Address_Raw
    (
        SourceSystem varchar(8) NOT NULL,
        SourceRowID bigint NOT NULL,
        RecordKey varchar(64) NULL,
        AddressRole varchar(16) NOT NULL,
        SourceColumn sysname NOT NULL,
        RawStreetLine varchar(512) NULL,
        RawStreetNumber varchar(128) NULL,
        RawStreetText varchar(512) NULL,
        RawUnit varchar(256) NULL,
        RawCity varchar(256) NULL,
        RawCounty varchar(256) NULL,
        RawCountyCode varchar(64) NULL,
        RawState varchar(64) NULL,
        RawZIP varchar(32) NULL,
        NormalizedStreetLine varchar(512) NULL,
        NormalizedStreetText varchar(512) NULL,
        NormalizedUnit varchar(256) NULL,
        NormalizedCity varchar(256) NULL,
        NormalizedCounty varchar(256) NULL
    );
    INSERT #Address_Raw
    (
        SourceSystem,SourceRowID,RecordKey,AddressRole,SourceColumn,RawStreetLine,RawStreetNumber,
        RawStreetText,RawUnit,RawCity,RawCounty,RawCountyCode,RawState,RawZIP
    )
    SELECT a.SourceSystem,a.SourceRowID,a.RecordKey,a.AddressRole,a.SourceColumn,a.RawStreetLine,a.RawStreetNumber,
           a.RawStreetText,a.RawUnit,a.RawCity,a.RawCounty,a.RawCountyCode,a.RawState,a.RawZIP
    FROM #Stage_Address a;

    UPDATE r SET
        NormalizedStreetLine=NULLIF(UPPER(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(r.RawStreetLine,
            CHAR(9),' '),CHAR(10),' '),CHAR(13),' '),',',''),'.','')))),''),
        NormalizedStreetText=NULLIF(UPPER(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(r.RawStreetText,
            CHAR(9),' '),CHAR(10),' '),CHAR(13),' '),',',''),'.','')))),''),
        NormalizedUnit=NULLIF(UPPER(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(REPLACE(r.RawUnit,
            CHAR(9),' '),CHAR(10),' '),CHAR(13),' '),'.','')))),'')
            ,NormalizedCity=NULLIF(UPPER(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(r.RawCity,
                CHAR(9),' '),CHAR(10),' '),CHAR(13),' '),',',''),'.','')))),''),
        NormalizedCounty=NULLIF(UPPER(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(r.RawCounty,
            CHAR(9),' '),CHAR(10),' '),CHAR(13),' '),',',''),'.','')))),'')
    FROM #Address_Raw r;
    WHILE EXISTS
    (
        SELECT 1 FROM #Address_Raw
        WHERE NormalizedStreetLine LIKE '%  %' OR NormalizedStreetText LIKE '%  %'
           OR NormalizedUnit LIKE '%  %' OR NormalizedCity LIKE '%  %' OR NormalizedCounty LIKE '%  %'
    )
        UPDATE r SET
            NormalizedStreetLine=REPLACE(r.NormalizedStreetLine,'  ',' '),
            NormalizedStreetText=REPLACE(r.NormalizedStreetText,'  ',' '),
            NormalizedUnit=REPLACE(r.NormalizedUnit,'  ',' '),
            NormalizedCity=REPLACE(r.NormalizedCity,'  ',' '),
            NormalizedCounty=REPLACE(r.NormalizedCounty,'  ',' ')
        FROM #Address_Raw r
        WHERE r.NormalizedStreetLine LIKE '%  %' OR r.NormalizedStreetText LIKE '%  %'
           OR r.NormalizedUnit LIKE '%  %' OR r.NormalizedCity LIKE '%  %' OR r.NormalizedCounty LIKE '%  %';

    -- Loaded first; source-role order supports deterministic node staging.
    CREATE CLUSTERED INDEX CX_Address_Raw ON #Address_Raw(SourceSystem,SourceRowID,AddressRole);

    SELECT
        CONVERT(bigint,ROW_NUMBER() OVER(ORDER BY r.SourceSystem,r.SourceRowID,r.AddressRole)) AS NodeID,
        r.SourceSystem,r.SourceRowID,r.RecordKey,r.AddressRole,r.SourceColumn,
        r.RawStreetLine,r.RawStreetNumber,r.RawStreetText,r.RawUnit,r.RawCity,r.RawCounty,r.RawCountyCode,r.RawState,r.RawZIP,
        n.StreetLine,
        CONVERT(varchar(128),CASE WHEN pick.UseParsedStreet=1 THEN sn.ParsedStreetNumber
            WHEN sn.ExplicitStreetNumber NOT LIKE '%[^0-9A-Z/-]%' AND sn.ExplicitStreetNumber LIKE '%[0-9]%'
                 AND tx.StreetText IS NOT NULL THEN sn.ExplicitStreetNumber END) AS Element_Street_Number,
        CASE WHEN pick.UseParsedStreet=1 THEN NULLIF(CONVERT(varchar(512),sn.ParsedStreetText),'') ELSE CONVERT(varchar(512),tx.StreetText) END AS Element_Street_Address,
        CONVERT(varchar(128),CASE WHEN sn.ExplicitStreetNumber NOT LIKE '%[^0-9A-Z/-]%' AND sn.ExplicitStreetNumber LIKE '%[0-9]%'
            AND tx.StreetText IS NOT NULL THEN sn.ExplicitStreetNumber END) AS Structured_Street_Number,
        CONVERT(varchar(512),CASE WHEN sn.ExplicitStreetNumber NOT LIKE '%[^0-9A-Z/-]%' AND sn.ExplicitStreetNumber LIKE '%[0-9]%'
            AND tx.StreetText IS NOT NULL THEN tx.StreetText END) AS Structured_Street_Address,
        r.NormalizedUnit AS Element_Unit,
        r.NormalizedCity AS Element_City,
        r.NormalizedCounty AS Element_County,
          CASE WHEN LEN(UPPER(LTRIM(RTRIM(r.RawState))))=2
                 AND UPPER(LTRIM(RTRIM(r.RawState))) NOT LIKE '%[^A-Z]%'
             THEN UPPER(LTRIM(RTRIM(r.RawState))) END AS Element_State,
        -- ZIP5_PLACEHOLDER values (00000, 99999) never become Address elements, compounds, or conflicts.
        CASE WHEN z.ZipDigits NOT LIKE '%[^0-9]%'
                  AND (LEN(z.ZipDigits)=5 OR LEN(z.ZipDigits)=9)
                  AND NOT EXISTS (SELECT 1 FROM @ValuePolicy p WHERE p.PolicyDomain='ZIP5_PLACEHOLDER' AND p.MatchType='EXACT' AND p.PolicyValue=LEFT(z.ZipDigits,5))
             THEN z.ZipDigits END AS Element_ZIP,
        CASE WHEN z.ZipDigits NOT LIKE '%[^0-9]%'
                  AND (LEN(z.ZipDigits)=5 OR LEN(z.ZipDigits)=9)
                  AND NOT EXISTS (SELECT 1 FROM @ValuePolicy p WHERE p.PolicyDomain='ZIP5_PLACEHOLDER' AND p.MatchType='EXACT' AND p.PolicyValue=LEFT(z.ZipDigits,5))
             THEN LEFT(z.ZipDigits,5) END AS Element_ZIP5
    INTO #Address_Nodes
    FROM #Address_Raw r

    CROSS APPLY
    (
        VALUES (r.NormalizedStreetLine)
    ) ns(NormalizedStreetLine)


    CROSS APPLY
    (
        VALUES
        (
            CASE
                WHEN EXISTS (SELECT 1 FROM @ValuePolicy p WHERE p.PolicyDomain='ADDRESS_STREET_EXCLUSION'
                             AND ((p.MatchType='EXACT' AND ns.NormalizedStreetLine=p.PolicyValue) OR (p.MatchType='LIKE' AND ns.NormalizedStreetLine LIKE p.PolicyValue)))
                THEN NULL

                ELSE ns.NormalizedStreetLine
            END
        )
    ) n(StreetLine)

    CROSS APPLY (VALUES
        (NULLIF(UPPER(LTRIM(RTRIM(REPLACE(REPLACE(r.RawStreetNumber,'#',''),'.','')))),''),
        CASE WHEN n.StreetLine IS NOT NULL THEN LEFT(n.StreetLine,CHARINDEX(' ',n.StreetLine+' ')-1) END,
        CASE WHEN n.StreetLine IS NOT NULL AND CHARINDEX(' ',n.StreetLine+' ')<=LEN(n.StreetLine)
              THEN LTRIM(SUBSTRING(n.StreetLine,CHARINDEX(' ',n.StreetLine+' ')+1,87)) END)
    ) sn(ExplicitStreetNumber,ParsedStreetNumber,ParsedStreetText)
    CROSS APPLY (VALUES (r.NormalizedStreetText)) tx(StreetText)
    CROSS APPLY (VALUES(CONVERT(bit,CASE WHEN sn.ParsedStreetNumber NOT LIKE '%[^0-9A-Z/-]%'
        AND sn.ParsedStreetNumber LIKE '%[0-9]%' AND NULLIF(sn.ParsedStreetText,'') IS NOT NULL THEN 1 ELSE 0 END))) pick(UseParsedStreet)
    CROSS APPLY (VALUES (REPLACE(REPLACE(REPLACE(UPPER(LTRIM(RTRIM(r.RawZIP))),'-',''),' ',''),CHAR(9),''))) z(ZipDigits);
    ALTER TABLE #Address_Nodes ADD CanonicalAddressHash binary(32) NULL,
        Element_ZIP9 varchar(9) NULL, UnitNormalizationStatus varchar(32) NULL;
    ALTER TABLE #Address_Nodes ALTER COLUMN Element_Unit varchar(256) NULL;
    ALTER TABLE #Address_Nodes ALTER COLUMN Element_Street_Address varchar(512) NULL;

    CREATE TABLE #Address_Street_Normalization_Rules
    (
        RuleType varchar(16) NOT NULL,
        SourceText varchar(32) NOT NULL,
        CanonicalText varchar(16) NOT NULL,
        PRIMARY KEY(RuleType,SourceText)
    );
    INSERT #Address_Street_Normalization_Rules(RuleType,SourceText,CanonicalText) VALUES
        ('DIRECTION','NORTHEAST','NE'),('DIRECTION','NORTHWEST','NW'),('DIRECTION','SOUTHEAST','SE'),('DIRECTION','SOUTHWEST','SW'),
        ('DIRECTION','NORTH','N'),('DIRECTION','SOUTH','S'),('DIRECTION','EAST','E'),('DIRECTION','WEST','W'),
        ('DIRECTION','NE','NE'),('DIRECTION','NW','NW'),('DIRECTION','SE','SE'),('DIRECTION','SW','SW'),
        ('DIRECTION','N','N'),('DIRECTION','S','S'),('DIRECTION','E','E'),('DIRECTION','W','W'),
        ('SUFFIX','AVENUE','AVE'),('SUFFIX','BOULEVARD','BLVD'),('SUFFIX','CIRCLE','CIR'),('SUFFIX','COURT','CT'),
        ('SUFFIX','DRIVE','DR'),('SUFFIX','HIGHWAY','HWY'),('SUFFIX','LANE','LN'),('SUFFIX','PARKWAY','PKWY'),
        ('SUFFIX','ROAD','RD'),('SUFFIX','STREET','ST'),('SUFFIX','TRAIL','TRL');

    CREATE TABLE #Address_Unit_Normalization_Rules
    (Prefix varchar(12) NOT NULL PRIMARY KEY, RuleID varchar(32) NOT NULL);
    INSERT #Address_Unit_Normalization_Rules VALUES
        ('APARTMENT','UNIT_APARTMENT'),('APT','UNIT_APT'),('UNIT','UNIT_UNIT'),
        ('UNT','UNIT_UNT'),('SUITE','UNIT_SUITE'),('STE','UNIT_STE'),('#','UNIT_HASH');
    CREATE TABLE #Address_City_Normalization
    (CityAlias varchar(49) NOT NULL PRIMARY KEY, CanonicalCity varchar(49) NOT NULL,
     RuleID varchar(32) NOT NULL, Enabled bit NOT NULL);
    INSERT #Address_City_Normalization VALUES
        ('IRIVNE','IRVINE','CITY_001',1),('MISSION VEIJO','MISSION VIEJO','CITY_002',1),
        ('LAKWEOOD','LAKEWOOD','CITY_003',1),('MEMOHIS','MEMPHIS','CITY_004',1),
        ('MEMOPHIS','MEMPHIS','CITY_005',1),('RIDEGLAND','RIDGELAND','CITY_006',1),
        ('PRINCETON JCT','PRINCETON JUNCTION','CITY_007',1),('ST PAUL','SAINT PAUL','CITY_008',1),
        ('OAKBROOK','OAK BROOK','CITY_009',1);

    -- Preserve pre-rule normalized candidates as well as the raw source columns.
    SELECT NodeID,Element_Street_Address AS StreetBefore,Element_Unit AS UnitBefore,
        Element_City AS CityBefore,Element_ZIP AS ZIPBefore,
        CONVERT(varchar(32),NULL) AS EmbeddedUnitRule,
        CONVERT(varchar(32),NULL) AS ExplicitUnitRule,
        CONVERT(varchar(32),NULL) AS CityRule
    INTO #Address_Normalization_Audit
    FROM #Address_Nodes;

    SELECT n.NodeID,n.Element_Unit AS ExplicitUnit,
        NULLIF(LTRIM(RTRIM(SUBSTRING(n.Element_Street_Address,p.Position+LEN(p.Prefix),512))),'') AS EmbeddedUnit,
        CASE WHEN p.Position IS NOT NULL THEN NULLIF(RTRIM(LEFT(n.Element_Street_Address,p.Position-1)),'')
             ELSE n.Element_Street_Address END AS Street,
        p.RuleID AS EmbeddedUnitRule
    INTO #Address_Unit_Candidates
    FROM #Address_Nodes n
    OUTER APPLY
    (
        SELECT TOP (1) r.Prefix,r.RuleID,x.Position
        FROM #Address_Unit_Normalization_Rules r
        CROSS APPLY (VALUES(CHARINDEX(' '+r.Prefix,' '+n.Element_Street_Address))) x(Position)
        WHERE x.Position>0
          AND (r.Prefix='#' OR SUBSTRING(n.Element_Street_Address,x.Position+LEN(r.Prefix),1) IN (' ','#')
               OR x.Position+LEN(r.Prefix)>LEN(n.Element_Street_Address))
        ORDER BY x.Position,LEN(r.Prefix) DESC
    ) p;

    SELECT c.NodeID,c.Street,c.EmbeddedUnitRule,e.RuleID AS ExplicitUnitRule,
        NULLIF(LTRIM(RTRIM(REPLACE(CASE WHEN e.Prefix IS NOT NULL
            THEN SUBSTRING(c.ExplicitUnit,LEN(e.Prefix)+1,256) ELSE c.ExplicitUnit END,'#',''))),'') AS ExplicitIdentifier,
        NULLIF(LTRIM(RTRIM(REPLACE(c.EmbeddedUnit,'#',''))),'') AS EmbeddedIdentifier
    INTO #Address_Unit_Identifiers
    FROM #Address_Unit_Candidates c
    OUTER APPLY
    (
        SELECT TOP (1) r.Prefix,r.RuleID
        FROM #Address_Unit_Normalization_Rules r
        WHERE LEFT(c.ExplicitUnit,LEN(r.Prefix))=r.Prefix
          AND (r.Prefix='#' OR SUBSTRING(c.ExplicitUnit,LEN(r.Prefix)+1,1) IN (' ','#')
               OR c.ExplicitUnit=r.Prefix)
        ORDER BY LEN(r.Prefix) DESC
    ) e;

    UPDATE n SET Element_Street_Address=i.Street,
        Element_Unit=CASE WHEN u.Identifier IS NOT NULL THEN CONCAT('UNIT ',u.Identifier) END,
        UnitNormalizationStatus=CASE
            WHEN i.ExplicitIdentifier IS NOT NULL AND i.EmbeddedIdentifier IS NOT NULL
                 AND COALESCE(explicitUnit.CanonicalIdentifier,i.ExplicitIdentifier)
                     <>COALESCE(embeddedUnit.CanonicalIdentifier,i.EmbeddedIdentifier) THEN 'CONFLICTING_UNIT'
            WHEN (i.ExplicitUnitRule IS NOT NULL AND i.ExplicitIdentifier IS NULL)
              OR (i.EmbeddedUnitRule IS NOT NULL AND i.EmbeddedIdentifier IS NULL)
              OR u.Identifier LIKE '%[^A-Z0-9/-]%' THEN 'INVALID_UNIT'
            WHEN u.Identifier IS NULL THEN 'MISSING_UNIT' ELSE 'NORMALIZED_UNIT' END,
        Element_ZIP9=CASE WHEN LEN(n.Element_ZIP)=9 THEN n.Element_ZIP END,
        Element_ZIP=n.Element_ZIP5
    FROM #Address_Nodes n
    JOIN #Address_Unit_Identifiers i ON i.NodeID=n.NodeID
    CROSS APPLY (VALUES(CASE WHEN LEN(COALESCE(i.ExplicitIdentifier,i.EmbeddedIdentifier))>2
            AND LEFT(COALESCE(i.ExplicitIdentifier,i.EmbeddedIdentifier),1) LIKE '[A-Z]'
            AND SUBSTRING(COALESCE(i.ExplicitIdentifier,i.EmbeddedIdentifier),2,1) IN (' ','-')
            AND SUBSTRING(COALESCE(i.ExplicitIdentifier,i.EmbeddedIdentifier),3,256) NOT LIKE '%[^0-9]%'
        THEN CONCAT(LEFT(COALESCE(i.ExplicitIdentifier,i.EmbeddedIdentifier),1),
                    SUBSTRING(COALESCE(i.ExplicitIdentifier,i.EmbeddedIdentifier),3,256))
        ELSE COALESCE(i.ExplicitIdentifier,i.EmbeddedIdentifier) END)) u(Identifier)
    CROSS APPLY (VALUES(CASE WHEN LEN(i.ExplicitIdentifier)>2
            AND LEFT(i.ExplicitIdentifier,1) LIKE '[A-Z]' AND SUBSTRING(i.ExplicitIdentifier,2,1) IN (' ','-')
            AND SUBSTRING(i.ExplicitIdentifier,3,256) NOT LIKE '%[^0-9]%'
        THEN CONCAT(LEFT(i.ExplicitIdentifier,1),SUBSTRING(i.ExplicitIdentifier,3,256))
        ELSE i.ExplicitIdentifier END)) explicitUnit(CanonicalIdentifier)
    CROSS APPLY (VALUES(CASE WHEN LEN(i.EmbeddedIdentifier)>2
            AND LEFT(i.EmbeddedIdentifier,1) LIKE '[A-Z]' AND SUBSTRING(i.EmbeddedIdentifier,2,1) IN (' ','-')
            AND SUBSTRING(i.EmbeddedIdentifier,3,256) NOT LIKE '%[^0-9]%'
        THEN CONCAT(LEFT(i.EmbeddedIdentifier,1),SUBSTRING(i.EmbeddedIdentifier,3,256))
        ELSE i.EmbeddedIdentifier END)) embeddedUnit(CanonicalIdentifier);

    UPDATE a SET EmbeddedUnitRule=i.EmbeddedUnitRule,ExplicitUnitRule=i.ExplicitUnitRule
    FROM #Address_Normalization_Audit a JOIN #Address_Unit_Identifiers i ON i.NodeID=a.NodeID;
    UPDATE a SET CityRule=c.RuleID
    FROM #Address_Normalization_Audit a JOIN #Address_City_Normalization c ON c.CityAlias=a.CityBefore AND c.Enabled=1;
    UPDATE n SET Element_City=c.CanonicalCity
    FROM #Address_Nodes n JOIN #Address_City_Normalization c ON c.CityAlias=n.Element_City AND c.Enabled=1;

    -- Narrow token aliases are applied identically to all source systems and address roles.
    UPDATE n SET
        Element_Street_Address=NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(REPLACE(
            CONCAT(' ',n.Element_Street_Address,' '),' SILVERLEAF ',' SILVER LEAF '),' BLUEJAY ',' BLUE JAY '),
            ' CTY HWY ',' COUNTY HWY '),' COUNTY HIGHWAY ',' COUNTY HWY '))),''),
        Structured_Street_Address=NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(REPLACE(
            CONCAT(' ',n.Structured_Street_Address,' '),' SILVERLEAF ',' SILVER LEAF '),' BLUEJAY ',' BLUE JAY '),
            ' CTY HWY ',' COUNTY HWY '),' COUNTY HIGHWAY ',' COUNTY HWY '))),'' )
    FROM #Address_Nodes n;

    -- Canonicalize direction words only at the beginning or end of the street name.
    UPDATE n SET Element_Street_Address=CONCAT(d.CanonicalText,SUBSTRING(n.Element_Street_Address,LEN(d.SourceText)+1,512))
    FROM #Address_Nodes n
    CROSS APPLY
    (
        SELECT TOP (1) SourceText,CanonicalText
        FROM #Address_Street_Normalization_Rules
        WHERE RuleType='DIRECTION' AND LEFT(n.Element_Street_Address,LEN(SourceText)+1)=CONCAT(SourceText,' ')
        ORDER BY LEN(SourceText) DESC
    ) d;
    UPDATE n SET Structured_Street_Address=CONCAT(d.CanonicalText,SUBSTRING(n.Structured_Street_Address,LEN(d.SourceText)+1,512))
    FROM #Address_Nodes n
    CROSS APPLY
    (
        SELECT TOP (1) SourceText,CanonicalText
        FROM #Address_Street_Normalization_Rules
        WHERE RuleType='DIRECTION' AND LEFT(n.Structured_Street_Address,LEN(SourceText)+1)=CONCAT(SourceText,' ')
        ORDER BY LEN(SourceText) DESC
    ) d;
    UPDATE n SET Element_Street_Address=LEFT(n.Element_Street_Address,LEN(n.Element_Street_Address)-LEN(d.SourceText))+d.CanonicalText
    FROM #Address_Nodes n
    CROSS APPLY
    (
        SELECT TOP (1) SourceText,CanonicalText
        FROM #Address_Street_Normalization_Rules
        WHERE RuleType='DIRECTION' AND RIGHT(n.Element_Street_Address,LEN(SourceText)+1)=CONCAT(' ',SourceText)
        ORDER BY LEN(SourceText) DESC
    ) d;
    UPDATE n SET Structured_Street_Address=LEFT(n.Structured_Street_Address,LEN(n.Structured_Street_Address)-LEN(d.SourceText))+d.CanonicalText
    FROM #Address_Nodes n
    CROSS APPLY
    (
        SELECT TOP (1) SourceText,CanonicalText
        FROM #Address_Street_Normalization_Rules
        WHERE RuleType='DIRECTION' AND RIGHT(n.Structured_Street_Address,LEN(SourceText)+1)=CONCAT(' ',SourceText)
        ORDER BY LEN(SourceText) DESC
    ) d;

    -- Suffixes match at the end of the street name, or immediately before its final directional.
    UPDATE n SET Element_Street_Address=CASE
            WHEN ending.SourceText IS NOT NULL
                THEN LEFT(n.Element_Street_Address,LEN(n.Element_Street_Address)-LEN(ending.SourceText))+ending.CanonicalText
            ELSE LEFT(n.Element_Street_Address,LEN(n.Element_Street_Address)-LEN(beforeDirection.SourceText)-LEN(beforeDirection.DirectionToken)-2)
                +' '+beforeDirection.CanonicalText+' '+beforeDirection.DirectionToken END
    FROM #Address_Nodes n
    OUTER APPLY
    (
        SELECT TOP (1) SourceText,CanonicalText FROM #Address_Street_Normalization_Rules
        WHERE RuleType='SUFFIX' AND RIGHT(n.Element_Street_Address,LEN(SourceText)+1)=CONCAT(' ',SourceText)
        ORDER BY LEN(SourceText) DESC
    ) ending
    OUTER APPLY
    (
        SELECT TOP (1) s.SourceText,s.CanonicalText,d.DirectionToken
        FROM #Address_Street_Normalization_Rules s
        CROSS JOIN (VALUES('N'),('S'),('E'),('W'),('NE'),('NW'),('SE'),('SW')) d(DirectionToken)
        WHERE s.RuleType='SUFFIX'
          AND RIGHT(n.Element_Street_Address,LEN(s.SourceText)+LEN(d.DirectionToken)+2)=CONCAT(' ',s.SourceText,' ',d.DirectionToken)
        ORDER BY LEN(s.SourceText) DESC
    ) beforeDirection
    WHERE ending.SourceText IS NOT NULL OR beforeDirection.SourceText IS NOT NULL;
    UPDATE n SET Structured_Street_Address=CASE
            WHEN ending.SourceText IS NOT NULL
                THEN LEFT(n.Structured_Street_Address,LEN(n.Structured_Street_Address)-LEN(ending.SourceText))+ending.CanonicalText
            ELSE LEFT(n.Structured_Street_Address,LEN(n.Structured_Street_Address)-LEN(beforeDirection.SourceText)-LEN(beforeDirection.DirectionToken)-2)
                +' '+beforeDirection.CanonicalText+' '+beforeDirection.DirectionToken END
    FROM #Address_Nodes n
    OUTER APPLY
    (
        SELECT TOP (1) SourceText,CanonicalText FROM #Address_Street_Normalization_Rules
        WHERE RuleType='SUFFIX' AND RIGHT(n.Structured_Street_Address,LEN(SourceText)+1)=CONCAT(' ',SourceText)
        ORDER BY LEN(SourceText) DESC
    ) ending
    OUTER APPLY
    (
        SELECT TOP (1) s.SourceText,s.CanonicalText,d.DirectionToken
        FROM #Address_Street_Normalization_Rules s
        CROSS JOIN (VALUES('N'),('S'),('E'),('W'),('NE'),('NW'),('SE'),('SW')) d(DirectionToken)
        WHERE s.RuleType='SUFFIX'
          AND RIGHT(n.Structured_Street_Address,LEN(s.SourceText)+LEN(d.DirectionToken)+2)=CONCAT(' ',s.SourceText,' ',d.DirectionToken)
        ORDER BY LEN(s.SourceText) DESC
    ) beforeDirection
    WHERE n.Structured_Street_Address IS NOT NULL
      AND (ending.SourceText IS NOT NULL OR beforeDirection.SourceText IS NOT NULL);

    UPDATE n SET Element_Street_Address=CASE WHEN LEFT(n.Element_Street_Address,6)='SAINT '
        THEN CONCAT('ST',SUBSTRING(n.Element_Street_Address,6,512))
        ELSE CONCAT(d.CanonicalText,' ST',SUBSTRING(n.Element_Street_Address,LEN(d.SourceText)+7,512)) END
    FROM #Address_Nodes n
    OUTER APPLY
    (
        SELECT TOP (1) SourceText,CanonicalText FROM #Address_Street_Normalization_Rules
        WHERE RuleType='DIRECTION' AND LEFT(n.Element_Street_Address,LEN(SourceText)+1)=CONCAT(SourceText,' ')
        ORDER BY LEN(SourceText) DESC
    ) d
    WHERE LEFT(n.Element_Street_Address,6)='SAINT '
       OR (d.SourceText IS NOT NULL AND SUBSTRING(n.Element_Street_Address,LEN(d.SourceText)+2,5)='SAINT'
           AND SUBSTRING(n.Element_Street_Address,LEN(d.SourceText)+7,1)=' ');
    UPDATE n SET Structured_Street_Address=CASE WHEN LEFT(n.Structured_Street_Address,6)='SAINT '
        THEN CONCAT('ST',SUBSTRING(n.Structured_Street_Address,6,512))
        ELSE CONCAT(d.CanonicalText,' ST',SUBSTRING(n.Structured_Street_Address,LEN(d.SourceText)+7,512)) END
    FROM #Address_Nodes n
    OUTER APPLY
    (
        SELECT TOP (1) SourceText,CanonicalText FROM #Address_Street_Normalization_Rules
        WHERE RuleType='DIRECTION' AND LEFT(n.Structured_Street_Address,LEN(SourceText)+1)=CONCAT(SourceText,' ')
        ORDER BY LEN(SourceText) DESC
    ) d
    WHERE LEFT(n.Structured_Street_Address,6)='SAINT '
       OR (d.SourceText IS NOT NULL AND SUBSTRING(n.Structured_Street_Address,LEN(d.SourceText)+2,5)='SAINT'
           AND SUBSTRING(n.Structured_Street_Address,LEN(d.SourceText)+7,1)=' ');

    -- Prefer valid SRC_B structured number/street fields only when the parsed line agrees,
    -- allowing a single directional token to move out of an attached number or fill a missing direction.
    UPDATE n SET
        Element_Street_Number=n.Structured_Street_Number,
        Element_Street_Address=CASE recovery.RecoveryType
            WHEN 'NUMBER_SUFFIX' THEN CONCAT(recovery.CanonicalText,' ',n.Structured_Street_Address)
            WHEN 'NUMBER_AND_STREET_PREFIX' THEN CONCAT(recovery.CanonicalText,' ',n.Structured_Street_Address)
            WHEN 'NUMBER_DIRECTION_STREET_PREFIX' THEN n.Structured_Street_Address
            WHEN 'EXACT' THEN n.Structured_Street_Address
            ELSE n.Element_Street_Address END
    FROM #Address_Nodes n
    OUTER APPLY
    (
        SELECT TOP (1) d.SourceText,d.CanonicalText,m.RecoveryType
        FROM #Address_Street_Normalization_Rules d
        CROSS APPLY (VALUES
            (LEFT(n.Structured_Street_Address,CHARINDEX(' ',n.Structured_Street_Address+' ')-1),
             LTRIM(SUBSTRING(n.Structured_Street_Address,CHARINDEX(' ',n.Structured_Street_Address+' ')+1,512)))
        ) street1(FirstToken,AfterFirstToken)
        CROSS APPLY (VALUES
            (LEFT(street1.AfterFirstToken,CHARINDEX(' ',street1.AfterFirstToken+' ')-1),
             LTRIM(SUBSTRING(street1.AfterFirstToken,CHARINDEX(' ',street1.AfterFirstToken+' ')+1,512)))
        ) street2(SecondToken,AfterSecondToken)
        CROSS APPLY (VALUES
            ('NUMBER_SUFFIX',CASE WHEN n.Element_Street_Number=CONCAT(n.Structured_Street_Number,d.SourceText)
                                       AND n.Element_Street_Address=n.Structured_Street_Address THEN 1 ELSE 0 END),
            ('STREET_PREFIX',CASE WHEN n.Element_Street_Number=n.Structured_Street_Number
                                       AND n.Element_Street_Address=CONCAT(d.SourceText,' ',n.Structured_Street_Address) THEN 1 ELSE 0 END),
            ('STREET_SUFFIX',CASE WHEN n.Element_Street_Number=n.Structured_Street_Number
                                       AND n.Element_Street_Address=CONCAT(n.Structured_Street_Address,' ',d.SourceText) THEN 1 ELSE 0 END)
            ,('NUMBER_AND_STREET_PREFIX',CASE
                WHEN n.Element_Street_Number=CONCAT(n.Structured_Street_Number,d.SourceText,
                         LEFT(n.Structured_Street_Address,CHARINDEX(' ',n.Structured_Street_Address+' ')-1))
                 AND
                 (
                     COALESCE(n.Element_Street_Address,'')=COALESCE(NULLIF(LTRIM(SUBSTRING(
                         n.Structured_Street_Address,CHARINDEX(' ',n.Structured_Street_Address+' ')+1,512)),''),'')
                     OR EXISTS
                     (
                         SELECT 1 FROM #Address_Street_Normalization_Rules suffix
                         WHERE suffix.RuleType='SUFFIX'
                           AND suffix.SourceText=n.Element_Street_Address
                           AND suffix.CanonicalText=LTRIM(SUBSTRING(
                               n.Structured_Street_Address,CHARINDEX(' ',n.Structured_Street_Address+' ')+1,512))
                     )
                 )
                THEN 1 ELSE 0 END),
            ('NUMBER_DIRECTION_STREET_PREFIX',CASE
                WHEN street1.FirstToken=d.CanonicalText
                 AND n.Element_Street_Number=CONCAT(n.Structured_Street_Number,street1.FirstToken,street2.SecondToken)
                 AND n.Element_Street_Address=street2.AfterSecondToken
                THEN 1 ELSE 0 END)
        ) m(RecoveryType,IsMatch)
        WHERE d.RuleType='DIRECTION' AND m.IsMatch=1
        ORDER BY LEN(d.SourceText) DESC
    ) recovery
    WHERE n.Structured_Street_Number IS NOT NULL
      AND n.Structured_Street_Address IS NOT NULL
      AND (recovery.RecoveryType IS NOT NULL
           OR (n.Element_Street_Number=n.Structured_Street_Number AND n.Element_Street_Address=n.Structured_Street_Address));

    UPDATE n
    SET
        Element_Street_Number = NULL,
        Element_Street_Address = NULL,
        Element_Unit = NULL,
        Element_City = NULL,
        Element_County = NULL,
        Element_State = NULL,
        Element_ZIP = NULL,
        Element_ZIP5 = NULL
    FROM #Address_Nodes n
    WHERE n.StreetLine IS NULL
    AND NULLIF(LTRIM(RTRIM(n.RawStreetLine)),'') IS NOT NULL;

    -- Identity grain is shared by governance and every matching compound; missing units are not wildcards.
    UPDATE n
    SET CanonicalAddressHash =
        CASE
            WHEN n.Element_Street_Number IS NOT NULL
            AND n.Element_Street_Address IS NOT NULL
            AND n.Element_ZIP5 IS NOT NULL
            AND n.UnitNormalizationStatus IN ('MISSING_UNIT','NORMALIZED_UNIT')
            THEN HASHBYTES('SHA2_256',CONVERT(varbinary(max),CONCAT('ADDRv2|',
        'SN=',LEN(COALESCE(n.Element_Street_Number,'')),':',COALESCE(n.Element_Street_Number,''),
        '|SA=',LEN(COALESCE(n.Element_Street_Address,'')),':',COALESCE(n.Element_Street_Address,''),
        '|UNIT=',LEN(COALESCE(n.Element_Unit,'')),':',COALESCE(n.Element_Unit,''),
        '|UNIT_STATE=',CASE WHEN n.Element_Unit IS NULL THEN 'MISSING' ELSE 'PRESENT' END,
        '|ZIP5=',LEN(COALESCE(n.Element_ZIP5,'')),':',COALESCE(n.Element_ZIP5,''))))
        END
    FROM #Address_Nodes n;

    -- Address frequency follows the same governance switches, document thresholds, and population percentages as Person elements.
    DECLARE @AddressPopulationDocuments bigint =
        (SELECT COUNT_BIG(*) FROM (SELECT SourceSystem,RecordKey FROM #Address_Nodes
                                   WHERE CanonicalAddressHash IS NOT NULL AND NULLIF(RecordKey,'') IS NOT NULL
                                   GROUP BY SourceSystem,RecordKey) d);
    SELECT f.AddressType,f.CanonicalAddressHash,f.DistinctDocumentCount,f.ObservationCount,f.PopulationPercentage,
           cls.AddressClassification,
           CONVERT(bit,CASE cls.AddressClassification WHEN 'QUARANTINED' THEN 0
                                                      WHEN 'HIGH_FREQUENCY' THEN ef.HighFrequencyRemainsMatchEligible
                                                      ELSE 1 END) AS MatchEligibility
    INTO #Address_Frequency
    FROM
    (
        SELECT
            CONVERT(varchar(32),'ADDRESS') AS AddressType,
            CanonicalAddressHash,
            COUNT(DISTINCT CASE WHEN NULLIF(RecordKey,'') IS NOT NULL THEN CONCAT(SourceSystem,':',RecordKey) END) AS DistinctDocumentCount,
            COUNT(*) AS ObservationCount,
            CONVERT(decimal(9,4),100.0*COUNT(DISTINCT CASE WHEN NULLIF(RecordKey,'') IS NOT NULL THEN CONCAT(SourceSystem,':',RecordKey) END)
                /NULLIF(@AddressPopulationDocuments,0)) AS PopulationPercentage
        FROM #Address_Nodes
        WHERE CanonicalAddressHash IS NOT NULL
        GROUP BY CanonicalAddressHash
    ) f
    CROSS JOIN
    (
        SELECT MIN(HighFrequencyDistinctDocumentThreshold) AS HighFrequencyDistinctDocumentThreshold,
            MIN(QuarantineDistinctDocumentThreshold) AS QuarantineDistinctDocumentThreshold,
            MIN(HighFrequencyPopulationPercentage) AS HighFrequencyPopulationPercentage,
            MIN(QuarantinePopulationPercentage) AS QuarantinePopulationPercentage,
            MAX(CONVERT(int,FrequencyGovernanceEnabled)) AS FrequencyGovernanceEnabled,
            MAX(CONVERT(int,FrequencyQuarantineEnabled)) AS FrequencyQuarantineEnabled,
            MIN(CONVERT(int,HighFrequencyRemainsMatchEligible)) AS HighFrequencyRemainsMatchEligible
        FROM @ElementFrequency WHERE ElementType IN ('PROPERTY_ADDRESS','MAILING_ADDRESS')
    ) ef
    CROSS APPLY (VALUES(
        CASE WHEN @ApplyElementFrequencyQuarantine=1 AND ef.FrequencyGovernanceEnabled=1 AND ef.FrequencyQuarantineEnabled=1
                  AND (f.DistinctDocumentCount>=ef.QuarantineDistinctDocumentThreshold OR f.PopulationPercentage>=ef.QuarantinePopulationPercentage) THEN 'QUARANTINED'
             WHEN ef.FrequencyGovernanceEnabled=1
                  AND (f.DistinctDocumentCount>=ef.HighFrequencyDistinctDocumentThreshold OR f.PopulationPercentage>=ef.HighFrequencyPopulationPercentage) THEN 'HIGH_FREQUENCY'
             ELSE 'ELIGIBLE' END)) cls(AddressClassification);

    CREATE UNIQUE CLUSTERED INDEX CX_Address_Frequency
    ON #Address_Frequency(AddressType, CanonicalAddressHash);

    SELECT AddressType,COUNT(*) AS AddressCount,
           SUM(CASE WHEN AddressClassification='QUARANTINED' THEN 1 ELSE 0 END) AS QuarantinedAddresses,
           SUM(CASE WHEN AddressClassification='HIGH_FREQUENCY' THEN 1 ELSE 0 END) AS HighFrequencyAddresses,
           SUM(CASE WHEN MatchEligibility=0 THEN 1 ELSE 0 END) AS MatchIneligibleAddresses
    FROM #Address_Frequency
    GROUP BY AddressType;

    SELECT q.AddressType,q.EligibleDocumentCount,q.QuarantinedDocumentCount,
        CONVERT(decimal(9,4),100.0*q.QuarantinedDocumentCount/NULLIF(q.EligibleDocumentCount,0)) AS QuarantinedDocumentPct,
        @MaximumAllowedElementQuarantinePct AS MaximumAllowedQuarantinePct
    INTO #Address_Quarantine_Impact
    FROM
    (
        SELECT af.AddressType,
            COUNT(DISTINCT CASE WHEN NULLIF(n.RecordKey,'') IS NOT NULL THEN CONCAT(n.SourceSystem,':',n.RecordKey) END) AS EligibleDocumentCount,
            COUNT(DISTINCT CASE WHEN af.AddressClassification='QUARANTINED' AND NULLIF(n.RecordKey,'') IS NOT NULL
                THEN CONCAT(n.SourceSystem,':',n.RecordKey) END) AS QuarantinedDocumentCount
        FROM #Address_Nodes n
        JOIN #Address_Frequency af ON af.CanonicalAddressHash=n.CanonicalAddressHash
         AND af.AddressType='ADDRESS'
        GROUP BY af.AddressType
    ) q;
    IF @DiagnosticLevel>=1
        SELECT * FROM #Address_Quarantine_Impact ORDER BY QuarantinedDocumentPct DESC,AddressType;
    IF @AbortOnExcessiveQuarantineRate=1 AND EXISTS(SELECT 1 FROM #Address_Quarantine_Impact WHERE QuarantinedDocumentPct>@MaximumAllowedElementQuarantinePct)
    BEGIN
        SELECT TOP (1) @QuarantineStopMessage=CONCAT(N'Address quarantine stop: ',CONVERT(decimal(9,1),QuarantinedDocumentPct),
               N'% of records with an address have a quarantined (over-shared) address; the limit is ',
               CONVERT(decimal(9,1),@MaximumAllowedElementQuarantinePct),N'% (setting MaximumAllowedElementQuarantinePct). ',
               COALESCE(@SmallInputHint,
                   N'Usually a few addresses shared by many records (an office, mailroom, or placeholder address) cause this: '
                   +N'review the QUARANTINED rows in #Address_Frequency, then add them as ADDRESS_STREET_EXCLUSION rows or adjust the '
                   +N'PROPERTY_ADDRESS and MAILING_ADDRESS rows of #ER_Element_Frequency in the settings file. To accept this rate, raise '
                   +N'MaximumAllowedElementQuarantinePct or set AbortOnExcessiveQuarantineRate to 0.'))
        FROM #Address_Quarantine_Impact ORDER BY QuarantinedDocumentPct DESC,AddressType;
        INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,Detail)
        VALUES('EXCESSIVE_ADDRESS_QUARANTINE','HIGH',LEFT(CONVERT(varchar(2048),@QuarantineStopMessage),1000));
        SET @FailureState='Address frequency governance completed; compounds not constructed';
        SET @QuarantineStopMessage=REPLACE(@QuarantineStopMessage,N'%',N'%%'); -- THROW reserves %; doubling prints one.
        THROW 51051, @QuarantineStopMessage, 1;
    END;

    -- Loaded first; NodeID drives membership joins and source lineage.
    CREATE UNIQUE CLUSTERED INDEX CX_Address_Nodes ON #Address_Nodes(NodeID);
    -- Source-role access supports EntityID attachment.
    CREATE NONCLUSTERED INDEX IX_Address_Nodes_Source ON #Address_Nodes(SourceSystem,SourceRowID,AddressRole) INCLUDE(RecordKey,SourceColumn);
    SET @PhaseEnd=SYSDATETIME();
    INSERT #Entity_Resolution_Performance
    (PhaseName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,ObservationNodeCount)
    VALUES(@PhaseName,@PhaseStart,@PhaseEnd,(DATEDIFF_BIG(MILLISECOND,@PhaseStart,@PhaseEnd) / 60000.0),
        (SELECT COUNT_BIG(*) FROM #Address_Nodes),(SELECT COUNT_BIG(*) FROM #Address_Nodes));

    RAISERROR('Phase 2: constructing common Address compounds for Property, Mailing, and Billing roles.',0,1) WITH NOWAIT;
    SET @PhaseName='Address compound construction'; SET @PhaseStart=SYSDATETIME();
    SELECT
        n.NodeID,n.SourceSystem,n.SourceRowID,n.AddressRole,
        v.CompoundType,
        CASE n.AddressRole
            WHEN 'PROPERTY' THEN CASE v.CompoundType
                WHEN 'SN_SA_CITY' THEN 'Compound_PA_SN_SA_City'
                WHEN 'SN_SA_STATE' THEN 'Compound_PA_SN_SA_State'
                WHEN 'SN_SA_ZIP5' THEN 'Compound_PA_SN_SA_ZIP'
                ELSE 'Compound_PA_Canonical_Address' END
            WHEN 'BILLING' THEN CASE v.CompoundType
                WHEN 'SN_SA_CITY' THEN 'Compound_BA_SN_SA_City'
                WHEN 'SN_SA_STATE' THEN 'Compound_BA_SN_SA_State'
                WHEN 'SN_SA_ZIP5' THEN 'Compound_BA_SN_SA_ZIP'
                ELSE 'Compound_BA_Canonical_Address' END
            ELSE CASE v.CompoundType
                WHEN 'SN_SA_CITY' THEN 'Compound_MA_SN_SA_City'
                WHEN 'SN_SA_STATE' THEN 'Compound_MA_SN_SA_State'
                WHEN 'SN_SA_ZIP5' THEN 'Compound_MA_SN_SA_ZIP'
                ELSE 'Compound_MA_Canonical_Address' END
        END AS OriginalCompoundType,
        CONVERT(varchar(512),v.CompoundValue) AS CompoundValue,
        CONVERT(varbinary(32),HASHBYTES('SHA2_256',CONVERT(varbinary(4000),v.CompoundValue))) AS CompoundHash,
        af.AddressClassification,
        af.MatchEligibility
    INTO #Address_Compounds
    FROM #Address_Nodes n
    JOIN #Address_Frequency af
        ON af.CanonicalAddressHash = n.CanonicalAddressHash
    AND af.AddressType='ADDRESS'

    CROSS APPLY (VALUES
        ('SN_SA_ZIP5',CASE WHEN n.Element_Street_Number IS NOT NULL AND n.Element_Street_Address IS NOT NULL AND n.Element_ZIP5 IS NOT NULL
            THEN CONCAT('SN=',LEN(n.Element_Street_Number),':',n.Element_Street_Number,'|SA=',LEN(n.Element_Street_Address),':',n.Element_Street_Address,
                '|UNIT=',LEN(COALESCE(n.Element_Unit,'')),':',COALESCE(n.Element_Unit,''),
                '|UNIT_STATE=',CASE WHEN n.Element_Unit IS NULL THEN 'MISSING' ELSE 'PRESENT' END,
                '|ZIP5=',LEN(n.Element_ZIP5),':',n.Element_ZIP5) END)
    ) v(CompoundType,CompoundValue)
    WHERE v.CompoundValue IS NOT NULL
    AND n.CanonicalAddressHash IS NOT NULL;
    -- Governance-ineligible compounds are kept only for the decision audit; they never enter membership.
    SELECT NodeID,SourceSystem,SourceRowID,AddressRole,CompoundType,OriginalCompoundType,
        CompoundValue,CompoundHash,AddressClassification,MatchEligibility
    INTO #Address_Match_Eligible_Compounds
    FROM #Address_Compounds WHERE MatchEligibility=1;

    SELECT CompoundType,CompoundHash,CompoundValue,
           CONVERT(bigint,ROW_NUMBER() OVER(ORDER BY CompoundType,CompoundHash,CompoundValue)) AS CompoundID,
           COUNT_BIG(*) AS ObservationCount
    INTO #Address_Compounds_Distinct
    FROM #Address_Match_Eligible_Compounds
    GROUP BY CompoundType,CompoundHash,CompoundValue;
    -- Loaded first; CompoundID drives compact membership joins.
    CREATE UNIQUE CLUSTERED INDEX CX_Address_Compounds_Distinct ON #Address_Compounds_Distinct(CompoundID);
    -- Type/hash seek plus included exact value supports collision-safe membership lookup.
    CREATE NONCLUSTERED INDEX IX_Address_Compound_Hash ON #Address_Compounds_Distinct(CompoundType,CompoundHash) INCLUDE(CompoundValue,CompoundID,ObservationCount);

    SELECT DISTINCT d.CompoundID,c.NodeID,c.OriginalCompoundType,c.AddressRole,c.SourceSystem,c.SourceRowID
    INTO #Address_Compound_Membership
    FROM #Address_Match_Eligible_Compounds c
    JOIN #Address_Compounds_Distinct d
      ON d.CompoundType=c.CompoundType AND d.CompoundHash=c.CompoundHash AND d.CompoundValue=c.CompoundValue
    WHERE c.MatchEligibility=1;
    -- Compound-first clustering supports iterative label propagation.
    CREATE CLUSTERED INDEX CX_Address_Membership_Compound ON #Address_Compound_Membership(CompoundID,NodeID,AddressRole,OriginalCompoundType);
    -- Reverse NodeID lookup supports component and explanation joins.
    CREATE NONCLUSTERED INDEX IX_Address_Membership_Node ON #Address_Compound_Membership(NodeID,CompoundID);
    SET @PhaseEnd=SYSDATETIME();
    INSERT #Entity_Resolution_Performance
    (PhaseName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,ObservationNodeCount,CompoundCount,MembershipCount)
    VALUES(@PhaseName,@PhaseStart,@PhaseEnd,(DATEDIFF_BIG(MILLISECOND,@PhaseStart,@PhaseEnd) / 60000.0),
        (SELECT COUNT_BIG(*) FROM #Address_Compound_Membership),(SELECT COUNT_BIG(*) FROM #Address_Nodes),
        (SELECT COUNT_BIG(*) FROM #Address_Compounds_Distinct),(SELECT COUNT_BIG(*) FROM #Address_Compound_Membership));

    SET @PhaseName='Address component consolidation'; SET @PhaseStart=SYSDATETIME();
    CREATE TABLE #Address_Components
    (
        NodeID bigint NOT NULL PRIMARY KEY,
        ComponentID bigint NOT NULL,
        LastChangedIteration int NOT NULL DEFAULT(0)
    );

    INSERT #Address_Components(NodeID,ComponentID)
    SELECT NodeID,NodeID
    FROM #Address_Nodes
    WHERE EXISTS(SELECT 1 FROM #Address_Compound_Membership m WHERE m.NodeID=#Address_Nodes.NodeID);

    -- Component-first lookup supports component summaries after initialization.
    CREATE NONCLUSTERED INDEX IX_Address_Components_Component ON #Address_Components(ComponentID,NodeID);

    RAISERROR('Phase 2: consolidating Address components through compound membership.',0,1) WITH NOWAIT;
    CREATE TABLE #Address_Touched(NodeID bigint NOT NULL PRIMARY KEY,OldComponentID bigint NOT NULL,NewComponentID bigint NOT NULL);
    CREATE TABLE #Address_Decision_Proposals
    (
        IterationNumber int NOT NULL,
        LeftComponentID bigint NOT NULL,
        RightComponentID bigint NOT NULL,
        CompoundID bigint NOT NULL,
        RightWitnessNodeID bigint NOT NULL,
        LeftWitnessNodeID bigint NULL,
        PRIMARY KEY(IterationNumber,LeftComponentID,RightComponentID)
    );
    -- One row per relabeled node per iteration; reconstructs the label groups that met at each decision.
    CREATE TABLE #Address_Label_History
    (
        IterationNumber int NOT NULL,
        NodeID bigint NOT NULL,
        OldComponentID bigint NOT NULL,
        NewComponentID bigint NOT NULL,
        PRIMARY KEY(NodeID,IterationNumber)
    );
    /*
    Decision ledger. DecisionScope: PAIR (two label groups met), COMPOUND (governance-rejected compound),
    AGGREGATE (compound not constructed; counts only), COMPONENT/RUN (processing stopped).
    DecisionEffect: MERGED, BLOCKED (would have joined different final components), NO_EFFECT (members already
    resolved together), NOT_CONSTRUCTED, PROCESSING_STOPPED.
    HasConflict/ConflictType describe the decision itself (ConflictAttribution says how); FinalComponentConflictTypes
    keeps the final component's conflicts, which bridges and cross-source candidates continue to use.
    */
    CREATE TABLE #Address_Consolidation_Decisions
    (
        ProposedConsolidationID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
        EntityType varchar(16) NOT NULL,
        DecisionScope varchar(16) NOT NULL,
        DecisionEffect varchar(24) NOT NULL,
        LeftComponentID bigint NULL,
        RightComponentID bigint NULL,
        CompoundType varchar(40) NULL,
        CanonicalCompoundType varchar(40) NULL,
        LeftOriginalCompoundType varchar(64) NULL,
        RightOriginalCompoundType varchar(64) NULL,
        LeftAddressRole varchar(16) NULL,
        RightAddressRole varchar(16) NULL,
        LeftSourceSystem varchar(8) NULL,
        RightSourceSystem varchar(8) NULL,
        LeftSourceRowID bigint NULL,
        RightSourceRowID bigint NULL,
        LeftWitnessNodeID bigint NULL,
        RightWitnessNodeID bigint NULL,
        CompoundHash binary(32) NULL,
        MatchReason varchar(64) NOT NULL,
        ComponentConsolidationDecision varchar(48) NOT NULL,
        ComponentConsolidationDecisionReason varchar(64) NOT NULL,
        HasConflict bit NOT NULL,
        ConflictType varchar(1000) NULL,
        ContradictingValueCount bigint NOT NULL,
        IterationNumber int NOT NULL,
        ConflictAttribution varchar(32) NULL,
        EdgeConflictTypes varchar(400) NULL,
        DecisionConflictTypes varchar(400) NULL,
        FinalComponentID bigint NULL,
        FinalComponentConflictTypes varchar(1000) NULL,
        AffectedObservationCount bigint NULL
    );
    WHILE @AddressRowsUpdated>0 AND @AddressIteration<@MaximumIterations
    BEGIN
        SET @AddressIteration+=1;
        SET @IterationStart=SYSDATETIME();
        TRUNCATE TABLE #Address_Touched;
        IF OBJECT_ID('tempdb..#Address_Compound_Min') IS NOT NULL DROP TABLE #Address_Compound_Min;
        IF OBJECT_ID('tempdb..#Address_Next') IS NOT NULL DROP TABLE #Address_Next;
        SELECT m.CompoundID,MIN(c.ComponentID) AS MinComponentID
        INTO #Address_Compound_Min
        FROM #Address_Compound_Membership m
        JOIN #Address_Components c ON c.NodeID=m.NodeID
        GROUP BY m.CompoundID;
        -- Loaded each iteration; CompoundID supports membership-label lookup.
        CREATE UNIQUE CLUSTERED INDEX CX_Address_Compound_Min ON #Address_Compound_Min(CompoundID);
        SELECT m.NodeID,MIN(cm.MinComponentID) AS NewComponentID
        INTO #Address_Next
        FROM #Address_Compound_Membership m
        JOIN #Address_Compound_Min cm ON cm.CompoundID=m.CompoundID
        GROUP BY m.NodeID;
        -- Loaded each iteration; NodeID supports the component-label update.
        CREATE UNIQUE CLUSTERED INDEX CX_Address_Next ON #Address_Next(NodeID);
        UPDATE c SET ComponentID=n.NewComponentID,LastChangedIteration=@AddressIteration
        OUTPUT inserted.NodeID,deleted.ComponentID,inserted.ComponentID INTO #Address_Touched(NodeID,OldComponentID,NewComponentID)
        FROM #Address_Components c JOIN #Address_Next n ON n.NodeID=c.NodeID
        WHERE c.ComponentID>n.NewComponentID;
        SET @AddressRowsUpdated=@@ROWCOUNT;
        IF @CaptureConsolidationDecisions=1
        BEGIN
            -- One witness compound per (target, absorbed) component pair; bounded by rows relabeled this iteration.
            INSERT #Address_Decision_Proposals(IterationNumber,LeftComponentID,RightComponentID,CompoundID,RightWitnessNodeID)
            SELECT @AddressIteration,w.NewComponentID,w.OldComponentID,w.CompoundID,w.NodeID
            FROM
            (
                SELECT t.NewComponentID,t.OldComponentID,cm.CompoundID,t.NodeID,
                       ROW_NUMBER() OVER(PARTITION BY t.NewComponentID,t.OldComponentID ORDER BY cm.CompoundID,t.NodeID) AS rn
                FROM #Address_Touched t
                JOIN #Address_Compound_Membership m ON m.NodeID=t.NodeID
                JOIN #Address_Compound_Min cm ON cm.CompoundID=m.CompoundID AND cm.MinComponentID=t.NewComponentID
            ) w
            WHERE w.rn=1;
            -- Left witness: a member of the same compound that held the target label before this iteration.
            UPDATE p SET LeftWitnessNodeID=x.NodeID
            FROM #Address_Decision_Proposals p
            CROSS APPLY
            (
                SELECT TOP (1) m2.NodeID
                FROM #Address_Compound_Membership m2
                JOIN #Address_Components c2 ON c2.NodeID=m2.NodeID
                LEFT JOIN #Address_Touched t2 ON t2.NodeID=m2.NodeID
                WHERE m2.CompoundID=p.CompoundID AND COALESCE(t2.OldComponentID,c2.ComponentID)=p.LeftComponentID
                ORDER BY m2.NodeID
            ) x
            WHERE p.IterationNumber=@AddressIteration;
            INSERT #Address_Label_History(IterationNumber,NodeID,OldComponentID,NewComponentID)
            SELECT @AddressIteration,NodeID,OldComponentID,NewComponentID FROM #Address_Touched;
        END;
        IF @AbortOnMaximumComponentSize=1 AND @CheckComponentSizeEachIteration=1 AND @AddressRowsUpdated>0
        BEGIN
            SELECT TOP (1) @FailureComponentID=c.ComponentID,@FailureComponentSize=COUNT_BIG(*)
            FROM #Address_Components c
            WHERE c.ComponentID IN (SELECT NewComponentID FROM #Address_Touched)
            GROUP BY c.ComponentID HAVING COUNT_BIG(*)>@MaximumComponentSizeAbort
            ORDER BY COUNT_BIG(*) DESC;
            IF @FailureComponentSize>@MaximumComponentSizeAbort
            BEGIN
                INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,Detail)
                VALUES('ADDRESS_COMPONENT_SIZE_ABORT','HIGH',CONCAT('Address component ',@FailureComponentID,' reached ',@FailureComponentSize,' nodes during iteration ',@AddressIteration,'; labels are preserved unconverged in #Address_Components.'));
                INSERT #Address_Consolidation_Decisions(EntityType,DecisionScope,DecisionEffect,LeftComponentID,RightComponentID,MatchReason,
                    ComponentConsolidationDecision,ComponentConsolidationDecisionReason,HasConflict,ContradictingValueCount,IterationNumber,AffectedObservationCount)
                VALUES('ADDRESS','COMPONENT','PROCESSING_STOPPED',@FailureComponentID,@FailureComponentID,'COMPONENT_SIZE_LIMIT',
                    'CONSOLIDATION_NOT_COMPLETED','MAXIMUM_COMPONENT_SIZE_EXCEEDED',0,0,@AddressIteration,@FailureComponentSize);
                SET @FailureState=CONCAT('Address labels after iteration ',@AddressIteration,' (not converged)');
                THROW 51039, 'Address component exceeded @MaximumComponentSizeAbort during propagation.', 1;
            END;
        END;
        SET @PhaseEnd=SYSDATETIME();
        INSERT #Entity_Resolution_Iteration_Performance
        (IterationType,AddressIteration,StartTime,EndTime,ElapsedMilliseconds,RowsUpdated)
        VALUES('ADDRESS',@AddressIteration,@IterationStart,@PhaseEnd,DATEDIFF_BIG(MILLISECOND,@IterationStart,@PhaseEnd),@AddressRowsUpdated);
        RAISERROR('Address iteration %d updated %I64d component labels.',0,1,@AddressIteration,@AddressRowsUpdated) WITH NOWAIT;
        DROP TABLE #Address_Next;
        DROP TABLE #Address_Compound_Min;
    END;
    IF @AddressRowsUpdated>0
    BEGIN
        INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,Detail)
        VALUES('ADDRESS_ITERATION_LIMIT','HIGH',CONCAT('Address components did not converge within configured iteration limit ',@MaximumIterations,'.'));
        INSERT #Address_Consolidation_Decisions(EntityType,DecisionScope,DecisionEffect,MatchReason,
            ComponentConsolidationDecision,ComponentConsolidationDecisionReason,HasConflict,ContradictingValueCount,IterationNumber,AffectedObservationCount)
        VALUES('ADDRESS','RUN','PROCESSING_STOPPED','ITERATION_LIMIT',
            'CONSOLIDATION_NOT_COMPLETED','ITERATION_LIMIT_REACHED',0,0,@AddressIteration,@AddressRowsUpdated);
        SET @FailureState=CONCAT('Address labels after iteration ',@AddressIteration,' (not converged)');
        THROW 51017, 'Address component processing did not converge within @MaximumIterations.', 1;
    END;
    SELECT
        c.ComponentID,
        COUNT(DISTINCT NULLIF(n.Element_Unit,'')) AS DistinctUnitCount,
        COUNT(DISTINCT NULLIF(n.Element_City,'')) AS DistinctCityCount,
        COUNT(DISTINCT NULLIF(n.Element_County,'')) AS DistinctCountyCount,
        COUNT(DISTINCT NULLIF(n.Element_State,'')) AS DistinctStateCount,
        COUNT(DISTINCT NULLIF(n.Element_ZIP,'')) AS DistinctZIPCount,
        COUNT(DISTINCT NULLIF(n.Element_ZIP5,'')) AS DistinctZIP5Count
    INTO #Address_Component_ElementCounts
    FROM #Address_Components c JOIN #Address_Nodes n ON n.NodeID=c.NodeID
    GROUP BY c.ComponentID;
    -- ComponentID is the Address conflict aggregation key.
    CREATE UNIQUE CLUSTERED INDEX CX_Address_ElementCounts ON #Address_Component_ElementCounts(ComponentID);

    CREATE TABLE #Address_Conflicts
    (
        ComponentID bigint NOT NULL,
        ConflictType varchar(48) NOT NULL,
        ContradictingValueCount bigint NOT NULL,
        PRIMARY KEY(ComponentID,ConflictType)
    );
    INSERT #Address_Conflicts
    SELECT ComponentID,'ADDRESS_UNIT_CONFLICT',DistinctUnitCount FROM #Address_Component_ElementCounts WHERE DistinctUnitCount>1
    UNION ALL SELECT ComponentID,'ADDRESS_CITY_CONFLICT',DistinctCityCount FROM #Address_Component_ElementCounts WHERE DistinctCityCount>1
    UNION ALL SELECT ComponentID,'ADDRESS_COUNTY_CONFLICT',DistinctCountyCount FROM #Address_Component_ElementCounts WHERE DistinctCountyCount>1
    UNION ALL SELECT ComponentID,'ADDRESS_STATE_CONFLICT',DistinctStateCount FROM #Address_Component_ElementCounts WHERE DistinctStateCount>1
    UNION ALL SELECT ComponentID,'ADDRESS_ZIP_CONFLICT',DistinctZIPCount FROM #Address_Component_ElementCounts WHERE DistinctZIPCount>1
    UNION ALL SELECT ComponentID,'ADDRESS_ZIP5_CONFLICT',DistinctZIP5Count FROM #Address_Component_ElementCounts WHERE DistinctZIP5Count>1;

    CREATE TABLE #Address_Conflict_Values
    (
        ComponentID bigint NOT NULL,
        ConflictType varchar(48) NOT NULL,
        ValueHash binary(32) NOT NULL,
        SourceSystem varchar(8) NOT NULL,
        SourceRowID bigint NOT NULL,
        AddressRole varchar(16) NOT NULL,
        SourceColumn sysname NOT NULL,
        PRIMARY KEY(ComponentID,ConflictType,ValueHash,SourceSystem,SourceRowID,AddressRole,SourceColumn)
    );
    INSERT #Address_Conflict_Values(ComponentID,ConflictType,ValueHash,SourceSystem,SourceRowID,AddressRole,SourceColumn)
    SELECT DISTINCT c.ComponentID,v.ConflictType,
           HASHBYTES('SHA2_256',CONVERT(varbinary(4000),CONCAT(v.ConflictType,'|',v.ConflictValue))),
           n.SourceSystem,n.SourceRowID,n.AddressRole,n.SourceColumn
    FROM #Address_Nodes n
    JOIN #Address_Components c ON c.NodeID=n.NodeID
    CROSS APPLY (VALUES
        ('ADDRESS_UNIT_CONFLICT',NULLIF(n.Element_Unit,'')),
        ('ADDRESS_CITY_CONFLICT',NULLIF(n.Element_City,'')),
        ('ADDRESS_COUNTY_CONFLICT',NULLIF(n.Element_County,'')),
        ('ADDRESS_STATE_CONFLICT',NULLIF(n.Element_State,'')),
        ('ADDRESS_ZIP_CONFLICT',NULLIF(n.Element_ZIP,'')),
        ('ADDRESS_ZIP5_CONFLICT',NULLIF(n.Element_ZIP5,''))
    ) v(ConflictType,ConflictValue)
    JOIN #Address_Conflicts f ON f.ComponentID=c.ComponentID AND f.ConflictType=v.ConflictType
    WHERE v.ConflictValue IS NOT NULL;

    SELECT c.ComponentID,
        CONVERT(bit,1) AS HasAddressConflict,
        CONCAT(CASE WHEN COUNT_BIG(*)>1 THEN 'MULTIPLE_ADDRESS_CONFLICTS|' ELSE '' END,
            STUFF((SELECT '|' + x.ConflictType FROM #Address_Conflicts x WHERE x.ComponentID=c.ComponentID ORDER BY x.ConflictType FOR XML PATH(''),TYPE).value('.','varchar(1000)'),1,1,'')) AS AddressConflictTypes,
        COUNT_BIG(*) AS ConflictCount
    INTO #Address_Conflict_Summary
    FROM #Address_Conflicts c
    GROUP BY c.ComponentID;
    -- ComponentID is the conflict propagation lookup key.
    CREATE UNIQUE CLUSTERED INDEX CX_Address_Conflict_Summary ON #Address_Conflict_Summary(ComponentID);

        SELECT c.ComponentID,MIN(c.NodeID) AS RepresentativeNodeID,COUNT_BIG(*) AS NodeCount,
            COUNT(DISTINCT n.CanonicalAddressHash) AS DistinctAddressCount,
            MAX(c.LastChangedIteration) AS LastChangedIteration,
            COUNT(DISTINCT CONCAT(n.SourceSystem,':',CONVERT(varchar(20),n.SourceRowID))) AS DistinctSourceRowCount,
           SUM(CASE WHEN n.SourceSystem='SRC_A' THEN 1 ELSE 0 END) AS SrcANodeCount,
           SUM(CASE WHEN n.SourceSystem='SRC_B' THEN 1 ELSE 0 END) AS SrcBNodeCount
    INTO #Address_Entities
    FROM #Address_Components c JOIN #Address_Nodes n ON n.NodeID=c.NodeID
    GROUP BY c.ComponentID
    HAVING EXISTS
    (
        SELECT 1
        FROM #Address_Components ec
        JOIN #Address_Compound_Membership em ON em.NodeID=ec.NodeID
        WHERE ec.ComponentID=c.ComponentID
    );
    -- ComponentID maps consolidated observations before deterministic EntityID assignment.
    CREATE UNIQUE CLUSTERED INDEX CX_Address_Entities_Component ON #Address_Entities(ComponentID);
    ALTER TABLE #Address_Entities ADD EntityID bigint NULL;
    ;WITH RankedAddressEntities AS
    (
        SELECT ComponentID,ROW_NUMBER() OVER(ORDER BY RepresentativeNodeID) AS EntityID
        FROM #Address_Entities
    )
    UPDATE e SET EntityID=r.EntityID
    FROM #Address_Entities e JOIN RankedAddressEntities r ON r.ComponentID=e.ComponentID;
    -- EntityID is the downstream bridge and SRC_A/SRC_B match lookup key.
    CREATE UNIQUE NONCLUSTERED INDEX UX_Address_Entities_ID ON #Address_Entities(EntityID);
    IF @CollectPerformanceMetrics=1
        INSERT #Entity_Resolution_Performance
        (PhaseName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,ObservationNodeCount,CompoundCount,MembershipCount,ComponentCount,LargestComponentSize)
        VALUES(@PhaseName,@PhaseStart,SYSDATETIME(),(DATEDIFF_BIG(MILLISECOND,@PhaseStart,SYSDATETIME()) / 60000.0),
            (SELECT COUNT_BIG(*) FROM #Address_Components WHERE ComponentID<>NodeID),
            (SELECT COUNT_BIG(*) FROM #Address_Nodes),(SELECT COUNT_BIG(*) FROM #Address_Compounds_Distinct),
            (SELECT COUNT_BIG(*) FROM #Address_Compound_Membership),(SELECT COUNT_BIG(*) FROM #Address_Entities),
            (SELECT MAX(NodeCount) FROM #Address_Entities));

    IF @CollectPerformanceMetrics=1
    BEGIN
        SET @TelemetryStage='Address post-ID audit and summaries'; SET @TelemetryStart=SYSDATETIME();
        INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
        RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
    END;
    -- Approved merges. Lineage comes from the two witness observations that share the compound.
    INSERT #Address_Consolidation_Decisions
    (
        EntityType,DecisionScope,DecisionEffect,LeftComponentID,RightComponentID,CompoundType,CanonicalCompoundType,LeftOriginalCompoundType,RightOriginalCompoundType,
        LeftAddressRole,RightAddressRole,LeftSourceSystem,RightSourceSystem,LeftSourceRowID,RightSourceRowID,LeftWitnessNodeID,RightWitnessNodeID,CompoundHash,MatchReason,
        ComponentConsolidationDecision,ComponentConsolidationDecisionReason,HasConflict,ConflictType,ContradictingValueCount,IterationNumber,
        FinalComponentID,FinalComponentConflictTypes
    )
    SELECT 'ADDRESS','PAIR','MERGED',p.LeftComponentID,p.RightComponentID,d.CompoundType,d.CompoundType,
           ml.OriginalCompoundType,mr.OriginalCompoundType,ln.AddressRole,rn.AddressRole,
           ln.SourceSystem,rn.SourceSystem,ln.SourceRowID,rn.SourceRowID,p.LeftWitnessNodeID,p.RightWitnessNodeID,d.CompoundHash,
           CASE d.CompoundType WHEN 'CANONICAL_ADDRESS' THEN 'MATCHED_BY_CANONICAL_ADDRESS' ELSE 'MATCHED_BY_ADDRESS_COMPOUND' END,
           'CONSOLIDATION_APPROVED','ELIGIBLE_COMPOUND_MATCH',0,NULL,0,p.IterationNumber,
           fc.ComponentID,cs.AddressConflictTypes
    FROM #Address_Decision_Proposals p
    JOIN #Address_Compounds_Distinct d ON d.CompoundID=p.CompoundID
    JOIN #Address_Compound_Membership mr ON mr.CompoundID=p.CompoundID AND mr.NodeID=p.RightWitnessNodeID
    JOIN #Address_Nodes rn ON rn.NodeID=p.RightWitnessNodeID
    LEFT JOIN #Address_Compound_Membership ml ON ml.CompoundID=p.CompoundID AND ml.NodeID=p.LeftWitnessNodeID
    LEFT JOIN #Address_Nodes ln ON ln.NodeID=p.LeftWitnessNodeID
    JOIN #Address_Components fc ON fc.NodeID=p.LeftComponentID
    LEFT JOIN #Address_Conflict_Summary cs ON cs.ComponentID=fc.ComponentID;

    /*
    Decision-time conflict attribution.
    WITNESS_EDGE compares the two observations that share the compound. DECISION_GROUPS compares every observation
    holding either label just before the merge (reconstructed from #Address_Label_History); it runs only for
    final components that have conflicts and no more than @DecisionTimeConflictMaxComponentNodes nodes.
    A conflict type is attributed when the merge yields more distinct values than either side had alone.
    */
    CREATE TABLE #Address_Decision_Group_Nodes
    (
        ProposedConsolidationID bigint NOT NULL,
        AttributionLevel varchar(8) NOT NULL,
        Side char(1) NOT NULL,
        NodeID bigint NOT NULL,
        PRIMARY KEY(ProposedConsolidationID,AttributionLevel,NodeID)
    );
    INSERT #Address_Decision_Group_Nodes(ProposedConsolidationID,AttributionLevel,Side,NodeID)
    SELECT ProposedConsolidationID,'EDGE','L',LeftWitnessNodeID FROM #Address_Consolidation_Decisions
    WHERE DecisionScope='PAIR' AND FinalComponentConflictTypes IS NOT NULL AND LeftWitnessNodeID IS NOT NULL
    UNION ALL
    SELECT ProposedConsolidationID,'EDGE','R',RightWitnessNodeID FROM #Address_Consolidation_Decisions
    WHERE DecisionScope='PAIR' AND FinalComponentConflictTypes IS NOT NULL AND RightWitnessNodeID IS NOT NULL;
    INSERT #Address_Decision_Group_Nodes(ProposedConsolidationID,AttributionLevel,Side,NodeID)
    SELECT d.ProposedConsolidationID,'GROUP',CASE WHEN lab.Label=d.LeftComponentID THEN 'L' ELSE 'R' END,c.NodeID
    FROM #Address_Consolidation_Decisions d
    JOIN #Address_Entities e ON e.ComponentID=d.FinalComponentID AND e.NodeCount<=@DecisionTimeConflictMaxComponentNodes
    JOIN #Address_Components c ON c.ComponentID=d.FinalComponentID
    CROSS APPLY
    (
        SELECT COALESCE((SELECT TOP (1) h.NewComponentID FROM #Address_Label_History h
                         WHERE h.NodeID=c.NodeID AND h.IterationNumber<d.IterationNumber ORDER BY h.IterationNumber DESC),c.NodeID) AS Label
    ) lab
    WHERE d.DecisionScope='PAIR' AND d.FinalComponentConflictTypes IS NOT NULL AND lab.Label IN (d.LeftComponentID,d.RightComponentID);

    SELECT g.ProposedConsolidationID,g.AttributionLevel,v.ConflictType
    INTO #Address_Decision_Conflicts
    FROM #Address_Decision_Group_Nodes g
    JOIN #Address_Nodes n ON n.NodeID=g.NodeID
    CROSS APPLY (VALUES
        ('ADDRESS_UNIT_CONFLICT',NULLIF(n.Element_Unit,'')),
        ('ADDRESS_CITY_CONFLICT',NULLIF(n.Element_City,'')),
        ('ADDRESS_COUNTY_CONFLICT',NULLIF(n.Element_County,'')),
        ('ADDRESS_STATE_CONFLICT',NULLIF(n.Element_State,'')),
        ('ADDRESS_ZIP_CONFLICT',NULLIF(n.Element_ZIP,'')),
        ('ADDRESS_ZIP5_CONFLICT',NULLIF(n.Element_ZIP5,''))
    ) v(ConflictType,ConflictValue)
    WHERE v.ConflictValue IS NOT NULL
    GROUP BY g.ProposedConsolidationID,g.AttributionLevel,v.ConflictType
    HAVING COUNT(DISTINCT v.ConflictValue)>1
       AND COUNT(DISTINCT v.ConflictValue)>COUNT(DISTINCT CASE WHEN g.Side='L' THEN v.ConflictValue END)
       AND COUNT(DISTINCT v.ConflictValue)>COUNT(DISTINCT CASE WHEN g.Side='R' THEN v.ConflictValue END);

    UPDATE d SET
        EdgeConflictTypes=STUFF((SELECT '|'+x.ConflictType FROM #Address_Decision_Conflicts x
            WHERE x.ProposedConsolidationID=d.ProposedConsolidationID AND x.AttributionLevel='EDGE' ORDER BY x.ConflictType FOR XML PATH(''),TYPE).value('.','varchar(400)'),1,1,''),
        DecisionConflictTypes=STUFF((SELECT '|'+x.ConflictType FROM #Address_Decision_Conflicts x
            WHERE x.ProposedConsolidationID=d.ProposedConsolidationID AND x.AttributionLevel='GROUP' ORDER BY x.ConflictType FOR XML PATH(''),TYPE).value('.','varchar(400)'),1,1,''),
        ConflictAttribution=CASE WHEN d.FinalComponentConflictTypes IS NULL THEN 'COMPONENT_CONFLICT_FREE'
            WHEN EXISTS(SELECT 1 FROM #Address_Decision_Group_Nodes g WHERE g.ProposedConsolidationID=d.ProposedConsolidationID AND g.AttributionLevel='GROUP') THEN 'DECISION_GROUPS'
            ELSE 'WITNESS_EDGE' END
    FROM #Address_Consolidation_Decisions d
    WHERE d.DecisionScope='PAIR';
    UPDATE d SET
        ConflictType=a.AttributedTypes,
        HasConflict=CONVERT(bit,CASE WHEN a.AttributedTypes IS NULL THEN 0 ELSE 1 END),
        ContradictingValueCount=CASE WHEN a.AttributedTypes IS NULL THEN 0 ELSE LEN(a.AttributedTypes)-LEN(REPLACE(a.AttributedTypes,'|',''))+1 END,
        ComponentConsolidationDecision=CASE WHEN a.AttributedTypes IS NULL THEN 'CONSOLIDATION_APPROVED' ELSE 'CONSOLIDATION_APPROVED_WITH_CONFLICT' END,
        ComponentConsolidationDecisionReason=CASE WHEN a.AttributedTypes IS NULL THEN 'ELIGIBLE_COMPOUND_MATCH' ELSE 'ELIGIBLE_COMPOUND_MATCH_WITH_ADDRESS_CONFLICT' END
    FROM #Address_Consolidation_Decisions d
    CROSS APPLY (VALUES(CASE d.ConflictAttribution WHEN 'DECISION_GROUPS' THEN d.DecisionConflictTypes WHEN 'WITNESS_EDGE' THEN d.EdgeConflictTypes END)) a(AttributedTypes)
    WHERE d.DecisionScope='PAIR';

    -- Rejected candidates use NodeID as an audit partition when no eligible component exists.
    IF @CaptureConsolidationDecisions=1 AND @DiagnosticLevel>=2
    BEGIN
        ;WITH RejectedValues AS
        (
            SELECT CompoundType,CompoundHash,CompoundValue,MAX(AddressClassification) AS AddressClassification
            FROM #Address_Compounds WHERE MatchEligibility=0
            GROUP BY CompoundType,CompoundHash,CompoundValue
        ),
        PerComponent AS
        (
            SELECT r.CompoundType,r.CompoundHash,r.AddressClassification,COALESCE(fc.ComponentID,c.NodeID) AS ComponentID,MIN(c.NodeID) AS WitnessNodeID,MAX(c.NodeID) AS LastWitnessNodeID,
                COUNT(DISTINCT c.NodeID) AS MemberCount
            FROM RejectedValues r
            JOIN #Address_Compounds c ON c.CompoundType=r.CompoundType AND c.CompoundHash=r.CompoundHash AND c.CompoundValue=r.CompoundValue
            LEFT JOIN #Address_Components fc ON fc.NodeID=c.NodeID
            GROUP BY r.CompoundType,r.CompoundHash,r.AddressClassification,COALESCE(fc.ComponentID,c.NodeID)
        ),
        Ranked AS
        (
            SELECT p.*,
                MIN(p.ComponentID) OVER(PARTITION BY p.CompoundType,p.CompoundHash) AS LeftComponentID,
                FIRST_VALUE(p.WitnessNodeID) OVER(PARTITION BY p.CompoundType,p.CompoundHash ORDER BY p.ComponentID) AS LeftWitnessNodeID,
                COUNT_BIG(*) OVER(PARTITION BY p.CompoundType,p.CompoundHash) AS ComponentCount,
                SUM(p.MemberCount) OVER(PARTITION BY p.CompoundType,p.CompoundHash) AS TotalMembers
            FROM PerComponent p
        )
        INSERT #Address_Consolidation_Decisions
        (
            EntityType,DecisionScope,DecisionEffect,LeftComponentID,RightComponentID,CompoundType,CanonicalCompoundType,
            LeftAddressRole,RightAddressRole,LeftSourceSystem,RightSourceSystem,LeftSourceRowID,RightSourceRowID,LeftWitnessNodeID,RightWitnessNodeID,
            CompoundHash,MatchReason,ComponentConsolidationDecision,ComponentConsolidationDecisionReason,HasConflict,ContradictingValueCount,IterationNumber,
            AffectedObservationCount
        )
        SELECT 'ADDRESS','COMPOUND',CASE WHEN r.ComponentCount>1 THEN 'BLOCKED' ELSE 'NO_EFFECT' END,
            r.LeftComponentID,r.ComponentID,r.CompoundType,r.CompoundType,
            ln.AddressRole,rn.AddressRole,ln.SourceSystem,rn.SourceSystem,ln.SourceRowID,rn.SourceRowID,r.LeftWitnessNodeID,rn.NodeID,
            r.CompoundHash,'ADDRESS_GOVERNANCE_REJECTED',
            CASE WHEN r.AddressClassification='QUARANTINED' THEN 'CONSOLIDATION_REJECTED_QUARANTINED_COMPOUND' ELSE 'CONSOLIDATION_REJECTED_INELIGIBLE_COMPOUND' END,
            CASE WHEN r.AddressClassification='QUARANTINED' THEN 'ELEMENT_QUARANTINED' ELSE 'HIGH_FREQUENCY_NOT_MATCH_ELIGIBLE' END,
            0,0,0,r.TotalMembers
        FROM Ranked r
        JOIN #Address_Nodes ln ON ln.NodeID=r.LeftWitnessNodeID
        JOIN #Address_Nodes rn ON rn.NodeID=CASE WHEN r.ComponentCount=1 THEN r.LastWitnessNodeID ELSE r.WitnessNodeID END
        WHERE (r.ComponentCount>1 AND r.ComponentID<>r.LeftComponentID)
           OR (r.ComponentCount=1 AND r.TotalMembers>1 AND @DiagnosticLevel>=3);
    END;

    -- Compounds that were never constructed, counted per compound type and reason (no per-observation rows).
    IF @CaptureConsolidationDecisions=1 AND @DiagnosticLevel>=1
    BEGIN
        SELECT v.CompoundType,rsn.ConstructionReason,COUNT_BIG(*) AS AffectedObservationCount
        INTO #Address_Compound_Construction_Audit
        FROM #Address_Nodes n
        CROSS APPLY (VALUES
            ('SN_SA_ZIP5',CASE WHEN n.CanonicalAddressHash IS NOT NULL THEN 1 ELSE 0 END,1)
        ) v(CompoundType,IsComplete,RequiresZIP)
        CROSS APPLY (VALUES(LEFT(REPLACE(REPLACE(REPLACE(UPPER(LTRIM(RTRIM(n.RawZIP))),'-',''),' ',''),CHAR(9),''),5))) z(RawZIP5)
        CROSS APPLY (VALUES(
            CASE WHEN v.IsComplete=1 THEN 'COMPOUND_CONSTRUCTED'
                 WHEN n.UnitNormalizationStatus IN ('CONFLICTING_UNIT','INVALID_UNIT') THEN n.UnitNormalizationStatus
                 WHEN n.StreetLine IS NULL AND NULLIF(LTRIM(RTRIM(n.RawStreetLine)),'') IS NOT NULL THEN 'EXCLUDED_ADDRESS_VALUE'
                 WHEN v.RequiresZIP=1 AND n.Element_ZIP5 IS NULL
                      AND EXISTS(SELECT 1 FROM @ValuePolicy p WHERE p.PolicyDomain='ZIP5_PLACEHOLDER' AND p.MatchType='EXACT' AND p.PolicyValue=z.RawZIP5) THEN 'ZIP_PLACEHOLDER'
                 ELSE 'MISSING_REQUIRED_ELEMENT' END)) rsn(ConstructionReason)
        WHERE NULLIF(LTRIM(RTRIM(n.RawStreetLine)),'') IS NOT NULL
           OR NULLIF(LTRIM(RTRIM(n.RawStreetNumber)),'') IS NOT NULL
           OR NULLIF(LTRIM(RTRIM(n.RawStreetText)),'') IS NOT NULL
        GROUP BY v.CompoundType,rsn.ConstructionReason;

        INSERT #Address_Consolidation_Decisions
        (EntityType,DecisionScope,DecisionEffect,CompoundType,CanonicalCompoundType,MatchReason,ComponentConsolidationDecision,
         ComponentConsolidationDecisionReason,HasConflict,ContradictingValueCount,IterationNumber,AffectedObservationCount)
        SELECT 'ADDRESS','AGGREGATE','NOT_CONSTRUCTED',CompoundType,CompoundType,ConstructionReason,'CONSOLIDATION_REJECTED_INCOMPLETE_COMPOUND',
            'MISSING_REQUIRED_ELEMENT',0,0,0,AffectedObservationCount
        FROM #Address_Compound_Construction_Audit
        WHERE ConstructionReason<>'COMPOUND_CONSTRUCTED';
    END;

        INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,SourceSystem,SourceRowID,ProtectedValueHash,Detail)
        SELECT v.ConflictType,'WARNING',v.SourceSystem,v.SourceRowID,v.ValueHash,
               CONCAT('Address component ',v.ComponentID,' has ',c.ContradictingValueCount,' distinct values in ',v.AddressRole,'.',v.SourceColumn,'; plaintext values remain only in #Address_Nodes.')
        FROM #Address_Conflict_Values v JOIN #Address_Conflicts c ON c.ComponentID=v.ComponentID AND c.ConflictType=v.ConflictType;

    IF EXISTS(SELECT 1 FROM #Address_Entities WHERE NodeCount>@MaximumComponentSizeAbort) AND @AbortOnMaximumComponentSize=1
    BEGIN
        INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,Detail)
        SELECT 'ADDRESS_COMPONENT_SIZE_ABORT','HIGH',CONCAT('Address component ',ComponentID,' exceeded the configured maximum node count.')
        FROM #Address_Entities WHERE NodeCount>@MaximumComponentSizeAbort;
        INSERT #Address_Consolidation_Decisions(EntityType,DecisionScope,DecisionEffect,LeftComponentID,RightComponentID,MatchReason,
            ComponentConsolidationDecision,ComponentConsolidationDecisionReason,HasConflict,ContradictingValueCount,IterationNumber,AffectedObservationCount,FinalComponentID)
        SELECT 'ADDRESS','COMPONENT','PROCESSING_STOPPED',ComponentID,ComponentID,'COMPONENT_SIZE_LIMIT',
            'CONSOLIDATION_NOT_COMPLETED','MAXIMUM_COMPONENT_SIZE_EXCEEDED',0,0,@AddressIteration,NodeCount,ComponentID
        FROM #Address_Entities WHERE NodeCount>@MaximumComponentSizeAbort;
        SELECT TOP (1) @FailureComponentID=ComponentID,@FailureComponentSize=NodeCount FROM #Address_Entities ORDER BY NodeCount DESC;
        SET @FailureState='Address components converged; entities assigned';
        THROW 51018, 'Address component exceeded @MaximumComponentSizeAbort.', 1;
    END;
    INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,Detail)
    SELECT 'ADDRESS_COMPONENT_SIZE_WARNING','WARNING',CONCAT('Address component ',ComponentID,' exceeded the configured warning node count.')
    FROM #Address_Entities WHERE NodeCount>@MaximumComponentSizeWarning;

    CREATE TABLE #Entity_Component_Audit
    (
        EntityType varchar(16) NOT NULL,
        ComponentID bigint NOT NULL,
        EntityID bigint NOT NULL,
        NodeCount bigint NOT NULL,
        DistinctSourceRowCount bigint NOT NULL,
        SrcANodeCount bigint NOT NULL,
        SrcBNodeCount bigint NOT NULL,
        CompoundMembershipCount bigint NOT NULL,
        DistinctCompoundTypeCount int NOT NULL,
        ConflictCount bigint NOT NULL,
        MaximumCompoundFrequency bigint NOT NULL,
        LargestCompoundType varchar(40) NULL,
        LargestCompoundFrequency bigint NOT NULL,
        MaximumNodeDegree bigint NOT NULL,
        DistinctSSNCount bigint NOT NULL,
        DistinctDOBCount bigint NOT NULL,
        DistinctEmailCount bigint NOT NULL,
        DistinctTelephoneCount bigint NOT NULL,
        DistinctAddressCount bigint NOT NULL,
        DistinctPersonRoleCount bigint NOT NULL,
        ApprovedConsolidationCount bigint NOT NULL,
        ApprovedWithConflictCount bigint NOT NULL,
        RejectedConsolidationCount bigint NOT NULL,
        ComponentCreatedIteration int NOT NULL,
        LastChangedIteration int NOT NULL,
        ResolutionStatus varchar(32) NOT NULL,
        ResolutionReason varchar(1000) NOT NULL,
        SourceRowRoleCollisionCount bigint NOT NULL,
        PRIMARY KEY(EntityType,ComponentID)
    );
    ;WITH ComponentCompoundStats AS
    (
        SELECT c.ComponentID,d.CompoundType,COUNT_BIG(*) AS MembershipCount
        FROM #Address_Components c
        JOIN #Address_Compound_Membership m ON m.NodeID=c.NodeID
        JOIN #Address_Compounds_Distinct d ON d.CompoundID=m.CompoundID
        GROUP BY c.ComponentID,d.CompoundType
    ),
    LargestCompound AS
    (
        SELECT ComponentID,CompoundType,MembershipCount,
               ROW_NUMBER() OVER(PARTITION BY ComponentID ORDER BY MembershipCount DESC,CompoundType) AS rn
        FROM ComponentCompoundStats
    )
    INSERT #Entity_Component_Audit
    SELECT 'ADDRESS',e.ComponentID,e.EntityID,e.NodeCount,e.DistinctSourceRowCount,e.SrcANodeCount,e.SrcBNodeCount,
           COALESCE(cs.MembershipCount,0),COALESCE(cs.DistinctCompoundTypeCount,0),COALESCE(cf.ConflictCount,0),
           COALESCE(cs.MaximumCompoundFrequency,0),lc.CompoundType,COALESCE(lc.MembershipCount,0),COALESCE(cs.MaximumCompoundFrequency,0),
           0,0,0,0,e.DistinctAddressCount,0,
           COALESCE(dc.ApprovedCount,0),COALESCE(dc.ApprovedConflictCount,0),COALESCE(dc.RejectedCount,0),0,e.LastChangedIteration,
           CASE WHEN cf.ComponentID IS NOT NULL THEN 'RESOLVED_WITH_CONFLICTS'
                WHEN e.NodeCount>@MaximumComponentSizeWarning THEN 'RESOLVED_WITH_WARNINGS' ELSE 'RESOLVED' END,
           CASE WHEN cf.ComponentID IS NOT NULL THEN cf.AddressConflictTypes
                WHEN e.NodeCount>@MaximumComponentSizeWarning THEN 'COMPONENT_SIZE_WARNING' ELSE 'TRANSITIVE_ADDRESS_COMPOUNDS' END,
           CONVERT(bigint,0)
    FROM #Address_Entities e
    LEFT JOIN #Address_Conflict_Summary cf ON cf.ComponentID=e.ComponentID
    LEFT JOIN (SELECT ComponentID,SUM(MembershipCount) MembershipCount,COUNT(DISTINCT CompoundType) DistinctCompoundTypeCount,MAX(MembershipCount) MaximumCompoundFrequency FROM ComponentCompoundStats GROUP BY ComponentID) cs ON cs.ComponentID=e.ComponentID
    LEFT JOIN LargestCompound lc ON lc.ComponentID=e.ComponentID AND lc.rn=1
        LEFT JOIN (SELECT cm.ComponentID,SUM(CASE WHEN d.ComponentConsolidationDecision='CONSOLIDATION_APPROVED' THEN 1 ELSE 0 END) ApprovedCount,
                 SUM(CASE WHEN d.ComponentConsolidationDecision='CONSOLIDATION_APPROVED_WITH_CONFLICT' THEN 1 ELSE 0 END) ApprovedConflictCount,
                 SUM(CASE WHEN d.ComponentConsolidationDecision LIKE 'CONSOLIDATION_REJECTED_%' THEN 1 ELSE 0 END) RejectedCount
             FROM #Address_Consolidation_Decisions d JOIN #Address_Components cm ON cm.NodeID=d.LeftComponentID
             GROUP BY cm.ComponentID) dc ON dc.ComponentID=e.ComponentID
    GROUP BY e.ComponentID,e.EntityID,e.NodeCount,e.DistinctSourceRowCount,e.SrcANodeCount,e.SrcBNodeCount,
             e.DistinctAddressCount,e.LastChangedIteration,
             cs.MembershipCount,cs.DistinctCompoundTypeCount,cs.MaximumCompoundFrequency,cf.ConflictCount,cf.ComponentID,cf.AddressConflictTypes,
             lc.CompoundType,lc.MembershipCount,dc.ApprovedCount,dc.ApprovedConflictCount,dc.RejectedCount;

    /* DESIGN-LEVEL TEST: unit/ZIP identity boundaries. REGRESSION mode checks the real pipeline. */
    DECLARE @SyntheticAddressNodes TABLE
    (
        NodeID int NOT NULL PRIMARY KEY,
        AddressRole varchar(16) NOT NULL,
        StreetNumber varchar(16) NOT NULL,
        StreetAddress varchar(32) NOT NULL,
        UnitValue varchar(16) NOT NULL,
        CityValue varchar(16) NOT NULL,
        StateValue varchar(2) NOT NULL,
        ZIP5 varchar(5) NOT NULL
    );
    INSERT @SyntheticAddressNodes VALUES
        (1,'PROPERTY','10','OAK ROAD','UNIT 1','CITY A','AA','11111'),
        (2,'MAILING','10','OAK ROAD','UNIT 2','CITY A','BB','22222'),
        (3,'BILLING','10','OAK ROAD','UNIT 3','CITY B','BB','33333');
    DECLARE @SyntheticAddressMembership TABLE
    (
        NodeID int NOT NULL,
        CompoundType varchar(24) NOT NULL,
        CompoundValue varchar(256) NOT NULL,
        PRIMARY KEY(NodeID,CompoundType)
    );
    INSERT @SyntheticAddressMembership(NodeID,CompoundType,CompoundValue)
    SELECT n.NodeID,v.CompoundType,v.CompoundValue
    FROM @SyntheticAddressNodes n
    CROSS APPLY (VALUES
        ('SN_SA_ZIP5',CONCAT('SN=',LEN(n.StreetNumber),':',n.StreetNumber,'|SA=',LEN(n.StreetAddress),':',n.StreetAddress,
            '|UNIT=',LEN(n.UnitValue),':',n.UnitValue,'|ZIP5=',LEN(n.ZIP5),':',n.ZIP5))
    ) v(CompoundType,CompoundValue);
    DECLARE @SyntheticAddressComponents TABLE(NodeID int NOT NULL PRIMARY KEY,ComponentID int NOT NULL);
    INSERT @SyntheticAddressComponents SELECT NodeID,NodeID FROM @SyntheticAddressNodes;
    DECLARE @SyntheticAddressChanged int=1,@SyntheticAddressIteration int=0;
    WHILE @SyntheticAddressChanged>0 AND @SyntheticAddressIteration<10
    BEGIN
        SET @SyntheticAddressIteration+=1;
        ;WITH CompoundMinimum AS
        (
            SELECT m.CompoundType,m.CompoundValue,MIN(c.ComponentID) AS MinComponentID
            FROM @SyntheticAddressMembership m JOIN @SyntheticAddressComponents c ON c.NodeID=m.NodeID
            GROUP BY m.CompoundType,m.CompoundValue
        ),
        NodeMinimum AS
        (
            SELECT m.NodeID,MIN(cm.MinComponentID) AS NewComponentID
            FROM @SyntheticAddressMembership m JOIN CompoundMinimum cm
              ON cm.CompoundType=m.CompoundType AND cm.CompoundValue=m.CompoundValue
            GROUP BY m.NodeID
        )
        UPDATE c SET ComponentID=n.NewComponentID
        FROM @SyntheticAddressComponents c JOIN NodeMinimum n ON n.NodeID=c.NodeID
        WHERE c.ComponentID>n.NewComponentID;
        SET @SyntheticAddressChanged=@@ROWCOUNT;
    END;
    IF (SELECT COUNT(DISTINCT ComponentID) FROM @SyntheticAddressComponents)<>3
       OR (SELECT COUNT(DISTINCT AddressRole) FROM @SyntheticAddressNodes)<>3
       OR (SELECT COUNT(DISTINCT UnitValue) FROM @SyntheticAddressNodes)<>3
       OR (SELECT COUNT(DISTINCT CityValue) FROM @SyntheticAddressNodes)<>2
       OR (SELECT COUNT(DISTINCT StateValue) FROM @SyntheticAddressNodes)<>2
       OR (SELECT COUNT(DISTINCT ZIP5) FROM @SyntheticAddressNodes)<>3
        THROW 51020, 'Synthetic Address unit/ZIP identity boundary test failed.', 1;
    -- 51021 was removed: it re-counted the fixture's own distinct values and could not fail.
    INSERT #Entity_Resolution_Test_Results(TestLevel,TestName,TestStatus,Detail)
    VALUES('DESIGN','Address unit/ZIP identity boundaries across source roles','PASS','Simplified model; see IMPLEMENTATION tests in REGRESSION mode.');
    SET @TelemetryRows=@@ROWCOUNT;
    IF @CollectPerformanceMetrics=1
    BEGIN
        SET @TelemetryEnd=SYSDATETIME();
        INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
        VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),@TelemetryRows,'COMPLETED');
        RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
        SET @TelemetryStage=NULL;
    END;

    SET @BridgeSegmentStart=SYSDATETIME();
    INSERT #SrcA_Entity_Bridge
    (
        SourceSystem,SourceTable,SourceRowID,RecordKey,EntityType,EntityRole,PersonRole,EntityID,
        SourceColumn,NormalizedValueHash,DataQualityStatus,MatchEligibility,MatchReason,HasConflict,ConflictType
    )
    SELECT n.SourceSystem,(SELECT sr.SourceTable FROM #Stage_Source_Record sr WHERE sr.SourceSystem=n.SourceSystem AND sr.SourceRowID=n.SourceRowID),
           n.SourceRowID,n.RecordKey,'ADDRESS',n.AddressRole,'NOT_APPLICABLE',e.EntityID,n.SourceColumn,
           n.CanonicalAddressHash,
           CASE WHEN n.StreetLine IS NULL THEN 'INCOMPLETE' ELSE 'STANDARDIZED' END,
           CONVERT(bit,1),
         CASE WHEN cs.ComponentID IS NOT NULL THEN 'ADDRESS_COMPONENT_WITH_CONFLICT'
             WHEN NOT EXISTS(SELECT 1 FROM #Address_Compound_Membership m WHERE m.NodeID=n.NodeID) THEN 'MISSING_REQUIRED_ADDRESS_COMPOUND'
             ELSE 'ADDRESS_COMPONENT_ASSIGNED' END,
           CONVERT(bit,CASE WHEN cs.ComponentID IS NULL THEN 0 ELSE 1 END),cs.AddressConflictTypes
    FROM #Address_Nodes n JOIN #Address_Components c ON c.NodeID=n.NodeID
    JOIN #Address_Entities e ON e.ComponentID=c.ComponentID
    LEFT JOIN #Address_Conflict_Summary cs ON cs.ComponentID=c.ComponentID
    WHERE n.SourceSystem='SRC_A' AND n.CanonicalAddressHash IS NOT NULL;

    INSERT #SrcB_Entity_Bridge
    (
        SourceSystem,SourceTable,SourceRowID,RecordKey,EntityType,EntityRole,PersonRole,EntityID,
        SourceColumn,NormalizedValueHash,DataQualityStatus,MatchEligibility,MatchReason,HasConflict,ConflictType
    )
    SELECT n.SourceSystem,(SELECT sr.SourceTable FROM #Stage_Source_Record sr WHERE sr.SourceSystem=n.SourceSystem AND sr.SourceRowID=n.SourceRowID),
           n.SourceRowID,n.RecordKey,'ADDRESS',n.AddressRole,'NOT_APPLICABLE',e.EntityID,n.SourceColumn,
           n.CanonicalAddressHash,
           CASE WHEN n.StreetLine IS NULL THEN 'INCOMPLETE' ELSE 'STANDARDIZED' END,
           CONVERT(bit,1),
         CASE WHEN cs.ComponentID IS NOT NULL THEN 'ADDRESS_COMPONENT_WITH_CONFLICT'
             WHEN NOT EXISTS(SELECT 1 FROM #Address_Compound_Membership m WHERE m.NodeID=n.NodeID) THEN 'MISSING_REQUIRED_ADDRESS_COMPOUND'
             ELSE 'ADDRESS_COMPONENT_ASSIGNED' END,
           CONVERT(bit,CASE WHEN cs.ComponentID IS NULL THEN 0 ELSE 1 END),cs.AddressConflictTypes
    FROM #Address_Nodes n JOIN #Address_Components c ON c.NodeID=n.NodeID
    JOIN #Address_Entities e ON e.ComponentID=c.ComponentID
    LEFT JOIN #Address_Conflict_Summary cs ON cs.ComponentID=c.ComponentID
    WHERE n.SourceSystem='SRC_B' AND n.CanonicalAddressHash IS NOT NULL;
    SET @BridgeLastEnd=SYSDATETIME();
    SET @BridgeElapsedMilliseconds+=DATEDIFF_BIG(MILLISECOND,@BridgeSegmentStart,@BridgeLastEnd);

    IF EXISTS
    (
        SELECT SourceRowID,EntityRole,COUNT_BIG(*) AS MappingCount
        FROM #SrcA_Entity_Bridge WHERE EntityType='ADDRESS'
        GROUP BY SourceRowID,EntityRole HAVING COUNT_BIG(*)>1
    ) OR EXISTS
    (
        SELECT SourceRowID,EntityRole,COUNT_BIG(*) AS MappingCount
        FROM #SrcB_Entity_Bridge WHERE EntityType='ADDRESS'
        GROUP BY SourceRowID,EntityRole HAVING COUNT_BIG(*)>1
    )
        THROW 51034, 'A source row and AddressRole map to multiple Address EntityIDs.', 1;

    SELECT @AddressEvidenceEstimate=COALESCE(SUM(CONVERT(decimal(38,0),r.BridgeRowCount)*s.BridgeRowCount),0)
    FROM (SELECT EntityID,COUNT_BIG(*) BridgeRowCount FROM #SrcA_Entity_Bridge WHERE EntityType='ADDRESS' GROUP BY EntityID) r
    JOIN (SELECT EntityID,COUNT_BIG(*) BridgeRowCount FROM #SrcB_Entity_Bridge WHERE EntityType='ADDRESS' GROUP BY EntityID) s ON s.EntityID=r.EntityID;
    IF COALESCE((SELECT EstimatedEvidenceRows FROM #CandidatePairEstimate),0)+@AddressEvidenceEstimate>@MaximumCandidateEvidenceRows
    BEGIN
        INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,Detail)
        VALUES('ADDRESS_CANDIDATE_FANOUT_LIMIT','HIGH',CONCAT('Address candidate evidence estimate exceeded configured maximum: ',CONVERT(varchar(40),@AddressEvidenceEstimate)));
        THROW 51019, 'Address candidate evidence exceeds @MaximumCandidateEvidenceRows; no Address candidate expansion was attempted.', 1;
    END;


    SET @PhaseStart=SYSDATETIME();
    INSERT #SrcA_SrcB_Entity_Matches
    (
        SrcA_SourceRowID,SrcB_SourceRowID,EntityType,EntityID,SrcA_EntityRole,SrcB_EntityRole,SrcA_PersonRole,SrcB_PersonRole,
        MatchReason,HasConflict,ConflictType,HasPersonConflict,PersonConflictTypes,HasAddressConflict,AddressConflictTypes,HasHighFrequencyEvidence
    )
    SELECT DISTINCT r.SourceRowID,s.SourceRowID,'ADDRESS',r.EntityID,r.EntityRole,s.EntityRole,r.PersonRole,s.PersonRole,
           'SHARED_ADDRESS_COMPONENT',CONVERT(bit,CASE WHEN r.HasConflict=1 OR s.HasConflict=1 THEN 1 ELSE 0 END),
         CASE WHEN r.ConflictType=s.ConflictType THEN r.ConflictType
             ELSE NULLIF(CONCAT(COALESCE(r.ConflictType,''),CASE WHEN r.ConflictType IS NOT NULL AND s.ConflictType IS NOT NULL THEN '|' ELSE '' END,COALESCE(s.ConflictType,'')),'') END,
           CONVERT(bit,0),NULL,CONVERT(bit,CASE WHEN r.HasConflict=1 OR s.HasConflict=1 THEN 1 ELSE 0 END),
         CASE WHEN r.ConflictType=s.ConflictType THEN r.ConflictType
             ELSE NULLIF(CONCAT(COALESCE(r.ConflictType,''),CASE WHEN r.ConflictType IS NOT NULL AND s.ConflictType IS NOT NULL THEN '|' ELSE '' END,COALESCE(s.ConflictType,'')),'') END,CONVERT(bit,0)
    FROM #SrcA_Entity_Bridge r JOIN #SrcB_Entity_Bridge s ON s.EntityType='ADDRESS' AND r.EntityType=s.EntityType AND s.EntityID=r.EntityID
    WHERE r.EntityType='ADDRESS';
    SET @PhaseEnd=SYSDATETIME();
    SET @EntityMatchElapsedMilliseconds+=DATEDIFF_BIG(MILLISECOND,@PhaseStart,@PhaseEnd);
    SET @EntityMatchLastEnd=@PhaseEnd;

    RAISERROR('Phase 3: staging role-compatible Person identity observations.',0,1) WITH NOWAIT;
    SET @PhaseName='Person DOB staging'; SET @PhaseStart=SYSDATETIME();
    -- Every DOB candidate is validated the same way for both sources: on or after @DOB_EarliestValidDate,
    -- not after the run date, and not a DOB_SENTINEL value. Two or more different valid candidates make the DOB ambiguous.
    SELECT d.SourceSystem,d.SourceRowID,d.PersonRole,d.SourceColumn,d.RawDOBValue,d.CandidateDOB,
        CONVERT(varbinary(32),
        CASE WHEN d.CandidateDOB IS NOT NULL THEN HASHBYTES('SHA2_256',CONVERT(varbinary(32),CONCAT('DOB|',CONVERT(char(8),d.CandidateDOB,112))))
             ELSE HASHBYTES('SHA2_256',CONVERT(varbinary(80),CONCAT('DOB_RAW|',d.RawDOBValue))) END) AS CandidateDOBHash,
        CASE WHEN d.CandidateDOB>=@DOB_EarliestValidDate AND d.CandidateDOB<=@RunDate
              AND NOT EXISTS(SELECT 1 FROM @ValuePolicy p WHERE p.PolicyDomain='DOB_SENTINEL' AND p.MatchType='EXACT'
                             AND p.PolicyValue=CONVERT(char(10),d.CandidateDOB,23))
             THEN d.CandidateDOB END AS ValidDOB
    INTO #Person_DOB_Candidates
    FROM #Stage_Person_DOB d
    WHERE d.CandidateDOB IS NOT NULL OR NULLIF(LTRIM(RTRIM(d.RawDOBValue)),'') IS NOT NULL;
    CREATE CLUSTERED INDEX CX_Person_DOB_Candidates ON #Person_DOB_Candidates(SourceSystem,SourceRowID,PersonRole,CandidateDOBHash);

    SELECT SourceSystem,SourceRowID,PersonRole,
        COUNT_BIG(*) AS DOBCandidateCount,
        COUNT(DISTINCT ValidDOB) AS DistinctDOBCount,
        CASE WHEN COUNT(DISTINCT ValidDOB)=1 THEN MIN(ValidDOB) END AS VerifiedDOB,
        CASE WHEN COUNT_BIG(*)=1 THEN MIN(COALESCE(NULLIF(LTRIM(RTRIM(RawDOBValue)),''),CONVERT(char(10),CandidateDOB,23))) END AS RawDOBText,
        MIN(SourceColumn) AS DOBSourceColumn
    INTO #Person_DOB_Profile
    FROM #Person_DOB_Candidates
    GROUP BY SourceSystem,SourceRowID,PersonRole;
    CREATE UNIQUE CLUSTERED INDEX CX_Person_DOB_Profile ON #Person_DOB_Profile(SourceSystem,SourceRowID,PersonRole);

    INSERT #Schema_Discovery(CheckArea,ObjectName,Finding,Classification)
    SELECT 'DOB_CANDIDATES','Person_DOB_Input',
           CONCAT(N'DOB candidates ',(SELECT COUNT_BIG(*) FROM #Person_DOB_Candidates),
                  N'; persons with one valid DOB ',SUM(CASE WHEN DistinctDOBCount=1 THEN 1 ELSE 0 END),
                  N'; persons with conflicting valid DOBs ',SUM(CASE WHEN DistinctDOBCount>1 THEN 1 ELSE 0 END),
                  N'; persons with no valid DOB ',SUM(CASE WHEN DistinctDOBCount=0 THEN 1 ELSE 0 END),N'.'),
           CASE WHEN SUM(CASE WHEN DistinctDOBCount>1 THEN 1 ELSE 0 END)>0 THEN 'WARNING' ELSE 'VERIFIED' END
    FROM #Person_DOB_Profile;
    SET @PhaseEnd=SYSDATETIME();
    INSERT #Entity_Resolution_Performance
    (PhaseName,StartTime,EndTime,ElapsedMinutes,RowsProcessed)
    VALUES(@PhaseName,@PhaseStart,@PhaseEnd,(DATEDIFF_BIG(MILLISECOND,@PhaseStart,@PhaseEnd) / 60000.0),
        (SELECT COUNT_BIG(*) FROM #Person_DOB_Candidates));

    INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,SourceSystem,SourceRowID,Detail)
    SELECT 'AMBIGUOUS_PERSON_DOB','WARNING',SourceSystem,SourceRowID,
           CONCAT('DOB input returned ',DOBCandidateCount,' candidate rows and ',DistinctDOBCount,' distinct valid DOBs; DOB-dependent compounds are unavailable.')
    FROM #Person_DOB_Profile WHERE DistinctDOBCount>1;
    INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,SourceSystem,SourceRowID,ProtectedValueHash,Detail)
    SELECT 'INVALID_OR_SENTINEL_DOB','WARNING',p.SourceSystem,p.SourceRowID,d.CandidateDOBHash,
        'A DOB candidate was missing, outside the accepted DOB range, or a DOB_SENTINEL value; it is excluded from compound matching.'
    FROM #Person_DOB_Profile p
    JOIN #Person_DOB_Candidates d ON d.SourceSystem=p.SourceSystem AND d.SourceRowID=p.SourceRowID AND d.PersonRole=p.PersonRole
    WHERE p.DistinctDOBCount=0;

    SET @PhaseName='Person element creation'; SET @PhaseStart=SYSDATETIME();
    CREATE TABLE #Person_Raw
    (
        SourceSystem varchar(8) NOT NULL,
        SourceRowID bigint NOT NULL,
        RecordKey varchar(64) NULL,
        PersonRole varchar(16) NOT NULL,
        SSNRaw varchar(16) NULL,
        FirstNameRaw varchar(48) NULL,
        LastNameRaw varchar(63) NULL,
        DOBValue date NULL,
        DOBRawText varchar(64) NULL,
        DOBInvalid bit NOT NULL,
        DOBAmbiguous bit NOT NULL,
        PropertyZIPRaw varchar(14) NULL,
        SSNSourceColumn sysname NULL,
        FirstNameSourceColumn sysname NULL,
        LastNameSourceColumn sysname NULL,
        DOBSourceColumn sysname NULL,
        PropertyZIPSourceColumn sysname NULL
    );
    -- One observation per record and role that carries any identity value or a role-owned contact.
    INSERT #Person_Raw
    SELECT sr.SourceSystem,sr.SourceRowID,sr.RecordKey,r.PersonRole,
           p.SSNRaw,p.FirstNameRaw,p.LastNameRaw,dob.VerifiedDOB,dob.RawDOBText,
           CONVERT(bit,CASE WHEN dob.DOBCandidateCount>0 AND dob.DistinctDOBCount=0 THEN 1 ELSE 0 END),
           CONVERT(bit,CASE WHEN dob.DistinctDOBCount>1 THEN 1 ELSE 0 END),p.PropertyZIPRaw,
           p.SSNSourceColumn,p.FirstNameSourceColumn,p.LastNameSourceColumn,dob.DOBSourceColumn,p.PropertyZIPSourceColumn
    FROM #Stage_Source_Record sr
    CROSS APPLY (VALUES('PRIMARY'),('CO_BORROWER')) r(PersonRole)
    LEFT JOIN #Stage_Person p ON p.SourceSystem=sr.SourceSystem AND p.SourceRowID=sr.SourceRowID AND p.PersonRole=r.PersonRole
    LEFT JOIN #Person_DOB_Profile dob ON dob.SourceSystem=sr.SourceSystem AND dob.SourceRowID=sr.SourceRowID AND dob.PersonRole=r.PersonRole
    WHERE NULLIF(LTRIM(RTRIM(p.SSNRaw)),'') IS NOT NULL
       OR NULLIF(LTRIM(RTRIM(p.FirstNameRaw)),'') IS NOT NULL
       OR NULLIF(LTRIM(RTRIM(p.LastNameRaw)),'') IS NOT NULL
       OR dob.DOBCandidateCount>0
       OR EXISTS(SELECT 1 FROM #Keys_Value k WHERE k.SourceSystem=sr.SourceSystem AND k.SourceRowID=sr.SourceRowID
                    AND k.PersonRole=r.PersonRole AND k.EntityType IN ('EMAIL','TELEPHONE') AND k.NormalizedValue IS NOT NULL);

    SELECT
        CONVERT(bigint,ROW_NUMBER() OVER(ORDER BY r.SourceSystem,r.SourceRowID,r.PersonRole)) AS NodeID,
        r.SourceSystem,r.SourceRowID,r.RecordKey,r.PersonRole,
        r.SSNRaw,r.FirstNameRaw,r.LastNameRaw,r.DOBValue AS RawDOBValue,r.DOBRawText,r.PropertyZIPRaw,
        r.SSNSourceColumn,r.FirstNameSourceColumn,r.LastNameSourceColumn,r.DOBSourceColumn,r.PropertyZIPSourceColumn,
        ssn.SSNNormalized AS SSNNormalizedInput,names.FirstNameNormalized AS FirstNameNormalizedInput,
        names.LastNameNormalized AS LastNameNormalizedInput,zipnorm.Zip5 AS PropertyZIP5Input,
        CASE WHEN NULLIF(LTRIM(RTRIM(r.SSNRaw)),'') IS NOT NULL THEN HASHBYTES('SHA2_256',CONVERT(varbinary(256),r.SSNRaw)) END AS SSNRawValueHash,
        CASE WHEN NULLIF(LTRIM(RTRIM(r.FirstNameRaw)),'') IS NOT NULL THEN HASHBYTES('SHA2_256',CONVERT(varbinary(512),r.FirstNameRaw)) END AS FirstNameRawValueHash,
        CASE WHEN NULLIF(LTRIM(RTRIM(r.LastNameRaw)),'') IS NOT NULL THEN HASHBYTES('SHA2_256',CONVERT(varbinary(512),r.LastNameRaw)) END AS LastNameRawValueHash,
        CONVERT(bit,CASE WHEN ssn.SSNNormalized IS NOT NULL THEN 1 ELSE 0 END) AS SSNWasProvided,

        CASE WHEN LEN(ssn.SSNNormalized)=9
                AND ssn.SSNNormalized NOT LIKE '%[^0-9]%'

                -- existing SSA invalid rules
                AND LEFT(ssn.SSNNormalized,3) NOT IN ('000','666')
                AND LEFT(ssn.SSNNormalized,1)<>'9'
                AND SUBSTRING(ssn.SSNNormalized,4,2)<>'00'
                AND RIGHT(ssn.SSNNormalized,4)<>'0000'

                -- SSN_PLACEHOLDER values were already set to NULL during normalization (single policy list).

                -- all digits identical
                AND NOT (ssn.SSNNormalized =
                        REPLICATE(LEFT(ssn.SSNNormalized,1),9))

            THEN CONVERT(bit,1)
            ELSE CONVERT(bit,0)
        END AS SSNValid,

        CASE WHEN ssn.SSNNormalized IS NOT NULL THEN HASHBYTES('SHA2_256',CONVERT(varbinary(32),CONCAT('SSN|',ssn.SSNNormalized))) END AS SSNValueHash,
           CASE WHEN names.FirstNameNormalized IS NOT NULL THEN HASHBYTES('SHA2_256',CONVERT(varbinary(512),names.FirstNameNormalized)) END AS FirstNameValueHash,
           CASE WHEN names.LastNameNormalized IS NOT NULL THEN HASHBYTES('SHA2_256',CONVERT(varbinary(512),names.LastNameNormalized)) END AS LastNameValueHash,

            CASE WHEN names.FirstNameNormalized IS NOT NULL
                AND NOT EXISTS (SELECT 1 FROM @ValuePolicy p WHERE p.PolicyDomain='FIRST_NAME_EXCLUSION'
                                AND ((p.MatchType='EXACT' AND names.FirstNameNormalized=p.PolicyValue) OR (p.MatchType='LIKE' AND names.FirstNameNormalized LIKE p.PolicyValue)))
                AND names.FirstNameNormalized NOT LIKE '%[^A-Z0-9 ]%'
                AND NOT (@Quarantine_FirstName_AtColumnLimit=1
                            AND r.SourceSystem=@NameColumnLimitSourceSystem
                            AND LEN(LTRIM(RTRIM(r.FirstNameRaw)))>=@FirstName_StoredWidth)
                THEN CONVERT(bit,1)
                ELSE CONVERT(bit,0)
            END AS FirstNameValid,

        CASE WHEN names.LastNameNormalized IS NOT NULL
            AND NOT EXISTS (SELECT 1 FROM @ValuePolicy p WHERE p.PolicyDomain='LAST_NAME_EXCLUSION'
                            AND ((p.MatchType='EXACT' AND names.LastNameNormalized=p.PolicyValue) OR (p.MatchType='LIKE' AND names.LastNameNormalized LIKE p.PolicyValue)))
            AND names.LastNameNormalized NOT LIKE '%[^A-Z0-9 ]%'
            AND NOT (@Quarantine_LastName_AtColumnLimit=1
                        AND r.SourceSystem=@NameColumnLimitSourceSystem
                        AND LEN(LTRIM(RTRIM(r.LastNameRaw)))>=@LastName_StoredWidth)
            THEN CONVERT(bit,1)
            ELSE CONVERT(bit,0)
        END AS LastNameValid,

           r.DOBValue,r.DOBInvalid,r.DOBAmbiguous,
           CASE WHEN r.DOBValue IS NOT NULL THEN HASHBYTES('SHA2_256',CONVERT(varbinary(32),CONCAT('DOB|',CONVERT(char(8),r.DOBValue,112))))
               WHEN NULLIF(LTRIM(RTRIM(r.DOBRawText)),'') IS NOT NULL THEN HASHBYTES('SHA2_256',CONVERT(varbinary(80),CONCAT('DOB_RAW|',r.DOBRawText))) END AS DOBRawValueHash,
           CASE WHEN NULLIF(LTRIM(RTRIM(r.PropertyZIPRaw)),'') IS NOT NULL THEN HASHBYTES('SHA2_256',CONVERT(varbinary(64),r.PropertyZIPRaw)) END AS PropertyZIPRawValueHash,
           CASE WHEN r.DOBValue IS NOT NULL THEN HASHBYTES('SHA2_256',CONVERT(varbinary(32),CONCAT('DOB|',CONVERT(char(8),r.DOBValue,112))))
               WHEN NULLIF(LTRIM(RTRIM(r.DOBRawText)),'') IS NOT NULL THEN HASHBYTES('SHA2_256',CONVERT(varbinary(80),CONCAT('DOB_RAW|',r.DOBRawText))) END AS DOBValueHash,
           -- Canonical ZIP5 hash lets ZIP and ZIP+4 match; unparseable values keep a raw hash for lineage only.
           CASE WHEN zipnorm.Zip5 IS NOT NULL THEN HASHBYTES('SHA2_256',CONVERT(varbinary(64),CONCAT('ZIP5|',zipnorm.Zip5)))
                WHEN zip.ZipRaw IS NOT NULL AND zip.ZipRaw<>'' THEN HASHBYTES('SHA2_256',CONVERT(varbinary(64),CONCAT('ZIP_RAW|',zip.ZipRaw))) END AS PropertyZIPHash,
        CASE WHEN ssn.SSNNormalized IS NOT NULL AND ssn.SSNNormalized NOT LIKE '%[^0-9]%' THEN CONVERT(bit,1) ELSE CONVERT(bit,0) END AS SSNFormatValid,
        CASE WHEN zipnorm.Zip5 IS NOT NULL THEN CONVERT(bit,1) ELSE CONVERT(bit,0) END AS PropertyZIPValid
    INTO #Person_Nodes
    FROM #Person_Raw r

    CROSS APPLY (VALUES(NULLIF(REPLACE(REPLACE(REPLACE(REPLACE(UPPER(LTRIM(RTRIM(r.SSNRaw))),'-',''),' ',''),'.',''),'/',''),''))) ssnclean(SSNCleaned)
    CROSS APPLY
    (
        VALUES
        (
            CASE
                WHEN EXISTS (SELECT 1 FROM @ValuePolicy p WHERE p.PolicyDomain='SSN_PLACEHOLDER'
                             AND ((p.MatchType='EXACT' AND ssnclean.SSNCleaned=p.PolicyValue) OR (p.MatchType='LIKE' AND ssnclean.SSNCleaned LIKE p.PolicyValue)))
                THEN NULL
                ELSE ssnclean.SSNCleaned
            END
        )
    ) ssn(SSNNormalized)

    CROSS APPLY (VALUES
        (NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(UPPER(r.FirstNameRaw),'''',''),'.',''),',',''),'-',' '),'/',' '),'\',' '),'  ',' '),'  ',' '))),''),
        NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(UPPER(r.LastNameRaw),'''',''),'.',''),',',''),'-',' '),'/',' '),'\',' '),'  ',' '),'  ',' '))),''))
    ) names(FirstNameNormalized,LastNameNormalized)
    CROSS APPLY (VALUES
        (REPLACE(REPLACE(REPLACE(REPLACE(UPPER(LTRIM(RTRIM(r.PropertyZIPRaw))),'-',''),' ',''),CHAR(9),''),CHAR(13),''))
    ) zip(ZipRaw)

    CROSS APPLY (VALUES
        (
            CASE
                WHEN zip.ZipRaw NOT LIKE '%[^0-9]%'
                AND LEN(zip.ZipRaw) IN (5,9)
                AND NOT EXISTS (SELECT 1 FROM @ValuePolicy p WHERE p.PolicyDomain='ZIP5_PLACEHOLDER' AND p.MatchType='EXACT' AND p.PolicyValue=LEFT(zip.ZipRaw,5))
                THEN LEFT(zip.ZipRaw,5)
            END
        )
    ) zipnorm(Zip5);

    CREATE UNIQUE CLUSTERED INDEX CX_Person_Nodes ON #Person_Nodes(NodeID);
    CREATE NONCLUSTERED INDEX IX_Person_Nodes_Source ON #Person_Nodes(SourceSystem,SourceRowID,PersonRole) INCLUDE(RecordKey);
    DROP TABLE #Person_Raw;

        SELECT n.NodeID,n.SourceSystem,n.SourceRowID,n.RecordKey,n.PersonRole,
            k.EntityType AS ElementType,k.EntityRole,k.SourceColumn,CONVERT(bigint,NULL) AS ValueEntityID,
            k.CandidateNormalizedValueHash AS ElementValueHash,
            HASHBYTES('SHA2_256',CONVERT(varbinary(4000),k.RawValue)) AS RawValueHash,
            k.RawValue,k.CandidateNormalizedValue AS NormalizedValue,
            CONVERT(bit,CASE WHEN k.NormalizedValue IS NULL THEN 0 ELSE 1 END) AS ElementValid,
            k.MatchEligibility,k.MatchReason
    INTO #Person_Contact_Elements
    FROM #Person_Nodes n
    -- Only role-owned contacts join a Person; UNKNOWN-owner telephones stay evidence on the source record.
    JOIN #Keys_Value k ON k.SourceSystem=n.SourceSystem AND k.SourceRowID=n.SourceRowID
        AND k.EntityType IN ('EMAIL','TELEPHONE') AND k.PersonRole=n.PersonRole
    WHERE n.PersonRole IN ('PRIMARY','CO_BORROWER')
      AND k.CandidateNormalizedValueHash IS NOT NULL;
    CREATE CLUSTERED INDEX CX_Person_Contact_Elements ON #Person_Contact_Elements(NodeID,ElementType,EntityRole,SourceColumn);
    CREATE NONCLUSTERED INDEX IX_Person_Contact_Hash ON #Person_Contact_Elements(ElementType,ElementValueHash,NodeID) INCLUDE(PersonRole,EntityRole,SourceColumn);

    CREATE TABLE #Person_Element_Observations
    (
        NodeID bigint NOT NULL,
        SourceSystem varchar(8) NOT NULL,
        SourceRowID bigint NOT NULL,
        RecordKey varchar(64) NULL,
        PersonRole varchar(16) NOT NULL,
        ElementType varchar(32) NOT NULL,
        SourceColumn sysname NOT NULL,
        ElementValueHash binary(32) NOT NULL,
        RawValueHash binary(32) NULL,
        RawValue varchar(93) NULL,
        NormalizedValue varchar(93) NULL,
        ElementValid bit NOT NULL,
        ElementClassification varchar(20) NOT NULL,
        MatchEligibility bit NOT NULL,
        MatchReason varchar(64) NOT NULL
    );
    INSERT #Person_Element_Observations
    SELECT n.NodeID,n.SourceSystem,n.SourceRowID,n.RecordKey,n.PersonRole,v.ElementType,v.SourceColumn,v.ElementValueHash,v.RawValueHash,v.RawValue,v.NormalizedValue,v.ElementValid,
           CASE WHEN v.ElementValid=0 THEN 'INVALID' ELSE 'ELIGIBLE' END, v.ElementValid,
           CASE WHEN v.ElementValid=0 THEN 'INVALID_OR_PLACEHOLDER' ELSE 'CLEANSING_VALIDATION_PASSED' END
    FROM #Person_Nodes n
    CROSS APPLY (VALUES
        ('SSN',COALESCE(n.SSNSourceColumn,'SSN'),n.SSNValueHash,n.SSNRawValueHash,n.SSNRaw,n.SSNNormalizedInput,CONVERT(bit,CASE WHEN n.SSNValid=1 THEN 1 ELSE 0 END)),
        ('FIRST_NAME',COALESCE(n.FirstNameSourceColumn,'FIRST_NAME'),n.FirstNameValueHash,n.FirstNameRawValueHash,n.FirstNameRaw,n.FirstNameNormalizedInput,n.FirstNameValid),
        ('LAST_NAME',COALESCE(n.LastNameSourceColumn,'LAST_NAME'),n.LastNameValueHash,n.LastNameRawValueHash,n.LastNameRaw,n.LastNameNormalizedInput,n.LastNameValid),
        ('DOB',COALESCE(n.DOBSourceColumn,'DOB'),n.DOBValueHash,n.DOBRawValueHash,COALESCE(n.DOBRawText,CONVERT(char(10),n.RawDOBValue,23)),CONVERT(char(10),n.RawDOBValue,23),CONVERT(bit,CASE WHEN n.DOBValue IS NOT NULL AND n.DOBAmbiguous=0 THEN 1 ELSE 0 END)),
        ('PROPERTY_ZIP',COALESCE(n.PropertyZIPSourceColumn,'PROPERTY_ZIP'),n.PropertyZIPHash,n.PropertyZIPRawValueHash,n.PropertyZIPRaw,n.PropertyZIP5Input,n.PropertyZIPValid)
    ) v(ElementType,SourceColumn,ElementValueHash,RawValueHash,RawValue,NormalizedValue,ElementValid)
    WHERE v.ElementValueHash IS NOT NULL
    UNION ALL
    SELECT c.NodeID,c.SourceSystem,c.SourceRowID,c.RecordKey,c.PersonRole,c.ElementType,c.SourceColumn,c.ElementValueHash,c.RawValueHash,
            c.RawValue,c.NormalizedValue,c.ElementValid,
            CASE WHEN c.ElementValid=0 THEN 'INVALID' WHEN c.MatchEligibility=0 THEN 'HIGH_FREQUENCY' ELSE 'ELIGIBLE' END,
            c.MatchEligibility,c.MatchReason
    FROM #Person_Contact_Elements c;
    CREATE CLUSTERED INDEX CX_Person_Element_Observations ON #Person_Element_Observations(ElementType,ElementValueHash,NodeID);
    CREATE NONCLUSTERED INDEX IX_Person_Element_Source ON #Person_Element_Observations(NodeID,ElementType,PersonRole) INCLUDE(MatchEligibility,MatchReason);
    SET @PhaseEnd=SYSDATETIME();
    INSERT #Entity_Resolution_Performance
    (PhaseName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,ObservationNodeCount)
    VALUES(@PhaseName,@PhaseStart,@PhaseEnd,(DATEDIFF_BIG(MILLISECOND,@PhaseStart,@PhaseEnd) / 60000.0),
        (SELECT COUNT_BIG(*) FROM #Person_Element_Observations),(SELECT COUNT_BIG(*) FROM #Person_Nodes));

    SET @PhaseName='Person element frequency governance'; SET @PhaseStart=SYSDATETIME();
    SELECT @PersonPopulationDocuments=COUNT_BIG(*)
        FROM (SELECT SourceSystem,RecordKey FROM #Person_Nodes WHERE NULLIF(RecordKey,'') IS NOT NULL GROUP BY SourceSystem,RecordKey) d;
    SELECT 'PERSON' AS EntityType,r.ElementType,r.ElementValueHash,r.ElementValue,r.ExampleRawValue,
           r.DistinctDocumentCount,r.DistinctSourceRowCount,r.PopulationPercentage,r.ValueObservationCount,r.InvalidObservationCount,
           ef.HighFrequencyDistinctDocumentThreshold,ef.QuarantineDistinctDocumentThreshold,
           ef.HighFrequencyPopulationPercentage,ef.QuarantinePopulationPercentage,
           ef.FrequencyGovernanceEnabled,ef.FrequencyQuarantineEnabled,ef.HighFrequencyRemainsMatchEligible,
           CASE WHEN r.AnyValidObservation=0 THEN 'INVALID'
                WHEN ef.FrequencyGovernanceEnabled=1 AND ef.FrequencyQuarantineEnabled=1 AND @ApplyElementFrequencyQuarantine=1
                     AND (r.DistinctDocumentCount>=ef.QuarantineDistinctDocumentThreshold OR r.PopulationPercentage>=ef.QuarantinePopulationPercentage) THEN 'QUARANTINED'
                WHEN ef.FrequencyGovernanceEnabled=1
                     AND (r.DistinctDocumentCount>=ef.HighFrequencyDistinctDocumentThreshold OR r.PopulationPercentage>=ef.HighFrequencyPopulationPercentage) THEN 'HIGH_FREQUENCY'
                ELSE 'ELIGIBLE' END AS ElementClassification,
           CASE WHEN r.DistinctDocumentCount>=ef.QuarantineDistinctDocumentThreshold THEN ef.QuarantineDistinctDocumentThreshold
                ELSE ef.HighFrequencyDistinctDocumentThreshold END AS ThresholdApplied,
           CONVERT(varchar(64),'') AS ClassificationReason,
           CONVERT(varchar(64),'') AS MatchingImpact,
           CONVERT(bit,0) AS MatchEligibility
    INTO #Contact_Element_Frequency_Statistics
    FROM
    (
        SELECT k.EntityType AS ElementType,k.CandidateNormalizedValueHash AS ElementValueHash,
               MIN(k.CandidateNormalizedValue) AS ElementValue,MIN(k.RawValue) AS ExampleRawValue,
               COUNT(DISTINCT CASE WHEN k.NormalizedValue IS NOT NULL AND NULLIF(k.RecordKey,'') IS NOT NULL
                                   THEN CONCAT(k.SourceSystem,':',k.RecordKey) END) AS DistinctDocumentCount,
               COUNT(DISTINCT CONCAT(k.SourceSystem,':',CONVERT(varchar(20),k.SourceRowID))) AS DistinctSourceRowCount,
               CONVERT(decimal(9,4),100.0*COUNT(DISTINCT CASE WHEN k.NormalizedValue IS NOT NULL AND NULLIF(k.RecordKey,'') IS NOT NULL
                                   THEN CONCAT(k.SourceSystem,':',k.RecordKey) END)/NULLIF(@PersonPopulationDocuments,0)) AS PopulationPercentage,
               COUNT_BIG(*) AS ValueObservationCount,
               SUM(CASE WHEN k.NormalizedValue IS NULL THEN 1 ELSE 0 END) AS InvalidObservationCount,
               MAX(CONVERT(int,CASE WHEN k.NormalizedValue IS NOT NULL THEN 1 ELSE 0 END)) AS AnyValidObservation
        FROM #Keys_Value k
        WHERE k.EntityType IN ('EMAIL','TELEPHONE') AND k.CandidateNormalizedValueHash IS NOT NULL
        GROUP BY k.EntityType,k.CandidateNormalizedValueHash
    ) r
    JOIN @ElementFrequency ef ON ef.ElementType=r.ElementType;
    CREATE UNIQUE CLUSTERED INDEX CX_Contact_Element_Frequency ON #Contact_Element_Frequency_Statistics(ElementType,ElementValueHash);
    UPDATE f SET
        MatchEligibility=CONVERT(bit,CASE WHEN f.ElementClassification='ELIGIBLE'
            OR (f.ElementClassification='HIGH_FREQUENCY' AND f.HighFrequencyRemainsMatchEligible=1) THEN 1 ELSE 0 END),
        ClassificationReason=CASE f.ElementClassification
            WHEN 'INVALID' THEN 'INVALID_OR_PLACEHOLDER'
            WHEN 'QUARANTINED' THEN 'CONFIGURED_FREQUENCY_QUARANTINE'
            WHEN 'HIGH_FREQUENCY' THEN CASE WHEN f.HighFrequencyRemainsMatchEligible=1 THEN 'HIGH_FREQUENCY_REPORT_ONLY' ELSE 'HIGH_FREQUENCY_POLICY' END
            ELSE 'WITHIN_CONFIGURED_FREQUENCY' END,
        MatchingImpact=CASE WHEN f.ElementClassification IN ('INVALID','QUARANTINED')
                              OR (f.ElementClassification='HIGH_FREQUENCY' AND f.HighFrequencyRemainsMatchEligible=0)
                            THEN 'MATCH_INELIGIBLE'
                            ELSE 'MATCH_ELIGIBLE' END
    FROM #Contact_Element_Frequency_Statistics f;
    UPDATE k SET
        MatchEligibility=CONVERT(bit,CASE WHEN k.NormalizedValue IS NOT NULL AND f.MatchEligibility=1 THEN 1 ELSE 0 END),
        MatchReason=CASE WHEN k.NormalizedValue IS NULL THEN 'INVALID_OR_PLACEHOLDER' ELSE CASE f.ElementClassification
            WHEN 'QUARANTINED' THEN 'FREQUENCY_QUARANTINED'
            WHEN 'HIGH_FREQUENCY' THEN 'HIGH_FREQUENCY_POLICY'
            WHEN 'INVALID' THEN 'INVALID_OR_PLACEHOLDER'
            ELSE 'NORMALIZED_EXACT_VALUE' END END
    FROM #Keys_Value k
    JOIN #Contact_Element_Frequency_Statistics f
      ON f.ElementType=k.EntityType AND f.ElementValueHash=k.CandidateNormalizedValueHash
    WHERE k.EntityType IN ('EMAIL','TELEPHONE');
    INSERT #Match_Eligible_Keys_Value
    SELECT k.*
    FROM #Keys_Value k
    WHERE k.EntityType IN ('EMAIL','TELEPHONE') AND k.MatchEligibility=1;

    INSERT #Entities_Value(EntityType,NormalizedValue,EntityID,NormalizedValueHash)
    SELECT d.EntityType,d.NormalizedValue,
           CONVERT(bigint,DENSE_RANK() OVER(PARTITION BY d.EntityType ORDER BY d.NormalizedValue)),
           HASHBYTES('SHA2_256',CONVERT(varbinary(4000),d.NormalizedValue))
    FROM
    (
        SELECT EntityType,NormalizedValue
        FROM #Match_Eligible_Keys_Value
        WHERE EntityType IN ('EMAIL','TELEPHONE')
        GROUP BY EntityType,NormalizedValue
    ) d;

    INSERT #SrcA_Entity_Bridge
    (SourceSystem,SourceTable,SourceRowID,RecordKey,EntityType,EntityRole,PersonRole,EntityID,
     SourceColumn,NormalizedValueHash,DataQualityStatus,MatchEligibility,MatchReason)
    SELECT k.SourceSystem,k.SourceTable,k.SourceRowID,k.RecordKey,k.EntityType,k.EntityRole,k.PersonRole,
           e.EntityID,k.SourceColumn,k.NormalizedValueHash,k.DataQualityStatus,k.MatchEligibility,k.MatchReason
    FROM #Match_Eligible_Keys_Value k
    JOIN #Entities_Value e ON e.EntityType=k.EntityType AND e.NormalizedValueHash=k.NormalizedValueHash
                          AND e.NormalizedValue=k.NormalizedValue
    WHERE k.SourceSystem='SRC_A' AND k.EntityType IN ('EMAIL','TELEPHONE');
    INSERT #SrcB_Entity_Bridge
    (SourceSystem,SourceTable,SourceRowID,RecordKey,EntityType,EntityRole,PersonRole,EntityID,
     SourceColumn,NormalizedValueHash,DataQualityStatus,MatchEligibility,MatchReason)
    SELECT k.SourceSystem,k.SourceTable,k.SourceRowID,k.RecordKey,k.EntityType,k.EntityRole,k.PersonRole,
           e.EntityID,k.SourceColumn,k.NormalizedValueHash,k.DataQualityStatus,k.MatchEligibility,k.MatchReason
    FROM #Match_Eligible_Keys_Value k
    JOIN #Entities_Value e ON e.EntityType=k.EntityType AND e.NormalizedValueHash=k.NormalizedValueHash
                          AND e.NormalizedValue=k.NormalizedValue
    WHERE k.SourceSystem='SRC_B' AND k.EntityType IN ('EMAIL','TELEPHONE');

    INSERT #SrcA_SrcB_Entity_Matches
    (SrcA_SourceRowID,SrcB_SourceRowID,EntityType,EntityID,SrcA_EntityRole,SrcB_EntityRole,SrcA_PersonRole,SrcB_PersonRole,
     MatchReason,HasConflict,ConflictType,HasPersonConflict,PersonConflictTypes,HasAddressConflict,AddressConflictTypes,HasHighFrequencyEvidence)
    SELECT DISTINCT r.SourceRowID,s.SourceRowID,r.EntityType,r.EntityID,r.EntityRole,s.EntityRole,r.PersonRole,s.PersonRole,
           CASE r.EntityType WHEN 'TELEPHONE' THEN 'SHARED_TELEPHONE_VALUE' ELSE 'SHARED_EMAIL_VALUE' END,
           0,NULL,0,NULL,0,NULL,0
    FROM #SrcA_Entity_Bridge r
    JOIN #SrcB_Entity_Bridge s ON s.EntityType=r.EntityType AND s.EntityID=r.EntityID
    WHERE r.EntityType IN ('EMAIL','TELEPHONE');


    DELETE FROM #SrcA_Bridge_Counts WHERE EntityType IN ('TELEPHONE','EMAIL');
    INSERT #SrcA_Bridge_Counts(EntityType,EntityID,BridgeRowCount)
    SELECT EntityType,EntityID,COUNT_BIG(*) FROM #SrcA_Entity_Bridge WHERE EntityType IN ('TELEPHONE','EMAIL') GROUP BY EntityType,EntityID;
    DELETE FROM #SrcB_Bridge_Counts WHERE EntityType IN ('TELEPHONE','EMAIL');
    INSERT #SrcB_Bridge_Counts(EntityType,EntityID,BridgeRowCount)
    SELECT EntityType,EntityID,COUNT_BIG(*) FROM #SrcB_Entity_Bridge WHERE EntityType IN ('TELEPHONE','EMAIL') GROUP BY EntityType,EntityID;
    UPDATE #CandidatePairEstimate
    SET EstimatedEvidenceRows=
    (
        SELECT SUM(CONVERT(decimal(38,0),r.BridgeRowCount)*s.BridgeRowCount)
        FROM #SrcA_Bridge_Counts r JOIN #SrcB_Bridge_Counts s ON s.EntityType=r.EntityType AND s.EntityID=r.EntityID
    );
    IF COALESCE((SELECT EstimatedEvidenceRows FROM #CandidatePairEstimate),0)+@AddressEvidenceEstimate>@MaximumCandidateEvidenceRows
    BEGIN
        INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,Detail)
        VALUES('CONTACT_CANDIDATE_FANOUT_LIMIT','HIGH','Governance-eligible Document, Telephone, Email, and Address bridge estimate exceeded @MaximumCandidateEvidenceRows.');
        THROW 51016, 'Eligible contact evidence fan-out exceeds @MaximumCandidateEvidenceRows.', 1;
    END;

    UPDATE c SET c.MatchEligibility=k.MatchEligibility,c.MatchReason=k.MatchReason
    FROM #Person_Contact_Elements c
    JOIN #Keys_Value k ON k.SourceSystem=c.SourceSystem AND k.SourceRowID=c.SourceRowID
                      AND k.EntityType=c.ElementType AND k.SourceColumn=c.SourceColumn;
    UPDATE o SET o.ElementClassification=f.ElementClassification,o.MatchEligibility=k.MatchEligibility,o.MatchReason=k.MatchReason
    FROM #Person_Element_Observations o
    JOIN #Keys_Value k ON k.SourceSystem=o.SourceSystem AND k.SourceRowID=o.SourceRowID
                      AND k.EntityType=o.ElementType AND k.SourceColumn=o.SourceColumn
    JOIN #Contact_Element_Frequency_Statistics f ON f.ElementType=k.EntityType AND f.ElementValueHash=k.CandidateNormalizedValueHash
    WHERE o.ElementType IN ('EMAIL','TELEPHONE');

    SELECT o.ElementType,o.ElementValueHash,
            MIN(
                CASE
                    WHEN o.ElementType = 'DOB'
                        AND o.NormalizedValue IS NULL
                        AND o.RawValue = '0.0000000000000000e+000'
                        THEN 'DOB_INVALID_SERIAL_0'

                    WHEN o.ElementType = 'DOB'
                        AND o.NormalizedValue IS NULL
                        AND o.RawValue = '-1.0000000000000000e+000'
                        THEN 'DOB_INVALID_SERIAL_MINUS1'

                    ELSE o.NormalizedValue
                END
            ) AS ElementValue,
            MIN(o.RawValue) AS ExampleRawValue,
            COUNT(DISTINCT CASE WHEN NULLIF(o.RecordKey,'') IS NOT NULL THEN CONCAT(o.SourceSystem,':',o.RecordKey) END) AS DistinctDocumentCount,
           COUNT(DISTINCT CONCAT(o.SourceSystem,':',CONVERT(varchar(20),o.SourceRowID))) AS DistinctSourceRowCount,
            CONVERT(decimal(9,4),100.0*COUNT(DISTINCT CASE WHEN NULLIF(o.RecordKey,'') IS NOT NULL THEN CONCAT(o.SourceSystem,':',o.RecordKey) END)/NULLIF(@PersonPopulationDocuments,0)) AS PopulationPercentage,
            COUNT_BIG(*) AS ValueObservationCount,
            SUM(CASE WHEN o.ElementValid=0 THEN 1 ELSE 0 END) AS InvalidObservationCount,
            MAX(CONVERT(int,o.ElementValid)) AS AnyValidObservation
    INTO #Person_Element_Frequency_Raw
    FROM #Person_Element_Observations o
    WHERE o.ElementType NOT IN ('EMAIL','TELEPHONE')
    GROUP BY o.ElementType,o.ElementValueHash;
    CREATE UNIQUE CLUSTERED INDEX CX_Person_Element_Frequency_Raw ON #Person_Element_Frequency_Raw(ElementType,ElementValueHash);

        SELECT CONVERT(varchar(16),'PERSON') AS EntityType,r.ElementType,r.ElementValueHash,r.ElementValue,r.ExampleRawValue,r.DistinctDocumentCount,r.DistinctSourceRowCount,r.PopulationPercentage,
            r.ValueObservationCount,r.InvalidObservationCount,
            CASE WHEN r.ElementType='SSN' THEN @SSN_HighFrequency_DocumentThreshold ELSE ef.HighFrequencyDistinctDocumentThreshold END AS HighFrequencyDistinctDocumentThreshold,
            CASE WHEN r.ElementType='SSN' THEN NULL ELSE ef.QuarantineDistinctDocumentThreshold END AS QuarantineDistinctDocumentThreshold,
            ef.HighFrequencyPopulationPercentage,ef.QuarantinePopulationPercentage,ef.FrequencyGovernanceEnabled,ef.FrequencyQuarantineEnabled,ef.HighFrequencyRemainsMatchEligible,
           CASE WHEN r.AnyValidObservation=0 THEN 'INVALID'
                WHEN r.ElementType='SSN' AND r.DistinctDocumentCount>=@SSN_HighFrequency_DocumentThreshold THEN 'HIGH_FREQUENCY'
                WHEN r.ElementType='SSN' THEN 'ELIGIBLE'
                WHEN ef.FrequencyGovernanceEnabled=1 AND ef.FrequencyQuarantineEnabled=1 AND @ApplyElementFrequencyQuarantine=1
                     AND (r.DistinctDocumentCount>=ef.QuarantineDistinctDocumentThreshold OR r.PopulationPercentage>=ef.QuarantinePopulationPercentage) THEN 'QUARANTINED'
                WHEN ef.FrequencyGovernanceEnabled=1
                     AND (r.DistinctDocumentCount>=ef.HighFrequencyDistinctDocumentThreshold OR r.PopulationPercentage>=ef.HighFrequencyPopulationPercentage) THEN 'HIGH_FREQUENCY'
                ELSE 'ELIGIBLE' END AS ElementClassification,
         CASE WHEN r.ElementType='SSN' THEN @SSN_HighFrequency_DocumentThreshold
             WHEN r.DistinctDocumentCount>=ef.QuarantineDistinctDocumentThreshold THEN ef.QuarantineDistinctDocumentThreshold
             ELSE ef.HighFrequencyDistinctDocumentThreshold END AS ThresholdApplied,
           CASE WHEN r.AnyValidObservation=0 THEN 'INVALID_OR_PLACEHOLDER'
                WHEN r.ElementType='SSN' AND r.DistinctDocumentCount>=@SSN_HighFrequency_DocumentThreshold THEN 'SSN_ANOMALY_REPORT_ONLY'
                WHEN r.ElementType='SSN' THEN 'VALID_SSN_RETAINS_MATCH_ELIGIBILITY'
                WHEN r.DistinctDocumentCount>=ef.QuarantineDistinctDocumentThreshold OR r.PopulationPercentage>=ef.QuarantinePopulationPercentage THEN 'CONFIGURED_FREQUENCY_QUARANTINE'
                WHEN r.DistinctDocumentCount>=ef.HighFrequencyDistinctDocumentThreshold OR r.PopulationPercentage>=ef.HighFrequencyPopulationPercentage THEN 'HIGH_FREQUENCY_POLICY'
                ELSE 'WITHIN_CONFIGURED_FREQUENCY' END AS ClassificationReason,
         CASE WHEN r.ElementType='SSN' THEN 'REPORT_ONLY_NO_MATCH_SUPPRESSION'
             WHEN r.AnyValidObservation=0 THEN 'INVALID_ELEMENT_NULL'
             WHEN r.ElementType<>'SSN' AND ef.FrequencyGovernanceEnabled=1 AND ef.FrequencyQuarantineEnabled=1 AND @ApplyElementFrequencyQuarantine=1
                 AND (r.DistinctDocumentCount>=ef.QuarantineDistinctDocumentThreshold OR r.PopulationPercentage>=ef.QuarantinePopulationPercentage) THEN 'FINAL_MATCH_VALUE_NULL'
             WHEN r.ElementType<>'SSN' AND ef.FrequencyGovernanceEnabled=1
                 AND (r.DistinctDocumentCount>=ef.HighFrequencyDistinctDocumentThreshold OR r.PopulationPercentage>=ef.HighFrequencyPopulationPercentage) THEN 'HIGH_FREQUENCY_POLICY_APPLIED'
             ELSE 'MATCH_ELIGIBILITY_FOLLOWS_CONFIGURED_POLICY' END AS MatchingImpact
    INTO #Element_Frequency_Statistics
    FROM #Person_Element_Frequency_Raw r
    LEFT JOIN @ElementFrequency ef ON ef.ElementType=r.ElementType;
    CREATE UNIQUE CLUSTERED INDEX CX_Element_Frequency_Statistics ON #Element_Frequency_Statistics(ElementType,ElementValueHash);
    INSERT #Element_Frequency_Statistics
    (EntityType,ElementType,ElementValueHash,ElementValue,ExampleRawValue,DistinctDocumentCount,DistinctSourceRowCount,
     PopulationPercentage,ValueObservationCount,InvalidObservationCount,HighFrequencyDistinctDocumentThreshold,
     QuarantineDistinctDocumentThreshold,HighFrequencyPopulationPercentage,QuarantinePopulationPercentage,
     FrequencyGovernanceEnabled,FrequencyQuarantineEnabled,HighFrequencyRemainsMatchEligible,ElementClassification,
     ThresholdApplied,ClassificationReason,MatchingImpact)
    SELECT EntityType,ElementType,ElementValueHash,ElementValue,ExampleRawValue,DistinctDocumentCount,DistinctSourceRowCount,
           PopulationPercentage,ValueObservationCount,InvalidObservationCount,HighFrequencyDistinctDocumentThreshold,
           QuarantineDistinctDocumentThreshold,HighFrequencyPopulationPercentage,QuarantinePopulationPercentage,
           FrequencyGovernanceEnabled,FrequencyQuarantineEnabled,HighFrequencyRemainsMatchEligible,ElementClassification,
           ThresholdApplied,ClassificationReason,MatchingImpact
    FROM #Contact_Element_Frequency_Statistics;
    UPDATE f SET ClassificationReason=CASE f.ElementClassification
        WHEN 'INVALID' THEN 'INVALID_OR_PLACEHOLDER'
        WHEN 'QUARANTINED' THEN 'CONFIGURED_FREQUENCY_QUARANTINE'
        WHEN 'HIGH_FREQUENCY' THEN CASE WHEN f.ElementType='SSN' THEN 'SSN_ANOMALY_REPORT_ONLY'
            WHEN f.HighFrequencyRemainsMatchEligible=1 THEN 'HIGH_FREQUENCY_REPORT_ONLY' ELSE 'HIGH_FREQUENCY_POLICY' END
        ELSE CASE WHEN f.ElementType='SSN' THEN 'VALID_SSN_RETAINS_MATCH_ELIGIBILITY' ELSE 'WITHIN_CONFIGURED_FREQUENCY' END END,
        MatchingImpact=CASE WHEN f.ElementClassification IN ('INVALID','QUARANTINED') THEN 'FINAL_MATCH_VALUE_NULL'
            WHEN f.ElementType='SSN' OR f.HighFrequencyRemainsMatchEligible=1 THEN 'REPORT_ONLY_NO_MATCH_SUPPRESSION'
            WHEN f.ElementClassification='HIGH_FREQUENCY' THEN 'FINAL_MATCH_VALUE_NULL'
            ELSE 'MATCH_ELIGIBILITY_FOLLOWS_CONFIGURED_POLICY' END
    FROM #Element_Frequency_Statistics f;









































































































        UPDATE o      
            SET ElementClassification=CASE WHEN o.ElementValid=0 THEN 'INVALID' ELSE f.ElementClassification END,
               MatchEligibility=CONVERT(bit,CASE WHEN o.ElementValid=1 AND f.ElementClassification IN ('ELIGIBLE','HIGH_FREQUENCY')
                   AND (f.ElementClassification<>'HIGH_FREQUENCY' OR o.ElementType='SSN' OR EXISTS(SELECT 1 FROM @ElementFrequency ef WHERE ef.ElementType=o.ElementType AND ef.HighFrequencyRemainsMatchEligible=1)) THEN 1 ELSE 0 END),
               MatchReason=CASE WHEN o.ElementValid=0 THEN 'INVALID_OR_PLACEHOLDER'
                          WHEN f.ElementClassification='QUARANTINED' THEN 'FREQUENCY_QUARANTINED'
                          WHEN f.ElementClassification='INVALID' THEN 'INVALID_OR_PLACEHOLDER'
                                  WHEN f.ElementClassification='HIGH_FREQUENCY' THEN 'HIGH_FREQUENCY_POLICY'
                                  ELSE o.MatchReason END
    FROM #Person_Element_Observations o JOIN #Element_Frequency_Statistics f ON f.ElementType=o.ElementType AND f.ElementValueHash=o.ElementValueHash
    WHERE o.ElementType NOT IN ('EMAIL','TELEPHONE');
    UPDATE n SET SSNValueHash=CASE WHEN o.MatchEligibility=1 THEN n.SSNValueHash END
    FROM #Person_Nodes n JOIN #Person_Element_Observations o ON o.NodeID=n.NodeID AND o.ElementType='SSN';
    UPDATE n SET FirstNameValueHash=CASE WHEN o.MatchEligibility=1 THEN n.FirstNameValueHash END
    FROM #Person_Nodes n JOIN #Person_Element_Observations o ON o.NodeID=n.NodeID AND o.ElementType='FIRST_NAME';
    UPDATE n SET LastNameValueHash=CASE WHEN o.MatchEligibility=1 THEN n.LastNameValueHash END
    FROM #Person_Nodes n JOIN #Person_Element_Observations o ON o.NodeID=n.NodeID AND o.ElementType='LAST_NAME';
    UPDATE n SET DOBValueHash=CASE WHEN o.MatchEligibility=1 THEN n.DOBValueHash END,
                 DOBValue=CASE WHEN o.MatchEligibility=1 THEN n.DOBValue END
    FROM #Person_Nodes n JOIN #Person_Element_Observations o ON o.NodeID=n.NodeID AND o.ElementType='DOB';
    UPDATE n SET PropertyZIPHash=CASE WHEN o.MatchEligibility=1 THEN n.PropertyZIPHash END
    FROM #Person_Nodes n JOIN #Person_Element_Observations o ON o.NodeID=n.NodeID AND o.ElementType='PROPERTY_ZIP';
    UPDATE c SET MatchEligibility=o.MatchEligibility,MatchReason=o.MatchReason
    FROM #Person_Contact_Elements c JOIN #Person_Element_Observations o
      ON o.NodeID=c.NodeID AND o.ElementType=c.ElementType AND o.SourceColumn=c.SourceColumn AND o.ElementValueHash=c.ElementValueHash;
    ALTER TABLE #Person_Element_Observations ADD MatchValue varchar(93) NULL;
    UPDATE #Person_Element_Observations SET MatchValue=CASE WHEN MatchEligibility=1 THEN NormalizedValue END;

    SELECT q.ElementType,q.EligibleDocumentCount,q.QuarantinedDocumentCount,
        CONVERT(decimal(9,4),100.0*q.QuarantinedDocumentCount/NULLIF(q.EligibleDocumentCount,0)) AS QuarantinedDocumentPct,
        @MaximumAllowedElementQuarantinePct AS MaximumAllowedQuarantinePct
    INTO #Element_Quarantine_Impact
    FROM
    (
        SELECT o.ElementType,
            COUNT(DISTINCT CASE WHEN o.ElementValid=1 AND NULLIF(o.RecordKey,'') IS NOT NULL
                THEN CONCAT(o.SourceSystem,':',o.RecordKey) END) AS EligibleDocumentCount,
            COUNT(DISTINCT CASE WHEN o.ElementValid=1 AND o.ElementClassification='QUARANTINED' AND NULLIF(o.RecordKey,'') IS NOT NULL
                THEN CONCAT(o.SourceSystem,':',o.RecordKey) END) AS QuarantinedDocumentCount
        FROM #Person_Element_Observations o
        GROUP BY o.ElementType
    ) q;
    IF @DiagnosticLevel>=1
    BEGIN
        SELECT * FROM #Element_Quarantine_Impact ORDER BY QuarantinedDocumentPct DESC,ElementType;
        SELECT TOP (50) 'ELEMENT_VALUE_NOT_PERSON' AS RecordGrain,ElementType,ElementValue,ExampleRawValue,DistinctDocumentCount,PopulationPercentage,
            ElementClassification,ClassificationReason,MatchingImpact
        FROM #Element_Frequency_Statistics ORDER BY DistinctDocumentCount DESC,ElementType,ElementValue;
    END;
    IF @AbortOnExcessiveQuarantineRate=1 AND EXISTS
    (
        SELECT 1 FROM #Element_Quarantine_Impact
        WHERE ElementType<>'SSN' AND QuarantinedDocumentPct>@MaximumAllowedElementQuarantinePct
    )
    BEGIN
        SELECT TOP (1) @QuarantineStopMessage=CONCAT(N'Element quarantine stop: ',CONVERT(decimal(9,1),QuarantinedDocumentPct),
               N'% of records with a valid ',ElementType,N' have a quarantined (over-shared) ',ElementType,N' value; the limit is ',
               CONVERT(decimal(9,1),@MaximumAllowedElementQuarantinePct),N'% (setting MaximumAllowedElementQuarantinePct). ',
               COALESCE(@SmallInputHint,
                   N'Usually a few values shared by many records (a shared telephone line or mailbox, a placeholder) cause this: '
                   +N'review the QUARANTINED rows in #Element_Frequency_Statistics (also listed in the results), then add them to the '
                   +N'value policy (EMAIL_PLACEHOLDER, TELEPHONE_PLACEHOLDER) or adjust that element''s row of #ER_Element_Frequency '
                   +N'in the settings file. To accept this rate, raise MaximumAllowedElementQuarantinePct or set AbortOnExcessiveQuarantineRate to 0.'))
        FROM #Element_Quarantine_Impact
        WHERE ElementType<>'SSN' AND QuarantinedDocumentPct>@MaximumAllowedElementQuarantinePct
        ORDER BY QuarantinedDocumentPct DESC,ElementType;
        INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,Detail)
        VALUES('EXCESSIVE_ELEMENT_QUARANTINE','HIGH',LEFT(CONVERT(varchar(2048),@QuarantineStopMessage),1000));
        SELECT 'Element quarantine safety stop before Person components: values below are elements, not resolved people.' AS Status;
        SELECT * FROM #Element_Quarantine_Impact WHERE QuarantinedDocumentPct>@MaximumAllowedElementQuarantinePct
        ORDER BY QuarantinedDocumentPct DESC,ElementType;
        SELECT TOP (200) * FROM #Element_Frequency_Statistics WHERE ElementClassification='QUARANTINED'
        ORDER BY DistinctDocumentCount DESC,ElementType;
        SET @QuarantineStopMessage=REPLACE(@QuarantineStopMessage,N'%',N'%%'); -- THROW reserves %; doubling prints one.
        THROW 51022, @QuarantineStopMessage, 1;
    END;

    SET @PhaseEnd=SYSDATETIME();
    INSERT #Entity_Resolution_Performance
    (PhaseName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,ObservationNodeCount,CompoundCount)
    VALUES(@PhaseName,@PhaseStart,@PhaseEnd,(DATEDIFF_BIG(MILLISECOND,@PhaseStart,@PhaseEnd) / 60000.0),
        (SELECT COUNT_BIG(*) FROM #Element_Frequency_Statistics),(SELECT COUNT_BIG(*) FROM #Person_Nodes),
        (SELECT COUNT_BIG(*) FROM #Element_Frequency_Statistics));

        RAISERROR('Phase 3: constructing candidate Person compounds with inherited element eligibility.',0,1) WITH NOWAIT;
        SET @PhaseName='Person compound construction'; SET @PhaseStart=SYSDATETIME();
        CREATE TABLE #Person_Compounds
        (
         NodeID bigint NOT NULL,
         SourceSystem varchar(8) NOT NULL,
         SourceRowID bigint NOT NULL,
         RecordKey varchar(64) NULL,
         PersonRole varchar(16) NOT NULL,
         CompoundType varchar(40) NOT NULL,
         CompoundValue varchar(512) NOT NULL,
         CompoundHash binary(32) NOT NULL,
         CompoundClassification varchar(20) NOT NULL DEFAULT('ELIGIBLE'),
         MatchEligibility bit NOT NULL DEFAULT(1),
         AutonomousPersonMatchEnabled bit NOT NULL DEFAULT(1),
         MatchReason varchar(64) NOT NULL,
         CompoundDisplayValue varchar(256) NOT NULL,
         CompoundID bigint NULL
        );
        INSERT #Person_Compounds(NodeID,SourceSystem,SourceRowID,RecordKey,PersonRole,CompoundType,CompoundValue,CompoundHash,MatchEligibility,MatchReason,CompoundDisplayValue)
        SELECT n.NodeID,n.SourceSystem,n.SourceRowID,n.RecordKey,n.PersonRole,'Compound_SSN',
            CONCAT('SSN=',CONVERT(varchar(64),n.SSNValueHash,2)),
            HASHBYTES('SHA2_256',CONVERT(varbinary(512),CONCAT('SSN=',CONVERT(varchar(64),n.SSNValueHash,2)))),1,'MATCHED_BY_SSN',
            CONCAT('SSN=',n.SSNNormalizedInput)
        FROM #Person_Nodes n WHERE n.SSNValueHash IS NOT NULL AND n.SSNValid=1
        UNION ALL
        SELECT n.NodeID,n.SourceSystem,n.SourceRowID,n.RecordKey,n.PersonRole,'Compound_FN_LN_DOB',
            CONCAT('FN=',CONVERT(varchar(64),n.FirstNameValueHash,2),'|LN=',CONVERT(varchar(64),n.LastNameValueHash,2),'|DOB=',CONVERT(varchar(64),n.DOBValueHash,2)),
            HASHBYTES('SHA2_256',CONVERT(varbinary(512),CONCAT('FN=',CONVERT(varchar(64),n.FirstNameValueHash,2),'|LN=',CONVERT(varchar(64),n.LastNameValueHash,2),'|DOB=',CONVERT(varchar(64),n.DOBValueHash,2)))),1,'MATCHED_BY_NAME_DOB',
            CONCAT('FN=',n.FirstNameNormalizedInput,'|LN=',n.LastNameNormalizedInput,'|DOB=',CONVERT(char(10),n.RawDOBValue,23))
        FROM #Person_Nodes n WHERE n.FirstNameValueHash IS NOT NULL AND n.LastNameValueHash IS NOT NULL AND n.DOBValue IS NOT NULL AND n.DOBValueHash IS NOT NULL AND n.DOBAmbiguous=0
        UNION ALL
        SELECT n.NodeID,n.SourceSystem,n.SourceRowID,n.RecordKey,n.PersonRole,'Compound_FN_LN_Email',
            CONCAT('FN=',CONVERT(varchar(64),n.FirstNameValueHash,2),'|LN=',CONVERT(varchar(64),n.LastNameValueHash,2),'|EMAIL=',CONVERT(varchar(64),c.ElementValueHash,2)),
            HASHBYTES('SHA2_256',CONVERT(varbinary(512),CONCAT('FN=',CONVERT(varchar(64),n.FirstNameValueHash,2),'|LN=',CONVERT(varchar(64),n.LastNameValueHash,2),'|EMAIL=',CONVERT(varchar(64),c.ElementValueHash,2)))),c.MatchEligibility,
            CASE WHEN c.MatchEligibility=0 THEN c.MatchReason ELSE 'MATCHED_BY_NAME_EMAIL' END,
            CONCAT('FN=',n.FirstNameNormalizedInput,'|LN=',n.LastNameNormalizedInput,'|EMAIL=',c.NormalizedValue)
        FROM #Person_Nodes n JOIN #Person_Contact_Elements c ON c.NodeID=n.NodeID AND c.ElementType='EMAIL'
        WHERE n.FirstNameValueHash IS NOT NULL AND n.LastNameValueHash IS NOT NULL
        UNION ALL
        SELECT n.NodeID,n.SourceSystem,n.SourceRowID,n.RecordKey,n.PersonRole,'Compound_Email_DOB',
            CONCAT('EMAIL=',CONVERT(varchar(64),c.ElementValueHash,2),'|DOB=',CONVERT(varchar(64),n.DOBValueHash,2)),
            HASHBYTES('SHA2_256',CONVERT(varbinary(512),CONCAT('EMAIL=',CONVERT(varchar(64),c.ElementValueHash,2),'|DOB=',CONVERT(varchar(64),n.DOBValueHash,2)))),c.MatchEligibility,
            CASE WHEN c.MatchEligibility=0 THEN c.MatchReason ELSE 'MATCHED_BY_EMAIL_DOB' END,
            CONCAT('EMAIL=',c.NormalizedValue,'|DOB=',CONVERT(char(10),n.RawDOBValue,23))
        FROM #Person_Nodes n JOIN #Person_Contact_Elements c ON c.NodeID=n.NodeID AND c.ElementType='EMAIL'
        WHERE n.DOBValue IS NOT NULL AND n.DOBValueHash IS NOT NULL AND n.DOBAmbiguous=0
        UNION ALL
        SELECT n.NodeID,n.SourceSystem,n.SourceRowID,n.RecordKey,n.PersonRole,'Compound_Tel_DOB',
            CONCAT('TEL=',CONVERT(varchar(64),c.ElementValueHash,2),'|DOB=',CONVERT(varchar(64),n.DOBValueHash,2)),
            HASHBYTES('SHA2_256',CONVERT(varbinary(512),CONCAT('TEL=',CONVERT(varchar(64),c.ElementValueHash,2),'|DOB=',CONVERT(varchar(64),n.DOBValueHash,2)))),c.MatchEligibility,
            CASE WHEN c.MatchEligibility=0 THEN c.MatchReason ELSE 'MATCHED_BY_TELEPHONE_DOB' END,
            CONCAT('TEL=',c.NormalizedValue,'|DOB=',CONVERT(char(10),n.RawDOBValue,23))
        FROM #Person_Nodes n JOIN #Person_Contact_Elements c ON c.NodeID=n.NodeID AND c.ElementType='TELEPHONE'
        WHERE n.DOBValue IS NOT NULL AND n.DOBValueHash IS NOT NULL AND n.DOBAmbiguous=0
        UNION ALL
        SELECT n.NodeID,n.SourceSystem,n.SourceRowID,n.RecordKey,n.PersonRole,'Compound_Email_PrZIP',
            CONCAT('EMAIL=',CONVERT(varchar(64),c.ElementValueHash,2),'|PRZIP=',CONVERT(varchar(64),n.PropertyZIPHash,2)),
            HASHBYTES('SHA2_256',CONVERT(varbinary(512),CONCAT('EMAIL=',CONVERT(varchar(64),c.ElementValueHash,2),'|PRZIP=',CONVERT(varchar(64),n.PropertyZIPHash,2)))),c.MatchEligibility,
            CASE WHEN c.MatchEligibility=0 THEN c.MatchReason ELSE 'MATCHED_BY_EMAIL_PROPERTY_ZIP' END,
            CONCAT('EMAIL=',c.NormalizedValue,'|PRZIP=',n.PropertyZIP5Input)
        FROM #Person_Nodes n JOIN #Person_Contact_Elements c ON c.NodeID=n.NodeID AND c.ElementType='EMAIL'
        WHERE n.PropertyZIPHash IS NOT NULL
        UNION ALL
        SELECT n.NodeID,n.SourceSystem,n.SourceRowID,n.RecordKey,n.PersonRole,'Compound_Tel_PrZIP',
            CONCAT('TEL=',CONVERT(varchar(64),c.ElementValueHash,2),'|PRZIP=',CONVERT(varchar(64),n.PropertyZIPHash,2)),
            HASHBYTES('SHA2_256',CONVERT(varbinary(512),CONCAT('TEL=',CONVERT(varchar(64),c.ElementValueHash,2),'|PRZIP=',CONVERT(varchar(64),n.PropertyZIPHash,2)))),c.MatchEligibility,
            CASE WHEN c.MatchEligibility=0 THEN c.MatchReason ELSE 'MATCHED_BY_TELEPHONE_PROPERTY_ZIP' END,
            CONCAT('TEL=',c.NormalizedValue,'|PRZIP=',n.PropertyZIP5Input)
        FROM #Person_Nodes n JOIN #Person_Contact_Elements c ON c.NodeID=n.NodeID AND c.ElementType='TELEPHONE'
        WHERE n.PropertyZIPHash IS NOT NULL;
        CREATE CLUSTERED INDEX CX_Person_Compounds ON #Person_Compounds(CompoundType,CompoundHash,NodeID);
        CREATE NONCLUSTERED INDEX IX_Person_Compounds_Node ON #Person_Compounds(NodeID,CompoundType) INCLUDE(CompoundHash,PersonRole);

        SET @PhaseEnd=SYSDATETIME();
        INSERT #Entity_Resolution_Performance
        (PhaseName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,ObservationNodeCount,CompoundCount)
        VALUES(@PhaseName,@PhaseStart,@PhaseEnd,(DATEDIFF_BIG(MILLISECOND,@PhaseStart,@PhaseEnd) / 60000.0),
            (SELECT COUNT_BIG(*) FROM #Person_Compounds),(SELECT COUNT_BIG(*) FROM #Person_Nodes),
            (SELECT COUNT_BIG(*) FROM #Person_Compounds));

        CREATE TABLE #Person_Compound_Matching_Policy
        (
         CompoundType varchar(40) NOT NULL PRIMARY KEY,
         AutonomousPersonMatchEnabled bit NOT NULL,
         FrequencyGovernanceEnabled bit NOT NULL,
         FrequencyQuarantineEnabled bit NOT NULL,
         HighFrequencyRemainsMatchEligible bit NOT NULL,
         PolicyStatus varchar(24) NOT NULL,
         PolicyDescription varchar(500) NOT NULL
        );
        INSERT #Person_Compound_Matching_Policy VALUES
         ('Compound_SSN',1,0,0,1,'ENABLED','Structurally valid SSN is autonomous; frequency creates report-only anomalies and never suppresses matching.');
        INSERT #Person_Compound_Matching_Policy
        SELECT CompoundType,AutonomousPersonMatchEnabled,FrequencyGovernanceEnabled,FrequencyQuarantineEnabled,
            HighFrequencyRemainsMatchEligible,
            CASE WHEN AutonomousPersonMatchEnabled=1 THEN 'ENABLED' ELSE 'EVIDENCE_ONLY' END,
            CASE WHEN AutonomousPersonMatchEnabled=1 THEN 'Eligible complete compound may consolidate a Person component.'
              ELSE 'Retained for lineage and diagnostics; cannot independently consolidate a Person component.' END
        FROM @CompoundFrequency;

        SET @PhaseName='Person compound frequency governance'; SET @PhaseStart=SYSDATETIME();
        SELECT c.CompoundType,c.CompoundHash,c.CompoundValue,
            MIN(c.CompoundDisplayValue) AS CompoundDisplayValue,
            COUNT(DISTINCT CASE WHEN NULLIF(c.RecordKey,'') IS NOT NULL THEN CONCAT(c.SourceSystem,':',c.RecordKey) END) AS DistinctDocumentCount,
            COUNT(DISTINCT CONCAT(c.SourceSystem,':',CONVERT(varchar(20),c.SourceRowID))) AS DistinctSourceRowCount,
            COUNT(DISTINCT c.PersonRole) AS DistinctPersonRoleCount,
            CONVERT(decimal(9,4),100.0*COUNT(DISTINCT CASE WHEN NULLIF(c.RecordKey,'') IS NOT NULL THEN CONCAT(c.SourceSystem,':',c.RecordKey) END)/NULLIF(@PersonPopulationDocuments,0)) AS PopulationPercentage
        INTO #Person_Compound_Frequency_Raw
        FROM #Person_Compounds c
        GROUP BY c.CompoundType,c.CompoundHash,c.CompoundValue;
        CREATE UNIQUE CLUSTERED INDEX CX_Person_Compound_Frequency_Raw ON #Person_Compound_Frequency_Raw(CompoundType,CompoundHash,CompoundValue);

        SELECT r.CompoundType,r.CompoundHash,r.CompoundValue,r.CompoundDisplayValue,r.DistinctDocumentCount,r.DistinctSourceRowCount,r.DistinctPersonRoleCount,r.PopulationPercentage,
                cf.HighFrequencyDistinctDocumentThreshold,cf.QuarantineDistinctDocumentThreshold,
                cf.HighFrequencyPopulationPercentage,cf.QuarantinePopulationPercentage,cf.FrequencyGovernanceEnabled,
                cf.FrequencyQuarantineEnabled,cf.HighFrequencyRemainsMatchEligible,cf.AutonomousPersonMatchEnabled,
            CASE WHEN @ApplyCompoundFrequencyQuarantine=1 AND cf.FrequencyGovernanceEnabled=1 AND cf.FrequencyQuarantineEnabled=1
                AND (r.DistinctDocumentCount>=cf.QuarantineDistinctDocumentThreshold OR r.PopulationPercentage>=cf.QuarantinePopulationPercentage) THEN 'QUARANTINED'
              WHEN cf.FrequencyGovernanceEnabled=1
                AND (r.DistinctDocumentCount>=cf.HighFrequencyDistinctDocumentThreshold OR r.PopulationPercentage>=cf.HighFrequencyPopulationPercentage) THEN 'HIGH_FREQUENCY'
              ELSE 'ELIGIBLE' END AS CompoundClassification,
            CASE WHEN r.DistinctDocumentCount>=cf.QuarantineDistinctDocumentThreshold THEN cf.QuarantineDistinctDocumentThreshold ELSE cf.HighFrequencyDistinctDocumentThreshold END AS ThresholdApplied,
                        CONVERT(varchar(64),CASE WHEN @ApplyCompoundFrequencyQuarantine=1 AND cf.FrequencyQuarantineEnabled=1
                                AND (r.DistinctDocumentCount>=cf.QuarantineDistinctDocumentThreshold OR r.PopulationPercentage>=cf.QuarantinePopulationPercentage) THEN 'CONFIGURED_COMPOUND_QUARANTINE'
                            WHEN r.DistinctDocumentCount>=cf.HighFrequencyDistinctDocumentThreshold OR r.PopulationPercentage>=cf.HighFrequencyPopulationPercentage THEN 'HIGH_FREQUENCY_POLICY'
                            ELSE 'WITHIN_CONFIGURED_FREQUENCY' END) AS ClassificationReason,
            CASE WHEN @ApplyCompoundFrequencyQuarantine=1 AND cf.FrequencyQuarantineEnabled=1
                AND (r.DistinctDocumentCount>=cf.QuarantineDistinctDocumentThreshold OR r.PopulationPercentage>=cf.QuarantinePopulationPercentage) THEN 'CANNOT_CONNECT_COMPONENTS'
              WHEN cf.AutonomousPersonMatchEnabled=0 THEN 'EVIDENCE_ONLY_NO_AUTONOMOUS_CONNECTIVITY'
              ELSE 'AUTHORIZED_PER_DETERMINISTIC_OR_POLICY' END AS MatchingImpact
        INTO #Person_Compound_Frequency_Statistics
        FROM #Person_Compound_Frequency_Raw r
        JOIN @CompoundFrequency cf ON cf.CompoundType=r.CompoundType;
        CREATE UNIQUE CLUSTERED INDEX CX_Person_Compound_Frequency_Statistics ON #Person_Compound_Frequency_Statistics(CompoundType,CompoundHash,CompoundValue);
           INSERT #Person_Compound_Frequency_Statistics
        (CompoundType,CompoundHash,CompoundValue,CompoundDisplayValue,DistinctDocumentCount,DistinctSourceRowCount,DistinctPersonRoleCount,PopulationPercentage,
            HighFrequencyDistinctDocumentThreshold,QuarantineDistinctDocumentThreshold,HighFrequencyPopulationPercentage,QuarantinePopulationPercentage,
            FrequencyGovernanceEnabled,FrequencyQuarantineEnabled,HighFrequencyRemainsMatchEligible,AutonomousPersonMatchEnabled,
            CompoundClassification,ThresholdApplied,ClassificationReason,MatchingImpact)
        SELECT r.CompoundType,r.CompoundHash,r.CompoundValue,r.CompoundDisplayValue,r.DistinctDocumentCount,r.DistinctSourceRowCount,r.DistinctPersonRoleCount,r.PopulationPercentage,
               @SSN_HighFrequency_DocumentThreshold,0,0,0,1,0,1,1,
               CASE WHEN r.DistinctDocumentCount>=@SSN_HighFrequency_DocumentThreshold THEN 'HIGH_FREQUENCY' ELSE 'ELIGIBLE' END,
               @SSN_HighFrequency_DocumentThreshold,
               CASE WHEN r.DistinctDocumentCount>=@SSN_HighFrequency_DocumentThreshold THEN 'SSN_ANOMALY_REPORT_ONLY' ELSE 'VALID_SSN_RETAINS_MATCH_ELIGIBILITY' END,
               'REPORT_ONLY_NO_MATCH_SUPPRESSION'
         FROM #Person_Compound_Frequency_Raw r WHERE r.CompoundType='Compound_SSN';
        IF @DiagnosticLevel>=1
            SELECT TOP (50) CompoundType,CompoundDisplayValue,DistinctDocumentCount,PopulationPercentage,
                CompoundClassification,AutonomousPersonMatchEnabled,MatchingImpact
            FROM #Person_Compound_Frequency_Statistics
            ORDER BY DistinctDocumentCount DESC,CompoundType,CompoundDisplayValue;

        UPDATE c SET c.CompoundClassification=s.CompoundClassification,
               c.MatchEligibility=CONVERT(bit,CASE WHEN c.MatchEligibility=0 OR s.CompoundClassification='QUARANTINED'
                   OR (s.CompoundClassification='HIGH_FREQUENCY' AND p.HighFrequencyRemainsMatchEligible=0) THEN 0 ELSE 1 END),
               c.AutonomousPersonMatchEnabled=p.AutonomousPersonMatchEnabled,
               c.MatchReason=CASE WHEN c.MatchEligibility=0 THEN c.MatchReason
                                  WHEN s.CompoundClassification='QUARANTINED' THEN 'QUARANTINED_COMPOUND'
                                  WHEN s.CompoundClassification='HIGH_FREQUENCY' AND p.HighFrequencyRemainsMatchEligible=0 THEN 'HIGH_FREQUENCY_COMPOUND'
                                  ELSE c.MatchReason END
        FROM #Person_Compounds c
        JOIN #Person_Compound_Frequency_Statistics s ON s.CompoundType=c.CompoundType AND s.CompoundHash=c.CompoundHash AND s.CompoundValue=c.CompoundValue
        JOIN #Person_Compound_Matching_Policy p ON p.CompoundType=c.CompoundType;

                IF @CollectPerformanceMetrics=1
                BEGIN
                    SET @TelemetryStage='Person compound construction audit'; SET @TelemetryStart=SYSDATETIME();
                    INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
                    RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
                END;
                SELECT x.CompoundType,x.ConstructionReason,COUNT_BIG(*) AS AffectedObservationCount
                INTO #Person_Compound_Construction_Audit
                FROM
                (
                        SELECT n.NodeID,v.CompoundType,
                                     CASE WHEN EXISTS(SELECT 1 FROM #Person_Compounds pc WHERE pc.NodeID=n.NodeID AND pc.CompoundType=v.CompoundType
                                                        AND pc.MatchEligibility=0 AND pc.MatchReason='FREQUENCY_QUARANTINED') THEN 'QUARANTINED_REQUIRED_ELEMENT'
                                                WHEN EXISTS(SELECT 1 FROM #Person_Compounds pc WHERE pc.NodeID=n.NodeID AND pc.CompoundType=v.CompoundType
                                                        AND pc.MatchEligibility=0 AND pc.MatchReason IN ('HIGH_FREQUENCY_POLICY','INVALID_OR_PLACEHOLDER')) THEN 'INELIGIBLE_REQUIRED_ELEMENT'
                                                WHEN v.IsComplete=1 THEN 'COMPOUND_CONSTRUCTED'
                                                WHEN n.DOBAmbiguous=1 AND v.CompoundType IN ('Compound_FN_LN_DOB','Compound_Email_DOB','Compound_Tel_DOB') THEN 'AMBIGUOUS_PERSON_DOB'
                                                WHEN EXISTS(SELECT 1 FROM #Person_Element_Observations o WHERE o.NodeID=n.NodeID AND o.ElementType IN (v.RequiredElement1,v.RequiredElement2,v.RequiredElement3) AND o.MatchEligibility=0 AND o.MatchReason IN ('FREQUENCY_QUARANTINED','HIGH_FREQUENCY_POLICY')) THEN 'QUARANTINED_REQUIRED_ELEMENT'
                                                WHEN EXISTS(SELECT 1 FROM #Person_Element_Observations o WHERE o.NodeID=n.NodeID AND o.ElementType IN (v.RequiredElement1,v.RequiredElement2,v.RequiredElement3) AND o.ElementClassification='INVALID') THEN 'INVALID_REQUIRED_ELEMENT'
                                                WHEN EXISTS
                                                (
                                                        SELECT 1 FROM #SrcA_Entity_Bridge b WHERE n.SourceSystem='SRC_A' AND b.SourceSystem='SRC_A' AND b.SourceRowID=n.SourceRowID
                                                            AND ((v.RequiredElement1='EMAIL' AND b.EntityType='EMAIL' AND b.PersonRole<>n.PersonRole)
                                                                OR (v.RequiredElement2='EMAIL' AND b.EntityType='EMAIL' AND b.PersonRole<>n.PersonRole)
                                                                OR (v.RequiredElement3='EMAIL' AND b.EntityType='EMAIL' AND b.PersonRole<>n.PersonRole)
                                                                OR ((v.RequiredElement1='TELEPHONE' OR v.RequiredElement2='TELEPHONE' OR v.RequiredElement3='TELEPHONE') AND b.EntityType='TELEPHONE' AND b.PersonRole='UNKNOWN'))
                                                ) OR EXISTS
                                                (
                                                        SELECT 1 FROM #SrcB_Entity_Bridge b WHERE n.SourceSystem='SRC_B' AND b.SourceSystem='SRC_B' AND b.SourceRowID=n.SourceRowID
                                                            AND ((v.RequiredElement1='EMAIL' AND b.EntityType='EMAIL' AND b.PersonRole<>n.PersonRole)
                                                                OR (v.RequiredElement2='EMAIL' AND b.EntityType='EMAIL' AND b.PersonRole<>n.PersonRole)
                                                                OR (v.RequiredElement3='EMAIL' AND b.EntityType='EMAIL' AND b.PersonRole<>n.PersonRole)
                                                                OR ((v.RequiredElement1='TELEPHONE' OR v.RequiredElement2='TELEPHONE' OR v.RequiredElement3='TELEPHONE') AND b.EntityType='TELEPHONE' AND b.PersonRole='UNKNOWN'))
                                                ) THEN 'CONTACT_OWNED_BY_OTHER_ROLE'
                                                ELSE 'MISSING_REQUIRED_ELEMENT' END AS ConstructionReason
                        FROM #Person_Nodes n
                        CROSS APPLY (VALUES
                                ('Compound_SSN',CASE WHEN n.SSNValueHash IS NOT NULL THEN 1 ELSE 0 END,'SSN',NULL,NULL),
                                ('Compound_FN_LN_DOB',CASE WHEN n.FirstNameValueHash IS NOT NULL AND n.LastNameValueHash IS NOT NULL AND n.DOBValue IS NOT NULL AND n.DOBValueHash IS NOT NULL AND n.DOBAmbiguous=0 THEN 1 ELSE 0 END,'FIRST_NAME','LAST_NAME','DOB'),
                                ('Compound_FN_LN_Email',CASE WHEN n.FirstNameValueHash IS NOT NULL AND n.LastNameValueHash IS NOT NULL AND EXISTS(SELECT 1 FROM #Person_Contact_Elements c WHERE c.NodeID=n.NodeID AND c.ElementType='EMAIL') THEN 1 ELSE 0 END,'FIRST_NAME','LAST_NAME','EMAIL'),
                                ('Compound_Email_DOB',CASE WHEN n.DOBValue IS NOT NULL AND n.DOBValueHash IS NOT NULL AND n.DOBAmbiguous=0 AND EXISTS(SELECT 1 FROM #Person_Contact_Elements c WHERE c.NodeID=n.NodeID AND c.ElementType='EMAIL') THEN 1 ELSE 0 END,'EMAIL','DOB',NULL),
                                ('Compound_Tel_DOB',CASE WHEN n.DOBValue IS NOT NULL AND n.DOBValueHash IS NOT NULL AND n.DOBAmbiguous=0 AND EXISTS(SELECT 1 FROM #Person_Contact_Elements c WHERE c.NodeID=n.NodeID AND c.ElementType='TELEPHONE') THEN 1 ELSE 0 END,'TELEPHONE','DOB',NULL),
                                ('Compound_Email_PrZIP',CASE WHEN n.PropertyZIPHash IS NOT NULL AND EXISTS(SELECT 1 FROM #Person_Contact_Elements c WHERE c.NodeID=n.NodeID AND c.ElementType='EMAIL') THEN 1 ELSE 0 END,'EMAIL','PROPERTY_ZIP',NULL),
                                ('Compound_Tel_PrZIP',CASE WHEN n.PropertyZIPHash IS NOT NULL AND EXISTS(SELECT 1 FROM #Person_Contact_Elements c WHERE c.NodeID=n.NodeID AND c.ElementType='TELEPHONE') THEN 1 ELSE 0 END,'TELEPHONE','PROPERTY_ZIP',NULL)
                        ) v(CompoundType,IsComplete,RequiredElement1,RequiredElement2,RequiredElement3)
                ) x
                GROUP BY x.CompoundType,x.ConstructionReason;
                SET @TelemetryRows=@@ROWCOUNT;
                CREATE UNIQUE CLUSTERED INDEX CX_Person_Compound_Construction_Audit ON #Person_Compound_Construction_Audit(CompoundType,ConstructionReason);
                IF @CollectPerformanceMetrics=1
                BEGIN
                    SET @TelemetryEnd=SYSDATETIME();
                    INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
                    VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),@TelemetryRows,'COMPLETED');
                    RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
                    SET @TelemetryStage=NULL;
                END;

          IF @AbortOnExcessiveQuarantineRate=1 AND EXISTS
          (
           SELECT c.CompoundType
           FROM #Person_Compounds c JOIN #Person_Compound_Frequency_Statistics f ON f.CompoundType=c.CompoundType AND f.CompoundHash=c.CompoundHash
           WHERE f.CompoundClassification='QUARANTINED'
           GROUP BY c.CompoundType
           HAVING 100.0*COUNT(DISTINCT CASE WHEN NULLIF(c.RecordKey,'') IS NOT NULL THEN CONCAT(c.SourceSystem,':',c.RecordKey) END)
              /NULLIF(@PersonPopulationDocuments,0)>@MaximumAllowedCompoundQuarantinePct
          )
        BEGIN
         SELECT TOP (1) @QuarantineStopMessage=CONCAT(N'Person compound quarantine stop: ',CONVERT(decimal(9,1),q.QuarantinedPct),
                N'% of person records have a quarantined (over-shared) ',q.CompoundType,N' combination; the limit is ',
                CONVERT(decimal(9,1),@MaximumAllowedCompoundQuarantinePct),N'% (setting MaximumAllowedCompoundQuarantinePct). ',
                COALESCE(@SmallInputHint,
                    N'Usually test or placeholder people repeated across many records cause this: review the QUARANTINED rows in '
                    +N'#Person_Compound_Frequency_Statistics (also listed in the results), then exclude those values in the value policy '
                    +N'or adjust that compound''s row of #ER_Compound_Frequency in the settings file. To accept this rate, raise '
                    +N'MaximumAllowedCompoundQuarantinePct or set AbortOnExcessiveQuarantineRate to 0.'))
         FROM
         (
             SELECT c.CompoundType,
                    100.0*COUNT(DISTINCT CASE WHEN NULLIF(c.RecordKey,'') IS NOT NULL THEN CONCAT(c.SourceSystem,':',c.RecordKey) END)
                    /NULLIF(@PersonPopulationDocuments,0) AS QuarantinedPct
             FROM #Person_Compounds c JOIN #Person_Compound_Frequency_Statistics f ON f.CompoundType=c.CompoundType AND f.CompoundHash=c.CompoundHash
             WHERE f.CompoundClassification='QUARANTINED'
             GROUP BY c.CompoundType
         ) q
         ORDER BY q.QuarantinedPct DESC,q.CompoundType;
         INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,Detail)
         VALUES('EXCESSIVE_COMPOUND_QUARANTINE','HIGH',LEFT(CONVERT(varchar(2048),@QuarantineStopMessage),1000));
         SELECT * FROM #Person_Compound_Frequency_Statistics ORDER BY CompoundType,CompoundClassification DESC,DistinctDocumentCount DESC;
         SET @QuarantineStopMessage=REPLACE(@QuarantineStopMessage,N'%',N'%%'); -- THROW reserves %; doubling prints one.
         THROW 51023, @QuarantineStopMessage, 1;
        END;

        SET @PhaseEnd=SYSDATETIME();
        INSERT #Entity_Resolution_Performance
        (PhaseName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,ObservationNodeCount,CompoundCount,MembershipCount)
        VALUES(@PhaseName,@PhaseStart,@PhaseEnd,(DATEDIFF_BIG(MILLISECOND,@PhaseStart,@PhaseEnd) / 60000.0),
            (SELECT COUNT_BIG(*) FROM #Person_Compound_Frequency_Statistics),(SELECT COUNT_BIG(*) FROM #Person_Nodes),
            (SELECT COUNT_BIG(*) FROM #Person_Compound_Frequency_Statistics),NULL);

        IF @CollectPerformanceMetrics=1
        BEGIN
            SET @TelemetryStage='Person membership and governance summaries'; SET @TelemetryStart=SYSDATETIME();
            INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
            RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
        END;
        SELECT c.CompoundType,c.CompoundHash,c.CompoundValue,
            CONVERT(bigint,ROW_NUMBER() OVER(ORDER BY c.CompoundType,c.CompoundHash,c.CompoundValue)) AS CompoundID,
            c.CompoundClassification,c.MatchEligibility,c.AutonomousPersonMatchEnabled
        INTO #Person_Compounds_Distinct
        FROM
        (
           SELECT CompoundType,CompoundHash,CompoundValue,MAX(CompoundClassification) AS CompoundClassification,
             MAX(CONVERT(int,MatchEligibility)) AS MatchEligibility,MAX(CONVERT(int,AutonomousPersonMatchEnabled)) AS AutonomousPersonMatchEnabled
           FROM #Person_Compounds GROUP BY CompoundType,CompoundHash,CompoundValue
        ) c;
          CREATE UNIQUE CLUSTERED INDEX CX_Person_Compounds_Distinct ON #Person_Compounds_Distinct(CompoundID);
          CREATE UNIQUE NONCLUSTERED INDEX UX_Person_Compounds_Distinct_Value ON #Person_Compounds_Distinct(CompoundType,CompoundHash,CompoundValue);
          UPDATE c SET CompoundID=d.CompoundID FROM #Person_Compounds c JOIN #Person_Compounds_Distinct d ON d.CompoundType=c.CompoundType AND d.CompoundHash=c.CompoundHash AND d.CompoundValue=c.CompoundValue;

        CREATE TABLE #Person_Compound_Membership
        (
         CompoundID bigint NOT NULL,
         NodeID bigint NOT NULL,
         CompoundType varchar(40) NOT NULL,
         CompoundValue varchar(512) NOT NULL,
         CompoundHash binary(32) NOT NULL,
         PersonRole varchar(16) NOT NULL,
         MatchReason varchar(64) NOT NULL,
         PRIMARY KEY(CompoundID,NodeID)
        );
        INSERT #Person_Compound_Membership
        SELECT DISTINCT c.CompoundID,c.NodeID,c.CompoundType,c.CompoundValue,c.CompoundHash,c.PersonRole,c.MatchReason
        FROM #Person_Compounds c
        JOIN #Person_Compounds_Distinct d ON d.CompoundID=c.CompoundID
        WHERE c.MatchEligibility=1 AND c.AutonomousPersonMatchEnabled=1 AND d.MatchEligibility=1;
        CREATE NONCLUSTERED INDEX IX_Person_Compound_Membership_Node ON #Person_Compound_Membership(NodeID,CompoundID) INCLUDE(CompoundType,CompoundHash,PersonRole,MatchReason);

          SELECT f.EntityType,f.ElementType,
              MAX(f.HighFrequencyDistinctDocumentThreshold) AS HighFrequencyDistinctDocumentThreshold,
              MAX(f.QuarantineDistinctDocumentThreshold) AS QuarantineDistinctDocumentThreshold,
              MAX(f.HighFrequencyPopulationPercentage) AS HighFrequencyPopulationPercentage,
              MAX(f.QuarantinePopulationPercentage) AS QuarantinePopulationPercentage,
              MAX(CONVERT(int,f.FrequencyGovernanceEnabled)) AS FrequencyGovernanceEnabled,
              MAX(CONVERT(int,f.FrequencyQuarantineEnabled)) AS FrequencyQuarantineEnabled,
              MAX(CONVERT(int,f.HighFrequencyRemainsMatchEligible)) AS HighFrequencyRemainsMatchEligible,
              COUNT_BIG(*) AS ObservedDistinctValueCount,MAX(f.DistinctDocumentCount) AS MaximumDistinctDocumentCount,
              SUM(CASE WHEN f.ElementClassification='ELIGIBLE' THEN 1 ELSE 0 END) AS EligibleValueCount,
              SUM(CASE WHEN f.ElementClassification='HIGH_FREQUENCY' THEN 1 ELSE 0 END) AS HighFrequencyValueCount,
              SUM(CASE WHEN f.ElementClassification='QUARANTINED' THEN 1 ELSE 0 END) AS QuarantinedValueCount,
              SUM(CASE WHEN f.ElementClassification='INVALID' THEN 1 ELSE 0 END) AS InvalidValueCount,
                COUNT(DISTINCT CASE WHEN f.ElementClassification='QUARANTINED' THEN CONCAT(o.SourceSystem,':',CONVERT(varchar(20),o.SourceRowID)) END) AS AffectedSourceRowCount,
                COUNT(DISTINCT CASE WHEN f.ElementClassification='QUARANTINED' THEN CONCAT(o.SourceSystem,':',CONVERT(varchar(20),o.SourceRowID),':',o.SourceColumn) END) AS QuarantinedObservationCount
          FROM #Element_Frequency_Statistics f
          LEFT JOIN #Person_Element_Observations o ON o.ElementType=f.ElementType AND o.ElementValueHash=f.ElementValueHash
          GROUP BY f.EntityType,f.ElementType ORDER BY f.EntityType,f.ElementType;
          SELECT f.CompoundType,
              MAX(f.HighFrequencyDistinctDocumentThreshold) AS HighFrequencyDistinctDocumentThreshold,
              MAX(f.QuarantineDistinctDocumentThreshold) AS QuarantineDistinctDocumentThreshold,
              MAX(f.HighFrequencyPopulationPercentage) AS HighFrequencyPopulationPercentage,
              MAX(f.QuarantinePopulationPercentage) AS QuarantinePopulationPercentage,
              MAX(CONVERT(int,f.FrequencyGovernanceEnabled)) AS FrequencyGovernanceEnabled,
              MAX(CONVERT(int,f.FrequencyQuarantineEnabled)) AS FrequencyQuarantineEnabled,
              MAX(CONVERT(int,f.HighFrequencyRemainsMatchEligible)) AS HighFrequencyRemainsMatchEligible,
              MAX(CONVERT(int,f.AutonomousPersonMatchEnabled)) AS AutonomousPersonMatchEnabled,
              COUNT_BIG(*) AS ObservedDistinctCompoundCount,MAX(f.DistinctDocumentCount) AS MaximumDistinctDocumentCount,
              SUM(CASE WHEN f.CompoundClassification='ELIGIBLE' THEN 1 ELSE 0 END) AS EligibleCompoundCount,
              SUM(CASE WHEN f.CompoundClassification='HIGH_FREQUENCY' THEN 1 ELSE 0 END) AS HighFrequencyCompoundCount,
              SUM(CASE WHEN f.CompoundClassification='QUARANTINED' THEN 1 ELSE 0 END) AS QuarantinedCompoundCount,
              SUM(CASE WHEN f.CompoundClassification='QUARANTINED' THEN f.DistinctSourceRowCount ELSE 0 END) AS QuarantinedSourceRowMemberships,
              SUM(CASE WHEN f.CompoundClassification='QUARANTINED' THEN CONVERT(decimal(38,0),f.DistinctDocumentCount)*(f.DistinctDocumentCount-1)/2 ELSE 0 END) AS PotentialPairRelationshipsPrevented
          FROM #Person_Compound_Frequency_Statistics f
          GROUP BY f.CompoundType ORDER BY f.CompoundType;
          SELECT * FROM #Person_Compound_Construction_Audit ORDER BY CompoundType,ConstructionReason;
          SET @TelemetryRows=@@ROWCOUNT;
          IF @CollectPerformanceMetrics=1
          BEGIN
              SET @TelemetryEnd=SYSDATETIME();
              INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
              VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),@TelemetryRows,'COMPLETED');
              RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
              SET @TelemetryStage=NULL;
          END;
         RAISERROR('Phase 3: resolving transitive Person components.',0,1) WITH NOWAIT;
         SET @PhaseName='Person component consolidation'; SET @PhaseStart=SYSDATETIME();
         CREATE TABLE #Person_Components(NodeID bigint NOT NULL PRIMARY KEY,ComponentID bigint NOT NULL);
         INSERT #Person_Components SELECT NodeID,NodeID FROM #Person_Nodes;
         CREATE NONCLUSTERED INDEX IX_Person_Components_Component ON #Person_Components(ComponentID,NodeID);
         CREATE TABLE #Person_Touched(NodeID bigint NOT NULL PRIMARY KEY,OldComponentID bigint NOT NULL,NewComponentID bigint NOT NULL);
         CREATE TABLE #Person_Decision_Proposals
         (
             IterationNumber int NOT NULL,
             LeftComponentID bigint NOT NULL,
             RightComponentID bigint NOT NULL,
             CompoundID bigint NOT NULL,
             RightWitnessNodeID bigint NULL,
             LeftWitnessNodeID bigint NULL,
             PRIMARY KEY(IterationNumber,LeftComponentID,RightComponentID)
         );
         CREATE TABLE #Person_Label_History
         (
             IterationNumber int NOT NULL,
             NodeID bigint NOT NULL,
             OldComponentID bigint NOT NULL,
             NewComponentID bigint NOT NULL,
             PRIMARY KEY(NodeID,IterationNumber)
         );
         -- Same ledger design as #Address_Consolidation_Decisions (scope, effect, decision-time and final-component conflicts).
         CREATE TABLE #Person_Consolidation_Decisions
         (
             ProposedConsolidationID bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
             EntityType varchar(16) NOT NULL,
             DecisionScope varchar(16) NOT NULL,
             DecisionEffect varchar(24) NOT NULL,
             LeftComponentID bigint NULL,
             RightComponentID bigint NULL,
             CompoundType varchar(40) NULL,
             CompoundHash binary(32) NULL,
             LeftWitnessNodeID bigint NULL,
             RightWitnessNodeID bigint NULL,
             MatchReason varchar(64) NOT NULL,
             ComponentConsolidationDecision varchar(48) NOT NULL,
             ComponentConsolidationDecisionReason varchar(64) NOT NULL,
             HasConflict bit NOT NULL,
             ConflictType varchar(1000) NULL,
             ContradictingValueCount bigint NOT NULL,
             IterationNumber int NOT NULL,
             ConflictAttribution varchar(32) NULL,
             EdgeConflictTypes varchar(400) NULL,
             DecisionConflictTypes varchar(400) NULL,
             FinalComponentID bigint NULL,
             FinalComponentConflictTypes varchar(1000) NULL,
             AffectedObservationCount bigint NULL
         );
         -- Compounds never constructed, from #Person_Compound_Construction_Audit (counts only).
         IF @CaptureConsolidationDecisions=1 AND @DiagnosticLevel>=1
             INSERT #Person_Consolidation_Decisions
             (EntityType,DecisionScope,DecisionEffect,CompoundType,MatchReason,ComponentConsolidationDecision,ComponentConsolidationDecisionReason,
              HasConflict,ContradictingValueCount,IterationNumber,AffectedObservationCount)
             SELECT 'PERSON','AGGREGATE','NOT_CONSTRUCTED',CompoundType,ConstructionReason,'CONSOLIDATION_REJECTED_INCOMPLETE_COMPOUND',
                 CASE ConstructionReason WHEN 'QUARANTINED_REQUIRED_ELEMENT' THEN 'ELEMENT_QUARANTINED' ELSE 'MISSING_REQUIRED_ELEMENT' END,
                 0,0,0,AffectedObservationCount
             FROM #Person_Compound_Construction_Audit
             WHERE ConstructionReason<>'COMPOUND_CONSTRUCTED';
         WHILE @PersonRowsUpdated>0 AND @PersonIteration<@MaximumIterations
         BEGIN
             SET @PersonIteration+=1;
             SET @IterationStart=SYSDATETIME();
             TRUNCATE TABLE #Person_Touched;
             IF OBJECT_ID('tempdb..#Person_Compound_Min') IS NOT NULL DROP TABLE #Person_Compound_Min;
             IF OBJECT_ID('tempdb..#Person_Next') IS NOT NULL DROP TABLE #Person_Next;
             SELECT m.CompoundID,MIN(c.ComponentID) AS MinComponentID
             INTO #Person_Compound_Min
             FROM #Person_Compound_Membership m JOIN #Person_Components c ON c.NodeID=m.NodeID
             GROUP BY m.CompoundID;
             CREATE UNIQUE CLUSTERED INDEX CX_Person_Compound_Min ON #Person_Compound_Min(CompoundID);
             SELECT m.NodeID,MIN(cm.MinComponentID) AS NewComponentID
             INTO #Person_Next
             FROM #Person_Compound_Membership m JOIN #Person_Compound_Min cm ON cm.CompoundID=m.CompoundID
             GROUP BY m.NodeID;
             CREATE UNIQUE CLUSTERED INDEX CX_Person_Next ON #Person_Next(NodeID);
             UPDATE c SET ComponentID=n.NewComponentID
             OUTPUT inserted.NodeID,deleted.ComponentID,inserted.ComponentID INTO #Person_Touched(NodeID,OldComponentID,NewComponentID)
             FROM #Person_Components c JOIN #Person_Next n ON n.NodeID=c.NodeID
             WHERE c.ComponentID>n.NewComponentID;
             SET @PersonRowsUpdated=@@ROWCOUNT;
             IF @CaptureConsolidationDecisions=1
             BEGIN
                 INSERT #Person_Decision_Proposals(IterationNumber,LeftComponentID,RightComponentID,CompoundID,RightWitnessNodeID)
                 SELECT @PersonIteration,w.NewComponentID,w.OldComponentID,w.CompoundID,w.NodeID
                 FROM
                 (
                     SELECT t.NewComponentID,t.OldComponentID,cm.CompoundID,t.NodeID,
                            ROW_NUMBER() OVER(PARTITION BY t.NewComponentID,t.OldComponentID ORDER BY cm.CompoundID,t.NodeID) AS rn
                     FROM #Person_Touched t
                     JOIN #Person_Compound_Membership m ON m.NodeID=t.NodeID
                     JOIN #Person_Compound_Min cm ON cm.CompoundID=m.CompoundID AND cm.MinComponentID=t.NewComponentID
                 ) w
                 WHERE w.rn=1;
                 UPDATE p SET LeftWitnessNodeID=x.NodeID
                 FROM #Person_Decision_Proposals p
                 CROSS APPLY
                 (
                     SELECT TOP (1) m2.NodeID
                     FROM #Person_Compound_Membership m2
                     JOIN #Person_Components c2 ON c2.NodeID=m2.NodeID
                     LEFT JOIN #Person_Touched t2 ON t2.NodeID=m2.NodeID
                     WHERE m2.CompoundID=p.CompoundID AND COALESCE(t2.OldComponentID,c2.ComponentID)=p.LeftComponentID
                     ORDER BY m2.NodeID
                 ) x
                 WHERE p.IterationNumber=@PersonIteration;
                 INSERT #Person_Label_History(IterationNumber,NodeID,OldComponentID,NewComponentID)
                 SELECT @PersonIteration,NodeID,OldComponentID,NewComponentID FROM #Person_Touched;
             END;
             IF @AbortOnMaximumComponentSize=1 AND @CheckComponentSizeEachIteration=1 AND @PersonRowsUpdated>0
             BEGIN
                 SELECT TOP (1) @FailureComponentID=c.ComponentID,@FailureComponentSize=COUNT_BIG(*)
                 FROM #Person_Components c
                 WHERE c.ComponentID IN (SELECT NewComponentID FROM #Person_Touched)
                 GROUP BY c.ComponentID HAVING COUNT_BIG(*)>@MaximumComponentSizeAbort
                 ORDER BY COUNT_BIG(*) DESC;
                 IF @FailureComponentSize>@MaximumComponentSizeAbort
                 BEGIN
                     INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,Detail)
                     VALUES('PERSON_COMPONENT_SIZE_ABORT','HIGH',CONCAT('Person component ',@FailureComponentID,' reached ',@FailureComponentSize,' nodes during iteration ',@PersonIteration,'; labels are preserved unconverged in #Person_Components.'));
                     INSERT #Person_Consolidation_Decisions(EntityType,DecisionScope,DecisionEffect,LeftComponentID,RightComponentID,MatchReason,
                         ComponentConsolidationDecision,ComponentConsolidationDecisionReason,HasConflict,ContradictingValueCount,IterationNumber,AffectedObservationCount)
                     VALUES('PERSON','COMPONENT','PROCESSING_STOPPED',@FailureComponentID,@FailureComponentID,'COMPONENT_SIZE_LIMIT',
                         'CONSOLIDATION_NOT_COMPLETED','MAXIMUM_COMPONENT_SIZE_EXCEEDED',0,0,@PersonIteration,@FailureComponentSize);
                     SET @FailureState=CONCAT('Person labels after iteration ',@PersonIteration,' (not converged)');
                     THROW 51036, 'Person component exceeded @MaximumComponentSizeAbort during propagation.', 1;
                 END;
             END;
             SET @PhaseEnd=SYSDATETIME();
             INSERT #Entity_Resolution_Iteration_Performance
             (IterationType,PersonIteration,StartTime,EndTime,ElapsedMilliseconds,RowsUpdated)
             VALUES('PERSON',@PersonIteration,@IterationStart,@PhaseEnd,DATEDIFF_BIG(MILLISECOND,@IterationStart,@PhaseEnd),@PersonRowsUpdated);
             RAISERROR('Person iteration %d updated %I64d component labels.',0,1,@PersonIteration,@PersonRowsUpdated) WITH NOWAIT;
             DROP TABLE #Person_Next;
             DROP TABLE #Person_Compound_Min;
         END;
         IF @PersonRowsUpdated>0
         BEGIN
             INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,Detail)
             VALUES('PERSON_ITERATION_LIMIT','HIGH',CONCAT('Person components did not converge within ',@MaximumIterations,' iterations.'));
             INSERT #Person_Consolidation_Decisions(EntityType,DecisionScope,DecisionEffect,MatchReason,
                 ComponentConsolidationDecision,ComponentConsolidationDecisionReason,HasConflict,ContradictingValueCount,IterationNumber,AffectedObservationCount)
             VALUES('PERSON','RUN','PROCESSING_STOPPED','ITERATION_LIMIT',
                 'CONSOLIDATION_NOT_COMPLETED','ITERATION_LIMIT_REACHED',0,0,@PersonIteration,@PersonRowsUpdated);
             SET @FailureState=CONCAT('Person labels after iteration ',@PersonIteration,' (not converged)');
             THROW 51024, 'Person component processing did not converge within @MaximumIterations.', 1;
         END;
        /* DESIGN-LEVEL SYNTHETIC PERSON TESTS: simplified table-variable model; no production values or entities are used.
           Implementation-level coverage of the same behavior runs in REGRESSION mode against the real pipeline. */
        DECLARE @SyntheticPersonNodes TABLE
        (
            TestCase int NOT NULL,
            NodeID int NOT NULL PRIMARY KEY,
            SourceRowID int NOT NULL,
            PersonRole varchar(16) NOT NULL,
            ValidSSNHash varchar(24) NULL,
            ValidDOB date NULL,
            SSNValid bit NOT NULL
        );
        INSERT @SyntheticPersonNodes VALUES
            (1,1,101,'PRIMARY','SSN_A','1980-01-01',1),(1,2,102,'PRIMARY','SSN_B','1990-02-02',1),(1,3,103,'PRIMARY','SSN_C','1990-02-02',1),
            (2,4,201,'PRIMARY','SSN_DIRECT','1970-01-01',1),(2,5,202,'PRIMARY','SSN_DIRECT','1970-01-01',1),
            (3,6,301,'PRIMARY','SSN_NONE_A','1975-01-01',1),(3,7,302,'PRIMARY','SSN_NONE_B','1975-01-01',1),
            (4,8,401,'PRIMARY','SSN_PRIMARY','1985-01-01',1),(4,9,401,'CO_BORROWER','SSN_CO','1986-01-01',1),
            (5,10,501,'PRIMARY','SSN_ZIP_A','1982-01-01',1),(5,11,502,'PRIMARY','SSN_ZIP_B','1982-01-01',1),
            (6,12,601,'PRIMARY','SSN_INVALID','1981-01-01',0),
            (7,13,701,'PRIMARY','SSN_HIGH','1983-01-01',1),(7,14,702,'PRIMARY','SSN_HIGH','1983-01-01',1),
            (8,15,801,'PRIMARY','SSN_EMAIL_A','1978-01-01',1),(8,16,802,'PRIMARY','SSN_EMAIL_B','1978-01-01',1),
            (9,17,901,'PRIMARY','SSN_TEL_A','1977-01-01',1),(9,18,902,'PRIMARY','SSN_TEL_B','1977-01-01',1),
            (10,19,1001,'PRIMARY','SSN_NDOB_A','1980-01-01',1),(10,20,1002,'PRIMARY','SSN_NDOB_B','1990-01-01',1),
            (11,21,1101,'PRIMARY','SSN_QUAR_A','1980-01-01',1),(11,22,1102,'PRIMARY','SSN_QUAR_B','1980-01-01',1),
            (12,23,1201,'PRIMARY','SSN_TELZIP_A','1980-01-01',1),(12,24,1202,'PRIMARY','SSN_TELZIP_B','1980-01-01',1),
            -- 13: same person is PRIMARY on one record and CO_BORROWER on another; 14: same-row PRIMARY/CO_BORROWER collision.
            (13,25,1301,'PRIMARY','SSN_ROLE','1979-01-01',1),(13,26,1302,'CO_BORROWER','SSN_ROLE','1979-01-01',1),
            (14,27,1401,'PRIMARY','SSN_SAME_ROW','1976-01-01',1),(14,28,1401,'CO_BORROWER','SSN_SAME_ROW','1976-01-01',1);
        DECLARE @SyntheticPersonMembership TABLE
        (
            TestCase int NOT NULL,
            NodeID int NOT NULL,
            CompoundType varchar(40) NOT NULL,
            CompoundValue varchar(128) NOT NULL,
            IsEligible bit NOT NULL,
            AutonomousEnabled bit NOT NULL,
            PRIMARY KEY(TestCase,NodeID,CompoundType,CompoundValue)
        );
        INSERT @SyntheticPersonMembership VALUES
            (1,1,'Compound_FN_LN_Email','NAME_EMAIL_AB',1,1),(1,2,'Compound_FN_LN_Email','NAME_EMAIL_AB',1,1),
            (1,2,'Compound_Email_DOB','EMAIL_DOB_BC',1,1),(1,3,'Compound_Email_DOB','EMAIL_DOB_BC',1,1),
            (2,4,'Compound_SSN','SSN_DIRECT',1,1),(2,5,'Compound_SSN','SSN_DIRECT',1,1),
            (4,8,'Compound_Email_DOB','PRIMARY_ONLY',1,1),(4,9,'Compound_Email_DOB','CO_ONLY',1,1),
            (5,10,'Compound_Email_PrZIP','EMAIL_ZIP_AUTH',1,0),(5,11,'Compound_Email_PrZIP','EMAIL_ZIP_AUTH',1,0),
            (7,13,'Compound_SSN','SSN_HIGH',1,1),(7,14,'Compound_SSN','SSN_HIGH',1,1),
            (8,15,'Compound_FN_LN_Email','SHARED_EMAIL',1,1),(8,16,'Compound_FN_LN_Email','SHARED_EMAIL',1,1),
            (9,17,'Compound_Tel_DOB','SHARED_TELEPHONE_DOB',1,1),(9,18,'Compound_Tel_DOB','SHARED_TELEPHONE_DOB',1,1),
            (10,19,'Compound_FN_LN_DOB','NAME_DOB_1980',1,1),(10,20,'Compound_FN_LN_DOB','NAME_DOB_1990',1,1),
            (11,21,'Compound_Email_DOB','QUARANTINED_KEY',0,1),(11,22,'Compound_Email_DOB','QUARANTINED_KEY',0,1),
            (12,23,'Compound_Tel_PrZIP','TEL_ZIP_AUTH',1,0),(12,24,'Compound_Tel_PrZIP','TEL_ZIP_AUTH',1,0),
            (13,25,'Compound_SSN','SSN_ROLE',1,1),(13,26,'Compound_SSN','SSN_ROLE',1,1),
            (14,27,'Compound_SSN','SSN_SAME_ROW',1,1),(14,28,'Compound_SSN','SSN_SAME_ROW',1,1);
        DECLARE @SyntheticPersonComponents TABLE(TestCase int NOT NULL,NodeID int NOT NULL,ComponentID int NOT NULL,PRIMARY KEY(TestCase,NodeID));
        INSERT @SyntheticPersonComponents SELECT TestCase,NodeID,NodeID FROM @SyntheticPersonNodes;
        DECLARE @SyntheticPersonChanged int=1,@SyntheticPersonIteration int=0,@SyntheticZipAuthorization bit=0,@SyntheticSSNThreshold bigint=1;
        WHILE @SyntheticPersonChanged>0 AND @SyntheticPersonIteration<10
        BEGIN
            SET @SyntheticPersonIteration+=1;
            ;WITH CompoundMin AS
            (
                SELECT m.TestCase,m.CompoundType,m.CompoundValue,MIN(c.ComponentID) AS MinComponentID
                FROM @SyntheticPersonMembership m JOIN @SyntheticPersonComponents c ON c.TestCase=m.TestCase AND c.NodeID=m.NodeID
                WHERE m.IsEligible=1 AND (m.AutonomousEnabled=1 OR (@SyntheticZipAuthorization=1 AND m.CompoundType IN ('Compound_Email_PrZIP','Compound_Tel_PrZIP')))
                GROUP BY m.TestCase,m.CompoundType,m.CompoundValue
            ),
            NodeMin AS
            (
                SELECT m.TestCase,m.NodeID,MIN(cm.MinComponentID) AS NewComponentID
                FROM @SyntheticPersonMembership m JOIN CompoundMin cm ON cm.TestCase=m.TestCase AND cm.CompoundType=m.CompoundType AND cm.CompoundValue=m.CompoundValue
                GROUP BY m.TestCase,m.NodeID
            )
            UPDATE c SET ComponentID=n.NewComponentID
            FROM @SyntheticPersonComponents c JOIN NodeMin n ON n.TestCase=c.TestCase AND n.NodeID=c.NodeID
            WHERE c.ComponentID>n.NewComponentID;
            SET @SyntheticPersonChanged=@@ROWCOUNT;
        END;
        IF (SELECT COUNT(DISTINCT ComponentID) FROM @SyntheticPersonComponents WHERE TestCase=1)<>1
           OR (SELECT COUNT(DISTINCT ComponentID) FROM @SyntheticPersonComponents WHERE TestCase=2)<>1
           OR (SELECT COUNT(DISTINCT ComponentID) FROM @SyntheticPersonComponents WHERE TestCase=3)<>2
           OR (SELECT COUNT(DISTINCT ComponentID) FROM @SyntheticPersonComponents WHERE TestCase=4)<>2
           OR (SELECT COUNT(DISTINCT ComponentID) FROM @SyntheticPersonComponents WHERE TestCase=5)<>2
           OR (SELECT COUNT(DISTINCT ComponentID) FROM @SyntheticPersonComponents WHERE TestCase=6)<>1
           OR (SELECT COUNT(DISTINCT ComponentID) FROM @SyntheticPersonComponents WHERE TestCase=7)<>1
           OR (SELECT COUNT(DISTINCT ComponentID) FROM @SyntheticPersonComponents WHERE TestCase=8)<>1
           OR (SELECT COUNT(DISTINCT ComponentID) FROM @SyntheticPersonComponents WHERE TestCase=9)<>1
           OR (SELECT COUNT(DISTINCT ComponentID) FROM @SyntheticPersonComponents WHERE TestCase=10)<>2
           OR (SELECT COUNT(DISTINCT ComponentID) FROM @SyntheticPersonComponents WHERE TestCase=11)<>2
           OR (SELECT COUNT(DISTINCT ComponentID) FROM @SyntheticPersonComponents WHERE TestCase=12)<>2
           OR (SELECT COUNT(DISTINCT ComponentID) FROM @SyntheticPersonComponents WHERE TestCase=13)<>1
           OR (SELECT COUNT(DISTINCT ComponentID) FROM @SyntheticPersonComponents WHERE TestCase=14)<>1
            THROW 51028, 'Synthetic Person direct/transitive/separation/frequency tests failed with ZIP authorization disabled.', 1;
        IF (SELECT COUNT(*) FROM
            (
                SELECT c.ComponentID,n.SourceRowID
                FROM @SyntheticPersonComponents c JOIN @SyntheticPersonNodes n ON n.TestCase=c.TestCase AND n.NodeID=c.NodeID
                WHERE c.TestCase IN (13,14)
                GROUP BY c.ComponentID,n.SourceRowID
                HAVING COUNT(DISTINCT n.PersonRole)=2
            ) q)<>1
            THROW 51046, 'Synthetic cross-role identity or SOURCE_ROW_ROLE_COLLISION detection test failed.', 1;
        IF (SELECT COUNT(DISTINCT ValidSSNHash) FROM @SyntheticPersonNodes WHERE TestCase=1)<>3
           OR (SELECT COUNT(DISTINCT ValidDOB) FROM @SyntheticPersonNodes WHERE TestCase=1)<>2
           OR (SELECT COUNT(*) FROM @SyntheticPersonNodes WHERE TestCase=6 AND SSNValid=0)<>1
           OR NOT EXISTS(SELECT 1 FROM @SyntheticPersonNodes p WHERE p.TestCase=7 AND p.SSNValid=1 GROUP BY p.TestCase HAVING COUNT(DISTINCT SourceRowID)>@SyntheticSSNThreshold)
            THROW 51029, 'Synthetic Person contradictory identifier or SSN anomaly fixture is invalid.', 1;
        IF NOT EXISTS
        (
            SELECT c.ComponentID
            FROM @SyntheticPersonComponents c JOIN @SyntheticPersonNodes n ON n.TestCase=c.TestCase AND n.NodeID=c.NodeID
            WHERE c.TestCase=1
            GROUP BY c.ComponentID
            HAVING COUNT(DISTINCT n.ValidSSNHash)>1 AND COUNT(DISTINCT n.ValidDOB)>1
        )
            THROW 51035, 'Transitive Person conflicts were not preserved after later component merging.', 1;
        SET @SyntheticZipAuthorization=1;
        UPDATE @SyntheticPersonComponents SET ComponentID=NodeID;
        SET @SyntheticPersonChanged=1; SET @SyntheticPersonIteration=0;
        WHILE @SyntheticPersonChanged>0 AND @SyntheticPersonIteration<10
        BEGIN
            SET @SyntheticPersonIteration+=1;
            ;WITH CompoundMin AS
            (
                SELECT m.TestCase,m.CompoundType,m.CompoundValue,MIN(c.ComponentID) AS MinComponentID
                FROM @SyntheticPersonMembership m JOIN @SyntheticPersonComponents c ON c.TestCase=m.TestCase AND c.NodeID=m.NodeID
                WHERE m.IsEligible=1 AND (m.AutonomousEnabled=1 OR (@SyntheticZipAuthorization=1 AND m.CompoundType IN ('Compound_Email_PrZIP','Compound_Tel_PrZIP')))
                GROUP BY m.TestCase,m.CompoundType,m.CompoundValue
            ),
            NodeMin AS
            (
                SELECT m.TestCase,m.NodeID,MIN(cm.MinComponentID) AS NewComponentID
                FROM @SyntheticPersonMembership m JOIN CompoundMin cm ON cm.TestCase=m.TestCase AND cm.CompoundType=m.CompoundType AND cm.CompoundValue=m.CompoundValue
                GROUP BY m.TestCase,m.NodeID
            )
            UPDATE c SET ComponentID=n.NewComponentID
            FROM @SyntheticPersonComponents c JOIN NodeMin n ON n.TestCase=c.TestCase AND n.NodeID=c.NodeID
            WHERE c.ComponentID>n.NewComponentID;
            SET @SyntheticPersonChanged=@@ROWCOUNT;
        END;
          IF (SELECT COUNT(DISTINCT ComponentID) FROM @SyntheticPersonComponents WHERE TestCase=5)<>1
              OR (SELECT COUNT(DISTINCT ComponentID) FROM @SyntheticPersonComponents WHERE TestCase=12)<>1
              OR (SELECT COUNT(DISTINCT ComponentID) FROM @SyntheticPersonComponents WHERE TestCase=11)<>2
            THROW 51030, 'Synthetic Email+Property ZIP authorization switch did not enable Person consolidation.', 1;
        -- 51031 was removed: it re-counted the fixture's own SSN/DOB values; 51028 and 51035 already cover case 1.
        PRINT 'DESIGN-LEVEL Synthetic Person tests passed: direct, transitive, distinct-value separation, cross-role identity, same-row role collision, invalid/high-frequency SSN, contact, quarantine, and ZIP authorization.';
        INSERT #Entity_Resolution_Test_Results(TestLevel,TestName,TestStatus,Detail)
        VALUES('DESIGN','Person transitivity, separation, cross-role identity, same-row collision, quarantine, ZIP authorization','PASS',
               'Simplified table-variable model; see IMPLEMENTATION tests in REGRESSION mode.');
         SELECT 'Synthetic Person direct/transitive/conflict/policy tests (design level)' AS TestName,'PASS' AS Status,
             @SyntheticPersonIteration AS FinalIterationCount;

         SELECT c.ComponentID,
             COUNT(DISTINCT CASE WHEN n.SSNValid=1 THEN n.SSNValueHash END) AS DistinctSSNCount,
             COUNT(DISTINCT CASE WHEN n.DOBValue IS NOT NULL AND n.DOBAmbiguous=0 THEN n.DOBValue END) AS DistinctDOBCount,
             COUNT(DISTINCT n.FirstNameValueHash) AS DistinctFirstNameCount,
             COUNT(DISTINCT n.LastNameValueHash) AS DistinctLastNameCount,
             COUNT(DISTINCT n.PersonRole) AS DistinctPersonRoleCount,
             SUM(CASE WHEN n.DOBAmbiguous=1 THEN 1 ELSE 0 END) AS AmbiguousDOBObservationCount
         INTO #Person_Conflict_Counts
         FROM #Person_Components c JOIN #Person_Nodes n ON n.NodeID=c.NodeID
         GROUP BY c.ComponentID;
         CREATE UNIQUE CLUSTERED INDEX CX_Person_Conflict_Counts ON #Person_Conflict_Counts(ComponentID);

         CREATE TABLE #Person_Conflicts
         (
             ComponentID bigint NOT NULL,
             ConflictType varchar(64) NOT NULL,
             ContradictingValueCount bigint NOT NULL,
             ProtectedConflictHash binary(32) NOT NULL,
             PRIMARY KEY(ComponentID,ConflictType)
         );
         INSERT #Person_Conflicts
         SELECT ComponentID,'VALID_SSN_CONTRADICTION',DistinctSSNCount,HASHBYTES('SHA2_256',CONVERT(varbinary(20),CONCAT(ComponentID,'|SSN')))
         FROM #Person_Conflict_Counts WHERE DistinctSSNCount>1
         UNION ALL SELECT ComponentID,'VALID_DOB_CONTRADICTION',DistinctDOBCount,HASHBYTES('SHA2_256',CONVERT(varbinary(20),CONCAT(ComponentID,'|DOB')))
         FROM #Person_Conflict_Counts WHERE DistinctDOBCount>1
         UNION ALL SELECT ComponentID,'PERSON_NAME_CONTRADICTION',CASE WHEN DistinctFirstNameCount>1 THEN DistinctFirstNameCount ELSE DistinctLastNameCount END,HASHBYTES('SHA2_256',CONVERT(varbinary(20),CONCAT(ComponentID,'|NAME')))
         FROM #Person_Conflict_Counts WHERE DistinctFirstNameCount>1 OR DistinctLastNameCount>1
         -- PersonRole is observation metadata: cross-role identity is not a conflict (DistinctPersonRoleCount stays in the component audit).
         UNION ALL SELECT ComponentID,'AMBIGUOUS_PERSON_DOB',AmbiguousDOBObservationCount,HASHBYTES('SHA2_256',CONVERT(varbinary(20),CONCAT(ComponentID,'|DOB_AMBIGUOUS')))
         FROM #Person_Conflict_Counts WHERE AmbiguousDOBObservationCount>0
         UNION ALL SELECT pc.ComponentID,'PERSON_EMAIL_CONTRADICTION',COUNT(DISTINCT c.ElementValueHash),HASHBYTES('SHA2_256',CONVERT(varbinary(20),CONCAT(pc.ComponentID,'|EMAIL')))
         FROM #Person_Components pc JOIN #Person_Contact_Elements c ON c.NodeID=pc.NodeID AND c.ElementType='EMAIL' AND c.MatchEligibility=1
         GROUP BY pc.ComponentID HAVING COUNT(DISTINCT c.ElementValueHash)>1
         UNION ALL SELECT pc.ComponentID,'PERSON_TELEPHONE_CONTRADICTION',COUNT(DISTINCT c.ElementValueHash),HASHBYTES('SHA2_256',CONVERT(varbinary(20),CONCAT(pc.ComponentID,'|TELEPHONE')))
         FROM #Person_Components pc JOIN #Person_Contact_Elements c ON c.NodeID=pc.NodeID AND c.ElementType='TELEPHONE' AND c.MatchEligibility=1
         GROUP BY pc.ComponentID HAVING COUNT(DISTINCT c.ElementValueHash)>1;

                 CREATE TABLE #Person_Conflict_Values
                 (
                         ComponentID bigint NOT NULL,
                         ConflictType varchar(64) NOT NULL,
                         ValueHash binary(32) NOT NULL,
                     RawValueHash binary(32) NULL,
                         SourceSystem varchar(8) NOT NULL,
                         SourceRowID bigint NOT NULL,
                         PersonRole varchar(16) NOT NULL,
                     SourceColumn sysname NOT NULL,
                     PRIMARY KEY(ComponentID,ConflictType,ValueHash,SourceSystem,SourceRowID,PersonRole,SourceColumn)
                 );
                 INSERT #Person_Conflict_Values
                 SELECT DISTINCT c.ComponentID,v.ConflictType,v.ValueHash,v.RawValueHash,n.SourceSystem,n.SourceRowID,n.PersonRole,v.SourceColumn
                 FROM #Person_Components c JOIN #Person_Nodes n ON n.NodeID=c.NodeID
                 CROSS APPLY (VALUES
                     ('VALID_SSN_CONTRADICTION',CASE WHEN n.SSNValid=1 THEN n.SSNValueHash END,n.SSNRawValueHash,
                         COALESCE(n.SSNSourceColumn,'SSN')),
                     ('VALID_DOB_CONTRADICTION',CASE WHEN n.DOBValue IS NOT NULL AND n.DOBAmbiguous=0 THEN n.DOBValueHash END,n.DOBRawValueHash,
                         COALESCE(n.DOBSourceColumn,'DOB')),
                     ('PERSON_NAME_CONTRADICTION',n.FirstNameValueHash,n.FirstNameRawValueHash,
                         COALESCE(n.FirstNameSourceColumn,'FIRST_NAME')),
                     ('PERSON_NAME_CONTRADICTION',n.LastNameValueHash,n.LastNameRawValueHash,
                         COALESCE(n.LastNameSourceColumn,'LAST_NAME'))
                 ) v(ConflictType,ValueHash,RawValueHash,SourceColumn)
                 JOIN #Person_Conflicts f ON f.ComponentID=c.ComponentID AND f.ConflictType=v.ConflictType
                 WHERE v.ValueHash IS NOT NULL
                 UNION ALL
                 SELECT DISTINCT c.ComponentID,'AMBIGUOUS_PERSON_DOB',d.CandidateDOBHash,d.CandidateDOBHash,n.SourceSystem,n.SourceRowID,n.PersonRole,d.SourceColumn
                 FROM #Person_Components c JOIN #Person_Nodes n ON n.NodeID=c.NodeID AND n.DOBAmbiguous=1
                 JOIN #Person_DOB_Candidates d ON d.SourceSystem=n.SourceSystem AND d.SourceRowID=n.SourceRowID AND d.PersonRole=n.PersonRole
                 JOIN #Person_Conflicts f ON f.ComponentID=c.ComponentID AND f.ConflictType='AMBIGUOUS_PERSON_DOB'
                 UNION ALL
                  SELECT DISTINCT c.ComponentID,CASE ce.ElementType WHEN 'EMAIL' THEN 'PERSON_EMAIL_CONTRADICTION' ELSE 'PERSON_TELEPHONE_CONTRADICTION' END,
                    ce.ElementValueHash,ce.RawValueHash,n.SourceSystem,n.SourceRowID,n.PersonRole,ce.SourceColumn
                 FROM #Person_Components c JOIN #Person_Nodes n ON n.NodeID=c.NodeID
                 JOIN #Person_Contact_Elements ce ON ce.NodeID=n.NodeID AND ce.MatchEligibility=1
                 JOIN #Person_Conflicts f ON f.ComponentID=c.ComponentID
                     AND f.ConflictType=CASE ce.ElementType WHEN 'EMAIL' THEN 'PERSON_EMAIL_CONTRADICTION' ELSE 'PERSON_TELEPHONE_CONTRADICTION' END;

         SELECT ComponentID,
             CONCAT(CASE WHEN COUNT_BIG(*)>1 THEN 'MULTIPLE_PERSON_CONFLICTS|' ELSE '' END,
                 STUFF((SELECT '|' + x.ConflictType FROM #Person_Conflicts x WHERE x.ComponentID=p.ComponentID ORDER BY x.ConflictType FOR XML PATH(''),TYPE).value('.','varchar(1000)'),1,1,'')) AS PersonConflictTypes,
             COUNT_BIG(*) AS ConflictCount
         INTO #Person_Conflict_Summary
         FROM #Person_Conflicts p GROUP BY ComponentID;
         CREATE UNIQUE CLUSTERED INDEX CX_Person_Conflict_Summary ON #Person_Conflict_Summary(ComponentID);

         INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,SourceSystem,SourceRowID,ProtectedValueHash,Detail)
         SELECT v.ConflictType,'WARNING',v.SourceSystem,v.SourceRowID,COALESCE(v.RawValueHash,v.ValueHash),
             CONCAT('Consolidated Person component ',v.ComponentID,' preserves contradictory ',v.ConflictType,' evidence for role ',v.PersonRole,'; no conflict blocked connectivity.')
         FROM #Person_Conflict_Values v;
         INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,ProtectedValueHash,Detail)
         SELECT 'HIGH_FREQUENCY_SSN_ANOMALY','WARNING',f.ElementValueHash,
             CONCAT('Structurally valid SSN occurs in ',f.DistinctDocumentCount,' source documents; matching remains enabled.')
         FROM #Element_Frequency_Statistics f
         WHERE f.ElementType='SSN' AND f.ElementClassification='HIGH_FREQUENCY';

         SELECT c.ComponentID,COUNT_BIG(*) AS NodeCount
         INTO #Person_Component_Sizes
         FROM #Person_Components c GROUP BY c.ComponentID;
         IF @AbortOnMaximumComponentSize=1 AND EXISTS(SELECT 1 FROM #Person_Component_Sizes WHERE NodeCount>@MaximumComponentSizeAbort)
         BEGIN
             INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,Detail)
             SELECT 'PERSON_COMPONENT_SIZE_ABORT','HIGH',CONCAT('Person component ',ComponentID,' exceeds configured node limit ',@MaximumComponentSizeAbort,'.')
             FROM #Person_Component_Sizes WHERE NodeCount>@MaximumComponentSizeAbort;
             INSERT #Person_Consolidation_Decisions(EntityType,DecisionScope,DecisionEffect,LeftComponentID,RightComponentID,MatchReason,
                 ComponentConsolidationDecision,ComponentConsolidationDecisionReason,HasConflict,ContradictingValueCount,IterationNumber,AffectedObservationCount,FinalComponentID)
             SELECT 'PERSON','COMPONENT','PROCESSING_STOPPED',ComponentID,ComponentID,'COMPONENT_SIZE_LIMIT',
                 'CONSOLIDATION_NOT_COMPLETED','MAXIMUM_COMPONENT_SIZE_EXCEEDED',0,0,@PersonIteration,NodeCount,ComponentID
             FROM #Person_Component_Sizes WHERE NodeCount>@MaximumComponentSizeAbort;
             SELECT TOP (1) @FailureComponentID=ComponentID,@FailureComponentSize=NodeCount FROM #Person_Component_Sizes ORDER BY NodeCount DESC;
             SET @FailureState='Person components converged; entities not assigned';
             THROW 51025, 'Person component exceeded @MaximumComponentSizeAbort.', 1;
         END;
         INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,Detail)
         SELECT 'PERSON_COMPONENT_SIZE_WARNING','WARNING',CONCAT('Person component ',ComponentID,' exceeds configured warning size ',@MaximumComponentSizeWarning,'.')
         FROM #Person_Component_Sizes WHERE NodeCount>@MaximumComponentSizeWarning;

         SELECT c.ComponentID,MIN(c.NodeID) AS RepresentativeNodeID,COUNT_BIG(*) AS NodeCount,
             COUNT(DISTINCT CONCAT(n.SourceSystem,':',CONVERT(varchar(20),n.SourceRowID))) AS DistinctSourceRowCount,
             SUM(CASE WHEN n.SourceSystem='SRC_A' THEN 1 ELSE 0 END) AS SrcANodeCount,
             SUM(CASE WHEN n.SourceSystem='SRC_B' THEN 1 ELSE 0 END) AS SrcBNodeCount
         INTO #Person_Entities
         FROM #Person_Components c JOIN #Person_Nodes n ON n.NodeID=c.NodeID
         GROUP BY c.ComponentID
         HAVING EXISTS
         (
             SELECT 1
             FROM #Person_Components ec
             JOIN #Person_Compound_Membership em ON em.NodeID=ec.NodeID
             WHERE ec.ComponentID=c.ComponentID
         );
         CREATE UNIQUE CLUSTERED INDEX CX_Person_Entities_Component ON #Person_Entities(ComponentID);
         ALTER TABLE #Person_Entities ADD EntityID bigint NULL;
         ;WITH RankedPersonEntities AS
         (
             SELECT ComponentID,ROW_NUMBER() OVER(ORDER BY RepresentativeNodeID) AS EntityID FROM #Person_Entities
         )
         UPDATE e SET EntityID=r.EntityID FROM #Person_Entities e JOIN RankedPersonEntities r ON r.ComponentID=e.ComponentID;
         CREATE UNIQUE NONCLUSTERED INDEX UX_Person_Entities_ID ON #Person_Entities(EntityID);
         SET @PhaseEnd=SYSDATETIME();
         INSERT #Entity_Resolution_Performance
         (PhaseName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,ObservationNodeCount,CompoundCount,MembershipCount,ComponentCount,LargestComponentSize)
         VALUES(@PhaseName,@PhaseStart,@PhaseEnd,(DATEDIFF_BIG(MILLISECOND,@PhaseStart,@PhaseEnd) / 60000.0),
             (SELECT COUNT_BIG(*) FROM #Person_Components WHERE NodeID<>ComponentID),(SELECT COUNT_BIG(*) FROM #Person_Nodes),
             (SELECT COUNT_BIG(*) FROM #Person_Compounds_Distinct),(SELECT COUNT_BIG(*) FROM #Person_Compound_Membership),
             (SELECT COUNT_BIG(*) FROM #Person_Entities),(SELECT MAX(NodeCount) FROM #Person_Entities));

         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryStage='Person approved decision audit'; SET @TelemetryStart=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
             RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
         END;
         INSERT #Person_Consolidation_Decisions
         (EntityType,DecisionScope,DecisionEffect,LeftComponentID,RightComponentID,CompoundType,CompoundHash,LeftWitnessNodeID,RightWitnessNodeID,
          MatchReason,ComponentConsolidationDecision,ComponentConsolidationDecisionReason,HasConflict,ConflictType,ContradictingValueCount,IterationNumber,
          FinalComponentID,FinalComponentConflictTypes)
         SELECT 'PERSON','PAIR','MERGED',p.LeftComponentID,p.RightComponentID,d.CompoundType,d.CompoundHash,p.LeftWitnessNodeID,p.RightWitnessNodeID,
             CASE d.CompoundType WHEN 'Compound_SSN' THEN 'MATCHED_BY_SSN' WHEN 'Compound_FN_LN_DOB' THEN 'MATCHED_BY_NAME_DOB'
                 WHEN 'Compound_FN_LN_Email' THEN 'MATCHED_BY_NAME_EMAIL' WHEN 'Compound_Email_DOB' THEN 'MATCHED_BY_EMAIL_DOB'
                 WHEN 'Compound_Tel_DOB' THEN 'MATCHED_BY_TELEPHONE_DOB' WHEN 'Compound_Email_PrZIP' THEN 'MATCHED_BY_EMAIL_PROPERTY_ZIP'
                 ELSE 'MATCHED_BY_TELEPHONE_PROPERTY_ZIP' END,
             'CONSOLIDATION_APPROVED','ELIGIBLE_COMPOUND_MATCH',0,NULL,0,p.IterationNumber,
             fc.ComponentID,cs.PersonConflictTypes
         FROM #Person_Decision_Proposals p
         JOIN #Person_Compounds_Distinct d ON d.CompoundID=p.CompoundID
         JOIN #Person_Components fc ON fc.NodeID=p.LeftComponentID
         LEFT JOIN #Person_Conflict_Summary cs ON cs.ComponentID=fc.ComponentID;
         SET @TelemetryRows=@@ROWCOUNT;
         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryEnd=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
             VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),@TelemetryRows,'COMPLETED');
             RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
             SET @TelemetryStage=NULL;
         END;

         -- Decision-time conflict attribution; same method as Address. AMBIGUOUS_PERSON_DOB is an observation property and stays final-component only.
         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryStage='Person decision conflict attribution'; SET @TelemetryStart=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
             RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
         END;
         CREATE TABLE #Person_Decision_Group_Nodes
         (
             ProposedConsolidationID bigint NOT NULL,
             AttributionLevel varchar(8) NOT NULL,
             Side char(1) NOT NULL,
             NodeID bigint NOT NULL,
             PRIMARY KEY(ProposedConsolidationID,AttributionLevel,NodeID)
         );
         INSERT #Person_Decision_Group_Nodes(ProposedConsolidationID,AttributionLevel,Side,NodeID)
         SELECT ProposedConsolidationID,'EDGE','L',LeftWitnessNodeID FROM #Person_Consolidation_Decisions
         WHERE DecisionScope='PAIR' AND FinalComponentConflictTypes IS NOT NULL AND LeftWitnessNodeID IS NOT NULL
         UNION ALL
         SELECT ProposedConsolidationID,'EDGE','R',RightWitnessNodeID FROM #Person_Consolidation_Decisions
         WHERE DecisionScope='PAIR' AND FinalComponentConflictTypes IS NOT NULL AND RightWitnessNodeID IS NOT NULL;
         INSERT #Person_Decision_Group_Nodes(ProposedConsolidationID,AttributionLevel,Side,NodeID)
         SELECT d.ProposedConsolidationID,'GROUP',CASE WHEN lab.Label=d.LeftComponentID THEN 'L' ELSE 'R' END,c.NodeID
         FROM #Person_Consolidation_Decisions d
         JOIN #Person_Entities e ON e.ComponentID=d.FinalComponentID AND e.NodeCount<=@DecisionTimeConflictMaxComponentNodes
         JOIN #Person_Components c ON c.ComponentID=d.FinalComponentID
         CROSS APPLY
         (
             SELECT COALESCE((SELECT TOP (1) h.NewComponentID FROM #Person_Label_History h
                              WHERE h.NodeID=c.NodeID AND h.IterationNumber<d.IterationNumber ORDER BY h.IterationNumber DESC),c.NodeID) AS Label
         ) lab
         WHERE d.DecisionScope='PAIR' AND d.FinalComponentConflictTypes IS NOT NULL AND lab.Label IN (d.LeftComponentID,d.RightComponentID);

         SELECT DISTINCT q.ProposedConsolidationID,q.AttributionLevel,q.ConflictType
         INTO #Person_Decision_Conflicts
         FROM
         (
             SELECT x.ProposedConsolidationID,x.AttributionLevel,x.ConflictKey,MAX(x.ConflictType) AS ConflictType
             FROM
             (
                 SELECT g.ProposedConsolidationID,g.AttributionLevel,g.Side,v.ConflictKey,v.ConflictType,v.ValueHash
                 FROM #Person_Decision_Group_Nodes g
                 JOIN #Person_Nodes n ON n.NodeID=g.NodeID
                 CROSS APPLY (VALUES
                     ('SSN','VALID_SSN_CONTRADICTION',CASE WHEN n.SSNValid=1 THEN n.SSNValueHash END),
                     ('DOB','VALID_DOB_CONTRADICTION',CASE WHEN n.DOBValue IS NOT NULL AND n.DOBAmbiguous=0 THEN HASHBYTES('SHA2_256',CONVERT(char(8),n.DOBValue,112)) END),
                     ('FIRST_NAME','PERSON_NAME_CONTRADICTION',n.FirstNameValueHash),
                     ('LAST_NAME','PERSON_NAME_CONTRADICTION',n.LastNameValueHash)
                 ) v(ConflictKey,ConflictType,ValueHash)
                 WHERE v.ValueHash IS NOT NULL
                 UNION ALL
                 SELECT g.ProposedConsolidationID,g.AttributionLevel,g.Side,ce.ElementType,
                     CASE ce.ElementType WHEN 'EMAIL' THEN 'PERSON_EMAIL_CONTRADICTION' ELSE 'PERSON_TELEPHONE_CONTRADICTION' END,ce.ElementValueHash
                 FROM #Person_Decision_Group_Nodes g
                 JOIN #Person_Contact_Elements ce ON ce.NodeID=g.NodeID AND ce.MatchEligibility=1
             ) x
             GROUP BY x.ProposedConsolidationID,x.AttributionLevel,x.ConflictKey
             HAVING COUNT(DISTINCT x.ValueHash)>1
                AND COUNT(DISTINCT x.ValueHash)>COUNT(DISTINCT CASE WHEN x.Side='L' THEN x.ValueHash END)
                AND COUNT(DISTINCT x.ValueHash)>COUNT(DISTINCT CASE WHEN x.Side='R' THEN x.ValueHash END)
         ) q;

         UPDATE d SET
             EdgeConflictTypes=STUFF((SELECT '|'+x.ConflictType FROM #Person_Decision_Conflicts x
                 WHERE x.ProposedConsolidationID=d.ProposedConsolidationID AND x.AttributionLevel='EDGE' ORDER BY x.ConflictType FOR XML PATH(''),TYPE).value('.','varchar(400)'),1,1,''),
             DecisionConflictTypes=STUFF((SELECT '|'+x.ConflictType FROM #Person_Decision_Conflicts x
                 WHERE x.ProposedConsolidationID=d.ProposedConsolidationID AND x.AttributionLevel='GROUP' ORDER BY x.ConflictType FOR XML PATH(''),TYPE).value('.','varchar(400)'),1,1,''),
             ConflictAttribution=CASE WHEN d.FinalComponentConflictTypes IS NULL THEN 'COMPONENT_CONFLICT_FREE'
                 WHEN EXISTS(SELECT 1 FROM #Person_Decision_Group_Nodes g WHERE g.ProposedConsolidationID=d.ProposedConsolidationID AND g.AttributionLevel='GROUP') THEN 'DECISION_GROUPS'
                 ELSE 'WITNESS_EDGE' END
         FROM #Person_Consolidation_Decisions d
         WHERE d.DecisionScope='PAIR';
         UPDATE d SET
             ConflictType=a.AttributedTypes,
             HasConflict=CONVERT(bit,CASE WHEN a.AttributedTypes IS NULL THEN 0 ELSE 1 END),
             ContradictingValueCount=CASE WHEN a.AttributedTypes IS NULL THEN 0 ELSE LEN(a.AttributedTypes)-LEN(REPLACE(a.AttributedTypes,'|',''))+1 END,
             ComponentConsolidationDecision=CASE WHEN a.AttributedTypes IS NULL THEN 'CONSOLIDATION_APPROVED' ELSE 'CONSOLIDATION_APPROVED_WITH_CONFLICT' END,
             ComponentConsolidationDecisionReason=CASE WHEN a.AttributedTypes IS NULL THEN 'ELIGIBLE_COMPOUND_MATCH'
                 WHEN a.AttributedTypes LIKE '%VALID_SSN_CONTRADICTION%' THEN 'ELIGIBLE_COMPOUND_MATCH_WITH_SSN_CONFLICT'
                 WHEN a.AttributedTypes LIKE '%VALID_DOB_CONTRADICTION%' THEN 'ELIGIBLE_COMPOUND_MATCH_WITH_DOB_CONFLICT'
                 ELSE 'ELIGIBLE_COMPOUND_MATCH_WITH_CONFLICT' END
         FROM #Person_Consolidation_Decisions d
         CROSS APPLY (VALUES(CASE d.ConflictAttribution WHEN 'DECISION_GROUPS' THEN d.DecisionConflictTypes WHEN 'WITNESS_EDGE' THEN d.EdgeConflictTypes END)) a(AttributedTypes)
         WHERE d.DecisionScope='PAIR';
         SET @TelemetryRows=@@ROWCOUNT;
         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryEnd=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
             VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),@TelemetryRows,'COMPLETED');
             RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
             SET @TelemetryStage=NULL;
         END;

         -- Rejected compounds (evaluated after convergence, IterationNumber 0): BLOCKED joins different final components;
         -- NO_EFFECT members resolved together through other evidence (investigation level only).
         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryStage='Person rejected compound audit'; SET @TelemetryStart=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
             RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
         END;
         IF @CaptureConsolidationDecisions=1 AND @DiagnosticLevel>=2
         BEGIN
             ;WITH PerComponent AS
             (
                 SELECT d.CompoundID,d.CompoundType,d.CompoundHash,d.CompoundClassification,d.AutonomousPersonMatchEnabled,fc.ComponentID,
                     MIN(c.NodeID) AS WitnessNodeID,MAX(c.NodeID) AS LastWitnessNodeID,COUNT(DISTINCT c.NodeID) AS MemberCount
                 FROM #Person_Compounds_Distinct d
                 JOIN #Person_Compounds c ON c.CompoundID=d.CompoundID
                 JOIN #Person_Components fc ON fc.NodeID=c.NodeID
                 WHERE d.MatchEligibility=0 OR d.AutonomousPersonMatchEnabled=0
                 GROUP BY d.CompoundID,d.CompoundType,d.CompoundHash,d.CompoundClassification,d.AutonomousPersonMatchEnabled,fc.ComponentID
             ),
             Ranked AS
             (
                 SELECT p.*,
                     MIN(p.ComponentID) OVER(PARTITION BY p.CompoundID) AS LeftComponentID,
                     FIRST_VALUE(p.WitnessNodeID) OVER(PARTITION BY p.CompoundID ORDER BY p.ComponentID) AS LeftWitnessNodeID,
                     COUNT_BIG(*) OVER(PARTITION BY p.CompoundID) AS ComponentCount,
                     SUM(p.MemberCount) OVER(PARTITION BY p.CompoundID) AS TotalMembers
                 FROM PerComponent p
             )
             INSERT #Person_Consolidation_Decisions
             (EntityType,DecisionScope,DecisionEffect,LeftComponentID,RightComponentID,CompoundType,CompoundHash,LeftWitnessNodeID,RightWitnessNodeID,
              MatchReason,ComponentConsolidationDecision,ComponentConsolidationDecisionReason,HasConflict,ConflictType,ContradictingValueCount,IterationNumber,
              AffectedObservationCount)
             SELECT 'PERSON','COMPOUND',CASE WHEN r.ComponentCount>1 THEN 'BLOCKED' ELSE 'NO_EFFECT' END,
                 r.LeftComponentID,r.ComponentID,r.CompoundType,r.CompoundHash,r.LeftWitnessNodeID,
                 CASE WHEN r.ComponentCount=1 THEN r.LastWitnessNodeID ELSE r.WitnessNodeID END,'PERSON_COMPOUND_EVIDENCE_ONLY',
                 CASE WHEN r.CompoundClassification='QUARANTINED' THEN 'CONSOLIDATION_REJECTED_QUARANTINED_COMPOUND'
                      WHEN r.AutonomousPersonMatchEnabled=0 THEN 'CONSOLIDATION_REJECTED_UNAUTHORIZED_COMPOUND'
                      ELSE 'CONSOLIDATION_REJECTED_INELIGIBLE_COMPOUND' END,
                 CASE WHEN r.CompoundClassification='QUARANTINED' THEN 'COMPOUND_QUARANTINED'
                      WHEN r.AutonomousPersonMatchEnabled=0 THEN 'AUTONOMOUS_COMPOUND_DISABLED'
                      ELSE 'HIGH_FREQUENCY_NOT_MATCH_ELIGIBLE' END,
                 0,NULL,0,0,r.TotalMembers
             FROM Ranked r
             WHERE (r.ComponentCount>1 AND r.ComponentID<>r.LeftComponentID)
                OR (r.ComponentCount=1 AND r.TotalMembers>1 AND @DiagnosticLevel>=3);
         END;
         SET @TelemetryRows=@@ROWCOUNT;
         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryEnd=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
             VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),@TelemetryRows,'COMPLETED');
             RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
             SET @TelemetryStage=NULL;
         END;

         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryStage='Person component summaries and role audit'; SET @TelemetryStart=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
             RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
         END;
         CREATE TABLE #Person_Component_CompoundTypes(ComponentID bigint NOT NULL PRIMARY KEY,CompoundTypes varchar(1000) NOT NULL,DistinctCompoundTypeCount int NOT NULL);
         INSERT #Person_Component_CompoundTypes
         SELECT c.ComponentID,
             STUFF((SELECT DISTINCT '|' + m2.CompoundType FROM #Person_Components c2
                 JOIN #Person_Compound_Membership m2 ON m2.NodeID=c2.NodeID
                 WHERE c2.ComponentID=c.ComponentID ORDER BY '|' + m2.CompoundType FOR XML PATH(''),TYPE).value('.','varchar(1000)'),1,1,'') AS CompoundTypes,
             COUNT(DISTINCT m.CompoundType)
         FROM #Person_Components c JOIN #Person_Compound_Membership m ON m.NodeID=c.NodeID
         GROUP BY c.ComponentID;

         SELECT p.ComponentID,MAX(CASE WHEN f.CompoundClassification='HIGH_FREQUENCY' THEN 1 ELSE 0 END) AS HasHighFrequencyEvidence,
             MAX(f.DistinctDocumentCount) AS MaximumCompoundFrequency
         INTO #Person_Component_FrequencyFlags
        FROM #Person_Components p JOIN #Person_Compound_Membership m ON m.NodeID=p.NodeID
        JOIN #Person_Compound_Frequency_Statistics f ON f.CompoundType=m.CompoundType AND f.CompoundHash=m.CompoundHash AND f.CompoundValue=m.CompoundValue
         GROUP BY p.ComponentID;
         CREATE UNIQUE CLUSTERED INDEX CX_Person_Component_FrequencyFlags ON #Person_Component_FrequencyFlags(ComponentID);

         INSERT #Entity_Component_Audit
         (
             EntityType,ComponentID,EntityID,NodeCount,DistinctSourceRowCount,SrcANodeCount,SrcBNodeCount,CompoundMembershipCount,
             DistinctCompoundTypeCount,ConflictCount,MaximumCompoundFrequency,LargestCompoundType,LargestCompoundFrequency,MaximumNodeDegree,
             DistinctSSNCount,DistinctDOBCount,DistinctEmailCount,DistinctTelephoneCount,DistinctAddressCount,DistinctPersonRoleCount,
             ApprovedConsolidationCount,ApprovedWithConflictCount,RejectedConsolidationCount,ComponentCreatedIteration,LastChangedIteration,ResolutionStatus,ResolutionReason,
             SourceRowRoleCollisionCount
         )
         SELECT 'PERSON',e.ComponentID,e.EntityID,e.NodeCount,e.DistinctSourceRowCount,e.SrcANodeCount,e.SrcBNodeCount,
             COALESCE(cm.MembershipCount,0),COALESCE(cm.DistinctCompoundTypeCount,0),COALESCE(cs.ConflictCount,0),COALESCE(ff.MaximumCompoundFrequency,0),
             lc.CompoundType,COALESCE(lc.CompoundFrequency,0),COALESCE(nd.MaximumNodeDegree,0),COALESCE(cc.DistinctSSNCount,0),COALESCE(cc.DistinctDOBCount,0),
             COALESCE(em.DistinctEmailCount,0),COALESCE(ph.DistinctTelephoneCount,0),COALESCE(ac.DistinctAddressCount,0),COALESCE(cc.DistinctPersonRoleCount,0),
             COALESCE(dc.ApprovedCount,0),COALESCE(dc.ApprovedConflictCount,0),COALESCE(dc.RejectedCount,0),
             CASE WHEN e.NodeCount>1 THEN 1 ELSE 0 END,@PersonIteration,
             CASE WHEN cs.ComponentID IS NOT NULL THEN 'RESOLVED_WITH_CONFLICTS' WHEN e.NodeCount>@MaximumComponentSizeWarning THEN 'RESOLVED_WITH_WARNINGS' ELSE 'RESOLVED' END,
             COALESCE(cs.PersonConflictTypes,CASE WHEN e.NodeCount>@MaximumComponentSizeWarning THEN 'COMPONENT_SIZE_WARNING' ELSE 'AUTHORIZED_COMPOUND_COMPONENT' END),
             CONVERT(bigint,0)
         FROM #Person_Entities e
         LEFT JOIN #Person_Conflict_Summary cs ON cs.ComponentID=e.ComponentID
         LEFT JOIN #Person_Component_FrequencyFlags ff ON ff.ComponentID=e.ComponentID
         LEFT JOIN #Person_Component_CompoundTypes ct ON ct.ComponentID=e.ComponentID
         LEFT JOIN (SELECT c.ComponentID,COUNT_BIG(*) MembershipCount,COUNT(DISTINCT m.CompoundType) DistinctCompoundTypeCount
                 FROM #Person_Components c JOIN #Person_Compound_Membership m ON m.NodeID=c.NodeID GROUP BY c.ComponentID) cm ON cm.ComponentID=e.ComponentID
         LEFT JOIN (SELECT c.ComponentID,COUNT(DISTINCT CASE WHEN n.SSNValid=1 THEN n.SSNValueHash END) DistinctSSNCount,
                     COUNT(DISTINCT CASE WHEN n.DOBValue IS NOT NULL THEN n.DOBValue END) DistinctDOBCount,
                     COUNT(DISTINCT n.PersonRole) DistinctPersonRoleCount
                 FROM #Person_Components c JOIN #Person_Nodes n ON n.NodeID=c.NodeID GROUP BY c.ComponentID) cc ON cc.ComponentID=e.ComponentID
         LEFT JOIN (SELECT c.ComponentID,COUNT(DISTINCT ce.ElementValueHash) DistinctEmailCount
                 FROM #Person_Components c JOIN #Person_Contact_Elements ce ON ce.NodeID=c.NodeID AND ce.ElementType='EMAIL' GROUP BY c.ComponentID) em ON em.ComponentID=e.ComponentID
         LEFT JOIN (SELECT c.ComponentID,COUNT(DISTINCT ce.ElementValueHash) DistinctTelephoneCount
                 FROM #Person_Components c JOIN #Person_Contact_Elements ce ON ce.NodeID=c.NodeID AND ce.ElementType='TELEPHONE' GROUP BY c.ComponentID) ph ON ph.ComponentID=e.ComponentID
         LEFT JOIN
         (
             SELECT x.ComponentID,COUNT(DISTINCT x.EntityID) AS DistinctAddressCount
             FROM
             (
                 SELECT c.ComponentID,ab.EntityID
                 FROM #Person_Components c JOIN #Person_Nodes n ON n.NodeID=c.NodeID
                 JOIN #SrcA_Entity_Bridge ab ON n.SourceSystem='SRC_A' AND ab.SourceSystem='SRC_A' AND ab.SourceRowID=n.SourceRowID AND ab.EntityType='ADDRESS' AND ab.EntityRole='PROPERTY'
                 UNION ALL
                 SELECT c.ComponentID,ab.EntityID
                 FROM #Person_Components c JOIN #Person_Nodes n ON n.NodeID=c.NodeID
                 JOIN #SrcB_Entity_Bridge ab ON n.SourceSystem='SRC_B' AND ab.SourceSystem='SRC_B' AND ab.SourceRowID=n.SourceRowID AND ab.EntityType='ADDRESS' AND ab.EntityRole='PROPERTY'
             ) x GROUP BY x.ComponentID
         ) ac ON ac.ComponentID=e.ComponentID
         LEFT JOIN
         (
             SELECT q.ComponentID,q.CompoundType,q.CompoundFrequency,
                    ROW_NUMBER() OVER(PARTITION BY q.ComponentID ORDER BY q.CompoundFrequency DESC,q.CompoundType) rn
             FROM
             (
                 SELECT c.ComponentID,m.CompoundType,COUNT_BIG(*) AS CompoundFrequency
                 FROM #Person_Components c JOIN #Person_Compound_Membership m ON m.NodeID=c.NodeID
                 GROUP BY c.ComponentID,m.CompoundType
             ) q
         ) lc ON lc.ComponentID=e.ComponentID AND lc.rn=1
         LEFT JOIN (SELECT ComponentID,MAX(NodeDegree) MaximumNodeDegree FROM (SELECT c.ComponentID,m.NodeID,COUNT_BIG(*) NodeDegree FROM #Person_Components c JOIN #Person_Compound_Membership m ON m.NodeID=c.NodeID GROUP BY c.ComponentID,m.NodeID) d GROUP BY ComponentID) nd ON nd.ComponentID=e.ComponentID
         LEFT JOIN (SELECT c.ComponentID,SUM(CASE WHEN d.ComponentConsolidationDecision='CONSOLIDATION_APPROVED' THEN 1 ELSE 0 END) ApprovedCount,
                     SUM(CASE WHEN d.ComponentConsolidationDecision='CONSOLIDATION_APPROVED_WITH_CONFLICT' THEN 1 ELSE 0 END) ApprovedConflictCount,
                     SUM(CASE WHEN d.ComponentConsolidationDecision LIKE 'CONSOLIDATION_REJECTED_%' THEN 1 ELSE 0 END) RejectedCount
                 FROM #Person_Consolidation_Decisions d JOIN #Person_Components c ON c.NodeID=d.LeftComponentID GROUP BY c.ComponentID) dc ON dc.ComponentID=e.ComponentID;

         -- PersonRole is metadata: a same-row PRIMARY/CO_BORROWER pair in one component is preserved and reported, never split.
         SELECT c.ComponentID,n.SourceSystem,n.SourceRowID,MIN(n.RecordKey) AS RecordKey
         INTO #Person_SourceRow_Role_Collisions
         FROM #Person_Nodes n JOIN #Person_Components c ON c.NodeID=n.NodeID
         WHERE n.PersonRole IN ('PRIMARY','CO_BORROWER')
         GROUP BY c.ComponentID,n.SourceSystem,n.SourceRowID
         HAVING COUNT(DISTINCT n.PersonRole)=2;
         INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,SourceSystem,SourceRowID,Detail)
         SELECT 'SOURCE_ROW_ROLE_COLLISION','WARNING',x.SourceSystem,x.SourceRowID,
             CONCAT('PRIMARY and CO_BORROWER on record ',x.RecordKey,' resolved to Person EntityID ',e.EntityID,' (component ',x.ComponentID,'); preserved as resolved.')
         FROM #Person_SourceRow_Role_Collisions x JOIN #Person_Entities e ON e.ComponentID=x.ComponentID;
         UPDATE a SET SourceRowRoleCollisionCount=x.CollisionCount,
             ResolutionStatus=CASE WHEN a.ResolutionStatus='RESOLVED' THEN 'RESOLVED_WITH_WARNINGS' ELSE a.ResolutionStatus END,
             ResolutionReason=LEFT(CONCAT(a.ResolutionReason,'|SOURCE_ROW_ROLE_COLLISION'),1000)
         FROM #Entity_Component_Audit a
         JOIN (SELECT ComponentID,COUNT_BIG(*) AS CollisionCount FROM #Person_SourceRow_Role_Collisions GROUP BY ComponentID) x ON x.ComponentID=a.ComponentID
         WHERE a.EntityType='PERSON';
         IF @AbortOnSourceRowRoleCollision=1 AND EXISTS(SELECT 1 FROM #Person_SourceRow_Role_Collisions)
             THROW 51045, 'SOURCE_ROW_ROLE_COLLISION found and @AbortOnSourceRowRoleCollision=1; see #Person_SourceRow_Role_Collisions.', 1;
         SET @TelemetryRows=@@ROWCOUNT;
         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryEnd=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
             VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),@TelemetryRows,'COMPLETED');
             RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
             SET @TelemetryStage=NULL;
         END;

         SET @BridgeSegmentStart=SYSDATETIME();
         INSERT #SrcA_Entity_Bridge
         (SourceSystem,SourceTable,SourceRowID,RecordKey,EntityType,EntityRole,PersonRole,EntityID,SourceColumn,NormalizedValueHash,DataQualityStatus,MatchEligibility,MatchReason,HasConflict,ConflictType)
         SELECT n.SourceSystem,(SELECT sr.SourceTable FROM #Stage_Source_Record sr WHERE sr.SourceSystem=n.SourceSystem AND sr.SourceRowID=n.SourceRowID),
             n.SourceRowID,n.RecordKey,'PERSON',n.PersonRole,n.PersonRole,e.EntityID,'PERSON_ROLE_OBSERVATION',
             HASHBYTES('SHA2_256',CONVERT(varbinary(8),e.EntityID)),
             'PERSON_COMPONENT_ASSIGNED_FROM_ELIGIBLE_EVIDENCE',
             CONVERT(bit,1),
             CASE WHEN ct.ComponentID IS NULL THEN 'NO_ELIGIBLE_COMPOUND' ELSE ct.CompoundTypes END,
             CONVERT(bit,CASE WHEN cs.ComponentID IS NULL THEN 0 ELSE 1 END),cs.PersonConflictTypes
         FROM #Person_Nodes n JOIN #Person_Components c ON c.NodeID=n.NodeID
         JOIN #Person_Entities e ON e.ComponentID=c.ComponentID
         LEFT JOIN #Person_Conflict_Summary cs ON cs.ComponentID=c.ComponentID
         LEFT JOIN #Person_Component_CompoundTypes ct ON ct.ComponentID=c.ComponentID
         WHERE n.SourceSystem='SRC_A';
         INSERT #SrcB_Entity_Bridge
         (SourceSystem,SourceTable,SourceRowID,RecordKey,EntityType,EntityRole,PersonRole,EntityID,SourceColumn,NormalizedValueHash,DataQualityStatus,MatchEligibility,MatchReason,HasConflict,ConflictType)
         SELECT n.SourceSystem,(SELECT sr.SourceTable FROM #Stage_Source_Record sr WHERE sr.SourceSystem=n.SourceSystem AND sr.SourceRowID=n.SourceRowID),n.SourceRowID,n.RecordKey,'PERSON',n.PersonRole,n.PersonRole,e.EntityID,'PERSON_ROLE_OBSERVATION',
             HASHBYTES('SHA2_256',CONVERT(varbinary(8),e.EntityID)),
             'PERSON_COMPONENT_ASSIGNED_FROM_ELIGIBLE_EVIDENCE',
             CONVERT(bit,1),
             CASE WHEN ct.ComponentID IS NULL THEN 'NO_ELIGIBLE_COMPOUND' ELSE ct.CompoundTypes END,
             CONVERT(bit,CASE WHEN cs.ComponentID IS NULL THEN 0 ELSE 1 END),cs.PersonConflictTypes
         FROM #Person_Nodes n JOIN #Person_Components c ON c.NodeID=n.NodeID
         JOIN #Person_Entities e ON e.ComponentID=c.ComponentID
         LEFT JOIN #Person_Conflict_Summary cs ON cs.ComponentID=c.ComponentID
         LEFT JOIN #Person_Component_CompoundTypes ct ON ct.ComponentID=c.ComponentID
         WHERE n.SourceSystem='SRC_B';
         SET @BridgeLastEnd=SYSDATETIME();
         SET @BridgeElapsedMilliseconds+=DATEDIFF_BIG(MILLISECOND,@BridgeSegmentStart,@BridgeLastEnd);
         INSERT #Entity_Resolution_Performance
         (PhaseName,StartTime,EndTime,ElapsedMinutes,RowsProcessed)
         VALUES('Entity bridge construction',@BridgeFirstStart,@BridgeLastEnd,(@BridgeElapsedMilliseconds / 60000.0),
             (SELECT COUNT_BIG(*) FROM #SrcA_Entity_Bridge)+(SELECT COUNT_BIG(*) FROM #SrcB_Entity_Bridge));

        IF @CollectPerformanceMetrics=1
        BEGIN
            SET @TelemetryStage='Person mapping validation and ID attachment'; SET @TelemetryStart=SYSDATETIME();
            INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
            RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
        END;
        IF EXISTS
        (
            SELECT SourceRowID,PersonRole,COUNT_BIG(*) AS MappingCount
            FROM #SrcA_Entity_Bridge WHERE EntityType='PERSON'
            GROUP BY SourceRowID,PersonRole HAVING COUNT_BIG(*)>1
        ) OR EXISTS
        (
            SELECT SourceRowID,PersonRole,COUNT_BIG(*) AS MappingCount
            FROM #SrcB_Entity_Bridge WHERE EntityType='PERSON'
            GROUP BY SourceRowID,PersonRole HAVING COUNT_BIG(*)>1
        )
            THROW 51032, 'A source row and PersonRole map to multiple Person EntityIDs.', 1;
        IF EXISTS
        (
            SELECT 1 FROM #SrcA_Entity_Bridge b LEFT JOIN #Address_Entities e ON e.EntityID=b.EntityID
            WHERE b.EntityType='ADDRESS' AND e.EntityID IS NULL
        ) OR EXISTS
        (
            SELECT 1 FROM #SrcB_Entity_Bridge b LEFT JOIN #Address_Entities e ON e.EntityID=b.EntityID
            WHERE b.EntityType='ADDRESS' AND e.EntityID IS NULL
        ) OR EXISTS
        (
            SELECT 1 FROM #SrcA_Entity_Bridge b LEFT JOIN #Person_Entities e ON e.EntityID=b.EntityID
            WHERE b.EntityType='PERSON' AND e.EntityID IS NULL
        ) OR EXISTS
        (
            SELECT 1 FROM #SrcB_Entity_Bridge b LEFT JOIN #Person_Entities e ON e.EntityID=b.EntityID
            WHERE b.EntityType='PERSON' AND e.EntityID IS NULL
        )
            THROW 51033, 'An Address or Person bridge EntityID is missing from its entity table.', 1;

         SET @TelemetryRows=@@ROWCOUNT;
         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryEnd=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
             VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),@TelemetryRows,'COMPLETED');
             RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
             SET @TelemetryStage=NULL;
         END;

        IF @CollectPerformanceMetrics=1
        BEGIN
            SET @TelemetryStage='Person evidence size estimates'; SET @TelemetryStart=SYSDATETIME();
            INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
            RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
        END;
        SELECT SUM(CONVERT(decimal(38,0),r.BridgeRowCount)*s.BridgeRowCount) AS PersonEvidenceRows
        INTO #Person_Bridge_Counts
        FROM (SELECT EntityID,COUNT_BIG(*) BridgeRowCount FROM #SrcA_Entity_Bridge WHERE EntityType='PERSON' GROUP BY EntityID) r
        JOIN (SELECT EntityID,COUNT_BIG(*) BridgeRowCount FROM #SrcB_Entity_Bridge WHERE EntityType='PERSON' GROUP BY EntityID) s ON s.EntityID=r.EntityID;
        SET @PersonEvidenceEstimate=COALESCE((SELECT PersonEvidenceRows FROM #Person_Bridge_Counts),0);
        IF COALESCE((SELECT EstimatedEvidenceRows FROM #CandidatePairEstimate),0)+@AddressEvidenceEstimate+@PersonEvidenceEstimate>@MaximumCandidateEvidenceRows
        BEGIN
            INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,Detail)
            VALUES('PERSON_CANDIDATE_FANOUT_LIMIT','HIGH',CONCAT('Person candidate evidence estimate exceeded configured maximum: ',CONVERT(varchar(40),@PersonEvidenceEstimate)));
            THROW 51026, 'Person candidate evidence exceeds @MaximumCandidateEvidenceRows; no full candidate-pair rebuild was attempted.', 1;
        END;

        SELECT @PersonEvidenceOnlyEstimate=COALESCE(SUM(CONVERT(decimal(38,0),r.MembershipCount)*s.MembershipCount),0)
        FROM
        (
            SELECT c.CompoundID,COUNT_BIG(*) AS MembershipCount FROM #Person_Compounds c
            JOIN #Person_Compounds_Distinct d ON d.CompoundID=c.CompoundID
            WHERE c.SourceSystem='SRC_A' AND c.MatchEligibility=1 AND d.MatchEligibility=1 AND d.AutonomousPersonMatchEnabled=0
            GROUP BY c.CompoundID
        ) r
        JOIN
        (
            SELECT c.CompoundID,COUNT_BIG(*) AS MembershipCount FROM #Person_Compounds c
            JOIN #Person_Compounds_Distinct d ON d.CompoundID=c.CompoundID
            WHERE c.SourceSystem='SRC_B' AND c.MatchEligibility=1 AND d.MatchEligibility=1 AND d.AutonomousPersonMatchEnabled=0
            GROUP BY c.CompoundID
        ) s ON s.CompoundID=r.CompoundID;
        IF COALESCE((SELECT EstimatedEvidenceRows FROM #CandidatePairEstimate),0)+@AddressEvidenceEstimate+@PersonEvidenceEstimate+@PersonEvidenceOnlyEstimate>@MaximumCandidateEvidenceRows
        BEGIN
            INSERT #Entity_Resolution_Exceptions(ExceptionType,Severity,Detail)
            VALUES('PERSON_EVIDENCE_ONLY_FANOUT_LIMIT','HIGH',CONCAT('Eligible evidence-only Person compound estimate exceeded configured maximum: ',CONVERT(varchar(40),@PersonEvidenceOnlyEstimate)));
            THROW 51027, 'Person compound evidence fan-out exceeds @MaximumCandidateEvidenceRows.', 1;
        END;
        SET @TelemetryRows=@@ROWCOUNT;
        IF @CollectPerformanceMetrics=1
        BEGIN
            SET @TelemetryEnd=SYSDATETIME();
            INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
            VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),@TelemetryRows,'COMPLETED');
            RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
            SET @TelemetryStage=NULL;
        END;

         SET @PhaseStart=SYSDATETIME();
         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryStage='cross-source Person evidence expansion'; SET @TelemetryStart=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
             RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
         END;
         INSERT #SrcA_SrcB_Entity_Matches
         (SrcA_SourceRowID,SrcB_SourceRowID,EntityType,EntityID,SrcA_EntityRole,SrcB_EntityRole,SrcA_PersonRole,SrcB_PersonRole,
          MatchReason,HasConflict,ConflictType,HasPersonConflict,PersonConflictTypes,HasAddressConflict,AddressConflictTypes,HasHighFrequencyEvidence)
         SELECT DISTINCT r.SourceRowID,s.SourceRowID,'PERSON',r.EntityID,r.EntityRole,s.EntityRole,r.PersonRole,s.PersonRole,
             CONCAT('SHARED_PERSON_COMPONENT:',COALESCE(r.MatchReason,'NO_DIRECT_COMPOUND_PATH')),
             CONVERT(bit,CASE WHEN r.HasConflict=1 OR s.HasConflict=1 THEN 1 ELSE 0 END),
             CASE WHEN r.ConflictType=s.ConflictType THEN r.ConflictType ELSE NULLIF(CONCAT(COALESCE(r.ConflictType,''),CASE WHEN r.ConflictType IS NOT NULL AND s.ConflictType IS NOT NULL THEN '|' ELSE '' END,COALESCE(s.ConflictType,'')),'') END,
             CONVERT(bit,CASE WHEN r.HasConflict=1 OR s.HasConflict=1 THEN 1 ELSE 0 END),
             CASE WHEN r.ConflictType=s.ConflictType THEN r.ConflictType ELSE NULLIF(CONCAT(COALESCE(r.ConflictType,''),CASE WHEN r.ConflictType IS NOT NULL AND s.ConflictType IS NOT NULL THEN '|' ELSE '' END,COALESCE(s.ConflictType,'')),'') END,
             CONVERT(bit,0),NULL,
             CONVERT(bit,CASE WHEN COALESCE(fr.HasHighFrequencyEvidence,0)=1 THEN 1 ELSE 0 END)
         FROM #SrcA_Entity_Bridge r JOIN #SrcB_Entity_Bridge s ON s.EntityType='PERSON' AND r.EntityType=s.EntityType AND s.EntityID=r.EntityID
         JOIN #Person_Nodes rn ON rn.SourceSystem='SRC_A' AND rn.SourceRowID=r.SourceRowID AND rn.PersonRole=r.PersonRole
         JOIN #Person_Components rc ON rc.NodeID=rn.NodeID
         JOIN #Person_Nodes sn ON sn.SourceSystem='SRC_B' AND sn.SourceRowID=s.SourceRowID AND sn.PersonRole=s.PersonRole
         JOIN #Person_Components sc ON sc.NodeID=sn.NodeID AND sc.ComponentID=rc.ComponentID
         LEFT JOIN #Person_Component_FrequencyFlags fr ON fr.ComponentID=rc.ComponentID;
         SET @TelemetryRows=@@ROWCOUNT;
         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryEnd=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
             VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),@TelemetryRows,'COMPLETED');
             RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
             SET @TelemetryStage=NULL;
         END;

          IF @CollectPerformanceMetrics=1
          BEGIN
              SET @TelemetryStage='cross-source evidence-only compound expansion'; SET @TelemetryStart=SYSDATETIME();
              INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
              RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
          END;
          INSERT #SrcA_SrcB_Entity_Matches
          (SrcA_SourceRowID,SrcB_SourceRowID,EntityType,EntityID,SrcA_EntityRole,SrcB_EntityRole,SrcA_PersonRole,SrcB_PersonRole,
           MatchReason,HasConflict,ConflictType,HasPersonConflict,PersonConflictTypes,HasAddressConflict,AddressConflictTypes,HasHighFrequencyEvidence)
          SELECT DISTINCT r.SourceRowID,s.SourceRowID,'PERSON_EVIDENCE',d.CompoundID,r.PersonRole,s.PersonRole,r.PersonRole,s.PersonRole,
              CONCAT('UNAUTHORIZED_COMPOUND_EVIDENCE:',d.CompoundType),
              CONVERT(bit,0),NULL,CONVERT(bit,0),NULL,CONVERT(bit,0),NULL,
              CONVERT(bit,CASE WHEN d.CompoundClassification='HIGH_FREQUENCY' THEN 1 ELSE 0 END)
          FROM #Person_Compounds r
          JOIN #Person_Compounds_Distinct d ON d.CompoundID=r.CompoundID
          JOIN #Person_Compounds s ON s.CompoundID=r.CompoundID AND s.SourceSystem='SRC_B'
          WHERE r.SourceSystem='SRC_A' AND r.MatchEligibility=1 AND s.MatchEligibility=1
            AND d.MatchEligibility=1 AND d.AutonomousPersonMatchEnabled=0;
          SET @TelemetryRows=@@ROWCOUNT;
          IF @CollectPerformanceMetrics=1
          BEGIN
              SET @TelemetryEnd=SYSDATETIME();
              INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
              VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),@TelemetryRows,'COMPLETED');
              RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
              SET @TelemetryStage=NULL;
          END;
         SET @PhaseEnd=SYSDATETIME();
         SET @EntityMatchElapsedMilliseconds+=DATEDIFF_BIG(MILLISECOND,@PhaseStart,@PhaseEnd);
         SET @EntityMatchLastEnd=@PhaseEnd;
         INSERT #Entity_Resolution_Performance
         (PhaseName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,ObservationNodeCount,CompoundCount)
         VALUES('cross-source entity match generation',@EntityMatchFirstStart,@EntityMatchLastEnd,(@EntityMatchElapsedMilliseconds / 60000.0),
             (SELECT COUNT_BIG(*) FROM #SrcA_SrcB_Entity_Matches),
             (SELECT COUNT_BIG(*) FROM #SrcA_SrcB_Entity_Matches WHERE EntityType IN ('DOCUMENT','TELEPHONE','EMAIL','ADDRESS','PERSON')),
             (SELECT COUNT_BIG(DISTINCT EntityType+':'+CONVERT(varchar(20),EntityID)) FROM #SrcA_SrcB_Entity_Matches));

         SET @PhaseName='cross-source candidate pair generation'; SET @PhaseStart=SYSDATETIME();
         -- AttributeType: 1 match reason, 2 conflict, 3 Person conflict, 4 Address conflict; conflict lists are split so each type appears once.
         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryStage='Candidate distinct evidence values'; SET @TelemetryStart=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
             RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
         END;
         SELECT DISTINCT v.SrcA_SourceRowID,v.SrcB_SourceRowID,v.AttributeType,v.AttributeValue
         INTO #SrcA_SrcB_Pair_Values
         FROM
         (
             SELECT m.SrcA_SourceRowID,m.SrcB_SourceRowID,CONVERT(tinyint,1) AS AttributeType,CONVERT(varchar(512),m.MatchReason) AS AttributeValue
             FROM #SrcA_SrcB_Entity_Matches m
             UNION ALL
             SELECT m.SrcA_SourceRowID,m.SrcB_SourceRowID,2,CONVERT(varchar(512),LTRIM(RTRIM(s.value)))
             FROM #SrcA_SrcB_Entity_Matches m CROSS APPLY STRING_SPLIT(m.ConflictType,'|') s WHERE m.ConflictType IS NOT NULL
             UNION ALL
             SELECT m.SrcA_SourceRowID,m.SrcB_SourceRowID,3,CONVERT(varchar(512),LTRIM(RTRIM(s.value)))
             FROM #SrcA_SrcB_Entity_Matches m CROSS APPLY STRING_SPLIT(m.PersonConflictTypes,'|') s WHERE m.PersonConflictTypes IS NOT NULL
             UNION ALL
             SELECT m.SrcA_SourceRowID,m.SrcB_SourceRowID,4,CONVERT(varchar(512),LTRIM(RTRIM(s.value)))
             FROM #SrcA_SrcB_Entity_Matches m CROSS APPLY STRING_SPLIT(m.AddressConflictTypes,'|') s WHERE m.AddressConflictTypes IS NOT NULL
         ) v
         WHERE v.AttributeValue<>'';
         SET @TelemetryRows=@@ROWCOUNT;
         CREATE UNIQUE CLUSTERED INDEX CX_SrcA_SrcB_Pair_Values ON #SrcA_SrcB_Pair_Values(SrcA_SourceRowID,SrcB_SourceRowID,AttributeType,AttributeValue);
         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryEnd=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
             VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),@TelemetryRows,'COMPLETED');
             RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
             SET @TelemetryStage=NULL;
         END;

         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryStage='Candidate evidence text assembly'; SET @TelemetryStart=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
             RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
         END;
         SELECT SrcA_SourceRowID,SrcB_SourceRowID,AttributeType,CONVERT(varchar(4000),MIN(AttributeValue)) AS AttributeText,COUNT_BIG(*) AS ValueCount
         INTO #SrcA_SrcB_Pair_Text
         FROM #SrcA_SrcB_Pair_Values GROUP BY SrcA_SourceRowID,SrcB_SourceRowID,AttributeType;
         CREATE UNIQUE CLUSTERED INDEX CX_SrcA_SrcB_Pair_Text ON #SrcA_SrcB_Pair_Text(SrcA_SourceRowID,SrcB_SourceRowID,AttributeType);
         UPDATE t SET AttributeText=STUFF((SELECT '|'+v.AttributeValue FROM #SrcA_SrcB_Pair_Values v
                 WHERE v.SrcA_SourceRowID=t.SrcA_SourceRowID AND v.SrcB_SourceRowID=t.SrcB_SourceRowID AND v.AttributeType=t.AttributeType
                 ORDER BY v.AttributeValue FOR XML PATH(''),TYPE).value('.','varchar(4000)'),1,1,'')
         FROM #SrcA_SrcB_Pair_Text t WHERE t.ValueCount>1;
         SET @TelemetryRows=@@ROWCOUNT;
         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryEnd=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
             VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),@TelemetryRows,'COMPLETED');
             RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
             SET @TelemetryStage=NULL;
         END;

         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryStage='Candidate final pair aggregation'; SET @TelemetryStart=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
             RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
         END;
         SELECT m.SrcA_SourceRowID,m.SrcB_SourceRowID,
             COUNT(DISTINCT CASE WHEN m.EntityType='DOCUMENT' THEN m.EntityID END) AS SharedDocumentCount,
             COUNT(DISTINCT CASE WHEN m.EntityType='TELEPHONE' THEN m.EntityID END) AS SharedTelephoneCount,
             COUNT(DISTINCT CASE WHEN m.EntityType='EMAIL' THEN m.EntityID END) AS SharedEmailCount,
             COUNT(DISTINCT CASE WHEN m.EntityType='ADDRESS' THEN m.EntityID END) AS SharedAddressCount,
             COUNT(DISTINCT CASE WHEN m.EntityType='PERSON' THEN m.EntityID END) AS SharedPersonCount,
             COUNT(DISTINCT CASE WHEN m.EntityType<>'PERSON_EVIDENCE' THEN m.EntityType END) AS DistinctMatchingEntityTypeCount,
             COUNT(DISTINCT CASE WHEN m.EntityType<>'PERSON_EVIDENCE' THEN m.EntityType+':'+CONVERT(varchar(20),m.EntityID) END) AS DistinctMatchingEntityCount,
             COALESCE(MAX(CASE WHEN m.EntityType='PERSON' THEN m.MatchReason END),MAX(CASE WHEN m.EntityType='PERSON_EVIDENCE' THEN m.MatchReason END)) AS PersonMatchReason,
             MAX(t1.AttributeText) AS MatchedCompoundTypes,
             MAX(CONVERT(int,m.HasConflict)) AS HasConflict,
             MAX(t2.AttributeText) AS ConflictTypes,
             MAX(CONVERT(int,m.HasPersonConflict)) AS HasPersonConflict,
             MAX(t3.AttributeText) AS PersonConflictTypes,
             MAX(CONVERT(int,m.HasAddressConflict)) AS HasAddressConflict,
             MAX(t4.AttributeText) AS AddressConflictTypes,
             MAX(CONVERT(int,m.HasHighFrequencyEvidence)) AS HasHighFrequencyEvidence,
               CASE WHEN COUNT(DISTINCT CASE WHEN m.EntityType<>'PERSON_EVIDENCE' THEN m.EntityType END)=0 AND MAX(CASE WHEN m.EntityType='PERSON_EVIDENCE' THEN 1 ELSE 0 END)=1 THEN 'PERSON_EVIDENCE_ONLY'
                   WHEN MAX(CONVERT(int,m.HasConflict))=1 AND COUNT(DISTINCT CASE WHEN m.EntityType<>'PERSON_EVIDENCE' THEN m.EntityType END)>1 THEN 'MULTI_ENTITY_MATCH_WITH_CONFLICT'
                   WHEN COUNT(DISTINCT CASE WHEN m.EntityType<>'PERSON_EVIDENCE' THEN m.EntityType END)>1 THEN 'MULTI_ENTITY_MATCH'
                  WHEN MAX(CASE WHEN m.EntityType='PERSON' THEN 1 ELSE 0 END)=1 AND MAX(CONVERT(int,m.HasPersonConflict))=1 THEN 'PERSON_MATCH_WITH_CONFLICT'
                  WHEN MAX(CASE WHEN m.EntityType='PERSON' THEN 1 ELSE 0 END)=1 THEN 'PERSON_MATCH'
                  WHEN MAX(CASE WHEN m.EntityType='ADDRESS' THEN 1 ELSE 0 END)=1 AND MAX(CONVERT(int,m.HasAddressConflict))=1 THEN 'ADDRESS_MATCH_WITH_CONFLICT'
                  WHEN MAX(CASE WHEN m.EntityType='ADDRESS' THEN 1 ELSE 0 END)=1 THEN 'ADDRESS_MATCH'
                  WHEN MAX(CASE WHEN m.EntityType='DOCUMENT' THEN 1 ELSE 0 END)=1 THEN 'DOCUMENT_MATCH'
                  ELSE 'CONTACT_MATCH' END AS MatchClassification
         INTO #SrcA_SrcB_Candidate_Pairs
         FROM #SrcA_SrcB_Entity_Matches m
         LEFT JOIN #SrcA_SrcB_Pair_Text t1 ON t1.SrcA_SourceRowID=m.SrcA_SourceRowID AND t1.SrcB_SourceRowID=m.SrcB_SourceRowID AND t1.AttributeType=1
         LEFT JOIN #SrcA_SrcB_Pair_Text t2 ON t2.SrcA_SourceRowID=m.SrcA_SourceRowID AND t2.SrcB_SourceRowID=m.SrcB_SourceRowID AND t2.AttributeType=2
         LEFT JOIN #SrcA_SrcB_Pair_Text t3 ON t3.SrcA_SourceRowID=m.SrcA_SourceRowID AND t3.SrcB_SourceRowID=m.SrcB_SourceRowID AND t3.AttributeType=3
         LEFT JOIN #SrcA_SrcB_Pair_Text t4 ON t4.SrcA_SourceRowID=m.SrcA_SourceRowID AND t4.SrcB_SourceRowID=m.SrcB_SourceRowID AND t4.AttributeType=4
         GROUP BY m.SrcA_SourceRowID,m.SrcB_SourceRowID;
         SET @TelemetryRows=@@ROWCOUNT;
         CREATE UNIQUE CLUSTERED INDEX CX_SrcA_SrcB_Candidate_Pairs ON #SrcA_SrcB_Candidate_Pairs(SrcA_SourceRowID,SrcB_SourceRowID);
         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryEnd=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
             VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),@TelemetryRows,'COMPLETED');
             RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
             SET @TelemetryStage=NULL;
         END;
         SET @PhaseEnd=SYSDATETIME();
         INSERT #Entity_Resolution_Performance
         (PhaseName,StartTime,EndTime,ElapsedMinutes,RowsProcessed)
         VALUES('cross-source candidate pair generation',@PhaseStart,@PhaseEnd,(DATEDIFF_BIG(MILLISECOND,@PhaseStart,@PhaseEnd) / 60000.0),
             (SELECT COUNT_BIG(*) FROM #SrcA_SrcB_Candidate_Pairs));
         INSERT #Entity_Resolution_Stage_Performance
         (RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
         VALUES(@RunID,'CANDIDATE_PAIR_COUNT',SYSDATETIME(),SYSDATETIME(),0,@TelemetryRows,'COMPLETED'),
             (@RunID,'LAST_STATE_CANDIDATES_AGGREGATED',SYSDATETIME(),SYSDATETIME(),0,NULL,'COMPLETED');

         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryStage='POST_CANDIDATE_COMPONENT_SUMMARY'; SET @TelemetryStart=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
             RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
         END;
         SELECT EntityType,ResolutionStatus,COUNT_BIG(*) AS ComponentCount,SUM(NodeCount) AS ObservationNodeCount,SUM(ConflictCount) AS ConflictCount
         FROM #Entity_Component_Audit WHERE EntityType='PERSON' GROUP BY EntityType,ResolutionStatus ORDER BY ResolutionStatus;
         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryEnd=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
             VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),NULL,'COMPLETED');
             RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
             SET @TelemetryStage=NULL;
         END;
         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryStage='POST_CANDIDATE_PERCENTILES'; SET @TelemetryStart=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
             RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
         END;
         SELECT MAX(NodeCount) AS LargestComponentCreated,AVG(CONVERT(decimal(18,4),NodeCount)) AS AverageComponentSize,
             (SELECT TOP (1) PERCENTILE_CONT(0.50) WITHIN GROUP (ORDER BY NodeCount) OVER() FROM #Person_Component_Sizes) AS P50ComponentSize,
             (SELECT TOP (1) PERCENTILE_CONT(0.95) WITHIN GROUP (ORDER BY NodeCount) OVER() FROM #Person_Component_Sizes) AS P95ComponentSize,
             (SELECT TOP (1) PERCENTILE_CONT(0.99) WITHIN GROUP (ORDER BY NodeCount) OVER() FROM #Person_Component_Sizes) AS P99ComponentSize,
             SUM(CASE WHEN NodeCount>@MaximumComponentSizeWarning THEN 1 ELSE 0 END) AS ComponentsExceedingWarningThreshold,
             SUM(CASE WHEN NodeCount>@MaximumComponentSizeAbort THEN 1 ELSE 0 END) AS ComponentsExceedingAbortThreshold
         FROM #Person_Component_Sizes;
         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryEnd=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
             VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),NULL,'COMPLETED');
             RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
             SET @TelemetryStage=NULL;
         END;
         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryStage='POST_CANDIDATE_LARGEST_COMPONENT'; SET @TelemetryStart=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
             RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
         END;
         SELECT TOP (1) e.ComponentID AS LargestComponentID,e.NodeCount AS LargestComponentSize,
             lc.CompoundType AS LargestComponentPrimaryCompoundType,lc.CompoundFrequency AS LargestComponentPrimaryCompoundFrequency
         FROM #Person_Entities e
         OUTER APPLY
         (
             SELECT TOP (1) m.CompoundType,COUNT_BIG(*) AS CompoundFrequency
             FROM #Person_Components c JOIN #Person_Compound_Membership m ON m.NodeID=c.NodeID
             WHERE c.ComponentID=e.ComponentID
             GROUP BY m.CompoundType ORDER BY COUNT_BIG(*) DESC,m.CompoundType
         ) lc
         ORDER BY e.NodeCount DESC,e.EntityID;
         IF @CollectPerformanceMetrics=1
         BEGIN
             SET @TelemetryEnd=SYSDATETIME();
             INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
             VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),NULL,'COMPLETED');
             RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
             SET @TelemetryStage=NULL;
         END;

    IF @CollectPerformanceMetrics=1
    BEGIN
        SET @TelemetryStage='POST_CANDIDATE_ADDRESS_VALIDATION'; SET @TelemetryStart=SYSDATETIME();
        INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
        RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
    END;
    IF EXISTS
    (
        SELECT cm.ComponentID
        FROM #Address_Components cm JOIN #Address_Nodes n ON n.NodeID=cm.NodeID
        GROUP BY cm.ComponentID
        HAVING COUNT(DISTINCT n.CanonicalAddressHash)<>1
    )
        THROW 51056, 'An Address component contains different identity grains or match-ineligible evidence.', 1;

    IF EXISTS
    (
        SELECT 1 FROM #Address_Components cm
        JOIN #Address_Nodes n ON n.NodeID=cm.NodeID
        LEFT JOIN #Address_Frequency f ON f.AddressType='ADDRESS' AND f.CanonicalAddressHash=n.CanonicalAddressHash
        WHERE f.CanonicalAddressHash IS NULL OR f.MatchEligibility=0
    )
        THROW 51056, 'An Address component contains different identity grains or match-ineligible evidence.', 1;
    IF @CollectPerformanceMetrics=1
    BEGIN
        SET @TelemetryEnd=SYSDATETIME();
        INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
        VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),NULL,'COMPLETED');
        RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
        SET @TelemetryStage=NULL;
    END;

    IF @CollectPerformanceMetrics=1
    BEGIN
        SET @TelemetryStage='POST_CANDIDATE_ELIGIBILITY_VALIDATION'; SET @TelemetryStart=SYSDATETIME();
        INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
        RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
    END;
    IF EXISTS
    (
        SELECT 1 FROM #Keys_Value k
        JOIN #Contact_Element_Frequency_Statistics f
          ON f.ElementType=k.EntityType AND f.ElementValueHash=k.CandidateNormalizedValueHash
        WHERE k.EntityType IN ('EMAIL','TELEPHONE')
          AND ((f.MatchEligibility=0 AND k.MatchEligibility=1)
               OR (f.ElementClassification IN ('HIGH_FREQUENCY','QUARANTINED') AND k.MatchEligibility=1))
    )
       OR EXISTS
    (
        SELECT 1 FROM #Person_Compound_Membership m
        JOIN #Person_Compounds c ON c.CompoundID=m.CompoundID AND c.NodeID=m.NodeID
        WHERE c.MatchEligibility=0
    )
        THROW 51057, 'Match-ineligible contact or compound evidence entered a matching path.', 1;
    IF @CollectPerformanceMetrics=1
    BEGIN
        SET @TelemetryEnd=SYSDATETIME();
        INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
        VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),NULL,'COMPLETED');
        RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
        SET @TelemetryStage=NULL;
    END;

    IF @CollectPerformanceMetrics=1
    BEGIN
        SET @TelemetryStage='POST_CANDIDATE_ENTITY_VALIDATION'; SET @TelemetryStart=SYSDATETIME();
        INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
        RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
    END;
    IF EXISTS (SELECT 1 FROM #Entities_Value GROUP BY EntityType,NormalizedValue HAVING COUNT(DISTINCT EntityID)<>1)
        THROW 51011, 'A deterministic value maps to more than one EntityID.', 1;
    IF @CollectPerformanceMetrics=1
    BEGIN
        SET @TelemetryEnd=SYSDATETIME();
        INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
        VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),NULL,'COMPLETED');
        RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
        SET @TelemetryStage=NULL;
    END;
    IF @CollectPerformanceMetrics=1
    BEGIN
        SET @TelemetryStage='POST_CANDIDATE_BRIDGE_VALIDATION'; SET @TelemetryStart=SYSDATETIME();
        INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
        RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
    END;
     IF EXISTS (SELECT 1 FROM #SrcA_Entity_Bridge b LEFT JOIN #Entities_Value e ON e.EntityType=b.EntityType AND e.EntityID=b.EntityID WHERE b.EntityType IN ('DOCUMENT','TELEPHONE','EMAIL') AND e.EntityID IS NULL)
         OR EXISTS (SELECT 1 FROM #SrcB_Entity_Bridge b LEFT JOIN #Entities_Value e ON e.EntityType=b.EntityType AND e.EntityID=b.EntityID WHERE b.EntityType IN ('DOCUMENT','TELEPHONE','EMAIL') AND e.EntityID IS NULL)
        THROW 51012, 'A bridge EntityID does not exist in the deterministic entity table.', 1;
    IF @CollectPerformanceMetrics=1
    BEGIN
        SET @TelemetryEnd=SYSDATETIME();
        INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
        VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),NULL,'COMPLETED');
        RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
        SET @TelemetryStage=NULL;
    END;
    IF @CollectPerformanceMetrics=1
    BEGIN
        SET @TelemetryStage='POST_CANDIDATE_DOCUMENT_VALIDATION'; SET @TelemetryStart=SYSDATETIME();
        INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
        RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
    END;
    IF EXISTS (SELECT 1 FROM #Keys_Value WHERE EntityType='TELEPHONE' AND NormalizedValue IS NOT NULL AND LEN(NormalizedValue)<>10)
        THROW 51013, 'Telephone cleansing produced an invalid canonical length.', 1;
    IF EXISTS (SELECT 1 FROM #Keys_Value WHERE EntityType='DOCUMENT' AND NormalizedValue IS NOT NULL
               AND LEFT(NormalizedValue,LEN(IdentifierType)+1)<>CONCAT(IdentifierType,'|'))
        THROW 51014, 'A Document value is not scoped by its IdentifierType.', 1;
    IF @CollectPerformanceMetrics=1
    BEGIN
        SET @TelemetryEnd=SYSDATETIME();
        INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
        VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),NULL,'COMPLETED');
        RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
        SET @TelemetryStage=NULL;
    END;

    IF @CollectPerformanceMetrics=1
    BEGIN
        SET @TelemetryStage='PRE_OUTPUT_BOUNDARY'; SET @TelemetryStart=SYSDATETIME();
        INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,StageStatus) VALUES(@RunID,CONCAT(@TelemetryStage,'_START'),@TelemetryStart,'RUNNING');
        RAISERROR('Starting stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
    END;
    -- DESIGN-LEVEL TEST: placeholder rules read the same @ValuePolicy lists as production cleansing (no separate copies).
    CREATE TABLE #SyntheticValueTest
    (
        SourceSystem varchar(8) NOT NULL,
        EntityType varchar(16) NOT NULL,
        EntityRole varchar(24) NOT NULL,
        NormalizedValue varchar(40) NULL
    );
    INSERT #SyntheticValueTest VALUES
        ('SRC_A','DOCUMENT','PRIOR','0012345678'),
        ('SRC_B','DOCUMENT','CURRENT','0012345678'),
        ('SRC_A','TELEPHONE','PRIMARY_HOME','2127370188'),
        ('SRC_B','TELEPHONE','UNKNOWN_1','2127370188'),
        ('SRC_A','TELEPHONE','PRIMARY_MOBILE','2125550188'),
        ('SRC_A','EMAIL','PRIMARY','test@example.org'),
        ('SRC_B','EMAIL','PRIMARY','test@example.org'),
        ('SRC_A','DOCUMENT','PRIOR','0000000000'),
        ('SRC_A','EMAIL','PRIMARY','nobody@noemail.com');
    SELECT EntityType,NormalizedValue,
           CONVERT(bigint,DENSE_RANK() OVER(PARTITION BY EntityType ORDER BY NormalizedValue)) AS EntityID
    INTO #SyntheticValueEntities
    FROM
    (
        SELECT t.EntityType,t.NormalizedValue
        FROM #SyntheticValueTest t
        WHERE t.NormalizedValue IS NOT NULL
          AND NOT (t.EntityType='DOCUMENT' AND (t.NormalizedValue LIKE '%[^0-9]%' OR REPLACE(t.NormalizedValue,'0','')=''))
          AND NOT EXISTS (SELECT 1 FROM @ValuePolicy p
                          WHERE p.PolicyDomain=CASE t.EntityType WHEN 'DOCUMENT' THEN 'DOCUMENT_PLACEHOLDER' WHEN 'TELEPHONE' THEN 'TELEPHONE_PLACEHOLDER' ELSE 'EMAIL_PLACEHOLDER' END
                            AND ((p.MatchType='EXACT' AND t.NormalizedValue=p.PolicyValue) OR (p.MatchType='LIKE' AND t.NormalizedValue LIKE p.PolicyValue)))
        GROUP BY t.EntityType,t.NormalizedValue
    ) q;
    IF (SELECT COUNT(*) FROM #SyntheticValueEntities WHERE EntityType='DOCUMENT' AND NormalizedValue='0012345678')<>1
       OR (SELECT COUNT(DISTINCT e.EntityID) FROM #SyntheticValueTest t JOIN #SyntheticValueEntities e ON e.EntityType=t.EntityType AND e.NormalizedValue=t.NormalizedValue WHERE t.NormalizedValue='0012345678')<>1
       OR (SELECT COUNT(*) FROM #SyntheticValueEntities WHERE EntityType='TELEPHONE' AND NormalizedValue='2127370188')<>1
       OR EXISTS (SELECT 1 FROM #SyntheticValueEntities WHERE EntityType='TELEPHONE' AND NormalizedValue='2125550188')
       OR EXISTS (SELECT 1 FROM #SyntheticValueEntities WHERE EntityType='DOCUMENT' AND NormalizedValue='0000000000')
       OR EXISTS (SELECT 1 FROM #SyntheticValueEntities WHERE EntityType='EMAIL' AND NormalizedValue='nobody@noemail.com')
        THROW 51015, 'Synthetic deterministic-value or placeholder regression test failed.', 1;
    INSERT #Entity_Resolution_Test_Results(TestLevel,TestName,TestStatus,Detail)
    VALUES('DESIGN','Deterministic values and @ValuePolicy placeholders (document, telephone 555, email)','PASS','Simplified filter over the shared policy lists.');

    -- DESIGN-LEVEL TEST: placeholder rules give the same result on a case-sensitive server. Policy values must be in the
    -- case the engine normalizes to, and each probe email must be classified the same way with a case-sensitive collation.
    DECLARE @CaseProbe TABLE(Email varchar(93) NOT NULL PRIMARY KEY);
    INSERT @CaseProbe(Email) VALUES('admin@example.org'),('user@isp.com'),('info@example.org'),('nobody@noemail.com'),('jane.doe@example.org');
    IF EXISTS(SELECT 1 FROM @ValuePolicy WHERE PolicyDomain='EMAIL_PLACEHOLDER'
              AND PolicyValue COLLATE Latin1_General_100_BIN2<>LOWER(PolicyValue) COLLATE Latin1_General_100_BIN2)
       OR EXISTS(SELECT 1 FROM @ValuePolicy WHERE PolicyDomain<>'EMAIL_PLACEHOLDER'
              AND PolicyValue COLLATE Latin1_General_100_BIN2<>UPPER(PolicyValue) COLLATE Latin1_General_100_BIN2)
       OR EXISTS(SELECT 1 FROM @CaseProbe e
              WHERE CASE WHEN EXISTS(SELECT 1 FROM @ValuePolicy p WHERE p.PolicyDomain='EMAIL_PLACEHOLDER'
                           AND ((p.MatchType='EXACT' AND e.Email COLLATE Latin1_General_100_CI_AS=p.PolicyValue COLLATE Latin1_General_100_CI_AS)
                             OR (p.MatchType='LIKE' AND e.Email COLLATE Latin1_General_100_CI_AS LIKE p.PolicyValue COLLATE Latin1_General_100_CI_AS)))
                         THEN 1 ELSE 0 END
                 <> CASE WHEN EXISTS(SELECT 1 FROM @ValuePolicy p WHERE p.PolicyDomain='EMAIL_PLACEHOLDER'
                           AND ((p.MatchType='EXACT' AND e.Email COLLATE Latin1_General_100_CS_AS=p.PolicyValue COLLATE Latin1_General_100_CS_AS)
                             OR (p.MatchType='LIKE' AND e.Email COLLATE Latin1_General_100_CS_AS LIKE p.PolicyValue COLLATE Latin1_General_100_CS_AS)))
                         THEN 1 ELSE 0 END)
        THROW 51085, 'Placeholder rules would classify values differently on a case-sensitive server.', 1;
    INSERT #Entity_Resolution_Test_Results(TestLevel,TestName,TestStatus,Detail)
    VALUES('DESIGN','Placeholder rules are case-normalized and match the same way under a case-sensitive collation','PASS',
           'Email policy values lower case, all other policy values upper case; CI and CS outcomes agree for every probe.');

    /**********************************************************************
     IMPLEMENTATION-LEVEL REGRESSION TESTS (REGRESSION mode only)
     Every check reads the real pipeline outputs built from the fixtures staged in Phase 1.
    **********************************************************************/
    IF @RunMode='REGRESSION'
    BEGIN
        DECLARE @SrcA TABLE(RecordKey varchar(64) NOT NULL PRIMARY KEY,SourceRowID bigint NOT NULL,
            DocPrior bigint NULL,TelHome bigint NULL,TelMobile bigint NULL,EmailPrimary bigint NULL,
            PropertyAddress bigint NULL,MailingAddress bigint NULL,PersonPrimary bigint NULL,PersonCo bigint NULL);
        INSERT @SrcA
        SELECT r.RecordKey,r.SourceRowID,
               MAX(CASE WHEN b.EntityType='DOCUMENT' AND b.EntityRole='PRIOR' THEN b.EntityID END),
               MAX(CASE WHEN b.EntityType='TELEPHONE' AND b.SourceColumn='home_phone' THEN b.EntityID END),
               MAX(CASE WHEN b.EntityType='TELEPHONE' AND b.SourceColumn='mobile_phone' THEN b.EntityID END),
               MAX(CASE WHEN b.EntityType='EMAIL' AND b.SourceColumn='email' THEN b.EntityID END),
               MAX(CASE WHEN b.EntityType='ADDRESS' AND b.EntityRole='PROPERTY' THEN b.EntityID END),
               MAX(CASE WHEN b.EntityType='ADDRESS' AND b.EntityRole='MAILING' THEN b.EntityID END),
               MAX(CASE WHEN b.EntityType='PERSON' AND b.PersonRole='PRIMARY' THEN b.EntityID END),
               MAX(CASE WHEN b.EntityType='PERSON' AND b.PersonRole='CO_BORROWER' THEN b.EntityID END)
        FROM #Stage_Source_Record r LEFT JOIN #SrcA_Entity_Bridge b ON b.SourceRowID=r.SourceRowID
        WHERE r.SourceSystem='SRC_A'
        GROUP BY r.RecordKey,r.SourceRowID;
        DECLARE @SrcB TABLE(RecordKey varchar(64) NOT NULL PRIMARY KEY,SourceRowID bigint NOT NULL,
            DocCurrent bigint NULL,Tel1 bigint NULL,EmailPrimary bigint NULL,PropertyAddress bigint NULL,BillingAddress bigint NULL,PersonPrimary bigint NULL);
        INSERT @SrcB
        SELECT r.RecordKey,r.SourceRowID,
               MAX(CASE WHEN b.EntityType='DOCUMENT' AND b.EntityRole='CURRENT' THEN b.EntityID END),
               MAX(CASE WHEN b.EntityType='TELEPHONE' AND b.SourceColumn='phone_1' THEN b.EntityID END),
               MAX(CASE WHEN b.EntityType='EMAIL' AND b.SourceColumn='primary_email' THEN b.EntityID END),
               MAX(CASE WHEN b.EntityType='ADDRESS' AND b.EntityRole='PROPERTY' THEN b.EntityID END),
               MAX(CASE WHEN b.EntityType='ADDRESS' AND b.EntityRole='BILLING' THEN b.EntityID END),
               MAX(CASE WHEN b.EntityType='PERSON' AND b.PersonRole='PRIMARY' THEN b.EntityID END)
        FROM #Stage_Source_Record r LEFT JOIN #SrcB_Entity_Bridge b ON b.SourceRowID=r.SourceRowID
        WHERE r.SourceSystem='SRC_B'
        GROUP BY r.RecordKey,r.SourceRowID;

        DECLARE @ContactGovernanceCases TABLE
        (ElementType varchar(16),ElementValue varchar(93),ExpectedClassification varchar(20),
         ExpectedDocuments int,ExpectedEligibility bit);
        INSERT @ContactGovernanceCases VALUES
            ('TELEPHONE','2027378801','HIGH_FREQUENCY',3,0),
            ('EMAIL','frequency.high@example.org','HIGH_FREQUENCY',3,0),
            ('TELEPHONE','2027378802','QUARANTINED',4,0),
            ('EMAIL','frequency.quarantine@example.org','QUARANTINED',4,0),
            ('TELEPHONE','2027378803','ELIGIBLE',2,1),
            ('EMAIL','frequency.eligible@example.org','ELIGIBLE',2,1);

        INSERT #Entity_Resolution_Test_Results(TestLevel,TestName,TestStatus,Detail)
        SELECT 'IMPLEMENTATION',CONCAT(t.ElementType,' ',t.ExpectedClassification,' preserves candidates and gates every contact path'),
            CASE WHEN f.DistinctDocumentCount=t.ExpectedDocuments AND f.ElementClassification=t.ExpectedClassification
                AND f.MatchEligibility=t.ExpectedEligibility
                AND (SELECT COUNT(DISTINCT k.SourceSystem) FROM #Keys_Value k
                     WHERE k.EntityType=t.ElementType AND k.CandidateNormalizedValue=t.ElementValue
                       AND k.RawValue IS NOT NULL AND k.NormalizedValue=t.ElementValue
                       AND k.MatchEligibility=t.ExpectedEligibility)=2
                AND (SELECT COUNT_BIG(*) FROM #Keys_Value k WHERE k.EntityType=t.ElementType
                     AND k.CandidateNormalizedValue=t.ElementValue AND k.RawValue IS NOT NULL
                     AND k.NormalizedValue=t.ElementValue AND k.CandidateNormalizedValueHash IS NOT NULL
                     AND k.MatchReason=CASE t.ExpectedClassification WHEN 'HIGH_FREQUENCY' THEN 'HIGH_FREQUENCY_POLICY'
                         WHEN 'QUARANTINED' THEN 'FREQUENCY_QUARANTINED' ELSE 'NORMALIZED_EXACT_VALUE' END)=t.ExpectedDocuments
                AND NOT EXISTS(SELECT 1 FROM #Keys_Value k WHERE k.EntityType=t.ElementType
                               AND k.CandidateNormalizedValue=t.ElementValue AND k.MatchEligibility<>t.ExpectedEligibility)
                AND
                (
                    (t.ExpectedEligibility=0
                     AND NOT EXISTS(SELECT 1 FROM #Match_Eligible_Keys_Value k WHERE k.EntityType=t.ElementType AND k.CandidateNormalizedValue=t.ElementValue)
                     AND NOT EXISTS(SELECT 1 FROM #Entities_Value e WHERE e.EntityType=t.ElementType AND e.NormalizedValue=t.ElementValue)
                     AND NOT EXISTS(SELECT 1 FROM #SrcA_Entity_Bridge b WHERE b.EntityType=t.ElementType
                                    AND b.NormalizedValueHash=f.ElementValueHash)
                     AND NOT EXISTS(SELECT 1 FROM #SrcB_Entity_Bridge b WHERE b.EntityType=t.ElementType
                                    AND b.NormalizedValueHash=f.ElementValueHash))
                    OR
                    (t.ExpectedEligibility=1
                     AND (SELECT COUNT(DISTINCT SourceSystem) FROM #Match_Eligible_Keys_Value k
                          WHERE k.EntityType=t.ElementType AND k.CandidateNormalizedValue=t.ElementValue)=2
                     AND EXISTS(SELECT 1 FROM #Entities_Value e WHERE e.EntityType=t.ElementType AND e.NormalizedValue=t.ElementValue)
                     AND EXISTS(SELECT 1 FROM #SrcA_Entity_Bridge b WHERE b.EntityType=t.ElementType AND b.NormalizedValueHash=f.ElementValueHash)
                     AND EXISTS(SELECT 1 FROM #SrcB_Entity_Bridge b WHERE b.EntityType=t.ElementType AND b.NormalizedValueHash=f.ElementValueHash)
                     AND EXISTS(SELECT 1 FROM #SrcA_SrcB_Entity_Matches m JOIN #Entities_Value e ON e.EntityType=m.EntityType AND e.EntityID=m.EntityID
                                WHERE e.EntityType=t.ElementType AND e.NormalizedValue=t.ElementValue))
                )
                THEN 'PASS' ELSE 'FAIL' END,
            CONCAT(t.ElementValue,'; distinct source documents=',t.ExpectedDocuments)
        FROM @ContactGovernanceCases t
        LEFT JOIN #Contact_Element_Frequency_Statistics f ON f.ElementType=t.ElementType AND f.ElementValue=t.ElementValue;

        INSERT #Entity_Resolution_Test_Results(TestLevel,TestName,TestStatus,Detail)
        SELECT 'IMPLEMENTATION',CONCAT(t.ElementType,' ',t.ExpectedClassification,' governs Person compounds and evidence'),
            CASE WHEN EXISTS
                (SELECT 1 FROM #Person_Compounds c WHERE CHARINDEX(CONVERT(varchar(64),f.ElementValueHash,2),c.CompoundValue)>0
                   AND c.CompoundType IN ('Compound_FN_LN_Email','Compound_Email_DOB','Compound_Email_PrZIP','Compound_Tel_DOB','Compound_Tel_PrZIP')
                   AND c.MatchEligibility=t.ExpectedEligibility)
                AND
                (
                    (t.ExpectedEligibility=0
                     AND NOT EXISTS(SELECT 1 FROM #Person_Compounds c
                                    WHERE CHARINDEX(CONVERT(varchar(64),f.ElementValueHash,2),c.CompoundValue)>0 AND c.MatchEligibility=1)
                     AND NOT EXISTS(SELECT 1 FROM #Person_Compounds c JOIN #Person_Compound_Membership m ON m.CompoundID=c.CompoundID AND m.NodeID=c.NodeID
                                    WHERE CHARINDEX(CONVERT(varchar(64),f.ElementValueHash,2),c.CompoundValue)>0)
                     AND NOT EXISTS(SELECT 1 FROM #SrcA_SrcB_Entity_Matches e JOIN #Person_Compounds c ON c.CompoundID=e.EntityID
                                    WHERE e.EntityType='PERSON_EVIDENCE' AND CHARINDEX(CONVERT(varchar(64),f.ElementValueHash,2),c.CompoundValue)>0))
                    OR
                    (t.ExpectedEligibility=1
                     AND EXISTS(SELECT 1 FROM #Person_Compounds c JOIN #Person_Compound_Membership m ON m.CompoundID=c.CompoundID AND m.NodeID=c.NodeID
                                WHERE CHARINDEX(CONVERT(varchar(64),f.ElementValueHash,2),c.CompoundValue)>0)
                     AND (t.ElementType='TELEPHONE' OR EXISTS
                          (SELECT 1 FROM #SrcA_SrcB_Entity_Matches e JOIN #Person_Compounds c ON c.CompoundID=e.EntityID
                           WHERE e.EntityType='PERSON_EVIDENCE' AND CHARINDEX(CONVERT(varchar(64),f.ElementValueHash,2),c.CompoundValue)>0)))
                )
                THEN 'PASS' ELSE 'FAIL' END,
            CONCAT(t.ElementValue,'; SRC_B Telephone ownership remains UNKNOWN')
        FROM @ContactGovernanceCases t
        JOIN #Contact_Element_Frequency_Statistics f ON f.ElementType=t.ElementType AND f.ElementValue=t.ElementValue;

        INSERT #Entity_Resolution_Test_Results(TestLevel,TestName,TestStatus,Detail)
        SELECT 'IMPLEMENTATION',t.TestName,CASE WHEN t.Passed=1 THEN 'PASS' ELSE 'FAIL' END,t.Detail
        FROM (VALUES
            ('Suppressed cross-source contacts cannot join independent Person identities',
             CASE WHEN (SELECT COUNT(*) FROM @SrcA WHERE RecordKey BETWEEN '9300000201' AND '9300000204'
                        AND TelHome IS NULL AND EmailPrimary IS NULL AND PersonPrimary IS NOT NULL)=4
                   AND (SELECT COUNT(*) FROM @SrcB WHERE RecordKey IN ('9500000201','9500000203','9500000204')
                        AND Tel1 IS NULL AND EmailPrimary IS NULL AND PersonPrimary IS NOT NULL)=3
                   AND (SELECT COUNT(DISTINCT p.PersonPrimary) FROM
                        (SELECT PersonPrimary FROM @SrcA WHERE RecordKey BETWEEN '9300000201' AND '9300000204'
                         UNION ALL SELECT PersonPrimary FROM @SrcB WHERE RecordKey IN ('9500000201','9500000203','9500000204')) p)=7
                   AND NOT EXISTS(SELECT 1 FROM #SrcA_SrcB_Entity_Matches
                                  WHERE SrcA_SourceRowID IN (SELECT SourceRowID FROM @SrcA WHERE RecordKey BETWEEN '9300000201' AND '9300000204'))
                   AND NOT EXISTS(SELECT 1 FROM #SrcA_SrcB_Candidate_Pairs
                                  WHERE SrcA_SourceRowID IN (SELECT SourceRowID FROM @SrcA WHERE RecordKey BETWEEN '9300000201' AND '9300000204'))
                   THEN 1 ELSE 0 END,'Contact IDs NULL; independent name/DOB Person IDs remain separate'),
            ('SRC_A prior document matches SRC_B current document',
             CASE WHEN (SELECT DocPrior FROM @SrcA WHERE RecordKey='9100000001')=(SELECT DocCurrent FROM @SrcB WHERE RecordKey='9200000001') THEN 1 ELSE 0 END,
             'SRC_A 9100000001 prior = SRC_B 9200000001'),
            ('Missing SRC_A prior document stays NULL',
             CASE WHEN (SELECT COUNT(*) FROM @SrcA WHERE RecordKey='9100000005' AND DocPrior IS NULL)=1 THEN 1 ELSE 0 END,'SRC_A 9100000005'),
            ('Placeholder document, 555/866 telephone, and placeholder email create no entity',
             CASE WHEN (SELECT COUNT(*) FROM @SrcA WHERE RecordKey='9100000004' AND DocPrior IS NULL AND TelHome IS NULL AND TelMobile IS NULL AND EmailPrimary IS NULL)=1
                       AND (SELECT Tel1 FROM @SrcB WHERE RecordKey='9200000011') IS NULL THEN 1 ELSE 0 END,'SRC_A 9100000004; SRC_B 9200000011'),
            ('Telephone and Email placeholder enhancements retain normalized candidates but exclude entities',
             CASE WHEN EXISTS(SELECT 1 FROM #Keys_Value WHERE SourceSystem='SRC_A' AND SourceColumn='mobile_phone'
                              AND CandidateNormalizedValue='8662220123' AND MatchEligibility=0 AND MatchReason='INVALID_OR_PLACEHOLDER')
                       AND EXISTS(SELECT 1 FROM #Keys_Value WHERE SourceSystem='SRC_B' AND SourceColumn='phone_1'
                                  AND CandidateNormalizedValue='8005551212' AND MatchEligibility=0 AND MatchReason='INVALID_OR_PLACEHOLDER')
                       AND NOT EXISTS(SELECT 1 FROM #Entities_Value WHERE EntityType='TELEPHONE' AND NormalizedValue IN ('8662220123','8005551212'))
                       AND NOT EXISTS(SELECT 1 FROM #SrcA_Entity_Bridge WHERE EntityType='TELEPHONE' AND SourceColumn='mobile_phone'
                                      AND SourceRowID=(SELECT SourceRowID FROM @SrcA WHERE RecordKey='9100000004'))
                       AND NOT EXISTS(SELECT 1 FROM #SrcB_Entity_Bridge WHERE EntityType='TELEPHONE' AND SourceColumn='phone_1'
                                      AND SourceRowID=(SELECT SourceRowID FROM @SrcB WHERE RecordKey='9200000011'))
                  THEN 1 ELSE 0 END,'800/866 prefix policies'),
            ('High-frequency Telephone and Email candidates cannot create Person matches',
             CASE WHEN EXISTS(SELECT 1 FROM #Contact_Element_Frequency_Statistics WHERE ElementType='TELEPHONE'
                              AND ElementValue='2027379888' AND ElementClassification='HIGH_FREQUENCY')
                       AND EXISTS(SELECT 1 FROM #Contact_Element_Frequency_Statistics WHERE ElementType='EMAIL'
                                  AND ElementValue='shared.high@example.org' AND ElementClassification='HIGH_FREQUENCY')
                       AND NOT EXISTS(SELECT 1 FROM #Entities_Value WHERE (EntityType='TELEPHONE' AND NormalizedValue='2027379888')
                                                                  OR (EntityType='EMAIL' AND NormalizedValue='shared.high@example.org'))
                       AND NOT EXISTS(SELECT 1 FROM #SrcB_Entity_Bridge WHERE EntityType IN ('TELEPHONE','EMAIL')
                                      AND (SourceColumn='phone_1' OR SourceColumn='primary_email')
                                      AND SourceRowID IN (SELECT SourceRowID FROM @SrcB WHERE RecordKey IN ('9200000030','9200000031','9200000032')))
                       AND (SELECT COUNT(*) FROM #Keys_Value WHERE EntityType='TELEPHONE' AND CandidateNormalizedValue='2027379888'
                            AND MatchEligibility=0)=3
                       AND (SELECT COUNT(*) FROM #Keys_Value WHERE EntityType='EMAIL' AND CandidateNormalizedValue='shared.high@example.org'
                            AND MatchEligibility=0)=3
                       AND EXISTS(SELECT 1 FROM #Person_Compounds
                                  WHERE SourceSystem='SRC_B' AND RecordKey IN ('9200000030','9200000031','9200000032')
                                    AND CompoundType IN ('Compound_FN_LN_Email','Compound_Email_DOB','Compound_Tel_DOB'))
                       AND NOT EXISTS(SELECT 1 FROM #Person_Compounds
                                      WHERE SourceSystem='SRC_B' AND RecordKey IN ('9200000030','9200000031','9200000032')
                                        AND CompoundType IN ('Compound_FN_LN_Email','Compound_Email_DOB','Compound_Tel_DOB')
                                        AND MatchEligibility=1)
                       AND NOT EXISTS(SELECT 1 FROM #Person_Compounds c
                                      JOIN #Person_Compound_Membership m ON m.CompoundID=c.CompoundID AND m.NodeID=c.NodeID
                                      WHERE c.SourceSystem='SRC_B' AND c.RecordKey IN ('9200000030','9200000031','9200000032')
                                        AND c.CompoundType IN ('Compound_FN_LN_Email','Compound_Email_DOB','Compound_Tel_DOB'))
                       AND NOT EXISTS(SELECT 1 FROM #SrcA_SrcB_Entity_Matches
                                      WHERE EntityType='PERSON_EVIDENCE'
                                        AND SrcB_SourceRowID IN (SELECT SourceRowID FROM @SrcB WHERE RecordKey IN ('9200000030','9200000031','9200000032')))
                  THEN 1 ELSE 0 END,'SRC_B records 9200000030-0032'),
            ('Quarantined Telephone candidates cannot create Person matches',
             CASE WHEN EXISTS(SELECT 1 FROM #Contact_Element_Frequency_Statistics WHERE ElementType='TELEPHONE'
                              AND ElementValue='2027379999' AND ElementClassification='QUARANTINED')
                       AND (SELECT COUNT(*) FROM #Keys_Value WHERE EntityType='TELEPHONE' AND CandidateNormalizedValue='2027379999'
                            AND MatchEligibility=0)=4
                       AND NOT EXISTS(SELECT 1 FROM #Entities_Value WHERE EntityType='TELEPHONE' AND NormalizedValue='2027379999')
                       AND NOT EXISTS(SELECT 1 FROM #SrcB_Entity_Bridge WHERE EntityType='TELEPHONE'
                                      AND SourceRowID IN (SELECT SourceRowID FROM @SrcB WHERE RecordKey IN ('9200000033','9200000034','9200000035','9200000036')))
                       AND NOT EXISTS(SELECT 1 FROM #Person_Contact_Elements
                                      WHERE SourceSystem='SRC_B' AND RecordKey IN ('9200000033','9200000034','9200000035','9200000036')
                                        AND ElementType='TELEPHONE')
                       AND NOT EXISTS(SELECT 1 FROM #Person_Compounds
                                      WHERE SourceSystem='SRC_B' AND RecordKey IN ('9200000033','9200000034','9200000035','9200000036')
                                        AND CompoundType='Compound_Tel_DOB' AND MatchEligibility=1)
                       AND NOT EXISTS(SELECT 1 FROM #Person_Compounds c
                                      JOIN #Person_Compound_Membership m ON m.CompoundID=c.CompoundID AND m.NodeID=c.NodeID
                                      WHERE c.SourceSystem='SRC_B' AND c.RecordKey IN ('9200000033','9200000034','9200000035','9200000036')
                                        AND c.CompoundType='Compound_Tel_DOB')
                       AND NOT EXISTS(SELECT 1 FROM #SrcA_SrcB_Entity_Matches
                                      WHERE EntityType='PERSON_EVIDENCE'
                                        AND SrcB_SourceRowID IN (SELECT SourceRowID FROM @SrcB WHERE RecordKey IN ('9200000033','9200000034','9200000035','9200000036')))
                  THEN 1 ELSE 0 END,'SRC_B records 9200000033-0036'),
            ('Shared telephone in two columns counts as one shared entity',
             CASE WHEN (SELECT SharedTelephoneCount FROM #SrcA_SrcB_Candidate_Pairs
                        WHERE SrcA_SourceRowID=(SELECT SourceRowID FROM @SrcA WHERE RecordKey='9100000001')
                          AND SrcB_SourceRowID=(SELECT SourceRowID FROM @SrcB WHERE RecordKey='9200000001'))=1
                   AND (SELECT TelHome FROM @SrcA WHERE RecordKey='9100000001')=(SELECT TelMobile FROM @SrcA WHERE RecordKey='9100000001') THEN 1 ELSE 0 END,
             'Evidence de-duplication, SRC_A 9100000001 / SRC_B 9200000001'),
            ('Same person across SRC_A and SRC_B receives one ID_Person',
             CASE WHEN (SELECT PersonPrimary FROM @SrcA WHERE RecordKey='9100000001')=(SELECT PersonPrimary FROM @SrcB WHERE RecordKey='9200000001') THEN 1 ELSE 0 END,'JOHN SMITH'),
            ('Cross-role identity: SRC_A co-borrower equals SRC_B primary',
             CASE WHEN (SELECT PersonCo FROM @SrcA WHERE RecordKey='9100000001')=(SELECT PersonPrimary FROM @SrcB WHERE RecordKey='9200000009') THEN 1 ELSE 0 END,'MARY SMITH'),
            ('No PERSON_ROLE_CONTRADICTION conflict exists',
             CASE WHEN NOT EXISTS(SELECT 1 FROM #Person_Conflicts WHERE ConflictType='PERSON_ROLE_CONTRADICTION')
                   AND NOT EXISTS(SELECT 1 FROM #Person_Conflict_Values WHERE ConflictType='PERSON_ROLE_CONTRADICTION') THEN 1 ELSE 0 END,'Role is metadata'),
            ('Same-row role collision is preserved and flagged',
             CASE WHEN (SELECT PersonPrimary FROM @SrcA WHERE RecordKey='9100000002')=(SELECT PersonCo FROM @SrcA WHERE RecordKey='9100000002')
                   AND EXISTS(SELECT 1 FROM #Entity_Resolution_Exceptions WHERE ExceptionType='SOURCE_ROW_ROLE_COLLISION' AND SourceSystem='SRC_A'
                              AND SourceRowID=(SELECT SourceRowID FROM @SrcA WHERE RecordKey='9100000002')) THEN 1 ELSE 0 END,'SRC_A 9100000002'),
            ('A-B-C Person transitivity with different valid SSNs',
             CASE WHEN (SELECT COUNT(DISTINCT PersonPrimary) FROM @SrcB WHERE RecordKey IN ('9200000002','9200000003','9200000004','9200000005','9200000023'))=1
                   AND (SELECT COUNT(*) FROM @SrcB WHERE RecordKey IN ('9200000002','9200000003','9200000004','9200000005','9200000023') AND PersonPrimary IS NULL)=0
                   AND EXISTS(SELECT 1 FROM #Person_Conflicts pc JOIN #Person_Entities e ON e.ComponentID=pc.ComponentID
                              WHERE e.EntityID=(SELECT PersonPrimary FROM @SrcB WHERE RecordKey='9200000002') AND pc.ConflictType='VALID_SSN_CONTRADICTION') THEN 1 ELSE 0 END,
             'ALICE JONES chain'),
            ('A-B-C Person transitivity with different valid DOBs',
             CASE WHEN (SELECT COUNT(DISTINCT PersonPrimary) FROM @SrcB WHERE RecordKey IN ('9200000006','9200000007','9200000008'))=1
                   AND (SELECT COUNT(*) FROM @SrcB WHERE RecordKey IN ('9200000006','9200000007','9200000008') AND PersonPrimary IS NULL)=0
                   AND EXISTS(SELECT 1 FROM #Person_Conflicts pc JOIN #Person_Entities e ON e.ComponentID=pc.ComponentID
                              WHERE e.EntityID=(SELECT PersonPrimary FROM @SrcB WHERE RecordKey='9200000006') AND pc.ConflictType='VALID_DOB_CONTRADICTION') THEN 1 ELSE 0 END,
             'BOB BROWN chain'),
            ('Email + property ZIP is evidence only',
             CASE WHEN (SELECT PersonPrimary FROM @SrcA WHERE RecordKey='9100000003')<>(SELECT PersonPrimary FROM @SrcB WHERE RecordKey='9200000010')
                   AND EXISTS(SELECT 1 FROM #SrcA_SrcB_Entity_Matches m
                              WHERE m.SrcA_SourceRowID=(SELECT SourceRowID FROM @SrcA WHERE RecordKey='9100000003')
                                AND m.SrcB_SourceRowID=(SELECT SourceRowID FROM @SrcB WHERE RecordKey='9200000010')
                                AND m.EntityType='PERSON_EVIDENCE' AND m.MatchReason LIKE '%Compound_Email_PrZIP%') THEN 1 ELSE 0 END,
             'KIM household'),
            ('Placeholder SSN does not link different people',
             CASE WHEN ((SELECT PersonPrimary FROM @SrcA WHERE RecordKey='9100000004') IS NULL
                         OR (SELECT PersonPrimary FROM @SrcB WHERE RecordKey='9200000011') IS NULL
                         OR (SELECT PersonPrimary FROM @SrcA WHERE RecordKey='9100000004')<>(SELECT PersonPrimary FROM @SrcB WHERE RecordKey='9200000011'))
                        AND NOT EXISTS(SELECT 1 FROM #SrcA_SrcB_Entity_Matches
                                       WHERE SrcA_SourceRowID=(SELECT SourceRowID FROM @SrcA WHERE RecordKey='9100000004')
                                         AND SrcB_SourceRowID=(SELECT SourceRowID FROM @SrcB WHERE RecordKey='9200000011')
                                         AND EntityType IN ('PERSON','PERSON_EVIDENCE'))
                  THEN 1 ELSE 0 END,
             'SSN 123456789'),
            ('ZIP 00000 does not link Address',
             CASE WHEN (SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000006') IS NULL
                       AND (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9200000012') IS NULL THEN 1 ELSE 0 END,'5 ELM ST'),
            ('ZIP 99999 does not link Address',
             CASE WHEN (SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000007') IS NULL
                       AND (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9200000013') IS NULL THEN 1 ELSE 0 END,'7 PINE ST'),
            ('Property, mailing, and billing resolve to one ID_Address',
             CASE WHEN (SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000001')=(SELECT MailingAddress FROM @SrcA WHERE RecordKey='9100000001')
                   AND (SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000001')=(SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9200000001')
                   AND (SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000001')=(SELECT BillingAddress FROM @SrcB WHERE RecordKey='9200000001') THEN 1 ELSE 0 END,
             '10 OAK RD'),
            ('Different units and ZIP5 values do not collapse into one Address',
             CASE WHEN (SELECT COUNT(DISTINCT x.AddressID) FROM (
                        SELECT PropertyAddress AS AddressID FROM @SrcA WHERE RecordKey='9100000008' UNION ALL
                        SELECT MailingAddress FROM @SrcA WHERE RecordKey='9100000008' UNION ALL
                        SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9200000014' UNION ALL
                        SELECT BillingAddress FROM @SrcB WHERE RecordKey='9200000014') x)=4
                   AND NOT EXISTS(SELECT 1 FROM #Address_Conflicts WHERE ConflictType IN ('ADDRESS_UNIT_CONFLICT','ADDRESS_ZIP_CONFLICT','ADDRESS_ZIP5_CONFLICT'))
                   THEN 1 ELSE 0 END,
             '20 MAPLE AVE'),
            ('Unit prefix variants normalize without deleting candidates',
             CASE WHEN (SELECT COUNT(*) FROM #Address_Nodes WHERE SourceSystem='SRC_B' AND RecordKey BETWEEN '9400000104' AND '9400000108'
                        AND AddressRole='PROPERTY' AND Element_Unit='UNIT 1506')=5
                   AND (SELECT COUNT(*) FROM #Address_Normalization_Audit a JOIN #Address_Nodes n ON n.NodeID=a.NodeID
                        WHERE n.SourceSystem='SRC_B' AND n.RecordKey BETWEEN '9400000104' AND '9400000108'
                          AND n.AddressRole='PROPERTY' AND a.UnitBefore IS NOT NULL AND a.ExplicitUnitRule IS NOT NULL)=5
                   THEN 1 ELSE 0 END,'APT / APARTMENT / UNIT / UNT / #'),
            ('Embedded units, UNIT# and hyphenated unit identifiers match',
             CASE WHEN (SELECT COUNT(DISTINCT PropertyAddress) FROM @SrcB WHERE RecordKey IN ('9400000109','9400000110'))=1
                   AND (SELECT COUNT(*) FROM @SrcB WHERE RecordKey IN ('9400000109','9400000110') AND PropertyAddress IS NOT NULL)=2
                   AND (SELECT COUNT(DISTINCT PropertyAddress) FROM @SrcB WHERE RecordKey IN ('9400000111','9400000112'))=1
                   AND (SELECT COUNT(*) FROM #Address_Nodes WHERE RecordKey IN ('9400000111','9400000112')
                        AND AddressRole='PROPERTY' AND Element_Unit='UNIT 2815-16' AND Element_Street_Address='TEST RD')=2
                   THEN 1 ELSE 0 END,'417 and 2815-16'),
            ('Distinct units and a unitless observation remain separate; equivalent SRC_A/SRC_B units match',
             CASE WHEN (SELECT COUNT(DISTINCT PropertyAddress) FROM @SrcB WHERE RecordKey IN ('9400000101','9400000102','9400000103'))=3
                   AND (SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000005')=(SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000101')
                   AND NOT EXISTS(SELECT 1 FROM #SrcA_SrcB_Entity_Matches WHERE EntityType='ADDRESS'
                                  AND SrcA_SourceRowID=(SELECT SourceRowID FROM @SrcA WHERE RecordKey='9100000005')
                                  AND SrcB_SourceRowID IN (SELECT SourceRowID FROM @SrcB WHERE RecordKey IN ('9400000102','9400000103')))
                   THEN 1 ELSE 0 END,'475 HARBORVIEW AVENUE / AVE'),
            ('ZIP5 unifies ZIP variants and ZIP+4 does not create conflicts',
             CASE WHEN (SELECT COUNT(*) FROM #Address_Nodes WHERE RecordKey IN ('9400000113','9400000114','9400000115')
                        AND AddressRole='PROPERTY' AND Element_ZIP5='33131' AND Element_ZIP='33131')=3
                   AND (SELECT COUNT(DISTINCT CanonicalAddressHash) FROM #Address_Nodes
                        WHERE RecordKey IN ('9400000113','9400000114','9400000115') AND AddressRole='PROPERTY')=1
                   AND (SELECT COUNT(*) FROM #Address_Nodes WHERE RecordKey IN ('9400000111','9400000112')
                        AND AddressRole='PROPERTY' AND Element_ZIP9 IN ('381193021','381193774'))=2
                   AND NOT EXISTS(SELECT 1 FROM #Address_Conflicts WHERE ConflictType IN ('ADDRESS_ZIP_CONFLICT','ADDRESS_ZIP5_CONFLICT'))
                   THEN 1 ELSE 0 END,'ZIP9 preserved; ZIP5 governs identity'),
            ('Exact city lookup retains correction lineage',
             CASE WHEN (SELECT COUNT(DISTINCT a.CityRule) FROM #Address_Normalization_Audit a
                        JOIN #Address_Nodes n ON n.NodeID=a.NodeID
                        JOIN #Address_City_Normalization c ON c.RuleID=a.CityRule AND c.CanonicalCity=n.Element_City)=9
                   THEN 1 ELSE 0 END,'All nine approved aliases'),
            ('Ambiguous and incomplete units cannot fall back to unitless identity',
             CASE WHEN (SELECT COUNT(*) FROM #Address_Nodes WHERE RecordKey IN ('9400000116','9400000117')
                        AND AddressRole='PROPERTY' AND CanonicalAddressHash IS NULL
                        AND UnitNormalizationStatus IN ('CONFLICTING_UNIT','INVALID_UNIT'))=2
                   AND (SELECT COUNT(*) FROM @SrcB WHERE RecordKey IN ('9400000116','9400000117') AND PropertyAddress IS NULL)=2
                   THEN 1 ELSE 0 END,'Conflicting explicit/embedded unit; empty UNIT suffix'),
            ('Address frequency uses normalized identity and blocks HIGH_FREQUENCY evidence',
             CASE WHEN EXISTS(SELECT 1 FROM #Address_Frequency f JOIN #Address_Nodes n ON n.CanonicalAddressHash=f.CanonicalAddressHash
                              WHERE n.RecordKey='9400000113' AND n.AddressRole='PROPERTY'
                                AND f.DistinctDocumentCount=3 AND f.AddressClassification='HIGH_FREQUENCY' AND f.MatchEligibility=0)
                   AND (SELECT COUNT(*) FROM @SrcB WHERE RecordKey IN ('9400000113','9400000114','9400000115') AND PropertyAddress IS NULL)=3
                   AND NOT EXISTS(SELECT 1 FROM #Address_Compound_Membership m JOIN #Address_Compounds c ON c.NodeID=m.NodeID WHERE c.MatchEligibility=0)
                   AND NOT EXISTS(SELECT 1 FROM #Address_Components cm JOIN #Address_Nodes n ON n.NodeID=cm.NodeID
                                  JOIN #Address_Frequency f ON f.CanonicalAddressHash=n.CanonicalAddressHash WHERE f.MatchEligibility=0)
                   AND NOT EXISTS(SELECT 1 FROM #SrcB_Entity_Bridge b WHERE b.EntityType='ADDRESS'
                                  AND b.SourceRowID IN (SELECT SourceRowID FROM @SrcB WHERE RecordKey BETWEEN '9400000113' AND '9400000115'))
                   THEN 1 ELSE 0 END,'Regression thresholds: HIGH=3, QUARANTINE=4'),
            ('Address frequency deduplicates roles and counts units separately',
             CASE WHEN EXISTS(SELECT 1 FROM #Address_Frequency f JOIN #Address_Nodes n ON n.CanonicalAddressHash=f.CanonicalAddressHash
                              WHERE n.RecordKey='9200000001' AND n.AddressRole='PROPERTY' AND f.DistinctDocumentCount=2 AND f.ObservationCount=4)
                   AND (SELECT COUNT(DISTINCT n.CanonicalAddressHash) FROM #Address_Nodes n JOIN #Address_Frequency f ON f.CanonicalAddressHash=n.CanonicalAddressHash
                        WHERE n.RecordKey IN ('9400000101','9400000102','9400000103') AND n.AddressRole='PROPERTY' AND f.MatchEligibility=1)=3
                   THEN 1 ELSE 0 END,'One universal decision across Property/Mailing/Billing'),
            ('Address quarantine preserves candidates but withholds IDs and records rejections',
             CASE WHEN (SELECT COUNT(*) FROM @SrcB WHERE RecordKey IN ('9200000015','9200000016','9200000017','9200000018') AND BillingAddress IS NULL)=4
                   AND NOT EXISTS(SELECT 1 FROM #SrcB_Entity_Bridge WHERE EntityType='ADDRESS'
                                  AND SourceRowID IN (SELECT SourceRowID FROM @SrcB WHERE RecordKey IN ('9200000015','9200000016','9200000017','9200000018')))
                   AND EXISTS(SELECT 1 FROM #Address_Consolidation_Decisions WHERE DecisionScope='COMPOUND' AND DecisionEffect='BLOCKED'
                              AND ComponentConsolidationDecision='CONSOLIDATION_REJECTED_QUARANTINED_COMPOUND') THEN 1 ELSE 0 END,
             '1 SHARED PLAZA'),
            ('Quarantined email candidate compounds are preserved but cannot match',
             CASE WHEN (SELECT COUNT(*) FROM #Person_Compounds c
                       WHERE c.SourceSystem='SRC_B' AND c.RecordKey IN ('9200000019','9200000020','9200000021','9200000022')
                         AND c.CompoundType='Compound_FN_LN_Email' AND c.MatchEligibility=0 AND c.MatchReason='FREQUENCY_QUARANTINED')=4
                   AND EXISTS(SELECT 1 FROM #Person_Compound_Construction_Audit WHERE CompoundType='Compound_FN_LN_Email' AND ConstructionReason='QUARANTINED_REQUIRED_ELEMENT')
                   AND (SELECT COUNT(*) FROM @SrcB WHERE RecordKey IN ('9200000019','9200000020','9200000021','9200000022') AND EmailPrimary IS NULL)=4
                   AND (SELECT COUNT(DISTINCT PersonPrimary) FROM @SrcB WHERE RecordKey IN ('9200000019','9200000020','9200000021','9200000022'))=4
                   AND (SELECT COUNT(*) FROM @SrcB WHERE RecordKey IN ('9200000019','9200000020','9200000021','9200000022') AND PersonPrimary IS NULL)=0
                   AND NOT EXISTS(SELECT 1 FROM #Person_Compounds c JOIN #Person_Compound_Membership m ON m.CompoundID=c.CompoundID AND m.NodeID=c.NodeID
                                                                    JOIN #Contact_Element_Frequency_Statistics f ON f.ElementType='EMAIL'
                                                                            AND f.ElementValue='shared.office@example.org' AND f.MatchEligibility=0
                                  WHERE c.SourceSystem='SRC_B' AND c.RecordKey IN ('9200000019','9200000020','9200000021','9200000022')
                                                                        AND c.CompoundType='Compound_FN_LN_Email'
                                                                        AND CHARINDEX(CONVERT(varchar(64),f.ElementValueHash,2),c.CompoundValue)>0)
                   AND NOT EXISTS(SELECT 1 FROM #SrcB_Entity_Bridge WHERE EntityType='EMAIL'
                                 AND SourceRowID IN (SELECT SourceRowID FROM @SrcB WHERE RecordKey IN ('9200000019','9200000020','9200000021','9200000022')))
                   AND NOT EXISTS(SELECT 1 FROM #SrcA_SrcB_Entity_Matches
                                  WHERE SrcB_SourceRowID IN (SELECT SourceRowID FROM @SrcB WHERE RecordKey IN ('9200000019','9200000020','9200000021','9200000022'))
                                    AND EntityType IN ('EMAIL','PERSON','PERSON_EVIDENCE'))
                   AND EXISTS(SELECT 1 FROM #Keys_Value WHERE EntityType='EMAIL' AND CandidateNormalizedValue='shared.office@example.org'
                             AND MatchEligibility=0)
                   THEN 1 ELSE 0 END,
             'EVE ADAMS'),
            ('Ambiguous DOB candidates disable DOB compounds',
             CASE WHEN EXISTS(SELECT 1 FROM #Entity_Resolution_Exceptions WHERE ExceptionType='AMBIGUOUS_PERSON_DOB'
                              AND SourceRowID=(SELECT SourceRowID FROM @SrcA WHERE RecordKey='9100000009'))
                   AND EXISTS(SELECT 1 FROM #Person_Nodes WHERE SourceSystem='SRC_A' AND PersonRole='PRIMARY' AND DOBAmbiguous=1
                              AND SourceRowID=(SELECT SourceRowID FROM @SrcA WHERE RecordKey='9100000009')) THEN 1 ELSE 0 END,
             'SRC_A 9100000009'),
            ('Decision-time attribution: a merge without its own conflict is APPROVED inside a conflicted component',
             CASE WHEN EXISTS(SELECT 1 FROM #Person_Consolidation_Decisions WHERE DecisionScope='PAIR' AND FinalComponentConflictTypes IS NOT NULL
                              AND ComponentConsolidationDecision='CONSOLIDATION_APPROVED')
                   AND EXISTS(SELECT 1 FROM #Person_Consolidation_Decisions WHERE DecisionScope='PAIR'
                              AND ComponentConsolidationDecision='CONSOLIDATION_APPROVED_WITH_CONFLICT') THEN 1 ELSE 0 END,
             'ALICE JONES chain'),
            ('Incomplete-compound and unauthorized-compound decisions are recorded',
             CASE WHEN EXISTS(SELECT 1 FROM #Person_Consolidation_Decisions WHERE DecisionScope='AGGREGATE' AND ComponentConsolidationDecision='CONSOLIDATION_REJECTED_INCOMPLETE_COMPOUND')
                   AND EXISTS(SELECT 1 FROM #Address_Consolidation_Decisions WHERE DecisionScope='AGGREGATE' AND MatchReason='ZIP_PLACEHOLDER')
                   AND EXISTS(SELECT 1 FROM #Person_Consolidation_Decisions WHERE DecisionScope='COMPOUND' AND DecisionEffect='BLOCKED'
                              AND ComponentConsolidationDecision='CONSOLIDATION_REJECTED_UNAUTHORIZED_COMPOUND') THEN 1 ELSE 0 END,
             'Decision ledger completeness')
        ) t(TestName,Passed,Detail);

         INSERT #Entity_Resolution_Test_Results(TestLevel,TestName,TestStatus,Detail)
         SELECT 'IMPLEMENTATION',t.TestName,CASE WHEN t.Passed=1 THEN 'PASS' ELSE 'FAIL' END,t.Detail
         FROM (VALUES
             ('Structured SRC_B street fields plus recovered attached directional unify across Property, Mailing, and Billing',
              CASE WHEN (SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000010') IS NOT NULL
                  AND (SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000010')=(SELECT MailingAddress FROM @SrcA WHERE RecordKey='9100000010')
                  AND (SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000010')=(SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000121')
                  AND (SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000010')=(SELECT BillingAddress FROM @SrcB WHERE RecordKey='9400000121')
                  AND EXISTS(SELECT 1 FROM #Address_Nodes WHERE SourceSystem='SRC_B' AND RecordKey='9400000121' AND AddressRole='PROPERTY'
                       AND Element_Street_Number='526' AND Element_Street_Address='N QUILL AVE') THEN 1 ELSE 0 END,
              '526N QUILL AVE / 526 N QUILL AVE; SRC_B property+billing and SRC_A property+mailing'),
             ('Street suffix, directional, and reviewed aliases normalize identically across sources',
              CASE WHEN (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000122')=(SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000011')
                  AND (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000123')=(SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000012')
                  AND (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000124')=(SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000013')
                  AND (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000128')=(SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000017')
                  AND (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000129')=(SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000018')
                  AND (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000130')=(SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000019')
                  AND (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000131')=(SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000020')
                  AND NOT EXISTS(SELECT 1 FROM @SrcB WHERE RecordKey IN ('9400000122','9400000123','9400000124','9400000128','9400000129','9400000130','9400000131') AND PropertyAddress IS NULL)
                  AND NOT EXISTS(SELECT 1 FROM @SrcA WHERE RecordKey IN ('9100000011','9100000012','9100000013','9100000017','9100000018','9100000019','9100000020') AND PropertyAddress IS NULL)
                  THEN 1 ELSE 0 END,
              'Winslow suffix; attached NORTHWEST; Saint/ST; SILVERLEAF; BLUEJAY; CTY HWY'),
             ('Address normalization preserves house-number, directional, unit, and ZIP5 boundaries',
              CASE WHEN (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000125') IS NOT NULL
                  AND (SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000014') IS NOT NULL
                  AND (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000125')<>(SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000014')
                  AND (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000126')<>(SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000015')
                  AND (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000127')<>(SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000016')
                  AND (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000132')<>(SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000021')
                  THEN 1 ELSE 0 END,
              'N/W directional, 1670/1660, unit missing/present, and different valid ZIP5 remain separate'),
             ('Attached direction and street tokens reconcile with structured SRC_B fields',
              CASE WHEN (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000133')=(SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000022')
                  AND (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000134')=(SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000023')
                  AND EXISTS(SELECT 1 FROM #Address_Nodes WHERE RecordKey='9400000133' AND Element_Street_Number='12516' AND Element_Street_Address='NE FENWICK ST')
                  AND EXISTS(SELECT 1 FROM #Address_Nodes WHERE RecordKey='9400000134' AND Element_Street_Number='1301' AND Element_Street_Address='SE JUNIPER ST')
                  THEN 1 ELSE 0 END,
              '12516NEFENWICK ST / 12516 NE FENWICK ST; 1301SEJUNIPER ST / 1301 SE JUNIPER ST'),
             ('Alphanumeric unit canonicalization is narrow and preserves raw values',
              CASE WHEN (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000135')=(SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000024')
                  AND (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000136')=(SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000025')
                  AND (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000137')<>(SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000026')
                  AND EXISTS(SELECT 1 FROM #Address_Nodes WHERE RecordKey='9400000135' AND RawUnit='H1' AND Element_Unit='UNIT H1')
                  AND EXISTS(SELECT 1 FROM #Address_Nodes WHERE RecordKey='9100000024' AND RawUnit='H-1' AND Element_Unit='UNIT H1')
                  AND EXISTS(SELECT 1 FROM #Address_Nodes WHERE RecordKey='9400000136' AND RawUnit='A   68' AND Element_Unit='UNIT A68')
                  AND EXISTS(SELECT 1 FROM #Address_Nodes WHERE RecordKey='9100000025' AND RawUnit='A 68' AND Element_Unit='UNIT A68')
                  AND EXISTS(SELECT 1 FROM #Address_Nodes WHERE RecordKey='9400000137' AND Element_Unit='UNIT 30')
                  AND EXISTS(SELECT 1 FROM #Address_Nodes WHERE RecordKey='9100000026' AND Element_Unit='UNIT 30-34')
                  THEN 1 ELSE 0 END,
              'H1/H-1 and A68/A 68 match; 30 and 30-34 remain distinct'),
             ('SAINT alias is limited to leading street-name tokens',
              CASE WHEN (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000140')=(SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000028')
                  AND (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000138')<>(SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000027')
                  AND EXISTS(SELECT 1 FROM #Address_Nodes WHERE RecordKey='9400000140' AND Element_Street_Address='N ST ANTHONY DR')
                  AND EXISTS(SELECT 1 FROM #Address_Nodes WHERE RecordKey='9400000138' AND Element_Street_Address='OLD SAINT ANTHONY DR')
                  THEN 1 ELSE 0 END,
              'Leading SAINT, optional direction, and internal SAINT negative case'),
             ('Address whitespace collapse is deterministic and long structured names are preserved',
              CASE WHEN (SELECT PropertyAddress FROM @SrcB WHERE RecordKey='9400000139')=(SELECT PropertyAddress FROM @SrcA WHERE RecordKey='9100000029')
                  AND EXISTS(SELECT 1 FROM #Address_Nodes WHERE RecordKey='9400000139'
                      AND Element_Street_Number='109' AND Element_Street_Address='INTERNATIONAL COMMERCE CENTER EAST RD'
                      AND StreetLine='109 INTERNATIONAL COMMERCE CENTER EAST ROAD'
                      AND Element_City='TEST VILLE' AND Element_County='TEST COUNTY'
                      AND DATALENGTH(RawStreetText)>28)
                  THEN 1 ELSE 0 END,
              'Repeated spaces, tabs, line breaks, city/county, and structured street text >28 bytes')
         ) t(TestName,Passed,Detail);

        INSERT #Entity_Resolution_Test_Results(TestLevel,TestName,TestStatus,Detail)
        SELECT 'IMPLEMENTATION','Identifier types scope Document matching',
            CASE WHEN EXISTS(SELECT 1 FROM #Entities_Value WHERE EntityType='DOCUMENT' AND NormalizedValue='SRC_A_RECORD|9100000005')
                  AND EXISTS(SELECT 1 FROM #Entities_Value WHERE EntityType='DOCUMENT' AND NormalizedValue='SRC_B_RECORD|9100000005')
                  AND NOT EXISTS(SELECT 1 FROM #SrcA_SrcB_Entity_Matches m
                                 WHERE m.SrcA_SourceRowID=(SELECT SourceRowID FROM @SrcA WHERE RecordKey='9100000005')
                                   AND m.SrcB_SourceRowID=(SELECT SourceRowID FROM @SrcB WHERE RecordKey='9100000005'))
                  AND (SELECT DocPrior FROM @SrcA WHERE RecordKey='9100000001')=(SELECT DocCurrent FROM @SrcB WHERE RecordKey='9200000001')
                 THEN 'PASS' ELSE 'FAIL' END,
            'Digits 9100000005 under SRC_A_RECORD and SRC_B_RECORD stay separate; a SRC_B_RECORD cross-reference still links';

        /*
        FIXED EXPECTED RESULTS: fingerprints of every grouping (record keys and roles, never ID values) and of every
        candidate pair, ordered in a binary collation so they do not depend on the server collation. Any change in
        matching behavior on any server changes a fingerprint. Update the expected values only for an intended change.
        */
        DECLARE @ExpectedFingerprints TABLE(FingerprintName varchar(32) NOT NULL PRIMARY KEY,Fingerprint varchar(64) NOT NULL);
        INSERT @ExpectedFingerprints(FingerprintName,Fingerprint) VALUES
('ADDRESS','CE6854A565148B7A11F399F399F3C9EE6371964FC7F1C71D44E904C496E6B7E8'),
('CANDIDATE_PAIRS','D33D4B00231D92266FCB2F8C8CB1549057BFA28C76BFEF882FA61B5E77CA19E9'),
('DOCUMENT','C0DE6D3DAE843ED119F25B8FAF6705BF18CFC2965019CADE0ABB836509E07894'),
('EMAIL','D3A676C63140F90CFAA04E30CA213788761D065CB43DC9F1FDD8450E4A602FF2'),
('PERSON','F1FF9C7FC9A53CF287EA2855B5559AEE8F4C3622995DD147287B038F2CC1513F'),
('TELEPHONE','7F823DE8C265031AD759F6DC19116D2822B1CD663D4C40D05157939A272699F5');
        SELECT b.EntityType,b.EntityID,
               CONVERT(varchar(400),CONCAT(b.SourceSystem,':',b.RecordKey,':',
                   CASE b.EntityType WHEN 'PERSON' THEN b.PersonRole WHEN 'ADDRESS' THEN b.EntityRole ELSE b.SourceColumn END))
                   COLLATE Latin1_General_100_BIN2 AS Member
        INTO #Fingerprint_Members
        FROM (SELECT SourceSystem,RecordKey,EntityType,EntityRole,PersonRole,SourceColumn,EntityID FROM #SrcA_Entity_Bridge
              UNION ALL
              SELECT SourceSystem,RecordKey,EntityType,EntityRole,PersonRole,SourceColumn,EntityID FROM #SrcB_Entity_Bridge) b;
        SELECT g.EntityType,
               CONVERT(varchar(max),STUFF((SELECT ','+m.Member FROM #Fingerprint_Members m
                   WHERE m.EntityType=g.EntityType AND m.EntityID=g.EntityID ORDER BY m.Member
                   FOR XML PATH(''),TYPE).value('.','varchar(max)'),1,1,'')) COLLATE Latin1_General_100_BIN2 AS GroupText
        INTO #Fingerprint_Groups
        FROM (SELECT DISTINCT EntityType,EntityID FROM #Fingerprint_Members) g;
        SELECT CONVERT(varchar(32),f.EntityType) AS FingerprintName,
               CONVERT(varchar(64),HASHBYTES('SHA2_256',STUFF((SELECT '|'+g.GroupText FROM #Fingerprint_Groups g
                   WHERE g.EntityType=f.EntityType ORDER BY g.GroupText
                   FOR XML PATH(''),TYPE).value('.','varchar(max)'),1,1,'')),2) AS Fingerprint
        INTO #Entity_Resolution_Fingerprints
        FROM (SELECT DISTINCT EntityType FROM #Fingerprint_Groups) f;
        INSERT #Entity_Resolution_Fingerprints(FingerprintName,Fingerprint)
        SELECT 'CANDIDATE_PAIRS',CONVERT(varchar(64),HASHBYTES('SHA2_256',STUFF((SELECT '|'+x.PairText FROM
            (SELECT CONVERT(varchar(1000),CONCAT(a.RecordKey,',',s.RecordKey,',',p.MatchClassification,',',p.SharedDocumentCount,',',
                    p.SharedTelephoneCount,',',p.SharedEmailCount,',',p.SharedAddressCount,',',p.SharedPersonCount,',',p.HasConflict,',',
                    p.ConflictTypes,',',p.HasPersonConflict,',',p.HasAddressConflict,',',p.HasHighFrequencyEvidence))
                    COLLATE Latin1_General_100_BIN2 AS PairText
             FROM #SrcA_SrcB_Candidate_Pairs p
             JOIN #Stage_Source_Record a ON a.SourceSystem='SRC_A' AND a.SourceRowID=p.SrcA_SourceRowID
             JOIN #Stage_Source_Record s ON s.SourceSystem='SRC_B' AND s.SourceRowID=p.SrcB_SourceRowID) x
            ORDER BY x.PairText FOR XML PATH(''),TYPE).value('.','varchar(max)'),1,1,'')),2);
        INSERT #Entity_Resolution_Test_Results(TestLevel,TestName,TestStatus,Detail)
        SELECT 'IMPLEMENTATION',CONCAT('Fixed expected result: ',COALESCE(e.FingerprintName,a.FingerprintName)),
               CASE WHEN a.Fingerprint=e.Fingerprint THEN 'PASS' ELSE 'FAIL' END,
               CONCAT('expected ',COALESCE(e.Fingerprint,'none'),'; got ',COALESCE(a.Fingerprint,'none'))
        FROM @ExpectedFingerprints e FULL JOIN #Entity_Resolution_Fingerprints a ON a.FingerprintName=e.FingerprintName;

        IF @RegressionScenario='COMPONENT_WARNING'
            INSERT #Entity_Resolution_Test_Results(TestLevel,TestName,TestStatus,Detail)
            SELECT 'IMPLEMENTATION','Component warning threshold is reported without stopping the run',
                CASE WHEN EXISTS(SELECT 1 FROM #Entity_Resolution_Exceptions WHERE ExceptionType='ADDRESS_COMPONENT_SIZE_WARNING')
                      AND EXISTS(SELECT 1 FROM #Entity_Resolution_Exceptions WHERE ExceptionType='PERSON_COMPONENT_SIZE_WARNING')
                      AND EXISTS(SELECT 1 FROM #Entity_Component_Audit WHERE ResolutionStatus='RESOLVED_WITH_WARNINGS') THEN 'PASS' ELSE 'FAIL' END,
                '@MaximumComponentSizeWarning=3';
    END;
    IF EXISTS(SELECT 1 FROM #Entity_Resolution_Test_Results)
        SELECT TestLevel,TestName,TestStatus,Detail FROM #Entity_Resolution_Test_Results ORDER BY TestLevel,TestID;
    IF @RunMode='REGRESSION' AND @RegressionExpectedErrors IS NOT NULL
        THROW 51055, 'Regression scenario completed but its expected abort did not occur.', 1;
    IF EXISTS(SELECT 1 FROM #Entity_Resolution_Test_Results WHERE TestStatus='FAIL')
        THROW 51054, 'One or more regression tests failed; see #Entity_Resolution_Test_Results.', 1;

    SET @PhaseName = 'Output tables'; SET @PhaseStart = SYSDATETIME();
    IF @CollectPerformanceMetrics=1
    BEGIN
        SET @TelemetryEnd=SYSDATETIME();
        INSERT #Entity_Resolution_Stage_Performance(RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
        VALUES(@RunID,CONCAT(@TelemetryStage,'_END'),@TelemetryStart,@TelemetryEnd,(DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),NULL,'COMPLETED');
        RAISERROR('Completed stage: %s.',0,1,@TelemetryStage) WITH NOWAIT;
        SET @TelemetryStage=NULL;
    END;
    -- One row per source record, role or column, and resolved entity; join back to the inputs on SourceSystem and RecordKey.
    SELECT b.SourceSystem,b.SourceTable,b.RecordKey,b.SourceRowID,b.EntityType,b.EntityRole,b.PersonRole,b.SourceColumn,b.EntityID,
           b.DataQualityStatus,b.MatchEligibility,b.MatchReason,b.HasConflict,b.ConflictType
    INTO #ER_Output_Record_Entity
    FROM
    (
        SELECT SourceSystem,SourceTable,RecordKey,SourceRowID,EntityType,EntityRole,PersonRole,SourceColumn,EntityID,
               DataQualityStatus,MatchEligibility,MatchReason,HasConflict,ConflictType
        FROM #SrcA_Entity_Bridge
        UNION ALL
        SELECT SourceSystem,SourceTable,RecordKey,SourceRowID,EntityType,EntityRole,PersonRole,SourceColumn,EntityID,
               DataQualityStatus,MatchEligibility,MatchReason,HasConflict,ConflictType
        FROM #SrcB_Entity_Bridge
    ) b;
    -- One row per SRC_A/SRC_B record pair sharing at least one entity or eligible Person evidence.
    SELECT a.RecordKey AS SrcA_RecordKey,s.RecordKey AS SrcB_RecordKey,p.*
    INTO #ER_Output_Candidate_Pairs
    FROM #SrcA_SrcB_Candidate_Pairs p
    JOIN #Stage_Source_Record a ON a.SourceSystem='SRC_A' AND a.SourceRowID=p.SrcA_SourceRowID
    JOIN #Stage_Source_Record s ON s.SourceSystem='SRC_B' AND s.SourceRowID=p.SrcB_SourceRowID;
    SET @PhaseEnd=SYSDATETIME();
    INSERT #Entity_Resolution_Performance(PhaseName,StartTime,EndTime,ElapsedMinutes,RowsProcessed)
    VALUES(@PhaseName,@PhaseStart,@PhaseEnd,(DATEDIFF_BIG(MILLISECOND,@PhaseStart,@PhaseEnd) / 60000.0),
           (SELECT COUNT_BIG(*) FROM #ER_Output_Record_Entity)+(SELECT COUNT_BIG(*) FROM #ER_Output_Candidate_Pairs));
    PRINT 'Results: #ER_Output_Record_Entity and #ER_Output_Candidate_Pairs in this session; no permanent table was written.';

    INSERT #Entity_Resolution_Stage_Performance
    (RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
    SELECT @RunID,'EXCEPTION_COUNT_TOTAL',SYSDATETIME(),SYSDATETIME(),0,COUNT_BIG(*),'COMPLETED'
    FROM #Entity_Resolution_Exceptions
    UNION ALL
    SELECT @RunID,'EXCEPTION_COUNT_HIGH',SYSDATETIME(),SYSDATETIME(),0,COUNT_BIG(*),'COMPLETED'
    FROM #Entity_Resolution_Exceptions WHERE Severity='HIGH';
    INSERT #Entity_Resolution_Run_Status(EntityTypeOrPhase,LastConsistentState,RunStatus,StatusReason)
    VALUES('ALL','All phases completed','COMPLETED',
           CONCAT('Address: ',(SELECT COUNT_BIG(*) FROM #Entity_Component_Audit WHERE EntityType='ADDRESS'),' components; Person: ',
                  (SELECT COUNT_BIG(*) FROM #Entity_Component_Audit WHERE EntityType='PERSON'),' components.'));
    INSERT #Entity_Resolution_Stage_Performance
    (RunID,StageName,StartTime,EndTime,ElapsedMinutes,StageStatus)
    VALUES(@RunID,'RUN_STATUS_END',@GeneratedDate,SYSDATETIME(),(DATEDIFF_BIG(MILLISECOND,@GeneratedDate,SYSDATETIME()) / 60000.0),'COMPLETED'),
        (@RunID,'LAST_STATE_ALL_PHASES_COMPLETED',SYSDATETIME(),SYSDATETIME(),0,'COMPLETED');
    PRINT 'Entity resolution complete: deterministic values, Address components, Person components, bridges, and candidate evidence are available in this SSMS session.';
    SELECT * FROM #Entity_Resolution_Run_Status ORDER BY RunStatusID;
    SELECT 'SRC_A source rows' AS Metric,COUNT_BIG(*) AS Value FROM #Stage_Source_Record WHERE SourceSystem='SRC_A'
    UNION ALL SELECT 'SRC_B source rows',COUNT_BIG(*) FROM #Stage_Source_Record WHERE SourceSystem='SRC_B'
    UNION ALL SELECT 'Document entities',COUNT_BIG(*) FROM #Entities_Value WHERE EntityType='DOCUMENT'
    UNION ALL SELECT 'Telephone entities',COUNT_BIG(*) FROM #Entities_Value WHERE EntityType='TELEPHONE'
    UNION ALL SELECT 'Email entities',COUNT_BIG(*) FROM #Entities_Value WHERE EntityType='EMAIL'
    UNION ALL SELECT 'SRC_A bridge rows',COUNT_BIG(*) FROM #SrcA_Entity_Bridge
    UNION ALL SELECT 'SRC_B bridge rows',COUNT_BIG(*) FROM #SrcB_Entity_Bridge
    UNION ALL SELECT 'Address components',COUNT_BIG(*) FROM #Address_Entities
    UNION ALL SELECT 'Address components with conflicts',COUNT_BIG(*) FROM #Entity_Component_Audit WHERE EntityType='ADDRESS' AND ResolutionStatus='RESOLVED_WITH_CONFLICTS'
    UNION ALL SELECT 'Person entities',COUNT_BIG(*) FROM #Person_Entities
    UNION ALL SELECT 'Person components with conflicts',COUNT_BIG(*) FROM #Entity_Component_Audit WHERE EntityType='PERSON' AND ResolutionStatus='RESOLVED_WITH_CONFLICTS'
    UNION ALL SELECT 'Person source-row role collisions',COUNT_BIG(*) FROM #Person_SourceRow_Role_Collisions
    UNION ALL SELECT 'Person high-frequency elements',COUNT_BIG(*) FROM #Element_Frequency_Statistics WHERE ElementClassification='HIGH_FREQUENCY'
    UNION ALL SELECT 'Person quarantined compounds',COUNT_BIG(*) FROM #Person_Compound_Frequency_Statistics WHERE CompoundClassification='QUARANTINED'
    UNION ALL SELECT 'Candidate pairs',COUNT_BIG(*) FROM #SrcA_SrcB_Candidate_Pairs;
        IF @CollectPerformanceMetrics=1
        BEGIN
         SELECT 'ADDRESS' AS EntityType,COUNT_BIG(*) AS ObservationNodeCount,
             (SELECT COUNT_BIG(*) FROM #Address_Compounds_Distinct) AS DistinctCompoundCount,
             (SELECT COUNT_BIG(*) FROM #Address_Compound_Membership) AS MembershipCount,
             (SELECT COUNT_BIG(*) FROM #Address_Entities) AS ComponentCount,
             (SELECT MAX(NodeCount) FROM #Address_Entities) AS LargestComponentSize,
             (SELECT COUNT_BIG(*) FROM #Entity_Component_Audit WHERE EntityType='ADDRESS' AND ConflictCount>0) AS ComponentsWithConflicts
         FROM #Address_Nodes
         UNION ALL
         SELECT 'PERSON',COUNT_BIG(*),(SELECT COUNT_BIG(*) FROM #Person_Compounds_Distinct),
             (SELECT COUNT_BIG(*) FROM #Person_Compound_Membership),(SELECT COUNT_BIG(*) FROM #Person_Entities),
             (SELECT MAX(NodeCount) FROM #Person_Entities),
             (SELECT COUNT_BIG(*) FROM #Entity_Component_Audit WHERE EntityType='PERSON' AND ConflictCount>0)
         FROM #Person_Nodes;

         SELECT 'Entity match evidence: '+EntityType AS Metric,COUNT_BIG(*) AS RowsProcessed
         FROM #SrcA_SrcB_Entity_Matches GROUP BY EntityType
         UNION ALL SELECT 'SRC_A source rows with entity matches',COUNT_BIG(DISTINCT SrcA_SourceRowID) FROM #SrcA_SrcB_Entity_Matches
         UNION ALL SELECT 'SRC_B source rows with entity matches',COUNT_BIG(DISTINCT SrcB_SourceRowID) FROM #SrcA_SrcB_Entity_Matches
         UNION ALL SELECT 'cross-source candidate pairs',COUNT_BIG(*) FROM #SrcA_SrcB_Candidate_Pairs;

         SELECT TOP (50) r.EntityType,r.EntityID,r.BridgeRowCount AS SrcABridgeRows,s.BridgeRowCount AS SrcBBridgeRows,
             CONVERT(decimal(38,0),r.BridgeRowCount)*s.BridgeRowCount AS EstimatedCrossProductRows
         FROM #SrcA_Bridge_Counts r JOIN #SrcB_Bridge_Counts s ON s.EntityType=r.EntityType AND s.EntityID=r.EntityID
         ORDER BY CONVERT(decimal(38,0),r.BridgeRowCount)*s.BridgeRowCount DESC,r.EntityType,r.EntityID;

         SELECT TOP (20) EntityType,ComponentID,NodeCount,ConflictCount
         FROM #Entity_Component_Audit WHERE EntityType='ADDRESS'
         ORDER BY NodeCount DESC,ConflictCount DESC,ComponentID;

        ;WITH TopAddressComponents AS
        (
            SELECT TOP (20)
                ComponentID,
                NodeCount,
                ConflictCount
            FROM #Entity_Component_Audit
            WHERE EntityType='ADDRESS'
            ORDER BY NodeCount DESC,ConflictCount DESC,ComponentID
        )
        SELECT
            t.ComponentID,
            t.NodeCount,
            t.ConflictCount,

            n.AddressRole,
            n.SourceSystem,
            n.SourceRowID,
            n.RecordKey,

            -- Raw values
            n.RawStreetLine,
            n.RawStreetNumber,
            n.RawStreetText,
            n.RawUnit,
            n.RawCity,
            n.RawCounty,
            n.RawState,
            n.RawZIP,

            -- Cleansed values
            n.Element_Street_Number,
            n.Element_Street_Address,
            n.Element_Unit,
            n.Element_City,
            n.Element_County,
            n.Element_State,
            n.Element_ZIP5

        FROM TopAddressComponents t
        JOIN #Address_Components c
            ON c.ComponentID=t.ComponentID
        JOIN #Address_Nodes n
            ON n.NodeID=c.NodeID
        ORDER BY
            t.NodeCount DESC,
            t.ComponentID,
            n.AddressRole,
            n.SourceSystem,
            n.SourceRowID;

         SELECT TOP (20) EntityType,ComponentID,NodeCount,ConflictCount
         FROM #Entity_Component_Audit WHERE EntityType='PERSON'
         ORDER BY NodeCount DESC,ConflictCount DESC,ComponentID;

        ;WITH TopPersonComponents AS
        (
            SELECT TOP (20)
                ComponentID,
                NodeCount,
                ConflictCount
            FROM #Entity_Component_Audit
            WHERE EntityType='PERSON'
            ORDER BY NodeCount DESC,ConflictCount DESC,ComponentID
        )
        SELECT
            t.ComponentID,
            t.NodeCount,
            t.ConflictCount,

            n.SourceSystem,
            n.SourceRowID,
            n.RecordKey,
            n.PersonRole,

            o.ElementType,
            o.SourceColumn,
            o.RawValue,
            o.NormalizedValue,
            o.ElementClassification,
            o.MatchEligibility,
            o.MatchReason

        FROM TopPersonComponents t
        JOIN #Person_Components pc
            ON pc.ComponentID=t.ComponentID
        JOIN #Person_Nodes n
            ON n.NodeID=pc.NodeID
        LEFT JOIN #Person_Element_Observations o
            ON o.NodeID=n.NodeID

        ORDER BY
            t.NodeCount DESC,
            t.ComponentID,
            n.NodeID,
            o.ElementType;

         SELECT TOP (20) d.CompoundType,
             COUNT(DISTINCT CONCAT(m.SourceSystem,':',CONVERT(varchar(20),m.SourceRowID))) AS DistinctDocumentCount,
             COUNT_BIG(*) AS ObservedMembershipCount
         FROM #Address_Compound_Membership m JOIN #Address_Compounds_Distinct d ON d.CompoundID=m.CompoundID
         GROUP BY d.CompoundType,d.CompoundID ORDER BY COUNT_BIG(*) DESC,d.CompoundType,d.CompoundID;

        SELECT TOP (100)
            af.AddressType,
            af.DistinctDocumentCount,

            n.Element_Street_Number,
            n.Element_Street_Address,
            n.Element_Unit,
            n.Element_City,
            n.Element_State,
            n.Element_ZIP5

        FROM #Address_Frequency af
        JOIN #Address_Nodes n
            ON n.CanonicalAddressHash = af.CanonicalAddressHash

        WHERE NOT
        (
            n.Element_Street_Number IS NULL
            AND n.Element_Street_Address IS NULL
            AND n.Element_City IS NULL
            AND n.Element_State IS NULL
            AND n.Element_ZIP5 IS NULL
        )

        ORDER BY af.DistinctDocumentCount DESC;

         SELECT TOP (20) c.CompoundType,
               COUNT(DISTINCT CASE WHEN NULLIF(c.RecordKey,'') IS NOT NULL THEN CONCAT(c.SourceSystem,':',c.RecordKey) END) AS DistinctDocumentCount,
             COUNT_BIG(*) AS CandidateObservationCount,
             SUM(CONVERT(bigint,CASE WHEN c.MatchEligibility=1 THEN 1 ELSE 0 END)) AS MatchEligibleObservationCount
         FROM #Person_Compounds c JOIN #Person_Compounds_Distinct d ON d.CompoundID=c.CompoundID
         GROUP BY c.CompoundType,c.CompoundID ORDER BY COUNT_BIG(*) DESC,c.CompoundType,c.CompoundID;

         SELECT IterationType,AddressIteration,PersonIteration,StartTime,EndTime,ElapsedMilliseconds,RowsUpdated
         FROM #Entity_Resolution_Iteration_Performance
         ORDER BY IterationType,COALESCE(AddressIteration,PersonIteration);

            DECLARE @TotalRuntimeMilliseconds bigint =
                DATEDIFF_BIG(MILLISECOND,@GeneratedDate,SYSDATETIME());

            PRINT '======================================================';
            PRINT 'TOP 10 RUNTIME BOTTLENECKS';
            PRINT '======================================================';

            SELECT TOP (10)
                PhaseName,
                ElapsedMinutes,
                CONVERT(decimal(9,2),
                        100.0 * ElapsedMinutes /
                        NULLIF(@TotalRuntimeMilliseconds / 60000.0,0)
                ) AS PercentOfTotalRuntime,
                RowsProcessed,
                CAST(
                        RowsProcessed /
                        NULLIF(ElapsedMinutes * 60.0,0)
                        AS decimal(18,2)
                ) AS RowsPerSecond
            FROM #Entity_Resolution_Performance
            ORDER BY ElapsedMinutes DESC;

            PRINT '======================================================';
            PRINT 'ALL PHASE TIMINGS';
            PRINT '======================================================';

            SELECT PhaseName,
                ElapsedMinutes,
                CONVERT(decimal(9,2),
                        100.0 * ElapsedMinutes /
                        NULLIF(@TotalRuntimeMilliseconds / 60000.0,0)
                ) AS PercentOfTotalRuntime,
                RowsProcessed,
                CAST(
                        RowsProcessed /
                        NULLIF(ElapsedMinutes * 60.0,0)
                        AS decimal(18,2)
                ) AS RowsPerSecond
            FROM #Entity_Resolution_Performance
            ORDER BY ElapsedMinutes DESC;

        END;
    IF @CollectPerformanceMetrics=1
        SELECT StageName,StageStatus,StartTime,EndTime,ElapsedMinutes,RowsProcessed
        FROM #Entity_Resolution_Stage_Performance
        WHERE RunID=@RunID ORDER BY StartTime,StageName;
    IF @DiagnosticLevel>=1 SELECT ExceptionType,Severity,COUNT_BIG(*) ExceptionCount FROM #Entity_Resolution_Exceptions GROUP BY ExceptionType,Severity;
    IF @DiagnosticLevel>=1
    BEGIN
        SELECT n.SourceSystem,n.SourceRowID,n.AddressRole,n.SourceColumn,a.StreetBefore,a.UnitBefore,
            a.CityBefore,a.ZIPBefore,a.EmbeddedUnitRule,a.ExplicitUnitRule,a.CityRule,
            n.Element_Street_Address,n.Element_Unit,n.UnitNormalizationStatus,
            n.Element_City,n.Element_ZIP5,n.Element_ZIP9,f.AddressClassification,f.MatchEligibility,
            CASE WHEN n.CanonicalAddressHash IS NULL THEN
                CASE WHEN n.UnitNormalizationStatus IN ('CONFLICTING_UNIT','INVALID_UNIT') THEN n.UnitNormalizationStatus
                     ELSE 'MISSING_REQUIRED_ADDRESS_ELEMENT' END
                WHEN f.MatchEligibility=0 THEN f.AddressClassification ELSE 'ELIGIBLE' END AS AddressDecisionReason
        FROM #Address_Normalization_Audit a JOIN #Address_Nodes n ON n.NodeID=a.NodeID
        LEFT JOIN #Address_Frequency f ON f.CanonicalAddressHash=n.CanonicalAddressHash
        WHERE @DiagnosticLevel>=2;
        SELECT EntityType,ResolutionStatus,COUNT_BIG(*) AS ComponentCount,
               SUM(NodeCount) AS ObservationNodeCount,SUM(ConflictCount) AS ConflictCount
        FROM #Entity_Component_Audit WHERE EntityType='ADDRESS'
        GROUP BY EntityType,ResolutionStatus ORDER BY ResolutionStatus;
        SELECT TOP (200) SrcA_SourceRowID,SrcB_SourceRowID,SharedAddressCount,HasAddressConflict,AddressConflictTypes,MatchClassification
        FROM #SrcA_SrcB_Candidate_Pairs
        WHERE SharedAddressCount>0
        ORDER BY HasAddressConflict DESC,SharedAddressCount DESC,SrcA_SourceRowID,SrcB_SourceRowID;
         SELECT TOP (200) EntityType,DecisionScope,DecisionEffect,LeftComponentID,RightComponentID,CanonicalCompoundType,
             LeftOriginalCompoundType,RightOriginalCompoundType,LeftAddressRole,RightAddressRole,
             LeftSourceSystem,RightSourceSystem,LeftSourceRowID,RightSourceRowID,MatchReason,
             ComponentConsolidationDecision,ComponentConsolidationDecisionReason,ConflictAttribution,ConflictType,ContradictingValueCount,
             EdgeConflictTypes,DecisionConflictTypes,FinalComponentConflictTypes,AffectedObservationCount,IterationNumber
        FROM #Address_Consolidation_Decisions
        ORDER BY HasConflict DESC,ProposedConsolidationID;
        SELECT 'ADDRESS' AS EntityType,DecisionScope,DecisionEffect,ComponentConsolidationDecision,ComponentConsolidationDecisionReason,
               COUNT_BIG(*) AS DecisionRows,SUM(COALESCE(AffectedObservationCount,0)) AS AffectedObservations
        FROM #Address_Consolidation_Decisions GROUP BY DecisionScope,DecisionEffect,ComponentConsolidationDecision,ComponentConsolidationDecisionReason
        UNION ALL
        SELECT 'PERSON',DecisionScope,DecisionEffect,ComponentConsolidationDecision,ComponentConsolidationDecisionReason,
               COUNT_BIG(*),SUM(COALESCE(AffectedObservationCount,0))
        FROM #Person_Consolidation_Decisions GROUP BY DecisionScope,DecisionEffect,ComponentConsolidationDecision,ComponentConsolidationDecisionReason
        ORDER BY 1,2,3,4,5;
        SELECT TOP (200) * FROM #Entity_Component_Audit WHERE EntityType='PERSON' ORDER BY NodeCount DESC,ComponentID;
        SELECT TOP (200) x.ComponentID,e.EntityID,x.SourceSystem,x.SourceRowID,x.RecordKey,'SOURCE_ROW_ROLE_COLLISION' AS ValidationFinding
        FROM #Person_SourceRow_Role_Collisions x JOIN #Person_Entities e ON e.ComponentID=x.ComponentID
        ORDER BY x.SourceSystem,x.SourceRowID;
         SELECT TOP (200) SrcA_SourceRowID,SrcB_SourceRowID,SharedPersonCount,PersonMatchReason,HasPersonConflict,PersonConflictTypes,
             HasAddressConflict,AddressConflictTypes,HasHighFrequencyEvidence,MatchClassification
         FROM #SrcA_SrcB_Candidate_Pairs
         WHERE SharedPersonCount>0 OR HasPersonConflict=1
         ORDER BY HasPersonConflict DESC,SharedPersonCount DESC,SrcA_SourceRowID,SrcB_SourceRowID;
         SELECT TOP (200) EntityType,DecisionScope,DecisionEffect,LeftComponentID,RightComponentID,CompoundType,MatchReason,
             ComponentConsolidationDecision,ComponentConsolidationDecisionReason,ConflictAttribution,ConflictType,ContradictingValueCount,
             EdgeConflictTypes,DecisionConflictTypes,FinalComponentConflictTypes,AffectedObservationCount,IterationNumber
         FROM #Person_Consolidation_Decisions
         ORDER BY HasConflict DESC,ProposedConsolidationID;
         SELECT TOP (200) SourceSystem,SourceRowID,EntityType,EntityRole,PersonRole,EntityID,
             SourceColumn,NormalizedValueHash,DataQualityStatus,MatchEligibility,MatchReason,HasConflict,ConflictType
         FROM #SrcA_Entity_Bridge WHERE EntityType='PERSON'
         UNION ALL
         SELECT TOP (200) SourceSystem,SourceRowID,EntityType,EntityRole,PersonRole,EntityID,
             SourceColumn,NormalizedValueHash,DataQualityStatus,MatchEligibility,MatchReason,HasConflict,ConflictType
         FROM #SrcB_Entity_Bridge WHERE EntityType='PERSON';
        SELECT TOP (500) * FROM #Entity_Resolution_Exceptions ORDER BY Severity,ExceptionType,ExceptionID;
        ;WITH ComponentSizes AS
        (
            SELECT 'ADDRESS' AS EntityType,ComponentID,NodeCount FROM #Address_Entities
            UNION ALL
            SELECT 'PERSON',ComponentID,NodeCount FROM #Person_Entities
        ),
        ComponentDistribution AS
        (
            SELECT EntityType,ComponentID,NodeCount,
                   PERCENTILE_CONT(0.50) WITHIN GROUP(ORDER BY NodeCount) OVER(PARTITION BY EntityType) AS P50ComponentSize,
                   PERCENTILE_CONT(0.95) WITHIN GROUP(ORDER BY NodeCount) OVER(PARTITION BY EntityType) AS P95ComponentSize,
                   PERCENTILE_CONT(0.99) WITHIN GROUP(ORDER BY NodeCount) OVER(PARTITION BY EntityType) AS P99ComponentSize,
                   ROW_NUMBER() OVER(PARTITION BY EntityType ORDER BY NodeCount DESC,ComponentID) AS SizeRank
            FROM ComponentSizes
        )
        SELECT EntityType,MAX(NodeCount) AS LargestComponentCreated,
               AVG(CONVERT(decimal(18,4),NodeCount)) AS AverageComponentSize,
               MAX(P50ComponentSize) AS P50ComponentSize,MAX(P95ComponentSize) AS P95ComponentSize,MAX(P99ComponentSize) AS P99ComponentSize,
               SUM(CASE WHEN NodeCount>@MaximumComponentSizeWarning THEN 1 ELSE 0 END) AS ComponentsExceedingWarningThreshold,
               SUM(CASE WHEN NodeCount>@MaximumComponentSizeAbort THEN 1 ELSE 0 END) AS ComponentsExceedingAbortThreshold,
               MAX(CASE WHEN SizeRank=1 THEN ComponentID END) AS LargestComponentID
        FROM ComponentDistribution GROUP BY EntityType ORDER BY EntityType;

        ;WITH AddressFrequency AS
        (
            SELECT 'ADDRESS' AS EntityType,d.CompoundType,d.CompoundHash,
                   COUNT_BIG(*) AS ObservedMembershipCount,
                   COUNT(DISTINCT CONCAT(n.SourceSystem,':',CONVERT(varchar(20),n.SourceRowID))) AS DistinctDocumentCount,
                   COUNT(DISTINCT n.AddressRole) AS DistinctRoleCount
            FROM #Address_Compounds_Distinct d
            JOIN #Address_Compounds a ON a.CompoundType=d.CompoundType AND a.CompoundHash=d.CompoundHash AND a.CompoundValue=d.CompoundValue AND a.MatchEligibility=1
            JOIN #Address_Nodes n ON n.NodeID=a.NodeID
            GROUP BY d.CompoundType,d.CompoundHash
        ),
        PersonFrequency AS
        (
            SELECT 'PERSON' AS EntityType,CompoundType,CompoundHash,
                   DistinctSourceRowCount AS ObservedMembershipCount,DistinctDocumentCount,DistinctPersonRoleCount AS DistinctRoleCount
            FROM #Person_Compound_Frequency_Statistics
        )
        SELECT TOP (100) EntityType,CompoundType,CompoundHash,ObservedMembershipCount,DistinctDocumentCount,DistinctRoleCount
        FROM (SELECT * FROM AddressFrequency UNION ALL SELECT * FROM PersonFrequency) m
        ORDER BY DistinctDocumentCount DESC,EntityType,CompoundType;

        SELECT TOP (100)
            CompoundType,
            CompoundDisplayValue,
            DistinctDocumentCount,
            CompoundClassification,
            MatchingImpact
        FROM #Person_Compound_Frequency_Statistics
        ORDER BY DistinctDocumentCount DESC;

    END;
    IF @RunMode='REGRESSION'
    BEGIN
        SELECT StageName,StageStatus,StartTime,EndTime,ElapsedMinutes,RowsProcessed
        FROM #Entity_Resolution_Stage_Performance
        WHERE RunID=@RunID ORDER BY StartTime,StageName;
        SELECT * FROM #Entity_Resolution_Performance ORDER BY StartTime,PhaseName;
        SELECT * FROM #Entity_Resolution_Iteration_Performance ORDER BY IterationType,AddressIteration,PersonIteration;
    END;
    IF @CollectSqlStatistics=1
    BEGIN
        SET STATISTICS IO OFF;
        SET STATISTICS TIME OFF;
    END;
END TRY
BEGIN CATCH
    DECLARE @ErrorMessage nvarchar(2048)=ERROR_MESSAGE(), @ErrorNumber int=ERROR_NUMBER();
    IF @TelemetryStage IS NOT NULL AND OBJECT_ID('tempdb..#Entity_Resolution_Stage_Performance') IS NOT NULL
    BEGIN
        SET @TelemetryEnd=SYSDATETIME();
        INSERT #Entity_Resolution_Stage_Performance
        (RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
        VALUES(@RunID,CONCAT(@TelemetryStage,'_FAILED'),@TelemetryStart,@TelemetryEnd,
            (DATEDIFF_BIG(MILLISECOND,@TelemetryStart,@TelemetryEnd) / 60000.0),NULL,'FAILED');
    END;
    IF OBJECT_ID('tempdb..#Entity_Resolution_Stage_Performance') IS NOT NULL
    BEGIN
        INSERT #Entity_Resolution_Stage_Performance
        (RunID,StageName,StartTime,EndTime,ElapsedMinutes,StageStatus)
        VALUES(@RunID,'RUN_STATUS_FAILED',@GeneratedDate,SYSDATETIME(),(DATEDIFF_BIG(MILLISECOND,@GeneratedDate,SYSDATETIME()) / 60000.0),'FAILED'),
            (@RunID,CONCAT('RUN_ERROR_',@ErrorNumber),SYSDATETIME(),SYSDATETIME(),0,'FAILED');
        IF OBJECT_ID('tempdb..#Entity_Resolution_Exceptions') IS NOT NULL
            INSERT #Entity_Resolution_Stage_Performance
            (RunID,StageName,StartTime,EndTime,ElapsedMinutes,RowsProcessed,StageStatus)
            SELECT @RunID,'EXCEPTION_COUNT_TOTAL',SYSDATETIME(),SYSDATETIME(),0,COUNT_BIG(*),'COMPLETED'
            FROM #Entity_Resolution_Exceptions
            UNION ALL
            SELECT @RunID,'EXCEPTION_COUNT_HIGH',SYSDATETIME(),SYSDATETIME(),0,COUNT_BIG(*),'COMPLETED'
            FROM #Entity_Resolution_Exceptions WHERE Severity='HIGH';
    END;
    IF OBJECT_ID('tempdb..#Entity_Resolution_Stage_Performance') IS NOT NULL
        SELECT StageName,StageStatus,StartTime,EndTime,ElapsedMinutes,RowsProcessed
        FROM #Entity_Resolution_Stage_Performance
        WHERE RunID=@RunID ORDER BY StartTime,StageName;
    IF @CollectSqlStatistics=1
    BEGIN
        SET STATISTICS IO OFF;
        SET STATISTICS TIME OFF;
    END;
    -- REGRESSION abort scenarios pass only when the expected error is raised and its audit evidence exists.
    IF @RunMode='REGRESSION' AND @RegressionExpectedErrors IS NOT NULL
       AND CHARINDEX(','+CONVERT(varchar(10),@ErrorNumber)+',',','+@RegressionExpectedErrors+',')>0
    BEGIN
        DECLARE @AbortEvidence bit=0;
        IF @ErrorNumber IN (51017,51018,51039) AND OBJECT_ID('tempdb..#Address_Consolidation_Decisions') IS NOT NULL
            SELECT @AbortEvidence=CASE WHEN EXISTS(SELECT 1 FROM #Address_Consolidation_Decisions WHERE DecisionEffect='PROCESSING_STOPPED') THEN 1 ELSE 0 END;
        IF @ErrorNumber IN (51024,51025,51036) AND OBJECT_ID('tempdb..#Person_Consolidation_Decisions') IS NOT NULL
            SELECT @AbortEvidence=CASE WHEN EXISTS(SELECT 1 FROM #Person_Consolidation_Decisions WHERE DecisionEffect='PROCESSING_STOPPED') THEN 1 ELSE 0 END;
        IF @ErrorNumber IN (51051,51022,51023)
            SELECT @AbortEvidence=CASE WHEN EXISTS(SELECT 1 FROM #Entity_Resolution_Exceptions
                WHERE ExceptionType IN ('EXCESSIVE_ADDRESS_QUARANTINE','EXCESSIVE_ELEMENT_QUARANTINE','EXCESSIVE_COMPOUND_QUARANTINE')) THEN 1 ELSE 0 END;
        INSERT #Entity_Resolution_Test_Results(TestLevel,TestName,TestStatus,Detail)
        VALUES('IMPLEMENTATION',CONCAT('Scenario ',@RegressionScenario,' raises its configured abort'),
               CASE WHEN @AbortEvidence=1 THEN 'PASS' ELSE 'FAIL' END,
               CONCAT('Error ',@ErrorNumber,'; expected ',@RegressionExpectedErrors,'; audit evidence ',CASE WHEN @AbortEvidence=1 THEN 'present' ELSE 'missing' END));
        SELECT TestLevel,TestName,TestStatus,Detail FROM #Entity_Resolution_Test_Results ORDER BY TestLevel,TestID;
        IF @AbortEvidence=1
        BEGIN
            INSERT #Entity_Resolution_Run_Status(EntityTypeOrPhase,LastConsistentState,ExceptionType,RunStatus,StatusReason)
            VALUES('REGRESSION',COALESCE(@FailureState,@PhaseName),CONCAT('EXPECTED_ERROR_',@ErrorNumber),'REGRESSION_PASSED',
                   CONCAT('Scenario ',@RegressionScenario,' stopped as configured: ',@ErrorMessage));
                 INSERT #Entity_Resolution_Stage_Performance
                 (RunID,StageName,StartTime,EndTime,ElapsedMinutes,StageStatus)
                 VALUES(@RunID,'RUN_STATUS_REGRESSION_PASSED',@GeneratedDate,SYSDATETIME(),(DATEDIFF_BIG(MILLISECOND,@GeneratedDate,SYSDATETIME()) / 60000.0),'COMPLETED');
            SELECT * FROM #Entity_Resolution_Run_Status ORDER BY RunStatusID;
            PRINT CONCAT('REGRESSION scenario ',@RegressionScenario,' PASSED: expected error ',@ErrorNumber,' was raised with audit evidence.');
            RETURN;
        END;
    END;
    -- Temp tables persist after THROW; component labels hold the last state written before the failure.
    IF OBJECT_ID('tempdb..#Entity_Resolution_Run_Status') IS NOT NULL
    BEGIN
        INSERT #Entity_Resolution_Run_Status(EntityTypeOrPhase,AffectedComponentID,AffectedComponentSize,LastConsistentState,ExceptionType,RunStatus,StatusReason)
        SELECT CONCAT(CASE WHEN @PhaseName LIKE 'Address%' THEN 'ADDRESS: ' WHEN @PhaseName LIKE 'Person%' THEN 'PERSON: ' ELSE '' END,COALESCE(@PhaseName,'Startup')),
               @FailureComponentID,@FailureComponentSize,
               COALESCE(@FailureState,'Completed phase: '+(SELECT TOP (1) PhaseName FROM #Entity_Resolution_Performance ORDER BY EndTime DESC),'No phase completed'),
               COALESCE((SELECT TOP (1) ExceptionType FROM #Entity_Resolution_Exceptions WHERE Severity='HIGH' ORDER BY ExceptionID DESC),CONCAT('SQL_ERROR_',@ErrorNumber)),
               'PROCESSING_INCOMPLETE',CONCAT('Error ',@ErrorNumber,': ',@ErrorMessage);
        SELECT * FROM #Entity_Resolution_Run_Status ORDER BY RunStatusID;
    END;
    PRINT CONCAT('Entity resolution PROCESSING_INCOMPLETE. Error ',@ErrorNumber,': ',@ErrorMessage);
    THROW;
END CATCH;
