"""Offline test of the switcher's Reload choice. Run: python3 tests/test-switcher.py"""
import importlib.machinery
import importlib.util
import os
import unittest

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
loader = importlib.machinery.SourceFileLoader("uber_watch_switch", os.path.join(HERE, "uber-watch-switch"))
sw = importlib.util.module_from_spec(importlib.util.spec_from_loader("uber_watch_switch", loader))
loader.exec_module(sw)


class Reload(unittest.TestCase):
    def test_the_model_loaded_last_comes_back_whatever_kind_it_is(self):
        self.assertEqual(sw.reload_target({"last_model": "cmd:halogen", "last_preset": "inkling-sq20"}, "inkling-sq20"), "cmd:halogen")

    def test_without_a_last_model_the_last_preset_then_the_watchdogs_preset(self):
        self.assertEqual(sw.reload_target({"last_preset": "swift-iq2xs"}, "inkling-sq20"), "strata:swift-iq2xs")
        self.assertEqual(sw.reload_target({}, "inkling-sq20"), "strata:inkling-sq20")

    def test_nothing_to_reload(self):
        self.assertEqual(sw.reload_target({}, ""), "")


if __name__ == "__main__":
    unittest.main()
