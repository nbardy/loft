"""Offline regressions for the Wave 1 socket and rental leaks."""
import contextlib
import io
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import Mock

# Exercise the shipped RTX entry point even if an old runner exists under out/.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import spurt_rtx_runner as runner


class SpurtTest(unittest.TestCase):
    def test_control_socket_fits_darwin_in_long_checkout(self):
        with tempfile.TemporaryDirectory(prefix="expedition-" + "a"*112) as root, contextlib.chdir(root):
            path = runner.SshSession("ssh8.vast.ai", 33684).control_path()
            self.assertLess(len(bytes(path)) + 18, 104)  # reserve OpenSSH mux suffix
            self.assertNotEqual(path, runner.SshSession("ssh8.vast.ai", 33685).control_path())

    def teardown_report(self, provider, prefix=runner.SPURT_PREFIX):
        with contextlib.redirect_stderr(io.StringIO()):
            return runner.destroy_instance_and_verify_zero(
                provider, instance_ids=[42], destroy_all_active=True,
                label_prefix=prefix, verify_interval_s=0, verify_polls=2)

    def test_retry_owned_id_and_late_prefix_only(self):
        owned = dict(id=42, actual_status="running", label="")
        late = dict(id=43, actual_status="running", label=runner.SPURT_PREFIX + "other")
        unrelated = dict(id=44, actual_status="running", label="another-project")
        provider = Mock()
        provider.list_instances.side_effect = [[owned, unrelated], [owned, late, unrelated], [unrelated]]
        report = self.teardown_report(provider)
        self.assertTrue(report["verified_zero"])
        self.assertEqual(report["burn_usd_per_hr"], 0)
        self.assertEqual([c.args[0] for c in provider.destroy_instance.call_args_list], [42, 42, 43])

        # Automatic cleanup after a timed-out create must leave another
        # concurrent heads run alone, even when both use the same manifest.
        prefix = runner.SPURT_PREFIX + "a-"
        other = dict(id=45, actual_status="running", label=runner.SPURT_PREFIX + "b-heads_c1")
        provider = Mock()
        provider.list_instances.side_effect = [[owned, other], [dict(late, label=prefix+"heads_c1"), other], [other]]
        self.assertTrue(self.teardown_report(provider, prefix)["verified_zero"])
        self.assertEqual([c.args[0] for c in provider.destroy_instance.call_args_list], [42, 43])

    def test_successful_delete_is_insufficient(self):
        provider = Mock()
        provider.list_instances.return_value = [dict(id=42, actual_status="running", dph_total=.4656)]
        report = self.teardown_report(provider)
        self.assertFalse(report["verified_zero"])
        self.assertEqual(report["remaining_active_ids"], [42])
        self.assertEqual(report["burn_usd_per_hr"], .4656)

    def test_malformed_response_is_not_an_empty_list(self):
        provider = Mock()
        for response in ({"error": "temporary failure"}, {"success": False, "instances": []},
                         {"instances": [{"id": 42}, {}]}, [{"id": "unknown"}], None):
            provider._request.return_value = response
            with self.subTest(response=response), self.assertRaises(RuntimeError):
                runner.VastApiClient.list_instances(provider)


if __name__ == "__main__":
    unittest.main()
