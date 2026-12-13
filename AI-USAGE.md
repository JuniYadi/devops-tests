# AI usage disclosure

AI was used as an assistant to help with the harness/bootstrap, API and deployment work, troubleshooting, and documentation. In this work, the model served as an **AI assistant**; I do not claim to have used Copilot, Claude, Cursor, or other AI products because the available records contain no evidence that those tools were used.

## Representative prompts

The following user prompts were actual work instructions:

1. “ok kerjakan core dulu satu-satu, terus aku ingat ada tasks buat API Backend, buat aja pakai BUN + Hono , biar gampang karena formatnya mirip expressjs” — directing incremental implementation of CORE and an API using Bun + Hono.
   Translation: “Okay, work on the core first, one by one. Then I remembered there are tasks for the API backend; just build it using Bun + Hono, so it’s easier because the format is similar to ExpressJS.”
2. “ok gpp, delete cluster nya dan ikuti step requirmentnya” — asking for the cluster to be deleted and the process to follow the requirements.
   Translation: “Okay, no problem, delete the cluster and follow the requirement steps.”
3. “TASKS kasi id juga dong biar gampang track nya” — asking for task IDs to make tracking easier.
   Translation: “Please give the tasks IDs too, so they’re easier to track.”

## Incorrect AI output example and verification

Bootstrap once failed with the message `A container ... is not owned`: k3d recreated the tools container, but that container did not carry the ownership token used by bootstrap to prove that the resource belonged to it. The AI's initial explanation/implementation, which assumed the tools resource already had a token, did not match the observed behavior. The failure appeared during execution of `run-all.sh`; the fix was to change the k3d tools image so that a recreated container carries the ownership-token label, then recreate the cluster. A separate work note reports that `run-all.sh` succeeded twice after this change. This is a historical, second-hand result, not a claim of a current run or independently verified evidence in this submission.

I treat AI output as advice that must be compared with the specification, source, scripts, and observed behavior. This documentation does not claim success unsupported by runtime evidence.
