Entity resolution v3, release 3.3.0: start here
==================================================

This package finds records that belong to the same person, address, account number, telephone, or email across two
data sources and reports why they match. It runs in one SQL Server session (2016 or later), reads only the tables you
fill, and writes only session temporary tables.

Full instructions: entity-resolution-v3-guide.pdf (also .html and .md). The steps below are its Quick start section.

QUICK START
1. Unzip to a folder of your choice, for example C:\er\entity-resolution-v3-3.3.0 (Windows)
   or /Users/me/entity-resolution-v3-3.3.0 (macOS).
2. Check the files (optional). In that folder:
     Windows PowerShell:  Get-ChildItem -Recurse -File | Get-FileHash -Algorithm SHA256   (compare with SHA256SUMS.txt)
     macOS or Linux:      shasum -a 256 -c SHA256SUMS.txt
3. Install SQL Server 2016 or later and a query tool, if needed (guide section 2):
     Windows: SQL Server 2022 Developer edition (free) and SQL Server Management Studio (SSMS);
              LocalDB is enough for steps 4 and 5.
     macOS:   Docker Desktop with Microsoft's SQL Server 2022 container image, plus VS Code with the SQL Server (mssql)
              extension, or sqlcmd. Connect with a SQL login.
4. Self-test (about 10 seconds): in a new query window connected to tempdb, open and run
   entity-resolution-v3-engine.sql. Every test shows PASS and the run status shows COMPLETED.
5. Built-in example (about 10 seconds): in entity-resolution-v3-run-sample.sql set the folder line, keeping the quotes
   and using forward slashes, for example
     :setvar Folder "C:/er/entity-resolution-v3-3.3.0"
   turn on SQLCMD Mode (SSMS: Query menu > SQLCMD Mode), and run it. The last message reads "Sample check: PASS".
6. Size test (optional): in extras/entity-resolution-v3-run-volume-test.sql set the same folder line, keep People 10000
   for the first run, and run it in SQLCMD Mode. It ends with "Volume check: PASS" and shows run time and tempdb use.
7. Your own data: replace the sample in entity-resolution-v3-mapping-template.sql (guide section 5), review
   entity-resolution-v3-settings.sql (section 6), and run entity-resolution-v3-run-all.sql.

If a step fails, the message names an error number; guide section 10 explains each one.

WHAT IS IN THE PACKAGE
  README.txt                                  this note
  entity-resolution-v3-guide.pdf/.html/.md    the guide
  entity-resolution-v3-engine.sql             the engine (run unchanged; alone it runs the self-test)
  entity-resolution-v3-settings.sql           every setting and list
  entity-resolution-v3-mapping-template.sql   fills the five input tables; ships with a synthetic sample
  entity-resolution-v3-run-sample.sql         launcher for the built-in example
  entity-resolution-v3-run-all.sql            launcher for your own data
  extras/                                     optional volume test on synthetic data
  RELEASE-NOTES.txt                           what changed in each release, and how to upgrade
  SHA256SUMS.txt                              checksums of every file

Terms of use: see the block at the top of every SQL file and section 13 of the guide.
