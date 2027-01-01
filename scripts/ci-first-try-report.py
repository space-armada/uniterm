#!/usr/bin/env python3
"""Report how a pull request's CI run ends on its first attempt, and what failed.

It reads GitHub's records of the `ci` workflow's pull request runs created inside a window. Answers are
kept under .build and read once. A finished run's jobs and logs never change. GitHub stops serving old
job logs, so a window measured late names fewer failing tests than one measured at the time.

Only full runs count. CI marks each test job of a run that chose a subset of the tests, and those runs
are counted apart and left out of the figures.

The unit is a run, which is one push to a pull request. Its first try is attempt 1. A rerun of the
same commit is a later attempt of the same run. A failure fixed by a new push is a new run.

A first try passed, got no runner for a job, ran and failed, or was cancelled by a newer push. GitHub
ends the last two of these and a job past its time limit alike, as cancelled, and only the job's
annotations say which it was. A test is named only for its own failure, so a job cut off as a whole
names none of the tests it was running.
"""

import argparse
import collections
import json
import os
import re
import statistics
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PACKAGE = os.path.join(ROOT, "Packages", "UnitermKit")

FAILED = ("failure", "timed_out")

# What GitHub attaches to a job it ends as cancelled.
NO_RUNNER = "The job was not acquired by Runner"
NEWER_PUSH = "Canceling since a higher priority waiting request"
TIME_LIMIT = "The job has exceeded the maximum execution time of"

# The rows of a first try. A run goes in the first row that fits, in the order first_try_row asks.
PASSED, UNSTARTED, FAILED_ROW, PUSHED = "passed", "no runner", "ran and failed", "cancelled by a push"
NO_ROW = "none of those four"

# A pull request's code decides what its job logs hold, so a log can carry terminal control sequences.
# Everything from a log or from GitHub that the report prints passes through plain() first.
CONTROL = re.compile(r"[\x00-\x08\x0b-\x1f\x7f-\x9f]")

# A test's own failure: an assertion, or passing the limit for one test. xcodebuild says the latter of a
# UI test, and run-swift-tests.sh of a package test.
FAILED_TEST = re.compile(
    r"Test Case '-\[(\S+) (\S+)\]' (?:failed|exceeded execution time allowance)"
    r"|error: -\[(\S+) (\S+)\]"
    r"|run-swift-tests: -\[(\S+) (\S+)\] has run for "
)
# A test in the list xcodebuild prints under "Failing tests:", after the log's timestamp.
LISTED_TEST = re.compile(r"(?:\S+Z)?\s+(?:\w+\.)*?(\w+)\.(\w+)\(\)\s*")
TEST_CASE = re.compile(r"Test Case '-\[(\S+) (\S+)\]' (started|passed|failed|skipped)")
# swift test's line for a test process that a signal ended.
PROCESS_DIED = re.compile(r"error: (?:Process .* e|E)xited with unexpected signal code (\d+)")
# SIGINT and SIGTERM ask a process to stop, as a cancelled or cut-off job does, so no test is to blame.
ASKED_TO_STOP = ("2", "15")


def parse_args():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    now = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    parser.add_argument("--since", required=True, help="start of the window, as 2026-12-01T00:00:00Z")
    parser.add_argument("--until", default=now, help="end of the window, as 2026-12-05T19:08:00Z. Defaults to now")
    parser.add_argument("--repo", default="space-armada/uniterm")
    parser.add_argument("--cache", default=os.path.join(ROOT, ".build", "ci-first-try-report"))
    parser.add_argument("--gh", default="gh")
    return parser.parse_args()


class GitHub:
    def __init__(self, args):
        self.gh = args.gh
        self.repo = args.repo
        self.cache = args.cache
        self.escapes_flag = self.knows_escapes_flag()
        os.makedirs(self.cache, exist_ok=True)

    def knows_escapes_flag(self):
        """Whether this gh has --allow-escape-sequences, which gh 2.108 needs to print a CI log.

        An older gh fails when it is passed the flag, and a gh whose help fails counts as one that
        does not know it.
        """
        try:
            out = subprocess.run([self.gh, "api", "--help"], capture_output=True)
        except OSError:
            return False
        return out.returncode == 0 and b"--allow-escape-sequences" in out.stdout + out.stderr

    def call(self, path, log=False):
        """Only a log read takes the escape flag, after the path."""
        command = [self.gh, "api", f"repos/{self.repo}/{path}"]
        if log and self.escapes_flag:
            command.append("--allow-escape-sequences")
        return subprocess.run(command, capture_output=True)

    def json(self, path, cache_name=None):
        file = os.path.join(self.cache, cache_name) if cache_name else None
        if file and os.path.exists(file):
            return json.load(open(file))

        out = self.call(path)
        if out.returncode != 0:
            sys.exit(f"Could not read {path} from GitHub: {plain(out.stderr.decode(errors='replace')[:200])}")

        value = json.loads(out.stdout)
        if file:
            json.dump(value, open(file, "w"))
        return value

    def log(self, job):
        """A job's log, or None when GitHub no longer serves it."""
        file = os.path.join(self.cache, f"log-{job}.txt")
        if not os.path.exists(file):
            out = self.call(f"actions/jobs/{job}/logs", log=True)
            if out.returncode != 0:
                return None
            open(file, "wb").write(out.stdout)
        return plain(open(file, errors="replace").read())


