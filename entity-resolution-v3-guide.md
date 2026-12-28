# Entity Resolution v3: user guide

Release 3.3.0

This package finds records that belong to the same person, address, account number, telephone or email across two data sources, **SRC_A** and **SRC_B**. It reports which records match each other and why.

Everything runs inside one SQL Server session:

- It reads only the session tables that you fill.
- It writes only session temporary tables.
- It creates no permanent objects and needs no special permissions.

## Quick start

From the zip to a first successful run in about 15 minutes, plus the time to install SQL Server. The numbered sections below give the details.

1. **Unzip** the package to a folder of your choice, for example `C:\er\entity-resolution-v3-3.3.0` (Windows) or `/Users/me/entity-resolution-v3-3.3.0` (macOS).
2. **Check the files** (optional, one minute). In that folder, run `Get-ChildItem -Recurse -File | Get-FileHash -Algorithm SHA256` (Windows PowerShell) and compare the hashes with `SHA256SUMS.txt`. On macOS or Linux, run `shasum -a 256 -c SHA256SUMS.txt`. See section 1.
3. **Install SQL Server 2016 or later** and a query tool, if you don't have them (section 2):
    - **Windows:** SQL Server 2022 Developer edition (free) and SQL Server Management Studio (SSMS). LocalDB is enough for steps 4 and 5.
    - **macOS:** Docker Desktop with Microsoft's SQL Server 2022 container image, plus VS Code with the SQL Server (mssql) extension, or `sqlcmd`. Connect with a SQL login.
4. **Self-test** (about 10 seconds). Open a new query window connected to `tempdb`, open `entity-resolution-v3-engine.sql`, and run it. Every test shows `PASS`, and the run status shows `COMPLETED`. See section 3.
5. **Built-in example** (about 10 seconds). Open `entity-resolution-v3-run-sample.sql` and set its folder line to your folder, with forward slashes and the quotes kept, for example `:setvar Folder "C:/er/entity-resolution-v3-3.3.0"`. Turn on SQLCMD Mode (SSMS: Query menu → SQLCMD Mode) and run it. The last message reads `Sample check: PASS`. See section 4.
6. **Size test** (optional). Open `extras/entity-resolution-v3-run-volume-test.sql`, set the same folder line, and keep `People 10000` for the first run. Run it in SQLCMD Mode; it ends with `Volume check: PASS` and shows run time and tempdb use. Laptops and the free Express and LocalDB editions are slower than servers. See section 9.
7. **Your own data:** replace the sample in the mapping template (section 5), review the settings (section 6), and run `entity-resolution-v3-run-all.sql` (section 6, "Run your data").

If a step fails, the message names an error number: look it up in section 10.

## 1. What you receive

| File | What it does | Do you edit it? |
|---|---|---|
| `README.txt` | Short start-here note: the Quick start steps and where to find everything. | No |
| `entity-resolution-v3-settings.sql` | Holds every setting and list (thresholds, placeholder values, exclusions). | Yes, when tuning |
| `entity-resolution-v3-mapping-template.sql` | Creates the five input tables and fills them from your data. Ships with a small synthetic example. | Yes: replace the example with your tables |
| `entity-resolution-v3-engine.sql` | The matching engine. Run on its own, it tests itself. | **No.** Run it unchanged |
| `entity-resolution-v3-run-sample.sql` | Launcher for the built-in example: settings → sample mapping → engine, then checks the result. | Set the folder path once |
| `entity-resolution-v3-run-all.sql` | Launcher for your own data: settings → your mapping → engine. | Set the folder path once |
| `extras/` (optional) | Volume test on synthetic data, for sizing your server (section 9). | Set the folder path and size |
| `entity-resolution-v3-guide.md` / `.html` / `.pdf` | This guide, in three formats. | No |
| `RELEASE-NOTES.txt` | What changed in each release, and how to upgrade. | No |
| `SHA256SUMS.txt` | Checksums of every file in the package. | No |

Every SQL file starts with a terms-of-use block (see section 13).

### Check the package (one minute)

Confirm that the files arrived complete and unchanged. Run the command in the unzipped folder and compare each hash with `SHA256SUMS.txt`:

- **Windows PowerShell:** `Get-ChildItem -Recurse -File | Get-FileHash -Algorithm SHA256`
- **macOS or Linux:** `shasum -a 256 -c SHA256SUMS.txt`, which checks every line and prints `OK` for each file.

