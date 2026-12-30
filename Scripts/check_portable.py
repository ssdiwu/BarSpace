"""Check completed tests against the reviewed portable set, independent of source layout."""
from collections import Counter
from pathlib import Path
import re
import runpy
import sys
import unittest
from unittest.mock import patch
import xml.etree.ElementTree as ET

EXPECTED = {
    "swift": (
        "BarSpaceTests.SamplingTests.differential()",
        "BarSpaceTests.SamplingTests.disablingAndSuspendingHaveDifferentEffectsOnTotals()",
        "BarSpaceTests.SamplingTests.cpu()",
    ),
    "test_build_number": (
        "NumberTests.test_counter_exhaustion_and_stale_input",
        "NumberTests.test_first_daily_and_earliest_next_stable",
        "NumberTests.test_invalid_or_ambiguous_source",
        "NumberTests.test_processes_never_allocate_the_same_number",
        "NumberTests.test_rejected_transitions_are_atomic",
        "NumberTests.test_two_tracks_share_a_counter",
        "ProductTests.test_each_component_and_each_slice",
    ),
    "test_signing": (
        "SigningTests.test_invalid_or_duplicate_local_team_never_falls_back",
        "SigningTests.test_local_team_prevents_shell_override",
        "SigningTests.test_longest_valid_identity_only_within_selected_team",
        "SigningTests.test_missing_config_allows_explicit_team",
    ),
}


def swift_results(paths):
    passed = {"run", "completed", "pass", "passed", "success", "ok"}
    counts = ("skipped", "errors", "failures", "disabled")
    statuses = ("status", "result")
    checked = {"tests", "classname", "name", *counts, *statuses}
    for path in paths:
        root = ET.parse(path).getroot()
        # Count the same xUnit elements with or without a namespace, across all files.
        for node in root.iter():
            node.tag = node.tag.rsplit("}", 1)[-1]
        if root.tag not in ("testsuite", "testsuites"):
            raise ValueError("expected a Swift xUnit report")
        for node in root.iter():
            if node.tag != "testsuite" and node.find("testcase") is not None:
                raise ValueError("Swift test case outside a test suite")
            if node.tag in ("skipped", "error", "failure"):
                raise ValueError("Swift reported skipped or failing tests")
            if node.tag not in ("testsuites", "testsuite", "testcase"):
                continue
            # Check qualified attributes too. Do not let attribute order
            # decide which value wins if two namespaces disagree.
            for key, value in list(node.attrib.items()):
                local = key.rsplit("}", 1)[-1]
                if local in checked and node.attrib.setdefault(local, value) != value:
                    raise ValueError(f"conflicting Swift xUnit attribute: {local}")
            if (any(node.get(key, "0") != "0" for key in counts)
                    or any(node.get(key, "run").lower() not in passed for key in statuses)):
                raise ValueError("Swift reported skipped or failing tests")
            if node.tag == "testsuite" or (node.tag == "testsuites" and "tests" in node.attrib):
                if node.get("tests") != str(len(node.findall(".//testcase"))):
                    raise ValueError("Swift test count disagrees with xUnit results")
            if node.tag == "testcase":
                yield node.get("classname", ""), node.get("name", "")


def is_test_record(line):
    # Older unittest logs have unmarked titles, e.g. "Version (0.1.5)".
    row = re.match(r"(\w+) \(([\w.]+)\) \.\.\. ", line)
    if not row:
        return False
    method, label = row.groups()
    parts = label.split(".")
    return (len(parts) >= 2 and all(part.isidentifier() for part in parts)
            and (parts[0] == "__main__" or method.startswith("test")
                 or method == "runTest" or (len(parts) >= 3 and parts[-1] == method)))


def python_results(path, count):
    log = Path(path).read_text(encoding="utf-8")
    summaries = list(re.finditer(r"^Ran (\d+) tests? in [0-9.]+s\n\n(.+)$", log, re.M))
    if (len(summaries) != 1 or summaries[0].groups() != (str(count), "OK")
            or log[summaries[0].end():].strip()):
        raise ValueError(f"expected {count} unittest results without skips or failures")
    # Legacy reports can omit the repeated method name. A second header is
    # never the optional description of an unfinished test.
    lines = iter(log[:summaries[0].start()].splitlines())
    for line in lines:
        if not line.strip("- "):
            continue
        row = re.fullmatch(r"(\w+) \(__main__\.(\w+)(?:\.\1)?\)(.*)", line)
        if not row:
            raise ValueError(f"invalid unittest result: {line}")
        method, cls, status = row.groups()
        if not status:
            description = next(lines, "").lstrip()
            if is_test_record(description) or not description.endswith(" ... ok"):
                raise ValueError(f"unfinished unittest result: {cls}.{method}")
        elif status != " ... ok":
            raise ValueError(f"{cls}.{method} did not pass: {status}")
        yield f"{cls}.{method}"


def require_exact(expected, actual):
    if actual != expected:
        missing = sorted((expected - actual).elements())
        extra = sorted((actual - expected).elements())
        raise ValueError(f"missing {missing}, unexpected or repeated {extra}")


def run_python(suite):
    # Run the original __main__ entry, preserving its exit code. Record real
    # unittest identities independently of verbose output and docstrings.
    started, passed = Counter(), Counter()

    class Result(unittest.TextTestResult):
        def getDescription(self, test):
            # Mark genuine titles even when they look exactly like another result.
            title = test.shortDescription() if self.descriptions else None
            if title:
                return str(test) + "\n    | " + " ".join(title.splitlines())
            return str(test)

        def startTest(self, test):
            started[unittest.TestCase.id(test)] += 1
            super().startTest(test)

        def addSuccess(self, test):
            passed[unittest.TestCase.id(test)] += 1
            super().addSuccess(test)

    script = str(Path(__file__).resolve().parents[1] / "Verification" / (suite + ".py"))
    expected = Counter("__main__." + name for name in EXPECTED[suite])
    with patch.object(sys, "argv", [script, "-v"]), patch.object(unittest.TextTestRunner, "resultclass", Result):
        try:
            runpy.run_path(script, run_name="__main__")
        except SystemExit as exit_status:
            if exit_status.code not in (None, 0):
                raise
    require_exact(expected, started)
    require_exact(expected, passed)


def check(suite, paths):
    expected = EXPECTED[suite]
    if suite == "swift":
        expected = [tuple(name.rsplit(".", 1)) for name in expected]
        actual = Counter(swift_results(paths))
    else:
        path, = paths
        actual = Counter(python_results(path, len(expected)))
    require_exact(Counter(expected), actual)


if __name__ == "__main__":
    name = sys.argv[1]
    try:
        if name == "run":
            name = sys.argv[2]
            run_python(name)
        else:
            check(name, sys.argv[2:])
    except (OSError, ET.ParseError, ValueError) as error:
        sys.exit(f"Portable check failed ({name}): {error}")
