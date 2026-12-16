"! Phoenix: log of one attempt
"!
"! Logging never changes the result of a job, therefore no method raises an exception.
INTERFACE zif_phoenix_logger PUBLIC.

  "! Add a text and save the log
  "!
  "! @parameter text     | Text of any length
  "! @parameter severity | One of if_bali_constants=>c_severity_*
  METHODS add_text IMPORTING !text    TYPE string
                             severity TYPE symsgty.

ENDINTERFACE.
