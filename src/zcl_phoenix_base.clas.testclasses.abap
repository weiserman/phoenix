CLASS ltd_runtime DEFINITION FINAL FOR TESTING.
  PUBLIC SECTION.
    INTERFACES lif_runtime.

    DATA commits         TYPE i.
    DATA rollbacks       TYPE i.
    DATA waits           TYPE STANDARD TABLE OF i WITH EMPTY KEY.
    DATA failing_commits TYPE i.
ENDCLASS.

CLASS ltd_runtime IMPLEMENTATION.
  METHOD lif_runtime~commit.
    IF failing_commits > 0.
      failing_commits -= 1.
      RAISE EXCEPTION NEW lcx_commit_failed( `Locked by user X` ).
    ENDIF.
    commits += 1.
  ENDMETHOD.

  METHOD lif_runtime~rollback.
    rollbacks += 1.
  ENDMETHOD.

  METHOD lif_runtime~wait.
    APPEND seconds TO waits.
  ENDMETHOD.
ENDCLASS.


CLASS ltd_logger DEFINITION FINAL FOR TESTING.
  PUBLIC SECTION.
    INTERFACES zif_phoenix_logger.

    DATA texts TYPE string_table.

    METHODS contains IMPORTING pattern       TYPE string
                     RETURNING VALUE(result) TYPE abap_bool.
ENDCLASS.

CLASS ltd_logger IMPLEMENTATION.
  METHOD zif_phoenix_logger~add_text.
    APPEND |{ severity }: { text }| TO texts.
  ENDMETHOD.

  METHOD contains.
    LOOP AT texts TRANSPORTING NO FIELDS WHERE table_line CP pattern.
      result = abap_true.
      RETURN.
    ENDLOOP.
  ENDMETHOD.
ENDCLASS.


"! Job that raises the given errors one after the other and then succeeds
CLASS ltd_job DEFINITION INHERITING FROM zcl_phoenix_base FINAL FOR TESTING.
  PUBLIC SECTION.
    DATA errors         TYPE STANDARD TABLE OF REF TO cx_root WITH EMPTY KEY.
    DATA calls          TYPE i.
    DATA attempt_hooks  TYPE i.
    DATA final_hooks    TYPE i.
    DATA hook_error     TYPE REF TO cx_root.

    METHODS zif_phoenix~process REDEFINITION.
    METHODS get_exponential_delay IMPORTING attempt      TYPE i
                                  RETURNING VALUE(delay) TYPE i.

  PROTECTED SECTION.
    METHODS on_attempt_failed REDEFINITION.
    METHODS on_final_failure  REDEFINITION.
ENDCLASS.

CLASS ltd_job IMPLEMENTATION.
  METHOD zif_phoenix~process.
    calls += 1.
    " A loop in the job must not disturb the counter of the framework
    DO 7 TIMES.
      IF sy-index = 5 AND calls <= lines( errors ).
        RAISE EXCEPTION errors[ calls ].
      ENDIF.
    ENDDO.
  ENDMETHOD.

  METHOD on_attempt_failed.
    attempt_hooks += 1.
    IF hook_error IS BOUND.
      RAISE EXCEPTION hook_error.
    ENDIF.
  ENDMETHOD.

  METHOD on_final_failure.
    final_hooks += 1.
    IF hook_error IS BOUND.
      RAISE EXCEPTION hook_error.
    ENDIF.
  ENDMETHOD.

  METHOD get_exponential_delay.
    delay = exponential_delay( attempt   = attempt
                               max_delay = 600 ).
  ENDMETHOD.
ENDCLASS.


CLASS ltc_retry DEFINITION DEFERRED.
CLASS zcl_phoenix_base DEFINITION LOCAL FRIENDS ltc_retry.

CLASS ltc_retry DEFINITION FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    DATA job     TYPE REF TO ltd_job.
    DATA runtime TYPE REF TO ltd_runtime.
    DATA log     TYPE REF TO ltd_logger.

    METHODS setup.
    METHODS execute RETURNING VALUE(error) TYPE REF TO cx_apj_rt_content.
    METHODS transient RETURNING VALUE(error) TYPE REF TO cx_root.

    METHODS success_at_first_attempt     FOR TESTING.
    METHODS success_after_retry          FOR TESTING.
    METHODS all_attempts_fail            FOR TESTING.
    METHODS stop_retry_fails_at_once     FOR TESTING.
    METHODS retry_disabled               FOR TESTING.
    METHODS negative_count_still_runs    FOR TESTING.
    METHODS programming_error_no_retry   FOR TESTING.
    METHODS failed_commit_is_retried     FOR TESTING.
    METHODS failing_hook_is_harmless     FOR TESTING.
    METHODS no_waiting_without_delay     FOR TESTING.
    METHODS delay_grows_up_to_limit      FOR TESTING.
    METHODS causes_are_logged            FOR TESTING.
    METHODS job_message_names_error      FOR TESTING.
    METHODS stop_reason_is_text          FOR TESTING.
    METHODS broken_log_is_harmless       FOR TESTING.