## 2. Requirements

- **SQL Server 2016 or later, any edition** (see the editions table below).
- **A query tool:** SQL Server Management Studio (Windows), Visual Studio, or VS Code with the SQL Server (mssql) extension. For the command line, use `sqlcmd`.
- A login that can connect to `tempdb`. The engine needs no other rights.
- **Run the engine connected to `tempdb`** (the launchers do this for you). If you run it from a database whose collation differs from tempdb's, it stops at once with error 51084.
- **Free tempdb space and time** (see the sizing table below).

**SQL Server editions.** The free editions work:

| Edition | Good for | Notes |
|---|---|---|
| **Developer** (free) | Everything, including large runs | All features. Licensed for development and testing, not production. |
| **Express** (free) | Self-test, example, small trials | Limited memory and processor cores, so large runs are much slower. |
| **LocalDB** (free, Express-based) | Self-test and example on a laptop | Starts on demand. Same limits as Express. |
| Standard / Enterprise | Production runs | Use your licensed server. |

On macOS, run SQL Server in Docker (Microsoft's SQL Server 2022 container image) and connect with a SQL login.

**Sizing.** Measured on synthetic data:

| Records | Engine run time | Peak tempdb use |
|---|---|---|
| 120,000 | about 6 minutes | about 4 GB |
| 1,000,000 | about 46 minutes | about 31 GB |

Both grow roughly in proportion to the number of records. Plan on **about 31 GB of free tempdb and 45–50 minutes per million records** on a server-class machine. Laptops and Express are slower. Real data is usually messier than synthetic data, so allow extra headroom. To measure your own server, use the volume test (section 9).

## 3. Step 1: run the self-test (about 10 seconds)

Do this once on every server before you use your own data. It proves the engine works on your server.

1. Open a **new** query window connected to `tempdb`. It must not have run the settings file, because a settings file switches the engine to production mode.
2. Open `entity-resolution-v3-engine.sql` and run it (F5).
3. Check the results:
    - The test-results grid lists about 60 tests, **all `PASS`**. They include six fingerprint tests confirming that the built-in synthetic records grouped exactly as designed.
    - The run-status grid shows `COMPLETED`.

If any test shows `FAIL`, or the engine stops with error 51054, do not continue. Send the test-results grid and the Messages tab to your contact.

More self-test scenarios: to check that the safety stops work, set `RunMode` to `REGRESSION` and `RegressionScenario` to one of `COMPONENT_WARNING`, `ADDRESS_COMPONENT_ABORT`, `PERSON_COMPONENT_ABORT`, `ITERATION_LIMIT`, `EXCESSIVE_ADDRESS_QUARANTINE`, `EXCESSIVE_ELEMENT_QUARANTINE` or `EXCESSIVE_COMPOUND_QUARANTINE`. You can do this in the settings file or in a session `#ER_Settings` table. The abort scenarios pass when they stop with their expected error; the run status then shows `REGRESSION_PASSED`. Self-test mode always runs at `DiagnosticLevel` 3, because its tests check the full audit record; the shipped value of 1 applies only to your own data.

## 4. Step 2: run the built-in example (about 10 seconds)

This runs the full pipeline on six synthetic records before you map your own data.

1. Open `entity-resolution-v3-run-sample.sql` and set the `Folder` line to the folder holding the files. Keep the quotes; forward slashes work everywhere, for example `"C:/data/entity-resolution-v3"` or `"/Users/me/entity-resolution-v3"`.
2. Turn on SQLCMD mode:
    - **SSMS:** Query menu → SQLCMD Mode.
    - **Visual Studio:** SQL menu → Execution Settings → SQLCMD Mode (run with Ctrl+Shift+E).
    - **Command line:** `sqlcmd -S <server> -d tempdb -E -b -i entity-resolution-v3-run-sample.sql`. With a SQL login, use `-U <login>` instead of `-E`.
3. Run it. The last message should read **`Sample check: PASS`**, and the pairs grid shows exactly **two pairs**:
    - `7100000001` ↔ `8200000001`: linked by account number, person, address, telephone and email.
    - `7100000002` ↔ `8200000002`: the co-applicant in SRC_A is the owner in SRC_B; the units `APT 4B` and `UNIT 4B` are recognized as the same.

    Record `8200000003` appears in both sources with the same digits, but it does **not** pair: the two numbers belong to different numbering series (see `IdentifierType` below).

This launcher turns off the population-share limits, because the sample is tiny, and it needs the mapping template exactly as shipped. Once you have replaced the sample with your own tables, use `entity-resolution-v3-run-all.sql` instead.

**Without SQLCMD mode:** run the files one after another **in the same query window**: settings, then mapping, then engine. For the sample, also run `UPDATE #ER_Settings SET SettingValue='0' WHERE SettingName='ApplyPopulationPercentageLimits';` after the settings file. Each window is a separate session, and a separate window cannot see the tables the other files created.

## 5. Step 3: map your own data

Edit `entity-resolution-v3-mapping-template.sql`:

- **Section 1** creates the five input tables. **Do not change it.**
- **Section 2** holds the synthetic example tables. **Delete it.**
- **Section 3** maps the source data into the input tables. **Rewrite its `SELECT` statements** to read from your tables.

The mapping script can read from any database. Use three-part names (`YourDb.YourSchema.YourTable`), because the engine itself must run in `tempdb`.

### The five input tables

| Table | One row per | Main columns |
|---|---|---|
| `#ER_Source_Record` | record | `SourceSystem` (`SRC_A` or `SRC_B`), `SourceTable` (a label for the dataset), `RecordKey` (unique within its SourceSystem) |
| `#ER_Element_Input` | identifier, telephone or email value | `EntityType` (`DOCUMENT`, `TELEPHONE`, `EMAIL`), `EntityRole` (your label, for example `CURRENT` or `PRIOR`), `PersonRole`, `SourceColumn`, `RawValue`, `IdentifierType` |
| `#ER_Address_Input` | record × address role | `AddressRole` (`PROPERTY`, `MAILING`, `BILLING`); a full street line and/or street number + street name; unit, city, county, state, ZIP |
| `#ER_Person_Input` | record × person role | `PersonRole` (`PRIMARY`, `CO_BORROWER`); SSN, first name, last name, property ZIP, each with its source column name |
| `#ER_Person_DOB_Input` | date-of-birth candidate | `PersonRole`, `RawDOBValue` (as received), `CandidateDOB` (converted date, or NULL if it could not be converted) |

### Mapping rules

1. **Two sides.** Pairs are produced between SRC_A and SRC_B records only. People and addresses are resolved across all records. Several datasets can feed one side: `UNION ALL` them and give each its own `SourceTable` label. RecordKeys must stay unique within a side.
2. **`IdentifierType` is required for every DOCUMENT row.** It names the numbering series the value comes from (letters, digits and underscores, for example `BANK_ACCOUNT` or `APPLICATION_ID`). Identifiers match **only within the same type**:
    - SRC_A application `12345` and SRC_B account `12345` are unrelated numbers. Give them different types (`APPLICATION_ID`, `ACCOUNT_NUMBER`), and they will not match.
    - If SRC_A stores a reference to SRC_B's account number (a "prior account" column, for example), give that column SRC_B's type. Then it matches on purpose.
3. **PersonRole on telephones and emails.** Use `PRIMARY` or `CO_BORROWER` when you know whose value it is. Use `UNKNOWN` for a shared contact value: it still links the two records but never joins a person. Identifiers use `NOT_APPLICABLE`.
4. **Load raw values.** The engine trims, standardizes case, strips punctuation and rejects placeholders on its own. Do not clean the values yourself, apart from dates.
5. **Dates of birth.** Convert your source's date format and its default dates (for example `0` or `1900-01-01`) in the mapping script. When a value cannot be converted, keep it in `RawDOBValue` and leave `CandidateDOB` NULL. If one person has several different valid dates, the DOB is ambiguous: the engine reports it (`AMBIGUOUS_PERSON_DOB`) and does not use it for DOB-based matching.
6. **Nothing is silently truncated.** A value longer than its column stops the engine (error 51072); fix the mapping, not the table definition. A DOCUMENT value may be at most 52 characters.
7. **Plain characters only (this release).** Inputs are stored as `varchar`. A value with characters that `varchar` cannot hold, such as some accented or non-Latin letters, stops the engine with error 51043 instead of being altered.

Section 4 of the mapping script prints row counts for each input table and side. Check them against your sources before running the engine.

## 6. Step 4: settings

Edit `entity-resolution-v3-settings.sql`. Each row carries a note, and the most common changes are:

| When | Change |
|---|---|
| Fewer than about 100,000 records (trials, samples) | Set `ApplyPopulationPercentageLimits` to 0. Otherwise every value is a large share of a small population, so nearly everything is quarantined and the run stops with error 51051. |
| Your own office, mailroom or processing addresses appear on many records | Add `ADDRESS_STREET_EXCLUSION` rows (normalized upper case, for example `100 MAIN ST`). |
| Shared mailboxes or test domains appear in your data | Add `EMAIL_PLACEHOLDER` rows (any case). |
| Your systems use a default birth date | Add a `DOB_SENTINEL` row, or convert it to NULL in the mapping. |
| You are investigating a result and want more audit detail | Set `DiagnosticLevel` to 2 or 3. The shipped file uses 1 (summaries); higher levels also record rejected matches and sampled explanations, which take longer on large inputs. Results are the same at every level. |

**Rules:**

- Settings marked `TUNABLE ASSUMPTION` are starting points. Review them after your first production run (see section 8).
- If you delete a setting row, the engine uses its built-in default and prints a warning.
- Each list (`#ER_Value_Policy`, `#ER_Element_Frequency`, `#ER_Compound_Frequency`) **replaces** the built-in list as a whole. Every element and compound type row must be present (error 51083).
- **When you upgrade:** keep your settings file (see section 12).

### Run your data

1. Open `entity-resolution-v3-run-all.sql` and set `Folder`, as for the example.
2. For a trial extract under about 100,000 records, uncomment its `ApplyPopulationPercentageLimits` line. Leave it commented for full runs.
3. Run it in SQLCMD mode, or from the command line: `sqlcmd -S <server> -d tempdb -E -b -i entity-resolution-v3-run-all.sql`.
4. Read the results in the same window (section 8). If the run stops, the error message says why and what to change (section 10).

## 7. How matching works

| Entity | Records match when they share… | Notes |
|---|---|---|
| Document (identifier) | the same digits within the same `IdentifierType` | Values must contain only digits and must not be all zeros. Text placeholders such as `NA` and `NONE` are ignored. |
| Telephone | the same 10-digit US number (a leading `1` is removed) | Fictional (555), repeated and sequential numbers are ignored. A number shared by too many records is quarantined. |
| Email | the same address, case-insensitive | Placeholder and shared-role mailboxes are ignored. A heavily shared address is quarantined. |
| Address | the same street number, normalized street name, unit and 5-digit ZIP | Street suffixes and unit labels are standardized (`LANE` = `LN`, `APT 4B` = `UNIT 4B`). Different units at one street address stay separate. An address without a valid ZIP5 (or with `00000` or `99999`) is kept but never matched. City and state alone never match. |
| Person | a valid SSN, **or** first + last name + DOB, first + last name + email, email + DOB, or telephone + DOB | SSNs must pass US issuance rules. Email or telephone + property ZIP is reported as supporting evidence only and never links people on its own, because family members often share contact details. |

**Behaviour to know about:**

- **Matching is transitive.** If A matches B and B matches C, all three get the same entity ID.
- **Conflicts are reported, never hidden.** A person who ends up with two different valid SSNs is flagged (`VALID_SSN_CONTRADICTION`), and the link is kept for you to review.
- **Over-shared values are quarantined.** Values that appear on more records than the frequency thresholds allow can't be used for matching. They are reported instead of producing very large false groups.
- **US-only validation.** SSN, telephone and ZIP rules are US formats.

## 8. Reading the results

The two main result tables stay in your query window's session. Query them, or copy them to a permanent table, before you close the window.

**`#ER_Output_Candidate_Pairs`**: one row per SRC_A × SRC_B record pair that shares at least one entity.

| Column | Meaning |
|---|---|
| `SrcA_RecordKey`, `SrcB_RecordKey` | The two records |
| `SharedDocumentCount` … `SharedPersonCount` | How many entities of each kind they share |
| `DistinctMatchingEntityTypeCount` | How many kinds of entity agree (document, telephone, email, address, person) |
| `PersonMatchReason`, `MatchedCompoundTypes` | Why the people matched (for example `Compound_SSN`, `Compound_FN_LN_DOB`) |
| `HasConflict`, `ConflictTypes`, `HasPersonConflict`, `HasAddressConflict` | Contradicting evidence to review |
| `HasHighFrequencyEvidence` | Part of the link rests on a frequently shared value |
| `MatchClassification` | Summary label (below) |

**`MatchClassification`, from strongest to weakest:**

| Value | Meaning | Suggested handling |
|---|---|---|
| `MULTI_ENTITY_MATCH` | Two or more kinds of entity agree | Strong match |
| `MULTI_ENTITY_MATCH_WITH_CONFLICT` | Several agree, but some evidence contradicts | Review |
| `PERSON_MATCH` | Same person, nothing else shared | Usually strong |
| `PERSON_MATCH_WITH_CONFLICT` | Same person, with contradicting identity evidence | Review |
| `ADDRESS_MATCH` | Same address only | Household or property link, not necessarily the same person |
| `ADDRESS_MATCH_WITH_CONFLICT` | Same address, with contradicting address evidence | Review |
| `DOCUMENT_MATCH` | Same identifier only | Depends on what the identifier is |
| `CONTACT_MATCH` | Same telephone or email only | Weak on its own |
| `PERSON_EVIDENCE_ONLY` | Only supporting evidence (for example email + ZIP) | Weak; review |

**`#ER_Output_Record_Entity`** has one row per record, role or column, and resolved entity:

- `EntityType` and `EntityID` identify the entity. Records with the same `EntityType` + `EntityID` belong to the same entity.
- `MatchEligibility` and `MatchReason` explain why a value was or wasn't used.
- `HasConflict` and `ConflictType` flag contradicting evidence.

Join it back to your data on `SourceSystem` + `RecordKey`.

**Entity ID numbers are numbered within each run**, so any change to the inputs can renumber them. Use them within a run only; to compare runs, compare which records group together.

The engine also leaves audit tables in the session. The most useful are:

| Table | What it shows |
|---|---|
| `#Entity_Resolution_Run_Status` | Final status |
| `#Entity_Resolution_Exceptions` | Warnings and quarantines, with severity |
| `#Entity_Component_Audit` | Size and status of each person and address group |
| `#Entity_Resolution_Performance` | Phase timings |

### Before you rely on the results (first production run)

1. Check `#Entity_Resolution_Exceptions` for `HIGH` severity rows and for warnings.
2. Look at the largest groups in `#Entity_Component_Audit`. A group with hundreds of records usually means one shared value (an office address, a shared phone line) is connecting unrelated people. Exclude that value in the settings file and run again.
3. Review a sample of each `MatchClassification` and decide which classes you accept automatically.

## 9. Optional: volume test (size your server)

The `extras/` folder runs the engine on invented people, with no real data. It reports run time, tempdb use, and accuracy against the known answer.

| File | What it does |
|---|---|
| `extras/entity-resolution-v3-run-volume-test.sql` | Launcher: settings → generator → engine → score, in one session |
| `extras/entity-resolution-v3-volume-generator.sql` | Fills the five input tables with synthetic people, in place of the mapping script. It prints the estimated tempdb need and the space tempdb has now. |
| `extras/entity-resolution-v3-volume-score.sql` | Reports run time, the slowest phases, tempdb use, and recall and precision |

1. In the launcher, set `Folder` (the main folder, not `extras/`) and `People`. Records are about 1.2 × People.
2. Start small: `People` 10000 gives about 12,000 records and takes a minute or two. Then increase toward your real volume.
3. Run it in SQLCMD mode. The last message reads `Volume check: PASS (… records; engine … min; tempdb held at the end … GB; recall 100.0%; precision 100.0%)`.

**Reading the numbers:**

- "tempdb held at the end" is close to the run's peak; measured peaks were about 3% higher.
- Recall and precision should both be 100% on this synthetic data. Anything lower means something behaves differently on your server: keep the output and send it to your contact.

## 10. Messages and errors

**Warnings** print as `WARNING …` in the Messages tab and are saved in `#Entity_Resolution_Exceptions`. The run continues.

| Warning | Meaning |
|---|---|
| `SETTINGS_VERSION_MISMATCH` | Your settings file is from a different release. Compare it with the current one. |
| `SETTING_DEFAULT_USED` | A setting is missing from your settings file, so the built-in default was used. |
| `DEFAULT_POLICY_ROWS_MISSING` | Your value-policy list dropped built-in placeholder or exclusion rows. |

SQL Server prints "Warning: Null value is eliminated by an aggregate or other SET operation" several times during a run. This is expected: aggregates skip NULLs by design, and results are not affected. The engine says so once at startup.

**Errors** stop the run. The Messages tab shows `PROCESSING_INCOMPLETE` with the error number, and the run-status grid shows how far processing got.

| Error | Cause | What to do |
|---|---|---|
| 51084 | The current database's collation differs from tempdb's | Run the engine connected to `tempdb` |
| 51037 | Input tables are missing or have the wrong columns | Run the mapping script in the same window first; check `#Schema_Discovery` |
| 51071 / 51072 / 51043 | A required value is blank / a value is too long / a character can't be stored | Fix the mapping for the named table |
| 51005 | Duplicate `RecordKey` within one SourceSystem | Make keys unique (for example, prefix them with the dataset) |
| 51070 / 51074 / 51077 / 51078 | Invalid SourceSystem, EntityType, PersonRole or AddressRole | Use the listed values |
| 51073 | An input row points to a record that is not in `#ER_Source_Record` | Add the record or drop the row |
| 51075 / 51076 | A DOCUMENT row has no `IdentifierType`, or its value is longer than 52 characters | Fix the mapping |
| 51079 / 51080 | More than one person row per record and role, or more than one address row per record and role | Deduplicate in the mapping |
| 51047 | One side has no records | Each side needs at least one record |
| 51051 / 51022 / 51023 | Too many addresses, values or person compounds were quarantined | The message gives the rate, the limit and what to change. On inputs under about 100,000 records it tells you to set `ApplyPopulationPercentageLimits` to 0. Otherwise review the quarantined values it points to, then exclude them or adjust the frequency thresholds. |
| 51018 / 51025 / 51039 / 51036 | A group grew beyond `MaximumComponentSizeAbort` | Usually one over-shared value; find it in the consolidation audit and exclude it |
| 51017 / 51024 | Grouping did not finish within `MaximumIterations` | Raise `MaximumIterations`, or look for an over-shared value |
| 51016 / 51019 / 51026 / 51027 | Too many candidate combinations (`MaximumCandidateEvidenceRows`) | Exclude over-shared values first; raise the limit only if tempdb allows |
| 51045 | Primary and co-borrower on one record resolved to the same person, and `AbortOnSourceRowRoleCollision` is 1 | See `#Person_SourceRow_Role_Collisions` |
| 51081 / 51082 / 51083 / 51055 | Unknown setting name, wrong value type, missing frequency row, or invalid thresholds | Compare your settings file with the shipped one |
| 51052 / 51053 | Unknown `RunMode` or `RegressionScenario` | Use the listed values |
| 51054 | A self-test failed | See section 3 |
| 51090 | The sample launcher did not get its two expected pairs | Use the mapping template exactly as shipped for the sample. If it is unchanged, send the output to your contact. |
| 51091 / 51092 | Volume test: `People` outside 1,000–50,000,000, or the scorer ran before the generator and engine | Fix `People`, or run the whole volume launcher |
| Any other 510xx | An internal consistency check failed | Send the Messages tab and run-status grid to your contact |

## 11. Privacy

- The engine stores your values only in session temporary tables, which are dropped when the query window closes. It writes nothing permanent.
- The two result tables show record keys, entity IDs and reasons, not SSNs, names or dates of birth.
- The working and audit tables in the session, such as `#Entities_Value`, do hold normalized identifiers, telephones and emails. Protect the session the same way you protect the input data.
- If you copy results to permanent tables or share them, apply your own data-protection rules first.

## 12. Upgrading to a new release

1. Read `RELEASE-NOTES.txt` in the new package. It lists what changed and any steps for that release.
2. Check the new package's checksums (section 1).
3. Replace the engine, the launchers and `extras/` with the new files.
4. **Keep your settings file and your mapping script.** Compare your settings file with the new release's and copy across any new rows; change the release number in its `#ER_Settings_Info` row to the new one. Until you do, the engine warns `SETTINGS_VERSION_MISMATCH` and still runs.
5. Run the self-test (section 3) on each server, then your data.

## 13. Terms of use

<!-- TERMS:BEGIN -->
```text
TERMS OF USE - PLACEHOLDER. Replace this block with text approved by the owner's legal counsel before sharing.
Entity resolution v3, release 3.3.0. Copyright (c) 2026 [OWNER]. All rights reserved.
Confidential. Provided to [RECIPIENT] under [AGREEMENT] solely to run entity resolution on the recipient's own data.
Do not redistribute, publish, or disclose this code to third parties without the owner's written permission.
Provided "as is", without warranty of any kind, express or implied. The owner is not liable for any loss or damage
arising from the use of this code or its results. The recipient is responsible for protecting the data it processes.
```
<!-- TERMS:END -->