def plain(text):
    """The text with each control character, an escape among them, replaced by a question mark."""
    return CONTROL.sub("?", str(text).replace("\r\n", "\n"))


def moment(text):
    return datetime.fromisoformat(text.replace("Z", "+00:00"))


def summary(values):
    if not values:
        return "none"
    ordered = sorted(values)
    p90 = ordered[min(len(ordered) - 1, int(0.9 * len(ordered)))]
    return f"median {statistics.median(ordered):.1f}, p90 {p90:.1f}, n={len(ordered)}"


def list_runs(github, since, until):
    runs = []
    page = 1
    while True:
        # The window is never cached, because a run inside it may still have been in progress.
        found = github.json(
            f"actions/runs?event=pull_request&status=completed&created={since}..{until}&per_page=100&page={page}"
        )["workflow_runs"]
        if not found:
            break
        runs += [run for run in found if run["name"] == "ci"]
        page += 1
    return sorted(runs, key=lambda run: run["created_at"])


def fresh_jobs(github, run):
    """The jobs each attempt ran itself, one list per attempt.

    A rerun of the failed jobs lists the jobs it carried over again, with a new id and the attempt's
    own number. Only their name and times stay the same, so those identify them.
    """
    seen = set()
    attempts = []
    for attempt in range(1, run["run_attempt"] + 1):
        listed = github.json(
            f"actions/runs/{run['id']}/attempts/{attempt}/jobs?per_page=100", f"jobs-{run['id']}-{attempt}.json"
        )["jobs"]

        fresh = []
        for job in listed:
            key = (job["name"], job["started_at"], job["completed_at"])
            if key in seen or job["conclusion"] == "skipped" or not job["completed_at"]:
                continue
            seen.add(key)

            job["minutes"] = (moment(job["completed_at"]) - moment(job["started_at"])).total_seconds() / 60
            job["macos"] = any("macos" in label or "getmac" in label for label in job["labels"])
            # A job cancelled before it got a runner used no machine.
            job["ran"] = job["conclusion"] != "cancelled" or bool(job.get("runner_id") or job.get("steps"))

            # The first listing of a job is the one that holds its annotations.
            said = cancellation(github, job) if job["conclusion"] == "cancelled" and job["name"] != "ci" else []
            job["unstarted"] = not job["ran"] and any(NO_RUNNER in message for message in said)
            job["pushed"] = any(NEWER_PUSH in message for message in said)
            job["failed"] = job["conclusion"] in FAILED or any(message.startswith(TIME_LIMIT) for message in said)
            fresh.append(job)
        attempts.append(fresh)
    return attempts


def cancellation(github, job):
    """The messages GitHub attached to a cancelled job."""
    listed = github.json(f"check-runs/{job['id']}/annotations?per_page=100", f"annotations-{job['id']}.json")
    return [annotation["message"] or "" for annotation in listed]


def first_try_row(jobs):
    """The row of an attempt 1. The ci job only gathers the others' results, so alone it says nothing."""
    others = [job for job in jobs if job["name"] != "ci"]
    if any(job["failed"] for job in others):
        return FAILED_ROW
    if any(job["unstarted"] for job in others):
        return UNSTARTED
    if any(job["pushed"] for job in others):
        return PUSHED
    if all(job["conclusion"] == "success" for job in jobs):
        return PASSED
    return NO_ROW


def wall_minutes(jobs):
    if not jobs:
        return 0
    start = min(moment(job["started_at"]) for job in jobs)
    end = max(moment(job["completed_at"]) for job in jobs)
    return (end - start).total_seconds() / 60


def short(name):
    return name.split(".")[-1]


def failing_tests(log):
    """The tests a job's log names for their own failure.

    Besides the failed ones, that is a test that started, never finished, and was running when its
    process died. A test still running when its whole step or job ended is not named.
    """
    tests, finished, died = set(), set(), set()
    running, listing = None, False

    for line in log.split("\n"):
        if listing:
            listed = LISTED_TEST.fullmatch(line)
            if listed:
                tests.add(f"{listed.group(1)}/{listed.group(2)}")
                continue
        listing = line.rstrip().endswith("Failing tests:")

        for match in FAILED_TEST.finditer(line):
            suite, test = (group for group in match.groups() if group)
            tests.add(f"{short(suite)}/{test}")

        case = TEST_CASE.search(line)
        if case:
            name = f"{short(case.group(1))}/{case.group(2)}"
            if case.group(3) == "started":
                running = name
            else:
                finished.add(name)
                running = None

        death = PROCESS_DIED.search(line)
        if death and death.group(1) not in ASKED_TO_STOP and running:
            died.add(running)
            running = None

    return tests | (died - finished)


