/*== TERMS OF USE ==================================================================================================
TERMS OF USE - PLACEHOLDER. Replace this block with text approved by the owner's legal counsel before sharing.
Entity resolution v3, release 3.3.0. Copyright (c) 2026 [OWNER]. All rights reserved.
Confidential. Provided to [RECIPIENT] under [AGREEMENT] solely to run entity resolution on the recipient's own data.
Do not redistribute, publish, or disclose this code to third parties without the owner's written permission.
Provided "as is", without warranty of any kind, express or implied. The owner is not liable for any loss or damage
arising from the use of this code or its results. The recipient is responsible for protecting the data it processes.
==================================================================================================================*/
/*
Entity resolution v3: run the built-in example (settings, sample mapping, engine) in one session and check it.

Use this first, before mapping your own data. It needs the mapping template exactly as shipped (its built-in sample
tables); once you replace the sample with your own tables, use entity-resolution-v3-run-all.sql instead.

SSMS:          Query menu > SQLCMD Mode (must be on).
Visual Studio: SQL menu > Execution Settings > SQLCMD Mode (must be on).
Then set Folder below to the folder holding the files and execute (F5 in SSMS, Ctrl+Shift+E in Visual Studio).
Keep the quotes on the :setvar line and add none around $(Folder) in the :r lines: the quotes are part of the value.
Forward slashes work on Windows, macOS, and Linux.
Command line (set Folder below first, because :setvar overrides sqlcmd -v):
  Windows login:  sqlcmd -S <server> -d tempdb -E -b -i entity-resolution-v3-run-sample.sql
  SQL login:      sqlcmd -S <server> -d tempdb -U <login> -b -i entity-resolution-v3-run-sample.sql   (prompts for the password)

Expected: the last message reads "Sample check: PASS", and the first grid after the engine shows two pairs:
7100000001/8200000001 and 7100000002/8200000002.
*/
:setvar Folder "C:/path/to/entity-resolution-v3"
:on error exit

:r $(Folder)/entity-resolution-v3-settings.sql
GO
-- The sample has six records; population-share limits assume large inputs, so they are switched off for it.
UPDATE #ER_Settings SET SettingValue='0' WHERE SettingName='ApplyPopulationPercentageLimits';
GO
:r $(Folder)/entity-resolution-v3-mapping-template.sql
GO
-- The engine runs in tempdb so its working tables share one collation.
USE tempdb;
GO
:r $(Folder)/entity-resolution-v3-engine.sql
GO

-- Sample check: exactly the two designed pairs, and the same digits under different identifier types do not pair.
DECLARE @PairCount int=(SELECT COUNT(*) FROM #ER_Output_Candidate_Pairs);
DECLARE @SampleOK bit=CASE WHEN @PairCount=2
    AND EXISTS(SELECT 1 FROM #ER_Output_Candidate_Pairs WHERE SrcA_RecordKey='7100000001' AND SrcB_RecordKey='8200000001')
    AND EXISTS(SELECT 1 FROM #ER_Output_Candidate_Pairs WHERE SrcA_RecordKey='7100000002' AND SrcB_RecordKey='8200000002')
    THEN 1 ELSE 0 END;
SELECT SrcA_RecordKey,SrcB_RecordKey,MatchClassification,SharedDocumentCount,SharedTelephoneCount,SharedEmailCount,
       SharedAddressCount,SharedPersonCount,PersonMatchReason
FROM #ER_Output_Candidate_Pairs ORDER BY SrcA_RecordKey,SrcB_RecordKey;
SELECT * FROM #ER_Output_Record_Entity ORDER BY SourceSystem,RecordKey,EntityType,EntityRole;
PRINT CONCAT('Sample check: ',CASE WHEN @SampleOK=1 THEN 'PASS' ELSE 'FAIL' END,' (',@PairCount,
    ' candidate pairs; expected 2: 7100000001/8200000001 and 7100000002/8200000002).',
    CASE WHEN @SampleOK=0 THEN ' If you edited the mapping template, this launcher no longer runs the sample.' ELSE '' END);
IF @SampleOK=0
    THROW 51090, 'Sample check failed: the built-in sample did not produce its two designed pairs.', 1;
