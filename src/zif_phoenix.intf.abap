"! <p class="shorttext synchronized" lang="en">Phoenix: contract of a retryable job</p>
"!
"! Jobs do not implement this interface directly, they inherit from
"! {@link zcl_phoenix_base}. Only {@link zif_phoenix.METH:process} is mandatory.
INTERFACE zif_phoenix PUBLIC.

  INTERFACES if_apj_dt_defaults.
  INTERFACES if_apj_rt_run.
  INTERFACES if_oo_adt_classrun.

  "! <p class="shorttext synchronized" lang="en">Business logic, called once per attempt</p>
  "!
  "! The framework owns the transaction: it commits after a successful attempt and rolls
  "! back after a failed one. Do not commit here, unless the work is deliberately split into
  "! several units. Work committed here is not undone by the rollback, so a retry must be
  "! able to run on top of it (idempotent processing).
  "!
  "! Attributes keep their values between attempts. Reset working data at the start.
  "!
  "! @raising cx_root | Any exception fails the attempt. Raise {@link zcx_phoenix_stop_retry}
  "!                    to fail the job at once, without further attempts.
  METHODS process RAISING cx_root.

  "! <p class="shorttext synchronized" lang="en">Set the default values of the job parameters</p>
  "!
  "! Called when a job template is created and before a console run (F9).
  METHODS fill_attribute_defaults.

  "! <p class="shorttext synchronized" lang="en">Waiting time before the next attempt</p>
  "!
  "! @parameter attempt | Number of the attempt that has just failed, starting with 1
  "! @parameter delay   | Seconds to wait; 0 or less means no waiting
  METHODS get_next_delay IMPORTING attempt      TYPE i
                         RETURNING VALUE(delay) TYPE i.

  "! <p class="shorttext synchronized" lang="en">Can a new attempt solve this error?</p>
  "!
  "! @parameter error  | Exception raised by the failed attempt
  "! @parameter result | abap_false fails the job at once
  METHODS is_retryable IMPORTING !error        TYPE REF TO cx_root
                       RETURNING VALUE(result) TYPE abap_bool.

ENDINTERFACE.
