/*== TERMS OF USE ==================================================================================================
TERMS OF USE - PLACEHOLDER. Replace this block with text approved by the owner's legal counsel before sharing.
Entity resolution v3, release 3.3.0. Copyright (c) 2026 [OWNER]. All rights reserved.
Confidential. Provided to [RECIPIENT] under [AGREEMENT] solely to run entity resolution on the recipient's own data.
Do not redistribute, publish, or disclose this code to third parties without the owner's written permission.
Provided "as is", without warranty of any kind, express or implied. The owner is not liable for any loss or damage
arising from the use of this code or its results. The recipient is responsible for protecting the data it processes.
==================================================================================================================*/
/*
Entity resolution v3 (optional): score a volume test. Run in the same session after
entity-resolution-v3-volume-generator.sql and entity-resolution-v3-engine.sql (entity-resolution-v3-run-volume-test.sql
runs all of them). Reports run time, the slowest phases, tempdb use, result counts, and accuracy against the
generator's ground truth: SRC_A record 7000000000+p and SRC_B record 8000000000+p are the same person, and an SRC_B
record with p % 4 = 0 also carries p's partner as CO_BORROWER.
Expected on the synthetic data: recall 100% and precision 100%. Anything lower means the engine or the settings
behave differently on this server; keep the output and send it to your contact.
*/
SET NOCOUNT ON;
IF OBJECT_ID('tempdb..#ER_Output_Candidate_Pairs') IS NULL OR OBJECT_ID('tempdb..#ER_Source_Record') IS NULL
    THROW 51092, 'Volume score: run the volume generator and the engine in this session first.', 1;

-- Run time: the engine records its start-to-end time when it completes.
DECLARE @EngineMinutes decimal(10,1) = (SELECT TOP (1) CONVERT(decimal(10,1), ElapsedMinutes)
                                        FROM #Entity_Resolution_Stage_Performance WHERE StageName = 'RUN_STATUS_END');
DECLARE @RunStatus varchar(32) = (SELECT TOP (1) RunStatus FROM #Entity_Resolution_Run_Status ORDER BY RunStatusID DESC);

-- tempdb: this session's temporary tables now (close to the run's peak), and tempdb use server-wide.
DECLARE @SessionTablesGB decimal(9,2), @AllocatedGB decimal(9,1), @UsedGB decimal(9,1);
SELECT @SessionTablesGB = CONVERT(decimal(9,2), SUM(au.total_pages) * 8 / 1048576.0)
FROM tempdb.sys.objects o
CROSS APPLY (VALUES(LEFT(o.name, PATINDEX('%[_][_][_][_]%', o.name + '____') - 1))) b(BaseName)
JOIN tempdb.sys.partitions p ON p.object_id = o.object_id
JOIN tempdb.sys.allocation_units au ON au.container_id IN (p.hobt_id, p.partition_id)
WHERE o.type = 'U' AND o.name LIKE '#%' AND OBJECT_ID(N'tempdb..' + b.BaseName) = o.object_id;
DECLARE @SpaceSql nvarchar(400) = N'SELECT @a=SUM(CONVERT(bigint,size))*8/1048576.0, @u=SUM(CONVERT(bigint,FILEPROPERTY(name,''SpaceUsed'')))*8/1048576.0
  FROM sys.database_files WHERE type=0;';
EXEC tempdb.sys.sp_executesql @SpaceSql, N'@a decimal(9,1) OUTPUT, @u decimal(9,1) OUTPUT', @a=@AllocatedGB OUTPUT, @u=@UsedGB OUTPUT;

-- Accuracy against the ground truth.
DECLARE @Records bigint = (SELECT COUNT_BIG(*) FROM #ER_Source_Record);
DECLARE @ExpectedSamePerson bigint = (SELECT COUNT_BIG(*) FROM #ER_Source_Record
                                      WHERE SourceSystem = 'SRC_A' AND (CONVERT(bigint, RecordKey) - 7000000000) % 10 IN (0,1,2));
DECLARE @PersonPairs bigint, @CorrectPersonPairs bigint, @SamePersonFound bigint, @CandidatePairs bigint;
SELECT @CandidatePairs = COUNT_BIG(*),
       @PersonPairs = SUM(CASE WHEN SharedPersonCount > 0 THEN 1 ELSE 0 END),
       @CorrectPersonPairs = SUM(CASE WHEN SharedPersonCount > 0
                                       AND (a = b OR (b % 4 = 0 AND a = CASE WHEN b % 2 = 1 THEN b + 1 ELSE b - 1 END)) THEN 1 ELSE 0 END),
       @SamePersonFound = SUM(CASE WHEN SharedPersonCount > 0 AND a = b THEN 1 ELSE 0 END)
FROM (SELECT CONVERT(bigint, SrcA_RecordKey) - 7000000000 AS a, CONVERT(bigint, SrcB_RecordKey) - 8000000000 AS b, SharedPersonCount
      FROM #ER_Output_Candidate_Pairs) x;
DECLARE @Recall decimal(9,4) = 100.0 * @SamePersonFound / NULLIF(@ExpectedSamePerson, 0);
DECLARE @Precision decimal(9,4) = 100.0 * @CorrectPersonPairs / NULLIF(@PersonPairs, 0);

SELECT 'Records' AS Metric, CONVERT(varchar(40), @Records) AS Value
UNION ALL SELECT 'Run status', @RunStatus
UNION ALL SELECT 'Engine run time (minutes)', CONVERT(varchar(40), @EngineMinutes)
UNION ALL SELECT 'tempdb held by this session''s tables at the end (GB)', CONVERT(varchar(40), @SessionTablesGB)
UNION ALL SELECT 'tempdb used server-wide now / allocated (GB)', CONCAT(@UsedGB, ' / ', @AllocatedGB)
UNION ALL SELECT 'Person entities', CONVERT(varchar(40), (SELECT COUNT_BIG(*) FROM #Person_Entities))
UNION ALL SELECT 'Address entities', CONVERT(varchar(40), (SELECT COUNT_BIG(*) FROM #Address_Entities))
UNION ALL SELECT 'Candidate pairs', CONVERT(varchar(40), @CandidatePairs)
UNION ALL SELECT 'Same-person pairs found / expected', CONCAT(@SamePersonFound, ' / ', @ExpectedSamePerson)
UNION ALL SELECT 'Recall (%)', CONVERT(varchar(40), @Recall)
UNION ALL SELECT 'Person-matched pairs, correct / total', CONCAT(@CorrectPersonPairs, ' / ', @PersonPairs)
UNION ALL SELECT 'Precision (%)', CONVERT(varchar(40), @Precision);

SELECT TOP (8) PhaseName, CONVERT(decimal(10,1), ElapsedMinutes * 60) AS ElapsedSeconds, RowsProcessed
FROM #Entity_Resolution_Performance ORDER BY ElapsedMinutes DESC;

PRINT CONCAT('Volume check: ', CASE WHEN @RunStatus = 'COMPLETED' AND @Recall = 100 AND @Precision = 100 THEN 'PASS' ELSE 'FAIL' END,
    ' (', @Records, ' records; engine ', @EngineMinutes, ' min; tempdb held at the end ', @SessionTablesGB,
    ' GB; recall ', CONVERT(decimal(9,1), @Recall), '%; precision ', CONVERT(decimal(9,1), @Precision), '%).');
