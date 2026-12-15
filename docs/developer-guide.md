# Developer guide

How to write, test and schedule a job with Phoenix. You need ADT and a package with the language version ABAP for Cloud Development. The same rules are available as ABAP Doc: press F2 on `ZCL_PHOENIX_BASE` or `ZIF_PHOENIX`.

- [1. Write the job](#1-write-the-job)
- [2. Decide which errors are repeated](#2-decide-which-errors-are-repeated)
- [3. Choose the waiting time](#3-choose-the-waiting-time)
- [4. Log and notify](#4-log-and-notify)
- [5. Make the job schedulable](#5-make-the-job-schedulable)
- [6. Test the job](#6-test-the-job)
- [Checklist before transport](#checklist-before-transport)
- [Reference](#reference)

## 1. Write the job

Inherit from `ZCL_PHOENIX_BASE` and redefine `zif_phoenix~process`. It is abstract, so a job without it does not activate.

```abap
CLASS zcl_my_job DEFINITION PUBLIC INHERITING FROM zcl_phoenix_base FINAL CREATE PUBLIC.
  PUBLIC SECTION.
    " Company code, becomes a job parameter
    DATA company_code TYPE zmy_company_code.

    METHODS zif_phoenix~process REDEFINITION.
ENDCLASS.

CLASS zcl_my_job IMPLEMENTATION.
  METHOD zif_phoenix~process.
    log_info( |Reading open items of { company_code }| ).
    " Business logic. Raise any exception to fail the attempt. Do not commit.
  ENDMETHOD.
ENDCLASS.
```

Press F9 in ADT to try it. The log appears in the console.

### Parameters

Every public attribute that is not read-only is a job parameter. Give it a DDIC type and a comment that explains it.

```abap
PUBLIC SECTION.
  " Maximum number of documents
  DATA max_documents TYPE zmy_count VALUE 100.
```

For values that must be calculated, redefine `zif_phoenix~fill_attribute_defaults`. Phoenix calls it when a job template is created and before a console run. It is not called when a scheduled job starts, because the job gets its values from the template.

Every job inherits these parameters:

| Parameter | Default | Meaning |
|---|---|---|
| `RETRY_ENABLED` | `X` | Repeat after an error |
| `RETRY_COUNT` | 2 | Number of retries, so 2 means up to 3 attempts |
| `SLEEP_VALUE_S` | 120 | Seconds between two attempts |

### Three rules for `process`

1. **Do not commit.** Phoenix commits after a successful attempt and rolls back after a failed one. This covers RAP (EML), SQL and update function modules.
2. **Make it repeatable.** A rollback undoes database changes of the attempt. It does not undo a sent mail, a call to another system or anything that was committed on the way. Check for existing results before you create new ones.
3. **Reset your working data.** All attempts run in the same object, so attributes keep their values from the attempt before.

```abap
METHOD zif_phoenix~process.
  CLEAR processed_documents.          " rule 3

  MODIFY ENTITIES OF zr_my_document
    ENTITY Document UPDATE FIELDS ( Status ) WITH updates
    FAILED DATA(failed) REPORTED DATA(reported).
  IF failed IS NOT INITIAL.
    RAISE EXCEPTION NEW zcx_my_error( reported ).
  ENDIF.
ENDMETHOD.                            " rule 1: no COMMIT ENTITIES
```

> Check `FAILED` yourself after every `MODIFY ENTITIES`. Errors of the save phase are detected by Phoenix: a failed commit counts as a failed attempt.

If you process many documents, split the work deliberately: commit per document in `process` and select only open documents at the start. A retry then continues where the last attempt stopped. If each document needs its own status, retry and monitoring, use ABAP-PRC instead. See the [comparison](evaluation.md#phoenix-or-abap-prc).

## 2. Decide which errors are repeated

| Situation | What to do |
|---|---|
| A retry may help (lock, timeout, service down) | Raise any exception |
| A retry is useless and `process` knows it (missing customizing, invalid input) | Raise `ZCX_PHOENIX_STOP_RETRY` |
| A whole class of exceptions is never worth a retry | Redefine `zif_phoenix~is_retryable` |

The stop exception takes a text, a message or another exception:

```abap
RAISE EXCEPTION NEW zcx_phoenix_stop_retry( reason = `Number range is not maintained` ).
RAISE EXCEPTION TYPE zcx_phoenix_stop_retry MESSAGE e012(zmy_messages) WITH document_id.
RAISE EXCEPTION NEW zcx_phoenix_stop_retry( reason = `Service contract ended` previous = http_error ).
```

By default Phoenix does not repeat four programming errors: `CX_SY_REF_IS_INITIAL`, `CX_SY_MOVE_CAST_ERROR`, `CX_SY_DYN_CALL_ERROR` and `CX_SY_CREATE_OBJECT_ERROR`, including their subclasses. Keep that rule when you add your own:

```abap
METHOD zif_phoenix~is_retryable.
  result = xsdbool(     super->zif_phoenix~is_retryable( error ) = abap_true
                    AND error IS NOT INSTANCE OF zcx_my_validation_error ).
ENDMETHOD.
```

Only the exception itself is checked, not its `previous` chain.

## 3. Choose the waiting time

Without a redefinition Phoenix waits `SLEEP_VALUE_S` seconds before every new attempt. For an overloaded target system an increasing waiting time is kinder:

```abap
METHOD zif_phoenix~get_next_delay.
  delay = exponential_delay( attempt = attempt max_delay = 600 ).
ENDMETHOD.
```

With `SLEEP_VALUE_S` = 60 this waits 60, 120, 240, 480 and then always 600 seconds.

The job occupies a background work process while it waits. Keep the sum of all waiting times to a few minutes. For longer gaps, let the job fail and schedule it periodically.

## 4. Log and notify

| Method | Use |
|---|---|
| `log_info`, `log_success` | Progress |
| `log_warning`, `log_error` | Problems. They do not fail the attempt, only an exception does |
| `log_exception` | An exception you handle yourself, with its `previous` chain and source position |

Texts can have any length. Phoenix logs the exception of a failed attempt itself, so do not log and raise the same error.

Two hooks are called after an error. Both do nothing by default:

| Hook | Called |
|---|---|
| `on_attempt_failed` | After a failed attempt, if another one follows |
| `on_final_failure` | Once, when the job fails for good |

```abap
METHOD on_final_failure.
  DATA(mail) = cl_bcs_mail_message=>create_instance( ).
  mail->set_sender( 'noreply@example.com' ).
  mail->add_recipient( 'support@example.com' ).
  mail->set_subject( |Job failed after { attempts } attempt(s)| ).
  mail->set_main( cl_bcs_mail_textpart=>create_text_plain( error->get_text( ) ) ).
  mail->send( ).
ENDMETHOD.
```

Phoenix commits after a hook. If a hook raises an exception, Phoenix rolls back, logs it as a warning and carries on.

## 5. Make the job schedulable

1. Create an **application job catalog entry** (ADT: New > Other ABAP Repository Object > Application Jobs) for your class and list its parameters. Use [`ZCAT_PHOENIX_DEMO`](../src/zcat_phoenix_demo.sajc.json) as a pattern. It groups the retry parameters and disables them when the retry is switched off.
2. Create an **application job template** for the catalog entry with the default values. Use [`ZTPL_PHOENIX_DEMO`](../src/ztpl_phoenix_demo.sajt.json) as a pattern.
3. Schedule the template in the *Application Jobs* app.

Update the catalog entry and the template after you change the parameters of the class. They do not follow the class automatically.

## 6. Test the job

**Console run.** F9 on the class runs all attempts and writes the log to the console. It waits at most 1 second between two attempts. The changes are real and they are committed, so use F9 in development systems only.

**Unit tests.** Put the business logic into a class of its own that receives its dependencies, and test that class. To test the job class, call `zif_phoenix~process( )` directly. Without a running attempt the `log_*` methods do nothing:

```abap
METHOD missing_customizing_stops_job.
  DATA(job) = NEW zcl_my_job( ).
  job->company_code = 'XXXX'.
  TRY.
      job->zif_phoenix~process( ).
      cl_abap_unit_assert=>fail( ).
    CATCH zcx_phoenix_stop_retry.
    CATCH cx_root INTO DATA(error).
      cl_abap_unit_assert=>fail( error->get_text( ) ).
  ENDTRY.
ENDMETHOD.
```

The retry logic is already covered by the [unit tests of the framework](../src/zcl_phoenix_base.clas.testclasses.abap).

## Checklist before transport

- [ ] `process` contains no commit, or splits the work deliberately
- [ ] Running the job twice does no harm
- [ ] Working attributes are cleared at the start of `process`
- [ ] Errors that a retry cannot solve raise `ZCX_PHOENIX_STOP_RETRY`
- [ ] The waiting times add up to a few minutes at most
- [ ] The schedule leaves enough time for all attempts, so that two runs do not overlap
- [ ] `on_final_failure` informs somebody, if the job is important

## Reference

**You may redefine**

| Method | Default behaviour |
|---|---|
| `zif_phoenix~process` | None, mandatory |
| `zif_phoenix~fill_attribute_defaults` | Nothing |
| `zif_phoenix~get_next_delay` | `SLEEP_VALUE_S` |
| `zif_phoenix~is_retryable` | True, except for four programming errors |
| `on_attempt_failed`, `on_final_failure` | Nothing |

**Do not redefine** `if_apj_rt_run~execute`, `if_oo_adt_classrun~main` and `if_apj_dt_defaults~fill_attribute_defaults`. They are the framework.
