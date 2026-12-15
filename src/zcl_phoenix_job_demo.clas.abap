"! <p class="shorttext synchronized" lang="en">Phoenix: demo job</p>
"!
"! Fails a given number of times with an error that a retry can solve, then succeeds.
"! Changes no data. Run it with F9 or with job template ZTPL_PHOENIX_DEMO.
CLASS zcl_phoenix_job_demo DEFINITION
  PUBLIC
  INHERITING FROM zcl_phoenix_base
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    "! <p class="shorttext synchronized" lang="en">Number of Attempts That Fail</p>
    DATA failing_attempts TYPE zde_phoenix_retries VALUE 1.

    "! <p class="shorttext synchronized" lang="en">Fail Without Retry</p>
    DATA stop_at_first_error TYPE zde_phoenix_retry_enabled VALUE ' '.

    METHODS zif_phoenix~process                 REDEFINITION.
    METHODS zif_phoenix~fill_attribute_defaults REDEFINITION.
    METHODS zif_phoenix~get_next_delay          REDEFINITION.

  PROTECTED SECTION.
    METHODS on_final_failure REDEFINITION.

  PRIVATE SECTION.
    DATA attempts TYPE i.
ENDCLASS.



CLASS zcl_phoenix_job_demo IMPLEMENTATION.

  METHOD zif_phoenix~fill_attribute_defaults.
    sleep_value_s = 10.
  ENDMETHOD.


  METHOD zif_phoenix~get_next_delay.
    delay = exponential_delay( attempt   = attempt
                               max_delay = 60 ).
  ENDMETHOD.


  METHOD zif_phoenix~process.
    attempts += 1.
    log_info( |Working on attempt { attempts }| ).

    IF attempts > failing_attempts.
      RETURN.
    ENDIF.

    FINAL(error) = NEW lcx_service_unavailable( ).
    IF stop_at_first_error = abap_true.
      RAISE EXCEPTION NEW zcx_phoenix_stop_retry( reason   = `The service was shut down for good`
                                                  previous = error ).
    ENDIF.
    RAISE EXCEPTION error.
  ENDMETHOD.


  METHOD on_final_failure.
    " A real job would send a mail or a notification here
    log_info( |Notification: { attempts } attempt(s) failed, { error->get_text( ) }| ).
  ENDMETHOD.

ENDCLASS.
