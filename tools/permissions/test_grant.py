#!/usr/bin/env python3
"""Checks for grant.py. No network: `send` is a stand-in for Roblox.

    python3 tools/permissions/test_grant.py
"""

from __future__ import annotations

import unittest

import grant


class Wanted(unittest.TestCase):
    def test_only_the_groups_pictures_the_game_names(self) -> None:
        ledgers = [
            {
                "a": {"assetId": "11111111", "creator": {"groupId": "7"}, "file": "a.png"},
                "b": {"assetId": "22222222", "creator": {"userId": "9"}, "file": "b.png"},
                "c": {"assetId": "33333333", "creator": {"groupId": "7"}, "file": "c.png"},
                "m": {"assetId": "44444444", "creator": {"groupId": "7"}, "file": "m.fbx"},
                "o": {"assetId": "55555555", "creator": {"groupId": "8"}, "file": "o.png"},
            }
        ]
        used = {"11111111", "22222222", "44444444", "55555555"}
        self.assertEqual(grant.wanted(ledgers, used, "7"), ["11111111"])

    def test_every_picture_once(self) -> None:
        twin = {"assetId": "11111111", "creator": {"groupId": "7"}, "file": "a.png"}
        self.assertEqual(grant.wanted([{"a": twin, "b": twin}], {"11111111"}, "7"), ["11111111"])


class Run(unittest.TestCase):
    def setUp(self) -> None:
        self.sent: list[list[str]] = []
        self.saved: list[set[str]] = []

    def run_with(self, ids: list[str], reply) -> grant.Result:
        def send(batch: list[str]) -> dict:
            self.sent.append(batch)
            return reply(batch)

        return grant.run(ids, set(), send, lambda done: self.saved.append(set(done)))

    def test_one_picture_first_then_fifty_at_a_time(self) -> None:
        ids = [str(n) for n in range(10000000, 10000106)]
        out = self.run_with(ids, lambda b: {"successAssetIds": [int(i) for i in b]})
        self.assertEqual([len(b) for b in self.sent], [1, 50, 50, 5])
        self.assertEqual(out.granted, 106)
        self.assertEqual(self.saved[-1], set(ids))

    def test_stops_when_the_first_is_already_open_to_all(self) -> None:
        # then a missing permission isn't why the pictures are blank
        out = self.run_with(
            ["10000000", "10000001"],
            lambda b: {"errors": [{"assetId": int(b[0]), "code": "PublicAssetCannotBeGrantedTo"}]},
        )
        self.assertEqual(len(self.sent), 1)
        self.assertIn("open to everyone", out.stopped or "")

    def test_stops_at_any_refusal(self) -> None:
        def reply(batch: list[str]) -> dict:
            if len(self.sent) < 3:
                return {"successAssetIds": [int(i) for i in batch]}
            return {"errors": [{"assetId": int(batch[0]), "code": "PermissionLimitReached"}]}

        out = self.run_with([str(n) for n in range(10000000, 10000200)], reply)
        self.assertEqual(len(self.sent), 3)
        self.assertEqual(out.granted, 51)
        self.assertIn("PermissionLimitReached", out.stopped or "")

    def test_an_answer_naming_nothing_is_not_a_success(self) -> None:
        out = self.run_with(["10000000", "10000001"], lambda b: {})
        self.assertEqual(out.granted, 0)
        self.assertEqual(len(self.sent), 1)
        self.assertIsNotNone(out.stopped)

    def test_leaves_out_those_already_granted(self) -> None:
        out = grant.run(["10000000"], {"10000000"}, lambda b: self.fail("sent"), lambda d: None)
        self.assertEqual(out.granted, 0)


if __name__ == "__main__":
    unittest.main()
