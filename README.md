# Phoenix: application jobs that retry

Phoenix is a small ABAP Cloud framework for application jobs that should survive temporary problems: a locked object, a service that is briefly unavailable, a timeout. You write the business logic in one method. Phoenix repeats it after an error, keeps failed attempts out of the database and writes a readable log.

```mermaid
flowchart LR
  A[Attempt 1] -- error --> R1[Roll back, log, wait] --> B[Attempt 2] -- success --> C[Commit, job finished]
  B -- error, no attempt left --> F[Roll back, log, job failed]
  A -- error that a retry cannot solve --> F
```

This repository is a reworked version of [legonmarian/abap-btp-phoenix-framework](https://github.com/legonmarian/abap-btp-phoenix-framework) by Natanael Marian. What was changed and why is in the [evaluation](docs/evaluation.md).

## Your first job

Create a class that inherits from `ZCL_PHOENIX_BASE` and redefine `process`:

```abap
CLASS zcl_my_job DEFINITION PUBLIC INHERITING FROM zcl_phoenix_base FINAL CREATE PUBLIC.
  PUBLIC SECTION.
    "! <p class="shorttext synchronized" lang="en">Company Code</p>
    DATA company_code TYPE zmy_company_code.        " becomes a job parameter

    METHODS zif_phoenix~process REDEFINITION.
ENDCLASS.

CLASS zcl_my_job IMPLEMENTATION.
  METHOD zif_phoenix~process.
    log_info( |Reading open items of { company_code }| ).
    " Business logic. Raise any exception to fail the attempt. Do not commit.
  ENDMETHOD.
ENDCLASS.
```

Press F9 in ADT to try it. The log appears in the console. To schedule it, create a job catalog entry and a job template for the class, as described in the [developer guide](docs/developer-guide.md#5-make-the-job-schedulable).

## Inherited job parameters

| Parameter | Default | Meaning |
|---|---|---|
| `RETRY_ENABLED` | `X` | Repeat after an error |
| `RETRY_COUNT` | 2 | Number of retries, so 2 means up to 3 attempts |
| `SLEEP_VALUE_S` | 120 | Seconds between two attempts |

## Documentation

| Read this | If you want to |
|---|---|
| [Developer guide](docs/developer-guide.md) | Write, test and schedule a job |
| [Operations guide](docs/operations-guide.md) | Install Phoenix, monitor jobs and find the cause of a failure |
| [Architecture](docs/architecture.md) | Understand or change the framework itself |
| [Evaluation](docs/evaluation.md) | See the review of the original, the changes, and when ABAP-PRC is the better choice |

The same rules are available as ABAP Doc: press F2 on `ZCL_PHOENIX_BASE` or `ZIF_PHOENIX`.

## Requirements

- SAP S/4HANA 2025 (SAP_BASIS 816), where this version was built and tested, see the [test status](docs/evaluation.md#test-status). It uses released APIs and the language version ABAP for Cloud Development only. SAP BTP ABAP Environment, the target of the original, has not been tested with this version.
- [abapGit](https://abapgit.org) to install it. See the [installation steps](docs/operations-guide.md#installation).

## Licence

The original repository does not state a licence, so its author keeps all rights to the original code. This repository does not grant a licence either. Ask the original author before you reuse or redistribute the code.
