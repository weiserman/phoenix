# Evaluation of the original and comparison with ABAP-PRC

Reviewed on 2026-12-15: [legonmarian/abap-btp-phoenix-framework](https://github.com/legonmarian/abap-btp-phoenix-framework), commit `00f6d79`. Compared with [ABAP-PRC](https://github.com/brandeis-consulting/abap-prc) v0.2.0 as installed on an S/4HANA 2025 system.

## Verdict

The idea is good: one class to inherit from, one method to write, and any job gets a retry. The code is short and well commented. The original was not ready for productive use, for two main reasons: it could save half-finished work of a failed attempt, and it logged to an application log object that the repository does not contain. This version keeps the idea and the names of the main objects and corrects both.

## Findings and changes

| # | Severity | Original | This version |
|---|---|---|---|
| 1 | High | No rollback after a failed attempt. `WAIT` and the end of the job trigger a database commit, so partial changes were saved | Rollback directly after the error |
| 2 | High | Log object `ZLOG_PHOENIX` is not in the repository | Delivered |
| 3 | High | An error while logging ended the job, without a retry | Logging never changes the result |
| 4 | High | RAP changes were lost unless the job committed them itself, and the interface did not say so | The framework commits. A failed commit counts as a failed attempt |
| 5 | High | A negative `RETRY_COUNT` meant zero attempts: the job finished successfully without running | At least one attempt |
| 6 | Medium | Every error was repeated, also programming errors | `is_retryable`, with a default for four programming errors |
| 7 | Medium | The log was saved in the transaction of the job. A rollback would have deleted it | Second database connection |
| 8 | Medium | No notification when the job finally failed, only for failed attempts in between | Hooks `on_attempt_failed` and `on_final_failure` |
| 9 | Medium | The notification was an empty dummy for a specific Teams channel in a private method that no job could redefine | Removed, the job decides in the hooks |
| 10 | Medium | No unit tests | 15 unit tests |
| 11 | Medium | Only the text of the top exception was logged, and the job log showed a generic text | The whole `previous` chain with source position; the job message names class, attempts and error |
| 12 | Low | A console run (F9) wrote no log at all and waited the full time | Log in the console, waits at most 1 second |
| 13 | Low | `process` was empty in the base class, so a forgotten redefinition looked like a success | Abstract method |
| 14 | Low | The log named the default waiting time, not the calculated one | Corrected |
| 15 | Low | The loop relied on `sy-index` | Own counter |
| 16 | Low | Generic names such as `ZCL_JOB_LOGGER` in a package `ZLOGGER` can collide with existing objects | One package, all names contain `PHOENIX` |

### What was taken from ABAP-PRC

| Lesson | Finding |
|---|---|
| `COMMIT ENTITIES` alone does not commit SQL or update function modules | 1, 4 |
| A failed save is an expected result, not an exception to the rule | 4 |
| Log through a second database connection, and never let the log fail the work | 3, 7 |
| Keep the `previous` chain of an exception | 11 |
| Separate expected from unexpected errors | 6 |

## Migration from the original

| Original | Now |
|---|---|
| `get_next_delay( retry_count )` | `get_next_delay( attempt )`, same meaning. The old name hid the attribute `retry_count` |
| `CATCH cx_bali_runtime` around `log_*` | Remove it, the exception is no longer raised |
| `logger->add_text_to_app_log( free_text = … )` | `logger->add_text( text = … )` |
| `ZIF_JOB_LOGGER`, `ZCL_JOB_LOGGER` | `ZIF_PHOENIX_LOGGER` |
| `ZIF_PHOENIX=>TT_JOB_PARAMS_RANGE` | Removed, it was not used. Declare `TYPE RANGE OF` in the job |
| Job commits by itself | Still possible, but no longer necessary |

## Phoenix or ABAP-PRC?

They solve different problems. Phoenix repeats a **job**. ABAP-PRC processes **business objects** through steps and keeps the state of each one.

| | Phoenix | ABAP-PRC |
|---|---|---|
| Repeats | The whole job | The failed step of one object |
| State | In memory | In database tables |
| Survives a short dump or a restart | No | Yes |
| Waiting | Inside the job, occupies a work process | Between two runs of the retry job, occupies nothing |
| Monitoring | *Application Jobs* app, one log per attempt | Own Fiori apps for runs, objects and messages |
| Manual restart after a correction | Start the job again | Resume the object at the failed step |
| Effort for the first job | One class | Process class, handler per step, installation of the framework |
| Footprint | 14 objects, no table | A complete framework with tables, services and apps |

**Use Phoenix** if the job is one unit of work, takes minutes, and a short wait is likely to help. Examples: fetch exchange rates from a service, send a file, refresh a cache, start a replication.

**Use ABAP-PRC** if you process many objects, if one failure must not stop or repeat the others, if there are several steps with their own commit, or if a business user must see and resume failed objects. Examples: create orders from an interface, mass changes, multi-step posting.

Both fit together: a Phoenix job can fetch the data and create the processed objects for ABAP-PRC. Do not retry in both layers for the same error.

## Test status

Checked on SAP_BASIS 816, language version ABAP for Cloud Development:

| Check | Result |
|---|---|
| Activation and syntax check | No errors |
| Unit tests | 15 of 15 passed |
| ATC | Not run |
| Scheduled demo job, 1 failing attempt | Finished. Attempt 1 failed, attempt 2 succeeded 10 seconds later, one log per attempt |
| Scheduled demo job, 5 failing attempts | Failed after 3 attempts, as expected, with waiting times of 10 and 20 seconds. The job log shows message 001 of `ZPHOENIX` |
| Commit and rollback of business data in a scheduled job | Passed, see [below](#commit-and-rollback-test) |
| abapGit pull over the existing objects | Passed with abapGit 1.134.0. No differences afterwards, ABAP for Cloud Development kept, unit tests passed |
| abapGit pull into an empty package | Passed with abapGit 1.134.0. All objects were removed first, then installed in one pull. Unit tests and the scheduled demo job passed afterwards |

### Commit and rollback test

A temporary job, not part of this repository, changed a test material through the released business object `I_ProductTP_2` and inserted a row into a custom table with ABAP SQL. It ran as a scheduled job with two attempts. The database was checked after each run:

| Case | Job status | Saved in the database |
|---|---|---|
| Attempt 1 fails after its changes, attempt 2 succeeds | Finished | Material and row of attempt 2 only |
| Attempt 1 fails in the commit (material group does not exist), attempt 2 succeeds | Finished | Change and row of attempt 2 only. The log of attempt 1 shows the message of the business object |
| Both attempts fail after their changes | Failed | Nothing |

The change documents of the material contain one entry per successful attempt and none for the failed ones. A terminated update task was not tested.

## Not done

- Waiting outside the work process: see [limits](architecture.md#limits)
- A lock against two parallel runs of the same job
- Translatable texts in the attempt log
