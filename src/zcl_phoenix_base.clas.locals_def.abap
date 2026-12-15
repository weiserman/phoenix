"! Everything the retry loop needs from the runtime environment. Tests replace it.
INTERFACE lif_runtime.
  METHODS commit RAISING cx_static_check.
  METHODS rollback.
  METHODS wait IMPORTING seconds TYPE i.
ENDINTERFACE.
