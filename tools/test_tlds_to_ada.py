#!/usr/bin/env python3
#  Copyright (C) 2026 Aldo Nicolas Bruno
#  SPDX-License-Identifier: Apache-2.0
"""Tests for tools/tlds_to_ada.py."""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import tlds_to_ada  # noqa: E402

SAMPLE = """# Version 2026111900, Last Updated Thu Nov 19 07:07:01 2026 UTC
COM
AAA
XN--FIQS8S
de
COM
"""


class TldsToAdaTest(unittest.TestCase):

    def test_read(self):
        version, names = tlds_to_ada.read_list(SAMPLE)
        self.assertEqual(version,
                         "Version 2026111900, Last Updated Thu Nov 19 07:07:01 2026 UTC")
        self.assertEqual(names, ["aaa", "com", "de", "xn--fiqs8s"])

    def test_table(self):
        ada = tlds_to_ada.to_ada(*tlds_to_ada.read_list(SAMPLE))
        self.assertIn("--  Source: https://data.iana.org/TLD/tlds-alpha-by-domain.txt", ada)
        self.assertIn("--  Version 2026111900, Last Updated", ada)
        self.assertIn("Name_Length : constant := 10;", ada)
        self.assertIn("Count : constant := 4;", ada)
        self.assertIn('[\"aaa       \",', ada)
        self.assertIn('\"xn--fiqs8s\"];', ada)

    def test_one_name(self):
        ada = tlds_to_ada.to_ada("Version 1", ["com"])
        self.assertIn('[\"com\"];', ada)

    def test_padding_keeps_order(self):
        # Space sorts before every character a name holds, so padded
        # names compare as the names do.
        _, names = tlds_to_ada.read_list("# V\nAB\nA\nA-B\nA0\n")
        width = max(len(n) for n in names)
        self.assertEqual(sorted(n.ljust(width) for n in names), [n.ljust(width) for n in names])

    def test_rejects(self):
        for bad in ["# V\nfoo.bar\n", "# V\nfoo bar\n", "COM\n", "# V\n"]:
            with self.assertRaises(ValueError, msg=bad):
                tlds_to_ada.read_list(bad)


if __name__ == "__main__":
    unittest.main()
