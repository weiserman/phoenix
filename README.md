# Phoenix: background jobs that recover on their own

Phoenix helps SAP background jobs get past temporary problems without anyone stepping in. When a job hits an error, Phoenix undoes the unfinished work, waits a moment and tries again. If the problem persists, the job fails clearly and says why.

## The problem

Many business processes depend on jobs that run in the background, often at night: posting documents, updating master data, exchanging data with other systems.

These jobs often fail for reasons that are gone a few minutes later:

- A colleague or another job is working on the same document, so it is locked.
- Another system is restarting or does not answer in time.
- The network is interrupted for a moment.

A standard job gives up at the first error. The consequences are bigger than the cause:

- **Work is left undone** until somebody notices, perhaps the next morning.
- **People spend time on routine restarts** and on finding out what happened.
- **Data can be incomplete** if the job stopped halfway and had already saved some of its changes.
- **Every team solves it differently**, or not at all, because each job needs its own error handling.

## What Phoenix does

![What Phoenix does: the job starts. If it works, the changes are saved and the job is finished. If not, the changes are undone and the error is logged. If another try is useful, Phoenix waits and starts the job again, otherwise the job fails with a clear reason.](docs/images/how-phoenix-works.svg)

| Without Phoenix | With Phoenix |
|---|---|
| One short interruption fails the job | The job tries again, by default up to two more times, two minutes apart |
| A failed job may leave half of its changes behind | The changes of a failed attempt are undone, and only a successful attempt is saved |
| Finding the cause takes a specialist | Every attempt has its own readable log in the *Application Jobs* app |
| Jobs fail the same way again when the data is wrong | A job can stop at once when trying again is pointless, for example because a setting is missing |
| Each job has its own error handling | All jobs behave the same way, and developers write only the business logic |

## An example

A nightly job sends delivery data to a carrier. At 02:00 the carrier's system is restarting.

- **Without Phoenix**, the job fails at 02:00. In the morning somebody finds the failed job, looks for the cause and starts it again. The carrier gets the data hours late.
- **With Phoenix**, the first attempt fails at 02:00 and the next one succeeds at 02:02. Nobody has to do anything, and the log shows what happened.

## When to use it

**Phoenix is a good fit** for scheduled jobs that are complete in one run and can fail because of temporary problems.

**Phoenix is not the right tool** in these cases:

- **The cause is permanent**, such as wrong data or a missing setting. Phoenix reports it, but somebody has to correct it.
- **Every document needs its own status and follow-up.** ABAP-PRC is the better choice, see the [comparison](docs/evaluation.md#phoenix-or-abap-prc).
- **The interruption lasts for hours.** Phoenix is made for waiting times of a few minutes.

Phoenix undoes changes in the SAP database. It cannot take back an email or a message that was already sent to another system, so jobs have to be designed with that in mind.

## Status

Phoenix runs on SAP S/4HANA 2025. Installation, automatic retries and the undoing of failed changes were tested there with scheduled jobs, see the [test results](docs/evaluation.md#test-status). This version has not been used in production yet, and SAP BTP has not been tested.

## Learn more

| Your role | Start here |
|---|---|
| Operations and support | [Operations guide](docs/operations-guide.md): install Phoenix, monitor jobs, find the cause of a failure |
| Developer | [Developer guide](docs/developer-guide.md): write, test and schedule a job |
| Architect | [Architecture](docs/architecture.md): how Phoenix works inside |
| Decision maker | [Evaluation](docs/evaluation.md): the review of the original project, the improvements and the alternatives |

Phoenix is based on [abap-btp-phoenix-framework](https://github.com/legonmarian/abap-btp-phoenix-framework) by Natanael Marian.
