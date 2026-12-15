CLASS lcx_service_unavailable DEFINITION INHERITING FROM cx_static_check FINAL.
  PUBLIC SECTION.
    METHODS if_message~get_text REDEFINITION.
ENDCLASS.

CLASS lcx_service_unavailable IMPLEMENTATION.
  METHOD if_message~get_text.
    result = `The demo service is not available`.
  ENDMETHOD.
ENDCLASS.
