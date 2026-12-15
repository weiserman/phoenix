CLASS lcx_commit_failed DEFINITION INHERITING FROM cx_static_check FINAL.
  PUBLIC SECTION.
    METHODS constructor IMPORTING details TYPE string.
    METHODS if_message~get_text REDEFINITION.

  PRIVATE SECTION.
    DATA details TYPE string.
ENDCLASS.

CLASS lcx_commit_failed IMPLEMENTATION.
  METHOD constructor ##ADT_SUPPRESS_GENERATION.
    super->constructor( ).
    me->details = details.
  ENDMETHOD.

  METHOD if_message~get_text.
    result = |The changes could not be saved. { details }|.
  ENDMETHOD.
ENDCLASS.


CLASS lcl_runtime DEFINITION FINAL.
  PUBLIC SECTION.
    INTERFACES lif_runtime.

    "! @parameter max_wait | Upper limit for one waiting time in seconds; 0 = no limit
    METHODS constructor IMPORTING max_wait TYPE i DEFAULT 0.

  PRIVATE SECTION.
    DATA max_wait TYPE i.

    METHODS get_texts IMPORTING reported      TYPE abp_behv_response_tab
                      RETURNING VALUE(result) TYPE string.
ENDCLASS.

CLASS lcl_runtime IMPLEMENTATION.
  METHOD constructor.
    me->max_wait = max_wait.
  ENDMETHOD.

  METHOD lif_runtime~commit.
    COMMIT ENTITIES RESPONSES FAILED FINAL(failed) REPORTED FINAL(reported).
    IF sy-subrc <> 0 OR failed IS NOT INITIAL.
      RAISE EXCEPTION NEW lcx_commit_failed( get_texts( reported ) ).
    ENDIF.

    " COMMIT ENTITIES does nothing without a RAP buffer. Plain SQL and update function
    " modules need COMMIT WORK; AND WAIT also reports a terminated update.
    COMMIT WORK AND WAIT.
    IF sy-subrc <> 0.
      RAISE EXCEPTION NEW lcx_commit_failed( `The update was terminated.` ).
    ENDIF.
  ENDMETHOD.

  METHOD lif_runtime~rollback.
    " Both are needed, for the same reason as in COMMIT
    ROLLBACK ENTITIES.
    ROLLBACK WORK.
  ENDMETHOD.

  METHOD lif_runtime~wait.
    FINAL(duration) = COND i( WHEN max_wait > 0 THEN nmin( val1 = seconds
                                                           val2 = max_wait )
                              ELSE seconds ).
    WAIT UP TO duration SECONDS.
  ENDMETHOD.

  METHOD get_texts.
    FIELD-SYMBOLS <entries> TYPE ANY TABLE.
    DATA message TYPE REF TO if_abap_behv_message.

    LOOP AT reported INTO FINAL(response) WHERE entries IS BOUND.
      ASSIGN response-entries->* TO <entries>.
      LOOP AT <entries> ASSIGNING FIELD-SYMBOL(<entry>).
        ASSIGN COMPONENT '%MSG' OF STRUCTURE <entry> TO FIELD-SYMBOL(<message>).
        IF sy-subrc <> 0.
          CONTINUE.
        ENDIF.
        message ?= <message>.
        IF message IS BOUND.
          result = condense( |{ result } { message->if_message~get_text( ) }| ).
        ENDIF.
      ENDLOOP.
    ENDLOOP.
  ENDMETHOD.
ENDCLASS.


"! Application log of one attempt, shown in the Application Jobs app
CLASS lcl_bali_logger DEFINITION FINAL.
  PUBLIC SECTION.
    INTERFACES zif_phoenix_logger.

    CONSTANTS log_object     TYPE cl_bali_header_setter=>ty_object    VALUE 'ZLOG_PHOENIX'.
    CONSTANTS log_subobject  TYPE cl_bali_header_setter=>ty_subobject VALUE 'PHOENIX_LOG'.
    CONSTANTS retention_days TYPE i VALUE 30.

    METHODS constructor IMPORTING external_id TYPE string
                                  object      TYPE cl_bali_header_setter=>ty_object DEFAULT log_object.

  PRIVATE SECTION.
    CONSTANTS max_length TYPE i VALUE 200.

    DATA log           TYPE REF TO if_bali_log.
    DATA attach_to_job TYPE abap_bool VALUE abap_true.

    METHODS save RAISING cx_bali_runtime.
ENDCLASS.

CLASS lcl_bali_logger IMPLEMENTATION.
  METHOD constructor.
    TRY.
        FINAL(header) = cl_bali_header_setter=>create( object      = object
                                                       subobject   = log_subobject
                                                       external_id = CONV #( external_id ) ).
        log = cl_bali_log=>create_with_header(
                  header->set_expiry( expiry_date = CONV #( cl_abap_context_info=>get_system_date( ) + retention_days ) ) ).
      CATCH cx_bali_runtime ##NO_HANDLER.
        " Without a log the job still has to do its work
    ENDTRY.
  ENDMETHOD.

  METHOD zif_phoenix_logger~add_text.
    IF log IS NOT BOUND.
      RETURN.
    ENDIF.

    TRY.
        DATA(rest) = text.
        DO.
          FINAL(length) = nmin( val1 = strlen( rest )
                                val2 = max_length ).
          log->add_item( cl_bali_free_text_setter=>create(
                             severity = severity
                             text     = CONV #( substring( val = rest
                                                           len = length ) ) ) ).
          rest = substring( val = rest
                            off = length ).
          IF rest IS INITIAL.
            EXIT.
          ENDIF.
        ENDDO.
        save( ).
      CATCH cx_bali_runtime ##NO_HANDLER.
        " Logging never changes the result of the job
    ENDTRY.
  ENDMETHOD.

  METHOD save.
    " Second database connection: the log survives the rollback of a failed attempt and a
    " short dump, and saving it never commits the data of the job.
    TRY.
        cl_bali_log_db=>get_instance( )->save_log_2nd_db_connection(
            log                        = log
            assign_to_current_appl_job = attach_to_job ).
      CATCH cx_bali_runtime INTO FINAL(error).
        IF attach_to_job = abap_false.
          RAISE EXCEPTION error.
        ENDIF.
        " Not running as application job: keep the log without the link to the job
        attach_to_job = abap_false.
        save( ).
    ENDTRY.
  ENDMETHOD.
ENDCLASS.


"! Writes to the ADT console (F9)
CLASS lcl_console_logger DEFINITION FINAL.
  PUBLIC SECTION.
    INTERFACES zif_phoenix_logger.

    METHODS constructor IMPORTING out TYPE REF TO if_oo_adt_classrun_out.

  PRIVATE SECTION.
    DATA out TYPE REF TO if_oo_adt_classrun_out.
ENDCLASS.

CLASS lcl_console_logger IMPLEMENTATION.
  METHOD constructor.
    me->out = out.
  ENDMETHOD.

  METHOD zif_phoenix_logger~add_text.
    out->write( |{ severity }: { text }| ).
  ENDMETHOD.
ENDCLASS.
