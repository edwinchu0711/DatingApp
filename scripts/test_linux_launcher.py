"""Hermetic checks for the Linux launcher; never build or open real windows."""
import contextlib
import importlib.util
import io
from pathlib import Path
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location(
    "linux_launcher", Path(__file__).resolve().parents[1] / "run_test.py"
)
launcher = importlib.util.module_from_spec(spec)
spec.loader.exec_module(launcher)


class LinuxLauncherTests(unittest.TestCase):
    def test_every_build_mode_uses_the_authenticated_production_origin(self):
        for mode, choices, windows in ((1, [1, 1], 2), (2, [2, 1], 1), (3, [3], 1)):
            with self.subTest(mode=mode), contextlib.ExitStack() as stack:
                stack.enter_context(contextlib.redirect_stdout(io.StringIO()))
                stack.enter_context(patch.object(launcher, "prompt_choice", side_effect=choices))
                stack.enter_context(patch.object(launcher.os, "chdir"))
                stack.enter_context(patch.object(launcher.os.path, "exists", return_value=True))
                stack.enter_context(patch.object(launcher.time, "sleep"))
                build = stack.enter_context(patch.object(launcher.subprocess, "run"))
                launch = stack.enter_context(patch.object(launcher.subprocess, "Popen"))

                launcher.main()

                build.assert_called_once()
                command = build.call_args.args[0]
                self.assertEqual(command[1:3], ["build", "linux"])
                self.assertEqual(
                    [arg for arg in command if arg.startswith("--dart-define=MATCHMAKER_API_URL=")],
                    ["--dart-define=MATCHMAKER_API_URL=https://service.misproject.us.ci/"],
                )
                self.assertTrue(build.call_args.kwargs["check"])
                self.assertEqual(launch.call_count, windows)


if __name__ == "__main__":
    unittest.main()
