"! <p class="shorttext synchronized" lang="en">Phoenix: base class for jobs with retry</p>
"!
"! Base class for application jobs that repeat their work after an error. A job inherits
"! from it and redefines <em>zif_phoenix~process</em>; everything else is optional.
"!
"! <h2>Job parameters</h2>
"! <p>Every changeable public attribute of the subclass is a job parameter. Set default
"! values with VALUE or in <em>zif_phoenix~fill_attribute_defaults</em>. Inherited:</p>
"! <ul>
"! <li><strong>retry_enabled</strong>: repeat after an error</li>
"! <li><strong>retry_count</strong>: number of retries, so retry_count + 1 attempts; a
"!     negative value counts as 0</li>
"! <li><strong>sleep_value_s</strong>: seconds between two attempts</li>
"! </ul>
"!
"! <h2>One attempt</h2>
"! <ol>
"! <li>A new application log is created (object ZLOG_PHOENIX) and linked to the job.</li>
"! <li><em>process</em> runs. After a success the framework commits and the job ends. A failed
"!     commit counts as a failed attempt.</li>
"! <li>After an error the framework rolls back and logs the exception with its causes.</li>
"! <li>The job fails at once if <em>zcx_phoenix_stop_retry</em> was raised, if
"!     <em>zif_phoenix~is_retryable</em> returns false or if no attempt is left:
"!     <em>on_final_failure</em> is called and cx_apj_rt_content is raised.</li>
"! <li>Otherwise <em>on_attempt_failed</em> is called and the next attempt starts after
"!     <em>zif_phoenix~get_next_delay</em> seconds.</li>
"! </ol>
"!
"! <h2>Limits</h2>
"! <ul>
"! <li>The job occupies a background work process while it waits. Keep the waiting times short.</li>
"! <li>A short dump or a system restart ends the job; the remaining attempts are lost.</li>
"! <li>An attempt repeats the whole job. Use ABAP-PRC if single objects must be repeated.</li>
"! </ul>
CLASS zcl_phoenix_base DEFINITION
  PUBLIC
  ABSTRACT
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_phoenix ABSTRACT METHODS process.

    "! <p class="shorttext synchronized" lang="en">Retry Enabled</p>
    DATA retry_enabled TYPE zde_phoenix_retry_enabled VALUE 'X'.

    "! <p class="shorttext synchronized" lang="en">Number of Retries</p>
    DATA retry_count TYPE zde_phoenix_retries VALUE 2.

    "! <p class="shorttext synchronized" lang="en">Seconds Between Attempts</p>
    DATA sleep_value_s TYPE zde_phoenix_sleep VALUE 120.

  PROTECTED SECTION.
    "! <p class="shorttext synchronized" lang="en">Log of the current attempt</p>
    DATA logger TYPE REF TO zif_phoenix_logger.

    "! <p class="shorttext synchronized" lang="en">Log an information</p>
    METHODS log_info IMPORTING !message TYPE csequence.

    "! <p class="shorttext synchronized" lang="en">Log a warning</p>
    METHODS log_warning IMPORTING !message TYPE csequence.

    "! <p class="shorttext synchronized" lang="en">Log an error (does not fail the attempt)</p>
    METHODS log_error IMPORTING !message TYPE csequence.

    "! <p class="shorttext synchronized" lang="en">Log a success</p>
    METHODS log_success IMPORTING !message TYPE csequence.

    "! <p class="shorttext synchronized" lang="en">Log an exception and its previous exceptions</p>
    "!
    "! @parameter error    | Exception to log
    "! @parameter severity | One of if_bali_constants=>c_severity_*
    METHODS log_exception IMPORTING !error   TYPE REF TO cx_root
                                    severity TYPE symsgty DEFAULT if_bali_constants=>c_severity_error.

    "! <p class="shorttext synchronized" lang="en">Hook: an attempt failed, another one follows</p>
    "!
    "! Redefine it for notifications. The framework commits afterwards. An exception is
    "! logged and has no effect on the job.
    "!
    "! @parameter attempt        | Number of the failed attempt
    "! @parameter total_attempts | Maximum number of attempts
    "! @parameter error          | Exception of the failed attempt
    "! @parameter delay          | Seconds until the next attempt
    METHODS on_attempt_failed IMPORTING attempt        TYPE i
                                        total_attempts TYPE i
                                        !error         TYPE REF TO cx_root
                                        delay          TYPE i
                              RAISING   cx_root.

    "! <p class="shorttext synchronized" lang="en">Hook: the job failed, no further attempt</p>
    "!
    "! Same rules as {@link zcl_phoenix_base.METH:on_attempt_failed}.
    "!
    "! @parameter attempts | Number of attempts made
    "! @parameter error    | Exception of the last attempt
    METHODS on_final_failure IMPORTING attempts TYPE i
                                       !error   TYPE REF TO cx_root
                             RAISING   cx_root.

    "! <p class="shorttext synchronized" lang="en">Doubles sleep_value_s with every attempt</p>
    "!
    "! For use in a redefinition of zif_phoenix~get_next_delay.
    "!
    "! @parameter attempt   | Number of the failed attempt
    "! @parameter max_delay | Upper limit in seconds
    "! @parameter delay     | Seconds to wait
    METHODS exponential_delay IMPORTING attempt      TYPE i
                                        max_delay    TYPE i DEFAULT 900
                              RETURNING VALUE(delay) TYPE i.

  PRIVATE SECTION.
    "! Replaces the application log (console run and tests)
    DATA log_target TYPE REF TO zif_phoenix_logger.
    DATA runtime    TYPE REF TO lif_runtime.

    METHODS create_logger IMPORTING attempt TYPE i.

    METHODS add_to_log IMPORTING !text    TYPE csequence
                                 severity TYPE symsgty.

    "! Why no further attempt is made; initial if another one follows
    METHODS get_stop_reason IMPORTING attempt        TYPE i
                                      total_attempts TYPE i
                                      !error         TYPE REF TO cx_root
                            RETURNING VALUE(reason)  TYPE string.

    METHODS prepare_next_attempt IMPORTING attempt        TYPE i
                                           total_attempts TYPE i
                                           !error         TYPE REF TO cx_root.

    METHODS fail_job IMPORTING attempt TYPE i
                               reason  TYPE string
                               !error  TYPE REF TO cx_root
                     RAISING   cx_apj_rt_content.

    METHODS log_hook_error IMPORTING !error TYPE REF TO cx_root.

    METHODS get_class_name IMPORTING !object       TYPE REF TO object
                           RETURNING VALUE(result) TYPE string.
