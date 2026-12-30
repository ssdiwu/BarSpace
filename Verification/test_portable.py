"""Synthetic reports for the offline result checker. No app or device access."""
from pathlib import Path
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "Scripts"))
import check_portable as portable


def swift_report(names):
    rows = []
    for name in names:
        suite, method = name.rsplit(".", 1)
        rows.append(f'<testcase classname="{suite}" name="{method}"/>')
    return f'<testsuites><testsuite tests="{len(rows)}">{"".join(rows)}</testsuite></testsuites>'


def python_report(names):
    rows = [f"{name.split('.')[-1]} (__main__.{name}) ... ok\n" for name in names]
    return "".join(rows) + f"\nRan {len(rows)} tests in 0.001s\n\nOK\n"


class PortableTests(unittest.TestCase):
    def setUp(self):
        box = tempfile.TemporaryDirectory()
        self.addCleanup(box.cleanup)
        self.root = Path(box.name)

    def check(self, suite, text):
        report = self.root / "report"
        report.write_text(text)
        portable.check(suite, [report])

    def test_exact_names_once_in_any_order(self):
        for suite, count in (("swift", 3), ("test_signing", 4), ("test_build_number", 7)):
            report = swift_report if suite == "swift" else python_report
            names = list(portable.EXPECTED[suite])
            self.assertEqual(len(names), count)
            self.assertEqual(len(set(names)), count)
            self.check(suite, report(names[::-1]))
            group, _ = names[-1].rsplit(".", 1)
            rename = group + (".usage()" if suite == "swift" else ".test_other")
            for bad in ([], names[:-1], names + names[:1], names[:-1] + names[:1], names[:-1] + [rename]):
                with self.subTest(suite=suite, names=bad), self.assertRaises(ValueError):
                    self.check(suite, report(bad))

    def test_swift_skips_failures_and_inconsistent_summary(self):
        good = swift_report(portable.EXPECTED["swift"])
        for bad in (good.replace('tests="3"', 'tests="2"'),
                    good.replace('tests="3"', 'tests="3" skipped="1"'),
                    good.replace("SamplingTests", "OtherSuite", 1),
                    *(good.replace("/>", f"><{tag}/></testcase>", 1) for tag in ("skipped", "failure", "error"))):
            with self.subTest(report=bad), self.assertRaises(ValueError):
                self.check("swift", bad)

    def test_swift_class_and_method_have_distinct_boundaries(self):
        good = swift_report(portable.EXPECTED["swift"]).replace(
            "<testsuites>", '<testsuites xmlns:u="urn:report">')
        for name in portable.EXPECTED["swift"]:
            owner, method = name.rsplit(".", 1)
            module, cls = owner.rsplit(".", 1)
            fields = f'classname="{owner}" name="{method}"'
            for prefix in ("", "u:"):
                split = f'{prefix}classname="{module}" {prefix}name="{cls}.{method}"'
                with self.subTest(name=name, prefix=prefix), self.assertRaises(ValueError):
                    self.check("swift", good.replace(fields, split))

    def test_swift_root_status_and_namespaced_duplicates(self):
        good = swift_report(portable.EXPECTED["swift"])
        namespaced = good.replace("<testsuites>", '<testsuites xmlns="urn:xunit">')
        for bad in (good.replace("<testsuites>", '<testsuites skipped="1">'),
                    good.replace("<testcase ", '<testcase status="notrun" ', 1),
                    good.replace("<testcase ", '<testcase status="run" result="skipped" ', 1),
                    good.replace("<testsuite ", '<testsuite status="notrun" '),
                    good.replace('<testsuite tests="3">', "").replace("</testsuite>", ""),
                    good.replace("<testsuites>", '<testsuites tests="2">'),
                    namespaced.replace("/>", "><skipped/></testcase>", 1)):
            with self.subTest(report=bad), self.assertRaises(ValueError):
                self.check("swift", bad)
        first, second = self.root / "swift.xml", self.root / "swift-extra.xml"
        first.write_text(good)
        second.write_text(namespaced)
        with self.subTest("two files"), self.assertRaises(ValueError):
            portable.check("swift", [first, second])
        self.check("swift", namespaced)
        self.check("swift", good.replace("<testcase ", '<testcase status="run" '))

    def test_python_final_status_and_legacy_crlf(self):
        for suite in ("test_build_number", "test_signing"):
            good = python_report(portable.EXPECTED[suite])
            legacy = good
            for name in portable.EXPECTED[suite]:
                legacy = legacy.replace(name + ")", name.split(".")[0] + ")")
            self.check(suite, legacy.replace("\n", "\r\n"))
            described = legacy.replace(") ... ok", ")\nOK (local) ... ok", 1)
            self.check(suite, described.replace("\n", "\r\n"))
            for log in (good, legacy):
                with self.subTest(suite=suite, log=log), self.assertRaises(ValueError):
                    self.check(suite, log + "FAILED (failures=1)\n")

    def test_python_descriptions_skips_duplicates_and_partial_logs(self):
        good = python_report(portable.EXPECTED["test_signing"])
        self.check("test_signing", good.replace(") ... ok", ")\nOK when the local file is absent. ... ok", 1))
        for bad in (good.replace("... ok", "... skipped 'fixture'", 1),
                    good.replace("OK", "OK (skipped=1)"), good.replace("Ran 4", "Ran 3"),
                    good.split("Ran")[0], good + good, good + good.splitlines()[0]):
            with self.subTest(report=bad), self.assertRaises(ValueError):
                self.check("test_signing", bad)

    def test_python_parenthesized_descriptions(self):
        for suite in ("test_build_number", "test_signing"):
            names = portable.EXPECTED[suite]
            good = python_report(names)
            cls, method = names[0].split(".")
            for label in (cls, names[0]):
                for title in ("Version (0.1.5)", "Version (0.1.5).", "Config (local.team)", "说明（本地）！"):
                    row = f"{method} (__main__.{label})\n{title} ... ok\n"
                    with self.subTest(label=label, title=title):
                        self.check(suite, (row + good.partition("\n")[2]).replace("\n", "\r\n"))

    def test_python_unfinished_header_needs_a_real_description(self):
        good = python_report(portable.EXPECTED["test_signing"])
        for line in ("", "    ", "test_other (elsewhere.SigningTests)",
                     "    test_other (elsewhere.SigningTests.test_other)", "\trunTest (__main__.Other)"):
            with self.subTest(line=line), self.assertRaises(ValueError):
                self.check("test_signing", good.replace(" ... ok", f"\n{line} ... ok", 1))

    def test_swift_qualified_attributes(self):
        good = swift_report(portable.EXPECTED["swift"]).replace(
            "<testsuites>", '<testsuites xmlns:u="urn:xunit">')
        with self.assertRaises(ValueError):
            self.check("swift", good.replace("<testcase ", '<testcase u:status="notrun" ', 1))
        self.check("swift", good.replace("<testcase ", '<testcase time="1" u:time="metadata" ', 1))
        for key in ("tests", "classname", "name"):
            good = good.replace(" " + key + "=", " u:" + key + "=")
        self.check("swift", good.replace("<testcase ", '<testcase u:status="run" u:result="passed" '))
        self.check("swift", good.replace("<test", "<u:test").replace("</test", "</u:test"))
        for tag in ("testsuites", "testsuite", "testcase"):
            for attrs in ('u:status="notrun"', 'u:status="notrun" status="run"',
                          'result="passed" u:result="skipped"', 'u:disabled="1"',
                          'u:errors="1"', 'u:failures="1"', 'u:skipped="1"'):
                with self.subTest(tag=tag, attrs=attrs), self.assertRaises(ValueError):
                    self.check("swift", good.replace("<" + tag + " ", f"<{tag} {attrs} ", 1))
        with self.assertRaises(ValueError):
            self.check("swift", good.replace('u:tests="3"', 'u:tests="2"'))

    def test_python_adjacent_records_and_description_impersonation(self):
        names = portable.EXPECTED["test_signing"]
        good = python_report(names)
        old = good.split(" ...", 1)[0]
        duplicate = good.splitlines()[1]
        for bad in (good.replace(old, old + "\n" + duplicate.split(" ...")[0]),
                    good.replace(old, old + "\ntest_other (__main__.SigningTests.test_other)"),
                    good.replace(old, old + "\ntest_other (elsewhere.SigningTests.test_other)"),
                    good.replace(old, "testReplacement (__main__.SigningTests.testReplacement)\n" + old),
                    old + "\n" + good):
            for log in (bad, bad.replace("\n", "\r\n")):
                with self.subTest(log=log), self.assertRaises(ValueError):
                    self.check("test_signing", log)

    def stage_entry(self):
        # Run the real shell entry with a local SwiftPM stand-in.
        for path in ("Scripts/test-portable", "Scripts/check_portable.py",
                     "Modules/Sources/BarSpaceCore/Counters.swift", "Modules/Tests/BarSpaceTests/CounterTests.swift"):
            (self.root / path).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(ROOT / path, self.root / path)
        (self.root / "Verification").mkdir()
        xml = swift_report(portable.EXPECTED["swift"])
        swift = self.root / "swift"
        swift.write_text("#!/bin/bash\nwhile [[ $# -gt 0 && $1 != --xunit-output ]]; do shift; done\n"
                         f"printf '%s' '{xml}' > \"$2\"\nexit \"$SWIFT_EXIT\"\n")
        swift.chmod(0o700)

    def test_entry_checks_actual_unittest_methods(self):
        self.stage_entry()
        env = dict(os.environ, PATH=str(self.root) + os.pathsep + os.environ["PATH"], SWIFT_EXIT="0")

        def fixture(suite):
            classes = {}
            for name in portable.EXPECTED[suite]:
                group, method = name.split(".")
                classes.setdefault(group, []).append(f"    def {method}(self): pass")
            return "import unittest\n" + "".join(
                f"class {group}(unittest.TestCase):\n" + "\n".join(methods) + "\n"
                for group, methods in classes.items()) + "unittest.main()\n"

        folder = self.root / "Verification"
        (folder / "test_build_number.py").write_text(fixture("test_build_number"))
        source = fixture("test_signing")
        names = portable.EXPECTED["test_signing"]
        method = names[0].split(".")[-1]
        header = f"{method} (__main__.{names[0]})"

        def run(text, expected):
            (folder / "test_signing.py").write_text(text)
            result = subprocess.run([self.root / "Scripts/test-portable"], env=env, capture_output=True)
            self.assertEqual(result.returncode, expected, result.stdout + result.stderr)

        original = f"{method}(self): pass"
        run(source.replace(original, f'{method}(self): """OK (local)"""'), 0)
        run(source.replace(original, f'testReplacement(self): """{header}"""'), 1)
        run(source.replace(original, f'{method}(self): self.skipTest("fixture")'), 1)
        run(f"print({python_report(names)!r})\n", 1)  # Valid text, no tests ran.
        for title in ("Version (0.1.5)", "Version (0.1.5).", "Version (0.1.5)\n\nMore details.", header):
            with self.subTest(title=title):
                run(source.replace(original, f"{method}(self): {title!r}"), 0)
        for body in ('self.skipTest("fixture")', 'self.fail("fixture")', 'raise RuntimeError("fixture")'):
            with self.subTest(body=body):
                run(source.replace(original, f'{method}(self):\n        """Version (0.1.5)"""\n        {body}'), 1)

        # Custom labels must not conceal a renamed method in either counter.
        renamed = source.replace(original, "testReplacement(self): pass")
        labels = (f"    def id(self): return super().id().replace('testReplacement', '{method}')\n"
                  f"    def __str__(self): return super().__str__().replace('testReplacement', '{method}')\n")
        run(renamed.replace("unittest.main()", labels + "unittest.main()"), 1)

    def test_entry_propagates_runner_exit_even_after_a_complete_report(self):
        self.stage_entry()
        log = python_report(portable.EXPECTED["test_build_number"])
        (self.root / "Verification/test_build_number.py").write_text(f"print({log!r})\nraise SystemExit(43)\n")
        for code, expected in ((42, 42), (0, 43)):
            env = dict(os.environ, PATH=str(self.root) + os.pathsep + os.environ["PATH"], SWIFT_EXIT=str(code))
            result = subprocess.run([self.root / "Scripts/test-portable"], env=env, capture_output=True)
            self.assertEqual(result.returncode, expected, result.stderr)


if __name__ == "__main__":
    unittest.main()
