/*== TERMS OF USE ==================================================================================================
TERMS OF USE - PLACEHOLDER. Replace this block with text approved by the owner's legal counsel before sharing.
Entity resolution v3, release 3.3.0. Copyright (c) 2026 [OWNER]. All rights reserved.
Confidential. Provided to [RECIPIENT] under [AGREEMENT] solely to run entity resolution on the recipient's own data.
Do not redistribute, publish, or disclose this code to third parties without the owner's written permission.
Provided "as is", without warranty of any kind, express or implied. The owner is not liable for any loss or damage
arising from the use of this code or its results. The recipient is responsible for protecting the data it processes.
==================================================================================================================*/
/*
Entity resolution v3 (optional): volume test on synthetic data. Runs settings, the synthetic generator (instead of the
mapping script), the engine, and the scorer in one session, then prints "Volume check: PASS" with run time, tempdb use,
recall, and precision. Use it to size a server before running real data; no real data is read.

Size guide (measured): about 31 GB of tempdb and 45-50 minutes per 1,000,000 records; records = about 1.2 x People.
Start small (People 10000, about 12,000 records, a minute or two), then increase.

SSMS:          Query menu > SQLCMD Mode (must be on).
Visual Studio: SQL menu > Execution Settings > SQLCMD Mode (must be on).
Set Folder to the folder holding the main files (this file and the other volume files are in its extras subfolder)
and People below, then execute (F5 in SSMS, Ctrl+Shift+E in Visual Studio).
Command line (set Folder and People below first, because :setvar overrides sqlcmd -v):
  sqlcmd -S <server> -d tempdb -E -b -i entity-resolution-v3-run-volume-test.sql
*/
:setvar Folder "C:/path/to/entity-resolution-v3"
:setvar People 10000
:on error exit

:r $(Folder)/entity-resolution-v3-settings.sql
GO
DROP TABLE IF EXISTS #ER_Volume_Size;
CREATE TABLE #ER_Volume_Size(People int NOT NULL);
INSERT #ER_Volume_Size(People) VALUES($(People));
GO
:r $(Folder)/extras/entity-resolution-v3-volume-generator.sql
GO
USE tempdb;
GO
:r $(Folder)/entity-resolution-v3-engine.sql
GO
:r $(Folder)/extras/entity-resolution-v3-volume-score.sql
GO