# ci-select.py and check-helper-launches.py load PACKAGE, package_targets, and reach_of from this
# script, though the report itself does not call the two functions.
def package_targets():
    """Each target of the package manifest: its kind, the targets it names, and its folder."""
    source = open(os.path.join(PACKAGE, "Package.swift")).read()
    targets = {}

    def closing(text, start, opener, closer):
        depth, at = 1, start
        while depth:
            depth += {opener: 1, closer: -1}.get(text[at], 0)
            at += 1
        return at - 1

    for match in re.finditer(r"\.(target|testTarget|executableTarget|binaryTarget)\(", source):
        body = source[match.end() : closing(source, match.end(), "(", ")")]
        name = re.search(r'name:\s*"([^"]+)"', body).group(1)

        names = []
        listed = re.search(r"dependencies:\s*\[", body)
        if listed:
            inner = body[listed.end() : closing(body, listed.end(), "[", "]")]
            names = re.findall(r'"([^"]+)"', re.sub(r"\.product\([^)]*\)", "", inner))

        kind = match.group(1)
        path = re.search(r'path:\s*(?:"([^"]+)"|(\w+))', body)
        if path and path.group(2):
            # A path the manifest holds in a constant, such as a binary target's.
            path = re.search(rf'\blet {path.group(2)}\s*=\s*"([^"]+)"', source)
        folder = path.group(1) if path else ("Tests/" if kind == "testTarget" else "Sources/") + name
        targets[name] = (kind, names, folder)
    return targets


def reach_of(targets, name):
    seen = {name}
    stack = [name]
    while stack:
        for dependency in targets[stack.pop()][1]:
            if dependency in targets and dependency not in seen:
                seen.add(dependency)
                stack.append(dependency)
    return seen