ENDCLASS.



CLASS zcl_phoenix_base IMPLEMENTATION.

  METHOD if_apj_rt_run~execute.
    " Do not redefine: use process and the hooks
    IF runtime IS NOT BOUND.
      runtime = NEW lcl_runtime( ).
    ENDIF.

    FINAL(total_attempts) = 1 + COND i( WHEN retry_enabled = abap_true
                                        THEN nmax( val1 = 0
                                                   val2 = retry_count )
                                        ELSE 0 ).
    " Own counter: sy-index belongs to every loop in the code that is called from here
    DATA(attempt) = 0.

    DO.
      attempt += 1.
      create_logger( attempt ).
      log_info( |Attempt { attempt } of { total_attempts } started| ).

      TRY.
          zif_phoenix~process( ).
          runtime->commit( ).
          log_success( |Attempt { attempt } of { total_attempts } was successful| ).
          RETURN.
        CATCH cx_root INTO DATA(error) ##CATCH_ALL.
          " Before anything else: the waiting time and the next attempt would commit
          " the partial changes of this attempt
          runtime->rollback( ).
      ENDTRY.

      DATA(stop_reason) = get_stop_reason( attempt        = attempt
                                           total_attempts = total_attempts
                                           error          = error ).
      IF stop_reason IS NOT INITIAL.
        fail_job( attempt = attempt
                  reason  = stop_reason
                  error   = error ).
      ENDIF.

      prepare_next_attempt( attempt        = attempt
                            total_attempts = total_attempts
                            error          = error ).
    ENDDO.
  ENDMETHOD.


  METHOD get_stop_reason.
    IF error IS INSTANCE OF zcx_phoenix_stop_retry.
      reason = `The job has stopped the retry`.
    ELSEIF attempt >= total_attempts.
      reason = `No attempt is left`.
    ELSEIF zif_phoenix~is_retryable( error ) = abap_false.
      reason = `A new attempt cannot solve this error`.
    ENDIF.
  ENDMETHOD.


  METHOD prepare_next_attempt.
    log_warning( |Attempt { attempt } of { total_attempts } failed| ).
    log_exception( error    = error
                   severity = if_bali_constants=>c_severity_warning ).

    FINAL(delay) = zif_phoenix~get_next_delay( attempt ).

    TRY.
        on_attempt_failed( attempt        = attempt
                           total_attempts = total_attempts
                           error          = error
                           delay          = delay ).
        runtime->commit( ).
      CATCH cx_root INTO FINAL(hook_error) ##CATCH_ALL.
        log_hook_error( hook_error ).
    ENDTRY.

    IF delay > 0.
      log_info( |Next attempt in { delay } seconds| ).
      runtime->wait( delay ).
    ENDIF.
  ENDMETHOD.


  METHOD fail_job.
    DATA text TYPE c LENGTH 100.

    log_exception( error ).
    log_error( |Job failed after { attempt } attempt(s): { reason }| ).

    TRY.
        on_final_failure( attempts = attempt
                          error    = error ).
        runtime->commit( ).
      CATCH cx_root INTO FINAL(hook_error) ##CATCH_ALL.
        log_hook_error( hook_error ).
    ENDTRY.

    " The application job writes this message to its own log
    text = error->get_text( ).
    RAISE EXCEPTION TYPE cx_apj_rt_content
      MESSAGE e001(zphoenix) WITH get_class_name( me ) |{ attempt }| text(50) text+50(50)
      EXPORTING previous = error.
  ENDMETHOD.


  METHOD log_hook_error.
    runtime->rollback( ).
    log_warning( `The notification about the error failed` ).
    log_exception( error    = error
                   severity = if_bali_constants=>c_severity_warning ).
  ENDMETHOD.


  METHOD if_oo_adt_classrun~main.
    " For tests in development systems only
    log_target = NEW lcl_console_logger( out ).
    runtime = NEW lcl_runtime( max_wait = 1 ).
    out->write( `Console run: waits at most 1 second between two attempts, changes are committed` ).

    TRY.
        zif_phoenix~fill_attribute_defaults( ).
        if_apj_rt_run~execute( ).
      CATCH cx_root INTO FINAL(error) ##CATCH_ALL.
        out->write( error->get_text( ) ).
    ENDTRY.
  ENDMETHOD.


  METHOD if_apj_dt_defaults~fill_attribute_defaults.
    " Do not redefine: use zif_phoenix~fill_attribute_defaults
    zif_phoenix~fill_attribute_defaults( ).
  ENDMETHOD.


  METHOD zif_phoenix~fill_attribute_defaults.
    " Optional redefinition, the VALUE additions of the attributes apply
  ENDMETHOD.


  METHOD zif_phoenix~get_next_delay.
    " Optional redefinition, for example: delay = exponential_delay( attempt )
    delay = sleep_value_s.
  ENDMETHOD.


  METHOD zif_phoenix~is_retryable.
    " Programming errors are the same in every attempt
    result = xsdbool(     error IS NOT INSTANCE OF cx_sy_ref_is_initial
                      AND error IS NOT INSTANCE OF cx_sy_move_cast_error
                      AND error IS NOT INSTANCE OF cx_sy_dyn_call_error
                      AND error IS NOT INSTANCE OF cx_sy_create_object_error ).
  ENDMETHOD.


  METHOD on_attempt_failed.
    " Optional redefinition
  ENDMETHOD.


  METHOD on_final_failure.
    " Optional redefinition
  ENDMETHOD.


  METHOD exponential_delay.
    delay = nmin( val1 = CONV decfloat34( sleep_value_s ) * 2 ** ( attempt - 1 )
                  val2 = CONV decfloat34( max_delay ) ).
  ENDMETHOD.


  METHOD create_logger.
    logger = COND #( WHEN log_target IS BOUND
                     THEN log_target
                     ELSE NEW lcl_bali_logger( |{ get_class_name( me ) }, attempt { attempt }| ) ).
  ENDMETHOD.


  METHOD log_info.
    add_to_log( text     = message
                severity = if_bali_constants=>c_severity_information ).
  ENDMETHOD.


  METHOD log_warning.
    add_to_log( text     = message
                severity = if_bali_constants=>c_severity_warning ).
  ENDMETHOD.


  METHOD log_error.
    add_to_log( text     = message
                severity = if_bali_constants=>c_severity_error ).
  ENDMETHOD.


  METHOD log_success.
    add_to_log( text     = message
                severity = if_bali_constants=>c_severity_status ).
  ENDMETHOD.


  METHOD log_exception.
    DATA(current) = error.
    WHILE current IS BOUND.
      current->get_source_position( IMPORTING program_name = FINAL(program)
                                              source_line  = FINAL(line) ).
      add_to_log( text     = |{ get_class_name( current ) }: { current->get_text( ) } ({ program }, line { line })|
                  severity = severity ).
      current = current->previous.
    ENDWHILE.
  ENDMETHOD.


  METHOD add_to_log.
    " Not bound outside of an attempt, for example in fill_attribute_defaults
    IF logger IS BOUND.
      logger->add_text( text     = |{ text }|
                        severity = severity ).
    ENDIF.
  ENDMETHOD.


  METHOD get_class_name.
    result = cl_abap_typedescr=>describe_by_object_ref( object )->get_relative_name( ).
  ENDMETHOD.

ENDCLASS.
