# Operations guide

How to install Phoenix, monitor its jobs and find out why one failed.

## Installation

You need SAP S/4HANA 2025 (SAP_BASIS 816) and [abapGit](https://abapgit.org). Phoenix uses released APIs only.

1. Create a package with the language version ABAP for Cloud Development, for example `ZPHOENIX`. On S/4HANA, a package below `ZLOCAL` is fine for a trial. Use a transportable package if the jobs are to reach production. You cannot move the objects between these two software components later.
2. Create an abapGit repository for `https://github.com/weiserman/phoenix.git` in that package and pull it.
3. Run the unit tests of the package. All 15 must pass.
4. Run `ZCL_PHOENIX_JOB_DEMO` with F9. The first attempt fails on purpose, the second one succeeds:

```text
Console run: waits at most 1 second between two attempts, changes are committed
I: Attempt 1 of 3 started
I: Working on attempt 1
W: Attempt 1 of 3 failed
W: LCX_SERVICE_UNAVAILABLE: The demo service is not available (...)
I: Next attempt in 10 seconds
I: Attempt 2 of 3 started
I: Working on attempt 2
S: Attempt 2 of 3 was successful
```

### What is installed

| Object | Type | Purpose |
|---|---|---|
| `ZCL_PHOENIX_BASE` | Class | The framework. Jobs inherit from it |
| `ZIF_PHOENIX` | Interface | Methods a job can redefine |
| `ZIF_PHOENIX_LOGGER` | Interface | Target of the log entries |
| `ZCX_PHOENIX_STOP_RETRY` | Exception class | Fails a job without further attempts |
| `ZLOG_PHOENIX` / `PHOENIX_LOG` | Application log object | Log of every attempt |
| `ZPHOENIX` | Message class | Message of a failed job |
| `ZDE_PHOENIX_*` | Data elements | Types of the job parameters |
| `ZCL_PHOENIX_JOB_DEMO`, `ZCAT_PHOENIX_DEMO`, `ZTPL_PHOENIX_DEMO` | Demo | Job class, catalog entry and template |

## Schedule a job

Open the *Application Jobs* app, choose **Create**, select the template and set the parameters. For the demo, choose the template *Phoenix: demo job*.

When you plan a periodic job, allow for the longest possible runtime: all attempts plus all waiting times. Phoenix does not prevent two runs of the same job from overlapping.

## Monitor a job

The *Application Jobs* app shows one status per job, not per attempt:

| Job status | Meaning |
|---|---|
| In process | An attempt is running, or the job is waiting for the next one |
| Finished | One attempt was successful. Earlier attempts may have failed, see the logs |
| Failed | No attempt was successful |

Every attempt has its own application log, linked to the job. The external ID names the class and the attempt, for example `ZCL_PHOENIX_JOB_DEMO, attempt 2`. The logs expire after 30 days.

A failed job has one more log, written by the job framework itself. It contains the message *Job ... failed after n attempt(s)* with the last error.

| Log entry | Severity | Meaning |
|---|---|---|
| Attempt n of m started | Information | First entry of every attempt |
| Attempt n of m failed | Warning | Followed by the exception and its causes; another attempt follows |
| Next attempt in n seconds | Information | The job is waiting |
| Attempt n of m was successful | Success | The changes are committed |
| Job failed after n attempt(s): *reason* | Error | Last entry about the result |
| The notification about the error failed | Warning | A notification hook of the job raised an exception. It has no effect on the result |

## Find the cause of a failed job

Read the log of the last attempt from the end. The reason behind *Job failed after* tells you where to look:

| Reason | Next step |
|---|---|
| No attempt is left | The problem lasted longer than all attempts. Solve it and start the job again, or increase `RETRY_COUNT` or `SLEEP_VALUE_S` |
| The job has stopped the retry | The job decided that a retry is useless. The exception above names what to correct |
| A new attempt cannot solve this error | Usually a programming error. Give the exception with its program and line to the developer |

| Symptom | Likely cause |
|---|---|
| The job failed and the last log ends in the middle of an attempt | A short dump. Phoenix cannot catch it and makes no further attempt. Check the short dumps in ADT or ST22 |
| The job runs but there is no log | `ZLOG_PHOENIX` is missing or cannot be written. Logging errors never stop a job, so they go unnoticed |
| *The changes could not be saved* | The commit failed. The text contains the messages of the business object, if there are any |
| A finished job did its work twice | An earlier attempt committed on its own and then failed. The job is not repeatable, see the [rules for `process`](developer-guide.md#three-rules-for-process) |
| Background work processes are short | Too many Phoenix jobs are waiting at the same time. Reduce `SLEEP_VALUE_S` or `RETRY_COUNT` |

## Start a failed job again

Copy the job in the *Application Jobs* app and start it. The new job begins with attempt 1 and knows nothing about the old one.