ENDCLASS.

CLASS ltc_retry IMPLEMENTATION.
  METHOD setup.
    runtime = NEW #( ).
    log = NEW #( ).
    job = NEW #( ).

    " The private attributes are only visible in the class that declares them
    FINAL(base) = CAST zcl_phoenix_base( job ).
    base->runtime = runtime.
    base->log_target = log.
  ENDMETHOD.

  METHOD execute.
    TRY.
        job->if_apj_rt_run~execute( ).
      CATCH cx_apj_rt_content INTO error.
    ENDTRY.
  ENDMETHOD.

  METHOD transient.
    error = NEW cx_sy_zerodivide( ).
  ENDMETHOD.

  METHOD success_at_first_attempt.
    cl_abap_unit_assert=>assert_not_bound( execute( ) ).

    cl_abap_unit_assert=>assert_equals( act = job->calls          exp = 1 ).
    cl_abap_unit_assert=>assert_equals( act = runtime->commits    exp = 1 ).
    cl_abap_unit_assert=>assert_equals( act = runtime->rollbacks  exp = 0 ).
    cl_abap_unit_assert=>assert_initial( runtime->waits ).
  ENDMETHOD.

  METHOD success_after_retry.
    job->errors = VALUE #( ( transient( ) ) ).

    cl_abap_unit_assert=>assert_not_bound( execute( ) ).

    cl_abap_unit_assert=>assert_equals( act = job->calls         exp = 2 ).
    cl_abap_unit_assert=>assert_equals( act = runtime->rollbacks exp = 1 ).
    cl_abap_unit_assert=>assert_equals( act = job->attempt_hooks exp = 1 ).
    cl_abap_unit_assert=>assert_equals( act = job->final_hooks   exp = 0 ).
    cl_abap_unit_assert=>assert_equals( act = lines( runtime->waits ) exp = 1 ).
    cl_abap_unit_assert=>assert_equals( act = runtime->waits[ 1 ]     exp = 120 ).
  ENDMETHOD.

  METHOD all_attempts_fail.
    job->errors = VALUE #( ( transient( ) ) ( transient( ) ) ( transient( ) ) ).

    FINAL(error) = execute( ).

    cl_abap_unit_assert=>assert_bound( error ).
    cl_abap_unit_assert=>assert_equals( act = error->previous         exp = job->errors[ 3 ] ).
    cl_abap_unit_assert=>assert_equals( act = job->calls              exp = 3 ).
    cl_abap_unit_assert=>assert_equals( act = runtime->rollbacks      exp = 3 ).
    cl_abap_unit_assert=>assert_equals( act = lines( runtime->waits ) exp = 2 ).
    cl_abap_unit_assert=>assert_equals( act = job->attempt_hooks      exp = 2 ).
    cl_abap_unit_assert=>assert_equals( act = job->final_hooks        exp = 1 ).
  ENDMETHOD.

  METHOD stop_retry_fails_at_once.
    job->errors = VALUE #( ( NEW zcx_phoenix_stop_retry( reason = `No customizing` ) ) ).

    cl_abap_unit_assert=>assert_bound( execute( ) ).

    cl_abap_unit_assert=>assert_equals( act = job->calls       exp = 1 ).
    cl_abap_unit_assert=>assert_equals( act = job->final_hooks exp = 1 ).
    cl_abap_unit_assert=>assert_true( log->contains( `E:*No customizing*` ) ).
  ENDMETHOD.

  METHOD retry_disabled.
    job->retry_enabled = abap_false.
    job->errors = VALUE #( ( transient( ) ) ).

    cl_abap_unit_assert=>assert_bound( execute( ) ).
    cl_abap_unit_assert=>assert_equals( act = job->calls exp = 1 ).
  ENDMETHOD.

  METHOD negative_count_still_runs.
    job->retry_count = -1.

    cl_abap_unit_assert=>assert_not_bound( execute( ) ).
    cl_abap_unit_assert=>assert_equals( act = job->calls exp = 1 ).
  ENDMETHOD.

  METHOD programming_error_no_retry.
    job->errors = VALUE #( ( NEW cx_sy_ref_is_initial( ) ) ).

    cl_abap_unit_assert=>assert_bound( execute( ) ).
    cl_abap_unit_assert=>assert_equals( act = job->calls exp = 1 ).
  ENDMETHOD.

  METHOD failed_commit_is_retried.
    runtime->failing_commits = 1.

    cl_abap_unit_assert=>assert_not_bound( execute( ) ).

    cl_abap_unit_assert=>assert_equals( act = job->calls         exp = 2 ).
    cl_abap_unit_assert=>assert_equals( act = runtime->rollbacks exp = 1 ).
    cl_abap_unit_assert=>assert_true( log->contains( `W:*Locked by user X*` ) ).
  ENDMETHOD.

  METHOD failing_hook_is_harmless.
    job->hook_error = NEW cx_sy_zerodivide( ).
    job->errors = VALUE #( ( transient( ) ) ).

    cl_abap_unit_assert=>assert_not_bound( execute( ) ).
    cl_abap_unit_assert=>assert_equals( act = job->calls exp = 2 ).

    " Also the final hook: the job fails with its own error, not with the one of the hook
    job->calls = 0.
    job->retry_enabled = abap_false.
    cl_abap_unit_assert=>assert_equals( act = execute( )->previous exp = job->errors[ 1 ] ).
  ENDMETHOD.

  METHOD no_waiting_without_delay.
    job->sleep_value_s = -5.
    job->errors = VALUE #( ( transient( ) ) ).

    cl_abap_unit_assert=>assert_not_bound( execute( ) ).
    cl_abap_unit_assert=>assert_initial( runtime->waits ).
  ENDMETHOD.

  METHOD delay_grows_up_to_limit.
    cl_abap_unit_assert=>assert_equals( act = job->get_exponential_delay( 1 )   exp = 120 ).
    cl_abap_unit_assert=>assert_equals( act = job->get_exponential_delay( 2 )   exp = 240 ).
    cl_abap_unit_assert=>assert_equals( act = job->get_exponential_delay( 3 )   exp = 480 ).
    cl_abap_unit_assert=>assert_equals( act = job->get_exponential_delay( 4 )   exp = 600 ).
    cl_abap_unit_assert=>assert_equals( act = job->get_exponential_delay( 100 ) exp = 600 ).
  ENDMETHOD.

  METHOD causes_are_logged.
    job->retry_enabled = abap_false.
    job->errors = VALUE #( ( NEW cx_sy_zerodivide( previous = NEW zcx_phoenix_stop_retry( reason = `Root cause` ) ) ) ).

    execute( ).

    cl_abap_unit_assert=>assert_true( log->contains( `E: CX_SY_ZERODIVIDE:*` ) ).
    cl_abap_unit_assert=>assert_true( log->contains( `E: ZCX_PHOENIX_STOP_RETRY: Root cause*` ) ).
  ENDMETHOD.

  METHOD job_message_names_error.
    job->errors = VALUE #( ( NEW zcx_phoenix_stop_retry( reason = `No customizing` ) ) ).

    cl_abap_unit_assert=>assert_char_cp( act = execute( )->get_text( )
                                         exp = `*LTD_JOB*1*No customizing*` ).
  ENDMETHOD.

  METHOD stop_reason_is_text.
    FINAL(with_reason) = NEW zcx_phoenix_stop_retry( reason = `My reason` ).

    cl_abap_unit_assert=>assert_equals( act = with_reason->get_text( ) exp = `My reason` ).
    cl_abap_unit_assert=>assert_not_initial( NEW zcx_phoenix_stop_retry( )->get_text( ) ).
  ENDMETHOD.

  METHOD broken_log_is_harmless.
    " Nothing to assert: an exception would fail the test
    FINAL(cut) = NEW lcl_bali_logger( external_id = `Test`
                                      object      = 'ZDOES_NOT_EXIST' ).
    cut->zif_phoenix_logger~add_text( text     = `Text`
                                      severity = if_bali_constants=>c_severity_information ).
  ENDMETHOD.
ENDCLASS.
