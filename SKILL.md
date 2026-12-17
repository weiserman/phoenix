---
name: phoenix
description: Write, review, test or schedule SAP background jobs with the Phoenix framework (ABAP Cloud), which commits a successful attempt, rolls back a failed one and retries it. Use when a task mentions Phoenix, ZCL_PHOENIX_BASE, ZIF_PHOENIX or ZCX_PHOENIX_STOP_RETRY, or asks for an application job that retries after locks, timeouts or unavailable systems.
---

# Phoenix: ABAP background jobs with automatic retry

A job inherits from `ZCL_PHOENIX_BASE` and puts its business logic in `zif_phoenix~process`. Phoenix does the rest: attempts, commit, rollback, waiting and one application log per attempt.

## Check first

- **Phoenix is installed:** `ZCL_PHOENIX_BASE` exists in the system. If not, see the [installation](https://github.com/weiserman/phoenix/blob/main/docs/operations-guide.md#installation).
- **Phoenix fits:** the job is complete in one run and its errors can disappear within minutes. If every document needs its own status and follow-up, [ABAP-PRC is the better choice](https://github.com/weiserman/phoenix/blob/main/docs/evaluation.md#phoenix-or-abap-prc).
- **The package is separate:** it uses ABAP for Cloud Development and is not below the Phoenix package, otherwise abapGit offers to delete your objects.

## Write the job

```abap
CLASS zcl_my_job DEFINITION PUBLIC INHERITING FROM zcl_phoenix_base FINAL CREATE PUBLIC.
  PUBLIC SECTION.
    " Company code, becomes a job parameter
    DATA company_code TYPE zmy_company_code.

    METHODS zif_phoenix~process REDEFINITION.

  PRIVATE SECTION.
    DATA processed_documents TYPE i.
ENDCLASS.

CLASS zcl_my_job IMPLEMENTATION.
  METHOD zif_phoenix~process.
    CLEAR processed_documents.

    IF company_code IS INITIAL.
      RAISE EXCEPTION NEW zcx_phoenix_stop_retry( reason = `Company code is missing` ).
    ENDIF.

    log_info( |Processing company code { company_code }| ).
    " Business logic. Any exception that leaves this method fails the attempt.
  ENDMETHOD.
ENDCLASS.
```

Every public attribute that is not read-only is a job parameter and needs a DDIC type. Keep everything else private. These parameters are inherited, do not declare them again:

| Parameter | Default | Meaning |
|---|---|---|
| `retry_enabled` | `X` | Repeat after an error |
| `retry_count` | 2 | Retries after the first attempt, so 2 means up to 3 attempts |
| `sleep_value_s` | 120 | Seconds between two attempts |

## Rules

1. **Do not commit or roll back in `process`.** Phoenix does both. The exception is work that is deliberately split into units: commit each unit and select only open items at the start.
2. **Make `process` repeatable.** A rollback does not undo mails, calls to other systems or earlier commits.
3. **Clear working attributes at the start.** All attempts run in the same object.
4. **Let errors out.** If you catch an exception and do not raise one, the attempt counts as successful and is committed. `log_error` does not fail an attempt.
5. **Check `FAILED` after every `MODIFY ENTITIES`** and raise an exception. Phoenix only detects errors of the save phase.
6. **Do not write your own retry loop or `WAIT`.**
7. **Keep the sum of all waiting times to a few minutes.** A waiting job occupies a background work process.
8. **Do not log an exception and then raise it.** Phoenix logs the exception of a failed attempt.

## Choose the exception

| Situation | What to do |
|---|---|
| A retry may help: lock, timeout, service down | Raise any other exception |
| A retry is useless: invalid input, missing configuration | Raise `zcx_phoenix_stop_retry` with `reason`, with `MESSAGE`, or with `previous` as a wrapper |
| A whole exception class is never worth a retry | Redefine `zif_phoenix~is_retryable` and keep the result of `super` |

## Optional redefinitions

| Method | Purpose |
|---|---|
| `zif_phoenix~fill_attribute_defaults` | Calculated defaults. Called for a new job template and before F9, not when a scheduled job starts |
| `zif_phoenix~get_next_delay` | Waiting time, for example `delay = exponential_delay( attempt = attempt max_delay = 600 ).` |
| `zif_phoenix~is_retryable` | Which exceptions are repeated |
| `on_attempt_failed` (protected) | Notification, another attempt follows |
| `on_final_failure` (protected) | Notification, the job has failed for good |

Never redefine `if_apj_rt_run~execute`, `if_oo_adt_classrun~main` or `if_apj_dt_defaults~fill_attribute_defaults`. Do not change the framework classes for the needs of one job.

To log, use `log_info`, `log_success`, `log_warning`, `log_error` and `log_exception`.

## Make it schedulable

Create an application job catalog entry (SAJC) for the class and a job template (SAJT) for the catalog entry. List your own and the three inherited parameters in both, and update both when the parameters of the class change.

## Test

- **Unit tests:** call `job->zif_phoenix~process( )` directly. The `log_*` methods do nothing there. Do not test the retry loop, the framework has its own tests.
- **Console:** F9 runs all attempts and waits at most 1 second between them. It commits real changes, so use it in development systems only and ask the user first if the job changes data.

## Sample project

[phoenix-demo](https://github.com/weiserman/phoenix-demo) is a complete small job in its own package. Read it before you write a new one:

| File | Shows |
|---|---|
| [`zcl_phoenix_demo_random.clas.abap`](https://github.com/weiserman/phoenix-demo/blob/main/src/zcl_phoenix_demo_random.clas.abap) | Parameter, defaults, an error worth a retry and one that stops the job |
| [`zcl_phoenix_demo_random.clas.testclasses.abap`](https://github.com/weiserman/phoenix-demo/blob/main/src/zcl_phoenix_demo_random.clas.testclasses.abap) | Unit tests of a job |
| [`zcat_phoenix_demo_random.sajc.json`](https://github.com/weiserman/phoenix-demo/blob/main/src/zcat_phoenix_demo_random.sajc.json) | Catalog entry with grouped retry parameters |
| [`ztpl_phoenix_demo_random.sajt.json`](https://github.com/weiserman/phoenix-demo/blob/main/src/ztpl_phoenix_demo_random.sajt.json) | Template with default values |

The demo changes no data, so it does not show rules 1, 2 and 5. For those and all details, see the [developer guide](https://github.com/weiserman/phoenix/blob/main/docs/developer-guide.md).