def main():
    args = parse_args()
    github = GitHub(args)

    runs = list_runs(github, args.since, args.until)
    with ThreadPoolExecutor(6) as pool:
        attempts_of = dict(zip((run["id"] for run in runs), pool.map(lambda run: fresh_jobs(github, run), runs)))

    # The attempt that first reaches the test jobs can be a rerun, so every attempt is asked.
    def every_job(run):
        return [job for attempt in attempts_of[run["id"]] for job in attempt]

    subsets = [run for run in runs if any("subset" in job["name"] for job in every_job(run))]
    runs = [run for run in runs if run not in subsets]
    reached = [run for run in runs if any(job["name"].startswith("app") and job["ran"] for job in every_job(run))]

    # A run that only changed documents skips the test jobs with nothing lost, so it is not counted.
    never_started = [
        run for run in runs if run not in reached and any(job["conclusion"] != "success" for job in every_job(run))
    ]
    runs = reached
    if not runs:
        sys.exit("No pull request run in the window ran the full test jobs.")

    row_of = {run["id"]: first_try_row(attempts_of[run["id"]][0]) for run in runs}
    rows = collections.Counter(row_of.values())
    green = [run for run in runs if run["conclusion"] == "success"]
    clean = [run for run in green if run["run_attempt"] == 1]
    rerun_green = [run for run in green if run["run_attempt"] > 1]
    failed_first = [run for run in runs if row_of[run["id"]] == FAILED_ROW]
    failed_then_passed = [run for run in failed_first if run["conclusion"] == "success"]

    # The real failure rate covers the first tries that could be judged, which are those where no job
    # was cancelled before it got a runner.
    judged = [
        run for run in runs
        if row_of[run["id"]] in (PASSED, FAILED_ROW) and all(job["ran"] for job in attempts_of[run["id"]][0])
    ]
    real = sum(1 for run in judged if row_of[run["id"]] == FAILED_ROW)

    print(f"Window: {args.since} to {args.until}")
    print(f"Pull request runs that ran the test jobs: {len(runs)}")
    if subsets:
        print(f"  left out, since they ran a subset of the tests: {len(subsets)}")
    if never_started:
        print(f"  left out, since their test jobs never started: {len(never_started)}")
    print(f"  ended: {dict(collections.Counter(plain(run['conclusion']) for run in runs))}")
    print("  first tries:")
    for row in (PASSED, UNSTARTED, FAILED_ROW, PUSHED, NO_ROW):
        if rows[row] or row != NO_ROW:
            print(f"    {row}: {rows[row]} of {len(runs)} ({rows[row] / len(runs):.0%})")
    rate = f" ({real / len(judged):.0%})" if judged else ""
    print(f"  real failures: {real} of the {len(judged)} first tries where every job got a runner{rate}")
    print(f"  failed, then passed on a rerun of the same commit: {len(failed_then_passed)} "
          f"({len(failed_then_passed) / len(runs):.0%})")
    print(f"  attempts of the runs that ended green: {sorted(collections.Counter(run['run_attempt'] for run in green).items())}")

    print("\nMinutes:")
    print(f"  wall time of a run that passed first try: {summary([wall_minutes(attempts_of[run['id']][0]) for run in clean])}")
    macos = [sum(job["minutes"] for job in attempts_of[run["id"]][0] if job["macos"]) for run in clean]
    print(f"  macOS runner minutes of a run that passed first try: {summary(macos)}")
    for prefix in ("package", "app"):
        passed = [
            job["minutes"]
            for run in runs
            for attempt in attempts_of[run["id"]]
            for job in attempt
            if job["name"].startswith(prefix) and job["conclusion"] == "success"
        ]
        print(f"  a passing `{prefix}` job: {summary(passed)}")

    # A rerun in which only the gathering job got a runner reran nothing.
    reruns = [
        [job for job in attempt if job["ran"]]
        for run in runs
        for attempt in attempts_of[run["id"]][1:]
        if any(job["ran"] and job["name"] != "ci" for job in attempt)
    ]
    print(f"  wall time of one rerun: {summary([wall_minutes(attempt) for attempt in reruns])}")
    print(f"  macOS runner minutes of one rerun: {summary([sum(job['minutes'] for job in attempt if job['macos']) for attempt in reruns])}")
    to_green = [wall_minutes([job for attempt in attempts_of[run["id"]] for job in attempt]) for run in rerun_green]
    print(f"  first start to green, for a run that needed a rerun: {summary(to_green)}")

    every = [job for run in runs for job in every_job(run) if job["macos"] and job["ran"]]
    total = sum(job["minutes"] for job in every)
    in_reruns = sum(job["minutes"] for attempt in reruns for job in attempt if job["macos"])
    in_failed = sum(job["minutes"] for job in every if job["failed"])
    shares = f", {in_reruns / total:.0%} in reruns, {in_failed / total:.0%} in jobs that failed" if total else ""
    print(f"  macOS runner minutes: {total:.0f}{shares}")

    # Which tests failed, and on how many branches.
    failed_jobs = [
        (run, job)
        for run in runs
        for attempt in attempts_of[run["id"]]
        for job in attempt
        if job["failed"] and job["name"] != "ci"
    ]
    with ThreadPoolExecutor(6) as pool:
        logs = list(pool.map(lambda pair: github.log(pair[1]["id"]), failed_jobs))

    jobs_of = collections.Counter()
    branches_of = collections.defaultdict(set)
    tests_of_run = collections.defaultdict(set)
    unnamed_runs = set()
    unread = 0

    for (run, job), log in zip(failed_jobs, logs):
        if log is None:
            unread += 1
            unnamed_runs.add(run["id"])
            continue
        tests = failing_tests(log)
        if not tests:
            unnamed_runs.add(run["id"])
        for test in tests:
            jobs_of[test] += 1
            branches_of[test].add(run["head_branch"])
            tests_of_run[run["id"]].add(test)

    print(f"\nFailed jobs: {len(failed_jobs)}, of which {unread} have a log GitHub no longer serves")
    print(f"Distinct failing tests: {len(jobs_of)}")
    print("Tests that failed on two or more branches, as failed jobs and branches:")
    for test, count in jobs_of.most_common():
        if len(branches_of[test]) >= 2:
            print(f"  {count:3} {len(branches_of[test]):3}  {test}")

    # A failed first try is a proven flake when the same commit later passed. It is a likely flake
    # when every test it failed also failed on another branch. The rest failed a test only their own
    # branch failed, or a job that named no test.
    proven, likely, own = len(failed_then_passed), 0, 0
    for run in failed_first:
        tests = tests_of_run[run["id"]]
        if run["conclusion"] == "success":
            continue
        if tests and run["id"] not in unnamed_runs and all(len(branches_of[test]) >= 2 for test in tests):
            likely += 1
        else:
            own += 1
    print(f"\nThe {len(failed_first)} failed first tries:")
    print(f"  proven flake, the same commit passed on a rerun: {proven}")
    print(f"  likely flake, every failing test also failed on another branch: {likely}")
    print(f"  the branch's own failure, or a job that named no test: {own}")

    print("\nFor the share of package test time a narrower run would skip over recent merged pull requests, run:")
    print("  python3 scripts/ci-select.py replay")


if __name__ == "__main__":
    main()
