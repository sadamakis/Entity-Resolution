/*== TERMS OF USE ==================================================================================================
TERMS OF USE - PLACEHOLDER. Replace this block with text approved by the owner's legal counsel before sharing.
Entity resolution v3, release 3.3.0. Copyright (c) 2026 [OWNER]. All rights reserved.
Confidential. Provided to [RECIPIENT] under [AGREEMENT] solely to run entity resolution on the recipient's own data.
Do not redistribute, publish, or disclose this code to third parties without the owner's written permission.
Provided "as is", without warranty of any kind, express or implied. The owner is not liable for any loss or damage
arising from the use of this code or its results. The recipient is responsible for protecting the data it processes.
==================================================================================================================*/
/*
Entity resolution v3: run settings, your mapping, and the engine in one session.

Use this for your own data, after the self-test (engine alone) and the built-in example (entity-resolution-v3-run-sample.sql)
have passed and you have replaced the sample in entity-resolution-v3-mapping-template.sql with your own tables.
Run as shipped (sample still in the mapping template), it stops with error 51051 on purpose: the six sample records are
far too few for the population-share limits that real runs use. The message says which setting to change.

SSMS:          Query menu > SQLCMD Mode (must be on).
Visual Studio: SQL menu > Execution Settings > SQLCMD Mode (must be on).
Then set Folder below to the folder holding the files and execute (F5 in SSMS, Ctrl+Shift+E in Visual Studio).
Keep the quotes on the :setvar line and add none around $(Folder) in the :r lines: the quotes are part of the value.
Forward slashes work on Windows, macOS, and Linux.
Everything runs in this window's session, so the tables the settings and mapping files create are visible to the
engine. Results stay in this window's session: query #ER_Output_Candidate_Pairs and #ER_Output_Record_Entity here after
the run, or copy them to permanent tables before closing the window.
Command line (set Folder below first, because :setvar overrides sqlcmd -v):
  Windows login:  sqlcmd -S <server> -d tempdb -E -b -i entity-resolution-v3-run-all.sql
  SQL login:      sqlcmd -S <server> -d tempdb -U <login> -b -i entity-resolution-v3-run-all.sql   (prompts for the password)
*/
:setvar Folder "C:/path/to/entity-resolution-v3"
:on error exit

:r $(Folder)/entity-resolution-v3-settings.sql
GO
-- SMALL TRIAL EXTRACTS ONLY (fewer than about 100,000 records): uncomment the next line. Leave it commented for real runs.
-- UPDATE #ER_Settings SET SettingValue='0' WHERE SettingName='ApplyPopulationPercentageLimits';
GO
:r $(Folder)/entity-resolution-v3-mapping-template.sql
GO
-- The engine runs in tempdb so its working tables share one collation; the mapping above may read your own database.
USE tempdb;
GO
:r $(Folder)/entity-resolution-v3-engine.sql
GO

-- Main results (same session).
SELECT * FROM #ER_Output_Candidate_Pairs ORDER BY SrcA_RecordKey,SrcB_RecordKey;
SELECT * FROM #ER_Output_Record_Entity ORDER BY SourceSystem,RecordKey,EntityType,EntityRole;
