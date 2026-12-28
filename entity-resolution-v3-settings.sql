/*== TERMS OF USE ==================================================================================================
TERMS OF USE - PLACEHOLDER. Replace this block with text approved by the owner's legal counsel before sharing.
Entity resolution v3, release 3.3.0. Copyright (c) 2026 [OWNER]. All rights reserved.
Confidential. Provided to [RECIPIENT] under [AGREEMENT] solely to run entity resolution on the recipient's own data.
Do not redistribute, publish, or disclose this code to third parties without the owner's written permission.
Provided "as is", without warranty of any kind, express or implied. The owner is not liable for any loss or damage
arising from the use of this code or its results. The recipient is responsible for protecting the data it processes.
==================================================================================================================*/
/*
Entity resolution v3: settings (release 3.3.0).

Run this file in the same session (query window) as entity-resolution-v3-engine.sql, before the engine (before or after
the mapping script); the launchers entity-resolution-v3-run-sample.sql and entity-resolution-v3-run-all.sql do this.
It loads session tables that override the engine's built-in defaults:
  #ER_Settings            one row per setting. Delete a row to keep the engine default for that setting.
  #ER_Value_Policy        placeholder, sentinel, and exclusion lists. Replaces the whole default list.
  #ER_Element_Frequency   element frequency thresholds. Replaces the whole list; every ElementType row is required.
  #ER_Compound_Frequency  Person compound frequency thresholds. Replaces the whole list; every CompoundType row is required.
  #ER_Settings_Info       the release this settings file matches. When upgrading, change it only after copying in the
                          new release's new rows (see below).
The values below are the engine defaults, except two that suit real runs: RunMode is PRODUCTION and DiagnosticLevel is
1 (summaries) here, while the engine alone defaults to REGRESSION and 3. Set DiagnosticLevel to 2 or 3 when you
investigate a result: higher levels also record rejected matches and sample explanations, which take longer on large
inputs. Results are the same at every level.

When upgrading the engine, keep this file: compare it with the new release's settings file, copy over any new rows,
then set the #ER_Settings_Info release to the new one. RELEASE-NOTES.txt lists what changed in each release.
The engine warns (startup messages and #Entity_Resolution_Exceptions) when this file's release differs from the
engine's, when a setting is missing from #ER_Settings, or when a default value-policy row is missing.

RUN CONTROL settings also apply in REGRESSION (RunMode, RegressionScenario, DiagnosticLevel, CollectPerformanceMetrics,
CollectSqlStatistics), except that REGRESSION always runs at DiagnosticLevel 3 because its tests check the full audit
ledger. Every other setting and all three lists apply to PRODUCTION only, so REGRESSION always tests the built-in defaults.

Common changes:
  - Running the built-in sample or a small trial extract (fewer than about 100,000 records): set
    ApplyPopulationPercentageLimits to 0 (entity-resolution-v3-run-sample.sql does this for the sample).
  - Your own office, mailroom, or processing addresses: add ADDRESS_STREET_EXCLUSION rows in normalized upper case.
  - Shared role mailboxes or test domains in your data: add EMAIL_PLACEHOLDER rows (any case; the engine lowercases them).
  - Self-test: set RunMode to REGRESSION.
The engine validates names, data types, and thresholds (errors 51055, 51081-51083). Run the engine connected to tempdb
(or a database with tempdb's collation); otherwise it stops with error 51084.
*/
SET NOCOUNT ON;

DROP TABLE IF EXISTS #ER_Settings;
DROP TABLE IF EXISTS #ER_Value_Policy;
DROP TABLE IF EXISTS #ER_Element_Frequency;
DROP TABLE IF EXISTS #ER_Compound_Frequency;
DROP TABLE IF EXISTS #ER_Settings_Info;

CREATE TABLE #ER_Settings_Info(SettingsFileVersion varchar(16) NOT NULL);
INSERT #ER_Settings_Info(SettingsFileVersion) VALUES('3.3.0');

CREATE TABLE #ER_Settings
(
    SettingName varchar(64) NOT NULL PRIMARY KEY,
    DataType varchar(16) NOT NULL,
    SettingValue varchar(64) NULL,
    Classification varchar(32) NOT NULL,
    Note varchar(400) NULL
);
INSERT #ER_Settings(SettingName,DataType,SettingValue,Classification,Note) VALUES
('DiagnosticLevel','tinyint','1','RUN CONTROL','0 essential, 1 summaries, 2 memberships/decisions, 3 sampled explanations.'),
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
('RunMode','varchar(16)','PRODUCTION','RUN CONTROL','REGRESSION runs built-in synthetic fixtures and tests; PRODUCTION reads the #ER_* input tables filled by the mapping script in this session.'),
('RegressionScenario','varchar(40)','CORE','RUN CONTROL','REGRESSION only. CORE | COMPONENT_WARNING | ADDRESS_COMPONENT_ABORT | PERSON_COMPONENT_ABORT | ITERATION_LIMIT | EXCESSIVE_ADDRESS_QUARANTINE | EXCESSIVE_ELEMENT_QUARANTINE | EXCESSIVE_COMPOUND_QUARANTINE.');

CREATE TABLE #ER_Value_Policy
(
    PolicyDomain varchar(32) NOT NULL,
    MatchType varchar(8) NOT NULL CHECK (MatchType IN ('EXACT','LIKE')),
    PolicyValue varchar(128) NOT NULL,
    Classification varchar(32) NOT NULL CHECK (Classification IN ('BUSINESS POLICY DEFAULT','TUNABLE ASSUMPTION')),
    PolicyNote varchar(200) NULL,
    PRIMARY KEY(PolicyDomain,MatchType,PolicyValue)
);
INSERT #ER_Value_Policy(PolicyDomain,MatchType,PolicyValue,Classification,PolicyNote) VALUES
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

CREATE TABLE #ER_Element_Frequency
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
INSERT #ER_Element_Frequency VALUES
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

CREATE TABLE #ER_Compound_Frequency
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
INSERT #ER_Compound_Frequency VALUES
('Compound_FN_LN_DOB', 100, 1000, 0.1000, 1.0000, 1, 1, 1, 1),
('Compound_FN_LN_Email', 100, 1000, 0.1000, 1.0000, 1, 1, 1, 1),
('Compound_Email_DOB', 100, 1000, 0.1000, 1.0000, 1, 1, 1, 1),
('Compound_Tel_DOB', 100, 1000, 0.1000, 1.0000, 1, 1, 1, 1),
-- BUSINESS POLICY DEFAULT: Email or Telephone + property ZIP stays evidence only (AutonomousPersonMatchEnabled=0); it cannot
-- create or consolidate a Person because spouses, families, and trusts share contact details.
('Compound_Email_PrZIP', 100, 1000, 0.1000, 1.0000, 1, 1, 1, 0),
('Compound_Tel_PrZIP', 100, 1000, 0.1000, 1.0000, 1, 1, 1, 0);

SELECT 'Settings' AS SessionTable,COUNT_BIG(*) AS SessionRows FROM #ER_Settings
UNION ALL SELECT 'Value policy',COUNT_BIG(*) FROM #ER_Value_Policy
UNION ALL SELECT 'Element frequency',COUNT_BIG(*) FROM #ER_Element_Frequency
UNION ALL SELECT 'Compound frequency',COUNT_BIG(*) FROM #ER_Compound_Frequency;
DECLARE @LoadedRunMode varchar(64) = (SELECT SettingValue FROM #ER_Settings WHERE SettingName='RunMode');
PRINT CONCAT('Settings loaded; RunMode=',@LoadedRunMode,'. Next: run the mapping script (if not yet run) and the engine in this session.');
