# Architecture

How Phoenix works inside, for people who want to change it.

## Structure

![Class diagram: your job class inherits from the abstract class zcl_phoenix_base, which implements zif_phoenix. The base class uses zif_phoenix_logger, implemented by lcl_bali_logger and lcl_console_logger, and lif_runtime, implemented by lcl_runtime.](images/class-structure.svg)

`ZIF_PHOENIX` includes the SAP interfaces `IF_APJ_RT_RUN` (run a job), `IF_APJ_DT_DEFAULTS` (defaults of a template) and `IF_OO_ADT_CLASSRUN` (F9). A job class never has to know them.

## The retry loop

![The retry loop: new log, process, commit, job finished. After an exception or a failed commit, Phoenix rolls back. On a stop exception, if no attempt is left or if the error is not retryable, it logs the error, calls on_final_failure and the job fails. Otherwise it logs a warning, calls on_attempt_failed, waits and starts the next attempt.](images/retry-loop.svg)

## Design decisions

### The framework owns the transaction

`WAIT` triggers a database commit. Without a rollback first, the partial changes of a failed attempt would be saved during the waiting time. So the rollback is the first statement after an error.

Commit and rollback need two statements each. `COMMIT ENTITIES` and `ROLLBACK ENTITIES` do nothing if no RAP business object was changed, so `COMMIT WORK AND WAIT` and `ROLLBACK WORK` follow for SQL and update function modules. ABAP-PRC solves it in the same way.

### A failed commit is a failed attempt

RAP reports many errors only in the save phase, when `process` has already ended. `lcl_runtime` turns `FAILED` into an exception with the reported messages, inside the same `TRY` block as `process`.

### The log uses its own database connection

`save_log_2nd_db_connection` keeps the log out of the transaction of the job. It survives the rollback and a short dump, and saving it does not commit business data. The log is saved after every entry. In this way it shows how far an attempt came, at the price of one save per entry. A job that logs thousands of lines should log summaries.

### Logging never fails a job

No method of `ZIF_PHOENIX_LOGGER` raises an exception. The disadvantage is that a missing log object goes unnoticed, so the [operations guide](operations-guide.md#find-the-cause-of-a-failed-job) lists this symptom.

### Own attempt counter

The loop does not use `sy-index`, because every loop in the called code changes the same field.

### At least one attempt

A negative `RETRY_COUNT` counts as 0. Otherwise the loop would not run at all and the job would finish successfully without doing anything.

### Runtime environment behind an interface

`lif_runtime` hides commit, rollback and waiting. The unit tests replace it, so they check the number of commits, rollbacks and waiting seconds without touching the database and without waiting. It is local because jobs should not depend on it.

## Limits

| Limit | Consequence |
|---|---|
| The job waits inside its work process | Not suitable for gaps of hours |
| The number of attempts exists only in memory | After a short dump or a restart the remaining attempts are lost |
| No lock between two runs of the same job | Plan the schedule with enough distance, or lock in `process` |
| Framework texts are in English only | Only the final message of a failed job comes from message class `ZPHOENIX` and can be translated |

Waiting without a work process would need persistent state and a second job that picks up due work. ABAP-PRC already offers that, so Phoenix stays small on purpose.

## Tests

`ZCL_PHOENIX_BASE` has 15 unit tests. They cover success, retry, exhausted attempts, stop exception, switched-off retry, negative count, programming error, failed commit, failing hook, waiting times, log of causes, job message and a broken log. `lcl_runtime` itself, with the real commit and rollback, and a successful write to the application log are not covered by unit tests. Run the demo job after you change them.
