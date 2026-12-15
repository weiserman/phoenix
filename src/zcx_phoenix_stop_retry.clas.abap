"! <p class="shorttext synchronized" lang="en">Phoenix: fail the job without further attempts</p>
"!
"! Three ways to raise it:
"! <ul>
"! <li>With a text: RAISE EXCEPTION NEW zcx_phoenix_stop_retry( reason = `Customizing is missing` )</li>
"! <li>With a message: RAISE EXCEPTION TYPE zcx_phoenix_stop_retry MESSAGE e001(zmy_messages)</li>
"! <li>As wrapper: RAISE EXCEPTION NEW zcx_phoenix_stop_retry( previous = error )</li>
"! </ul>
CLASS zcx_phoenix_stop_retry DEFINITION
  PUBLIC
  INHERITING FROM cx_static_check
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES if_t100_message.
    INTERFACES if_t100_dyn_msg.

    "! <p class="shorttext synchronized" lang="en">Text without a message class</p>
    DATA reason TYPE string READ-ONLY.

    METHODS constructor IMPORTING textid    LIKE if_t100_message=>t100key OPTIONAL
                                  !previous LIKE previous OPTIONAL
                                  reason    TYPE string OPTIONAL.

    METHODS if_message~get_text REDEFINITION.

  PROTECTED SECTION.
  PRIVATE SECTION.
ENDCLASS.



CLASS zcx_phoenix_stop_retry IMPLEMENTATION.

  METHOD constructor ##ADT_SUPPRESS_GENERATION.
    super->constructor( previous = previous ).
    me->reason = reason.
    CLEAR me->textid.
    IF textid IS INITIAL.
      if_t100_message~t100key = if_t100_message=>default_textid.
    ELSE.
      if_t100_message~t100key = textid.
    ENDIF.
  ENDMETHOD.


  METHOD if_message~get_text.
    IF reason IS NOT INITIAL.
      result = reason.
    ELSE.
      result = super->if_message~get_text( ).
    ENDIF.
  ENDMETHOD.

ENDCLASS.
